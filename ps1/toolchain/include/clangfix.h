/* clang MIPS-I lacks SYNC; fences on the single-core R3000A only need to stop the compiler. */
#pragma once
#include <stdatomic.h>
#undef atomic_signal_fence
#define atomic_signal_fence(o) __asm__ volatile("" ::: "memory")
#undef atomic_thread_fence
#define atomic_thread_fence(o) __asm__ volatile("" ::: "memory")
