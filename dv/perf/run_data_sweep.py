# SPDX-License-Identifier: Apache-2.0
"""P6 I=1, vary CPU data read and write response latency independently."""
import argparse
import csv
from concurrent.futures import ThreadPoolExecutor
import subprocess
import run_axi_sweep as axi

PROFILE = 'p2b'
OUT = axi.ROOT / 'build/perf/p6'
POINTS = [(1, 1)] + [pair for n in axi.LATENCIES[1:] for pair in [(n,1),(1,n),(n,n)]]


def prepare():
    axi.prepare()
    top = OUT / 'sweep_top.sv'
    source = top.read_text()
    for name in ('rvalid','rready','bvalid','bready'):
        old = f'.s_axi_{name}(c_d_{name})'
        if source.count(old) != 1:
            raise ValueError(old)
        source = source.replace(old, f'.s_axi_{name}(slave_{name})')
    if source.count('axil2axi4 adapter_d') != 1:
        raise ValueError('Check data adapter instance')
    top.write_text(source.replace('axil2axi4 adapter_d', '`include "data_latency.svh"\naxil2axi4 adapter_d'))
    axi.compile_profile(PROFILE)


def simulate(pair):
    r, w = pair
    d = OUT / PROFILE / f'{r}_{w}'
    d.mkdir(exist_ok=True)
    with (d / 'sim.log').open('w') as log:
        subprocess.run([d.parent/'obj/Vtb_perf', '+latency=1', f'+read_latency={r}',
                        f'+write_latency={w}', '+max_cycles=60000000'], cwd=d, stdout=log,
                       stderr=subprocess.STDOUT, check=True, timeout=3600)


def summarize():
    rows = []
    for r, w in POINTS:
        v = axi.read_run(PROFILE, f'{r}_{w}')
        if not rows:
            base = v
        if (any(v[k] != base[k] for k in ('instret','data_reads','data_writes','reads','hits'))
                or v['cycles'] != base['cycles'] + (r-1)*v['data_reads'] + (w-1)*v['data_writes']):
            raise ValueError(v)
        rows.append(dict(read_latency=r, write_latency=w, **{k:v[k] for k in
                         ('cycles','instret','cm_mhz','cpi','data_reads','data_writes','reads')}))
    with (OUT / 'data.csv').open('w', newline='') as f:
        writer = csv.DictWriter(f, rows[0], lineterminator='\n')
        writer.writeheader()
        writer.writerows(rows)
    print('PASS', len(rows), 'D-port simulations')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--jobs', type=int, default=6)
    parser.add_argument('--summarize-only', action='store_true')
    args = parser.parse_args()
    axi.OUT = OUT
    if not args.summarize_only:
        prepare()
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            list(pool.map(simulate, reversed(POINTS)))
    summarize()
