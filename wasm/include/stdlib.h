/* Minimal stdlib.h for the browser build: the allocator in wasm/runtime.c. */
#ifndef VOICE_WASM_STDLIB_H
#define VOICE_WASM_STDLIB_H
#include <stddef.h>

void *malloc(size_t size);
void *calloc(size_t count, size_t size);
void free(void *pointer);

#endif
