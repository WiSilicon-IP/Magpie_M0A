# M0A RV32IMC differential verification

Run from the M0A repository root. The generator is upstream [RISCV-DV](https://github.com/chipsalliance/riscv-dv) PyFlow. There is no UVM simulator requirement.

## Environment

The tested setup uses RISCV-DV b7a0b4b, Python 3.12 with PyYAML and PyVSC, riscv64-unknown-elf GCC/binutils, Spike 1.1.1-dev with commit logging, Verilator 5.055 devel, GNU Make and a C++ compiler. Use the generator's Python dependencies. Override PY, RISCV_BIN, HOST_CXX_BIN and VERILATOR_BIN as needed. Put spike and verilator_coverage on PATH. Each fresh run copies RISCV-DV into its output directory and replaces the obsolete imp.reload import for Python 3.12. The source checkout is left intact.

```sh
export RISCV_DV_ROOT="$HOME/project/tools/src/riscv-dv"
make dv-riscvdv                       # generate input.S only
make dv-spike                         # generate, link, check Spike completion
make dv-random                        # compare all four core profiles
make dv-random-cov DV_RUNS=4          # compare and merge CPU coverage
make dv-nightly                       # 100 seeds, four profiles and coverage
make dv-priv                          # P1–P3, with separate RTL RNMI test
```

Each command runs independently. The default first seed is 12345. DV_RUNS selects consecutive seeds. DV_JOBS limits concurrent builds or seeds (default 4, four compiler jobs per build). DV_PROFILES selects a comma-separated subset of tiny,small,balanced,performance. Nightly is a make target and does not schedule jobs. Allow several GiB for a full run.

## Reproduce a mismatch

Each invocation prints a new build/riscvdv directory. summary.json lists every attempted seed. Each seed directory contains seed.txt, input.S, test.S, test.elf, spike.log, result.json and per-profile rtl.log files when those stages ran. On a mismatch the error includes the retirement index, PC and differing fields. Build, timeout, assertion, unexpected trap, early termination and missing coverage errors also fail the target. The comparator unit tests run first and check mutations and truncated or extra traces.

```sh
make dv-random DV_SEED=12346 DV_PROFILES=balanced
# Substitute the seed directory printed by the original run
make dv-random DV_REPLAY=build/riscvdv/RUN/seed_12346 DV_PROFILES=balanced
```

Replay reads the saved input.S and seed.txt and bypasses PyFlow. It rebuilds the wrapper, ELF and RTL with current sources. Keep the same toolchain and DV_STALLS value to reproduce timing. Use DV_RUNS=1 for a single seed directory. For a batch, pass the parent run directory with DV_SEED and DV_RUNS for the range to read. Retain saved inputs because a seed alone may not reproduce identical assembly across generator environments.

## Scope

The testbench instantiates a single rv32i with latch GPR, RVFI, RV32IMC, Zicsr, Zifencei and misaligned access support. Tiny disables IBUF and LSU early issue and uses FETCH_EARLY=1. Small, Balanced and Performance use the local P4A1, P4C1 and P4D1 IBUF settings from dv/perf/p23.py, with write suppression and FETCH_EARLY=2. The reset PC is 0x4000 to avoid Spike's boot ROM. The program executes from the core's ROM address range. Data writes are restricted to scratch memory at 0xe000 and above. Both store channels share READY. DV_STALLS=1 adds seeded request backpressure with a one-cycle response after acceptance. DV_STALLS=0 keeps READY high. This does not exercise an AXI burst bridge, external L1, DCLS or a full SoC.

prepare.py clears x1 through x31 before any test instruction to align the startup state with Spike. It retains generated register initialization and main, replaces privileged startup and shutdown and adds directed division corner cases, seeded data, aligned byte/halfword/word operations and two loops for IBUF reuse. The requested generator size is not the retired count. The wrapper is included in retirement totals. The base suite does not inject exceptions or interrupts. Use dv-priv for directed extensions.

The same ELF supplies Spike and the Verilator memory image. Skip only Spike boot ROM before entry. Check each PC, instruction encoding, integer destination and writeback, load/store address, direction, width and active store bytes through the successful word store to tohost at 0xfff0. Loads are checked via GPR writeback. A correct store alone cannot pass a mismatched trace. The testbench checks consecutive RVFI order starting at zero and requires IBUF hit cycles in enabled profiles. Hit cycles include the directed loops and are not a workload hit rate.

Coverage runs retain each coverage.dat and produce a merged coverage.dat and coverage.json. Counts cover only instrumented rtl/ sources, including RVFI instrumentation where present. Line counts use unique source lines. Branch and directional toggle points use source file, line, column and point label, taking the union across profiles. There are no exclusions for unreachable bits. Keep these counts separate from whole-design dv-metrics and functional bins.

## Initial regression

The initial four-seed run preceded explicit GPR clearing. It used request stalls and the default profiles. It passed all 16 comparisons. The count in each row is per profile, including startup, directed loops and termination.

| Seed | Retirements | Tiny | Small | Balanced | Performance |
|---|---:|---|---|---|---|
| 12345 | 1,207 | PASS | PASS | PASS | PASS |
| 12346 | 751 | PASS | PASS | PASS | PASS |
| 12347 | 1,056 | PASS | PASS | PASS | PASS |
| 12348 | 1,204 | PASS | PASS | PASS | PASS |

Across this suite, the CPU-only source counts were 450/597 lines, 401/573 branches and 15,028/27,402 directional toggles. These are observations, not pass thresholds.

## Batch replay and coverage comparison

For example, to reuse all generated assemblies from an earlier campaign and compare the result with archived DV evidence, run the following from the repository root. Replace ORIGINAL and REPLAY with the corresponding run directories. Put riscv64-unknown-elf-objdump on PATH for the instruction mix.

```sh
make dv-nightly DV_REPLAY=build/riscvdv/ORIGINAL DV_SEED=12345 DV_RUNS=100
PATH=/opt/riscv/bin:$PATH /usr/bin/python3.12 -B dv/riscvdv/merge.py build/riscvdv/REPLAY \
    --baseline build/reach-20261213 --line build/line-20261213
```

The merge tool uses the local evidence archives. It requires matching source hashes in rtl.sha256, metrics.json, gaps.csv and raw.tar.gz from the metrics baseline, plus lines.json and raw.tar.gz from a complete line baseline with four-state recovery. A failed replay cannot be merged. The combined directory holds metrics.json, gaps.csv, closed.csv, instructions.json and delta.json. The fixed counts use the original design points only. Union counts include new RVFI instrumentation. The functional denominator remains the existing named bins. Instruction counts use the generated main section through its exit jump, once per seed, excluding directed loops and setup.

### 100-seed results

The first run found a startup mismatch at seed 12415, RVFI order 568, PC 0x43d2. PyFlow left x5 uninitialized and Spike had loaded the entry PC into x5. XORI therefore wrote 0x4714 on Spike and 0x714 on Tiny. The wrapper now initializes every writable GPR before running the test. After replaying the 100 byte-identical input.S files, that instruction wrote 0x714 on both sides. No CPU RTL changed.

All four profiles passed all 100 seeds (12345 through 12444) with request stalls. Each retired 115,079 instructions including setup, directed cases and completion. The generated main sections executed 62,123 instructions across 52 mnemonics, counted once per seed. REMU was directed. CPU coverage in isolation was 470/597 lines, 421/573 branches and 15,121/27,402 toggles.

The archived 41-test metrics baseline gained 46 directional hits on compact IBUF expanded instructions and one on the latch write data register. The initial four-seed suite closed those same 47 points. The larger campaign exposed the startup issue but closed no further baseline gaps. The remaining 38 design branches are in the SoC (22) and IP (16). The expanded line scope includes one uncovered RVFI assignment at rtl/rvfi.svh line 197, where RNMI preempts a synchronous trap. This differential suite does not drive RNMI.

## Privileged and unaligned regression

```sh
make dv-priv DV_RUNS=100 DV_JOBS=16
# Reuse the original PyFlow input files with the extended wrapper
make dv-priv DV_REPLAY=build/riscvdv/ORIGINAL DV_RUNS=100 DV_JOBS=16
```

This target needs Spike with execution logging, commit logging, CLINT MSIP at 0x02000000 and Zicclsm support. It uses the same generator, profiles, replay mechanism and coverage tools as dv-nightly. Each program starts with a directed sequence in priv.S before the random RV32IMC body. Data and request stalls vary with the seed. Interrupt and exception ordering is fixed.

* P1 exercises the six register and immediate CSR operations on mscratch. The handler reads mcause, mepc, mtval and mstatus for ECALL, EBREAK, a reserved instruction and MSIP. MRET resumes after each synchronous exception and retries the interrupted PC for MSIP. The checker compares architectural CSR readbacks through integer writeback. It does not compare every internal CSR side effect.
* P2 raises MSIP with a store before enabling mie and mstatus, then clears it inside the handler. The RTL responder models this one CLINT register. Spike execution logs identify faulting instructions absent from the commit stream. The comparator checks PC, encoding and the RVFI trap and handler-entry boundaries. Each trace contains three synchronous trap records in addition to retired instructions.
* P3 executes word stores and loads and halfword stores, signed and unsigned loads at offsets 1, 2 and 3. Reads of both neighboring words verify byte preservation. Spike enables Zicclsm. Each run includes 12 unaligned accesses, nine crossing a word boundary.

The separate rnmi.S run uses a Tiny core with RNMI enabled. The testbench raises RNMI on the first EBREAK execute cycle and checks preemption. Firmware verifies mnepc, mncause, NMIE, MNRET, the retried EBREAK, and normal exception return. The test requires one synchronous trap and two handler entries. This RTL-only result contributes a separate coverage.dat but does not count toward Spike comparisons.

### Extended results

Run `python3 dv/riscvdv/audit.py build/riscvdv/RUN` to independently check each program's trap causes, handler entries, MRET count and misaligned transfers. The audit uses the current handler encoding for the mcause read. Use merge.py as above with the dv-priv run directory to combine the passing suite with the archived design coverage.

Replaying the 100 original inputs across the four profiles passed all 400 comparisons with stalls enabled. The audit found 495,644 RVFI records, including 1,200 synchronous exceptions and 494,444 retired instructions. Each expected cause occurred 400 times. The logs show 1,600 MRET instructions and 4,800 unaligned accesses including 3,600 crossing word boundaries. The RTL-only RNMI test passed separately.

The extended suite plus archived DV covered 59,692/65,960 design toggles. Relative to the base random suite, the LSU gained 36 points and rv32i gained eight. All previously hit branch and toggle points were retained. Including RVFI, the merged run covered 2,167/2,167 lines with four-state recovery, 1,721/1,769 branches and 62,450/72,008 toggles. The RNMI case exercised the previously missed sync_preempted line. The 89 existing functional bins remain separate from these event counts.
