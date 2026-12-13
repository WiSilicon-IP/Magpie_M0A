#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Conservative toggle triage. Never changes raw Verilator results."""
import argparse
import csv
import json
import re
import subprocess
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

OUT = Path('build/metrics/reach')
TOP = 'magpie_m0_top'
# Only explicitly reviewed tie-offs/field layouts can qualify. In particular
# an integrated SoC constant cannot exempt a generic IP input in a unit test.
CSR = 'cpu.g_zicsr.u_csr.'
DM = 'u_dbg.u_dtm.u_dm.'
RULES = {}


def allow(path, prefix, names, variable, reason):
    for name in names.split():
        RULES[path, name] = (prefix + name, variable, reason)


top = 'soc/rtl/magpie_m0_top.v'
for side in ('m_axi_', 's_axi_'):
    for suffix in ('awchk', 'archk', 'wchk', 'rchk', 'bchk', 'hchk_in', 'hchk_out'):
        allow(top, '', side + suffix, 0, 'Top ties check inputs low and instantiates PARITY=0')
allow(top, '', 's_axi_awaddr s_axi_wdata', ~0xffffffff, 'Read-only instruction port')
allow(top, '', 's_axi_wstrb', ~15, 'Read-only instruction port')
allow(top, '', 's_axi_arlen', 255, 'Single-beat data and debug adapters')
allow(top, '', 's_axi_arburst', 3, 'Only instruction adapter supports WRAP')
allow(top, '', 's_axi_awlen s_axi_awsize s_axi_awburst s_axi_awlock s_axi_awcache '
      's_axi_awprot s_axi_awid s_axi_wlast s_axi_arsize s_axi_arlock s_axi_arcache '
      's_axi_arid s_axi_arprot', 0, 'Fixed master fields in SoC and AXI-Lite adapters')
allow(top, '', 'irq_fast', 15, 'Only four fast interrupt sources wired')
allow(top, '', 'paddr sba_awaddr sba_araddr', ~3, 'Word alignment')
allow('rtl/axil2axi4.v', 'adapter_d.', ' '.join(
    'm_axi_' + channel + field for channel in ('ar', 'aw')
    for field in ('len', 'size', 'burst', 'lock', 'cache', 'qos', 'region')),
    0, 'AXI-Lite fixed attributes')
allow('rtl/rv32i.v', 'cpu.', 'i_arprot d_arprot d_awprot', 0, 'Fixed AXI protection attributes')
allow('rtl/rv32_ifu.v', 'cpu.u_ifu.', 'i_arprot', 0, 'Fixed instruction protection attributes')
allow('rtl/rv32i.v', 'cpu.', 'addr_mask', 3, 'Only low bits depend on misalignment support')
allow('rtl/rv32i.v', 'cpu.', 'imm_u', ~0xfff, 'U immediate is shifted by twelve')
allow('rtl/rv32_idu.v', 'cpu.u_idu.', 'imm_u', ~0xfff, 'U immediate is shifted by twelve')
allow('rtl/rv32_dbg.v', 'cpu.u_dbg.', 'dcsr_val', 0x85cc, 'DCSR field layout')
csr = 'rtl/rv32i_csr.v'
allow(csr, CSR, 'mstatus_v mstatus_o mstatus_a_o', 0x88, 'Only MIE and MPIE vary')
allow(csr, CSR, 'mie_v mie_o mip_v mip_o', 0x7fff0888, 'Standard and 15 fast IRQs')
allow(csr, CSR, 'mcinh_v', 5, 'Only CY and IR implemented')
allow(csr, CSR, 'mncause_v', 1 << 31, 'Only RNMI interrupt zero implemented')
allow(csr, CSR, 'mnstatus_v', 0x1808, 'RNMI optional, only NMIE writable')
allow('rtl/rv32i.v', 'cpu.', 'g_zicsr.zc_mstatus g_zicsr.zc_mstatus_a', 0x88, 'CSR status layout')
allow('rtl/rv32i.v', 'cpu.', 'g_zicsr.zc_mie g_zicsr.zc_mip', 0x7fff0888, 'CSR interrupt layout')
allow('soc/rtl/dm.v', DM, 'dmcontrol_read', 0x80000003, 'DM control read mask')
allow('soc/rtl/dm.v', DM, 'dmstatus_read', 0xfffc0, 'DM status layout including optional authentication')
allow('soc/rtl/dm.v', DM, 'abstractcs_read', 0x1700, 'Only busy and cmderr vary')
allow('soc/rtl/dm.v', DM, 'hartinfo_read', 0, 'Fixed hart information')
allow('soc/rtl/dm.v', DM, 'sbcs_read', 0x7fffff, 'Fixed SBA version and reserved fields')
allow('soc/rtl/dtm.v', 'u_dbg.u_dtm.', 'dtmcs_view', 0xc00, 'Only dmistat can vary')
for path, prefix in [('dm', DM), ('dtm', 'u_dbg.u_dtm.'), ('rv_debug_dtm', 'u_dbg.')]:
    allow(f'soc/rtl/{path}.v', prefix, 'sba_awaddr sba_araddr', ~3, 'Word-aligned SBA address')


def elaborate(case, *, full=False, extra=()):
    preset, lockstep = case
    name = f'cfg{preset}_dcls{lockstep}'
    dest = OUT / name
    dest.mkdir(parents=True, exist_ok=True)
    sources = [s for s in Path('dv/soc/files.f').read_text().splitlines() if s.endswith('.v')]
    flags = '-DM0_DCLS' if lockstep else ''
    params = dict(M0_CONFIG=preset, FPGA_I2C=lockstep, I_BURST=lockstep,
                  I_LOCAL_ROM_KB=0, I_WRAP=lockstep)
    settings = ' '.join(f'-set {k} {v}' for k, v in params.items())
    script = dest / 'check.ys'
    net = dest / 'top.json'
    script.write_text(f"""read_verilog -sv -Irtl {flags} {' '.join(sources)}
chparam {settings} {TOP}
hierarchy -check -top {TOP}
proc
flatten
opt {'-full' if full else '-fast'}
write_json {net}
""")
    with (dest/'yosys.log').open('w') as log:
        subprocess.run(['yosys', '-s', script], stdout=log, stderr=subprocess.STDOUT, check=True)
    design = json.loads(net.read_text())
    module, = [v for v in design['modules'].values() if int(v['attributes'].get('top', '0'), 2)]
    nets = module['netnames']
    constants = {}
    for path in sorted({v[0] for v in RULES.values()} | set(extra)):
        key = path.replace('cpu.', 'cpu.u_main.', 1) if lockstep else path
        wire = nets.get(key)
        if wire and not wire.get('upto') and not wire.get('offset'):
            constants[path] = ''.join(str(b) if b in ('0', '1') else '-' for b in wire['bits'])
    return name, constants


def run_matrix():
    cases = [(p, d) for p in range(5) for d in (0, 1)]
    with ThreadPoolExecutor(max_workers=4) as pool:
        matrix = dict(pool.map(elaborate, cases))
    (OUT/'constants.json').write_text(json.dumps(matrix, indent=2)+'\n')
    return matrix


def classify(key, matrix):
    name, line, col, point = key
    signal = point.rsplit(':', 1)[0]
    match = re.fullmatch(r'(.+)\[(\d+)\]', signal)
    if match:
        field, index = match.groups()
        bit = int(index)
        rule = RULES.get((name, field))
        if rule:
            net, variable, basis = rule
            if not (variable >> bit) & 1:
                values = {row.get(net, '')[bit:bit+1] for row in matrix.values()}
                if values in ({'0'}, {'1'}):
                    return 'constant', net, values.pop(), basis
        if ((name == 'soc/rtl/clint.v' and field == 'mtime_r') or
                (name in ('soc/rtl/dm.v', 'soc/rtl/dtm.v', 'soc/rtl/rv_debug_dtm.v')
                 and re.fullmatch(r'dmi_(reads|writes)(_r|_unused)?', field))):
            unit = 'clocks' if field == 'mtime_r' else 'accepted DMI operations'
            return 'counter', '', '', f'Bit {bit} first rises after 2^{bit} {unit} from reset'
    return 'unresolved', '', '', 'No structural proof or observed transition'


def scan(stream, label, points):
    for row in stream:
        if b'\x01t\x02toggle\x01' not in row:
            continue
        meta, count = row.decode()[3:].rsplit("' ", 1)
        f = dict(x.split('\x02', 1) for x in meta.split('\x01') if '\x02' in x)
        if not f['f'].startswith(('rtl/', 'soc/rtl/', 'ip/')):
            continue
        key = f['f'], int(f['l']), int(f['n']), f['o']
        hits = points.setdefault(key, set())
        if int(count):
            hits.add(label)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', type=Path, help='Previous raw.tar.gz with identical DUT source locations')
    args = parser.parse_args()
    OUT.mkdir(exist_ok=True, parents=True)
    summary = OUT/'summary.json'
    summary.unlink(missing_ok=True)
    metrics = json.loads((OUT.parent/'metrics.json').read_text())
    current = {}
    for test in metrics['tests']:
        folder = Path('build/metrics_' + test) if test in ('jtag', 'jtag_dcls') else OUT.parent/test
        with (folder/'coverage.dat').open('rb') as stream:
            scan(stream, test, current)
    raw = sum(bool(v) for v in current.values())
    if [raw, len(current)] != metrics['groups']['all']['toggle']:
        raise ValueError('Raw counters and metrics.json differ. Rerun make dv-metrics.')
    old = {}
    if args.baseline:
        import tarfile
        with tarfile.open(args.baseline) as archive:
            for item in archive:
                if item.isfile() and item.name.endswith('/coverage.dat'):
                    with archive.extractfile(item) as stream:
                        scan(stream, item.name, old)
        if old.keys() != current.keys():
            raise ValueError('Toggle point sets differ. Compare only matching DUT builds.')
    matrix = run_matrix()
    categories = Counter()
    files = {}
    newly_hit = lost = initial = 0
    with (OUT/'points.csv').open('w', newline='') as out:
        table = csv.writer(out, lineterminator='\n')
        table.writerow(['file', 'line', 'column', 'point', 'baseline', 'status', 'tests',
                        'net', 'constant_value', 'evidence'])
        for key, hits in sorted(current.items()):
            previous = bool(old[key]) if old else None
            status, net, value, evidence = classify(key, matrix)
            if status == 'constant' and (hits or previous):
                # A tied-high net may be counted once at initialization.
                # Exclude this hit from BOTH sides of the diagnostic ratio.
                if value != '1' or not key[-1].endswith(':0->1'):
                    raise ValueError(f'Observed toggle contradicts structural model {key}')
            if hits:
                newly_hit += int(previous is False)
                if status == 'constant':
                    status = 'constant_startup'
                    initial += 1
                elif previous is False:
                    status, net, value, evidence = 'new_hit', '', '', 'Verilator coverage.dat'
                else:
                    continue
            else:
                lost += int(bool(previous))
                categories[status] += 1
            files.setdefault(key[0], Counter())[status] += 1
            table.writerow([*key, previous, status, ' '.join(sorted(hits)), net, value, evidence])
    total = len(current)
    result = dict(raw_hits=raw, total=total, percent=100*raw/total, remaining=categories,
                  constant_startup_hits=initial, structural_hits=raw-initial,
                  structural_denominator=total-categories['constant']-initial,
                  structural_percent=100*(raw-initial)/(total-categories['constant']-initial),
                  configurations=list(matrix), by_file=files)
    if old:
        result.update(baseline_hits=sum(bool(v) for v in old.values()), new_hits=newly_hit,
                      lost_hits=lost)
    summary.write_text(json.dumps(result, indent=2)+'\n')
    print(f'Toggle {raw}/{total} ({100*raw/total:.3f}%). Missing by class {dict(categories)}')
    if 10*raw < 9*total:
        raise SystemExit('Raw toggle target of 90% missed')


if __name__ == '__main__':
    main()
