# SPDX-License-Identifier: Apache-2.0
"""Single-core I-port AR-to-R latency sweep. No changes to production RTL."""
import argparse
import p23
from concurrent.futures import ThreadPoolExecutor
import csv
import re
import subprocess

from run_coremark import ROOT, KNOWN_CRC, build_firmware, fetch, sh

PROFILES = ('small', 'balanced', 'performance', 'uncached')
BURST = ('small16', 'line16', 'line32', 'cache512')
M0A = ('cache128', 'cache128x16', 'cache64x16', 'cache128x8', 'cache128x16lines', 'cache256x16', 'cache256x32', 'cache128x32l8', 'single256')
P1 = ('p1256', 'p1mixed', 'p1remote')
BURST_PROFILES = BURST + M0A[:-1] + P1 + tuple(p23.ALL) + tuple(p23.P5)
LATENCIES = (1, 2, 4, 8, 16, 32)
OUT = ROOT / 'build/perf/axi'
DV = ROOT / 'dv/perf'


def prepare():
    OUT.mkdir(parents=True, exist_ok=True)
    # Only interpose on adapter_i, leaving the crossbar and ROM instantiated.
    top = 'soc/rtl/magpie_m0_top.v'
    source = (ROOT / top).read_text()
    for name in ('rvalid', 'rready'):
        original = f'.{name}(s_axi_{name}[0])'
        if source.count(original) != 1:
            raise ValueError(f'Check adapter_i wiring for {name}')
        source = source.replace(original, f'.{name}(upstream_{name})')
    anchor = 'm0_axi_ifetch #('
    if source.count(anchor) != 1:
        raise ValueError('Check adapter_i instance')
    generated = OUT / 'sweep_top.sv'
    generated.write_text(source.replace(anchor, '`include "axi_latency.svh"\n' + anchor))
    src = OUT.parent / 'coremark-src'
    with (OUT / 'firmware.log').open('w') as log:
        fetch(src, log)
        gen, _, _ = build_firmware(10, OUT, src, log)
    rom = gen / 'm0_boot_image.v'
    files = (ROOT / 'dv/soc/files.f').read_text()
    (OUT / 'files.f').write_text(files.replace(top, str(generated)).replace(
        'build/soc/generated/m0_boot_image.v', str(rom)))


def compile_profile(profile):
    d = OUT / profile
    d.mkdir(exist_ok=True)
    with (d / 'compile.log').open('w') as log:
        sh(['verilator', '--binary', '--timing', '--assert', '-O3', '-Wno-fatal', '-Wno-lint',
            '-Wno-style', '--top-module', 'tb_perf', '--Mdir', d / 'obj', '-j', '4',
            '-Idv/soc', '-Irtl', '-Idv/perf', *p23.defines(profile),
            '-f', OUT / 'files.f', DV / 'tb_perf.sv'], log, cwd=ROOT)


def simulate(pair):
    profile, latency = pair
    d = OUT / profile / str(latency)
    d.mkdir(exist_ok=True)
    args = [d.parent / 'obj/Vtb_perf', f'+latency={latency}']
    if latency == 1 and profile not in BURST_PROFILES:
        args.append('+addresses')
    with (d / 'sim.log').open('w') as log:
        subprocess.run(args, cwd=d, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=3600)
    print(profile, latency, 'completed', flush=True)


def read_run(profile, latency):
    log = OUT / profile / str(latency) / 'sim.log'
    text = log.read_text()
    crc = all(re.search(r'^\[0\]%s\s*: %s$' % pair, text, re.M) for pair in KNOWN_CRC)
    errors = [line for line in text.splitlines() if 'ERROR' in line and 'at least 10 secs' not in line]
    samples = re.findall(r'^SWEEP (.*)$', text, re.M)
    timing = re.search(r'M0PERF cycles=(\d+) instret=(\d+) iterations=10\b', text)
    if (not crc or not re.search(r'^seedcrc\s*: 0xe9f5$', text, re.M) or errors
            or len(samples) != 1 or not timing or 'M0PERF done' not in text):
        raise ValueError(f'CoreMark validation failed: {log}')
    cycles, instret = map(int, timing.groups())
    counts = {k: int(v) for k, v in (item.split('=') for item in samples[0].split())}
    burst = profile in BURST_PROFILES
    if burst:
        stats = re.findall(r'^BURST (.*)$', text, re.M)
        if len(stats) != 1:
            raise ValueError(log)
        counts.update({k: int(v) for k, v in (item.split('=') for item in stats[0].split())})
        if counts['cache_hits'] + counts['reads'] != counts['requests']:
            raise ValueError(log)
    if profile in P1:
        counts['local_reads'], = map(int, re.findall(r'^P1 local_reads=(\d+)$', text, re.M))
        local = counts['local_reads']
        if not {'p1256': local == counts['reads'], 'p1mixed': 0 < local < counts['reads'],
                'p1remote': local == 0}[profile]:
            raise ValueError(f'Unexpected local read count: {log}')
    if counts.pop('ticks') != cycles or (not burst and counts['wait_r'] != counts['reads'] * (latency - 1)):
        raise ValueError(f'Latency or measurement window mismatch: {log}')
    return dict(profile=profile, latency=latency, cycles=cycles, instret=instret,
                cm_mhz=round(1e7/cycles, 5), cpi=round(cycles/instret, 4), **counts,
                hit_pct=round(100*counts['hits']/counts['eligible'], 3)
                if profile not in ('small', 'uncached', 'small16') else '',
                r_beat_pct=round(100*counts.get('beats', counts['reads'])/cycles, 3),
                wait_r_pct=round(100*counts['wait_r']/cycles, 3))


def locality(profile, expected):
    # Adjacent requests on the I port, after IBUF and CBUF filtering.
    prev = None
    seq = same16 = same32 = total = 0
    with (OUT / profile / '1/addresses.hex').open() as trace:
        for line in trace:
            addr = int(line, 16)
            if prev is not None:
                seq += addr == prev + 4
                same16 += addr // 16 == prev // 16
                same32 += addr // 32 == prev // 32
            prev = addr
            total += 1
    if total != expected:
        raise ValueError(f'{profile}: address trace length mismatch')
    return dict(profile=profile, requests=total, sequential=seq,
                same_16B_line=same16, same_32B_line=same32)


def summarize(profiles):
    rows, traces = [], []
    for profile in profiles:
        group = [read_run(profile, n) for n in LATENCIES]
        first = group[0]
        for r in group:
            if ((profile not in BURST_PROFILES and (r['cycles'] != first['cycles'] + r['wait_r'] or
                                         r['wait_ar'] != first['wait_ar'])) or
                any(r[k] != first[k] for k in ('instret', 'reads', 'eligible', 'hits',
                                              'overlap', 'branches', 'taken', 'branch_hits', 'taken_hits'))):
                raise ValueError(f'Unexpected fetch behavior: {r}')
        if profile in P1 or profile in p23.ALL or profile in p23.P5:
            for row in group:
                slow = first['reads'] - (first["local_reads"] if profile in P1 else 0)
                if row['cycles'] != first['cycles'] + slow*(row['latency']-1):
                    raise ValueError(f'Incorrect fast path timing: {row}')
        if profile not in BURST_PROFILES:
            traces.append(locality(profile, first['reads']))
        rows.extend(group)
    for key in ('instret', 'data_reads', 'data_writes', 'branches', 'taken'):
        if len({r[key] for r in rows}) != 1:
            raise ValueError(f'Inconsistent workload: {key}')
    for name, results in [('sweep', rows), ('locality', traces)]:
        if not results:
            continue
        with (OUT / (name + '.csv')).open('w', newline='') as f:
            writer = csv.DictWriter(f, results[0].keys(), lineterminator='\n')
            writer.writeheader()
            writer.writerows(results)
    print('PASS', len(rows), 'runs;', OUT / 'sweep.csv')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--jobs', type=int, default=6)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--burst', action='store_true')
    mode.add_argument('--m0a', action='store_true')
    mode.add_argument('--p1', action='store_true')
    mode.add_argument("--p5", action="store_true")
    mode.add_argument("--p23", action="store_true")
    parser.add_argument('--summarize-only', action='store_true')
    args = parser.parse_args()
    profiles = BURST if args.burst else PROFILES
    if args.burst:
        OUT = OUT.parent / 'burst'
    if args.m0a:
        profiles = M0A
        OUT = OUT.parent / 'm0a'
    if args.p1:
        profiles = P1
        OUT = OUT.parent / 'p1'
    if args.p5:
        profiles = [p for p in p23.P5 if not p.startswith('p5ram')]
        OUT = OUT.parent / "p5"
    if args.p23:
        profiles = tuple(p23.ALL)
        OUT = OUT.parent / "p23"
    if not args.summarize_only:
        prepare()
        with ThreadPoolExecutor(max_workers=min(6, args.jobs)) as pool:
            list(pool.map(compile_profile, profiles))
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            list(pool.map(simulate, [(p, n) for n in reversed(LATENCIES) for p in profiles]))
    summarize(profiles)
