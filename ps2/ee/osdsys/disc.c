/* Orion PS2 BIOS - OSDSYS: finding and starting a PS2 disc.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Reads cdrom0:\SYSTEM.CNF through the IOP (FILEIO over SIF RPC) and takes
 * the program from its BOOT2 line. */
#include <kernel.h>
#include <sifrpc.h>
#include <sifdma.h>
#include <fileio.h>
#include <loadfile.h>
#include <iopcontrol.h>
#include <libmc.h>
#include <libpad.h>
#include "card.h"
#include "cardmgr.h"

extern int cm_driver_ok;

int printf(const char *fmt, ...);
#define puts_card(s) printf("%s", s)

static int rpc_up;

static void rpc_init(void)
{
	if (rpc_up)
		return;
	while (!(sceSifGetReg(SIF_REG_SMFLAG) & SIF_STAT_BOOTEND))
		;
	sceSifInitRpc(0);
	rpc_up = 1;
}

/* Starts the boot sound on the IOP: returns once it is playing. */
void sound_start(void)
{
	rpc_init();
	SifLoadFileInit();
	if (SifLoadModule("rom0:LIBSD", 0, 0) >= 0)
		SifLoadModule("rom0:ORIONSND", 0, 0);
	SifLoadFileExit();
}

/* Starts sound_start in a thread of its own, so the boot screen runs even
 * while the IOP is still busy (or never answers). The sound thread gets the
 * higher priority: it sleeps on the SIF RPC replies, and the screen loop,
 * which polls the GS without sleeping, runs whenever it is waiting. */
extern void *_gp;
static u8 snd_stack[0x4000] __attribute__((aligned(16)));

/* ---- memory card check (runs on the sound thread, after the sound) ------
 * Loads the ROM's controller and card drivers, then looks at both slots. An
 * unformatted PS2 card is offered for formatting: the boot screen shows the
 * prompt and reads the controller, card_decide() hands the answer over. */
static volatile int card_st = CARD_CHECKING, card_sl, card_dec;
static int card_sema = -1;
static u8 padbuf[256] __attribute__((aligned(64)));
static volatile int pad_ok;

int card_state(int *slot)
{
	if (slot)
		*slot = card_sl;
	return card_st;
}

void card_decide(int d)
{
	card_dec = d;
	if (card_sema >= 0)
		SignalSema(card_sema);
}

unsigned int card_buttons(void)
{
	struct padButtonStatus b;
	int st;
	if (!pad_ok)
		return 0;
	st = padGetState(0, 0);
	/* EXECCMD is "stable, a mode request still pending": the buttons are good */
	if (st != PAD_STATE_STABLE && st != PAD_STATE_FINDCTP1 && st != PAD_STATE_EXECCMD)
		return 0;
	if (!padRead(0, 0, &b))
		return 0;
	return 0xFFFF ^ b.btns;
}

/* before starting a program: the controller driver DMAs into our memory */
void card_shutdown(void)
{
	/* Leave the IOP clean for the disc, as the original loader does:
	 * reboot it instead of closing each driver. The pad driver keeps
	 * sending pad data into this program's memory (which the game is about
	 * to be loaded over) until it is stopped, and its close call can wait
	 * forever on PCSX2. */
	if (pad_ok) {
		pad_ok = 0;
		while (!SifIopReset("", 0))
			;
		while (!SifIopSync())
			;
		printf("# OSDSYS: IOP rebooted for the disc\n");
	}
}

static void card_check(void)
{
	static const char *mods[] = { "rom0:SIO2MAN", "rom0:PADMAN", "rom0:MCMAN", "rom0:MCSERV" };
	ee_sema_t sp;
	int i, slot, type, freec, format, cmd, res;
	sp.init_count = 0;
	sp.max_count = 1;
	sp.option = 0;
	card_sema = CreateSema(&sp);
	SifLoadFileInit();
	for (i = 0; i < 4; i++)
		if (SifLoadModule(mods[i], 0, 0) < 0)
			printf("# OSDSYS: cannot load %s\n", mods[i]);
	SifLoadFileExit();
	if (padInit(0) == 1 && padPortOpen(0, 0, padbuf))
		pad_ok = 1;
	if (mcInit(MC_TYPE_XMC) < 0) {
		puts_card("# OSDSYS: memory card driver not answering\n");
		card_st = CARD_DONE;
		return;
	}
	cm_driver_ok = 1;
	for (slot = 0; slot < 2; slot++) {
		type = format = 0;
		res = -10;
		for (i = 0; i < 2; i++) {           /* the first call reports a "new" card */
			mcGetInfo(slot, 0, &type, &freec, &format);
			mcSync(0, &cmd, &res);
		}
		printf("# OSDSYS: card slot %d: type %d, formatted %d (result %d)\n", slot + 1, type, format, res);
		if (type != sceMcTypePS2 || !(res == sceMcResNoFormat || (res >= -1 && !format)))
			continue;
		card_sl = slot;
		card_st = CARD_PROMPT;
		WaitSema(card_sema);
		if (card_dec != 1) {
			printf("# OSDSYS: slot %d left unformatted\n", slot + 1);
			continue;
		}
		card_st = CARD_FORMATTING;
		mcFormat(slot, 0);
		mcSync(0, &cmd, &res);
		printf("# OSDSYS: formatting slot %d: %s (%d)\n", slot + 1, res == 0 ? "done" : "failed", res);
		card_st = res == 0 ? CARD_FORMATTED : CARD_FAILED;
		WaitSema(card_sema);                 /* the screen shows the result, then answers */
	}
	card_st = CARD_DONE;
}

static void sound_thread(void *arg)
{
	(void)arg;
	sound_start();
	card_check();
	cm_worker();                 /* then serves the memory card screen */
}

void sound_start_async(void)
{
	ee_thread_t t;
	int id;
	ChangeThreadPriority(GetThreadId(), 2);
	t.func = (void *)sound_thread;
	t.stack = snd_stack;
	t.stack_size = sizeof(snd_stack);
	t.gp_reg = &_gp;
	t.initial_priority = 1;
	t.attr = 0;
	t.option = 0;
	id = CreateThread(&t);
	if (id < 0 || StartThread(id, 0) < 0)
		sound_start();               /* no thread: do it here */
}

/* Returns 1 and the boot path for a PS2 disc, 0 when there is none (yet),
 * -1 for a disc this BIOS can't start (a PlayStation 1 disc). */
int disc_find_boot(char *path, int size)
{
	static char cnf[2048];
	int fd, n, i;
	rpc_init();
	fd = fioOpen("cdrom0:\\SYSTEM.CNF;1", O_RDONLY);
	if (fd < 0)
		return 0;
	n = fioRead(fd, cnf, sizeof(cnf) - 1);
	fioClose(fd);
	if (n <= 0)
		return 0;
	cnf[n] = 0;
	for (i = 0; i < n; i++) {
		const char *p = &cnf[i];
		int k = 0;
		if (i && cnf[i - 1] != '\n' && cnf[i - 1] != '\r')
			continue;
		if (p[0] != 'B' || p[1] != 'O' || p[2] != 'O' || p[3] != 'T')
			continue;
		if (p[4] != '2')
			return -1;                  /* BOOT = cdrom:... : a PS1 disc */
		p += 5;
		while (*p == ' ' || *p == '\t' || *p == '=')
			p++;
		while (*p && *p != '\r' && *p != '\n' && k < size - 1)
			path[k++] = *p++;
		while (k && (path[k - 1] == ' ' || path[k - 1] == '\t'))
			k--;
		path[k] = 0;
		return k ? 1 : 0;
	}
	return 0;
}
