/* Orion PS2 BIOS - OSDSYS: memory card manager, card side (cardmgr.c).
 * The work runs on the sound thread once the boot-time card check is over;
 * the screen (osdsys.c) reads the lists and asks for operations.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License */
#ifndef ORION_CARDMGR_H
#define ORION_CARDMGR_H

enum {
	CMS_UNKNOWN,        /* not looked at yet */
	CMS_READING,
	CMS_NONE,           /* no card in the slot */
	CMS_UNFORMATTED,
	CMS_PS1,            /* a PlayStation card: shown, not managed */
	CMS_OK,
	CMS_ERROR,
	CMS_NODRIVER        /* the card driver never answered */
};

#define CM_MAX_SAVES 96

typedef struct {
	char dir[32];        /* directory name on the card */
	char title[72];      /* from icon.sys, made ASCII; the directory name if none */
	unsigned int kb;     /* space it takes, in 1 KB clusters */
	unsigned short year;
	unsigned char month, day;
	unsigned char prot;  /* the game marked it "do not copy" */
} cm_save_t;

typedef struct {
	volatile int state;  /* CMS_* */
	int free_kb;
	int nsaves;
	cm_save_t saves[CM_MAX_SAVES];
} cm_slot_t;

extern cm_slot_t cm_slots[2];

enum { CMOP_REFRESH = 1, CMOP_DELETE, CMOP_COPY, CMOP_MOVE, CMOP_FORMAT };
enum { CMR_OK = 0, CMR_FAILED = -1, CMR_NOSPACE = -2, CMR_PROTECTED = -3, CMR_NOCARD = -4 };

void cm_worker(void);
void cm_tick(void);                   /* once a frame, from the screen loop */                 /* the sound thread's loop, never returns */
int cm_ready(void);                   /* the worker is waiting for requests */
int cm_busy(void);
int cm_progress(void);                /* 0-100 for copies */
int cm_result(void);                  /* CMR_* of the last operation */
/* op on save idx of slot (idx unused for REFRESH and FORMAT); replace: the
 * other card's save of the same name is deleted first (COPY/MOVE) */
void cm_start(int op, int slot, int idx, int replace);
int cm_find(int slot, const char *dir); /* index of a save by directory name, or -1 */

#endif
