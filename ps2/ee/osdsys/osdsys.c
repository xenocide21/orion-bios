/* Orion PS2 BIOS - OSDSYS: the Orion boot screen.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Same design and timing as the other Orion BIOSes: seven stars light up
 * one by one, the constellation lines draw in, the ORION wordmark lands,
 * then the URL and a shine. Drawn with the GS at 640x448 (NTSC,
 * interlaced, frame mode) with two frame buffers. Pictures come from
 * osd_assets.h (gen_osd.py). */
#include "osd_assets.h"
#include "card.h"
#include "cardmgr.h"

typedef unsigned int u32;
typedef unsigned long long u64;
typedef unsigned short u16;
typedef unsigned char u8;

/* ---- syscalls ------------------------------------------------------------ */
static inline int sc3(int n, u32 a, u32 b, u32 c)
{
	register u32 v1 __asm__("$3") = n, a0 __asm__("$4") = a, a1 __asm__("$5") = b, a2 __asm__("$6") = c;
	register int v0 __asm__("$2");
	__asm__ volatile("syscall\n\tnop" : "=r"(v0) : "r"(v1), "r"(a0), "r"(a1), "r"(a2) : "memory");
	return v0;
}
#define SetGsCrt(i, m, f) sc3(2, (i), (m), (f))
#define FlushCache(m) sc3(100, (m), 0, 0)
#define LoadExecPS2(path) sc3(6, (u32)(path), 0, 0)
#define SetOsdConfigParam(p) sc3(0x4A, (u32)(p), 0, 0)
#define SetOsdConfigParam2(p, n, o) sc3(0x6E, (u32)(p), (n), (o))

static void puts_sio(const char *s)
{
	while (*s) {
		if (*s == '\n')
			*(volatile u8 *)0xB000F180 = '\r';
		*(volatile u8 *)0xB000F180 = (u8)*s++;
	}
}

/* ---- GS ------------------------------------------------------------------ */
#define GSPRIV(a) (*(volatile u64 *)(0xB2000000 + (a)))
#define GS_CSR (*(volatile u64 *)0xB2001000)
#define D2_CHCR (*(volatile u32 *)0xB000A000)
#define D2_MADR (*(volatile u32 *)0xB000A010)
#define D2_QWC  (*(volatile u32 *)0xB000A020)

enum { PRIM = 0x00, RGBAQ = 0x01, UV = 0x03, XYZ2 = 0x05, TEX0_1 = 0x06, CLAMP_1 = 0x08,
       XYOFFSET_1 = 0x18, PRMODECONT = 0x1A, TEX1_1 = 0x14, SCISSOR_1 = 0x40, ALPHA_1 = 0x42,
       DTHE = 0x45, TEST_1 = 0x47, FRAME_1 = 0x4C, ZBUF_1 = 0x4E, BITBLTBUF = 0x50,
       COLCLAMP = 0x46, TRXPOS = 0x51, TRXREG = 0x52, TRXDIR = 0x53, TEXFLUSH = 0x3F };

#define FB_W 640
#define FB_H 448
#define FBP0 0
#define FBP1 140
/* textures (block addresses, page aligned) */
#define TBP_BIG   8960
#define TBP_SMALL 9024
#define TBP_TITLE 9056
#define TBP_URL   9440
#define TBP_HAZE  9600
#define TBP_MSG   9664             /* prompt lines, a page-aligned slot each */

#define PKT_QW 8192
static u64 pkt[2][PKT_QW * 2] __attribute__((aligned(64)));
static u64 *pp;               /* write pointer */
static u64 *ptag;             /* current A+D GIF tag */
static int pbuf;

int printf(const char *fmt, ...);
#define GIF_STAT (*(volatile u32 *)0xB0003020)
#define D_CTRL_R (*(volatile u32 *)0xB000E000)
#define D_ENABLER_R (*(volatile u32 *)0xB000F520)

/* Waits are bounded: if the hardware never answers, say so once on the
 * console and carry on, rather than leaving a black screen. */
static int gif_stuck_noted;
static void gif_wait(void)
{
	u32 n = 0;
	while (D2_CHCR & 0x100) {
		if (++n == 20000000) {
			if (!gif_stuck_noted) {
				gif_stuck_noted = 1;
				printf("# OSDSYS: GIF DMA not finishing: CHCR %x MADR %x QWC %x GIF_STAT %x D_CTRL %x D_ENABLER %x\n",
				       D2_CHCR, D2_MADR, D2_QWC, GIF_STAT, D_CTRL_R, D_ENABLER_R);
			}
			break;
		}
	}
}
static void gif_dma(const void *p, u32 qwc)
{
	gif_wait();
	D2_MADR = (u32)p & 0x0FFFFFFF;
	D2_QWC = qwc;
	D2_CHCR = 0x101;
}

static void pk_begin(void)
{
	pp = pkt[pbuf];
	ptag = pp;
	pp += 2;
}
static void ad(int reg, u64 v)
{
	pp[0] = v;
	pp[1] = (u64)reg;
	pp += 2;
}
static void pk_send(void)
{
	u32 qwc = (u32)(pp - pkt[pbuf]) / 2;
	ptag[0] = (u64)(qwc - 1) | (1ull << 15) | (1ull << 60);   /* NLOOP, EOP, NREG=1 */
	ptag[1] = 0xE;                                              /* A+D */
	FlushCache(0);
	gif_dma(pkt[pbuf], qwc);
	gif_wait();
	pbuf ^= 1;
}

static void upload(u32 tbp, u32 tbw, u32 w, u32 h, const u32 *data)
{
	u32 qwc = w * h / 4, done = 0;
	pk_begin();
	ad(BITBLTBUF, ((u64)tbp << 32) | ((u64)tbw << 48));
	ad(TRXPOS, 0);
	ad(TRXREG, (u64)w | ((u64)h << 32));
	ad(TRXDIR, 0);
	pk_send();
	while (done < qwc) {
		u32 n = qwc - done > 0x7FF0 ? 0x7FF0 : qwc - done;
		u64 *t = pkt[pbuf];
		t[0] = (u64)n | (2ull << 58) | ((done + n == qwc) ? (1ull << 15) : 0);   /* IMAGE */
		t[1] = 0;
		FlushCache(0);
		gif_dma(t, 1);
		gif_wait();
		gif_dma(data + done * 4, n);
		gif_wait();
		done += n;
	}
}

static u32 ilog2up(u32 v)
{
	u32 n = 0;
	while ((1u << n) < v)
		n++;
	return n;
}
static u64 tex0(u32 tbp, u32 tbw, u32 w, u32 h)
{
	return (u64)tbp | ((u64)tbw << 14) | ((u64)ilog2up(w) << 26) | ((u64)ilog2up(h) << 30) |
	       (1ull << 34);   /* PSMCT32, RGBA, modulate */
}

static u64 rgba(u32 r, u32 g, u32 b, u32 a)
{
	return (u64)(r > 255 ? 255 : r) | ((u64)(g > 255 ? 255 : g) << 8) |
	       ((u64)(b > 255 ? 255 : b) << 16) | ((u64)(a > 128 ? 128 : a) << 24) | (0x3F800000ull << 32);
}
static u64 xy(int x16, int y16) { return (u64)(x16 & 0xFFFF) | ((u64)(y16 & 0xFFFF) << 16); }
static u64 uv(int u16, int v16) { return (u64)(u16 & 0x3FFF) | ((u64)(v16 & 0x3FFF) << 16); }

#define ALPHA_BLEND 0x44ull           /* (Cs - Cd) * As + Cd */
#define ALPHA_ADD   0x48ull           /* Cs * As + Cd */

/* textured sprite: screen rect (x,y,w,h in 1/16 px), texture rect in texels */
static void tsprite(u64 t0, int x, int y, int w, int h, int u0, int v0, int u1, int v1, u64 col)
{
	ad(TEX0_1, t0);
	ad(PRIM, 6 | 0x10 | 0x40 | 0x100);         /* sprite, textured, blended, UV */
	ad(RGBAQ, col);
	ad(UV, uv(u0 * 16, v0 * 16));
	ad(XYZ2, xy(x, y));
	ad(UV, uv(u1 * 16, v1 * 16));
	ad(XYZ2, xy(x + w, y + h));
}
static void rect(int x, int y, int w, int h, u64 col, int blend)
{
	ad(PRIM, 6 | (blend ? 0x40 : 0));
	ad(RGBAQ, col);
	ad(XYZ2, xy(x, y));
	ad(XYZ2, xy(x + w, y + h));
}
/* a line drawn as a thin quad, coordinates in 1/16 px */
static void quadline(int x0, int y0, int x1, int y1, int half16, u64 col)
{
	int dx = x1 - x0, dy = y1 - y0;
	int ax = dx < 0 ? -dx : dx, ay = dy < 0 ? -dy : dy;
	int len = ax > ay ? ax + ay / 2 : ay + ax / 2;   /* cheap length */
	int nx, ny;
	if (len == 0)
		return;
	nx = -dy * half16 / len;
	ny = dx * half16 / len;
	ad(PRIM, 4 | 0x40);                             /* triangle strip, blended */
	ad(RGBAQ, col);
	ad(XYZ2, xy(x0 + nx, y0 + ny));
	ad(XYZ2, xy(x0 - nx, y0 - ny));
	ad(XYZ2, xy(x1 + nx, y1 + ny));
	ad(XYZ2, xy(x1 - nx, y1 - ny));
}

/* ---- text (memory card screen): the font atlas from gen_osd.py ------------- */
static u32 font_tbp;
static int glyph_of(int c)
{
	c &= 0xFF;
	return (c >= 1 && c <= 8) || (c >= 32 && c < 127) ? c : '?';
}
static int text_w(const char *s)
{
	int w = 0;
	while (*s)
		w += font_adv[glyph_of(*s++)];
	return w;
}
/* draws s at (x, y) (pixels, top left), cut to maxw with "..." when longer;
 * returns the x where it ended */
static int text(int x, int y, const char *s, u64 col, int maxw)
{
	int w = text_w(s), cut = maxw > 0 && w > maxw, lim = cut ? maxw - 3 * font_adv['.'] : 0x7FFF;
	ad(TEX1_1, 0);                                   /* nearest: sharp glyphs */
	ad(TEX0_1, tex0(font_tbp, 8, 512, FONT_TH));
	ad(PRIM, 6 | 0x10 | 0x40 | 0x100);
	ad(RGBAQ, col);
	for (;;) {
		int c, u, v;
		if (!*s) {
			if (!cut)
				break;
			s = "...";
			cut = 0;
			lim = 0x7FFF;
		}
		c = glyph_of(*s);
		if (x + font_adv[c] > lim && cut) {
			s = "";
			continue;
		}
		s++;
		u = (c % FONT_PER_ROW) * FONT_CW;
		v = (c / FONT_PER_ROW) * FONT_CH;
		ad(UV, uv(u * 16, v * 16));
		ad(XYZ2, xy(x * 16, y * 16));
		ad(UV, uv((u + FONT_CW) * 16, (v + FONT_CH) * 16));
		ad(XYZ2, xy((x + FONT_CW) * 16, (y + FONT_CH) * 16));
		x += font_adv[c];
	}
	ad(TEX1_1, 0x60);
	return x;
}
static void text_c(int y, const char *s, u64 col)  /* centred */
{
	text((640 - text_w(s)) / 2, y, s, col, 0);
}
static void text_r(int xr, int y, const char *s, u64 col)  /* right-aligned at xr */
{
	text(xr - text_w(s), y, s, col, 0);
}

static int vsync_stuck_noted;
static void wait_vsync(void)
{
	u32 n = 0;
	GS_CSR = 8;
	while (!(GS_CSR & 8)) {
		if (++n == 20000000) {
			if (!vsync_stuck_noted) {
				u64 csr = GS_CSR;
				vsync_stuck_noted = 1;
				printf("# OSDSYS: no vsync seen in GS CSR (%x %x)\n", (u32)(csr >> 32), (u32)csr);
			}
			break;
		}
	}
}

/* ---- animation ------------------------------------------------------------- */
static u32 rng = 0x0b100b10;
static u32 rnd(void)
{
	rng ^= rng << 13;
	rng ^= rng >> 17;
	rng ^= rng << 5;
	return rng;
}
static const u8 sine64[64] = {
	64, 70, 76, 82, 88, 94, 99, 104, 108, 113, 116, 119, 122, 124, 126, 127,
	127, 127, 126, 124, 122, 119, 116, 113, 108, 104, 99, 94, 88, 82, 76, 70,
	64, 58, 52, 46, 40, 34, 29, 24, 20, 15, 12, 9, 6, 4, 2, 1,
	1, 1, 2, 4, 6, 9, 12, 15, 20, 24, 29, 34, 40, 46, 52, 58 };

/* star brightness 0..160 at frame f (lit at s): fast rise, overshoot, settle */
static int star_level(int f, int s, int i)
{
	int t = f - s, l;
	if (t < 0)
		return 0;
	if (t < 6)
		l = t * 160 / 6;
	else if (t < 30)
		l = 160 - (t - 6) * 40 / 24;
	else
		l = 120 + (sine64[(f + i * 23) & 63] - 64) / 8;
	return l;
}

/* ---- region / language menu ---------------------------------------------------
 * Shown once the boot screen has played. Region 0 is "Auto": taken from the
 * disc's serial when it boots. The choice reaches the game two ways:
 *  - the OSD configuration (language, time zone) games read with
 *    GetOsdConfigParam, set here with SetOsdConfigParam;
 *  - rom0:ROMVER's region letter: one of the top four bits of the SIF MSFLG
 *    register tells ROMDRV (IOP) which ROMVER_x to hand out. */
enum { REG_AUTO, REG_USA, REG_EUROPE, REG_JAPAN, REG_ASIA };
static const char region_letter[NUM_REGIONS] = { 'A', 'A', 'E', 'J', 'H' };
static const short region_tz[NUM_REGIONS] = { -300, -300, 60, 540, 480 };   /* minutes from UTC */
/* ConfigParam2 byte 1: daylight saving (bit 4), 12-hour clock (bit 5), date order (bits 6-7:
 * 0 YYYY/MM/DD, 1 MM/DD/YYYY, 2 DD/MM/YYYY) */
static const u8 region_fmt[NUM_REGIONS] = { 1 << 6 | 1 << 5, 1 << 6 | 1 << 5, 2 << 6, 0, 0 };
/* LANG_NAMES order (gen_osd.py) -> OSD language codes */
static const u8 lang_code[NUM_LANGS] = { 1, 2, 4, 3, 5, 6, 7, 0 };
static const char *const region_name[NUM_REGIONS] = { "auto", "USA", "Europe", "Japan", "Asia" };
static int menu_on, menu_row, menu_region, menu_lang;
static u32 menu_tbp[NUM_MENU];

static void draw_menu_line(int m, int y, int bright)
{
	int c = bright ? 128 : 64;
	tsprite(tex0(menu_tbp[m], menu_w[m] / 64, menu_w[m], MENU_H), ((640 - menu_vis[m]) / 2) * 16, y * 16,
	        menu_vis[m] * 16, MENU_H * 16, 0, 0, menu_vis[m], MENU_H, rgba(c, c, c + 8, 128));
}

/* the disc's region from its serial (cdrom0:\SLES_525.41;1 -> Europe) */
static int region_from_path(const char *path)
{
	const char *n = path, *p;
	char c[4];
	int i;
	for (p = path; *p; p++)
		if (*p == '\\' || *p == '/' || *p == ':')
			n = p + 1;
	for (i = 0; i < 4; i++) {
		c[i] = n[i];
		if (c[i] >= 'a' && c[i] <= 'z')
			c[i] -= 32;
		if (!c[i])
			return REG_USA;
	}
	if (c[0] == 'S' && c[2] == 'E' && (c[1] == 'L' || c[1] == 'C'))
		return REG_EUROPE;                                  /* SLES SCES SLED SCED */
	if (c[0] == 'S' && c[2] == 'P' && (c[1] == 'L' || c[1] == 'C'))
		return REG_JAPAN;                                   /* SLPS SLPM SCPS SCPM */
	if (c[0] == 'S' && (c[2] == 'A' || c[2] == 'K' || c[2] == 'C') && (c[1] == 'L' || c[1] == 'C') && c[3] != 'S')
		return REG_ASIA;                                    /* SLAJ SCAJ SLKA SCKA SCCS */
	if (c[0] == 'S' && c[1] == 'C' && c[2] == 'C')
		return REG_ASIA;
	return REG_USA;                                         /* SLUS SCUS and the rest */
}

static void apply_region(const char *path)
{
	int r = menu_region == REG_AUTO ? region_from_path(path) : menu_region;
	int l = lang_code[menu_lang];
	u32 cfg = (l ? 1u : 0u) << 4                            /* japLanguage: 1 = not Japanese */
	          | 2u << 13                                    /* version: extended languages */
	          | (u32)l << 16                                /* language */
	          | ((u32)region_tz[r] & 0x7FF) << 21;          /* time zone */
	static u32 cfg_word;
	cfg_word = cfg;
	SetOsdConfigParam(&cfg_word);
	/* ConfigParam2: format byte, version 2, and the full language code */
	{
		static u8 cfg2[4];
		cfg2[0] = 0;
		cfg2[1] = region_fmt[r];
		cfg2[2] = 2;
		cfg2[3] = (u8)l;
		SetOsdConfigParam2(cfg2, 4, 0);
	}
	/* ROMVER region for ROMDRV: bit 28 + (A, E, J, H) */
	{
		static const char order[4] = { 'A', 'E', 'J', 'H' };
		int b;
		for (b = 0; b < 4; b++)
			if (order[b] == region_letter[r])
				*(volatile u32 *)0xB000F220 = 1u << (28 + b);   /* MSFLG: EE writes set bits */
	}
	printf("# OSDSYS: region %s%s (ROMVER %c), language %d, config %x, date/time %x\n", region_name[r],
	       menu_region == REG_AUTO ? " (from the disc)" : "", region_letter[r], l, cfg, region_fmt[r]);
}

/* ---- memory card screen ------------------------------------------------------
 * Opened by holding SELECT while the boot screen plays (or pressing it in the
 * region menu or while waiting for a disc), and by itself when there is no
 * disc. Lists the saves on each card; copy, move, delete, format. */
int disc_find_boot(char *path, int size);
int snprintf(char *buf, unsigned int n, const char *fmt, ...);

enum { CM_LIST, CM_OPTIONS, CM_CONFIRM, CM_BUSY, CM_MESSAGE };
enum { CF_DELETE, CF_REPLACE_COPY, CF_REPLACE_MOVE, CF_FORMAT1, CF_FORMAT2 };
enum { RET_MENU, RET_DISC };
#define PAD_SELECT 0x0001
#define PAD_START 0x0008
#define PAD_UP 0x0010
#define PAD_RIGHT 0x0020
#define PAD_DOWN 0x0040
#define PAD_LEFT 0x0080
#define PAD_L1 0x0400
#define PAD_R1 0x0800
#define PAD_TRIANGLE 0x1000
#define PAD_CIRCLE 0x2000
#define PAD_CROSS 0x4000
#define PAD_SQUARE 0x8000
#define CM_ROWS 10
#define CM_ROW_H 26
#define CM_LIST_Y 128

static int cm_on, cm_ret, cm_slot, cm_mode, cm_opt, cm_confirm, cm_busy_op, cm_msg_until;
static int cm_sel[2], cm_top[2];
static char cm_msg[2][96];
static char cm_disc[256];           /* a disc that turned up while the screen was open */
static int cm_disc_tick;

static u64 c_white, c_dim, c_gold, c_cross, c_circle, c_tri, c_sq, c_red, c_green;
static void cm_colours(void)
{
	c_white = rgba(235, 238, 255, 128);
	c_dim = rgba(140, 150, 185, 128);
	c_gold = rgba(255, 214, 120, 128);
	c_cross = rgba(120, 170, 255, 128);
	c_circle = rgba(255, 110, 110, 128);
	c_tri = rgba(90, 220, 170, 128);
	c_sq = rgba(240, 140, 220, 128);
	c_red = rgba(255, 150, 150, 128);
	c_green = rgba(150, 240, 160, 128);
}

static void cm_message(const char *a, const char *b, int f, int frames)
{
	snprintf(cm_msg[0], sizeof(cm_msg[0]), "%s", a ? a : "");
	snprintf(cm_msg[1], sizeof(cm_msg[1]), "%s", b ? b : "");
	cm_mode = CM_MESSAGE;
	cm_msg_until = f + frames;
}

static void cm_open(int ret)
{
	cm_on = 1;
	cm_ret = ret;
	cm_mode = CM_LIST;
	cm_disc[0] = 0;
	cm_disc_tick = 0;
	if (cm_ready() && !cm_busy())
		cm_start(CMOP_REFRESH, cm_slot, 0, 0);
	printf("# OSDSYS: memory card screen opened\n");
}

static void cm_clamp(void)
{
	cm_slot_t *c = &cm_slots[cm_slot];
	int n = c->state == CMS_OK ? c->nsaves : 0, *sel = &cm_sel[cm_slot], *top = &cm_top[cm_slot];
	if (*sel >= n)
		*sel = n - 1;
	if (*sel < 0)
		*sel = 0;
	if (*sel < *top)
		*top = *sel;
	if (*sel >= *top + CM_ROWS)
		*top = *sel - CM_ROWS + 1;
	if (*top < 0)
		*top = 0;
}

static const char *cm_state_text(const cm_slot_t *c)
{
	switch (c->state) {
	case CMS_NONE: return "No memory card";
	case CMS_UNFORMATTED: return "Not formatted";
	case CMS_PS1: return "PlayStation memory card (not supported here)";
	case CMS_ERROR: return "Can't read this card";
	case CMS_NODRIVER: return "The memory card driver isn't answering";
	case CMS_OK: return 0;
	default: return "Reading...";
	}
}

/* start a copy or move after the checks; returns 1 if it started */
static int cm_try_copy(int move, int replace, int f)
{
	static char a[96];
	cm_slot_t *c = &cm_slots[cm_slot], *d = &cm_slots[cm_slot ^ 1];
	cm_save_t *sv = &c->saves[cm_sel[cm_slot]];
	if (sv->prot) {
		cm_message("This save can't be copied:", "the game marked it as copy-protected.", f, 240);
		return 0;
	}
	if (d->state != CMS_OK) {
		snprintf(a, sizeof(a), "There's no formatted memory card in slot %d.", (cm_slot ^ 1) + 1);
		cm_message(a, 0, f, 180);
		return 0;
	}
	if (!replace && cm_find(cm_slot ^ 1, sv->dir) >= 0) {
		cm_mode = CM_CONFIRM;
		cm_confirm = move ? CF_REPLACE_MOVE : CF_REPLACE_COPY;
		return 0;
	}
	{
		int have = d->free_kb, old = cm_find(cm_slot ^ 1, sv->dir);
		if (old >= 0)
			have += (int)d->saves[old].kb;
		if (have < (int)sv->kb + 1) {
			static char b[96];
			snprintf(a, sizeof(a), "Not enough space in slot %d.", (cm_slot ^ 1) + 1);
			snprintf(b, sizeof(b), "This save needs %u KB; the card has %d KB free.", sv->kb, d->free_kb);
			cm_message(a, b, f, 240);
			return 0;
		}
	}
	cm_busy_op = move ? CMOP_MOVE : CMOP_COPY;
	cm_start(cm_busy_op, cm_slot, cm_sel[cm_slot], replace);
	cm_mode = CM_BUSY;
	return 1;
}

/* one frame of input; returns 1 when the screen closes */
static int cm_input(unsigned int now, unsigned int hit, int f)
{
	static int hold, hold_since;
	cm_slot_t *c = &cm_slots[cm_slot];
	int n = c->state == CMS_OK ? c->nsaves : 0;
	/* up/down repeat while held */
	if (now & (PAD_UP | PAD_DOWN)) {
		if (!hold) {
			hold = 1;
			hold_since = f;
		} else if (f - hold_since > 18 && (f - hold_since) % 4 == 0)
			hit |= now & (PAD_UP | PAD_DOWN);
	} else
		hold = 0;

	switch (cm_mode) {
	case CM_LIST:
		if (hit & PAD_UP)
			cm_sel[cm_slot]--;
		if (hit & PAD_DOWN)
			cm_sel[cm_slot]++;
		if ((hit & (PAD_LEFT | PAD_RIGHT | PAD_L1 | PAD_R1)) && !cm_busy()) {
			cm_slot ^= 1;
			cm_start(CMOP_REFRESH, cm_slot, 0, 0);
		}
		if ((hit & PAD_SQUARE) && !cm_busy())
			cm_start(CMOP_REFRESH, cm_slot, 0, 0);
		if ((hit & PAD_CROSS) && n > 0 && !cm_busy()) {
			cm_mode = CM_OPTIONS;
			cm_opt = 0;
		}
		if ((hit & PAD_TRIANGLE) && !cm_busy() && (c->state == CMS_OK || c->state == CMS_UNFORMATTED)) {
			cm_mode = CM_CONFIRM;
			cm_confirm = CF_FORMAT1;
		}
		if (hit & (PAD_START | PAD_CIRCLE))
			return !cm_busy();
		cm_clamp();
		break;
	case CM_OPTIONS:
		if (hit & PAD_UP)
			cm_opt = (cm_opt + 3) % 4;
		if (hit & PAD_DOWN)
			cm_opt = (cm_opt + 1) % 4;
		if (hit & PAD_CIRCLE)
			cm_mode = CM_LIST;
		if (hit & PAD_CROSS) {
			if (cm_opt == 0 || cm_opt == 1)
				cm_try_copy(cm_opt == 1, 0, f);
			else if (cm_opt == 2) {
				cm_mode = CM_CONFIRM;
				cm_confirm = CF_DELETE;
			} else
				cm_mode = CM_LIST;
		}
		break;
	case CM_CONFIRM:
		if (hit & PAD_CIRCLE)
			cm_mode = CM_LIST;
		else if (hit & PAD_CROSS) {
			if (cm_confirm == CF_DELETE) {
				cm_busy_op = CMOP_DELETE;
				cm_start(CMOP_DELETE, cm_slot, cm_sel[cm_slot], 0);
				cm_mode = CM_BUSY;
			} else if (cm_confirm == CF_REPLACE_COPY || cm_confirm == CF_REPLACE_MOVE) {
				cm_try_copy(cm_confirm == CF_REPLACE_MOVE, 1, f);
			} else if (cm_confirm == CF_FORMAT1) {
				cm_confirm = CF_FORMAT2;
			} else {
				cm_busy_op = CMOP_FORMAT;
				cm_start(CMOP_FORMAT, cm_slot, 0, 0);
				cm_mode = CM_BUSY;
			}
		}
		break;
	case CM_BUSY:
		if (!cm_busy()) {
			static const char *done[] = { 0, 0, "Deleted.", "Copied.", "Moved.", "Formatted." };
			int r = cm_result();
			if (r == CMR_OK)
				cm_message(done[cm_busy_op], 0, f, 90);
			else if (r == CMR_NOSPACE)
				cm_message("Not enough space on the other card.", 0, f, 180);
			else if (r == CMR_NOCARD)
				cm_message("The other card isn't there any more.", 0, f, 180);
			else if (r == CMR_PROTECTED)
				cm_message("This save is copy-protected.", 0, f, 180);
			else
				cm_message("That didn't work.", "The card may be full, damaged or removed.", f, 240);
			printf("# OSDSYS: card operation %d: result %d\n", cm_busy_op, r);
			cm_clamp();
		}
		break;
	case CM_MESSAGE:
		if ((hit & (PAD_CROSS | PAD_CIRCLE | PAD_START)) || f >= cm_msg_until)
			cm_mode = CM_LIST;
		break;
	}
	return 0;
}

static void cm_panel(int x, int y, int w, int h)
{
	rect(x * 16, y * 16, w * 16, h * 16, rgba(10, 14, 34, 110), 1);
	rect(x * 16, y * 16, w * 16, 2 * 16, rgba(255, 170, 90, 70), 1);
}
static void cm_popup(int x, int y, int w, int h)     /* solid, with a border: over the list */
{
	rect((x - 2) * 16, (y - 2) * 16, (w + 4) * 16, (h + 4) * 16, rgba(255, 170, 90, 90), 1);
	rect(x * 16, y * 16, w * 16, h * 16, rgba(22, 26, 56, 128), 0);
}

static void cm_draw(int f)
{
	static char line[128];
	cm_slot_t *c = &cm_slots[cm_slot];
	const char *st = cm_ready() ? cm_state_text(c) : "Checking the memory cards...";
	int i, x;

	cm_panel(24, 26, 592, 396);
	text(44, 36, "Memory Cards", c_gold, 0);
	/* slot tabs */
	for (i = 0; i < 2; i++) {
		int tx = 400 + i * 104;
		snprintf(line, sizeof(line), "Slot %d", i + 1);
		if (i == cm_slot)
			rect(tx * 16, 34 * 16, 96 * 16, 28 * 16, rgba(255, 170, 90, 50), 1);
		text(tx + (96 - text_w(line)) / 2, 36, line, i == cm_slot ? c_white : c_dim, 0);
	}
	/* card line */
	if (st)
		text(44, 74, st, c_dim, 540);
	else {
		snprintf(line, sizeof(line), "PS2 memory card  -  %d KB free  -  %d save%s", c->free_kb, c->nsaves,
		         c->nsaves == 1 ? "" : "s");
		text(44, 74, line, c_dim, 540);
	}
	rect(44 * 16, 104 * 16, 552 * 16, 1 * 16, rgba(140, 150, 185, 60), 1);
	/* the list */
	if (!st) {
		if (!c->nsaves)
			text_c(CM_LIST_Y + 60, "No saves on this card", c_dim);
		for (i = 0; i < CM_ROWS; i++) {
			int k = cm_top[cm_slot] + i, y = CM_LIST_Y + i * CM_ROW_H;
			cm_save_t *sv;
			if (k >= c->nsaves)
				break;
			sv = &c->saves[k];
			if (k == cm_sel[cm_slot] && cm_mode != CM_BUSY)
				rect(36 * 16, (y - 2) * 16, 568 * 16, (CM_ROW_H - 2) * 16,
				     rgba(255, 170, 90, 30 + (sine64[(f * 2) & 63] >> 3)), 1);
			text(48, y, sv->title, k == cm_sel[cm_slot] ? c_white : rgba(205, 210, 235, 128), 340);
			if (sv->prot)
				text(394, y, "\x04", c_sq, 0);           /* square: copy-protected */
			snprintf(line, sizeof(line), "%u KB", sv->kb);
			text_r(486, y, line, c_dim);
			if (sv->year)
				snprintf(line, sizeof(line), "%04u-%02u-%02u", sv->year, sv->month, sv->day);
			else
				line[0] = 0;
			text_r(596, y, line, c_dim);
		}
		if (cm_top[cm_slot] > 0)
			text(604, CM_LIST_Y - 4, "\x05", c_dim, 0);
		if (cm_top[cm_slot] + CM_ROWS < c->nsaves)
			text(604, CM_LIST_Y + CM_ROWS * CM_ROW_H - 20, "\x06", c_dim, 0);
	}
	/* footer: the buttons */
	x = 44;
	x = text(x, 392, "\x01", c_cross, 0);
	x = text(x + 4, 392, "options   ", c_white, 0);
	x = text(x, 392, "\x03", c_tri, 0);
	x = text(x + 4, 392, "format   ", c_white, 0);
	x = text(x, 392, "\x04", c_sq, 0);
	x = text(x + 4, 392, "re-read   ", c_white, 0);
	x = text(x, 392, "\x07\x08", c_cross, 0);
	x = text(x + 4, 392, "card   ", c_white, 0);
	x = text(x, 392, "\x02", c_circle, 0);
	text(x + 4, 392, cm_ret == RET_MENU ? "back" : "done", c_white, 0);
	if (cm_disc[0])
		text_c(430, "A disc is in the drive: close this screen to play it", c_gold);

	/* pop-ups */
	if (cm_mode == CM_OPTIONS) {
		static const char *opt[4] = { "Copy to slot %d", "Move to slot %d", "Delete", "Cancel" };
		cm_save_t *sv = &c->saves[cm_sel[cm_slot]];
		cm_popup(150, 150, 340, 176);
		text(170, 162, sv->title, c_gold, 300);
		for (i = 0; i < 4; i++) {
			int y = 200 + i * 28;
			snprintf(line, sizeof(line), opt[i], (cm_slot ^ 1) + 1);
			if (i == cm_opt)
				rect(162 * 16, (y - 2) * 16, 316 * 16, 26 * 16, rgba(255, 170, 90, 45), 1);
			text(180, y, line, (i < 2 && sv->prot) ? c_dim : (i == cm_opt ? c_white : rgba(205, 210, 235, 128)), 0);
			if (i < 2 && sv->prot)
				text(330, y, "(copy-protected)", c_dim, 0);
		}
	} else if (cm_mode == CM_CONFIRM) {
		static char a[128], b[128];
		cm_save_t *sv = &c->saves[cm_sel[cm_slot]];
		const char *yes = "yes";
		switch (cm_confirm) {
		case CF_DELETE:
			snprintf(a, sizeof(a), "Delete this save from slot %d?", cm_slot + 1);
			snprintf(b, sizeof(b), "%s", sv->title);
			yes = "delete";
			break;
		case CF_REPLACE_COPY:
		case CF_REPLACE_MOVE:
			snprintf(a, sizeof(a), "Slot %d already has this save.", (cm_slot ^ 1) + 1);
			snprintf(b, sizeof(b), "Replace it with the one from slot %d?", cm_slot + 1);
			yes = "replace";
			break;
		case CF_FORMAT1:
			snprintf(a, sizeof(a), "Format the memory card in slot %d?", cm_slot + 1);
			snprintf(b, sizeof(b), "Every save on it will be erased.");
			yes = "continue";
			break;
		default:
			snprintf(a, sizeof(a), "Are you sure? This can't be undone.");
			snprintf(b, sizeof(b), "All saves on slot %d will be gone.", cm_slot + 1);
			yes = "format";
			break;
		}
		cm_popup(90, 160, 460, 140);
		text_c(176, a, cm_confirm == CF_FORMAT2 ? c_red : c_white);
		text(110 + (420 - (text_w(b) > 420 ? 420 : text_w(b))) / 2, 206, b, c_gold, 420);
		x = (640 - text_w("\x01  ") - text_w(yes) - text_w("      \x02  no")) / 2;
		x = text(x, 254, "\x01", c_cross, 0);
		x = text(x + 6, 254, yes, c_white, 0);
		x = text(x + 30, 254, "\x02", c_circle, 0);
		text(x + 6, 254, "no", c_white, 0);
	} else if (cm_mode == CM_BUSY) {
		static const char *what[] = { 0, "Reading...", "Deleting...", "Copying...", "Moving...", "Formatting..." };
		cm_popup(150, 180, 340, 92);
		if (cm_busy_op == CMOP_COPY || cm_busy_op == CMOP_MOVE) {
			int p = cm_progress();
			snprintf(line, sizeof(line), "%s %d%%", what[cm_busy_op], p);
			text_c(196, line, c_white);
			rect(180 * 16, 236 * 16, 280 * 16, 12 * 16, rgba(60, 70, 110, 100), 1);
			rect(180 * 16, 236 * 16, 280 * p * 16 / 100, 12 * 16, rgba(255, 170, 90, 110), 1);
		} else {
			text_c(206, what[cm_busy_op], c_white);
		}
	} else if (cm_mode == CM_MESSAGE) {
		cm_popup(90, 180, 460, cm_msg[1][0] ? 92 : 64);
		text_c(198, cm_msg[0], c_white);
		if (cm_msg[1][0])
			text_c(228, cm_msg[1], c_dim);
	}
}

/* memory card prompt: which message lines to show (-1: none, URL shown) */
static int card_line[2] = { -1, -1 };
static u32 msg_tbp[NUM_MSG];

static void draw_frame(int f, u32 fbp)
{
	int i;
	pk_begin();
	ad(FRAME_1, (u64)fbp | (10ull << 16));
	ad(XYOFFSET_1, 0);
	ad(SCISSOR_1, (639ull << 16) | (447ull << 48));
	ad(TEST_1, 0x30000);
	ad(ZBUF_1, 1ull << 32);                            /* no Z writes */
	ad(PRMODECONT, 1);
	ad(DTHE, 0);
	ad(COLCLAMP, 1);                                   /* clamp, don't wrap, bright colours */
	ad(TEX1_1, 0x60);                                  /* bilinear */
	ad(CLAMP_1, 0x5);
	ad(TEXFLUSH, 0);
	ad(ALPHA_1, ALPHA_BLEND);

	/* sky */
	rect(0, 0, FB_W * 16, FB_H * 16, rgba(SKY_R, SKY_G, SKY_B, 128), 0);

	/* dust: fades in over the first second, then twinkles */
	{
		int fade = f >= 48 ? 128 : f * 128 / 48;
		static const u8 base[4] = { 60, 95, 150, 115 };
		for (i = 0; i < NUM_DUST; i++) {
			int x = dust[i * 3], y = dust[i * 3 + 1], k = dust[i * 3 + 2];
			int lv = base[k] + (sine64[(f * (1 + (i & 3)) / 2 + i * 37) & 63] - 64) / 3;
			int a = fade * lv / 160;
			int s = k == 2 ? 3 * 16 : 2 * 16;
			rect(x * 16, y * 16, s, s, rgba(lv, lv, lv + 25, a), 1);
		}
	}

	if (cm_on && card_line[0] < 0) {                   /* the memory card screen instead */
		cm_draw(f);
		pk_send();
		return;
	}

	/* constellation lines */
	for (i = 0; i < 4; i++) {
		const u16 *l = &line_def[i * 5];
		int t = f - l[4];
		int x0 = l[0], y0 = l[1], x1, y1;
		if (t <= 0)
			continue;
		if (t > LINE_FRAMES)
			t = LINE_FRAMES;
		x1 = x0 + ((int)l[2] - x0) * t / LINE_FRAMES;
		y1 = y0 + ((int)l[3] - y0) * t / LINE_FRAMES;
		quadline(x0, y0, x1, y1, 40, rgba(170, 90, 30, 40));    /* soft edge */
		quadline(x0, y0, x1, y1, 18, rgba(190, 105, 40, 128));  /* core */
	}

	/* swell: a warm glow gathering where the wordmark will land */
	if (f >= SWELL && f < HIT + 40) {
		int a = f < HIT ? (f - SWELL) * 70 / (HIT - SWELL) : 70 - (f - HIT) * 70 / 40;
		int cx = (TX + TW / 2) * 16, cy = (TY + TH / 2) * 16;
		int w = (TW + 160) * 16, h = (TH + 90) * 16;
		ad(ALPHA_1, ALPHA_ADD);
		tsprite(tex0(TBP_HAZE, 1, 64, 64), cx - w / 2, cy - h / 2, w, h, 0, 0, 64, 64,
		        rgba(128, 128, 128, a));
		ad(ALPHA_1, ALPHA_BLEND);
	}

	/* stars */
	for (i = 0; i < 7; i++) {
		int lv = star_level(f, star_frames[i], i);
		int size = star_big[i] ? 64 : 32;
		int x = star_xy16[i * 2] - size * 8, y = star_xy16[i * 2 + 1] - size * 8;
		u64 t0 = star_big[i] ? tex0(TBP_BIG, 1, 64, 64) : tex0(TBP_SMALL, 1, 32, 32);
		if (f >= HIT && f < HIT + 24)
			lv += (HIT + 24 - f) * 4;
		if (!lv)
			continue;
		tsprite(t0, x, y, size * 16, size * 16, 0, 0, size, size,
		        rgba(128, 128, 128, lv > 128 ? 128 : lv));
		if (lv > 128) {                                      /* flare */
			ad(ALPHA_1, ALPHA_ADD);
			tsprite(t0, x, y, size * 16, size * 16, 0, 0, size, size,
			        rgba(128, 128, 128, lv - 128));
			ad(ALPHA_1, ALPHA_BLEND);
		}
	}

	/* wordmark: lands at HIT with a flash */
	if (f >= HIT) {
		u64 t0 = tex0(TBP_TITLE, 6, TW, TH);
		int t = f - HIT;
		tsprite(t0, TX * 16, TY * 16, TW * 16, TH * 16, 0, 0, TW, TH, rgba(128, 128, 128, 128));
		if (t < 20) {
			ad(ALPHA_1, ALPHA_ADD);
			tsprite(t0, TX * 16, TY * 16, TW * 16, TH * 16, 0, 0, TW, TH,
			        rgba(255, 255, 255, (20 - t) * 6));
			ad(ALPHA_1, ALPHA_BLEND);
		}
		/* shine: a bright band sweeping across the letters */
		if (f >= SHINE_AT && f < SHINE_AT + 44) {
			int band = 40;
			int bx = (f - SHINE_AT) * (TW + band) / 44 - band;
			int u0 = bx < 0 ? 0 : bx, u1 = bx + band > TW ? TW : bx + band;
			if (u1 > u0) {
				ad(ALPHA_1, ALPHA_ADD);
				tsprite(t0, (TX + u0) * 16, TY * 16, (u1 - u0) * 16, TH * 16, u0, 0, u1, TH,
				        rgba(255, 240, 200, 90));
				ad(ALPHA_1, ALPHA_BLEND);
			}
		}
	}

	/* URL, or the region menu or the memory card prompt in its place */
	if (menu_on) {
		draw_menu_line(menu_region, 358, menu_row == 0);
		draw_menu_line(NUM_REGIONS + menu_lang, 388, menu_row == 1);
		draw_menu_line(NUM_MENU - 1, 418, 1);
		text_r(620, 18, "SELECT  memory cards", c_dim);
	} else if (card_line[0] >= 0) {
		int k;
		for (k = 0; k < 2; k++) {
			int m = card_line[k];
			if (m < 0)
				continue;
			tsprite(tex0(msg_tbp[m], msg_w[m] / 64, msg_w[m], MSG_H), ((640 - msg_vis[m]) / 2) * 16,
			        (372 + k * 34) * 16, msg_vis[m] * 16, MSG_H * 16, 0, 0, msg_vis[m], MSG_H,
			        rgba(128, 128, 128, 128));
		}
	} else if (f >= URL_AT) {
		int a = f - URL_AT >= 16 ? 128 : (f - URL_AT) * 8;
		tsprite(tex0(TBP_URL, 5, UW, UH), UX * 16, UY * 16, UW * 16, UH * 16, 0, 0, UW, UH,
		        rgba(128, 128, 128, a));
		if (f >= DONE)
			text_c(418, "Insert a disc   -   SELECT  memory cards", rgba(140, 150, 185, a));
	}
	pk_send();
}

void sound_start_async(void);

/* the memory card format prompt (from the boot-time check): returns the
 * check's state; sets card_line for the screen */
static int prompt_since, result_since;
static int card_prompt(int f, unsigned int hit)
{
	int slot, st = card_state(&slot);
	card_line[0] = card_line[1] = -1;
	if (st == CARD_PROMPT) {
		card_line[0] = slot;          /* "slot N is not formatted" */
		card_line[1] = 2;             /* "Press X to format ... O to skip" */
		/* an unformatted card holds nothing to lose: with no answer
		 * (or no working controller) it is formatted after 10 s */
		if (!prompt_since)
			prompt_since = f;
		if ((hit & 0x4000) || f - prompt_since >= 600) {   /* PAD_CROSS */
			prompt_since = 0;
			card_decide(1);
		} else if (hit & 0x2000) {                        /* PAD_CIRCLE */
			prompt_since = 0;
			card_decide(2);
		}
	} else if (st == CARD_FORMATTING) {
		card_line[0] = 3;
	} else if (st == CARD_FORMATTED || st == CARD_FAILED) {
		card_line[0] = st == CARD_FORMATTED ? 4 : 5;
		if (!result_since)
			result_since = f;
		else if (f - result_since >= 120) {
			result_since = 0;
			card_decide(0);
		}
	}
	return st;
}

int main(int argc, char **argv)
{
	int f, ps1_noted = 0, disc_wait = 0, menu_since = 0, no_disc = 0, cm_want = 0, cm_auto = 0;
	unsigned int pad_prev = 0;
	(void)argc;
	(void)argv;
	puts_sio("# OSDSYS: Orion boot screen\n");
	SetGsCrt(1, 2, 0);                                 /* interlaced, NTSC, field mode (448-line buffer) */
	GSPRIV(0x00) = 0xFF25;                             /* PMODE: read circuit 1 */
	GSPRIV(0x70) = (u64)FBP0 | (10ull << 9);
	GSPRIV(0x80) = 652ull | (50ull << 12) | (3ull << 23) | (2559ull << 32) | (447ull << 44);
	GSPRIV(0xE0) = 0;

	upload(TBP_BIG, 1, 64, 64, tex_big);
	upload(TBP_SMALL, 1, 32, 32, tex_small);
	upload(TBP_HAZE, 1, 64, 64, tex_haze);
	upload(TBP_TITLE, 6, TW, TH, tex_title);
	upload(TBP_URL, 5, UW, UH, tex_url);
	{
		int m;
		u32 tbp = TBP_MSG, off = 0;
		for (m = 0; m < NUM_MSG; m++) {
			msg_tbp[m] = tbp;
			upload(tbp, msg_w[m] / 64, msg_w[m], MSG_H, tex_msg + off);
			off += msg_w[m] * MSG_H;
			tbp += (msg_w[m] / 64) * ((MSG_H + 31) / 32) * 32;
		}
		for (m = 0, off = 0; m < NUM_MENU; m++) {
			menu_tbp[m] = tbp;
			upload(tbp, menu_w[m] / 64, menu_w[m], MENU_H, tex_menu + off);
			off += menu_w[m] * MENU_H;
			tbp += (menu_w[m] / 64) * 32;
		}
		font_tbp = tbp;
		upload(font_tbp, 8, 512, FONT_TH, tex_font);
	}
	(void)rnd;
	cm_colours();
	puts_sio("# OSDSYS: textures uploaded\n");
	sound_start_async();
	puts_sio("# OSDSYS: sound load started\n");

	for (f = 0;; f++) {
		u32 back = (f & 1) ? FBP0 : FBP1;
		draw_frame(f, back);
		wait_vsync();
		GSPRIV(0x70) = (u64)back | (10ull << 9);
		cm_tick();
		if (f < 3 || f % 120 == 0)
			printf("# OSDSYS: frame %d\n", f);
		if (f == DONE)
			puts_sio("# OSDSYS: boot screen done\n");
		/* SELECT held while the boot screen plays: the memory card screen first */
		if (f < DONE && (card_buttons() & PAD_SELECT))
			cm_want = 1;
		if (f == DONE) {
			if (cm_want)
				cm_open(RET_MENU);
			else {
				menu_on = 1;
				menu_since = f;
			}
		}
		if (f < DONE)
			continue;
		{
			unsigned int now = card_buttons(), hit = now & ~pad_prev;
			int st;
			pad_prev = now;
			if (menu_on) {
				if (hit)
					menu_since = f;                   /* 10 s from the last press */
				if (hit & 0x0050)                     /* up, down */
					menu_row ^= 1;
				if (hit & 0x00A0) {                   /* right, left */
					int d = (hit & 0x0020) ? 1 : -1;
					if (menu_row == 0)
						menu_region = (menu_region + d + NUM_REGIONS) % NUM_REGIONS;
					else
						menu_lang = (menu_lang + d + NUM_LANGS) % NUM_LANGS;
				}
				if (hit & PAD_SELECT) {
					menu_on = 0;
					cm_open(RET_MENU);
					continue;
				}
				if ((hit & 0x4008) || f - menu_since >= 600) {   /* cross, start, or 10 s */
					menu_on = 0;
					printf("# OSDSYS: region choice %d, language choice %d\n", menu_region, menu_lang);
				}
				continue;
			}
			st = card_prompt(f, hit);
			if (st != CARD_DONE && st != CARD_CHECKING)
				continue;                     /* the format prompt has the controller */
			if (cm_on) {
				if (cm_input(now, hit, f)) {
					cm_on = 0;
					printf("# OSDSYS: memory card screen closed\n");
					if (cm_ret == RET_MENU) {
						menu_on = 1;
						menu_since = f;
					}
					pad_prev = now;
					continue;
				}
				/* while it's open after "no disc": watch for one */
				if (cm_ret == RET_DISC && !cm_disc[0] && !cm_busy() && ++cm_disc_tick % 120 == 60) {
					if (disc_find_boot(cm_disc, sizeof(cm_disc)) <= 0)
						cm_disc[0] = 0;
					else
						printf("# OSDSYS: a disc turned up: %s\n", cm_disc);
				}
				continue;
			}
			if (hit & PAD_SELECT) {
				cm_open(RET_DISC);
				continue;
			}
			/* the disc waits for the card check (or 10 s, should it never end) */
			if ((st == CARD_DONE || (st == CARD_CHECKING && f >= DONE + 600)) && ++disc_wait % 120 == 30) {
				static char path[256];
				int r = disc_find_boot(path, sizeof(path));
				if (r > 0) {
					puts_sio("# OSDSYS: booting ");
					puts_sio(path);
					puts_sio("\n");
					card_shutdown();
					apply_region(path);
					LoadExecPS2(path);
				} else if (r < 0 && !ps1_noted) {
					puts_sio("# OSDSYS: PlayStation 1 discs are not supported\n");
					ps1_noted = 1;
				} else if (r == 0 && ++no_disc == 2 && !cm_auto && st == CARD_DONE) {
					cm_auto = 1;                      /* no disc: open the memory card screen */
					puts_sio("# OSDSYS: no disc\n");
					cm_open(RET_DISC);
				}
			}
		}
	}
	return 0;
}
