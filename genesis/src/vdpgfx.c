/*
 * Orion-CD-Bios: main CPU graphics helpers behind the BIOS call table.
 *
 *   $2C4 LOAD_MAP, $2C8 LOAD_MAP_TEMPLATE, $2CC PLANE_FILL,
 *   $2D0 DMA_XFER, $2D4 DMA_XFER_WORD_RAM, $2EC GFX_DECOMP, $2F0 GFX_DECOMP_RAM
 *
 * Register conventions come from the megadev headers (lib/main/bios.def.h,
 * lib/main/bios.h); src/main.s holds the register glue. The decompressor
 * reads the "Nemesis" format as publicly documented by the Mega Drive
 * community (header word: bit 15 XOR mode, bits 0-14 tile count; a code
 * table of nibble/run-length/code entries ended by $FF; then an MSB-first
 * bit stream in which the 6-bit code 111111 introduces an inline 7-bit run).
 *
 * Runs from ROM: no static or global writable data. Built to
 * src/vdpgfx_gen.s by gen_brm.sh.
 *
 * MIT license, see LICENSE.
 */

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned long u32;

#define VDP_DATA (*(volatile u16 *)0xC00000)
#define VDP_DATA32 (*(volatile u32 *)0xC00000)
#define VDP_CTRL32 (*(volatile u32 *)0xC00004)

/* Decode Nemesis data at src. Rows of 8 pixels (32 bits) go to the VDP data
 * port when ram is 0, otherwise to ram. Returns the address after the data. */
const u8 *nem_decode(const u8 *src, u32 *ram)
{
	u16 tbl[256];
	u16 hdr;
	u32 rows, buf = 0, row = 0, prev = 0;
	int nbits = 0, nn = 0, i, xor_mode;
	u8 nib = 0, b;

	hdr = ((u16)src[0] << 8) | src[1];
	src += 2;
	xor_mode = (hdr & 0x8000) != 0;
	rows = (u32)(hdr & 0x7FFF) << 3;

	for (i = 0; i < 256; i++)
		tbl[i] = 0;

	b = *src++;
	while (b != 0xFF) {
		if (b & 0x80) {
			nib = b & 0x0F;
			b = *src++;
			continue;
		}
		{
			u8 cnt = ((b >> 4) & 7) + 1;
			u8 len = b & 0x0F;
			u8 code = *src++;
			if (len >= 1 && len <= 8) {
				int sh = 8 - len;
				int base = (int)code << sh;
				int n = 1 << sh;
				u16 e = (u16)(nib | (cnt << 4) | (len << 8));
				for (i = 0; i < n && base + i < 256; i++)
					tbl[base + i] = e;
			}
		}
		b = *src++;
	}

	while (rows) {
		u8 peek, n, c, l;
		while (nbits <= 24) {
			buf |= (u32)(*src++) << (24 - nbits);
			nbits += 8;
		}
		peek = (u8)(buf >> 24);
		if ((peek & 0xFC) == 0xFC) {
			u8 v = (u8)((buf >> 19) & 0x7F);
			c = (v >> 4) + 1;
			n = v & 0x0F;
			l = 13;
		} else {
			u16 e = tbl[peek];
			if (e == 0)
				break; /* not a code: corrupt data, stop */
			n = e & 0x0F;
			c = (e >> 4) & 0x0F;
			l = e >> 8;
		}
		buf <<= l;
		nbits -= l;
		while (c--) {
			row = (row << 4) | n;
			if (++nn == 8) {
				u32 out = row;
				if (xor_mode) {
					prev ^= row;
					out = prev;
				}
				if (ram)
					*ram++ = out;
				else
					VDP_DATA32 = out;
				nn = 0;
				row = 0;
				if (--rows == 0)
					break;
			}
		}
	}
	/* bytes read ahead into the bit buffer and not used */
	return src - (nbits >> 3);
}

/* Row step in the VDP command for the plane width in register $10. */
static u32 plane_step(const u8 *vdp_cache)
{
	switch (vdp_cache[0x10] & 3) {
	case 1:
		return 0x00800000; /* 64 cells */
	case 3:
		return 0x01000000; /* 128 cells */
	default:
		return 0x00400000; /* 32 cells */
	}
}

/* mode 0: words from src; 1: bytes from src with tmpl in the high byte;
 * 2: the value tmpl everywhere. width and height are counts minus one. */
void map_write(u32 cmd, u16 width, u16 height, const void *src, u16 tmpl,
               int mode, const u8 *vdp_cache)
{
	u32 step = plane_step(vdp_cache);
	const u16 *w = (const u16 *)src;
	const u8 *bp = (const u8 *)src;
	int x, y;

	for (y = 0; y <= height; y++) {
		VDP_CTRL32 = cmd;
		for (x = 0; x <= width; x++) {
			if (mode == 0)
				VDP_DATA = *w++;
			else if (mode == 1)
				VDP_DATA = (u16)((tmpl & 0xFF00) | *bp++);
			else
				VDP_DATA = tmpl;
		}
		cmd += step;
	}
}

/* Copy len words from src to the VDP address in cmd by CPU writes (same
 * result as the DMA a real BIOS would start). */
void vdp_xfer(u32 cmd, const u16 *src, u16 len)
{
	VDP_CTRL32 = cmd;
	while (len--)
		VDP_DATA = *src++;
}
