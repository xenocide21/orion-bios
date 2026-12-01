/* Orion PS2 BIOS - OSDSYS: memory card manager, card side.
 *
 * Lists the saves on both cards (title from each save's icon.sys, size,
 * date), and deletes, copies, moves and formats on request. Everything here
 * runs on the sound thread, which sleeps on the card driver's RPC replies,
 * so the screen keeps drawing meanwhile.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License */
#include <kernel.h>
#include <libmc.h>
#include <fcntl.h>
#include "cardmgr.h"

int printf(const char *fmt, ...);
int snprintf(char *buf, unsigned int n, const char *fmt, ...);
void *memset(void *, int, unsigned int);
void *memcpy(void *, const void *, unsigned int);
unsigned int strlen(const char *);
char *strncpy(char *, const char *, unsigned int);
int strcmp(const char *, const char *);

int cm_driver_ok;                     /* set by the boot-time card check (disc.c) */
cm_slot_t cm_slots[2];

static int sema = -1;
static volatile int ready, busy, progress, result;
static volatile int req_op, req_slot, req_idx, req_replace;

int cm_ready(void) { return ready; }
int cm_busy(void) { return busy; }
int cm_progress(void) { return progress; }
int cm_result(void) { return result; }

void cm_start(int op, int slot, int idx, int replace)
{
	if (!ready || busy)
		return;
	req_op = op;
	req_slot = slot;
	req_idx = idx;
	req_replace = replace;
	result = CMR_OK;
	progress = 0;
	busy = 1;
	if (op == CMOP_REFRESH)
		cm_slots[slot].state = CMS_READING;
	SignalSema(sema);
}

int cm_find(int slot, const char *dir)
{
	int i;
	if (cm_slots[slot].state != CMS_OK)
		return -1;
	for (i = 0; i < cm_slots[slot].nsaves; i++)
		if (!strcmp(cm_slots[slot].saves[i].dir, dir))
			return i;
	return -1;
}

/* ---- libmc, synchronously ----------------------------------------------
 * libmc's own wait (mcSync mode 0) spins until the IOP answers; on this
 * thread, which outranks the screen loop, that froze the screen for the
 * whole operation. So: look once, then sleep until the next frame. */
static int tick_sema = -1;
void cm_tick(void)
{
	if (tick_sema >= 0)
		SignalSema(tick_sema);
}
static int mc_wait(void)
{
	int cmd, res = -1;
	while (mcSync(1, &cmd, &res) == 0)
		WaitSema(tick_sema);
	return res;
}

static sceMcTblGetDir tbl[CM_MAX_SAVES + 4];
static sceMcTblGetDir ftbl[64];
static u8 buf[16384] __attribute__((aligned(64)));
static mcIcon icon __attribute__((aligned(64)));

/* Shift-JIS as found in icon.sys titles, made ASCII: the full-width letters,
 * digits and punctuation games use; anything else becomes '?' */
static char sjis_char(unsigned int c)
{
	static const struct { unsigned short s; char a; } p[] = {
		{ 0x8140, ' ' }, { 0x8141, ',' }, { 0x8142, '.' }, { 0x8143, ',' }, { 0x8144, '.' },
		{ 0x8145, '.' }, { 0x8146, ':' }, { 0x8147, ';' }, { 0x8148, '?' }, { 0x8149, '!' },
		{ 0x814F, '^' }, { 0x8151, '_' }, { 0x815B, '-' }, { 0x815C, '-' }, { 0x815D, '-' },
		{ 0x815E, '/' }, { 0x815F, '\\' }, { 0x8160, '~' }, { 0x8162, '|' }, { 0x8165, '\'' },
		{ 0x8166, '\'' }, { 0x8167, '"' }, { 0x8168, '"' }, { 0x8169, '(' }, { 0x816A, ')' },
		{ 0x816D, '[' }, { 0x816E, ']' }, { 0x816F, '{' }, { 0x8170, '}' }, { 0x817B, '+' },
		{ 0x817C, '-' }, { 0x817E, 'x' }, { 0x8180, '/' }, { 0x8181, '=' }, { 0x8183, '<' },
		{ 0x8184, '>' }, { 0x818F, '\\' }, { 0x8190, '$' }, { 0x8193, '%' }, { 0x8194, '#' },
		{ 0x8195, '&' }, { 0x8196, '*' }, { 0x8197, '@' },
	};
	unsigned int i;
	if (c >= 0x824F && c <= 0x8258)
		return (char)('0' + c - 0x824F);
	if (c >= 0x8260 && c <= 0x8279)
		return (char)('A' + c - 0x8260);
	if (c >= 0x8281 && c <= 0x829A)
		return (char)('a' + c - 0x8281);
	for (i = 0; i < sizeof(p) / sizeof(p[0]); i++)
		if (p[i].s == c)
			return p[i].a;
	return '?';
}

/* title bytes (Shift-JIS, two lines split at nl) -> ASCII, one line */
static void title_ascii(char *out, int size, const u8 *s, int len, int nl)
{
	int i = 0, k = 0;
	while (i < len && s[i] && k < size - 1) {
		if (i == nl && nl > 0 && k && out[k - 1] != ' ')
			out[k++] = ' ';
		if (s[i] < 0x80) {
			out[k++] = (char)s[i];
			i++;
		} else if (s[i] >= 0xA1 && s[i] <= 0xDF) {   /* half-width katakana */
			out[k++] = '?';
			i++;
		} else if (i + 1 < len) {
			char c = sjis_char((unsigned int)s[i] << 8 | s[i + 1]);
			if (!(c == ' ' && k && out[k - 1] == ' '))
				out[k++] = c;
			i += 2;
		} else
			break;
	}
	while (k && out[k - 1] == ' ')
		k--;
	out[k] = 0;
}

static int is_dots(const unsigned char *n) { return n[0] == '.' && (!n[1] || (n[1] == '.' && !n[2])); }

/* files of one save: returns the count (in ftbl) or < 0 */
static int list_files(int slot, const char *dir)
{
	static char path[48];
	int n, i, k;
	snprintf(path, sizeof(path), "/%s/*", dir);
	mcGetDir(slot, 0, path, 0, 64, ftbl);
	n = mc_wait();
	if (n < 0)
		return n;
	for (i = k = 0; i < n; i++)          /* keep the files, drop . and .. */
		if (!is_dots(ftbl[i].EntryName) && !(ftbl[i].AttrFile & sceMcFileAttrSubdir)) {
			if (k != i)
				ftbl[k] = ftbl[i];
			k++;
		}
	return k;
}

/* clusters a save needs: one 1 KB cluster holds two directory entries
 * (the directory's own ".", ".." and its files), then each file's data */
static unsigned int save_kb(int nfiles)
{
	unsigned int kb = (unsigned int)(nfiles + 2 + 1) / 2, i;
	for (i = 0; i < (unsigned int)nfiles; i++)
		kb += (ftbl[i].FileSizeByte + 1023) / 1024;
	return kb;
}

static void refresh(int slot)
{
	cm_slot_t *c = &cm_slots[slot];
	int type = 0, freec = 0, format = 0, res, i, n, k;
	if (!cm_driver_ok) {
		c->state = CMS_NODRIVER;
		return;
	}
	c->state = CMS_READING;
	c->nsaves = 0;
	for (i = 0; i < 2; i++) {             /* a changed card first answers "new card" */
		mcGetInfo(slot, 0, &type, &freec, &format);
		res = mc_wait();
		if (res == 0)
			break;
	}
	if (type == sceMcTypeNoCard || res <= -10) {
		c->state = CMS_NONE;
		return;
	}
	if (type == sceMcTypePS1 || type == sceMcTypePDA) {
		c->state = CMS_PS1;
		return;
	}
	if (type != sceMcTypePS2) {
		c->state = CMS_NONE;
		return;
	}
	if (!format || res == sceMcResNoFormat) {
		c->state = CMS_UNFORMATTED;
		return;
	}
	c->free_kb = freec;
	mcGetDir(slot, 0, "/*", 0, CM_MAX_SAVES + 4, tbl);
	n = mc_wait();
	if (n < 0) {
		printf("# OSDSYS: card %d: listing failed (%d)\n", slot + 1, n);
		c->state = CMS_ERROR;
		return;
	}
	for (i = k = 0; i < n && k < CM_MAX_SAVES; i++) {
		cm_save_t *s = &c->saves[k];
		static char path[48];
		int fd, nf;
		if (is_dots(tbl[i].EntryName) || !(tbl[i].AttrFile & sceMcFileAttrSubdir))
			continue;
		memset(s, 0, sizeof(*s));
		strncpy(s->dir, (const char *)tbl[i].EntryName, sizeof(s->dir) - 1);
		s->prot = (tbl[i].AttrFile & sceMcFileAttrDupProhibit) ? 1 : 0;
		s->year = tbl[i]._Modify.Year;
		s->month = tbl[i]._Modify.Month;
		s->day = tbl[i]._Modify.Day;
		nf = list_files(slot, s->dir);
		s->kb = save_kb(nf > 0 ? nf : 0);
		strncpy(s->title, s->dir, sizeof(s->title) - 1);
		snprintf(path, sizeof(path), "/%s/icon.sys", s->dir);
		mcOpen(slot, 0, path, O_RDONLY);
		fd = mc_wait();
		if (fd >= 0) {
			mcRead(fd, &icon, sizeof(icon));
			if (mc_wait() >= 0x100 && icon.head[0] == 'P' && icon.head[1] == 'S' && icon.head[2] == '2' &&
			    icon.head[3] == 'D') {
				title_ascii(s->title, sizeof(s->title), (const u8 *)icon.title, sizeof(icon.title), icon.nlOffset);
				if (!s->title[0])
					strncpy(s->title, s->dir, sizeof(s->title) - 1);
			}
			mcClose(fd);
			mc_wait();
		}
		k++;
	}
	c->nsaves = k;
	c->state = CMS_OK;
	printf("# OSDSYS: card %d: %d saves, %d KB free\n", slot + 1, k, freec);
}

static int delete_save(int slot, const char *dir)
{
	static char path[80];
	int n = list_files(slot, dir), i, res;
	if (n < 0)
		return CMR_FAILED;
	for (i = 0; i < n; i++) {
		snprintf(path, sizeof(path), "/%s/%s", dir, ftbl[i].EntryName);
		mcDelete(slot, 0, path);
		if ((res = mc_wait()) < 0)
			printf("# OSDSYS: delete %s: %d\n", path, res);
	}
	snprintf(path, sizeof(path), "/%s", dir);
	mcDelete(slot, 0, path);
	res = mc_wait();
	printf("# OSDSYS: card %d: deleted %s (%d)\n", slot + 1, dir, res);
	return res < 0 ? CMR_FAILED : CMR_OK;
}

static int copy_save(int src, int dst, const cm_save_t *s)
{
	static sceMcTblGetDir files[64];
	static char path[80];
	unsigned int total = 0, done = 0;
	int n, i, res, fs, fd, nfree = 0, type, format;
	n = list_files(src, s->dir);
	if (n < 0)
		return CMR_FAILED;
	memcpy(files, ftbl, sizeof(files[0]) * n);
	for (i = 0; i < n; i++)
		total += files[i].FileSizeByte;
	mcGetInfo(dst, 0, &type, &nfree, &format);
	if (mc_wait() < -1 || type != sceMcTypePS2 || !format)
		return CMR_NOCARD;
	if ((unsigned int)nfree < s->kb + 1)       /* +1: the root may need a new cluster for the entry */
		return CMR_NOSPACE;
	snprintf(path, sizeof(path), "/%s", s->dir);
	mcMkDir(dst, 0, path);
	if ((res = mc_wait()) < 0) {
		printf("# OSDSYS: mkdir %s on card %d: %d\n", path, dst + 1, res);
		return CMR_FAILED;
	}
	for (i = 0; i < n; i++) {
		unsigned int left = files[i].FileSizeByte;
		snprintf(path, sizeof(path), "/%s/%s", s->dir, files[i].EntryName);
		mcOpen(src, 0, path, O_RDONLY);
		fs = mc_wait();
		mcOpen(dst, 0, path, O_WRONLY | O_CREAT);
		fd = mc_wait();
		if (fs < 0 || fd < 0) {
			printf("# OSDSYS: copy %s: open %d %d\n", path, fs, fd);
			goto fail;
		}
		while (left) {
			int part = left > sizeof(buf) ? (int)sizeof(buf) : (int)left;
			mcRead(fs, buf, part);
			if (mc_wait() != part)
				goto fail;
			mcWrite(fd, buf, part);
			if (mc_wait() != part)
				goto fail;
			left -= part;
			done += part;
			progress = total >= 100 ? (int)(done / (total / 100)) : 100;
			if (progress > 100)
				progress = 100;
		}
		mcClose(fs);
		mc_wait();
		mcClose(fd);
		mc_wait();
		fs = fd = -1;
		/* keep the file's dates and attributes */
		mcSetFileInfo(dst, 0, path, &files[i], sceMcFileInfoCreate | sceMcFileInfoModify | sceMcFileInfoAttr);
		mc_wait();
		continue;
	fail:
		if (fs >= 0) {
			mcClose(fs);
			mc_wait();
		}
		if (fd >= 0) {
			mcClose(fd);
			mc_wait();
		}
		delete_save(dst, s->dir);             /* no half copies left behind */
		return CMR_FAILED;
	}
	/* and the directory's: its entry from the card's root listing */
	mcGetDir(src, 0, "/*", 0, CM_MAX_SAVES + 4, tbl);
	n = mc_wait();
	for (i = 0; i < n; i++)
		if (!strcmp((const char *)tbl[i].EntryName, s->dir)) {
			snprintf(path, sizeof(path), "/%s", s->dir);
			mcSetFileInfo(dst, 0, path, &tbl[i], sceMcFileInfoCreate | sceMcFileInfoModify | sceMcFileInfoAttr);
			mc_wait();
			break;
		}
	progress = 100;
	printf("# OSDSYS: copied %s from card %d to card %d (%u bytes)\n", s->dir, src + 1, dst + 1, total);
	return CMR_OK;
}

static int format_card(int slot)
{
	int res;
	mcFormat(slot, 0);
	res = mc_wait();
	printf("# OSDSYS: formatting slot %d: %d\n", slot + 1, res);
	return res == 0 ? CMR_OK : CMR_FAILED;
}

void cm_worker(void)
{
	ee_sema_t sp;
	sp.init_count = 0;
	sp.max_count = 1;
	sp.option = 0;
	sema = CreateSema(&sp);
	tick_sema = CreateSema(&sp);
	refresh(0);
	refresh(1);
	ready = 1;
	for (;;) {
		int op, slot, other, idx;
		cm_save_t s;
		WaitSema(sema);
		op = req_op;
		slot = req_slot;
		idx = req_idx;
		other = slot ^ 1;
		if (!cm_driver_ok) {
			result = CMR_FAILED;
		} else if (op == CMOP_REFRESH) {
			refresh(slot);
		} else if (op == CMOP_FORMAT) {
			result = format_card(slot);
			refresh(slot);
		} else if (idx >= 0 && idx < cm_slots[slot].nsaves) {
			s = cm_slots[slot].saves[idx];       /* the list is rebuilt below */
			if (op == CMOP_DELETE) {
				result = delete_save(slot, s.dir);
			} else if (s.prot) {
				result = CMR_PROTECTED;
			} else {
				int r = CMR_OK;
				if (req_replace && cm_find(other, s.dir) >= 0)
					r = delete_save(other, s.dir);
				if (r == CMR_OK)
					r = copy_save(slot, other, &s);
				if (r == CMR_OK && op == CMOP_MOVE)
					r = delete_save(slot, s.dir);
				result = r;
				refresh(other);
			}
			refresh(slot);
		} else
			result = CMR_FAILED;
		busy = 0;
	}
}
