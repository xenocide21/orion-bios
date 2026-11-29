// Reference: Handy's lynx_decrypt on the test cart's first frame.
#include <cstdio>
#include <cstdlib>
void lynx_decrypt(unsigned char *result, const unsigned char *encrypted, const int length);
int main(int argc, char **argv) {
  static unsigned char cart[65536], out[1024];
  FILE *f = fopen(argv[1], "rb"); fseek(f, 64, SEEK_SET); fread(cart, 1, sizeof cart, f); fclose(f);
  lynx_decrypt(out, cart, 51);
  int blocks = 256 - cart[0];
  fwrite(out, 1, 50 * blocks, stdout);
}
