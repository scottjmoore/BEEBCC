/* FP §13.1 Phase 0 — libcall enumeration probe. THROWAWAY measurement
 * fixture (PLAN :490 Phase 0 exit evidence). NOT runtime code: this TU
 * exists only to make clang emit FP libcalls for nm enumeration.
 *
 * Method: volatile inputs (no constant folding), volatile sinks (no DCE),
 * extern functions (no inlining), one family per function.
 * Compile per-TU with -fno-lto (M1 convention), enumerate undefined
 * __*f* symbols with llvm-nm.
 */

volatile float    fa, fb;
volatile double   da, db;
volatile int      ia;
volatile unsigned iu;
volatile long     la;
volatile unsigned lu;
volatile long long lla;
volatile unsigned long long llu;

volatile float    fsink;
volatile double   dsink;
volatile int      isink;
volatile unsigned iusink;
volatile long     lsink;
volatile unsigned lusink;
volatile long long llsink;
volatile unsigned long long llusink;

/* ---- P1 float arithmetic (+ - * /) ---- */
void p_fadd(void) { fsink = fa + fb; }
void p_fsub(void) { fsink = fa - fb; }
void p_fmul(void) { fsink = fa * fb; }
void p_fdiv(void) { fsink = fa / fb; }

/* ---- P1 float comparisons (all six relations) ---- */
void p_feq(void) { isink = fa == fb; }
void p_fne(void) { isink = fa != fb; }
void p_flt(void) { isink = fa <  fb; }
void p_fle(void) { isink = fa <= fb; }
void p_fgt(void) { isink = fa >  fb; }
void p_fge(void) { isink = fa >= fb; }

/* ---- P1 float<->int (target int = 16-bit; long = 32-bit) ---- */
void p_if2f(void) { fsink = (float)ia; }
void p_iu2f(void) { fsink = (float)iu; }
void p_f2i(void) { isink = (int)fa; }
void p_f2iu(void) { iusink = (unsigned)fa; }
void p_l2f(void) { fsink = (float)la; }
void p_lu2f(void) { fsink = (float)lu; }
void p_f2l(void) { lsink = (long)fa; }
void p_f2lu(void) { lusink = (unsigned long)fa; }

/* ---- P1 float unary minus (discovery: in-set or not) ---- */
void p_fneg(void) { fsink = -fa; }
void p_dneg(void) { dsink = -da; }

/* ---- P2 double arithmetic (+ - * /) ---- */
void p_dadd(void) { dsink = da + db; }
void p_dsub(void) { dsink = da - db; }
void p_dmul(void) { dsink = da * db; }
void p_ddiv(void) { dsink = da / db; }

/* ---- P2 double comparisons (all six relations) ---- */
void p_deq(void) { isink = da == db; }
void p_dne(void) { isink = da != db; }
void p_dlt(void) { isink = da <  db; }
void p_dle(void) { isink = da <= db; }
void p_dgt(void) { isink = da >  db; }
void p_dge(void) { isink = da >= db; }

/* ---- P2 double<->int ---- */
void p_i2d(void) { dsink = (double)ia; }
void p_iu2d(void) { dsink = (double)iu; }
void p_l2d(void) { dsink = (double)la; }
void p_ll2d(void) { dsink = (double)lla; }
void p_llu2d(void) { dsink = (double)llu; }
void p_d2i(void) { isink = (int)da; }
void p_d2iu(void) { iusink = (unsigned)da; }
void p_d2l(void) { lsink = (long)da; }
void p_d2lu(void) { lusink = (unsigned long)da; }
void p_d2ll(void) { llsink = (long long)da; }
void p_d2llu(void) { llusink = (unsigned long long)da; }

/* ---- P2 conversions float<->double ---- */
void p_ext(void) { dsink = (double)fa; }   /* __extendsfdf2 */
void p_trunc(void) { fsink = (float)da; }  /* __truncdfsf2 */

/* ---- discovery: long long<->float (ti modes — phase-unassigned?) ---- */
void p_ll2f(void) { fsink = (float)lla; }
void p_f2ll(void) { llsink = (long long)fa; }
