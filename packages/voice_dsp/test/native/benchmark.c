#define _POSIX_C_SOURCE 200809L
#include "../../src/voice_dsp.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#ifdef _WIN32
#include <windows.h>
static double now_ms(void) {
  LARGE_INTEGER counter, frequency;
  QueryPerformanceCounter(&counter); QueryPerformanceFrequency(&frequency);
  return (double)counter.QuadPart*1000/frequency.QuadPart;
}
#else
#include <time.h>
static double now_ms(void) {
  struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t);
  return t.tv_sec*1000.0+t.tv_nsec/1e6;
}
#endif
#define PI 3.14159265358979323846
static int compare(const void *a,const void *b) {
  double x=*(const double *)a,y=*(const double *)b; return (x>y)-(x<y);
}
static void measure(int vowel) {
  float samples[48000]; double y1[3]={0},y2[3]={0},freq[]={700,1100,2500},peak=0;
  for(int i=0;i<48000;++i) {
    double v;
    if(vowel) {
      v=i%400==0?1:0;
      for(int k=0;k<3;++k) {
        double r=exp(-PI*90/48000);
        double y=v+2*r*cos(2*PI*freq[k]/48000)*y1[k]-r*r*y2[k];
        y2[k]=y1[k]; y1[k]=y; v=y;
      }
    } else v=.3*sin(2*PI*180*i/48000)+.15*sin(2*PI*360*i/48000);
    samples[i]=(float)v; if(fabs(v)>peak)peak=fabs(v);
  }
  if(vowel)for(int i=0;i<48000;++i)samples[i]=(float)(samples[i]/peak*.7);
  vd_state *s=vd_create(48000,5000); if(!s)exit(1);
  double times[600],sum=0; int pitches=0,triples=0;
  for(int b=0;b<640;++b) {
    vd_result result; double before=now_ms();
    int status=vd_process(s,samples+(b%20)*2400,2400,(int64_t)(b+1)*50000,&result);
    double elapsed=now_ms()-before;
    if(status<0)exit(1);
    if(b>=40) {
      times[b-40]=elapsed; sum+=elapsed;
      pitches+=status==1 && result.f0_hz>0;
      triples+=status==1 && !(result.flags&VD_FORMANTS_UNAVAILABLE);
    }
  }
  vd_destroy(s); qsort(times,600,sizeof(double),compare);
  printf("{\"fixture\":\"%s\",\"warmup\":40,\"n\":600,\"mean_ms\":%.6f,"
         "\"median_ms\":%.6f,\"p95_ms\":%.6f,\"max_ms\":%.6f,"
         "\"pitch_snapshots\":%d,\"formant_snapshots\":%d}",
         vowel?"synthetic_a120":"harmonic180",sum/600,(times[299]+times[300])/2,
         times[569],times[599],pitches,triples);
}
int main(void) {
  printf("{\"synthetic_only\":true,\"sample_rate\":48000,\"channels\":1,"
         "\"batch_ms\":50,\"scope\":\"optimized synchronous native calls only; no microphone, Dart, UI or physical latency\",\"results\":[");
  measure(0); printf(","); measure(1); puts("]}"); return 0;
}
