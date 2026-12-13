#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Validate tb_m0a_fetch samples and rebuild just the M0A fetch diagrams."""
import csv
import sys
from pathlib import Path

FIELDS = 'mode cycle state pc ir hit fill row victim cexec iv ir_ready ia rv rr av araddr rvalid ra last fence tgt'.split()


def main(log):
    with open(log) as f:
        rows = [r[1:] for r in csv.reader(f) if r and r[0] == 'FETCH']
    traces = {}
    for row in rows:
        r = dict(zip(FIELDS, row, strict=True))
        seq = traces.setdefault(r['mode'], [])
        assert int(r['cycle']) == len(seq)
        seq.append(r)
    assert len(traces) == 11 and all(len(t) == 22 for t in traces.values())
    assert [r['state'] for r in traces['tiny'][7:11]] == list('3123')
    for mode in ('small', 'performance', 'sram'):
        assert all(r['hit']=='1' and r['iv']=='0' for r in traces[mode][7:11])
        assert traces[mode][11]['hit']=='0'
    assert [r['ir_ready'] for r in traces['performance'][11:14]] == list('001')
    assert traces['rvc'][3]['cexec']=='1' and traces['rvc'][6]['fence']=='1'
    assert traces['direct'][7]['iv']=='1' and traces['victim'][7]['victim']=='1'
    assert all(traces[m][7]['hit']=='1' for m in ('balanced','xor'))
    for mode, first in [('wrap', 2), ('incr', 6)]:
        seq = traces[mode]
        assert next(i for i,r in enumerate(seq) if r['rv']=='1') == first
        assert [int(r['ra'],16) for r in seq if r['rvalid']=='1'] == [
            ((16 if mode=='wrap' else 0) + 4*i) % 32 for i in range(8)]
        assert seq[9]['last']=='1' and seq[first+1]['state']=='3'
    if "--check-only" in sys.argv:
        return
    from gen_design_report import DOCS, fetch_waves, save_svg
    with (Path(DOCS) / 'm0a/fetch.csv').open('w', newline='') as f:
        writer = csv.writer(f, lineterminator='\n')
        writer.writerow(FIELDS)
        for mode in sorted(traces):
            writer.writerows(r.values() for r in traces[mode])
    for key, svg in fetch_waves():
        save_svg('m0a_fetch_' + key + '.svg', svg)


if __name__ == '__main__':
    main(sys.argv[1])
