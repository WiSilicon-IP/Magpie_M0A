# M0A RTL line coverage

Run `make dv-line` at the repository root. It needs the normal firmware and
OpenOCD toolchain, local TCP for JTAG, Verilator, Icarus with VVP statement
tracing, and a sibling Magpie_M1A checkout (override with `MAGPIE_M1A`).
Only the APB testbenches, interface and checker come from M1A. All DUT RTL
comes from M0A. The fetch test checks 11 traces without updating the diagrams.

The run writes `build/cov/lines.json`, per-test logs and coverage.dat,
`build/soc_jtag/` and `build/cov/trace.log`. The target fails on a test failure
or any remaining uncovered line in the combined set.

## Measured on 2026-12-13

M0A 1f85dd6 with local Tiny edits, M1A 18ad1d0, Verilator 5.055 devel
and Icarus 14.0 devel. All 30 Verilator runs and the four-state test passed.

| Scope | Verilator alone | With VVP trace |
|---|---:|---:|
| CPU and DCLS | 640/640 | 640/640 |
| SoC | 476/477 | 477/477 |
| Bus and peripheral IP including optional I2C | 971/973 | 973/973 |
| Total | 2087/2090 (99.856%) | 2090/2090 (100%) |

Verilator line records (`t=line`) define the denominator. Expand each source
range (`S`, falling back to `l`) and count each RTL path and line once across
all instances and configurations. A positive count in any test is a hit.
This includes directed reserved-state injection in the register bridge, UART
and I2C master. The Icarus test deposits X into three fully encoded FSMs and
checks recovery. The combined column adds only nonblocking assignments logged
at matching source locations during recovery. No lines were waived.

| Extra execution in the VVP trace | Verified destination |
|---|---|
| soc/rtl/dtm.v:228 | Test-Logic-Reset |
| ip/bus/axi2apb/rtl/axi2apb.v:295 | APB idle |
| ip/periph/apb_i2c/rtl/apb_i2c_core.v:397 | I2C slave idle |

Three manifest files had no Verilator line points (`axi_par_lib.v`,
`axil2axi4.v`, `rv_debug_dtm.v`). The figures apply to instrumented RTL lines
across the suite. Individual presets, branch, toggle, functional coverage
and hardware validation require separate measurements.

## Branch, toggle and functional coverage

Run `make dv-metrics` with the same prerequisites. Verilator 5.055 devel
collects branch, toggle and user points in 41 simulations, including JTAG,
self-checking RV32IM firmware and a stalled cross-word instruction fetch
with a fault on the second word. The four-state line recovery trace is
only used by `make dv-line`.

* `build/metrics/metrics.json` records hit and total counts per RTL file,
  tests hitting each functional bin and the missing bins.
* `build/metrics/gaps.csv` lists uncovered branch outcomes and bit directions.
* Raw data and logs are in `build/metrics/<test>/`, `build/metrics_jtag/` and `build/metrics_jtag_dcls/`.

Branch and toggle points use the RTL file, line, column and Verilator point
label. A hit in any instance or configuration counts once. Toggle counts
0→1 and 1→0 separately and includes reset activity. The denominator uses
Verilator's default instrumentation limits. No custom waivers are applied.

Functional coverage uses 89 named SystemVerilog cover properties sampled
outside reset. See [CPU, CSR and DCLS](cpu_bins.sv) and [AXI fetch](axi_bins.sv).
They cover selected instruction retirements and exceptions, both directions
of all six conditional branch types, compressed and cross-word execution,
IBUF hits, interrupts, debug, DCLS events and AXI fetch behavior. The plan
does not cover every RVC encoding, operand cross, register, peripheral
operation or configuration combination. Test success and coverage closure
are separate. The target checks that all planned bins were instrumented
and reports bins with no hits.

### Toggle regression on 2026-12-13

The original 32 simulations were extended with nine additional runs.

* `toggle` walks the 187 comparator inputs and the rotating self-test,
  checks the saturation counter, fills and reads back synchronous and
  asynchronous fetch storage, and checks IBUF replacement and victim hits.
* `bus_walk` checks all 15 paths of a parity-enabled 3×5 AXI unit.
  The unit uses its own address windows and full connectivity. The SoC
  keeps its production address map and connectivity.
* `bridge_walk` tests AXI to APB and AXI to register transfers with stalls,
  256-beat bursts, error returns and both register read latencies.
* `io_walk` checks all 15 PLIC sources, CLINT byte enables and an optional
  safety-enabled GPIO unit, including a sustained pad mismatch.
* `retire_dcls` runs the extended firmware with lockstep enabled.
  Both firmware runs check CSR and counter readback, split transfers,
  peripheral data, DECERR and the fault PC for an unmapped instruction fetch.
* `jtag_dcls` checks full-width GPR and SRAM access with OpenOCD and monitors
  lockstep errors. The ordinary JTAG run remains in the suite.
* `vectors` exercises all 15 fast interrupts on a standalone DCLS CPU with
  high trap addresses, checking the handler, cause, return PC and comparison.
* `fifo_walk` checks wraparound, ordering and complementary data at UART and
  I2C FIFO widths. `dmi_count` checks DM readback and counter carries from
  reset with 262,144 normal write/read pairs and no internal state deposits.

Other extensions cover high IBUF tag aliases, pending halt requests, AXI
WRAP and FIXED transfers, parity error injection, APB clock qualification,
and unmapped SBA accesses. The JTAG harness passed 21/21 single-core and
31/31 lockstep checks. Both OpenOCD logs also report a failed `priv`
register read, which the harness does not check.

| Scope | Branch outcomes | Toggle directions | Toggle rate |
|---|---:|---:|---:|
| CPU and DCLS | 535/535 | 29130/30830 | 94.49% |
| SoC | 414/436 | 12324/15936 | 77.33% |
| Bus and peripheral IP | 682/698 | 18147/19194 | 94.55% |
| Total | 1631/1669 | 59601/65960 | 90.36% |

All 89 functional bins were hit. The previous 38-test run hit 57,625 of
the same 65,960 toggle points (87.36%). The 41-test run added 1,976 hits
without losing any. OpenOCD timing can shift individual counts across runs.

### Unreachable toggle analysis

Run `make dv-reach` with Yosys in PATH. This runs the regression and checks
**raw** toggle coverage against 90%. To identify newly exercised points,
add `TOGGLE_BASELINE=path/to/raw.tar.gz` using the previous run's archived
coverage.dat files and identical DUT sources. A point set mismatch stops
the comparison. To analyze an existing run without rebuilding, run
`/usr/bin/python3.12 dv/cov/reach.py --baseline path/to/raw.tar.gz` with
TMPDIR pointing inside the project build directory.

The analysis in [reach.py](reach.py) intersects reviewed RTL bit masks
with flattened Yosys constant propagation. The ten builds use M0_CONFIG
0 to 4 (default, Small, Balanced, Performance, Tiny), each with two
integration variants. The first is single-core with I2C and bursts off.
The second enables DCLS, I2C, bursts and WRAP. Both set I_LOCAL_ROM_KB
to zero. Standalone module inputs are never excluded solely because a
parent ties them off. A missing net, variable bit or ambiguous value
cannot qualify. This is a structural check for these configurations,
not an exhaustive formal proof over all possible parameterizations.

| Status | Directions | Interpretation |
|---|---:|---|
| new_hit | 1,976 | Previously missing, now observed with named test witnesses |
| constant | 2,202 | Unobserved and fixed across all ten builds, including AXI tie-offs and CSR fields |
| counter | 906 | DMI and CLINT counter directions requiring longer runs or reset sequences |
| unresolved | 3,251 | Remaining gaps with no proof of unreachability |
| constant_startup | 88 | Observed rising events on tied-high bits, consistent with initialization |

Only constant, counter and unresolved comprise the 6,359 raw misses.
A separate diagnostic removes both directions of each verified constant
bit, including the 88 startup hits. That yields 59,513/63,670 (93.47%).
Neither the raw database nor its pass threshold uses this adjustment.
The remaining gaps include APB parity and crossbar control paths. No
waiver is inferred from an unobserved simulation event.

Under `build/metrics/reach/`, `points.csv` lists the gaps, startup hits
and any newly covered points, with test witnesses or classification
evidence. `summary.json` gives totals by file. `constants.json` stores
the reviewed nets in ascending bit order (bit zero first, dash for an
unknown or nonconstant bit). Each build has a Yosys script and log.

## Seeded AXI and SoC regression

Run from the M0A root with the same Verilator and compiler as dv-metrics. This subset needs no external JTAG process. Each run prints a new build/stress directory. The default is 16 seeds starting at 12345. A single seed is sufficient to replay a failure.

```sh
make dv-stress DV_SEED=12345 DV_RUNS=100
make dv-stress DV_SEED=12346 DV_RUNS=1
```

Each seed runs two benches with Verilator's random seed plusarg. The directed benches run once per invocation. Individual logs and coverage files are named by seed. The top-level summary.json and coverage.dat are produced only after all cases pass. dv-metrics also includes the new refill bench as a single test.

* axi_stress drives INCR4, INCR8, WRAP4 and WRAP8 reads. Each mode runs 96 initial refills with randomized addresses, data, AR stalls, R gaps and core backpressure. A third of trials succeed outright, a third fault on the requested word and a third fault on a speculative word. SLVERR and DECERR are both injected. Every good word must hit. Every failed word must miss on retry and hit following a successful fill. Early restart, blocking return, synchronous RAM and asynchronous storage are exercised in four combinations.
* bridge_walk adds 96 write/read pairs on each of the APB and two register bridge instances. It checks FIXED, INCR and WRAP addressing, 2/4/8/16 beats, read latency 0/1, stalls, slave errors, rejected register WRAP bursts and unmapped APB accesses. Rejected transfers must not activate the downstream interface.
* bus_walk checks unmapped crossbar responses with held B and R channels and generated parity. p5 checks W before AW, retained payload and snooped addresses. soc_edges checks DM system bus reads, address increments, sticky errors, outstanding traffic across disable and TAP paths. io_walk covers partial interrupt register writes, dual timer loading, channel mismatch, and separate timer and GPIO parity reference faults. i2c_edges checks byte completion without STOP. These are component tests with one outstanding instruction refill, not a multi-ID SoC traffic simulation.

To compare with the local archived evidence, supply both passing run directories. The merged reports go under the stress directory's combined subdirectory, preserving the differential run's original reports.

```sh
PATH=/opt/riscv/bin:$PATH /usr/bin/python3.12 -B dv/riscvdv/merge.py \
    build/riscvdv/PRIV_RUN --stress build/stress/STRESS_RUN \
    --baseline build/reach-20261213 --line build/line-20261213
```

### P4 and P5 coverage results

The 100 seeds 12345–12444 passed both randomized benches. Five directed runs also passed. The 38,400 initial instruction refills included 25,600 faulty fills, each followed by a successful retry. The bridges ran 28,800 additional randomized write/read pairs. Fixed smoke traffic is excluded from these counts.

The original 41-test metrics archive, privileged differential run and seven stress benches were merged by source position. The new suite closed 34 of 38 original branch gaps, including 21 SoC and 13 IP points. The four remaining original points were retained in the denominator.

| RTL source | Remaining branch | Reason in the tested configurations |
|---|---|---|
| axi2apb.v:295 | default | All eight 3-bit state values have explicit cases |
| apb_i2c_core.v:397 | default | All eight slave state values have explicit cases |
| dtm.v:228 | default | All sixteen 4-bit TAP values have explicit cases |
| axi_xbar.v:193 | idxp else | The master index and ID occupy one parity byte in the exercised instances |

The state observations apply to two-state simulations. Wider crossbar IDs could exercise another parity byte. No point was waived or forced for these four branches.

| Metric | Original points | Including timer safety and RVFI |
|---|---:|---:|
| Lines with archived four-state recovery | 2,090/2,090 | 2,211/2,211 |
| Branch | 1,665/1,669 (99.76%) | 1,766/1,780 (99.21%) |
| Directional toggle | 59,793/65,960 (90.65%) | 62,571/72,062 (86.83%) |
| Existing functional bins | 89/89 | 89/89 |

The original toggle numerator grew by 101 over the privileged differential result. The timer safety configuration added 44 lines, 11 branches and 54 directional toggles beyond the prior scope. Ten additional branch gaps belong to RVFI. Comparing the remaining original 6,167 toggle gaps with the archived reachability table yields 2,202 constant directions under the analyzed configurations, 906 counter directions and 3,059 unresolved directions. These remain in the denominator. Reaching 95% on the fixed denominator requires another 2,869 hits.

## P6 toggle reachability

`make dv-fields` builds the ROM, runs six assertion-based benches and elaborates M0_CONFIG 0–4 in single-core and DCLS variants using Yosys. The DCLS builds also enable I2C, burst and WRAP. Each run prints a new build/fields directory. To reproduce the comparison, use the original baseline, the same privileged program run and the completed pre-P6 stress directory with its combined report. Substitute actual run names below.

```sh
make dv-fields
PATH=/opt/riscv/bin:$PATH /usr/bin/python3.12 -B dv/riscvdv/merge.py \
    build/riscvdv/PRIV_RUN --stress build/stress/STRESS_RUN \
    --baseline build/reach-20261213 --line build/line-20261213 \
    --fields build/fields/FIELD_RUN
```

The field directory contains fields.csv with a row per previously unresolved toggle direction, fields.json with counts by source, constants.json with the reviewed nets, and combined/delta.json with the fixed and expanded denominators. Keep the archived baseline and stress reports alongside these results. No classified point is removed from the raw score.

* parity_walk checks 640 single-beat transactions (544 word and 96 narrow) on all eight slots, two protected two-beat transactions across an address carry and one unmapped read. Independent parity calculations check both interfaces. Injection verifies the registered error indication.
* field_walk checks GPIO register protection and lock, 31-source PLIC register readback, full-length SRAM and decode-error reads, and AUTHDATA readback through TAP scans with authentication enabled and disabled.
* bus_walk adds blocked write and response channels and unmapped transfers for all three masters. The tests use the interface pins without forcing internal state.
* net_constant requires the same explicit zero or one after flattening and opt -full in every build. Missing nets, x bits and disagreeing values remain unclassified by this rule. Only named SoC wires and fixed instruction fields qualify.
* route_invariant checks that the selected bit is identical for each legal master grant in every build. The upper two slave-ID bits are grant bits and are never classified by this rule. The conclusion relies on the current 3-master crossbar mapping and valid grants.
* width_bound covers shifts of four bytes by zero through three byte lanes. Neither store data nor byte enables can reach the eighth byte lane. This is a source-level bound.

### P6 results before the P7 narrow transfers

The three field tests passed on the same DUT sources used by the P4/P5 archive. The merge reused the archived 41 design cases, four-state line recovery, 400 privileged comparisons, RNMI test and 205 stress cases. The original unresolved set was partitioned as follows.

| Evidence | Directions |
|---|---:|
| Observed by the new tests | 650 |
| Same constant in ten elaborations | 281 |
| Invariant across legal grants | 350 |
| Store data or strobe outside the shift range | 54 |
| Unresolved | 1,724 |
| Total | 3,059 |

The largest new hit counts were axi2apb (236), soc_plic (86), axi_xbar (74), apb_gpio (70) and dtm (68). The largest unresolved groups are the SoC top (368), crossbar (208), DCLS wrapper (176) and instruction fetch unit (134). remaining.csv lists all 5,517 missing original directions, including the previous 2,202 constants and 906 counter directions.

| Metric | Fixed design denominator | All instrumented points including RVFI and optional IP |
|---|---:|---:|
| Line with four-state recovery | 2,090/2,090 | 2,252/2,252 |
| Branch | 1,665/1,669 (99.76%) | 1,802/1,817 (99.17%) |
| Toggle | 60,443/65,960 (91.64%) | 63,415/72,534 (87.43%) |
| Existing functional bins | 89/89 | 89/89 |

A separate diagnostic omits both directions of 1,502 reviewed bits, including 117 observed rising directions consistent with initialization. This gives (60,443 − 117) / (65,960 − 3,004) = 60,326/62,956 (95.82%). This diagnostic is conditional on the tested configurations, valid routes and reviewed source bounds. It carries no formal waiver. The raw 95% target still requires 2,219 new directions. Even if all 1,724 unresolved points were covered, at least 495 further hits would be needed from counters or a change in the assessed constraints.

## P7 SAT checks and narrow transfers

Run `make dv-formal` with Yosys on PATH. To annotate a particular coverage snapshot, pass its CSV after the merge step above.

```sh
make dv-formal P6_REMAINING=build/fields/FIELD_RUN/remaining.csv
```

Each build/formal/run-* directory contains replayable Yosys scripts (run from the repository root), logs, control VCDs and summary.json with tool version, SHA-256 hashes, parameters, constraints and per-bit expected values. With a CSV, review.csv joins unresolved directions by source path and bit name. The join cannot identify every elaborated instance. Use the matching RTL revision and retain the original CSV. No waiver is applied.

| Elaborated module | Property | P6 directions matched |
|---|---|---:|
| axi2apb, PARITY=2 and APB_PARITY=1 | Aligned APB address and upper increment bits | 12 |
| axi_xbar, 3×5 fully connected, PARITY=2 | Connectivity mask and fixed DECERR parity bits | 30 |
| m0_axi_ifetch, WRAP8, 32 lines, two ways, both RAM modes | ARLEN upper bits, invalidate address fields and way indices | 36 |
| rv32_ifu, C enabled, compact FF IBUF, direct 128 and two-way 256 | Word-aligned fetch addresses and unused reductions | 18 |
| rv32i_dcls, ZICSR=1, DELAY=2, FF register file | Main and shadow address, protection, cause and comparison fields, including delayed zeros | 158 |

The nine successful SAT queries cover 254 distinct P6 directions across these parameter choices. The two-state model uses async2sync. Single-step checks leave initial state and inputs arbitrary. For the delayed comparator zeros, the reset check covers samples 1–2 with reset asserted in sample 1. The independent three-sample query checks sample 3 from arbitrary state. Sliding that window covers every subsequent sample. This does not establish properties for other parameters, latch implementations, asynchronous reset timing or four-state propagation.

Two negative controls each require a counterexample and VCD. A byte read accepted at 0x10000003 captures ones in addr_q[1:0] even though paddr[1:0] remains zero. The controls refute constant-zero claims only. The parity bench separately checks both transition directions in simulation through coverage, exercising all four byte and both halfword lanes for reads and writes on eight APB slots. It also checks aligned APB addresses, write strobes, parity and responses. An unexpected result, timeout or tool error fails the target and prevents CSV classification.

### P7 measured coverage

All three benches passed. The 643 parity transactions include the 96 new narrow transfers. Reusing the same stress and 100-seed RISCV-DV/Spike archive added 53 fixed-denominator directions, including both edges of addr_q[1:0]. Fixed toggle reached 60,496/65,960 (91.72%). The expanded score reached 63,472/72,534 (87.51%). Line, branch and existing functional bins are unchanged from P6. Of 1,671 unresolved directions after simulation, 254 match scoped proofs and 1,417 have no P7 classification. Keeping all directions in the denominator leaves 2,166 additional hits to reach 95%.

## P8 JTAG, debug and crossbar coverage

Use the field merge and SAT commands above with a fresh FIELD_RUN. The P8 field suite retains parity_walk and extends the following tests.

* sba_walk drives the SoC TAP pins with DCLS and I2C enabled. It checks comparator self-test, halt acknowledgement, a reserved DMI address, four byte stores reconstructed by a word read, an unmapped APB slot and error clearing, and reads through the CLINT, PLIC and ROM routes. DMI responses are sampled on TDO.
* field_walk exercises AUTHDATA write enable and reset reporting on the AUTH=1 DTM. It checks rejection of an unsupported SBA size, read-on-data and draining a stalled read after DM deactivation. The late response must leave the reactivated data register clear.
* bus_walk checks exclusive address forwarding for 15 master/target pairs with an OKAY responder. The test does not model a successful exclusive reservation. A separate handshake parity fault is injected on each master.

The 13 additional SAT queries use AUTH=0 and AUTH=1 for dm and dtm plus the fixed wrapper configuration. They cover DMI response status, reserved DMSTATUS and SBCS fields, abstract command state and error bits, captured SBA size, DTM status and the wrapper's unused authentication write enable. Reset-based proofs establish the invariant one clock after synchronous reset and prove the next step from any state satisfying the invariant. They do not constrain the other state bits. The SAT report is for the selected parameters only.

All four benches passed. Comparing original toggle keys by source, line, column and direction against P7 found 217 new hits and zero lost hits.

| Original source | New hits |
|---|---:|
| axi_xbar.v | 135 |
| magpie_m0_top.v | 43 |
| dm.v / dtm.v / rv_debug_dtm.v | 13 / 12 / 3 |
| axi_par_lib.v / axi2apb.v / rv32i_dcls.v | 6 / 3 / 2 |

Fixed toggle is 60,713/65,960 (92.05%). The expanded run adds 70 instrumented directions and measures 63,704/72,604 (87.74%). Line, branch and functional results remain unchanged. The same archived 100 seeds and 400 differential comparisons were used. Of the 1,454 remaining unresolved directions, 300 match the scoped SAT checks (46 more than P7), leaving 1,154 unreviewed. No direction was excluded. The 95% fixed target needs 1,949 additional hits, exceeding the unreviewed set by 795.

## P9 I2C, IFU and SoC address coverage

Reproduce with the field merge and SAT commands above. Use a fresh field directory. The two additional benches and the extended SoC test run through `make dv-fields`.

* i2c_pair connects two APB controllers on shared open-drain lines. It checks a seven-byte write and an eight-byte read, FIFO ordering and full flags, stretching while the transmitter is empty, and arbitration loss during a long START setup. It clears the interrupt flags through APB.
* victim_walk exercises eight victim slots in expanded FF, compact FF and expanded latch implementations. Compressed parcels enter through the fetch response interface. It checks conflicts, promotion, odd-address rejection, flush and the last halfword exclusions in ROM and a 1 KiB SRAM window.
* sba_walk checks CLINT and PLIC write responses, rejected ROM writes and the I2C NACK interrupt at fast IRQ bit 3. It reads and writes through the JTAG TAP.

The new SAT checks cover fixed AXI-Lite adapter outputs for ID=0, I2C open-drain data outputs and PREADY, direct-map IFU fold bits and compressed parcel address alignment. The IFU SAT cases use FF storage. Latch behavior is covered in simulation.

The separate `conditional_route` label applies to 76 directions at the SoC connections. Reset establishes zero bits and a one-step induction checks their preservation in each bridge. The checks constrain both incoming address buses at the step to the specified prefix even when idle. CLINT and PLIC additionally assume word alignment. They assume the upstream routing contract and do not prove crossbar decoding. A prefix bit that is one in the window but zero during reset is excluded from the constant set.

| SoC wire | Bridge input constraint | Directions |
|---|---|---:|
| clint_addr | 0x0200xxxx, word aligned | 34 |
| plic_addr | 0x0C000000–0x0FFFFFFF, word aligned | 12 |
| paddr | 0x1000xxxx, 3 or 4 APB slots | 30 |

All six benches passed. Comparison against P8 by source, line, column and direction found 185 new original hits and no losses. I2C core, wrapper and register block added 52, 26 and 16 respectively. IFU added 63 and SoC top added 28. Toggle is 60,898/65,960 (92.33%) on the fixed set and 63,943/72,658 (88.01%) on the expanded set. The expanded denominator grew by 54. Line, branch and existing functional bins are unchanged. The merge reused the archived 100 seeds and 400 differential comparisons.

There are 37 passing SAT queries and two expected counterexamples. The 1,269 unresolved directions from the field report divide into 336 scoped constants, 76 conditional route results and 857 unreviewed directions. None are waived. Reaching 95% needs 1,764 more original hits. Even covering all 857 and all 906 counter directions would leave one more hit to find outside those groups.
