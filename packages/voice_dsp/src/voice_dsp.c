#include "voice_dsp.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#define PI 3.14159265358979323846
#define MAX_FRAME 800
#define FFT 1024
#define HISTORY 1024
#define KAISER 1024
#define RAW_WINDOW 9600
#define ORDER 18
struct vd_state {
  int rate, arate, frame, hop, fill, since, stable, order, lpc_frame, diagnostic_ready, auto_order;
  vd_diagnostics diagnostics;
  vd_phonation phonation;
  double hann[MAX_FRAME];
  int64_t input_count;
  double next_output, half, cutoff, kaiser[KAISER+1];
  float ceiling, previous_pitch;
  /* Background level: the last 50 frames heard WITHOUT voice. */
  float level_history[50]; int level_count, level_pos, unvoiced_run;
  float pending[2]; int pending_count;
  float history[HISTORY], window[MAX_FRAME], raw[RAW_WINDOW];
  double raw_energy; int raw_fill, raw_clipped;
  double re[FFT], im[FFT], yin[MAX_FRAME], envelope[801];
};
/* Modified Bessel function I0 (power series), for the Kaiser window. */
static double bessel_i0(double x) {
  double sum=1, term=1, q=x*x/4;
  for (int k=1;k<60 && term>sum*1e-17;++k) { term*=q/((double)k*k); sum+=term; }
  return sum;
}
vd_state *vd_create(int32_t rate, float ceiling) {
  return vd_create_config(rate, ceiling, 0, 50);
}
vd_state *vd_create_config(int32_t rate, float ceiling, int32_t order, float window_ms) {
  if (rate < 8000 || rate > 192000 || !isfinite(ceiling) ||
      ceiling < 4000 || ceiling > 8000 || ceiling > rate / 2.0 ||
      (order != 0 && (order < 6 || order > ORDER || order % 2)) ||
      !isfinite(window_ms) || window_ms < 20 || window_ms > 50) return NULL;
  vd_state *s = calloc(1, sizeof(*s));
  if (!s) return NULL;
  s->rate = rate; s->ceiling = ceiling;
  s->arate = (int)lround(2 * ceiling);
  s->frame = s->arate / 20; s->hop = s->arate / 50;
  s->order = order ? order : 2+s->arate/1000;
  s->auto_order = order == 0;
  s->lpc_frame = (int)floor(s->arate*(double)window_ms/1000);
  /* Resampler filter, see vd_process. */
  s->half = 10.0*rate/s->arate; s->cutoff = 0.5*s->arate/rate;
  for (int i=0;i<=KAISER;++i) {
    double u=(double)i/KAISER;
    s->kaiser[i]=bessel_i0(5*sqrt(fmax(0,1-u*u)))/bessel_i0(5);
  }
  for (int i=0;i<s->frame;++i) s->hann[i]=0.5-0.5*cos(2*PI*i/(s->frame-1));
  vd_reset(s); return s;
}
void vd_reset(vd_state *s) {
  if (!s) return;
  s->fill = s->since = s->stable = s->diagnostic_ready = 0; s->input_count = 0;
  s->level_count = s->level_pos = s->pending_count = 0;
  s->unvoiced_run = 2; /* the start of a stream counts as a pause */
  memset(&s->diagnostics, 0, sizeof(s->diagnostics));
  memset(&s->phonation, 0, sizeof(s->phonation));
  s->next_output = s->half; s->previous_pitch = 0;
  s->raw_energy=0; s->raw_fill=s->raw_clipped=0;
  memset(s->raw,0,sizeof(s->raw));
  memset(s->history, 0, sizeof(s->history));
  memset(s->window, 0, sizeof(s->window));
}
void vd_destroy(vd_state *s) { if (s) { memset(s, 0, sizeof(*s)); free(s); } }
int32_t vd_copy_diagnostics(vd_state *s, vd_diagnostics *result) {
  if (!s || !result) return -1;
  memcpy(result, &s->diagnostics, sizeof(*result));
  return s->diagnostic_ready;
}
int32_t vd_copy_phonation(vd_state *s, vd_phonation *result) {
  if (!s || !result) return -1;
  memcpy(result, &s->phonation, sizeof(*result));
  return s->diagnostic_ready;
}
const char *vd_error(int32_t code) {
  switch (code) {
    case -1: return "Invalid pointer or input count";
    case -2: return "Non-finite or out-of-range PCM";
    case -3: return "Invalid timestamp";
    default: return "OK";
  }
}
static void fft(vd_state *s) {
  for (int i=1,j=0; i<FFT; ++i) {
    int bit=FFT>>1;
    for (; j&bit; bit>>=1) j^=bit;
    j^=bit;
    if (i<j) { double t=s->re[i]; s->re[i]=s->re[j]; s->re[j]=t; }
  }
  for (int len=2; len<=FFT; len*=2) {
    double angle=-2*PI/len;
    for (int i=0; i<FFT; i+=len) {
      for (int j=0; j<len/2; ++j) {
        double wr=cos(angle*j), wi=sin(angle*j);
        int a=i+j,b=a+len/2;
        double tr=wr*s->re[b]-wi*s->im[b], ti=wr*s->im[b]+wi*s->re[b];
        s->re[b]=s->re[a]-tr; s->im[b]=s->im[a]-ti;
        s->re[a]+=tr; s->im[a]+=ti;
      }
    }
  }
}
/* Interpolated trough depth avoids treating high-frequency integer-lag
 * quantization as evidence for a longer acoustic period. */
static double yin_depth(vd_state *s,int lag) {
  double a=s->yin[lag-1],b=s->yin[lag],c=s->yin[lag+1],denom=a-2*b+c;
  return denom>1e-12?fmax(0,b-(a-c)*(a-c)/(8*denom)):b;
}
static float pitch(vd_state *s, float *periodicity) {
  /* Include both neighbours of the lowest-frequency trough. */
  int maxlag=(int)ceil(s->arate/65.0), minlag=s->arate/600;
  int last=maxlag+1, n=s->frame-last;
  double sum=0;
  s->yin[0]=1;
  for (int lag=1; lag<=last; ++lag) {
    double d=0;
    for (int i=0; i<n; ++i) { double v=s->window[i]-s->window[i+lag]; d+=v*v; }
    sum+=d; s->yin[lag]=sum>1e-15 ? d*lag/sum : 1;
  }
  for (int lag=minlag; lag<=maxlag; ++lag) {
    if (s->yin[lag]<0.15) {
      while (lag<maxlag && s->yin[lag+1]<s->yin[lag]) ++lag;
      // Do not interpolate an unfinished trough or an out-of-search edge.
      if (s->yin[lag]>s->yin[lag+1]) break;
      /* A shallow half-period dip from a dominant second harmonic can pass
       * YIN's first threshold. Prefer the full-period trough only with strong
       * measured evidence: >=0.01 absolute and >=5-fold CMND improvement,
       * within two samples of 2x lag. Pure second-only tones have no such
       * evidence and must retain their actual period. No previous-F0 coercion.
       * This is an engineering rule validated on fixtures, not human speech. */
      double depth=yin_depth(s,lag);
      if (depth>0.01 && 2*lag-2>=minlag && 2*lag-2<=maxlag) {
        int upper=2*lag+2<maxlag?2*lag+2:maxlag;
        int best=upper;
        for(int k=2*lag-2;k<=upper;++k)if(s->yin[k]<s->yin[best])best=k;
        if(yin_depth(s,best)<depth*0.2 &&
           depth-yin_depth(s,best)>0.01 &&
           s->yin[best]<=s->yin[best-1] && s->yin[best]<=s->yin[best+1])lag=best;
      }
      /* Octave-up guard for real voices: a strong harmonic (often F1 near
       * 2-4 x F0 in close vowels) can make a fraction of the real period
       * pass the threshold first. If that trough is only moderate (>= 0.05)
       * and a whole multiple k*lag (k = 2..4) is clearly deeper (at most half
       * the depth and >= 0.03 lower),
       * the longer period is the voice's. A truly periodic signal at `lag`
       * has equally deep multiples, so it keeps its pitch. Measured on the
       * Hillenbrand corpus (see docs/FORMANT_VALIDATION.md). */
      {
        double here=yin_depth(s,lag); int best=lag; double bestDepth=here;
        for (int k=2;k<=4;++k) {
          int centre=k*lag; if (centre-2<minlag || centre+2>maxlag) break;
          int m=centre-2; for (int j=centre-2;j<=centre+2;++j) if (s->yin[j]<s->yin[m]) m=j;
          if (s->yin[m]>s->yin[m-1] || s->yin[m]>s->yin[m+1]) continue;
          double dk=yin_depth(s,m);
          if (here>=0.05 && dk<=here*0.5 && here-dk>=0.03 && dk<bestDepth) { best=m; bestDepth=dk; }
        }
        lag=best;
      }
      /* Above-ceiling alias rejection. A fundamental above 600 Hz has a period
       * shorter than minlag, so the first in-range trough is a whole multiple of
       * the real period (e.g. 996 Hz -> ~499 Hz). If an equally deep trough
       * exists below minlag and the chosen lag is an integer multiple of it, the
       * real pitch is out of range: report unavailable rather than a false
       * sub-octave. A dominant-H2 voice keeps its full period because H1/H3
       * invert at the half period, leaving that trough measurably shallower. */
      {
        double chosen=yin_depth(s,lag);
        for (int k=2; k<minlag; ++k) {
          if (s->yin[k]>=0.15 || s->yin[k]>s->yin[k-1] || s->yin[k]>s->yin[k+1])
            continue;
          double sub=yin_depth(s,k);
          int multiple=(int)lround((double)lag/k);
          if (multiple>=2 && fabs(lag-(double)multiple*k)<=1.5 &&
              sub<0.05 && sub<=fmax(chosen*2,chosen+0.02)) {
            *periodicity=0; return 0;
          }
        }
      }
      double a=s->yin[lag-1], b=s->yin[lag], c=s->yin[lag+1];
      double denom=a-2*b+c, offset=fabs(denom)>1e-12 ? 0.5*(a-c)/denom : 0;
      if (!isfinite(offset) || fabs(offset)>1) break;
      double frequency=s->arate/(lag+offset);
      /* Nominal 65..600 Hz search; allow <=1Hz edge interpolation error,
       * without clamping a measured value into the range. */
      if (!isfinite(frequency) || frequency<64.5 || frequency>601) break;
      *periodicity=(float)(1-b);
      return (float)frequency;
    }
  }
  *periodicity=0; return 0;
}
/* A voice has a rich harmonic series shaped by the vocal tract; tones with a
 * handful of partials (with or without noise) have no formants at all, but
 * LPC would still place poles on their partials. Count distinct harmonics of
 * f0 up to 3.5 kHz that stand >= 6 dB above the dips either side and within
 * 35 dB of the strongest bin; at least five are needed (four at very high
 * pitch, where fewer fit below 3.5 kHz). */
static int voice_like(const vd_result *r) {
  if (r->f0_hz<=0) return 0;
  double binhz=(double)r->analysis_rate/FFT, top=-200;
  for (int i=1;i<VD_BINS;++i) if (r->spectrum_db[i]>top) top=r->spectrum_db[i];
  int nmax=(int)floor(3500/r->f0_hz), count=0;
  if (nmax<5) return 0;
  for (int k=1;k<=nmax;++k) {
    double centre=k*r->f0_hz/binhz, half=0.5*r->f0_hz/binhz;
    int lo=(int)floor(centre-2), hi=(int)ceil(centre+2);
    if (lo<1 || hi>=VD_BINS-1) break;
    double peak=-200; for (int i=lo;i<=hi;++i) if (r->spectrum_db[i]>peak) peak=r->spectrum_db[i];
    int a=(int)lround(centre-half), b=(int)lround(centre+half);
    if (a<1) a=1; if (b>=VD_BINS) b=VD_BINS-1;
    double left=r->spectrum_db[a], right=r->spectrum_db[b];
    for (int i=a;i<lo;++i) if (r->spectrum_db[i]<left) left=r->spectrum_db[i];
    for (int i=hi+1;i<=b;++i) if (r->spectrum_db[i]<right) right=r->spectrum_db[i];
    if (peak-fmax(left,right)>=6 && peak>=top-35) ++count;
  }
  int need=nmax-1<5 ? nmax-1 : 5;
  return count>=need;
}
/* Roots of the LPC polynomial: z^p + a1 z^(p-1) + ... + ap, found with
 * Laguerre's method and deflation, then polished on the full polynomial.
 * Returns the number of roots found (p on success). */
typedef struct { double re, im; } vd_cpx;
static vd_cpx c_add(vd_cpx a, vd_cpx b) { return (vd_cpx){a.re+b.re, a.im+b.im}; }
static vd_cpx c_sub(vd_cpx a, vd_cpx b) { return (vd_cpx){a.re-b.re, a.im-b.im}; }
static vd_cpx c_mul(vd_cpx a, vd_cpx b) { return (vd_cpx){a.re*b.re-a.im*b.im, a.re*b.im+a.im*b.re}; }
static vd_cpx c_div(vd_cpx a, vd_cpx b) {
  double d=b.re*b.re+b.im*b.im; if (d<1e-300) d=1e-300;
  return (vd_cpx){(a.re*b.re+a.im*b.im)/d, (a.im*b.re-a.re*b.im)/d};
}
static double c_abs(vd_cpx a) { return hypot(a.re, a.im); }
static vd_cpx c_sqrt(vd_cpx a) {
  double m=c_abs(a); double r=sqrt(fmax(0,(m+a.re)/2)), i=sqrt(fmax(0,(m-a.re)/2));
  return (vd_cpx){r, a.im<0 ? -i : i};
}
/* c[0..m] ascending powers. Refines *x towards a root. */
static int laguerre(const vd_cpx *c, int m, vd_cpx *x) {
  static const double frac[9]={0,.5,.25,.75,.13,.38,.62,.88,1};
  for (int iter=1; iter<=80; ++iter) {
    vd_cpx b=c[m], d={0,0}, f={0,0};
    double err=c_abs(b), ax=c_abs(*x);
    for (int j=m-1;j>=0;--j) {
      f=c_add(c_mul(*x,f),d); d=c_add(c_mul(*x,d),b); b=c_add(c_mul(*x,b),c[j]);
      err=c_abs(b)+ax*err;
    }
    if (c_abs(b)<=err*1e-14) return 1;
    vd_cpx g=c_div(d,b), g2=c_mul(g,g), h=c_sub(g2,c_mul((vd_cpx){2,0},c_div(f,b)));
    vd_cpx sq=c_sqrt(c_mul((vd_cpx){m-1,0},c_sub(c_mul((vd_cpx){m,0},h),g2)));
    vd_cpx gp=c_add(g,sq), gm=c_sub(g,sq);
    if (c_abs(gp)<c_abs(gm)) gp=gm;
    vd_cpx dx = fmax(c_abs(gp),0)>0 ? c_div((vd_cpx){m,0},gp)
        : (vd_cpx){(1+ax)*cos(iter),(1+ax)*sin(iter)};
    vd_cpx x1=c_sub(*x,dx);
    if (x->re==x1.re && x->im==x1.im) return 1;
    if (iter%10) *x=x1; else *x=c_sub(*x,c_mul((vd_cpx){frac[iter/10],0},dx));
  }
  return 0;
}
static int lpc_roots(const double *a, int p, vd_cpx *roots) {
  vd_cpx c[ORDER+1], w[ORDER+1];
  for (int i=0;i<=p;++i) { c[i]=(vd_cpx){a[p-i],0}; w[i]=c[i]; }
  for (int j=p;j>=1;--j) {
    vd_cpx x={.9*cos(PI*(j-.5)/p),.9*sin(PI*(j-.5)/p)};
    if (!laguerre(w,j,&x)) return 0;
    if (fabs(x.im)<=2e-12*fabs(x.re)) x.im=0;
    roots[j-1]=x;
    vd_cpx b=w[j];
    for (int k=j-1;k>=0;--k) { vd_cpx t2=w[k]; w[k]=b; b=c_add(c_mul(x,b),t2); }
  }
  for (int j=0;j<p;++j) if (!laguerre(c,p,&roots[j])) return 0;
  return p;
}
/* Weighted linear prediction (covariance method): each sample's prediction
 * error counts in proportion to the energy of the previous millisecond, so
 * the strong closed-glottis part of each pitch period dominates and the
 * harmonics pull the poles less than in autocorrelation LPC, above all for
 * high voices. Errors run to the end of the p-sample zero tail. Solved by
 * Cholesky; returns 0 if the system is not positive definite.
 * Synthetic vowels with known formants: F1 error 3.1% -> 1.6%. */
static int weighted_lpc(const double *x, int n, int p, int m, double *a) {
  double w[MAX_FRAME+ORDER], R[ORDER+1][ORDER+1]={{0}}, L[ORDER][ORDER], y[ORDER];
  double power=0;
  for (int i=0;i<n;++i) power+=x[i]*x[i];
  double floor_w=1e-6*(power/n+1e-12);
  for (int t=0;t<n+p;++t) {
    double e=floor_w;
    for (int j=t-m<0?0:t-m;j<t && j<n;++j) e+=x[j]*x[j];
    w[t]=e;
  }
  for (int t=0;t<n+p;++t) {
    double v[ORDER+1];
    for (int i=0;i<=p;++i) v[i]=t-i>=0 && t-i<n ? x[t-i] : 0;
    for (int i=0;i<=p;++i) if (v[i]!=0) for (int j=0;j<=i;++j) R[i][j]+=w[t]*v[i]*v[j];
  }
  for (int i=0;i<p;++i) for (int j=0;j<=i;++j) {
    double v=R[i+1][j+1];
    for (int k=0;k<j;++k) v-=L[i][k]*L[j][k];
    if (i==j) { if (!(v>0) || !isfinite(v)) return 0; L[i][i]=sqrt(v); }
    else L[i][j]=v/L[j][j];
  }
  for (int i=0;i<p;++i) {
    double v=-R[i+1][0];
    for (int k=0;k<i;++k) v-=L[i][k]*y[k];
    y[i]=v/L[i][i];
  }
  a[0]=1;
  for (int i=p-1;i>=0;--i) {
    double v=y[i];
    for (int k=i+1;k<p;++k) v-=L[k][i]*a[k+1];
    a[i+1]=v/L[i][i];
    if (!isfinite(a[i+1])) return 0;
  }
  return 1;
}
/* Polynomial 1+a1 z^-1+...+ap z^-p with the given roots. */
static void roots_to_poly(const vd_cpx *roots, int p, double *a) {
  vd_cpx c[ORDER+1]={{1,0}};
  for (int k=0;k<p;++k) for (int i=k+1;i>=1;--i) c[i]=c_sub(c[i],c_mul(roots[k],c[i-1]));
  for (int i=0;i<=p;++i) a[i]=c[i].re;
}
/* LPC on the pre-emphasised (50 Hz), Hamming-windowed frame. The
 * autocorrelation fit gates the frame (energy, stability, residual); the
 * formants come from the poles of the weighted LP fit, with any pole outside
 * the unit circle reflected inside. Weak or broad poles and implausible
 * triples are rejected. The weighted fit's envelope and its peaks are kept
 * for diagnostics. */
static int formants(vd_state *s, vd_result *r) {
  /* Automatic order follows the measured pitch, not any assumption about the
   * speaker: above 160 Hz the harmonics are sparse enough that the usual
   * order (2 + rate/1000) fits individual harmonics as false resonances, so
   * two fewer coefficients are used. Validated on the Hillenbrand corpus. */
  int order=s->auto_order && r->f0_hz>=160 ? s->order-2 : s->order;
  int n=s->lpc_frame, start=(s->frame-n)/2;
  vd_diagnostics *d=&s->diagnostics;
  d->lpc_order=order;
  d->status=VD_LPC_LOW_ENERGY;
  double x[MAX_FRAME], ac[ORDER+1]={0}, a[ORDER+1]={1}, tmp[ORDER+1];
  double pre=exp(-2*PI*50/s->arate), mean=0;
  for (int i=0;i<n;++i) mean+=s->window[start+i];
  mean/=n;
  for (int i=0;i<n;++i) {
    double current=s->window[start+i]-mean, previous=i ? s->window[start+i-1]-mean : current;
    x[i]=(current-pre*previous)*(0.54-0.46*cos(2*PI*i/(n-1)));
  }
  for (int k=0;k<=order;++k) for (int i=k;i<n;++i) ac[k]+=x[i]*x[i-k];
  if (ac[0]<1e-10) return 0;
  double energy=ac[0]*1.000001;
  for (int k=1;k<=order;++k) {
    double v=ac[k];
    for (int j=1;j<k;++j) v+=a[j]*ac[k-j];
    double reflection=-v/energy;
    if (!isfinite(reflection) || fabs(reflection)>=0.9999) { d->status=VD_LPC_UNSTABLE; return 0; }
    memcpy(tmp,a,sizeof(a));
    for (int j=1;j<k;++j) a[j]=tmp[j]+reflection*tmp[k-j];
    a[k]=reflection; energy*=1-reflection*reflection;
  }
  d->residual_ratio=energy/ac[0];
  vd_cpx roots[ORDER];
  if (!weighted_lpc(x,n,order,(int)lround(s->arate/1000.0),a) || lpc_roots(a,order,roots)!=order) {
    d->status=VD_LPC_UNSTABLE; return 0;
  }
  int reflected=0;
  for (int i=0;i<order;++i) {
    double mag=c_abs(roots[i]);
    if (mag>1) { roots[i].re/=mag*mag; roots[i].im/=mag*mag; reflected=1; }
  }
  if (reflected) roots_to_poly(roots,order,a);
  d->coefficient_count=order+1;
  memcpy(d->coefficients,a,(order+1)*sizeof(double));
  d->status=VD_LPC_RESIDUAL;
  /* Diagnostics retain the fitted envelope even when residual/peak gates fail. */
  int bins=(int)(s->ceiling/10);
  for (int i=0;i<=bins;++i) {
    double real=1,imag=0,w=2*PI*(i*10)/s->arate;
    for (int k=1;k<=order;++k) { real+=a[k]*cos(w*k); imag-=a[k]*sin(w*k); }
    s->envelope[i]=-10*log10(fmax(real*real+imag*imag,1e-20));
    d->envelope_db[i]=(float)s->envelope[i];
  }
  d->envelope_count=bins+1;
  if (d->residual_ratio<0.0001 || d->residual_ratio>0.8) return 0;
  d->status=VD_LPC_NO_TRIPLE;
  float found[3]; int count=0;
  for (int i=15;i<bins-10;++i) {
    double peak=s->envelope[i];
    if (peak<=s->envelope[i-1] || peak<=s->envelope[i+1]) continue;
    int left=i,right=i;
    while (left>0 && s->envelope[left]>peak-3) --left;
    while (right<bins && s->envelope[right]>peak-3) ++right;
    double width=(right-left)*10;
    int eligible=width>=30 && width<=700 && left>0 && right<bins;
    if (d->peak_count<ORDER) {
      int k=d->peak_count++;
      d->peak_hz[k]=(float)(i*10); d->peak_width_hz[k]=(float)width;
      d->peak_eligible[k]=eligible;
    }
    if (!eligible || count==3) continue;
    if (count && i*10-found[count-1]<150) continue;
    found[count++]=(float)(i*10);
  }
  (void)found; (void)count;
  /* Pole-based selection: resonances are the LPC poles in the upper half
   * plane. Poles separate formants that merge into one envelope peak (close
   * F1/F2 in back vowels, high voices), and give a real bandwidth. Keep
   * resonances with bandwidth <= 700 Hz between 90 Hz and the ceiling,
   * ordered by frequency; a candidate within 1.15 x F0 of the bottom is the
   * voice source, not a formant. Then require a plausible ordered triple.
   * Weighted LP gives some real F2/F3 poles bandwidths over 500 Hz: with
   * the old 500 Hz limit F3 went wrong in 4.3% of Hillenbrand steady states,
   * with 700 Hz in 1.6%. */
  double pf[ORDER]; int pc=0;
  double source=r->f0_hz>0 ? 1.15*r->f0_hz : 0;
  for (int i=0;i<order;++i) {
    if (roots[i].im<=0) continue;
    double mag=c_abs(roots[i]);
    if (mag<=0 || mag>=1) continue;
    double freq=atan2(roots[i].im,roots[i].re)*s->arate/(2*PI);
    double bw=-log(mag)*s->arate/PI;
    if (freq<90 || freq>s->ceiling-50 || bw>700 || freq<source) continue;
    pf[pc++]=freq;
  }
  for (int i=1;i<pc;++i) { double v=pf[i]; int j=i-1; while (j>=0 && pf[j]>v) { pf[j+1]=pf[j]; --j; } pf[j+1]=v; }
  float picked[3]; int n3=0;
  for (int i=0;i<pc && n3<3;++i) {
    if (n3==0 && (pf[i]<150 || pf[i]>1200)) continue;
    if (n3 && pf[i]-picked[n3-1]<100) continue;
    picked[n3++]=(float)pf[i];
  }
  if (n3!=3 || picked[1]>3500 || picked[2]>5000) return 0;
  r->f1_hz=roundf(picked[0]); r->f2_hz=roundf(picked[1]); r->f3_hz=roundf(picked[2]);
  d->status=VD_LPC_READY; return 1;
}
/* Exact-frequency Hann DFT, recurrence avoids per-sample trig/allocation. */
static double harmonic_amplitude(vd_state *s, double frequency, double mean) {
  double w=2*PI*frequency/s->arate, cw=cos(w), sw=sin(w);
  double c=1,q=0,re=0,im=0,gain=0;
  for(int i=0;i<s->frame;++i) {
    double value=(s->window[i]-mean)*s->hann[i];
    re+=value*c; im-=value*q; gain+=s->hann[i];
    double next=c*cw-q*sw; q=q*cw+c*sw; c=next;
  }
  return 2*hypot(re,im)/gain;
}
static void phonation(vd_state *s, const vd_result *r) {
  vd_phonation *p=&s->phonation;
  if(r->f0_hz<=0 || r->periodicity<0.95 || s->stable<4 ||
     r->flags&(VD_SILENCE|VD_UNVOICED|VD_CLIPPED)) return;
  p->status=VD_PHONATION_WEAK_HARMONICS;
  double mean=0; for(int i=0;i<s->frame;++i)mean+=s->window[i]; mean/=s->frame;
  double h[12],noise[12],strongest=0;
  int count=(int)floor(3000/r->f0_hz); if(count>12)count=12;
  for(int i=0;i<count;++i) {
    h[i]=harmonic_amplitude(s,(i+1)*r->f0_hz,mean);
    noise[i]=harmonic_amplitude(s,(i+1.5)*r->f0_hz,mean);
    if(h[i]>strongest)strongest=h[i];
  }
  if(count<2 || strongest<1e-5) return;
  /* Local inter-harmonic contrast is a heuristic, NOT HNR/confidence.
   * Missing H1/H2 withheld rather than reporting an infinite difference. */
  double floor_level=fmax(1e-6,strongest*1e-4);
  double contrast=20*log10(fmax(fmin(h[0],h[1]),1e-12)/fmax(noise[0],floor_level));
  p->harmonic_contrast_db=(float)contrast;
  if(contrast<10) return;
  p->h1_h2_db=(float)(20*log10(h[0]/h[1]));
  p->valid_mask|=VD_PHONATION_H1_H2;
  double sx=0,sy=0,sxx=0,sxy=0; int used=0;
  for(int i=0;i<count;++i) {
    if(h[i]<floor_level || 20*log10(h[i]/fmax(noise[i],floor_level))<10)continue;
    double x=log(i+1)/log(2),y=20*log10(h[i]);
    sx+=x;sy+=y;sxx+=x*x;sxy+=x*y;++used;
  }
  p->harmonic_count=used;
  if(used>=4 && used*sxx-sx*sx>1e-6) {
    p->tilt_db_octave=(float)((used*sxy-sx*sy)/(used*sxx-sx*sx));
    p->valid_mask|=VD_PHONATION_TILT;
  }
  /* Real cepstrum from the existing Hann log-power spectrum. Real forward FFT
   * of symmetric log power equals real inverse /N. Reuse buffers only after
   * spectrum output is copied. Power-cepstrum dB OLS background: 1ms..1/65s.
   * Peak +/-10% F0 period; no smoothing, robust fit or formant correction. */
  double peak_power=0;
  for(int i=0;i<=FFT/2;++i) {
    double power=s->re[i]*s->re[i]+s->im[i]*s->im[i];
    if(power>peak_power)peak_power=power;
  }
  for(int i=0;i<=FFT/2;++i) {
    double value=10*log10(fmax(s->re[i]*s->re[i]+s->im[i]*s->im[i],peak_power*1e-8));
    s->re[i]=value;s->im[i]=0;
    if(i>0 && i<FFT/2){s->re[FFT-i]=value;s->im[FFT-i]=0;}
  }
  fft(s);
  int first=(int)ceil(s->arate*0.001),last=(int)floor(s->arate/65.0);
  sx=sy=sxx=sxy=0;
  for(int i=first;i<=last;++i) {
    double x=(double)i/s->arate,y=20*log10(fmax(fabs(s->re[i]/FFT),1e-12));
    sx+=x;sy+=y;sxx+=x*x;sxy+=x*y;
  }
  int n=last-first+1; double den=n*sxx-sx*sx;
  if(n<3 || den<1e-12)return;
  double slope=(n*sxy-sx*sy)/den,intercept=(sy-slope*sx)/n;
  int lo=(int)ceil(0.9*s->arate/r->f0_hz),hi=(int)floor(1.1*s->arate/r->f0_hz);
  if(lo<first)lo=first;
  if(hi>last)hi=last;
  double peak=-1e9;
  for(int i=lo;i<=hi;++i) {
    double y=20*log10(fmax(fabs(s->re[i]/FFT),1e-12));
    double prominence=y-intercept-slope*i/s->arate;
    if(prominence>peak)peak=prominence;
  }
  if(isfinite(peak) && peak>=0 && peak<200){p->cpp_db=(float)peak;p->valid_mask|=VD_PHONATION_CPP;}
  p->status=VD_PHONATION_READY;
}
/* Background level from frames without voice (silence, breath, the gaps
 * between words). Held vowels never feed it, so a long "aaa" can't become
 * its own noise floor; until a quiet moment is heard, the room counts as
 * clear. The floor is the quietest of the last 50 such frames.
 * Only real pauses count: silence, or a frame at least two frames (40 ms)
 * away from voice on both sides. Frames next to voice (an onset before pitch
 * locks, a breathy "h", a creaky cycle where pitch drops out) are still the
 * voice; counting them made the voice its own "background" and withheld
 * formants as too noisy. */
static void background(vd_state *s, float rms_db);
static void voiced_frame(vd_state *s) { s->unvoiced_run = 0; s->pending_count = 0; }
static void quiet_frame(vd_state *s, float rms_db, int silent) {
  /* This frame is the second successor of the oldest pending one. */
  if (s->pending_count == 2) {
    background(s, s->pending[0]);
    s->pending[0] = s->pending[1]; s->pending_count = 1;
  }
  if (silent) background(s, rms_db);
  else if (s->unvoiced_run >= 2) s->pending[s->pending_count++] = rms_db;
  ++s->unvoiced_run;
}
static void background(vd_state *s, float rms_db) {
  s->level_history[s->level_pos] = rms_db;
  s->level_pos = (s->level_pos + 1) % 50;
  if (s->level_count < 50) ++s->level_count;
}
static double background_floor(const vd_state *s) {
  double floor_db = s->level_history[0];
  for (int i = 1; i < s->level_count; ++i)
    if (s->level_history[i] < floor_db) floor_db = s->level_history[i];
  return floor_db;
}
static void analyse(vd_state *s, vd_result *r, int64_t centre) {
  memset(r,0,sizeof(*r));
  memset(&s->diagnostics,0,sizeof(s->diagnostics));
  vd_diagnostics *d=&s->diagnostics;
  d->timestamp_us=centre+(int64_t)llround(((s->frame-s->lpc_frame)/2+
      (s->lpc_frame-1)/2.0-(s->frame-1)/2.0)*1e6/s->arate);
  d->analysis_rate=s->arate; d->lpc_order=s->order;
  d->window_samples=s->lpc_frame; d->status=VD_LPC_SIGNAL_GATE;
  s->diagnostic_ready=1;
  memset(&s->phonation,0,sizeof(s->phonation));
  s->phonation.timestamp_us=centre;s->phonation.status=VD_PHONATION_SIGNAL_GATE;
  r->timestamp_us=centre; r->sample_rate=s->rate; r->analysis_rate=s->arate;
  r->frame_size=s->frame; r->hop_size=s->hop; r->fft_size=FFT;
  double mean=0,window_sum=0,filtered_energy=0;
  for (int i=0;i<s->frame;++i) { mean+=s->window[i]; filtered_energy+=(double)s->window[i]*s->window[i]; }
  mean/=s->frame;
  r->rms_db=(float)(20*log10(fmax(sqrt(fmax(0,s->raw_energy)/s->raw_fill),1e-5)));
  memset(s->re,0,sizeof(s->re)); memset(s->im,0,sizeof(s->im));
  for (int i=0;i<s->frame;++i) {
    double window=0.5-0.5*cos(2*PI*i/(s->frame-1)); window_sum+=window;
    s->re[i]=(s->window[i]-mean)*window;
  }
  fft(s);
  for (int i=0;i<VD_BINS;++i) {
    double amplitude=hypot(s->re[i],s->im[i])*(i==0 || i==FFT/2 ? 1 : 2)/window_sum;
    r->spectrum_db[i]=(float)fmax(-100,20*log10(fmax(amplitude,1e-10)));
  }
  r->flags=VD_FORMANTS_UNAVAILABLE;
  if (r->rms_db<-55) { quiet_frame(s,r->rms_db,1); r->flags|=VD_SILENCE; s->stable=0; s->previous_pitch=0; return; }
  if (s->raw_clipped>s->raw_fill/100) { r->flags|=VD_CLIPPED; s->stable=0; s->previous_pitch=0; return; }
  if(filtered_energy/s->frame<3.16227766e-6) { quiet_frame(s,r->rms_db,0); r->flags|=VD_UNVOICED; s->stable=0; s->previous_pitch=0; return; }
  float f=pitch(s,&r->periodicity);
  if (!f) { quiet_frame(s,r->rms_db,0); r->flags|=VD_UNVOICED; s->stable=0; s->previous_pitch=0; return; }
  voiced_frame(s);
  /* Two stable frames to acquire/reacquire; no stale smoothing over gaps. */
  if (s->previous_pitch>0 && fabs(f-s->previous_pitch)/f<0.12) ++s->stable;
  else s->stable=1;
  s->previous_pitch=f;
  if (s->stable<2) { r->flags|=VD_UNVOICED; return; }
  r->f0_hz=f;
  /* Formants need a steady pitch (2 agreeing frames), clear periodicity and a
   * voice-like harmonic series. Two frames rather than four keeps short
   * spoken vowels measurable (Hillenbrand corpus: coverage 28%->71% men). */
  /* Formants need the voice at least 15 dB above the background: with
   * heavier noise F2/F3 readings go wrong (Hillenbrand corpus with 10 dB
   * pink noise: F3 within 10% fell below 50%), so say "too noisy" instead.
   * Pitch is unaffected and still reported. */
  int clear = s->level_count == 0 || r->rms_db - background_floor(s) >= 15;
  if (s->stable>=2 && !clear) r->flags|=VD_NOISY;
  if (s->stable>=2 && r->periodicity>0.9 && voice_like(r) && clear && formants(s,r))
    r->flags&=~VD_FORMANTS_UNAVAILABLE;
  phonation(s,r);
}
/* Streaming windowed-sinc resampler: taps 1 ms either side of each output
 * sample, Kaiser window (beta 5), cutoff at the analysis Nyquist; the same
 * filter as scipy's resample_poly, which the formant validation used. The old
 * 96-tap Blackman filter was already -1.3 dB at 4 kHz and -6 dB at 4.5 kHz,
 * enough to tip F2/F3 bandwidths over the selection limit. Normalised DC
 * gain, fractional phase. 1 ms lookahead; the ring holds the last 1024 input
 * samples, enough for 192 kHz input. */
int32_t vd_process(vd_state *s,const float *mono,int32_t count,int64_t end,vd_result *r) {
  if (!s || !mono || !r || count<1 || count>8192) return -1;
  if (end<0) return -3;
  for (int i=0;i<count;++i) if (!isfinite(mono[i]) || fabs(mono[i])>1.001) return -2;
  memset(r,0,sizeof(*r)); r->flags=VD_WARMING|VD_FORMANTS_UNAVAILABLE;
  int ready=0;
  double ratio=(double)s->rate/s->arate;
  int64_t chunk_start=s->input_count;
  for (int i=0;i<count;++i) {
    int64_t index=s->input_count++;
    s->history[index%HISTORY]=mono[i];
    int raw_index=(int)(index%(s->rate/20));
    float old=s->raw[raw_index];
    s->raw_energy+=(double)mono[i]*mono[i]-(double)old*old;
    s->raw_clipped+=(fabs(mono[i])>=0.98)-(fabs(old)>=0.98);
    s->raw[raw_index]=mono[i];
    if(s->raw_fill<s->rate/20) ++s->raw_fill;
    while (s->next_output+s->half<=index) {
      double sample=0,gain=0;
      int64_t first=(int64_t)ceil(s->next_output-s->half), last=(int64_t)floor(s->next_output+s->half);
      for (int64_t pos=first;pos<=last;++pos) {
        double distance=pos-s->next_output, phase=2*s->cutoff*distance;
        double sinc=fabs(phase)<1e-12 ? 1 : sin(PI*phase)/(PI*phase);
        double u=fmin(1,fabs(distance)/s->half)*KAISER; int k=(int)u;
        double window=k>=KAISER ? s->kaiser[KAISER] : s->kaiser[k]+(s->kaiser[k+1]-s->kaiser[k])*(u-k);
        double weight=sinc*window;
        if (pos>=0 && pos<s->input_count) sample+=s->history[pos%HISTORY]*weight;
        gain+=weight;
      }
      if (s->fill==s->frame) { memmove(s->window,s->window+1,(s->frame-1)*sizeof(float)); --s->fill; }
      s->window[s->fill++]=(float)(sample/gain); ++s->since;
      if (s->fill==s->frame && s->since>=s->hop) {
        double input_centre=s->next_output-(s->frame-1)*ratio/2;
        int64_t centre=end-(int64_t)llround((chunk_start+count-input_centre)*1e6/s->rate);
        analyse(s,r,centre); s->since=0; ready=1;
      }
      s->next_output+=ratio;
    }
  }
  return ready;
}
