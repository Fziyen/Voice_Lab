/* Minimal math.h for the browser build (see wasm/build.sh). The functions
 * without a WebAssembly instruction come from the page's JavaScript Math. */
#ifndef VOICE_WASM_MATH_H
#define VOICE_WASM_MATH_H

#define VW_JS(name) __attribute__((import_module("env"), import_name(#name)))

VW_JS(cos) double vw_cos(double x);
VW_JS(sin) double vw_sin(double x);
VW_JS(exp) double vw_exp(double x);
VW_JS(log) double vw_log(double x);
VW_JS(log10) double vw_log10(double x);
VW_JS(log2) double vw_log2(double x);
VW_JS(atan2) double vw_atan2(double y, double x);
VW_JS(hypot) double vw_hypot(double x, double y);
VW_JS(pow) double vw_pow(double x, double y);

#define cos(x) vw_cos(x)
#define sin(x) vw_sin(x)
#define exp(x) vw_exp(x)
#define log(x) vw_log(x)
#define log10(x) vw_log10(x)
#define log2(x) vw_log2(x)
#define atan2(y, x) vw_atan2(y, x)
#define hypot(x, y) vw_hypot(x, y)
#define pow(x, y) vw_pow(x, y)

/* WebAssembly instructions. */
#define sqrt(x) __builtin_sqrt(x)
#define fabs(x) __builtin_fabs(x)
#define floor(x) __builtin_floor(x)
#define ceil(x) __builtin_ceil(x)
#define isfinite(x) __builtin_isfinite(x)
#define isnan(x) __builtin_isnan(x)

/* C semantics (a NaN argument yields the other one), in wasm/runtime.c. */
double fmax(double x, double y);
double fmin(double x, double y);
float roundf(float x);
long lround(double x);
long long llround(double x);

#endif
