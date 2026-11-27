#include "../../src/voice_dsp.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#define PI 3.14159265358979323846
static float pcm[48000];
static vd_phonation run(int rate,double f,double scale,double exponent,int harmonics,int kind) {
  unsigned seed=1234567;
  for(int i=0;i<rate;++i) {
    double x=0;
    for(int k=1;k<=harmonics;++k)x+=sin(2*PI*f*k*i/rate)/pow(k,exponent);
    seed=1664525*seed+1013904223;
    pcm[i]=(float)(kind==1?0:kind==2?0.4*((double)seed/4294967295.0-0.5):kind==3?0.99:scale*x);
  }
  vd_state *s=vd_create(rate,5000);assert(s);
  vd_phonation p;assert(vd_copy_phonation(s,&p)==0);
  vd_result r={0};
  for(int i=0;i<rate;i+=100) {
    int n=rate-i<100?rate-i:100;
    int code=vd_process(s,pcm+i,n,(int64_t)(i+n)*1000000/rate,&r);assert(code>=0);
    if(code==1){assert(vd_copy_phonation(s,&p)==1);assert(p.timestamp_us==r.timestamp_us);}
  }
  assert(vd_copy_phonation(NULL,&p)==-1);
  vd_phonation saved=p;vd_reset(s);assert(vd_copy_phonation(s,&p)==0);assert(p.valid_mask==0);
  vd_destroy(s);return saved;
}
int main(void) {
  for(int rate=16000;rate<=48000;rate+=16000) {
    for(int f=100;f<=400;f+=100) {
      vd_phonation p=run(rate,f,0.15,1,7,0);
      printf("phonation %d Hz/%d: H1-H2 %.4f, slope %.4f, CPP %.4f mask %d\n",f,rate,p.h1_h2_db,p.tilt_db_octave,p.cpp_db,p.valid_mask);
      assert(p.valid_mask==7);
      assert(fabs(p.h1_h2_db-6.0205999)<0.25);
      assert(fabs(p.tilt_db_octave+6.0205999)<0.35);
      assert(isfinite(p.cpp_db) && p.cpp_db>0);
    }
  }
  vd_phonation high=run(48000,200,0.15,1,7,0),low=run(48000,200,0.003,1,7,0);
  assert(low.valid_mask==high.valid_mask);
  assert(fabs(low.h1_h2_db-high.h1_h2_db)<0.01);
  assert(fabs(low.tilt_db_octave-high.tilt_db_octave)<0.01);
  assert(fabs(low.cpp_db-high.cpp_db)<0.02);
  vd_phonation two=run(48000,200,0.15,1,2,0);
  assert(two.valid_mask&1);assert(!(two.valid_mask&2));
  assert(run(48000,200,0.15,1,7,1).valid_mask==0); // silence
  assert(run(48000,200,0.15,1,7,2).valid_mask==0); // noise
  assert(run(48000,200,0.15,1,7,3).valid_mask==0); // clipping
  assert(run(48000,200,0.15,1,1,0).valid_mask==0); // absent H2
  assert(run(48000,200,0.0001,1,7,0).valid_mask==0); // inadequate level
  puts("All phonation native tests passed.");return 0;
}
