/* Minimal string.h for the browser build, in wasm/runtime.c. */
#ifndef VOICE_WASM_STRING_H
#define VOICE_WASM_STRING_H
#include <stddef.h>

void *memcpy(void *destination, const void *source, size_t size);
void *memmove(void *destination, const void *source, size_t size);
void *memset(void *destination, int value, size_t size);

#endif
