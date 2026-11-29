/* shim */
#ifndef SHIM_UNISTD
#define SHIM_UNISTD
#define SEEK_SET 0
#define SEEK_CUR 1
#define SEEK_END 2
int close(int);
int open(const char *, int, ...);
int read(int, void *, unsigned int);
int lseek(int, int, int);
#endif
