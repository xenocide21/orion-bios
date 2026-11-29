/* Test "game" for the Orion BIOS: proves the BIOS handed off to a disc executable.
   Paints the screen green with a white box in the middle. */
#include <stdint.h>
#define GP0 (*(volatile uint32_t *)0x1f801810)
#define GP1 (*(volatile uint32_t *)0x1f801814)
static void fill(uint32_t rgb, int x, int y, int w, int h) {
    GP0 = 0x02000000 | rgb;
    GP0 = (y << 16) | x;
    GP0 = (h << 16) | w;
}
int main(void) {
    GP1 = 0x00000000;            /* reset */
    GP1 = 0x08000001;            /* 320x240 NTSC 15bit */
    GP1 = 0x06c60260;            /* h range */
    GP1 = 0x07040010;            /* v range */
    GP1 = 0x05000000;            /* display at 0,0 */
    GP0 = 0xe3000000; GP0 = 0xe4000000 | (239 << 10) | 319; GP0 = 0xe5000000;
    fill(0x00a000, 0, 0, 320, 240);
    fill(0xffffff, 112, 96, 96, 48);
    GP1 = 0x03000000;            /* display on */
    for (;;) {}
}
