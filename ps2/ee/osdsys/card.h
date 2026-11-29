/* Orion PS2 BIOS - OSDSYS: memory card format prompt (disc.c <-> osdsys.c).
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License */
#ifndef ORION_CARD_H
#define ORION_CARD_H
enum { CARD_CHECKING, CARD_PROMPT, CARD_FORMATTING, CARD_FORMATTED, CARD_FAILED, CARD_DONE };
int card_state(int *slot);          /* CARD_*, and the slot it is about */
void card_decide(int d);            /* 1: format, 2: skip, 0: result seen */
unsigned int card_buttons(void);    /* controller 1, pressed buttons (PAD_*) or 0 */
void card_shutdown(void);           /* call before starting a program */
#endif
