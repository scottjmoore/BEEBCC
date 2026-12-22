/* Audit BEEBCC-Audit-1.0.4 finding 2 — equivalent oversized fixture
 * (the audit supplied ~27,233 B; this fixture measures ~26.4 KB at
 * -O0): ~26 KB of initialised data so the LOAD image overruns the
 * MODE 7 ceiling (&7C00) and main RAM end (&8000) when loaded at the
 * default load base L=&1900, while the DESTINATION side at E=&0400
 * still fits the ram region — the exact defect class the audit
 * measured (source interval invisible to the FITS verdict).
 *
 * AUDIT INSTRUCTION: this image is NEVER packaged into a bootable disc
 * nor run on hardware. tests/reloc/run-reloc-audit.sh uses it ONLY in
 * builder-only rejection cases (the driver must reject before any
 * .ssd/.adl promotion). Do not boot it. */
const unsigned char big[26000] = { 0x5A };

int main(void)
{
    unsigned short sum = 0;
    for (unsigned i = 0; i < sizeof(big); i++)
        sum += big[i];
    return sum & 1;
}