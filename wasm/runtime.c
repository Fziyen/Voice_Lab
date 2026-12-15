/* The little C runtime the browser build needs instead of a libc: memory
 * functions, a heap and the few math functions WebAssembly and JavaScript's
 * Math do not provide with C semantics. Only wasm/build.sh compiles it; the
 * native builds use the platform's own libc. */
#include <stddef.h>
#include <stdint.h>

#define VW_EXPORT __attribute__((visibility("default"), used))

void *memcpy(void *destination, const void *source, size_t size) {
  __builtin_memcpy(destination, source, size);
  return destination;
}

void *memmove(void *destination, const void *source, size_t size) {
  __builtin_memmove(destination, source, size);
  return destination;
}

void *memset(void *destination, int value, size_t size) {
  __builtin_memset(destination, value, size);
  return destination;
}

double fmax(double x, double y) {
  if (__builtin_isnan(x)) return y;
  if (__builtin_isnan(y)) return x;
  return x > y ? x : y;
}

double fmin(double x, double y) {
  if (__builtin_isnan(x)) return y;
  if (__builtin_isnan(y)) return x;
  return x < y ? x : y;
}

/* Halfway cases away from zero, as C requires. */
float roundf(float x) {
  float t = __builtin_truncf(x);
  if (__builtin_fabsf(x - t) >= 0.5f) t += __builtin_copysignf(1.0f, x);
  return t;
}

static double round_away(double x) {
  double t = __builtin_trunc(x);
  if (__builtin_fabs(x - t) >= 0.5) t += __builtin_copysign(1.0, x);
  return t;
}

long lround(double x) { return (long)round_away(x); }

long long llround(double x) { return (long long)round_away(x); }

/* First-fit heap over linear memory. Each block starts with a 16-byte
 * header holding its whole size (a multiple of 16); the low bit marks it in
 * use. Neighbouring free blocks merge while malloc walks the list. The
 * engine allocates a handful of long-lived blocks, so a walk is short. */
extern unsigned char __heap_base;
#define HEADER 16
#define USED ((size_t)1)
static uintptr_t heap_start, heap_end;

static size_t *header_at(uintptr_t address) { return (size_t *)address; }

static int reserve(uintptr_t end) {
  uintptr_t have = (uintptr_t)__builtin_wasm_memory_size(0) * 65536;
  if (end <= have) return 1;
  size_t pages = (size_t)((end - have + 65535) / 65536);
  return __builtin_wasm_memory_grow(0, pages) != (size_t)-1;
}

VW_EXPORT void *malloc(size_t size) {
  if (!heap_start) {
    heap_start = ((uintptr_t)&__heap_base + 15) & ~(uintptr_t)15;
    heap_end = heap_start;
  }
  if (size > 0x7fff0000u) return NULL;
  size_t need = (size + HEADER + 15) & ~(size_t)15;
  uintptr_t at = heap_start, last_free = 0;
  while (at < heap_end) {
    size_t block = *header_at(at);
    if (block & USED) {
      at += block & ~USED;
      last_free = 0;
      continue;
    }
    for (uintptr_t next = at + block;
         next < heap_end && !(*header_at(next) & USED);
         next = at + block) {
      block += *header_at(next);
    }
    *header_at(at) = block;
    if (block >= need) {
      if (block - need >= 2 * HEADER) {
        *header_at(at + need) = block - need;
        block = need;
      }
      *header_at(at) = block | USED;
      return (void *)(at + HEADER);
    }
    last_free = at;
    at += block;
  }
  /* Extend a free block at the end, or start a new one there. */
  uintptr_t start = last_free ? last_free : heap_end;
  if (!reserve(start + need)) return NULL;
  *header_at(start) = need | USED;
  heap_end = start + need;
  return (void *)(start + HEADER);
}

VW_EXPORT void *calloc(size_t count, size_t size) {
  if (size && count > (size_t)-1 / size) return NULL;
  void *pointer = malloc(count * size);
  if (pointer) __builtin_memset(pointer, 0, count * size);
  return pointer;
}

VW_EXPORT void free(void *pointer) {
  if (!pointer) return;
  *header_at((uintptr_t)pointer - HEADER) &= ~USED;
}
