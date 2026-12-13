# SPDX-License-Identifier: Apache-2.0
"""Merge passing differential coverage into archived M0A DV evidence."""
import argparse
import re
import subprocess
from collections import Counter
import csv
import hashlib
import json
import shutil
import sys
import tarfile
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path('dv/cov').resolve()))
from metrics import summarize
from report import read


def load(path):
    return json.loads(path.read_text())


def archive(base, suite, tests, temp):
    files = {}
    with tarfile.open(base / 'raw.tar.gz') as tar:
        for name in tests:
            if name == 'x_recovery':
                continue
            if name.startswith('jtag'):
                folder = 'soc_jtag' if suite == 'cov' else 'metrics_' + name
            else:
                folder = f'{suite}/{name}'
            path = temp / f'{suite}_{name}.dat'
            with tar.extractfile(f'build/{folder}/coverage.dat') as src, path.open('wb') as dst:
                shutil.copyfileobj(src, dst)
            files[name] = path
    return files


def gaps(path):
    with (path / 'gaps.csv').open() as stream:
        return set(map(tuple, list(csv.reader(stream))[1:]))


def lines(files):
    return {(file, i) for file, points in read(files).items() for i in points}


def instruction_mix(run, cases):
    """Count each program once, excluding setup and directed loops."""
    mix = Counter()
    for case in cases:
        folder = run / f"seed_{case['seed']}"
        dis = subprocess.check_output(['riscv64-unknown-elf-objdump', '-d', '-M',
                                       'no-aliases', folder / 'test.elf'], text=True)
        ops = {int(pc, 16): op for pc, op in
               re.findall(r'^\s*([a-f0-9]+):\s+[0-9a-f]+\s+(\S+)', dis, re.M)}
        start, end = [int(re.search(r'([a-f0-9]+) <'+symbol+r'>:', dis)[1], 16)
                      for symbol in ('main', 'test_done')]
        with (folder / case['profiles'][0] / 'rtl.log').open() as log:
            pc_list = [int(l.split()[1], 16) for l in log if l.startswith('RET ')]
        if len(pc_list) != case.get('records', case['retired']) or start not in pc_list:
            raise ValueError(f'Incomplete retirement trace for {folder}')
        mix.update(ops[pc] for pc in pc_list if start <= pc < end)
    return dict(sorted(mix.items()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run', type=Path)
    parser.add_argument('--baseline', type=Path, required=True)
    parser.add_argument('--line', type=Path, required=True)
    parser.add_argument('--stress', type=Path, help='passing dv-stress directory')
    parser.add_argument('--fields', type=Path, help='passing dv-fields directory')
    args = parser.parse_args()
    base, run = args.baseline, args.run
    for row in (base / 'rtl.sha256').read_text().splitlines():
        digest, file = row.split(None, 1)
        if hashlib.sha256(Path(file).read_bytes()).hexdigest() != digest:
            sys.exit(f'RTL changed: {file}')
    cases = load(run / 'summary.json')
    if not cases or any(c['status'] != 'PASS' or not c['profiles'] for c in cases):
        sys.exit('Require a passing differential run')
    extra = run / 'coverage.dat'
    load(run / 'coverage.json')
    supplements = {'riscvdv': extra}
    if args.stress:
        if load(args.stress / 'summary.json').get('status') != 'PASS':
            sys.exit('Require a passing stress run')
        supplements['stress'] = args.stress / 'coverage.dat'
    if args.fields:
        if load(args.fields / 'summary.json').get('status') != 'PASS':
            sys.exit('Require a passing field run')
        supplements['fields'] = args.fields / 'coverage.dat'
    out = (args.fields or args.stress or run) / 'combined'
    out.mkdir(exist_ok=True)
    old = load(base / 'metrics.json')
    line = load(args.line / 'lines.json')
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        original = archive(base, 'metrics', old['tests'], Path(tmp))
        original.update(supplements)
        summarize(original, out)
        raw = archive(args.line, 'cov', line['tests'], Path(tmp))
        prior = lines(raw.values())
        added = lines(supplements.values()) - prior
    merged = load(out / 'metrics.json')
    before, after = gaps(base), gaps(out)
    closed = before - after
    with (out / 'closed.csv').open('w') as f:
        writer = csv.writer(f, lineterminator='\n')
        writer.writerow(['metric', 'file', 'line', 'column', 'point'])
        writer.writerows(sorted(closed))
    report = {}
    for kind in ('branch', 'toggle'):
        hit, total = old['groups']['all'][kind]
        new_hit, new_total = merged['groups']['all'][kind]
        gain = sum(point[0] == kind for point in closed)
        if total-hit != sum(point[0] == kind for point in before):
            sys.exit('Baseline gaps disagree with metrics.json')
        report[kind] = dict(baseline=[hit, total], fixed=[hit+gain, total],
                            additional=[new_hit-hit-gain, new_total-total],
                            union=[new_hit, new_total])
    all_lines = line['groups']['all']
    if len(prior) != all_lines['total'] or all_lines['combined'] != len(prior):
        sys.exit('Expected a matching complete line baseline with recovery trace')
    values = read(supplements.values())
    report['line'] = dict(fixed=[len(prior)]*2,
                          union=[len(prior)+sum(bool(values[f][i]) for f, i in added),
                                 len(prior)+len(added)])
    report['functional'] = [len(merged['functional_bins'])-len(merged['functional_missing']),
                            len(merged['functional_bins'])]
    mix = instruction_mix(run, cases)
    (out / 'instructions.json').write_text(json.dumps(mix, indent=2)+'\n')
    report['main_mnemonics'] = len(mix)
    report['main_retirements'] = sum(mix.values())
    report['extra_line_gaps'] = sorted((f, i) for f, i in added if not values[f][i])
    report['seeds'] = len(cases)
    report['comparisons'] = sum(len(c['profiles']) for c in cases)
    report['records'] = sum(c.get('records', c['retired']) * len(c['profiles']) for c in cases)
    report['retirements'] = sum(c['retired'] * len(c['profiles']) for c in cases)
    (out / 'delta.json').write_text(json.dumps(report, indent=2)+'\n')
    if args.fields and args.stress:
        from fields import analyze
        analyze(base, args.stress, args.fields)
    print(report)


if __name__ == '__main__':
    main()
