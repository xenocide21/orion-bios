/* Orion GBA boot screen - called by the BIOS reset code (entrypoint.s).
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Mode 4 bitmap. Everything is drawn once at start-up, invisible, and then
 * brought in with palette fades (each star has its own palette range); the
 * constellation lines are drawn a few pixels per frame. The hit flash and
 * the final fade to white use the hardware brightness effect.
 *
 * Sound is a small software synth: sine and noise voices with exponential
 * decay, a filtered noise swell and a short stereo echo, mixed at 18157 Hz
 * (304 samples per frame) and played through Direct Sound A (left) and B
 * (right) with timer 0 and DMA 1/2. Built with clang, ARM mode, no libc. */
typedef unsigned char u8;
typedef signed char s8;
typedef unsigned short u16;
typedef short s16;
typedef unsigned int u32;
typedef int s32;
typedef long long s64;

#include "orion_data.h"

#define REG16(a) (*(volatile u16 *)(a))
#define REG32(a) (*(volatile u32 *)(a))
#define DISPCNT REG16(0x04000000)
#define VCOUNT REG16(0x04000006)
#define BG2CNT REG16(0x0400000C)
#define BLDCNT REG16(0x04000050)
#define BLDY REG16(0x04000054)
#define SOUNDCNT_L REG16(0x04000080)
#define SOUNDCNT_H REG16(0x04000082)
#define SOUNDCNT_X REG16(0x04000084)
#define DMA1SAD REG32(0x040000BC)
#define DMA1DAD REG32(0x040000C0)
#define DMA1CNT REG32(0x040000C4)
#define DMA2SAD REG32(0x040000C8)
#define DMA2DAD REG32(0x040000CC)
#define DMA2CNT REG32(0x040000D0)
#define TM0CNT REG32(0x04000100)
#define PALRAM ((volatile u16 *)0x05000000)
#define VRAM ((volatile u16 *)0x06000000)

#define SAMPLES 304
#define NVOICES 20
#define ECHO_L 2310 /* echo delay lines (samples), different per side */
#define ECHO_R 2830

typedef struct {
  u32 phase, inc, slide, decay;
  s32 amp, target; /* amplitude Q16 (0..255 << 16) */
  s32 attack_step;
  u16 attack;      /* blocks left in the attack ramp */
  u8 kind, pan, on;
  s32 lp;          /* noise low-pass state */
} Voice;

typedef struct {
  u32 frame;
  u32 lfsr;
  u32 ev;
  u32 cur;                  /* audio buffer being played */
  u32 echo_l, echo_r;       /* echo line positions */
  s32 levels[13];           /* 0 sky, 1 lines, 2 dust, 3 twinkle, 4 word, 5 url, 6.. stars; 0..16 */
  u16 line_step[4];
  s32 shine_x;              /* shine band column (relative to the wordmark), or -100 */
  Voice v[NVOICES];
} State;

#define ST ((State *)0x03000000)
#define ACC_L ((s32 *)0x03001000)
#define ACC_R ((s32 *)0x03001800)
#define BUF_L(n) ((s8 *)(0x02000000 + (n) * 0x200))
#define BUF_R(n) ((s8 *)(0x02000400 + (n) * 0x200))
#define ECHO_BUF_L ((s16 *)0x02001000)
#define ECHO_BUF_R ((s16 *)0x02003000)

/* ---------------------------------------------------------------- pixels */
static u32 getpix(u32 x, u32 y) {
  u16 w = VRAM[y * 120 + (x >> 1)];
  return (x & 1) ? (w >> 8) : (w & 0xFF);
}
static void putpix(u32 x, u32 y, u32 c) {
  volatile u16 *p = &VRAM[y * 120 + (x >> 1)];
  u16 w = *p;
  *p = (x & 1) ? (u16)((w & 0x00FF) | (c << 8)) : (u16)((w & 0xFF00) | c);
}

static void draw_glow(const u8 *g, u32 size, u32 cx, u32 cy, u32 base) {
  u32 x0 = cx - size / 2, y0 = cy - size / 2, i = 0;
  for (u32 y = 0; y < size; y++)
    for (u32 x = 0; x < size; x++, i++) {
      u32 a = (g[i >> 1] >> ((i & 1) * 4)) & 15;
      if (a) putpix(x0 + x, y0 + y, base + a);
    }
}

static void draw_rle(const u8 *src, u32 x0, u32 y0, u32 w, u32 base) {
  u32 x = 0, y = 0;
  for (;;) {
    u32 n = *src++;
    if (!n) break;
    if (n & 0x80) {
      n &= 0x7F;
      x += n;
      while (x >= w) { x -= w; y++; }
    } else {
      for (u32 k = 0; k < n; k++) {
        u32 a = (src[k >> 1] >> ((k & 1) * 4)) & 15;
        putpix(x0 + x, y0 + y, base + a);
        if (++x == w) { x = 0; y++; }
      }
      src += (n + 1) >> 1;
    }
    if (y >= 64) break;
  }
}

/* ------------------------------------------------------------- palette */
static u32 mixc(s32 sky, s32 c, s32 level) { /* level 0 sky, 8 colour, 16 white */
  if (level <= 8) return (u32)(sky + (((c - sky) * level) >> 3));
  return (u32)(c + (((255 - c) * (level - 8)) >> 3));
}
static u16 rgb15(u32 r, u32 g, u32 b) { return (u16)((r >> 3) | ((g >> 3) << 5) | ((b >> 3) << 10)); }
static void lerp3(const u8 *a, const u8 *b, s32 f256, s32 *out) { /* f256/256 of the way */
  for (int i = 0; i < 3; i++) out[i] = a[i] + ((((s32)b[i] - (s32)a[i]) * f256) >> 8);
}
static const u8 C_SKY[3] = {SKY_R, SKY_G, SKY_B};
static const u8 C_LINE[3] = {170, 90, 30};
static const u8 C_STAR[4][3] = {{255, 70, 0}, {255, 170, 90}, {255, 255, 255}, {255, 255, 255}};
static const u8 C_WORD[2][3] = {{190, 95, 0}, {255, 235, 90}};
static const u8 C_URL[3] = {90, 170, 255};
static const u8 C_DUST[4][3] = {{70, 70, 90}, {120, 120, 140}, {190, 190, 210}, {150, 150, 170}};
static const u8 C_SHINE[3] = {255, 255, 235};

static u16 shade(const s32 *c, s32 level) {
  return rgb15(mixc(SKY_R, c[0], level), mixc(SKY_G, c[1], level), mixc(SKY_B, c[2], level));
}

/* Ramp colours for alpha 1..15. The divisions by constants compile to multiplies. */
static void star_ramp(u32 a, s32 *out) {
  if (a <= 5) lerp3(C_SKY, C_STAR[0], a * 51, out);
  else if (a <= 10) lerp3(C_STAR[0], C_STAR[1], (a - 5) * 51, out);
  else lerp3(C_STAR[1], C_STAR[2], (a - 10) * 51, out);
}
static void word_ramp(u32 a, s32 *out) {
  if (a <= 8) lerp3(C_SKY, C_WORD[0], a * 32, out);
  else lerp3(C_WORD[0], C_WORD[1], (a - 8) * 37, out);
}

static void build_palette(u16 *pal) {
  s32 c[3];
  s32 *L = ST->levels;
  for (int i = 0; i < 256; i++) pal[i] = 0;
  pal[0] = shade((s32[3]){SKY_R, SKY_G, SKY_B}, L[0] > 8 ? L[0] : 8);
  for (u32 a = 1; a < 16; a++) {
    lerp3(C_SKY, C_LINE, a * 17, c);  pal[a] = shade(c, L[1]);
    word_ramp(a, c);                 pal[16 + a] = shade(c, L[4]);
    lerp3(C_SKY, C_URL, a * 17, c); pal[32 + a] = shade(c, L[5]);
    lerp3(C_SKY, C_SHINE, a * 17, c); pal[192 + a] = shade(c, L[4]);
    star_ramp(a, c);
    for (int s = 0; s < 7; s++) pal[64 + 16 * s + a] = shade(c, L[6 + s]);
  }
  for (int d = 0; d < 4; d++) {
    for (int k = 0; k < 3; k++) c[k] = C_DUST[d][k];
    pal[48 + d] = shade(c, d >= 2 ? L[3] : L[2]);
  }
}

/* ------------------------------------------------------------- levels */
static s32 fade_down(s32 t) { return t < 16 ? 16 - (t >> 1) : 8; }  /* white -> colour */
static const u8 star_ramp_in[12] = {1, 3, 5, 8, 11, 13, 12, 11, 10, 9, 9, 8};

static void compute_levels(void) {
  s32 f = (s32)ST->frame, *L = ST->levels;
  L[0] = 8;
  L[1] = 8;
  L[2] = f < 32 ? f >> 2 : 8;
  L[3] = ((f >> 4) & 1) ? L[2] >> 1 : L[2];
  L[4] = f < HIT ? 0 : fade_down(f - HIT);
  L[5] = f < URL_AT ? 0 : (f - URL_AT < 16 ? (f - URL_AT) >> 1 : 8);
  for (int s = 0; s < 7; s++) {
    s32 t = f - star_frames[s], v;
    if (t < 0) v = 0;
    else if (t < 12) v = star_ramp_in[t];
    else {
      v = ((f + s * 9) & 63) < 4 ? 11 : 8;           /* twinkle */
      if (f >= HIT && f < HIT + 8) v = 15 - (f - HIT);  /* flash on the hit */
    }
    L[6 + s] = v;
  }
}

/* ------------------------------------------------------------- lines */
static void plot_line_px(u32 x, u32 y, u32 a) {
  if (x >= 240 || y >= 160 || !a) return;
  u32 old = getpix(x, y);
  if (old >= 16) return;            /* never over stars, text or dust */
  if (a > old) putpix(x, y, a);
}
static void line_steps(int li, u32 upto) {
  const LineDef *d = &line_defs[li];
  while (ST->line_step[li] < upto && ST->line_step[li] <= d->n) {
    u32 k = ST->line_step[li]++;
    s32 x = (s32)(d->x + d->sx * k), y = (s32)(d->y + d->sy * k);
    if (d->steep) {
      u32 fx = ((u32)x >> 12) & 15, xi = (u32)x >> 16, yi = (u32)(y + 0x8000) >> 16;
      plot_line_px(xi, yi, 15 - fx);
      plot_line_px(xi + 1, yi, fx);
    } else {
      u32 fy = ((u32)y >> 12) & 15, yi = (u32)y >> 16, xi = (u32)(x + 0x8000) >> 16;
      plot_line_px(xi, yi, 15 - fy);
      plot_line_px(xi, yi + 1, fy);
    }
  }
}

/* ------------------------------------------------------------- wordmark shine */
static void shine_band(s32 bx, int on) {  /* a 5-pixel slanted band of the wordmark */
  for (u32 y = 0; y < TH; y++) {
    s32 x0 = bx - (s32)(y >> 1);
    for (s32 x = x0; x < x0 + 5; x++) {
      if (x < 0 || x >= TW) continue;
      u32 c = getpix(TX + x, TY + y);
      if (on && c > 16 && c < 32) putpix(TX + x, TY + y, c + 176);
      else if (!on && c > 192 && c < 208) putpix(TX + x, TY + y, c - 176);
    }
  }
}

/* ------------------------------------------------------------- synth */
static u32 rnd(void) {
  u32 l = ST->lfsr;
  l ^= l << 13; l ^= l >> 17; l ^= l << 5;
  return ST->lfsr = l;
}

static void start_events(void) {
  if (ST->frame == HIT)   /* the swell's held voices end on the hit */
    for (int i = 0; i < NVOICES; i++)
      if (ST->v[i].decay == 65536) ST->v[i].on = 0;
  while (events[ST->ev].frame == ST->frame) {
    const SynthEvent *e = &events[ST->ev++];
    Voice *v = 0;
    for (int i = 0; i < NVOICES; i++)
      if (!ST->v[i].on) { v = &ST->v[i]; break; }
    if (!v) continue;
    v->kind = e->kind; v->pan = e->pan; v->on = 1;
    v->phase = 0; v->inc = e->inc; v->slide = e->slide; v->decay = e->decay;
    v->target = (s32)e->amp << 16;
    v->attack = e->attack;
    v->amp = e->attack > 1 ? 0 : v->target;
    v->attack_step = e->attack > 1 ? v->target / e->attack : 0;
    v->lp = 0;
  }
}

static void mix(s8 *outl, s8 *outr) {
  s32 *accl = ACC_L, *accr = ACC_R;
  for (int i = 0; i < SAMPLES; i++) accl[i] = accr[i] = 0;
  for (int vi = 0; vi < NVOICES; vi++) {
    Voice *v = &ST->v[vi];
    if (!v->on) continue;
    s32 pl = 64 - v->pan, pr = v->pan;
    u32 ph = v->phase, inc = v->inc, lf = ST->lfsr;
    s32 lp = v->lp;
    for (int b = 0; b < SAMPLES; b += 16) {
      s32 amp = v->amp >> 16;
      s32 gl = amp * pl, gr = amp * pr;   /* up to 255*64 */
      s32 *al = accl + b, *ar = accr + b;
      if (v->kind == 0) {
        for (int i = 0; i < 16; i++) {
          s32 s = sine[ph >> 24];
          ph += inc;
          al[i] += s * gl;
          ar[i] += s * gr;
        }
      } else {
        s32 k = 6 + (amp >> 2);           /* swell: the low-pass opens as it grows */
        for (int i = 0; i < 16; i++) {
          lf ^= lf << 13; lf ^= lf >> 17; lf ^= lf << 5;
          s32 s = (s32)(lf >> 24) - 128;
          if (v->kind == 2) { lp += ((s - lp) * k) >> 7; s = lp; }
          al[i] += s * gl;
          ar[i] += s * gr;
        }
      }
      /* envelope and pitch slide, once per block */
      if (v->attack) {
        v->attack--;
        v->amp += v->attack_step;
        if (!v->attack) v->amp = v->target;
      } else {
        v->amp = (s32)(((s64)v->amp * v->decay) >> 16);
      }
      if (v->slide != 65536) inc = (u32)(((unsigned long long)inc * v->slide) >> 16);
      if (v->amp < (1 << 14)) { v->on = 0; break; }
    }
    v->phase = ph; v->inc = inc; v->lp = lp; ST->lfsr = lf;
  }
  /* echo + clip; acc is sample(127) * amp(255) * pan(64) */
  u32 pl = ST->echo_l, pr = ST->echo_r;
  for (int i = 0; i < SAMPLES; i++) {
    s32 l = accl[i] >> 8, r = accr[i] >> 8;    /* +-8128 per full voice */
    s32 el = ECHO_BUF_L[pl], er = ECHO_BUF_R[pr];
    l += (er * 3) >> 3;                       /* cross-fed: a wider space */
    r += (el * 3) >> 3;
    ECHO_BUF_L[pl] = (s16)(l >> 1);
    ECHO_BUF_R[pr] = (s16)(r >> 1);
    if (++pl == ECHO_L) pl = 0;
    if (++pr == ECHO_R) pr = 0;
    l >>= 6; r >>= 6;
    if (l > 127) l = 127; else if (l < -128) l = -128;
    if (r > 127) r = 127; else if (r < -128) r = -128;
    outl[i] = (s8)l; outr[i] = (s8)r;
  }
  for (int i = SAMPLES; i < SAMPLES + 32; i++) { outl[i] = outl[SAMPLES - 1]; outr[i] = outr[SAMPLES - 1]; }
  ST->echo_l = pl;
  ST->echo_r = pr;
}

static void restart_dma(u32 n) {
  DMA1CNT = 0;
  DMA2CNT = 0;
  DMA1SAD = (u32)BUF_L(n);
  DMA1DAD = 0x040000A0;   /* FIFO A */
  DMA2SAD = (u32)BUF_R(n);
  DMA2DAD = 0x040000A4;   /* FIFO B */
  /* enable, special timing (FIFO), 32-bit, repeat, dest fixed */
  DMA1CNT = 0xB6400000u;
  DMA2CNT = 0xB6400000u;
}

/* ------------------------------------------------------------- main */
static void wait_vblank(void) {
  while (VCOUNT >= 160) ;
  while (VCOUNT < 160) ;
}

void BootScreen(void) {
  State *st = ST;
  u16 pal[256];
  /* RAM was cleared by RegisterRamReset; screen off while drawing */
  DISPCNT = 0x0080;
  st->lfsr = 0x0b10ca5e;
  st->shine_x = -100;
  for (int s = 0; s < 7; s++)
    draw_glow(s < 4 ? glow_big : glow_small, s < 4 ? BIG_SIZE : SMALL_SIZE,
              star_xy[s * 2], star_xy[s * 2 + 1], 64 + 16 * s);
  draw_rle(title_rle, TX, TY, TW, 16);
  draw_rle(url_rle, UX, UY, UW, 32);
  for (int d = 0; d < NUM_DUST; d++) putpix(dust_xy[d * 3], dust_xy[d * 3 + 1], 48 + dust_xy[d * 3 + 2]);
  compute_levels();
  build_palette(pal);
  for (int i = 0; i < 256; i++) PALRAM[i] = pal[i];
  BLDCNT = 0x00A4;        /* brightness up on BG2 */
  BLDY = 0;
  DISPCNT = 0x0404;       /* mode 4, BG2 on */

  /* sound: Direct Sound A left / B right at 100%, timer 0 at 18157 Hz */
  SOUNDCNT_X = 0x0080;
  SOUNDCNT_L = 0;
  SOUNDCNT_H = 0x9A0C;   /* A: left, B: right, both timer 0 and 100%, FIFOs reset */
  TM0CNT = 0x00800000u | (65536 - 924);
  mix(BUF_L(0), BUF_R(0));
  mix(BUF_L(1), BUF_R(1));
  st->cur = 0;

  for (st->frame = 0; st->frame < DONE + 18; st->frame++) {
    u32 f = st->frame;
    wait_vblank();
    restart_dma(st->cur);
    for (int i = 0; i < 256; i++) PALRAM[i] = pal[i];
    /* hardware brightness: hit flash, final fade to white */
    if (f >= DONE) BLDY = f - DONE >= 16 ? 16 : f - DONE;
    else if (f >= HIT && f < HIT + 24) BLDY = (HIT + 24 - f) * 2 / 3;
    else BLDY = 0;
    /* lines */
    for (int li = 0; li < 4; li++) {
      s32 t = (s32)f - line_defs[li].start;
      if (t >= 0) line_steps(li, (u32)((t + 1) * (line_defs[li].n + 1) + LINE_FRAMES - 1) / LINE_FRAMES);
    }
    /* shine across the wordmark */
    if (f >= SHINE_AT && st->shine_x < TW + TH) {
      if (st->shine_x > -100) shine_band(st->shine_x, 0);
      st->shine_x = st->shine_x == -100 ? 0 : st->shine_x + 6;
      if (st->shine_x < TW + TH) shine_band(st->shine_x, 1);
    }
    /* next frame's sound and palette */
    start_events();
    mix(BUF_L(st->cur ^ 1), BUF_R(st->cur ^ 1));   /* plays next frame */
    st->cur ^= 1;
    st->frame++;   /* levels for the frame about to be shown */
    compute_levels();
    st->frame--;
    build_palette(pal);
  }
  /* silence and stop everything the boot screen used */
  DMA1CNT = 0;
  DMA2CNT = 0;
  TM0CNT = 0;
  SOUNDCNT_H = 0x8800;   /* reset both FIFOs */
  SOUNDCNT_X = 0;
}

/* The compiler may emit calls to these. */
void *memset(void *d, int c, unsigned n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }
void *memcpy(void *d, const void *s, unsigned n) { u8 *p = d; const u8 *q = s; while (n--) *p++ = *q++; return d; }

/* -Os turns divisions by constants into library calls; a small shift-and-subtract divider. */
typedef struct { u32 q, r; } UDivMod;
static UDivMod udivmod(u32 n, u32 d) {
  UDivMod res = {0, 0};
  if (!d) return res;
  for (int i = 31; i >= 0; i--) {
    res.r = (res.r << 1) | ((n >> i) & 1);
    if (res.r >= d) { res.r -= d; res.q |= 1u << i; }
  }
  return res;
}
u32 __aeabi_uidiv(u32 n, u32 d) { return udivmod(n, d).q; }
s32 __aeabi_idiv(s32 n, s32 d) {
  u32 q = udivmod(n < 0 ? -(u32)n : (u32)n, d < 0 ? -(u32)d : (u32)d).q;
  return ((n < 0) != (d < 0)) ? -(s32)q : (s32)q;
}
/* __aeabi_uidivmod returns the quotient in r0 and the remainder in r1. */
__attribute__((naked)) void __aeabi_uidivmod(void) {
  __asm__ volatile(
      "push {r0, r1, lr}\n"
      "bl __aeabi_uidiv\n"
      "pop {r1, r2, lr}\n"     /* r1 = n, r2 = d */
      "mul r3, r0, r2\n"
      "sub r1, r1, r3\n"
      "bx lr\n");
}
