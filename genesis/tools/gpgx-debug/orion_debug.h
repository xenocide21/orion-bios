/*
 * Orion-CD-Bios debug hooks for Genesis Plus GX (libretro build).
 *
 * Included once by libretro/libretro.c (see orion-debug.patch). Every feature
 * is off unless its environment variable is set, so the patched core behaves
 * like the stock one by default. Output goes to stderr with write(2), because
 * the libretro VFS layer redirects stdio in this core.
 *
 *   ORION_STATUS=N          every N frames: main/sub PC and SR, comm flags,
 *                           comm command and status words
 *   ORION_CALLS=1           every sub CPU entry to $5F22 (CDBIOS, "CDB") and
 *                           $5F16 (BURAM, "BRM") with d0/d1/a0/a1, stack top,
 *                           SR, gate array memory mode ($FF8002) and IEN
 *   ORION_WATCH=hex,...     also log entries to these sub CPU PCs ("WCH"),
 *   ORION_WATCH_FROM=frame    from this frame on,
 *   ORION_WATCH_MAX=n         at most n times each (default 60)
 *   ORION_MB_FROM=frame     log main CPU entries to the BIOS call table
 *                           ($280-$3AF) made from game code ("MBIOS"),
 *   ORION_MB_MAX=n            at most n per entry (default 30)
 *   ORION_PROF_FROM=frame   per frame: sub CPU instructions in BIOS code
 *   ORION_PROF_TO=frame       (< $6000) and in all code ("PROF"), with the
 *                             busiest 256-byte BIOS pages
 *   ORION_STOPS=1           log when gpgx's poll detection stops the sub CPU
 *                           ("STOP", register mask and PC; 4 per frame)
 *   ORION_RING_PC=hex       keep a ring of recent main CPU PCs; dump it when
 *   ORION_RING_HIT=n          this PC is reached for the n-th time (default 2)
 *   ORION_RING_LEN=n          lines to dump (default 1500, max 65536)
 *   ORION_DUMP_AT=frame     write PRG-RAM (512 KB, linear) to DIR/prg_F.bin
 *   ORION_VDP_AT=frame      write VRAM (64 KB, as stored) + CRAM (128) +
 *                           VSRAM (128) + registers (32) to DIR/vdp_F.bin
 *   ORION_WRAM_AT=frame     write 2M Word RAM (256 KB, linear) to DIR/wram_F.bin
 *   ORION_DUMP_DIR=dir      where dumps go (default /tmp)
 *
 * Frames are counted from 1 at the first retro_run(). Values are hex unless
 * noted. Not for release builds.
 */
#ifndef ORION_DEBUG_H
#define ORION_DEBUG_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>

unsigned orion_vcount;          /* frame counter */
int orion_dbg_sub;              /* any sub CPU hook enabled */
int orion_dbg_main;             /* any main CPU hook enabled */
int orion_dbg_stops;

static int od_init_done;
static unsigned od_status, od_calls, od_watch[16], od_nwatch, od_watch_from, od_watch_max = 60;
static unsigned od_watch_cnt[16];
static int od_mb_from = -1;
static unsigned od_mb_max = 30, od_mb_cnt[0x130];
static unsigned od_prof_from = 0xFFFFFFFF, od_prof_to;
static unsigned od_ring_pc = 0xFFFFFFFF, od_ring_hit = 2, od_ring_len = 1500;
static unsigned od_dump_at, od_vdp_at, od_wram_at;
static const char *od_dir = "/tmp";

static unsigned od_envu(const char *name, unsigned def, int base)
{
   const char *e = getenv(name);
   return (e && *e) ? (unsigned)strtoul(e, NULL, base) : def;
}

static void od_write(int fd, const void *p, size_t n)
{
   ssize_t r = write(fd, p, n);   /* best effort: debug output */
   (void)r;
}

static void od_out(const char *b, int n)
{
   if (n > 0) od_write(2, b, (size_t)n);
}

static void orion_debug_init(void)
{
   const char *e;
   od_init_done = 1;
   od_status = od_envu("ORION_STATUS", 0, 10);
   od_calls = od_envu("ORION_CALLS", 0, 10);
   e = getenv("ORION_WATCH");
   while (e && *e && od_nwatch < 16) {
      char *end;
      od_watch[od_nwatch++] = (unsigned)strtoul(e, &end, 16);
      e = (*end == ',') ? end + 1 : end;
      if (end == e && *e) break;
   }
   od_watch_from = od_envu("ORION_WATCH_FROM", 0, 10);
   od_watch_max = od_envu("ORION_WATCH_MAX", 60, 10);
   if (getenv("ORION_MB_FROM")) od_mb_from = (int)od_envu("ORION_MB_FROM", 0, 10);
   od_mb_max = od_envu("ORION_MB_MAX", 30, 10);
   if (getenv("ORION_PROF_FROM")) {
      od_prof_from = od_envu("ORION_PROF_FROM", 0, 10);
      od_prof_to = od_envu("ORION_PROF_TO", od_prof_from + 60, 10);
   }
   od_ring_pc = od_envu("ORION_RING_PC", 0xFFFFFFFF, 16);
   od_ring_hit = od_envu("ORION_RING_HIT", 2, 10);
   od_ring_len = od_envu("ORION_RING_LEN", 1500, 10);
   if (od_ring_len > 65536) od_ring_len = 65536;
   od_dump_at = od_envu("ORION_DUMP_AT", 0, 10);
   od_vdp_at = od_envu("ORION_VDP_AT", 0, 10);
   od_wram_at = od_envu("ORION_WRAM_AT", 0, 10);
   if ((e = getenv("ORION_DUMP_DIR")) && *e) od_dir = e;
   orion_dbg_sub = od_calls || od_nwatch || od_prof_from != 0xFFFFFFFF;
   orion_dbg_main = od_mb_from >= 0 || od_ring_pc != 0xFFFFFFFF;
   orion_dbg_stops = od_envu("ORION_STOPS", 0, 10) != 0;
}

/* ---------------------------------------------------------------- sub CPU */
static unsigned od_prof_bios, od_prof_all, od_prof_hist[0x60], od_prof_v;

/* Called before each sub CPU instruction while orion_dbg_sub is set.
 * d, a: data and address registers; top: long at the stack pointer. */
void orion_sub_hook(unsigned pc, const unsigned *d, const unsigned *a, unsigned sr, unsigned top)
{
   char b[256];
   int n, k, hit = 0;

   if (od_prof_from != 0xFFFFFFFF) {
      if (orion_vcount != od_prof_v) {
         if (od_prof_v >= od_prof_from && od_prof_v <= od_prof_to) {
            char p[700];
            n = snprintf(p, sizeof p, "PROF v=%u bios=%u total=%u top:", od_prof_v, od_prof_bios, od_prof_all);
            for (k = 0; k < 0x60; k++)
               if (od_prof_hist[k] > od_prof_all / 50)
                  n += snprintf(p + n, sizeof p - n, " %03x0:%u", k, od_prof_hist[k]);
            p[n++] = '\n';
            od_out(p, n);
         }
         od_prof_v = orion_vcount;
         od_prof_bios = od_prof_all = 0;
         memset(od_prof_hist, 0, sizeof od_prof_hist);
      }
      od_prof_all++;
      if (pc < 0x6000) { od_prof_bios++; od_prof_hist[pc >> 8]++; }
   }

   if (od_nwatch && orion_vcount >= od_watch_from)
      for (k = 0; k < (int)od_nwatch; k++)
         if (pc == od_watch[k] && od_watch_cnt[k]++ < od_watch_max) hit = 1;

   if ((od_calls && (pc == 0x5F22 || pc == 0x5F16)) || hit) {
      const char *tag = (od_calls && pc == 0x5F22) ? "CDB" : (od_calls && pc == 0x5F16) ? "BRM" : "WCH";
      n = snprintf(b, sizeof b,
                   "%s v=%u pc=%06x d0=%08x d1=%08x a0=%06x a1=%06x sp=%06x sr=%04x mem=%04x ien=%04x top=%08x\n",
                   tag, orion_vcount, pc, d[0], d[1],
                   a[0] & 0xFFFFFF, a[1] & 0xFFFFFF, a[7] & 0xFFFFFF, sr,
                   scd.regs[0x02 >> 1].w, scd.regs[0x32 >> 1].w, top);
      od_out(b, n);
   }
}

/* Called when gpgx's poll detection stops the sub CPU. */
void orion_stop_hook(unsigned mask, unsigned pc)
{
   static unsigned lastv = 0xFFFFFFFF, cnt;
   char b[96];
   int n;
   if (orion_vcount != lastv) { lastv = orion_vcount; cnt = 0; }
   if (cnt++ >= 4) return;
   n = snprintf(b, sizeof b, "STOP v=%u mask=%x pc=%06x\n", orion_vcount, mask, pc);
   od_out(b, n);
}

/* --------------------------------------------------------------- main CPU */
static unsigned od_ring[65536][2], od_ring_pos, od_ring_hits;

/* Called before each main CPU instruction while orion_dbg_main is set.
 * top: long at the stack pointer (the return address on a BIOS call entry);
 * only read by the caller for PCs in $280-$3AF. */
void orion_main_hook(unsigned pc, const unsigned *d, const unsigned *a, unsigned top)
{
   char b[256];
   int n;

   if (od_ring_pc != 0xFFFFFFFF) {
      od_ring[od_ring_pos & 0xFFFF][0] = pc;
      od_ring[od_ring_pos & 0xFFFF][1] = a[7];
      od_ring_pos++;
      if (pc == od_ring_pc && ++od_ring_hits >= od_ring_hit && od_ring_hits <= od_ring_hit + 1) {
         unsigned k, last = 0xFFFFFFFF;
         n = snprintf(b, sizeof b, "=== RING v=%u pc=%06x hit %u\n", orion_vcount, pc, od_ring_hits);
         od_out(b, n);
         for (k = od_ring_len; k > 0; k--) {
            unsigned e = (od_ring_pos - k) & 0xFFFF, q = od_ring[e][0];
            if (q >= last && q < last + 12) { last = q; continue; } /* fold straight-line code */
            last = q;
            n = snprintf(b, sizeof b, "%06x sp=%08x\n", q, od_ring[e][1]);
            od_out(b, n);
         }
      }
   }

   if (od_mb_from >= 0 && pc >= 0x280 && pc < 0x3B0 && orion_vcount >= (unsigned)od_mb_from
       && (top & 0xFFFFFF) >= 0x200000 && od_mb_cnt[pc - 0x280]++ < od_mb_max) {
      n = snprintf(b, sizeof b,
                   "MBIOS v=%u pc=%06x d0=%08x d1=%08x d2=%08x d3=%08x a0=%06x a1=%06x a2=%06x mem=%04x ret=%06x\n",
                   orion_vcount, pc, d[0], d[1], d[2], d[3], a[0] & 0xFFFFFF, a[1] & 0xFFFFFF,
                   a[2] & 0xFFFFFF, scd.regs[0x02 >> 1].w, top & 0xFFFFFF);
      od_out(b, n);
   }
}

/* ----------------------------------------------------------- once a frame */
static void od_dump(const char *what, const unsigned char *p, size_t len, int swap)
{
   char fn[512];
   int fd;
   size_t k;
   static unsigned char buf[0x80000];
   snprintf(fn, sizeof fn, "%s/%s_%u.bin", od_dir, what, orion_vcount);
   fd = open(fn, O_WRONLY | O_CREAT | O_TRUNC, 0644);
   if (fd < 0) return;
   if (swap && len <= sizeof buf) {
      for (k = 0; k < len; k++) buf[k] = p[k ^ 1];
      od_write(fd, buf, len);
   } else
      od_write(fd, p, len);
   close(fd);
}

static void orion_frame(void)
{
   char b[400];
   int n, i;

   if (!od_init_done) orion_debug_init();
   orion_vcount++;

   if (od_status && orion_vcount % od_status == 0) {
      n = snprintf(b, sizeof b, "STATUS v=%u m68k=%06x sr=%04x s68k=%06x ssr=%04x vdp1=%02x flags=%02x%02x mem=%04x cmd:",
                   orion_vcount, (unsigned)m68k.pc, m68k_get_reg(M68K_REG_SR), (unsigned)s68k.pc,
                   s68k_get_reg(M68K_REG_SR), reg[1], scd.regs[0x0e / 2].byte.h, scd.regs[0x0e / 2].byte.l,
                   scd.regs[0x02 >> 1].w);
      for (i = 0; i < 8; i++) n += snprintf(b + n, sizeof b - n, "%04x", scd.regs[0x10 / 2 + i].w);
      n += snprintf(b + n, sizeof b - n, " stat:");
      for (i = 0; i < 8; i++) n += snprintf(b + n, sizeof b - n, "%04x", scd.regs[0x20 / 2 + i].w);
      b[n++] = '\n';
      od_out(b, n);
   }

   if (od_dump_at && orion_vcount == od_dump_at)
      od_dump("prg", scd.prg_ram, 0x80000, 1);
   if (od_wram_at && orion_vcount == od_wram_at)
      od_dump("wram", scd.word_ram_2M, 0x40000, 1);
   if (od_vdp_at && orion_vcount == od_vdp_at) {
      char fn[512];
      int fd;
      snprintf(fn, sizeof fn, "%s/vdp_%u.bin", od_dir, orion_vcount);
      fd = open(fn, O_WRONLY | O_CREAT | O_TRUNC, 0644);
      if (fd >= 0) {
         od_write(fd, vram, 0x10000);
         od_write(fd, cram, 128);
         od_write(fd, vsram, 128);
         od_write(fd, reg, 0x20);
         close(fd);
      }
   }
}

#endif
