# Evidence: the processor baseline of the shipped binaries

Branch `dev/cpu-baseline`, from `main` at `91c73c6`. Commands run on the build machine on
2026-11-01 (UTC); output trimmed to the result lines. Marks: V verified in a binary; E
observed on the build machine.

State: **ready for review.** Nothing in Zethro's code needs AVX2; the binaries that ship,
`zethro-setup`, `zethro-doctor`, `zethro-update` and the installer's `zethro-di`, now target
x86-64-v2 (STANDARD LG-01 rev. 12). They come out slightly smaller, without a single AVX or
other x86-64-v3 instruction, and the quick matrix passes in the same time.

## 1. What needed AVX2

| Looked at | Found |
|---|---|
| Zethro's code: `@Vector`, `std.simd`, inline assembly, CPU feature tests (E, `git grep`) | None |
| The v3 binaries: instructions on `ymm` registers (V, `objdump -d`) | 3094 in `zethro-setup`, 3668 in `zethro-doctor`, 2084 in `zethro-update`, 2013 in `zethro-di`: the compiler's and the standard library's vectors, chosen from the target, so a processor without AVX2 stops at the first with an illegal instruction |
| The v3 binaries: BMI1, BMI2, LZCNT, MOVBE, FMA (V) | 803, 375, 243 and 248 |

The build-machine tools `image`, `matrix`, `lint` and the theme tool keep x86-64-v3; they
never ship.

## 2. Before and after

| Binary | v3 bytes | v2 bytes | Change | `ymm` after |
|---|---|---|---|---|
| `zethro-setup` | 6262304 | 6255688 | -6616 (-0.11 %) | 0 |
| `zethro-doctor` | 7416608 | 7398808 | -17800 (-0.24 %) | 0 |
| `zethro-update` | 4283864 | 4267328 | -16536 (-0.39 %) | 0 |
| `zethro-di` | 4130776 | 4116360 | -14416 (-0.35 %) | 0 |

| Package | v3 bytes | v2 bytes |
|---|---|---|
| `zethro-doctor_1.0.1_amd64.deb` | 1547860 | 1545184 |
| `zethro-setup_1.0.1_amd64.deb` | 1379380 | 1378788 |
| `zethro-update_1.0.1_amd64.deb` | 935828 | 932400 |

After, the other x86-64-v3 instructions are gone but `tzcnt`, five or six a binary, in the
standard library's stack-trace code (`debug.Dwarf`); its encoding `F3 0F BC` runs as `rep bsf`
on a processor without BMI1, the same result for the non-zero inputs the compiler emits it
for (V, `objdump`).

The quick matrix, `zig build check -Dcache=/store/zethro/cache` from fresh clones, 4 vCPUs a
cell:

| Commit | Start (UTC) | Load before | Wall | Load after | Cells (s at the last mark) | Result |
|---|---|---|---|---|---|---|
| `91c73c6` (v3) | 05:19:54 | 1.27 | 446 s | 1.99 | 212, 289, 256 | 74 of 74, 937 tests |
| `b184ebb` (v2) | 05:29:07 | 1.28 | 424 s | 1.03 | 192, 268, 238 | 74 of 74, 937 tests |

The cells are those of `bios-desktop-8g-plain-static-fresh`,
`uefi-server-2g-encrypted-dhcp-fresh` and `uefi-server-2g-encrypted-dhcp-update`; the
difference is within a run's spread.

## 3. Builder decisions, owner to confirm

| # | Decision | Reason |
|---|---|---|
| 1 | x86-64-v2, not the x86-64 baseline of Debian's amd64 | The owner named v2; v2 keeps SSE4.2 and POPCNT and still runs on Intel processors since 2008 and AMD since 2011 |
| 2 | The build-machine tools stay on x86-64-v3 with SHA | They never ship; their image checksums use the CPU's instructions |

## 4. For the project owner

The tag `v1.0.1` and the release staged from it carry the v3 binaries. For 1.0.1 to ship on
v2, `dev/cpu-baseline` is merged and the tag `v1.0.1` moved to the merge, which is yours,
then the release runs again from a fresh clone at the tag and replaces the unsigned request
in `/store/zethro/release/1.0.1/`; or the change ships as 1.0.2.
