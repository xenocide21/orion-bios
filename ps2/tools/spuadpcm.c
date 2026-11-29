/* Orion PS2 BIOS - SPU2 ADPCM encoder (mono 16-bit PCM in, ADPCM blocks out).
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 *   spuadpcm in.raw out.adp     (in: little-endian s16 samples)
 *
 * Each 16-byte block holds 28 samples: byte 0 = filter << 4 | shift,
 * byte 1 = flags (the last block gets 1, "end": the voice stops there),
 * then 14 bytes of 4-bit residuals. For every block all five filters are
 * tried with the decoder's own state and the best one is kept. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const int F[5][2] = { { 0, 0 }, { 60, 0 }, { 115, -52 }, { 98, -55 }, { 122, -60 } };

static int clamp16(int v) { return v < -32768 ? -32768 : v > 32767 ? 32767 : v; }

/* encode one block with filter f; returns squared error, fills out/state */
static double enc_block(const short *x, int f, int *s1, int *s2, unsigned char *out)
{
	int i, shift, maxr = 0, t1 = *s1, t2 = *s2;
	double err = 0;
	/* pick the shift from the residual against the ideal (unquantized) prediction */
	for (i = 0; i < 28; i++) {
		int p = (t1 * F[f][0] + t2 * F[f][1]) >> 6;
		int r = x[i] - p;
		if (r < 0) r = -r;
		if (r > maxr) maxr = r;
		t2 = t1;
		t1 = x[i];
	}
	for (shift = 12; shift > 0 && (maxr >> (12 - shift)) > 7; shift--)
		;
	/* quantize, tracking the decoder */
	memset(out, 0, 16);
	out[0] = (unsigned char)(f << 4 | shift);
	t1 = *s1;
	t2 = *s2;
	for (i = 0; i < 28; i++) {
		int p = (t1 * F[f][0] + t2 * F[f][1]) >> 6;
		int r = x[i] - p;
		int q = (r * (1 << shift) + (r >= 0 ? 2048 : -2048)) / 4096;
		int d;
		if (q > 7) q = 7;
		if (q < -8) q = -8;
		d = clamp16(((q << 12) >> shift) + p);
		err += (double)(d - x[i]) * (d - x[i]);
		out[2 + i / 2] |= (unsigned char)((q & 15) << ((i & 1) * 4));
		t2 = t1;
		t1 = d;
	}
	*s1 = t1;
	*s2 = t2;
	return err;
}

int main(int argc, char **argv)
{
	FILE *fi, *fo;
	long n, nb, b;
	short *pcm;
	int s1 = 0, s2 = 0;
	if (argc != 3) {
		fprintf(stderr, "usage: spuadpcm in.raw out.adp\n");
		return 1;
	}
	fi = fopen(argv[1], "rb");
	if (!fi) return 1;
	fseek(fi, 0, SEEK_END);
	n = ftell(fi) / 2;
	fseek(fi, 0, SEEK_SET);
	nb = (n + 27) / 28;
	pcm = calloc(nb * 28, sizeof(short));
	if (fread(pcm, 2, n, fi) != (size_t)n) return 1;
	fclose(fi);
	fo = fopen(argv[2], "wb");
	if (!fo) return 1;
	for (b = 0; b < nb; b++) {
		unsigned char best[16], tmp[16];
		double be = 1e300;
		int f, bs1 = 0, bs2 = 0;
		for (f = 0; f < 5; f++) {
			int a = s1, c = s2;
			double e = enc_block(pcm + b * 28, f, &a, &c, tmp);
			if (e < be) {
				be = e;
				memcpy(best, tmp, 16);
				bs1 = a;
				bs2 = c;
			}
		}
		s1 = bs1;
		s2 = bs2;
		if (b == nb - 1)
			best[1] = 1;                 /* end */
		fwrite(best, 1, 16, fo);
	}
	fclose(fo);
	return 0;
}
