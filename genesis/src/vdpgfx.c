/*
 * Orion-CD-Bios: main CPU graphics helpers behind the BIOS call table.
 *
 *   $2C4 LOAD_MAP, $2C8 LOAD_MAP_TEMPLATE, $2CC PLANE_FILL,
 *   $2D0 DMA_XFER, $2D4 DMA_XFER_WORD_RAM, $2EC GFX_DECOMP, $2F0 GFX_DECOMP_RAM,
 *   $330 MAP_DECOMP
 *
 * Register conventions come from the megadev headers (lib/main/bios.def.h,
 * lib/main/bios.h); src/main.s holds the register glue. The decompressor
 * reads the "Nemesis" format as publicly documented by the Mega Drive
 * community (header word: bit 15 XOR mode, bits 0-14 tile count; a code
 * table of nibble/run-length/code entries ended by $FF; then an MSB-first
 * bit stream in which the 6-bit code 111111 introduces an inline 7-bit run).
 * MAP_DECOMP reads the "Enigma" tilemap format, also as publicly documented:
 * a 6-byte header (inline value width, mask of the priority/palette/flip bits
 * present in inline values, incrementing word, literal word) and an MSB-first
 * bit stream of packets (see enigma_decode).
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

/* mode 0: words from src; 1: bytes from src with tmpl in the high byte;
 * 2: the value tmpl everywhere. width and height are counts minus one. */
/* plane_bytes: bytes per plane row, the word a real BIOS keeps at $FFFE2E
 * (128 for a 64-cell plane); the game updates it when it changes reg $10. */
void map_write(u32 cmd, u16 width, u16 height, const void *src, u16 tmpl,
               int mode, u16 plane_bytes)
{
	u32 step = (u32)plane_bytes << 16;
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

/* MSB-first bit reader over a byte stream, kept in locals of the caller. */
struct bits {
	const u8 *p;
	u32 buf;
	int n;
};

static u16 getbits(struct bits *b, int count)
{
	u16 v;
	while (b->n < count) {
		b->buf = (b->buf << 8) | *b->p++;
		b->n += 8;
	}
	b->n -= count;
	v = (u16)((b->buf >> b->n) & ((1UL << count) - 1));
	return v;
}

/* Decode Enigma data at src to words at dst, adding base to every tile word
 * (inline values and the two header words). Returns the end of the input. */
const u8 *enigma_decode(const u8 *src, u16 *dst, u16 base)
{
	struct bits b;
	int width = src[0];
	u8 mask = src[1];
	u16 inc = (u16)((((u16)src[2] << 8) | src[3]) + base);
	u16 lit = (u16)((((u16)src[4] << 8) | src[5]) + base);

	b.p = src + 6;
	b.buf = 0;
	b.n = 0;

	for (;;) {
		int count;
		if (getbits(&b, 1) == 0) {
			int lit_mode = getbits(&b, 1);
			count = getbits(&b, 4);
			while (count-- >= 0) {
				if (lit_mode)
					*dst++ = lit;
				else
					*dst++ = inc++;
			}
		} else {
			int type = getbits(&b, 2);
			u16 v;
			count = getbits(&b, 4);
			if (type == 3 && count == 15)
				break; /* end marker */
			/* one inline value: flag bits for P, CC, V, H as present in
			 * the mask, then a width-bit tile index */
#define INLINE(v) do { \
				u16 w_ = 0; \
				if (mask & 0x10) w_ |= (u16)getbits(&b, 1) << 15; \
				if (mask & 0x08) w_ |= (u16)getbits(&b, 1) << 14; \
				if (mask & 0x04) w_ |= (u16)getbits(&b, 1) << 13; \
				if (mask & 0x02) w_ |= (u16)getbits(&b, 1) << 12; \
				if (mask & 0x01) w_ |= (u16)getbits(&b, 1) << 11; \
				w_ |= getbits(&b, width); \
				(v) = (u16)(w_ + base); \
			} while (0)
			if (type == 3) {
				while (count-- >= 0) {
					INLINE(v);
					*dst++ = v;
				}
			} else {
				INLINE(v);
				while (count-- >= 0) {
					*dst++ = v;
					if (type == 1)
						v++;
					else if (type == 2)
						v--;
				}
			}
#undef INLINE
		}
	}
	/* the stream is padded to a whole word */
	src = b.p;
	if ((u32)src & 1)
		src++;
	return src;
}
