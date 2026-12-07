/*
 * Orion-CD-Bios: backup RAM (BURAM) support for the Sega CD internal backup RAM.
 *
 * The on-RAM format (footer, repeat codes, directory slots, CRC-16 CCITT and the
 * two interleaved Reed-Solomon codes used for protected data) follows superctr's
 * buram tool (https://github.com/superctr/buram), Copyright (c) 2022 Ian Karlsson,
 * MIT license. Ported to freestanding C for the 68000. See LICENSE.buram.
 *
 * Built with m68k-linux-gnu-gcc into src/brm_gen.s by gen_brm.sh; the BIOS build
 * itself only needs binutils.
 */
#include <stdint.h>

#define BRAM_BASE   ((volatile uint8_t *)0xFE0001)  /* odd bytes only */
#define BRAM_SIZE   0x2000
#define TOP_OF_DIR  (BRAM_SIZE - 0x40)

struct rs { uint8_t nn; uint8_t index_of[256]; uint8_t alpha_to[256]; const uint8_t *polygen; };

static struct rs rs8, rs6;
static uint16_t crc_tab[256];
static uint8_t blk[36];          /* decoded block: crc.w, 32 data bytes, ~crc.w */
static int32_t blk_addr;         /* BRAM address of the block in blk, or -1 (set by brm_init) */
static uint8_t blk_status;

static const uint8_t polygen_rs8[12] = {87, 166, 113, 75, 198, 25, 167, 114, 76, 199, 26, 1};
static const uint8_t polygen_rs6[12] = {20, 58, 56, 18, 26, 6, 59, 57, 19, 27, 7, 1};
static const uint8_t last_data_byte[8] = {0x2d,0x2e,0x2f,0x08,0x11,0x1a,0x23,0x2c};
static const uint8_t fmt_tail[32] = {
	'S','E','G','A','_','C','D','_','R','O','M',0,1,0,0,0,
	'R','A','M','_','C','A','R','T','R','I','D','G','E','_','_','_'};

static uint8_t rd(uint16_t a) { return BRAM_BASE[(uint32_t)(a & (BRAM_SIZE - 1)) << 1]; }
static void wr(uint16_t a, uint8_t v) { BRAM_BASE[(uint32_t)(a & (BRAM_SIZE - 1)) << 1] = v; }

static void mcpy(uint8_t *d, const uint8_t *s, uint16_t n) { while (n--) *d++ = *s++; }

static void rs_init(struct rs *r, uint8_t poly, uint8_t symsize, const uint8_t *pg)
{
	uint16_t i, sr = 1;
	r->polygen = pg;
	r->nn = (1 << symsize) - 1;
	r->index_of[0] = 0;
	r->alpha_to[0] = 0;
	for (i = 1; i <= r->nn; i++) {
		r->index_of[sr] = i;
		r->alpha_to[i] = sr;
		sr <<= 1;
		if (sr & (1 << symsize))
			sr ^= poly;
		sr &= r->nn;
	}
}

static uint8_t rs_add_mod(struct rs *r, int i, uint16_t d)
{
	d += r->polygen[i];
	while (d >= r->nn)
		d -= r->nn;
	return r->alpha_to[d + 1];
}

static void rs_encode(struct rs *r, uint8_t *data)
{
	int i;
	data[6] = 0;
	data[7] = 0;
	for (i = 0; i < 6; i++) {
		uint8_t d = data[i];
		if (d) {
			d = r->index_of[d] - 1;
			data[6] ^= rs_add_mod(r, i, d);
			data[7] ^= rs_add_mod(r, i + 6, d);
		}
	}
}

static uint8_t rs_decode(struct rs *r, uint8_t *data)
{
	uint8_t mask = 0, loc = 0;
	int i;
	for (i = 0; i < 8; i++) {
		uint16_t d = data[i];
		mask ^= d;
		if (d) {
			d = r->index_of[d] + 6 - i;
			while (d >= r->nn)
				d -= r->nn;
			loc ^= r->alpha_to[d + 1];
		}
	}
	if (mask) {
		uint16_t d = r->nn + r->index_of[loc] - r->index_of[mask];
		while (d >= r->nn)
			d -= r->nn;
		if (d < 8) {
			data[7 - d] ^= mask;
			return 2;
		}
		return 4;
	}
	return 0;
}

static uint16_t crc32b(const uint8_t *m)
{
	uint16_t d = 0;
	int i;
	for (i = 0; i < 32; i++)
		d = (d << 8) ^ crc_tab[m[i] ^ (d >> 8)];
	return d;
}

static void interleave_data(const uint8_t *in, uint8_t *out)
{
	int i;
	for (i = 0; i < 12; i++) {
		uint16_t sr = *in++;
		*out++ = sr;
		sr <<= 8; sr |= *in++;
		*out++ = sr >> 2;
		sr <<= 8; sr |= *in++;
		*out++ = sr >> 4;
		*out++ = sr << 2;
	}
}

static void deinterleave_data(const uint8_t *in, uint8_t *out)
{
	int i;
	for (i = 0; i < 12; i++) {
		uint16_t sr = *in++;
		sr <<= 6; sr = (sr & 0xff00) | *in++;
		*out++ = sr >> 6;
		sr <<= 6; sr = (sr & 0xff00) | *in++;
		*out++ = sr >> 4;
		sr <<= 6; sr = (sr & 0xff00) | *in++;
		*out++ = sr >> 2;
	}
}

static void il_rs6(int b, const uint8_t *in, uint8_t *out)
{
	int i;
	for (i = 0; i < 5; i++)
		out[b + i * 9] = in[i] << 2;
	out[last_data_byte[b]] = in[5] << 2;
	out[0x30 + b] = in[6] << 2;
	out[0x38 + b] = in[7] << 2;
}

static void dil_rs6(int b, const uint8_t *in, uint8_t *out)
{
	int i;
	for (i = 0; i < 5; i++)
		out[i] = in[b + i * 9] >> 2;
	out[5] = in[last_data_byte[b]] >> 2;
	out[6] = in[0x30 + b] >> 2;
	out[7] = in[0x38 + b] >> 2;
}

static void il_rs8(int b, const uint8_t *in, uint8_t *out)
{
	int i, j;
	for (i = 0; i < 8; i++) {
		uint8_t t = in[i];
		for (j = 0; j < 8; j++) {
			out[b + j * 8] = (out[b + j * 8] << 1) | (t >> 7);
			t <<= 1;
		}
	}
}

static void dil_rs8(int b, const uint8_t *in, uint8_t *out)
{
	int i, j;
	for (i = 0; i < 8; i++) {
		uint8_t t = in[b + i * 8];
		for (j = 0; j < 8; j++) {
			out[j] = (out[j] << 1) | (t >> 7);
			t <<= 1;
		}
	}
}

static void encode(uint8_t *buf, uint8_t *out)
{
	uint8_t bb[8];
	int b;
	uint16_t c = crc32b(buf + 2);
	buf[0] = c >> 8;
	buf[1] = c;
	buf[34] = ~buf[0];
	buf[35] = ~buf[1];
	interleave_data(buf, out);
	for (b = 0; b < 8; b++) { dil_rs6(b, out, bb); rs_encode(&rs6, bb); il_rs6(b, bb, out); }
	for (b = 0; b < 8; b++) { dil_rs8(b, out, bb); rs_encode(&rs8, bb); il_rs8(b, bb, out); }
}

static uint8_t decode(uint8_t *in, uint8_t *buf)
{
	uint8_t bb[8], flags = 0;
	int b;
	uint16_t c;
	for (b = 0; b < 8; b++) { dil_rs8(b, in, bb); flags |= rs_decode(&rs8, bb); il_rs8(b, bb, in); }
	for (b = 0; b < 8; b++) { dil_rs6(b, in, bb); flags |= rs_decode(&rs6, bb); il_rs6(b, bb, in); }
	deinterleave_data(in, buf);
	c = crc32b(buf + 2);
	if (c != (uint16_t)((buf[0] << 8) | buf[1]) && c != (uint16_t)~((buf[34] << 8) | buf[35]))
		flags |= 8;
	return flags;
}

static uint8_t *decode_at(uint16_t address)
{
	uint16_t base = address & ~0x3f;
	if (blk_addr != base) {
		uint8_t raw[64];
		int i;
		for (i = 0; i < 64; i++)
			raw[i] = rd(base + i);
		blk_status = decode(raw, blk);
		blk_addr = base;
	}
	return blk + 2 + ((address ^ base) >> 1);
}

static void encode_at(uint16_t address, const uint8_t *data, uint16_t size)
{
	uint8_t raw[64];
	uint16_t base = address & ~0x3f;
	int i;
	if (size < 32 && blk_addr != base)
		decode_at(base);
	blk_addr = base;
	mcpy(blk + 2 + ((address ^ base) >> 1), data, size);
	encode(blk, raw);
	for (i = 0; i < 64; i++)
		wr(base + i, raw[i]);
}

static int16_t read_repeat(uint16_t a)
{
	uint16_t v[4];
	int i, j;
	for (i = 0; i < 4; i++)
		v[i] = (rd(a + i * 2) << 8) | rd(a + i * 2 + 1);
	for (i = 0; i < 2; i++) {
		int rep = 0;
		for (j = i + 1; j < 4; j++)
			if (v[i] == v[j])
				rep++;
		if (rep > 2)
			return v[i];
	}
	/* buram requires more than 2 repeats among the later copies; accept a
	   clean pair as well so a single damaged copy does not lose the count */
	if (v[0] == v[1] || v[0] == v[2] || v[0] == v[3])
		return v[0];
	if (v[1] == v[2] || v[1] == v[3])
		return v[1];
	return -1;
}

static void write_repeat(uint16_t a, uint16_t v)
{
	int i;
	for (i = 0; i < 4; i++) {
		wr(a + i * 2, v >> 8);
		wr(a + i * 2 + 1, v);
	}
}

/* ------------------------------------------------------------------ public */

void brm_init(void)
{
	int i, j;
	rs_init(&rs8, 0x1D, 8, polygen_rs8);
	rs_init(&rs6, 3, 6, polygen_rs6);
	for (i = 0; i < 256; i++) {
		uint16_t d = i << 8;
		for (j = 0; j < 8; j++)
			d = (d << 1) ^ ((d & 0x8000) ? 0x1021 : 0);
		crc_tab[i] = d;
	}
	blk_addr = -1;
}

/* 0 = Sega format, 1 = unformatted */
int brm_check(void)
{
	int i;
	blk_addr = -1;
	for (i = 0; i < 32; i++)
		if (rd(TOP_OF_DIR + 0x20 + i) != fmt_tail[i])
			return 1;
	if (read_repeat(TOP_OF_DIR + 0x10) < 0 || read_repeat(TOP_OF_DIR + 0x18) < 0)
		return 1;
	return 0;
}

void brm_format(void)
{
	int i;
	for (i = 0; i < 11; i++)
		wr(TOP_OF_DIR + i, '_');
	for (i = 0; i < 4; i++)
		wr(TOP_OF_DIR + 0x0b + i, 0);
	wr(TOP_OF_DIR + 0x0f, 0x40);
	write_repeat(TOP_OF_DIR + 0x10, BRAM_SIZE / 64 - 3);
	write_repeat(TOP_OF_DIR + 0x18, 0);
	for (i = 0; i < 32; i++)
		wr(TOP_OF_DIR + 0x20 + i, fmt_tail[i]);
	blk_addr = -1;
}

int brm_free(void)  { return read_repeat(TOP_OF_DIR + 0x10); }
int brm_files(void) { return read_repeat(TOP_OF_DIR + 0x18); }

/* volume name (11 bytes) + 0 */
void brm_volume(uint8_t *out)
{
	int i;
	for (i = 0; i < 11; i++)
		out[i] = rd(TOP_OF_DIR + i);
	out[11] = 0;
}

static int name_eq(const uint8_t *a, const uint8_t *b)
{
	int i;
	for (i = 0; i < 11; i++)
		if (a[i] != b[i])
			return 0;
	return 1;
}

/* desc: name[11], mode, start.w, size.w (16 bytes). Returns 0 if found. */
int brm_search(const uint8_t *name, uint8_t *desc)
{
	int left = brm_files();
	uint16_t pos = TOP_OF_DIR - 0x20;
	while (left > 0) {
		uint8_t *b = decode_at(pos);
		if (name_eq(name, b)) {
			mcpy(desc, b, 16);
			return 0;
		}
		pos -= 0x20;
		left--;
	}
	return -1;
}

static void update_counters(int del, int16_t delta)
{
	int16_t files = brm_files(), fr = brm_free();
	if (del) {
		files--;
		if (files & 1)
			fr++;
		fr += delta;
	} else {
		if (files & 1)
			fr--;
		files++;
		fr -= delta;
	}
	write_repeat(TOP_OF_DIR + 0x10, fr);
	write_repeat(TOP_OF_DIR + 0x18, files);
}

int brm_delete(const uint8_t *name)
{
	uint8_t d[16];
	int left = brm_files();
	uint16_t pos = TOP_OF_DIR - 0x20;
	while (left > 0) {
		uint8_t *b = decode_at(pos);
		if (name_eq(name, b)) {
			uint16_t shift = (b[14] << 8) | b[15];
			while (left > 1) {
				uint16_t start, size, i;
				b = decode_at(pos - 0x20);
				mcpy(d, b, 16);
				start = ((d[12] << 8) | d[13]) - shift;
				size = (d[14] << 8) | d[15];
				d[12] = start >> 8;
				d[13] = start;
				encode_at(pos, d, 16);
				for (i = 0; i < size * 64; i++)
					wr(start * 64 + i, rd((start + shift) * 64 + i));
				blk_addr = -1;
				pos -= 0x20;
				left--;
			}
			update_counters(1, shift);
			return 0;
		}
		pos -= 0x20;
		left--;
	}
	return -1;
}

/* data size in bytes for a file: protected blocks hold 32 bytes, normal 64 */
int brm_read(const uint8_t *name, uint8_t *out, uint8_t *desc)
{
	uint16_t start, size, i;
	int status;
	if (brm_search(name, desc))
		return -1;
	start = (desc[12] << 8) | desc[13];
	size = (desc[14] << 8) | desc[15];
	if ((uint32_t)(start + size) * 64 > BRAM_SIZE)
		return -1;
	status = 0;
	if (desc[11]) {
		for (i = 0; i < size; i++) {
			uint8_t *b = decode_at((start + i) * 64);
			status |= blk_status & 12;
			mcpy(out, b, 32);
			out += 32;
		}
	} else {
		for (i = 0; i < size * 64; i++)
			*out++ = rd(start * 64 + i);
	}
	return status ? -1 : 0;
}

/* info: name[11], mode (0 normal, $FF protected), size.w in blocks */
int brm_write(const uint8_t *info, const uint8_t *data)
{
	uint8_t last[16], d[16];
	int fr = brm_free(), files;
	uint16_t size = (info[12] << 8) | info[13], start = 1, i;
	uint16_t pos;
	if (fr < 0)
		return -1;
	if (!brm_search(info, last)) {
		if (fr + ((last[14] << 8) | last[15]) >= size)
			brm_delete(info);
		else
			return -1;
	} else if (fr < size) {
		return -1;
	}
	files = brm_files();
	pos = TOP_OF_DIR - 0x20 - files * 0x20;
	if (files) {
		uint8_t *b = decode_at(pos + 0x20);
		start = ((b[12] << 8) | b[13]) + ((b[14] << 8) | b[15]);
	}
	mcpy(d, info, 12);
	d[12] = start >> 8;
	d[13] = start;
	d[14] = size >> 8;
	d[15] = size;
	encode_at(pos, d, 16);
	if (info[11]) {
		for (i = 0; i < size; i++)
			encode_at((start + i) * 64, data + i * 32, 32);
	} else {
		for (i = 0; i < size * 64; i++)
			wr(start * 64 + i, data[i]);
	}
	blk_addr = -1;
	update_counters(0, size);
	return 0;
}

/* 0 = match, 1 = not found, 2 = data differs */
int brm_verify(const uint8_t *info, const uint8_t *data)
{
	uint8_t desc[16];
	uint16_t start, size, i;
	if (brm_search(info, desc))
		return 1;
	start = (desc[12] << 8) | desc[13];
	size = (desc[14] << 8) | desc[15];
	if (desc[11]) {
		for (i = 0; i < size; i++) {
			uint8_t *b = decode_at((start + i) * 64);
			uint16_t k;
			for (k = 0; k < 32; k++)
				if (b[k] != data[i * 32 + k])
					return 2;
		}
	} else {
		for (i = 0; i < size * 64; i++)
			if (rd(start * 64 + i) != data[i])
				return 2;
	}
	return 0;
}

/* entries of 16 bytes: name[11], 0, start.w, size.w. Returns -1 if the
   buffer (bufsize bytes) is too small for the matching entries. */
int brm_dir(const uint8_t *pattern, uint8_t *out, uint16_t skip, uint16_t bufsize)
{
	int left = brm_files();
	uint16_t pos = TOP_OF_DIR - 0x20, used = 0;
	int over = 0;
	while (left > 0) {
		uint8_t *b = decode_at(pos);
		int m = 0;
		while (m < 11) {
			if (pattern[m] == '*' || pattern[m] == 0)
				m = 11;
			else if (pattern[m] == b[m])
				m++;
			else
				break;
		}
		if (m == 11) {
			if (skip) {
				skip--;
			} else if (used + 16 <= bufsize) {
				mcpy(out, b, 11);
				out[11] = 0;
				out[12] = b[12]; out[13] = b[13];
				out[14] = b[14]; out[15] = b[15];
				out += 16;
				used += 16;
			} else {
				over = 1;
			}
		}
		pos -= 0x20;
		left--;
	}
	return over ? -1 : 0;
}
