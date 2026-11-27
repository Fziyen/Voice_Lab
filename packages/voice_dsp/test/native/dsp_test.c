#include "../../src/voice_dsp.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#define PI 3.14159265358979323846
static vd_result feed(vd_state *s, float *signal, int n, int rate, int chunk) {
  vd_result r={0};
  for (int i=0;i<n;i+=chunk) {
    int size=n-i<chunk?n-i:chunk;
    vd_result next;
    int status=vd_process(s,signal+i,size,(int64_t)(i+size)*1000000/rate,&next);
    assert(status>=0); if(status==1) r=next;
  }
  return r;
}
static void periodic(int rate, double f, int harmonic) {
  float x[96000]; int n=rate;
  for (int i=0;i<n;++i) {
    double phase=2*PI*f*i/rate;
    x[i]=(float)(0.3*sin(phase)+(harmonic?0.15*sin(2*phase)+0.08*sin(3*phase):0));
  }
  vd_state *s=vd_create(rate,5000); assert(s);
  vd_result r=feed(s,x,n,rate,480);
  printf("F0 input %.0f rate %d harmonic %d -> %.3f error %.3f Hz\n",f,rate,harmonic,r.f0_hz,fabs(r.f0_hz-f));
  assert(r.f0_hz>0 && fabs(r.f0_hz-f)<5);
  if (!harmonic) assert(r.flags&VD_FORMANTS_UNAVAILABLE);
  assert(r.timestamp_us>900000 && r.timestamp_us<1000000);
  for (int i=0;i<VD_BINS;++i) assert(isfinite(r.spectrum_db[i]));
  /* STFT peak belongs to the real source, with declared FFT metadata. */
  int peak=0; for (int i=1;i<VD_BINS;++i) if (r.spectrum_db[i]>r.spectrum_db[peak]) peak=i;
  assert(fabs((double)peak*r.analysis_rate/r.fft_size-f)<20);
  for(int i=0;i<n;++i) x[i]=0;
  r=feed(s,x,n,rate,137); assert(r.f0_hz==0 && r.f1_hz==0 && (r.flags&VD_SILENCE));
  vd_reset(s); assert(vd_process(s,x,1,0,&r)==0); assert(r.flags&VD_WARMING);
  assert(vd_process(s,x,0,0,&r)==-1); assert(vd_process(s,x,8193,0,&r)==-1); assert(vd_process(s,NULL,1,0,&r)==-1);
  assert(vd_process(s,x,1,-1,&r)==-3);
  x[0]=2; assert(vd_process(s,x,1,0,&r)==-2);
  x[0]=NAN; assert(vd_process(s,x,1,0,&r)==-2);
  vd_destroy(s);
}
/* Periodic impulse excitation through three cascaded all-pole resonators.
 * Poles at supplied centres; radius exp(-pi*bandwidth/rate), 90Hz bandwidth.
 * This tests stationary source/filter mechanics, not human-vowel accuracy. */
static void vowel(double f1,double f2,double f3) {
  int rate=48000,n=48000; float x[48000]; double freq[3]={f1,f2,f3}, y1[3]={0},y2[3]={0},peak=0;
  for (int i=0;i<n;++i) {
    double v=i%400==0 ? 1 : 0;
    for (int k=0;k<3;++k) {
      double radius=exp(-PI*90/rate);
      double y=v+2*radius*cos(2*PI*freq[k]/rate)*y1[k]-radius*radius*y2[k];
      y2[k]=y1[k]; y1[k]=y; v=y;
    }
    x[i]=(float)v; if(fabs(v)>peak)peak=fabs(v);
  }
  for(int i=0;i<n;++i)x[i]=(float)(x[i]/peak*0.7);
  vd_state *s=vd_create(rate,5000); assert(s);
  vd_result r=feed(s,x,n,rate,480);
  printf("Synthetic vowel %.0f/%.0f/%.0f -> %.0f/%.0f/%.0f flags %d F0 %.2f\n",f1,f2,f3,r.f1_hz,r.f2_hz,r.f3_hz,r.flags,r.f0_hz);
  assert(r.f0_hz>0 && fabs(r.f0_hz-120)<5);
  assert(!(r.flags&VD_FORMANTS_UNAVAILABLE));
  assert(r.f1_hz<r.f2_hz && r.f2_hz<r.f3_hz);
  assert(fabs(r.f1_hz-f1)<220 && fabs(r.f2_hz-f2)<220 && fabs(r.f3_hz-f3)<220);
  vd_diagnostics diagnostic;
  assert(vd_copy_diagnostics(s,&diagnostic)==1);
  assert(diagnostic.status==VD_LPC_READY && diagnostic.lpc_order==12);
  assert(diagnostic.coefficient_count==13 && diagnostic.envelope_count==501);
  assert(diagnostic.coefficients[0]==1 && diagnostic.peak_count>=3);
  for(int i=0;i<diagnostic.envelope_count;++i) assert(isfinite(diagnostic.envelope_db[i]));
  vd_state *same=vd_create_config(rate,5000,0,50); assert(same);
  vd_result same_result=feed(same,x,n,rate,480);
  assert(memcmp(&r,&same_result,sizeof(r))==0); /* Default compatibility. */
  vd_destroy(same);
  vd_state *configured=vd_create_config(rate,5000,6,25); assert(configured);
  vd_result configured_result=feed(configured,x,n,rate,480);
  assert(fabs(configured_result.f0_hz-r.f0_hz)<0.001);
  assert(memcmp(configured_result.spectrum_db,r.spectrum_db,sizeof(r.spectrum_db))==0);
  assert(vd_copy_diagnostics(configured,&diagnostic)==1);
  assert(diagnostic.lpc_order==6 && diagnostic.window_samples==250);
  assert(diagnostic.coefficient_count==7 && diagnostic.envelope_count==501);
  vd_reset(configured);
  memset(&diagnostic,0xff,sizeof(diagnostic));
  assert(vd_copy_diagnostics(configured,&diagnostic)==0 && diagnostic.coefficient_count==0);
  assert(vd_copy_diagnostics(NULL,&diagnostic)==-1);
  assert(vd_copy_diagnostics(configured,NULL)==-1);
  vd_destroy(configured);
  memset(x,0,sizeof(x)); feed(s,x,n,rate,480);
  assert(vd_copy_diagnostics(s,&diagnostic)==1 && diagnostic.status==VD_LPC_SIGNAL_GATE);
  assert(diagnostic.coefficient_count==0 && diagnostic.envelope_count==0 && diagnostic.peak_count==0);
  vd_destroy(s);
}
static void harmonic_and_range_regression(int rate) {
  double frequencies[]={65,66,70,80,100,180,240,350,500,590,599,600};
  float x[48000];
  for(unsigned f=0;f<sizeof(frequencies)/sizeof(frequencies[0]);++f) {
    for(int i=0;i<rate;++i) {
      double phase=2*PI*frequencies[f]*i/rate;
      x[i]=(float)(.02*sin(phase)+.4*sin(2*phase)+.08*sin(3*phase));
    }
    vd_state *s=vd_create(rate,5000); assert(s);
    int measured=0;
    for(int offset=0;offset<rate;offset+=rate/100) {
      int n=rate-offset<rate/100?rate-offset:rate/100;
      vd_result r; int code=vd_process(s,x+offset,n,(int64_t)(offset+n)*1000000/rate,&r);
      assert(code>=0);
      if(code==1 && r.timestamp_us>=250000) {
        assert(r.f0_hz>0 && fabs(r.f0_hz-frequencies[f])<=5);
        assert(r.f0_hz>=64.5 && r.f0_hz<=601); ++measured;
      }
    }
    assert(measured>=30); vd_destroy(s);
  }
  /* A lone second-harmonic tone has no evidence for an invented lower period. */
  for(int i=0;i<rate;++i)x[i]=(float)(.3*sin(2*PI*360*i/rate));
  vd_state *s=vd_create(rate,5000); assert(s);
  vd_result r=feed(s,x,rate,rate,rate/100); assert(fabs(r.f0_hz-360)<=5);
  /* Above-ceiling tones must be unavailable, never a false sub-octave
   * (documented 996.09375 Hz -> ~498.67 Hz alias). */
  double outside[]={64,610,700,850,996.09375,1100,1250};
  for(int k=0;k<7;++k) {
    vd_reset(s);
    for(int i=0;i<rate;++i)x[i]=(float)(.3*sin(2*PI*outside[k]*i/rate));
    r=feed(s,x,rate,rate,rate/100); assert(r.f0_hz==0 && r.f1_hz==0);
  }
  /* An invalid call must not consume data or corrupt state, then reset must
   * forget both an acquired pitch and experimental formant evidence. */
  vd_reset(s); float bad[]={NAN}; assert(vd_process(s,bad,1,0,&r)==-2);
  memset(x,0,sizeof(x)); r=feed(s,x,rate,rate,17);
  assert(r.f0_hz==0 && r.f1_hz==0 && (r.flags&VD_SILENCE));
  vd_destroy(s);
}
int main(void) {
  assert(!vd_create(0,5000)); assert(!vd_create(48000,NAN)); assert(!vd_create(8000,5000));
  assert(vd_process(NULL,NULL,1,0,NULL)==-1); vd_destroy(NULL);
  assert(!vd_create_config(48000,5000,7,50));
  assert(!vd_create_config(48000,5000,20,50));
  assert(!vd_create_config(48000,5000,-1,50));
  assert(!vd_create_config(48000,5000,12,NAN));
  assert(!vd_create_config(48000,5000,12,19));
  assert(!vd_create_config(48000,5000,12,51));
  int rates[]={16000,44100,48000}; double fs[]={100,180,240};
  for(int r=0;r<3;++r)harmonic_and_range_regression(rates[r]);
  for(int r=0;r<3;++r)for(int f=0;f<3;++f)for(int h=0;h<2;++h)periodic(rates[r],fs[f],h);
  vowel(700,1100,2500); vowel(300,2300,3000); vowel(350,800,2200);
  float x[48000]; uint32_t seed=42;
  for(int i=0;i<48000;++i) { seed=1664525*seed+1013904223; x[i]=((seed>>8)/(float)0xffffff-0.5f)*0.3f; }
  vd_state *s=vd_create(48000,5000); vd_result r=feed(s,x,48000,48000,97);
  assert(r.f0_hz==0 && r.f1_hz==0 && (r.flags&VD_UNVOICED));
  /* Bandlimited resampling must suppress a tone above analysis Nyquist. */
  vd_reset(s); for(int i=0;i<48000;++i)x[i]=(float)(0.5*sin(2*PI*9000*i/48000));
  r=feed(s,x,48000,48000,480); assert(r.f0_hz==0);
  float max_db=-100; for(int i=0;i<VD_BINS;++i) if(r.spectrum_db[i]>max_db)max_db=r.spectrum_db[i];
  assert(max_db<-55);
  vd_reset(s); for(int i=0;i<48000;++i) x[i]=(float)fmax(-1,fmin(1,2*sin(2*PI*180*i/48000)));
  r=feed(s,x,48000,48000,480); assert((r.flags&VD_CLIPPED) && r.f0_hz==0 && r.f1_hz==0);
  /* Reacquire real pitch after rejected clipping/unvoiced signal. */
  for(int i=0;i<48000;++i) x[i]=(float)(0.4*sin(2*PI*180*i/48000));
  r=feed(s,x,48000,48000,480); assert(r.f0_hz>0 && fabs(r.f0_hz-180)<5);
  vd_reset(s); memset(x,0,sizeof(x)); x[0]=0.7f;
  r=feed(s,x,48000,48000,97); assert(r.f0_hz==0 && r.f1_hz==0);
  vd_destroy(s); puts("All native DSP tests passed."); return 0;
}
