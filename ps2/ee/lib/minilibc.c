/* Orion PS2 BIOS - the few C library functions the EE programs need.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License */
#include <stddef.h>
#include <stdarg.h>

void *memcpy(void *d, const void *s, size_t n)
{
	unsigned char *a = d;
	const unsigned char *b = s;
	while (n--)
		*a++ = *b++;
	return d;
}
void *memset(void *d, int c, size_t n)
{
	unsigned char *a = d;
	while (n--)
		*a++ = (unsigned char)c;
	return d;
}
int memcmp(const void *x, const void *y, size_t n)
{
	const unsigned char *a = x, *b = y;
	for (; n; n--, a++, b++)
		if (*a != *b)
			return *a - *b;
	return 0;
}
size_t strlen(const char *s)
{
	size_t n = 0;
	while (s[n])
		n++;
	return n;
}
char *strcpy(char *d, const char *s)
{
	char *r = d;
	while ((*d++ = *s++))
		;
	return r;
}
char *strncpy(char *d, const char *s, size_t n)
{
	char *r = d;
	while (n && *s) {
		*d++ = *s++;
		n--;
	}
	while (n--)
		*d++ = 0;
	return r;
}
int strcmp(const char *a, const char *b)
{
	while (*a && *a == *b)
		a++, b++;
	return (unsigned char)*a - (unsigned char)*b;
}
int strncmp(const char *a, const char *b, size_t n)
{
	for (; n; n--, a++, b++) {
		if (*a != *b)
			return (unsigned char)*a - (unsigned char)*b;
		if (!*a)
			return 0;
	}
	return 0;
}

/* printf family: minimal (%s %d %u %x %c %p, width and 0 padding) */
int vsnprintf(char *buf, size_t size, const char *fmt, va_list ap)
{
	size_t n = 0;
#define PUT(c) do { if (n + 1 < size) buf[n] = (c); n++; } while (0)
	for (; *fmt; fmt++) {
		char tmp[12], pad = ' ';
		int width = 0, len = 0, neg = 0;
		unsigned int v;
		const char *s;
		if (*fmt != '%') {
			PUT(*fmt);
			continue;
		}
		fmt++;
		if (*fmt == '0')
			pad = '0', fmt++;
		while (*fmt >= '0' && *fmt <= '9')
			width = width * 10 + *fmt++ - '0';
		while (*fmt == 'l')
			fmt++;
		switch (*fmt) {
		case 's':
			s = va_arg(ap, const char *);
			if (!s)
				s = "(null)";
			while (s[len])
				len++;
			while (width-- > len)
				PUT(' ');
			while (*s)
				PUT(*s++);
			continue;
		case 'c':
			PUT((char)va_arg(ap, int));
			continue;
		case 'd': case 'i': {
			int x = va_arg(ap, int);
			if (x < 0)
				neg = 1, v = (unsigned int)-x;
			else
				v = (unsigned int)x;
			do tmp[len++] = (char)('0' + v % 10); while ((v /= 10));
			break;
		}
		case 'u':
			v = va_arg(ap, unsigned int);
			do tmp[len++] = (char)('0' + v % 10); while ((v /= 10));
			break;
		case 'x': case 'X': case 'p':
			v = va_arg(ap, unsigned int);
			do tmp[len++] = "0123456789abcdef"[v & 15]; while ((v >>= 4));
			break;
		case '%':
			PUT('%');
			continue;
		default:
			PUT(*fmt);
			continue;
		}
		if (neg)
			tmp[len++] = '-';
		while (width-- > len)
			PUT(pad);
		while (len)
			PUT(tmp[--len]);
	}
	if (size)
		buf[n < size ? n : size - 1] = 0;
	return (int)n;
#undef PUT
}
int snprintf(char *buf, size_t size, const char *fmt, ...)
{
	va_list ap;
	int r;
	va_start(ap, fmt);
	r = vsnprintf(buf, size, fmt, ap);
	va_end(ap);
	return r;
}
int printf(const char *fmt, ...)
{
	char b[256];
	va_list ap;
	const char *p;
	va_start(ap, fmt);
	vsnprintf(b, sizeof(b), fmt, ap);
	va_end(ap);
	for (p = b; *p; p++) {
		if (*p == '\n')
			*(volatile unsigned char *)0xB000F180 = '\r';
		*(volatile unsigned char *)0xB000F180 = (unsigned char)*p;
	}
	return 0;
}
size_t strlcpy(char *d, const char *s, size_t n)
{
	size_t len = strlen(s);
	if (n) {
		size_t c = len >= n ? n - 1 : len;
		memcpy(d, s, c);
		d[c] = 0;
	}
	return len;
}
