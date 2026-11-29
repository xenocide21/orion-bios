/* Native harness for the Orion binjgb fork with boot ROM support.
 * gbharness rom.gb boot.bin|- cgbboot.bin|- frames out_prefix
 * Writes out_prefix.rgba (all frames, 160x144 RGBA), out_prefix.wav,
 * and prints the WRAM handoff record + PC when the boot ROM unmaps. */
#include "emulator.c"
#include <stdio.h>
static FileData load(const char* p) {
  FileData f = {0};
  if (!p || !strcmp(p, "-")) return f;
  FILE* fp = fopen(p, "rb"); if (!fp) { perror(p); exit(1); }
  fseek(fp, 0, SEEK_END); f.size = ftell(fp); fseek(fp, 0, SEEK_SET);
  f.data = malloc(f.size); fread(f.data, 1, f.size, fp); fclose(fp); return f;
}
static void wle(FILE* f, u32 v, int n) { while (n--) { fputc(v & 255, f); v >>= 8; } }
int main(int argc, char** argv) {
  if (argc < 6) { fprintf(stderr, "usage\n"); return 1; }
  EmulatorInit init = {0};
  init.rom = load(argv[1]);
  init.dmg_boot_rom = load(argv[2]);
  init.cgb_boot_rom = load(argv[3]);
  init.audio_frequency = 44100; init.audio_frames = 2048;
  init.random_seed = 0xcabba6e5;
  int frames = atoi(argv[4]);
  Emulator* e = emulator_new(&init);
  if (!e) { fprintf(stderr, "load failed\n"); return 1; }
  char path[512];
  snprintf(path, sizeof path, "%s.rgba", argv[5]); FILE* fv = fopen(path, "wb");
  snprintf(path, sizeof path, "%s.wav", argv[5]); FILE* fa = fopen(path, "wb");
  fwrite("RIFF\0\0\0\0WAVEfmt ", 1, 16, fa); wle(fa, 16, 4); wle(fa, 1, 2); wle(fa, 2, 2);
  wle(fa, 44100, 4); wle(fa, 44100 * 4, 4); wle(fa, 4, 2); wle(fa, 16, 2);
  fwrite("data\0\0\0\0", 1, 8, fa);
  u32 nsamp = 0; int handoff_frame = -1; int peak = 0;
  AudioBuffer* ab = emulator_get_audio_buffer(e);
  for (int fr = 0; fr < frames; ++fr) {
    Ticks until = emulator_get_ticks(e) + PPU_FRAME_TICKS * 2;  /* stop at the next new frame */
    for (;;) {
      EmulatorEvent ev = emulator_run_until(e, until);
      if (handoff_frame < 0 && !e->state.boot_rom_active) {
        handoff_frame = fr;
        printf("boot ROM unmapped at frame %d, PC=%04x\n", fr, REG.PC);
      }
      if (ev & (EMULATOR_EVENT_AUDIO_BUFFER_FULL | EMULATOR_EVENT_UNTIL_TICKS | EMULATOR_EVENT_NEW_FRAME)) {
        for (u8* p = ab->data; p < ab->position; ++p) {
          int s = ((int)*p - 128) * 128; if (abs(s) > peak) peak = abs(s);
          wle(fa, (u16)(int16_t)s, 2);
        }
        nsamp += (ab->position - ab->data) / 2; ab->position = ab->data;
      }
      if (ev & EMULATOR_EVENT_INVALID_OPCODE) { printf("invalid opcode PC=%04x\n", REG.PC); return 2; }
      if (ev & (EMULATOR_EVENT_NEW_FRAME | EMULATOR_EVENT_UNTIL_TICKS)) break;
    }
    fwrite(*emulator_get_frame_buffer(e), 1, sizeof(FrameBuffer), fv);
    if (getenv("GBH_TRACE")) {  /* print a WRAM byte (hex offset) each frame */
      printf("trace %d %02x\n", fr, e->state.wram.data[strtol(getenv("GBH_TRACE"), 0, 16)]);
    }
  }
  fseek(fa, 4, SEEK_SET); wle(fa, 36 + nsamp * 4, 4); fseek(fa, 40, SEEK_SET); wle(fa, nsamp * 4, 4);
  fclose(fa); fclose(fv);
  u8* w = e->state.wram.data;
  printf("handoff: SP=%02x%02x A=%02x F=%02x B=%02x C=%02x D=%02x E=%02x H=%02x L=%02x marker=%02x\n",
         w[1], w[0], w[2], w[9], w[3], w[4], w[5], w[6], w[7], w[8], w[0x10]);
  printf("audio peak %d samples %u, cgb=%d\n", peak, nsamp, IS_CGB);
  return 0;
}
