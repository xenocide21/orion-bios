/*

Orion boot shell for OpenBIOS.

The kernel copies this program to 0x80030000 and calls it before booting the
disc, the same slot the retail BIOS uses for its logo. It draws the Orion
constellation from the orion.frjoga.com mark star by star with a chime per
star, then reveals the ORION wordmark with a swell-and-hit sound, waits for a
valid disc, fades out and returns so the kernel can boot the game.

Built on the PCSX-Redux OpenBIOS "tiny shell" (MIT License, Copyright (c)
2019-2026 PCSX-Redux authors). Orion additions MIT licensed as well.

*/

#include <stdint.h>

#include "common/hardware/dma.h"
#include "common/hardware/hwregs.h"
#include "common/hardware/irq.h"
#include "common/hardware/spu.h"
#include "common/syscalls/syscalls.h"
#include "orionshell/assets.h"
#include "shell/cdrom.h"

int cdRetries();  /* orionshell/cdrom.c */

/* ------------------------------------------------------------------ setup */

#define SCREEN_W 320
#define SCREEN_H 240

/* VRAM layout: framebuffers at (0,0) and (0,240), atlas at (640,0), CLUT at (0,480) */
#define ATLAS_VRAM_X 640
#define CLUT_VRAM_X 0
#define CLUT_VRAM_Y 480
#define CLUT_WORD ((CLUT_VRAM_Y << 6) | (CLUT_VRAM_X >> 4))
#define TPAGE_BASE (ATLAS_VRAM_X / 64)
#define SEMI_HALF 0
#define SEMI_ADD 1
#define SEMI_SUB 2
#define TPAGE(mode) (TPAGE_BASE | ((mode) << 5))

#define DPCR HW_U32(0x1f8010f0)

/* SPU RAM layout */
#define SPU_ADDR_PING 0x1010
#define SPU_ADDR_REVEAL (SPU_ADDR_PING + ((PING_SIZE + 15) & ~15))

static int s_isPAL;
static unsigned s_fps;

/* frame counts are authored at 60 fps and rescaled for PAL */
static inline unsigned F(unsigned frames60) { return frames60 * s_fps / 60; }

/* ------------------------------------------------------------------ GPU */

/* progress marker for debugging in an emulator: 'ORIO', init stage, frame, frame step */
volatile uint32_t g_orionStage[4] = {0x4f52494f, 0, 0, 0};


static inline void gpuWaitCmd() {
    while ((GPU_STATUS & 0x04000000) == 0);
}

/* GPUSTAT.26 only means "ready for a new command word": it stays low while
   a command is still collecting its parameters, so wait before the command
   word only and write the parameters straight after it. */
static inline void gp0cmd(uint32_t v) {
    gpuWaitCmd();
    GPU_DATA = v;
}
static inline void gp0(uint32_t v) { GPU_DATA = v; }

static void gpuWaitDma() {
    while (DMA_CTRL[DMA_GPU].CHCR & 0x01000000);
    while ((GPU_STATUS & 0x04000000) == 0);
}

static void uploadImage(const void *data, int x, int y, int w, int h) {
    /* w in halfwords; total words must be a multiple of 16 for block DMA */
    uint32_t words = (uint32_t)(w * h) / 2;
    gpuWaitDma();
    gp0cmd(0x01000000); /* clear cache */
    gp0cmd(0xa0000000);
    gp0((y << 16) | x);
    gp0((h << 16) | w);
    GPU_STATUS = 0x04000002; /* DMA direction: CPU -> GP0 */
    DMA_CTRL[DMA_GPU].MADR = (uint32_t)data;
    DMA_CTRL[DMA_GPU].BCR = ((words / 16) << 16) | 16;
    DMA_CTRL[DMA_GPU].CHCR = 0x01000201;
    gpuWaitDma();
}

static void uploadClut() {
    gpuWaitDma();
    gp0cmd(0xa0000000);
    gp0((CLUT_VRAM_Y << 16) | CLUT_VRAM_X);
    gp0((1 << 16) | 16);
    for (int i = 0; i < 16; i += 2) gp0(g_clut[i] | ((uint32_t)g_clut[i + 1] << 16));
}

static void initGPU() {
    GPU_STATUS = 0x00000000;                         /* reset */
    GPU_STATUS = 0x08000001 | (s_isPAL ? 0x08 : 0);  /* 320x240, 15bpp, progressive */
    GPU_STATUS = 0x06c60260;                         /* horizontal display range */
    GPU_STATUS = s_isPAL ? 0x07045024 : 0x07040010;  /* vertical display range */
    GPU_STATUS = 0x05000000;                         /* display start (0,0) */
    DPCR |= 0x00000800;                              /* enable GPU DMA */
    /* clear all of the visible framebuffer area */
    gp0cmd(0x02000000);
    gp0(0);
    gp0((480 << 16) | 320);
    uploadImage(g_atlasPixels, ATLAS_VRAM_X, 0, ATLAS_W / 4, ATLAS_H);
    uploadClut();
}

/* --- per-frame packet buffer, sent as a DMA linked list */

#define PKT_WORDS 4096
static uint32_t s_pkt[2][PKT_WORDS];
static int s_buf;
static uint32_t *s_cur;
static uint32_t *s_lastHdr;

static void listBegin() {
    s_cur = s_pkt[s_buf];
    s_lastHdr = 0;
}

static uint32_t *prim(int n) {
    uint32_t *hdr = s_cur;
    if (s_lastHdr) *s_lastHdr = (*s_lastHdr & 0xff000000) | ((uint32_t)hdr & 0x00ffffff);
    *hdr = ((uint32_t)n << 24) | 0x00ffffff;
    s_lastHdr = hdr;
    s_cur += n + 1;
    return hdr + 1;
}

static void listSend() {
    gpuWaitDma();
    GPU_STATUS = 0x04000002;
    DMA_CTRL[DMA_GPU].MADR = (uint32_t)s_pkt[s_buf];
    DMA_CTRL[DMA_GPU].BCR = 0;
    DMA_CTRL[DMA_GPU].CHCR = 0x01000401;
}

static inline uint32_t rgb(int r, int g, int b) {
    if (r < 0) r = 0;
    if (g < 0) g = 0;
    if (b < 0) b = 0;
    if (r > 255) r = 255;
    if (g > 255) g = 255;
    if (b > 255) b = 255;
    return r | (g << 8) | (b << 16);
}

/* color scaled by k/256 */
static inline uint32_t rgbk(int r, int g, int b, int k) { return rgb(r * k >> 8, g * k >> 8, b * k >> 8); }

static inline uint32_t xy(int x, int y) { return ((uint32_t)(y & 0xffff) << 16) | (x & 0xffff); }

static void drawMode(int semi) {
    uint32_t *p = prim(1);
    p[0] = 0xe1000000 | TPAGE(semi) | 0x200 | 0x400; /* dither on, draw to display area */
}

static void drawEnv(int bufY) {
    uint32_t *p = prim(3);
    p[0] = 0xe3000000 | (bufY << 10);
    p[1] = 0xe4000000 | ((bufY + SCREEN_H - 1) << 10) | (SCREEN_W - 1);
    p[2] = 0xe5000000 | (bufY << 11);
}

static void gradientBg(uint32_t top, uint32_t bottom) {
    uint32_t *p = prim(8);
    p[0] = 0x38000000 | top;
    p[1] = xy(0, 0);
    p[2] = top;
    p[3] = xy(SCREEN_W, 0);
    p[4] = bottom;
    p[5] = xy(0, SCREEN_H);
    p[6] = bottom;
    p[7] = xy(SCREEN_W, SCREEN_H);
}

/* textured, semi-transparent (additive via tpage), color-modulated quad */
static void texQuad(int cx, int cy, int hw, int hh, int u, int v, int tw, int th, uint32_t color) {
    uint32_t *p = prim(9);
    int u1 = u + tw - 1, v1 = v + th - 1;
    p[0] = 0x2e000000 | color;
    p[1] = xy(cx - hw, cy - hh);
    p[2] = ((uint32_t)CLUT_WORD << 16) | (v << 8) | u;
    p[3] = xy(cx + hw, cy - hh);
    p[4] = ((uint32_t)TPAGE(SEMI_ADD) << 16) | (v << 8) | u1;
    p[5] = xy(cx - hw, cy + hh);
    p[6] = (v1 << 8) | u;
    p[7] = xy(cx + hw, cy + hh);
    p[8] = (v1 << 8) | u1;
}

/* textured, semi-transparent sprite, 1:1 (mode from current E1) */
static void texRect(int x, int y, int u, int v, int w, int h, uint32_t color) {
    uint32_t *p = prim(4);
    p[0] = 0x66000000 | color;
    p[1] = xy(x, y);
    p[2] = ((uint32_t)CLUT_WORD << 16) | (v << 8) | u;
    p[3] = ((uint32_t)h << 16) | w;
}

static void semiRect(int x, int y, int w, int h, uint32_t color) {
    uint32_t *p = prim(3);
    p[0] = 0x62000000 | color;
    p[1] = xy(x, y);
    p[2] = ((uint32_t)h << 16) | w;
}

static void semiDot(int x, int y, uint32_t color) {
    uint32_t *p = prim(2);
    p[0] = 0x6a000000 | color;
    p[1] = xy(x, y);
}

static void semiLine(int x0, int y0, uint32_t c0, int x1, int y1, uint32_t c1) {
    uint32_t *p = prim(4);
    p[0] = 0x52000000 | c0;
    p[1] = xy(x0, y0);
    p[2] = c1;
    p[3] = xy(x1, y1);
}

/* ------------------------------------------------------------------ timing */

static void idle() { checkCD(0); }

static void waitVSync() {
    uint32_t imask = IMASK;
    IMASK = imask | IRQ_VBLANK;
    while ((IREG & IRQ_VBLANK) == 0) idle();
    IREG = ~IRQ_VBLANK;
    IMASK = imask;
}

/* ------------------------------------------------------------------ SPU */

static void spuUpload(uint32_t spuAddr, const uint8_t *data, uint32_t size) {
    uint32_t bcr = ((size + 63) >> 6) << 16 | 0x10;
    SPU_RAM_DTA = spuAddr >> 3;
    SPU_CTRL = (SPU_CTRL & ~0x0030) | 0x0020;
    while ((SPU_CTRL & 0x0030) != 0x0020);
    SBUS_DEV4_CTRL &= ~0x0f000000;
    DMA_CTRL[DMA_SPU].MADR = (uint32_t)data;
    DMA_CTRL[DMA_SPU].BCR = bcr;
    DMA_CTRL[DMA_SPU].CHCR = 0x01000201;
    while ((DMA_CTRL[DMA_SPU].CHCR & 0x01000000) != 0);
    SPU_CTRL &= ~0x0030;
    while ((SPU_CTRL & 0x0030) != 0);
}

static void initSPU() {
    SPU_CTRL = 0;
    SPU_VOL_MAIN_LEFT = 0;
    SPU_VOL_MAIN_RIGHT = 0;
    SPU_KEY_OFF_LOW = 0xffff;
    SPU_KEY_OFF_HIGH = 0xffff;
    SPU_RAM_DTC = 4;
    SPU_VOL_CD_LEFT = 0;
    SPU_VOL_CD_RIGHT = 0;
    SPU_PITCH_MOD_LOW = 0;
    SPU_PITCH_MOD_HIGH = 0;
    SPU_NOISE_EN_LOW = 0;
    SPU_NOISE_EN_HIGH = 0;
    SPU_REVERB_EN_LOW = 0;
    SPU_REVERB_EN_HIGH = 0;
    SPU_REVERB_LEFT = 0;
    SPU_REVERB_RIGHT = 0;
    SPU_VOL_EXT_LEFT = 0;
    SPU_VOL_EXT_RIGHT = 0;
    DPCR |= 0x00080000; /* enable SPU DMA */
    SPU_CTRL = 0x8000;
    for (int i = 0; i < 24; i++) {
        SPU_VOICES[i].volumeLeft = 0;
        SPU_VOICES[i].volumeRight = 0;
        SPU_VOICES[i].sampleRate = 0;
        SPU_VOICES[i].sampleStartAddr = 0;
        SPU_VOICES[i].adsrLo = 0x000f;
        SPU_VOICES[i].adsrHi = 0x0000;
    }
    spuUpload(SPU_ADDR_PING, g_pingAdpcm, PING_SIZE);
    spuUpload(SPU_ADDR_REVEAL, g_revealAdpcm, REVEAL_SIZE);
    SPU_VOL_MAIN_LEFT = 0x3fff;
    SPU_VOL_MAIN_RIGHT = 0x3fff;
    SPU_CTRL = 0xc000;
}

static void playVoice(int voice, uint32_t addr, uint16_t pitch, uint16_t volL, uint16_t volR) {
    SPU_VOICES[voice].volumeLeft = volL;
    SPU_VOICES[voice].volumeRight = volR;
    SPU_VOICES[voice].sampleRate = pitch;
    SPU_VOICES[voice].sampleStartAddr = addr >> 3;
    SPU_VOICES[voice].adsrLo = 0x000f;
    SPU_VOICES[voice].adsrHi = 0x0000;
    if (voice < 16) {
        SPU_KEY_ON_LOW = 1 << voice;
    } else {
        SPU_KEY_ON_HIGH = 1 << (voice - 16);
    }
}

static void setMainVolume(int k) { /* k = 0..256 */
    uint16_t v = (uint16_t)((0x3fff * k) >> 8);
    SPU_VOL_MAIN_LEFT = v;
    SPU_VOL_MAIN_RIGHT = v;
}

static void uninitSPU() {
    SPU_KEY_OFF_LOW = 0xffff;
    SPU_KEY_OFF_HIGH = 0xffff;
    SPU_VOL_MAIN_LEFT = 0;
    SPU_VOL_MAIN_RIGHT = 0;
}

/* ------------------------------------------------------------------ scene */

/* Constellation from orion-mark.svg (40x40 viewBox), in 1/10 units */
struct Star {
    int16_t mx, my;  /* mark coordinates x10 */
    int16_t r;       /* radius x10 */
    int16_t appear;  /* frame (60 fps) */
    uint16_t pitch;  /* SPU pitch for the chime */
};

/* order: Betelgeuse, Bellatrix, Rigel, Saiph, then the belt left to right.
   Chimes climb a D major pentatonic: D5 F#5 A5 D6 | E6 F#6 A6 */
static const struct Star c_stars[7] = {
    {90, 60, 24, 36, 1367},    /* Betelgeuse */
    {310, 80, 22, 50, 1722},   /* Bellatrix */
    {310, 330, 26, 64, 2048},  /* Rigel */
    {110, 340, 22, 78, 2734},  /* Saiph */
    {160, 200, 18, 96, 3069},  /* belt */
    {200, 194, 18, 104, 3444}, /* belt */
    {240, 188, 18, 112, 4096}, /* belt */
};

/* lines between star indices, from the mark's path */
static const uint8_t c_lines[4][2] = {{0, 4}, {1, 6}, {4, 3}, {6, 2}};

#define CX 160
#define CY 82
#define SCALE 40 /* screen px per 10 mark units */

static inline int starX(int i) { return CX + (c_stars[i].mx - 200) * SCALE / 100; }
static inline int starY(int i) { return CY + (c_stars[i].my - 200) * SCALE / 100; }

#define GOLD_R 255
#define GOLD_G 212
#define GOLD_B 121

/* background starfield */
#define NUM_DUST 96
static int16_t s_dustX[NUM_DUST], s_dustY[NUM_DUST];
static uint8_t s_dustB[NUM_DUST], s_dustP[NUM_DUST];

static uint32_t s_seed = 0x0b0d1a01;
static uint32_t rnd() {
    s_seed = s_seed * 1103515245 + 12345;
    return s_seed >> 8;
}

static void initDust() {
    for (int i = 0; i < NUM_DUST; i++) {
        s_dustX[i] = rnd() % SCREEN_W;
        s_dustY[i] = rnd() % SCREEN_H;
        s_dustB[i] = 30 + rnd() % 110;
        s_dustP[i] = rnd();
    }
}

static inline int isin(int a) { return g_sin256[a & 255]; } /* -127..127 */

/* 0..256 ramp of t over [t0, t0+len) */
static inline int ramp(int t, int t0, int len) {
    if (t <= t0) return 0;
    if (t >= t0 + len) return 256;
    return (t - t0) * 256 / len;
}

/* smoothstep on a 0..256 value */
static inline int smooth(int k) { return k * k * (768 - 2 * k) >> 16; }

static void renderFrame(int t, int fade, int noDisc) {
    int bufY = s_buf ? SCREEN_H : 0;
    listBegin();
    drawEnv(bufY);

    /* deep space gradient, matching the icon's #0b0d1a */
    gradientBg(rgb(11, 13, 26), rgb(20, 24, 52));

    drawMode(SEMI_ADD);

    /* nebula breathing behind the constellation */
    {
        int k = smooth(ramp(t, 0, F(60))) * (200 + isin(t * 2) / 3) >> 8;
        texQuad(CX, CY + 4, 136, 104, TEX_NEBULA_U, TEX_NEBULA_V, TEX_NEBULA_W, TEX_NEBULA_H, rgbk(40, 34, 90, k));
    }

    /* twinkling dust */
    {
        int k = smooth(ramp(t, 0, F(40)));
        for (int i = 0; i < NUM_DUST; i++) {
            int b = s_dustB[i] + (isin(t * 3 + s_dustP[i]) * s_dustB[i] >> 8);
            b = b * k >> 8;
            semiDot(s_dustX[i], s_dustY[i], rgb(b * 3 / 4, b * 4 / 5, b));
        }
    }

    /* constellation lines grow in */
    for (int l = 0; l < 4; l++) {
        int t0 = F(124 + (l >> 1) * 18);
        int k = smooth(ramp(t, t0, F(20)));
        if (k == 0) continue;
        int a = c_lines[l][0], b = c_lines[l][1];
        int x0 = starX(a), y0 = starY(a), x1 = starX(b), y1 = starY(b);
        int xe = x0 + ((x1 - x0) * k >> 8), ye = y0 + ((y1 - y0) * k >> 8);
        uint32_t c = rgbk(GOLD_R, GOLD_G, GOLD_B, 92);
        semiLine(x0, y0, c, xe, ye, c);
    }

    /* stars pop in with an overshoot, then twinkle */
    for (int i = 0; i < 7; i++) {
        int dt = t - (int)F(c_stars[i].appear);
        if (dt < 0) continue;
        int base = c_stars[i].r * 8 / 10; /* half-size in px */
        int size, bright;
        if (dt < (int)F(5)) {
            int k = ramp(dt, 0, F(5));
            size = base * (64 + 192 * k / 256) >> 7; /* 0.5x -> 2x */
            bright = 256 + k;
        } else if (dt < (int)F(20)) {
            int k = smooth(ramp(dt, F(5), F(15)));
            size = (base * 2) - (base * k >> 8);
            bright = 512 - (k * 300 >> 8);
        } else {
            size = base;
            bright = 212 + isin(t * 4 + i * 37) / 3;
            if (i >= 4) bright += isin(t * 6 - i * 40) / 4; /* belt shimmer */
        }
        texQuad(starX(i), starY(i), size, size, TEX_STAR_U, TEX_STAR_V, TEX_STAR_W, TEX_STAR_H,
                rgbk(GOLD_R, GOLD_G, GOLD_B, bright));
    }

    /* the wordmark */
    {
        int hit = F(195);
        int k = smooth(ramp(t, hit - F(2), F(14)));
        if (k) {
            int x = CX - TEX_TITLE_W / 2, y = 158;
            int pulse = 120 + isin(t * 2) / 4;
            texRect(x - 6, y - 6, TEX_TITLE_GLOW_U, TEX_TITLE_GLOW_V, TEX_TITLE_GLOW_W, TEX_TITLE_GLOW_H,
                    rgbk(GOLD_R, GOLD_G * 9 / 10, GOLD_B * 7 / 10, pulse * k >> 8));
            texRect(x, y, TEX_TITLE_U, TEX_TITLE_V, TEX_TITLE_W, TEX_TITLE_H, rgbk(255, 236, 190, k));
        }
        int ku = smooth(ramp(t, hit + F(22), F(30)));
        if (ku) {
            texRect(CX - TEX_URL_W / 2, 200, TEX_URL_U, TEX_URL_V, TEX_URL_W, TEX_URL_H, rgbk(150, 168, 210, ku));
        }
        if (noDisc) {
            int kp = 140 + isin(t * 3) / 2;
            texRect(CX - TEX_NODISC_W / 2, 224, TEX_NODISC_U, TEX_NODISC_V, TEX_NODISC_W, TEX_NODISC_H,
                    rgbk(230, 120, 110, kp));
        }
        /* white flash on the hit */
        int dt = t - hit;
        if (dt >= 0 && dt < (int)F(24)) {
            int f = 256 - smooth(ramp(dt, 0, F(24)));
            semiRect(0, 0, SCREEN_W, SCREEN_H, rgbk(120, 110, 90, f));
        }
    }

    /* global fade (subtractive) */
    if (fade < 256) {
        drawMode(SEMI_SUB);
        int d = 255 - (fade * 255 >> 8);
        semiRect(0, 0, SCREEN_W, SCREEN_H, rgb(d, d, d));
    }
    listSend();
}

/* ------------------------------------------------------------------ main */

int main() {
    ramsyscall_printf("*** Orion boot shell - orion.frjoga.com ***\n");
    int wasLocked = enterCriticalSection();
    s_isPAL = (*((char *)0xbfc7ff52) == 'E');
    s_fps = s_isPAL ? 50 : 60;

    g_orionStage[1] = 1;
    initDust();
    initGPU();
    g_orionStage[1] = 2;
    initSPU();
    g_orionStage[1] = 3;
    initCD();
    g_orionStage[1] = 4;

    int t = 0;
    int outro = -1;
    int revealPlayed = 0;
    int nextChime = 0;
    int shown = 0;

    while (1) {
        /* chimes, one per star, panned by its screen position */
        while (nextChime < 7 && t >= (int)F(c_stars[nextChime].appear)) {
            int x = starX(nextChime);
            uint16_t l = 0x2000 * (SCREEN_W - x) / SCREEN_W + 0x0600;
            uint16_t r = 0x2000 * x / SCREEN_W + 0x0600;
            playVoice(nextChime, SPU_ADDR_PING, c_stars[nextChime].pitch, l, r);
            nextChime++;
        }
        /* swell + hit, wide stereo from two slightly detuned voices */
        if (!revealPlayed && t >= (int)F(195) - (int)(REVEAL_HIT_MS * s_fps / 1000)) {
            playVoice(8, SPU_ADDR_REVEAL, 2048, 0x3fff, 0x1400);
            playVoice(9, SPU_ADDR_REVEAL, 2054, 0x1400, 0x3fff);
            revealPlayed = 1;
        }

        checkCD(s_fps);
        int ok = isCDSuccess() && !isCDAudio();
        int noDisc = !ok && t > (int)F(300) && (isCDError() || cdRetries() >= 2 || isCDAudio() || t > (int)F(480));

        if (outro < 0 && ok && t >= (int)F(330)) {
            ramsyscall_printf("*** Orion: disc OK, booting. ***\n");
            outro = t;
        }

        int fade = smooth(ramp(t, 0, F(24)));
        if (outro >= 0) {
            int k = ramp(t, outro, F(45));
            fade = fade * (256 - smooth(k)) >> 8;
            setMainVolume(256 - k);
            if (k >= 256) break;
        }

        g_orionStage[2] = t;
        g_orionStage[3] = 1;
        renderFrame(t, fade, noDisc);
        g_orionStage[3] = 2;
        gpuWaitDma();
        g_orionStage[3] = 3;
        waitVSync();
        g_orionStage[3] = 4;
        GPU_STATUS = 0x05000000 | ((s_buf ? SCREEN_H : 0) << 10);
        if (!shown) {
            GPU_STATUS = 0x03000000; /* display on once the first frame is ready */
            shown = 1;
        }
        s_buf ^= 1;
        t++;
    }

    /* leave a black screen and a quiet SPU for the game */
    gp0cmd(0x02000000);
    gp0(0);
    gp0((480 << 16) | 320);
    gpuWaitDma();
    uninitSPU();
    GPU_STATUS = 0x04000000; /* DMA off */
    if (!wasLocked) leaveCriticalSection();
    return 0;
}
