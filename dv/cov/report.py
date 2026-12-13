# SPDX-License-Identifier: Apache-2.0
"""Merge unique RTL source lines, retaining the original Verilator denominator."""
import json
import re
from pathlib import Path

GROUPS = ('rtl/', 'soc/rtl/', 'ip/')


def read(files):
    points = {}
    for path in files:
        with path.open() as stream:
            for row in stream:
                if not row.startswith("C '"):
                    continue
                meta, count = row[3:].rsplit("' ", 1)
                fields = dict(x.split('\x02', 1) for x in meta.split('\x01') if '\x02' in x)
                name = fields['f']
                if fields.get('t') != 'line' or not name.startswith(GROUPS):
                    continue
                lines = points.setdefault(name, {})
                for part in fields.get('S', fields['l']).split(','):
                    lo, _, hi = part.partition('-')
                    for i in range(int(lo), int(hi or lo) + 1):
                        lines[i] = max(lines.get(i, 0), int(count))
    return points


def report(files, trace, output):
    points = read(files.values())
    executed = set(re.findall(r'^([^:\n]+):(\d+): Nonblocking assignment\.', trace, re.M))
    result = {}
    for name, lines in sorted(points.items()):
        missing = sorted(i for i, n in lines.items() if not n)
        extra = [i for i in missing if (name, str(i)) in executed]
        result[name] = dict(total=len(lines), verilator_missing=missing, icarus_added=extra,
                            missing=sorted(set(missing) - set(extra)))
    groups = {}
    for prefix in (*GROUPS, 'all'):
        rows = [r for name, r in result.items() if prefix == 'all' or name.startswith(prefix)]
        total = sum(r['total'] for r in rows)
        raw = total - sum(len(r['verilator_missing']) for r in rows)
        hit = total - sum(len(r['missing']) for r in rows)
        groups[prefix] = dict(verilator=raw, combined=hit, total=total)
        print(f'{prefix:10} Verilator {raw}/{total}   combined {hit}/{total}')
    manifest = set(Path('dv/soc/files.f').read_text().splitlines())
    absent = sorted(f for f in manifest - points.keys() if f.startswith(GROUPS))
    data = dict(tests=list(files) + ['x_recovery'], groups=groups, files=result,
                manifest_without_line_points=absent)
    output.write_text(json.dumps(data, indent=2) + '\n')
    if any(g['combined'] != g['total'] or not g['total'] for g in groups.values()):
        raise SystemExit(f'Incomplete coverage. See {output}')
