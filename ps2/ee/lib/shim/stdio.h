#ifndef SHIM_STDIO_H
#define SHIM_STDIO_H
#include <stdarg.h>
typedef unsigned int size_t;
int printf(const char *fmt, ...);
int snprintf(char *buf, size_t n, const char *fmt, ...);
int vsnprintf(char *buf, size_t n, const char *fmt, va_list ap);
#endif
