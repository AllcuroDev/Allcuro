// Pins the wall clock of flutter_tester so the store screenshots are
// reproducible (the visit timer reads DateTime.now()). Loaded by
// run_store_screenshots.sh via DYLD_INSERT_LIBRARIES; only active inside
// flutter_tester and only when PIN_EPOCH (unix seconds) is set. Monotonic
// clocks are untouched, so timers and test timeouts behave normally.
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>

#define DYLD_INTERPOSE(_new, _old) \
  __attribute__((used)) static struct { const void *n; const void *o; } _interpose_##_old \
  __attribute__((section("__DATA,__interpose"))) = {(const void *)(unsigned long)&_new, (const void *)(unsigned long)&_old};

static long pinned(void) {
  static long v = -2;
  if (v == -2) {
    const char *e = getenv("PIN_EPOCH");
    const char *p = getprogname();
    v = (e && *e && p && strstr(p, "flutter_tester")) ? atol(e) : -1;
  }
  return v;
}

static int my_gettimeofday(struct timeval *tv, void *tz) {
  int r = gettimeofday(tv, tz);
  long p = pinned();
  if (p >= 0 && tv) { tv->tv_sec = p; tv->tv_usec = 0; }
  return r;
}

static int my_clock_gettime(clockid_t id, struct timespec *ts) {
  int r = clock_gettime(id, ts);
  long p = pinned();
  if (p >= 0 && ts && id == CLOCK_REALTIME) { ts->tv_sec = p; ts->tv_nsec = 0; }
  return r;
}

DYLD_INTERPOSE(my_gettimeofday, gettimeofday)
DYLD_INTERPOSE(my_clock_gettime, clock_gettime)
