# SPDX-License-Identifier: Apache-2.0
"""P6 field tests and evidence for the previous unresolved design points."""
import csv
import json
import re
import subprocess
import sys
import tempfile
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from pathlib import Path

import reach

TOP = 'soc/rtl/magpie_m0_top.v'
# Reviewed SoC nets only. Never infer a generic IP input from the SoC tie-off.
NETS = set('''m_axi_rdata plic_rdata s_axi_araddr m_axi_rresp m_axi_bresp
    s_axi_arlen prdata s_axi_awaddr c_d_arprot c_d_awprot c_i_araddr c_i_arprot
    c_d_araddr c_d_awaddr pready s_axi_awvalid s_axi_wvalid s_axi_bready'''.split())
MUX = {f'm_axi_{channel}{field}': width for channel in ('aw', 'ar')
       for field, width in dict(size=3, cache=4, prot=3, lock=1, id=1, len=8, burst=2).items()}
NETS.update('s'+name[1:] for name in MUX)
CDEC = 'cpu.u_ifu.g_compressed.u_cdec.'
NETS.update(CDEC + name for name in
            'imm_lw imm_lwsp imm_swsp imm_4spn imm_16sp r_hi_p r_lo_p'.split())
NETS.update(['cpu.u_idu.imm_b','cpu.u_idu.imm_j','cpu.imm_b','cpu.imm_j'])


def build():
    import line
    line.metrics = True
    parent = Path('build/fields')
    parent.mkdir(exist_ok=True)
    out = Path(tempfile.mkdtemp(dir=parent,prefix='run-'))
    print('Artifacts:', out.resolve(), flush=True)
    line.base = out
    line.field_suite()
    line.add("victim_walk", ["rtl/rv32_ifu.v", "rtl/rv32i_cdec.v", "dv/cov/tb_victim_walk.sv"])
    line.add("i2c_pair", [f for f in line.soc if "apb_i2c/" in f] + ["dv/cov/tb_i2c_pair.sv"])
    line.add("sba_walk", line.soc + ["build/soc/generated/m0_boot_image.v","dv/cov/tb_sba_walk.sv"], "-DM0_DCLS")
    line.add("bus_walk", [f for f in line.soc if f.startswith("ip/bus/axi_xbar/")] +
             ["dv/cov/tb_bus_walk.sv"])
    reach.OUT = out/'matrix'
    reach.OUT.mkdir()
    cases = [(p, d) for p in range(5) for d in (0, 1)]
    with ThreadPoolExecutor(5) as pool:
        tests = [pool.submit(line.run, t) for t in line.cases]
        matrix = dict(pool.map(partial(reach.elaborate, full=True, extra=NETS), cases))
        for name, task in zip(line.cases, tests):
            result = task.result()
            print(result)
            if result != name+' PASS':
                sys.exit(f'Failed {name}: see {out/name}')
    subprocess.run(['verilator_coverage','--write',out/'coverage.dat',
                    *(out/t/'coverage.dat' for t in line.cases)], check=True)
    (out/'constants.json').write_text(json.dumps(matrix, indent=2)+'\n')
    (out/'summary.json').write_text(json.dumps(dict(status='PASS',tests=list(line.cases)))+'\n')


def classify(file, signal, matrix):
    match = re.fullmatch(r'(.+?)\[(\d+)\]', signal)
    field, index = (match[1], int(match[2])) if match else (signal, 0)
    net = None
    if file == TOP and field in NETS:
        net = field
    elif file == 'rtl/rv32i_cdec.v' and CDEC+field in NETS:
        net = CDEC+field
    elif file in ('rtl/rv32i.v','rtl/rv32_idu.v') and field in ('imm_b','imm_j'):
        net = ('cpu.' if file.endswith('rv32i.v') else 'cpu.u_idu.') + field
    if net:
        values = {row.get(net, '')[index:index+1] for row in matrix.values()}
        if values in ({'0'}, {'1'}):
            return 'net_constant', f'{net}[{index}]={values.pop()} in all ten elaborations'
    if file == TOP and field in MUX:
        # For each legal grant (0..2), the output selects the corresponding
        # master field. Slave IDs prepend two grant bits to the one-bit ID.
        width = MUX[field]
        lane = index % (3 if field.endswith('id') else width)
        if lane < width:
            source = 's'+field[1:]
            values = {row.get(source,'')[i:i+1] for row in matrix.values()
                      for i in (lane, width+lane, 2*width+lane)}
            if values in ({'0'}, {'1'}):
                return 'route_invariant', f'{source} lane {lane}={values.pop()} for all 3 legal grants in 10 builds'
    if file in ('rtl/rv32_lsu.v','rtl/rv32i.v'):
        # 32-bit data shifted by a byte offset of at most 3 cannot reach bit 56.
        if ((field=='second_st_data' and index>=24) or
            (field=='g_misalign.store_bytes' and index>=56) or
            (field=='g_misalign.lanes' and index==7) or
            (field=='second_st_strb' and index==3)):
            return 'width_bound', 'rv32_lsu.v: 4 bytes shifted by 0..3 lanes never occupy lane 7'
    return 'unresolved', 'No test witness or reviewed bound'



def analyze(base, stress, out):
    """Partition prior design gaps, retaining individual simulation witnesses."""
    matrix = json.loads((out/'constants.json').read_text())
    if set(matrix) != {f'cfg{i}_dcls{j}' for i in range(5) for j in (0, 1)}:
        raise ValueError('Incomplete elaboration matrix')

    def missing(folder):
        with (folder/'combined/gaps.csv').open() as stream:
            return {(f,int(l),int(c),p) for t,f,l,c,p in list(csv.reader(stream))[1:]
                    if t == 'toggle'}

    before, after = missing(stress), missing(out)
    witnesses = {}
    for name in json.loads((out/'summary.json').read_text())['tests']:
        with (out/name/'coverage.dat').open('rb') as stream:
            reach.scan(stream, name, witnesses)
    counts = Counter()
    modules = {}
    with (base/'points.csv').open() as stream, (out/'fields.csv').open('w') as dest:
        writer = csv.writer(dest, lineterminator='\n')
        writer.writerow(['file','line','column','point','status','evidence'])
        for row in csv.DictReader(stream):
            key = (row['file'],int(row['line']),int(row['column']),row['point'])
            if key not in before or row['status'] != 'unresolved':
                continue
            status, why = classify(key[0], key[3].rsplit(':',1)[0], matrix)
            tests = witnesses.get(key)
            if bool(tests) != (key not in after):
                raise ValueError(f'Coverage witness mismatch for {key}')
            if tests:
                if status != 'unresolved':
                    raise ValueError(f'Review structural classification of {key}: {why}')
                status, why = 'tested', ' '.join(sorted(tests))
            counts[status] += 1
            modules.setdefault(key[0], Counter())[status] += 1
            writer.writerow([*key,status,why])
    result = dict(directions=sum(counts.values()), counts=counts, modules=modules)
    # Supplemental ratio only: remove both directions of each reviewed
    # fixed bit, including one-sided initialization hits. Never edit raw data.
    with (out/'fields.csv').open() as stream:
        detail = {(r['file'],int(r['line']),int(r['column']),r['point']):r
                  for r in csv.DictReader(stream)}
    fixed = set()
    remaining = Counter()
    with (base/'points.csv').open() as stream, (out/'remaining.csv').open('w') as dest:
        writer = csv.writer(dest, lineterminator='\n')
        writer.writerow(['file','line','column','point','status','evidence'])
        for row in csv.DictReader(stream):
            key = (row['file'],int(row['line']),int(row['column']),row['point'])
            if key not in after:
                continue
            item = detail.get(key, row)
            kind = item['status']
            remaining[kind] += 1
            writer.writerow([*key,kind,item['evidence']])
            if kind in ('constant','net_constant','route_invariant','width_bound'):
                fixed.add((*key[:3],key[3].rsplit(':',1)[0]))
    hit,total = json.loads((out/'combined/delta.json').read_text())['toggle']['fixed']
    if sum(remaining.values()) != total-hit:
        raise ValueError('Archived points inconsistent with fixed denominator')
    pairs = {(*key[:3],key[3]+':'+direction) for key in fixed
             for direction in ('0->1','1->0')}
    # Count a direction as previously hit only if the original design actually
    # instrumented it. A single constant direction alone is not a full pair.
    import tarfile
    original = {}
    with tarfile.open(base/'raw.tar.gz') as archive:
        for item in archive:
            if item.isfile() and item.name.endswith('/coverage.dat'):
                with archive.extractfile(item) as stream:
                    reach.scan(stream, item.name, original)
    if len(original) != total or not pairs.issubset(original):
        raise ValueError('Missing original toggle directions')
    one_sided = pairs - after
    for key in one_sided:
        if not original[key] or not key[3].endswith(':0->1'):
            raise ValueError(f'Inspect conflicting transition {key}')
    result.update(remaining=remaining, raw=[hit,total], reviewed_bits=len(fixed),
                  fixed_rises=len(one_sided),
                  diagnostic=[hit-len(one_sided),total-len(pairs)])
    (out/'fields.json').write_text(json.dumps(result,indent=2)+'\n')
    print('Previous unresolved directions:',dict(counts))


if __name__ == '__main__':
    build()
