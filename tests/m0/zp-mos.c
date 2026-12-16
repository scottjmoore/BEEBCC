/* BeebCC M0 step-4 zero-page experiment — C side (PLAN.md §4 step 4, §6).
 *
 * The bbc platform maps __rc0..__rc31 to &70-&8F (targets/platform/bbc/
 * link.ld, ASSERT __rc31 == 0x8F), so this program's entire compiler
 * workspace is the declared portable profile. Every MOS call made below is
 * therefore a test of that workspace: correct output plus a clean RTS
 * return is the experiment — end-to-end program correctness IS the check.
 *
 * Paths exercised:
 *   - direct output: oswrch() — platform wrapper (bbc.S), tail jump &FFEE
 *   - wrapped MOS call: zp_osnewl() — tests/m0/zp-wrap.S, tail jump &FFE7
 *   - sentinel experiment via wrapper: zp_zptest() — zp-wrap.S writes and
 *     verifies &70-&8F around an OSWRCH call; 0 = intact, 1 = clobbered.
 *
 * Stream (CR LF terminated via explicit OSWRCH; the zp_osnewl() call adds
 * one OSNEWL line ending whose exact bytes are recorded, not asserted):
 *
 *   <<<BC-START>>>
 *   ZP-MOS OSWRCH OK
 *   ZP-MOS OSNEWL OK
 *   <OSNEWL output — recorded>
 *   ZP-ZPTEST INTACT          (or: ZP-ZPTEST CLOBBERED)
 *   <<<BC-END>>>
 */
#include <stdint.h>

extern void oswrch(uint8_t c);     /* platform bbc.S -> MOS OSWRCH &FFEE */
extern void zp_osnewl(void);       /* zp-wrap.S  -> MOS OSNEWL &FFE7 */
extern uint8_t zp_zptest(void);    /* zp-wrap.S  -> sentinel experiment */

static void emit(const char* s) {
  for (const char* p = s; *p != '\0'; ++p)
    oswrch((uint8_t)*p);
}

static void crlf(void) {
  oswrch((uint8_t)'\r');
  oswrch((uint8_t)'\n');
}

int main(void) {
  emit("<<<BC-START>>>");
  crlf();

  emit("ZP-MOS OSWRCH OK");
  crlf();

  emit("ZP-MOS OSNEWL OK");
  crlf();

  zp_osnewl();              /* wrapped MOS call: emits CR/LF (recorded) */

  emit("ZP-ZPTEST ");
  if (zp_zptest() == 0)
    emit("INTACT");
  else
    emit("CLOBBERED");
  crlf();

  emit("<<<BC-END>>>");
  crlf();
  return 0;                 /* __exit_return RTSes to the OS command loop */
}