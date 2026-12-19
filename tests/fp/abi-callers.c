/* FP §13.1 Phase 0 — P2-4 ABI caller-side probe. THROWAWAY measurement
 * fixture. Separate TU so clang cannot inline the callees: shows the
 * OUTGOING arg/return slots at call sites (complement of abi-probe.c's
 * incoming slots). int=16, long=32, long long=64 on this target.
 */
struct fs { float f; double d; };
volatile float vfa_g, vfb_g;
volatile double vda_g;
volatile int vig_g;

extern double b_d1(double);
extern float  b_f2(float, float);
extern double b_r1(void);
extern void   b_p2(double *);
extern float  b_f5(struct fs);
extern struct fs b_s3(float);
extern void b_p5(float, double *);
extern void b_p6(double *, float);
extern void b_p7(int, double *);

double b_u1(void)               { return b_d1(vda_g); }
float  b_u2(void)               { return b_f2(vfa_g, vfb_g); }
double b_u3(void)               { return b_r1(); }
void   b_u4(void)               { b_p2(&vda_g); }
float  b_u5(void)               { struct fs s; s.f = vfa_g; s.d = vda_g; return b_f5(s); }
struct fs b_u6(void)            { return b_s3(vfa_g); }
void b_u7(void)                 { b_p5(vfa_g, &vda_g); }
void b_u8(void)                 { b_p6(&vda_g, vfa_g); }
void b_u9(void)                 { b_p7(vig_g, &vda_g); }