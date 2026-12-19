/* FP §13.1 Phase 0 — P2-4 ABI slot probe. THROWAWAY measurement fixture
 * (PLAN :380-388 ABI table, :490 Phase 0 exit evidence). NOT runtime code:
 * these functions exist only to make clang emit the C<->asm boundary shapes
 * (float/double params + returns, by value and by pointer) for disassembly.
 *
 * Method: volatile sinks (no DCE), -O0 -fno-lto -S (boundary ABI is fixed by
 * the target; -O2/-Os compiled separately to confirm the call shapes hold).
 * Libcall call-site shapes come from probe-libcalls.c (probe-O0.s) +
 * libcrt.a callee disassembly (addsf3.S.obj relocations).
 *
 * int = 16-bit, long = 32-bit, long long = 64-bit on this target.
 */

volatile float    fsink;
volatile double   dsink;
volatile int      isink;
volatile long     lsink;
volatile float    vfa, vfb;
volatile double   vda, vdb;

/* ---- float params by value (<=4B aggregate rule) ---- */
float b_f1(float a)               { fsink = a; return a; }
float b_f2(float a, float b)      { fsink = b; return a; }
float b_f3(float a, int i)        { fsink = (float)i; return a; }
float b_f4(float a, float b, float c) { fsink = a; fsink = b; return c; }

/* ---- double params by value (>=5B rule: pointer RS1?) ---- */
double b_d1(double a)             { dsink = a; return a; }
double b_d2(double a, double b)   { dsink = b; return a; }
double b_d3(double a, int i)      { dsink = (double)i; return a; }

/* ---- mixed int/float ---- */
int b_i1(int i)                   { isink = i; return i; }
long b_l1(long l)                 { lsink = l; return l; }

/* ---- pointer params ---- */
void b_p1(float *p)               { fsink = *p; }
void b_p2(double *p)              { dsink = *p; }
float b_p3(double *p)             { fsink = (float)*p; return *p; }
double b_p4(float *p)             { dsink = (double)*p; return *p; }

/* ---- double return by value (hidden sret?) ---- */
double b_r1(void)                 { return vda; }
double b_r2(float a)              { return a; }
float b_r3(double a)              { return (float)a; }

/* ---- struct with FP field (packed layout, asm access) ---- */
struct fs { float f; double d; };
float b_s1(struct fs *p)          { fsink = p->f; return p->f; }
double b_s2(struct fs *p)         { dsink = p->d; return p->d; }

/* ---- pointer arg position (RS1 always, or pool position?) ---- */
void b_p5(float a, double *p)    { fsink = a; dsink = *p; }
void b_p6(double *p, float a)    { dsink = *p; fsink = a; }
void b_p7(int i, double *p)      { isink = i; dsink = *p; }

/* ---- sub-5B aggregate (struct ff = 4 B): by value? ---- */
struct ff { float f; };
struct ff b_s4(float a)          { struct ff r; r.f = a; return r; }
struct ff b_s5(struct ff s)      { return s; }

/* ---- struct by value (aggregate >=5B rule: hidden pointer?) ---- */
float b_f5(struct fs s)           { fsink = s.f; return s.f; }
struct fs b_s3(float a)           { struct fs r; r.f = a; r.d = (double)a; return r; }

/* ---- libcall wrappers (cross-check vs probe-libcalls.c call sites) ---- */
void b_c1(void) { fsink = vfa + vfb; }        /* __addsf3 */
void b_c2(void) { isink = vfa < vfb; }        /* __lesf2 */
void b_c3(void) { dsink = vda + vdb; }        /* __adddf3 */
void b_c4(void) { dsink = (double)vfa; }      /* __extendsfdf2 */
void b_c5(void) { fsink = (float)vda; }       /* __truncdfsf2 */
void b_c6(void) { lsink = (long)vfa; }        /* __fixsfsi */
void b_c7(void) { fsink = (float)vfa; }       /* __floatsisf */