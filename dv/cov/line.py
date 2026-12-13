#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Collect source-line counts across M0A RTL configurations using Verilator."""
import concurrent.futures as cf
import subprocess as sp
from pathlib import Path
import sys
import os
import json
import tempfile
from report import report

stress = '--stress' in sys.argv
metrics = stress or '--metrics' in sys.argv
base = Path('build/metrics' if metrics else 'build/cov')
if stress:
    base = Path('build/stress')
base.mkdir(parents=True,exist_ok=True)
if stress:
    base = Path(tempfile.mkdtemp(dir=base, prefix='run-'))
    print('Artifacts:', base.resolve(), flush=True)
    seed = int(os.getenv('DV_SEED', '12345'))
    runs = int(os.getenv('DV_RUNS') or 16)
    if seed < 1 or runs < 1 or seed + runs > 2**31:
        sys.exit('Require positive runs and signed 32-bit seeds')
cases={}
soc=Path('dv/soc/files.f').read_text().splitlines()[:-1]


def add(name,files,args='',top=None):
    cases[name]=(top or 'tb_'+name,files+args.split())


def field_suite():
    add("parity_walk", ["ip/bus/axi_xbar/rtl/axi_par_lib.v", "ip/bus/axi2apb/rtl/axi2apb.v",
                        "dv/cov/tb_parity_walk.sv"])
    add("field_walk", soc + ["dv/cov/tb_field_walk.sv"])


def bus_suite():
    add('axi_stress', ['soc/rtl/m0_axi_ifetch.v','dv/cov/tb_axi_stress.sv'])
    add('bus_walk', [f for f in soc if f.startswith('ip/bus/axi_xbar/')] + ['dv/cov/tb_bus_walk.sv'])
    add('io_walk', soc + ['dv/cov/tb_io_walk.sv'])
    add('bridge_walk', ['soc/rtl/axi4_to_reg.v', 'ip/bus/axi2apb/rtl/axi2apb.v',
                        'dv/cov/tb_bridge_walk.sv'])


def suite():
    m1=Path(os.environ.get('MAGPIE_M1A','../Magpie_M1A')).resolve()
    if not (m1/'dv/ip/common/apb_if.sv').is_file():
        raise SystemExit('Set MAGPIE_M1A to a checkout with APB unit testbenches')
    apb = m1 / 'ip/bus/axi2apb/sva/apb4_checker.sv'
    common = m1 / 'dv/ip/common'
    for kind in ('apb_uart', 'apb_gpio', 'apb_timer', 'apb_i2c'):
        dv = m1 / 'ip/periph' / kind / 'dv'
        local = [f for f in soc if f.startswith(('ip/common/', f'ip/periph/{kind}/'))]
        if kind == 'apb_i2c':
            files = [str(apb), f'-I{dv}', f'-I{common}', *local, str(dv/'i2c_bfm.sv')]
        else:
            files = [str(common/'apb_if.sv'), str(apb), f'-I{dv}', *local]
        add(kind, files + [str(dv/f'tb_{kind}.sv')])
    add('i2c_edges',['ip/periph/apb_i2c/rtl/apb_i2c_core.v','dv/cov/tb_i2c_edges.sv'])
    add('ip_edges',[f for f in soc if f.startswith('ip/')]+['dv/soc/tb_m0_xbar.sv','dv/cov/tb_ip_edges.sv'])
    for opt in ('','--irq','--fpga','--fpga --dcls'):
        sp.run([sys.executable,'dv/soc/run_trial.py','--rom-only',*opt.split()],check=True)
    cpu=[str(f) for f in sorted(Path('rtl').glob('*.v'))]
    if metrics:
        dest = base/'retire'
        dest.mkdir(exist_ok=True)
        sp.run(['riscv64-unknown-elf-gcc', '-march=rv32im_zicsr', '-mabi=ilp32',
                '-nostdlib', '-Wl,-Ttext=0', 'dv/cov/retire.S',
                '-o', dest/'retire.elf'], check=True)
        sp.run(['riscv64-unknown-elf-objcopy', '-O', 'binary', '-j', '.text',
                dest/'retire.elf', dest/'retire.bin'], check=True)
        image = (dest/'retire.bin').read_bytes()
        (dest/'retire.hex').write_text(''.join(
            image[i:i+4][::-1].hex() + '\n' for i in range(0, len(image), 4)))
        add('retire', soc + ['dv/cov/tb_retire.sv'])
        add('retire_dcls', soc + ['dv/cov/tb_retire.sv'], '-DM0_DCLS', 'tb_retire')
        (base/'retire_dcls').mkdir(exist_ok=True)
        (base/'retire_dcls/retire.hex').write_bytes((dest/'retire.hex').read_bytes())
        add('fetch_fault', cpu + ['dv/cov/tb_fetch_fault.sv'])
        add('vectors', cpu + ['dv/cov/tb_vectors.sv'])
        add('dmi_count', ['soc/rtl/dm.v', 'dv/cov/tb_dmi_count.sv'])
        add('fifo_walk', ['ip/common/regs/rtl/magpie_fifo.v', 'ip/periph/apb_i2c/rtl/apb_i2c_fifo.v',
                          'dv/cov/tb_fifo_walk.sv'])
        add('toggle', cpu + ['soc/rtl/m0_axi_ifetch.v', 'dv/cov/tb_toggle.sv'])
        field_suite()
        bus_suite()
    add('cpu_edges',cpu+['dv/cov/tb_cpu_edges.sv'])
    add('soc_edges',soc[:]+['dv/cov/tb_soc_edges.sv'])
    for name in ('early','ibuf','muldiv','latch','p2','m0a_fetch'):
        add(name,cpu+['soc/rtl/m0_axi_ifetch.v',f'dv/cpu/tb_{name}.sv'])
    for name in ('axi_ifetch','p1_bypass','p5'):
        files=['soc/rtl/m0_axi_ifetch.v','soc/rtl/m0_axi_mem.v',f'dv/soc/tb_{name}.sv']
        add(name,files)
        if name!='p5':
            add(name+'_sync',files,'-GSYNC=1','tb_'+name)
    for name,params in [('burst',''),('p23','-GP23=1'),('p5soc','-GP23=1 -GP5=1'),('snoop','-GP23=1 -GP5=1 -DP5_STORE_SNOOP')]:
        add(name,soc+['dv/soc/tb_burst_soc.sv'],'-DM0_DCLS '+params,'tb_burst_soc')
    for dcls in (False,True):
        for name,top,fw,bench in [
            ('boot','tb_m0','soc','dv/soc/tb_m0.sv dv/soc/tb_m0_bridge.sv dv/soc/tb_m0_xbar.sv'),
            ('irq','tb_m0_irq','soc_irq','dv/soc/tb_m0_irq.sv'),
            ('fpga','tb_fpga_fw','dcls/fpga' if dcls else 'fpga','fpga/tb_fpga_fw.sv')]:
            add(name+('_dcls' if dcls else ''),soc+[f'build/{fw}/generated/m0_boot_image.v']+bench.split(),('-DM0_DCLS -DDCLS_FI' if dcls else ''),top)


def run(name):
    top,args=cases[name]
    flags = ['--coverage-line']
    if metrics:
        flags += ['--coverage-branch', '--coverage-toggle', '--coverage-user']
        if 'rtl/rv32i.v' in args:
            flags.append('dv/cov/cpu_bins.sv')
        if 'soc/rtl/m0_axi_ifetch.v' in args:
            flags.append('dv/cov/axi_bins.sv')
    d=base/name
    d.mkdir(exist_ok=True)
    dat=d/'coverage.dat'
    dat.unlink(missing_ok=True)
    with (d/'build.log').open('w') as log:
        code=sp.call(['verilator',*flags,'--binary','--timing','--assert','-Wno-fatal','-Wno-PINMISSING','-j','4','-Irtl','-Idv/soc','--Mdir',str(d/'sim'),'--top-module',top,*args],stdout=log,stderr=sp.STDOUT)
    if code: return name+' BUILD FAIL'
    if stress:
        count = runs if name in ('axi_stress','bridge_walk') else 1
        parts = []
        for n in range(seed, seed+count):
            path = d/f'{n}.log'
            with path.open('w') as log:
                code=sp.call([f'sim/V{top}',f'+verilator+seed+{n}'],cwd=d,
                             stdout=log,stderr=sp.STDOUT,timeout=120)
            if code or 'PASS' not in path.read_text() or not dat.is_file():
                raise RuntimeError(f'{name} seed {n} failed, see {path}')
            parts.append(dat.rename(d/f'{n}.dat'))
        sp.run(['verilator_coverage','--write',dat,*parts],check=True)
        return name+' PASS'
    with (d/'run.log').open('w') as log:
        code=sp.call([f'sim/V{top}'],cwd=d,stdout=log,stderr=sp.STDOUT,timeout=300)
    if code or not dat.is_file() or not dat.stat().st_size:
        return name+' RUN FAIL'
    if name == 'm0a_fetch':
        sp.run([sys.executable, 'docs/refresh_fetch.py', str(d/'run.log'), '--check-only'], check=True)
    elif 'PASS' not in (d/'run.log').read_text():
        return name+' MISSING PASS'
    return name+' PASS'


def recovery():
    exe = base/'x.vvp'
    with (base/'x-build.log').open('w') as log:
        sp.run(['iverilog', '-g2012', '-pfileline=1', '-s', 'tb_x_recovery', '-o', exe,
                'soc/rtl/dtm.v', 'soc/rtl/dm.v', 'ip/bus/axi2apb/rtl/axi2apb.v',
                'ip/periph/apb_i2c/rtl/apb_i2c_core.v', 'dv/cov/tb_x_recovery.sv'],
               stdout=log, stderr=sp.STDOUT, check=True)
    trace = sp.run(['vvp', '-i', exe, '+trace'], input='trace on\ncont\n', text=True,
                   stdout=sp.PIPE, stderr=sp.STDOUT, timeout=15, check=True).stdout
    (base/'trace.log').write_text(trace)
    if 'PASS X recovery' not in trace or 'Turning statement tracing on' not in trace:
        raise SystemExit('X recovery or statement tracing failed')
    return trace


def main():
    output = base/('metrics.json' if metrics else 'lines.json')
    output.unlink(missing_ok=True)
    if metrics:
        (base/'gaps.csv').unlink(missing_ok=True)
    os.environ['MAKEFLAGS'] = (os.getenv('MAKEFLAGS', '') +
                              f' PYTHON3={sys.executable} OPT_FAST=-O0 OPT_SLOW=-O0')
    if stress:
        bus_suite()
        add('soc_edges',soc+['dv/cov/tb_soc_edges.sv'])
        add('i2c_edges',['ip/periph/apb_i2c/rtl/apb_i2c_core.v','dv/cov/tb_i2c_edges.sv'])
        add('p5',['soc/rtl/m0_axi_ifetch.v','soc/rtl/m0_axi_mem.v','dv/soc/tb_p5.sv'])
        with cf.ThreadPoolExecutor(max_workers=6) as pool:
            for name, result in zip(cases, pool.map(run,cases)):
                print(result,flush=True)
                if result != name+' PASS':
                    sys.exit(f'Failed {name}: see {base/name}')
        sp.run(['verilator_coverage','--write',base/'coverage.dat',
                *(base/name/'coverage.dat' for name in cases)],check=True)
        record=dict(seed=seed, runs=runs, tests=list(cases), status='PASS')
        (base/'summary.json').write_text(json.dumps(record,indent=2)+'\n')
        print(f'PASS {runs} seeds each for axi_stress and bridge_walk plus five directed tests')
        return
    suite()
    jtag = Path('build') / ('metrics_jtag' if metrics else 'soc_jtag') / 'coverage.dat'
    jtag.unlink(missing_ok=True)
    sp.run([sys.executable, 'dv/soc/run_jtag.py'], env=dict(os.environ, M0A_COV='metrics' if metrics else '1'), check=True)
    with cf.ThreadPoolExecutor(max_workers=6) as pool:
        results = list(pool.map(run, cases))
    print(*results, sep='\n')
    if any(result != name+' PASS' for name, result in zip(cases, results)):
        raise SystemExit('DV failed. See build/cov/<test> logs')
    files = {name: base/name/'coverage.dat' for name in cases}
    files['jtag'] = jtag
    if metrics:
        files['jtag_dcls'] = Path('build/metrics_jtag_dcls/coverage.dat')
        files['jtag_dcls'].unlink(missing_ok=True)
        sp.run([sys.executable, 'dv/soc/run_jtag.py'],
               env=dict(os.environ, M0A_COV='metrics_dcls'), check=True)
        from metrics import summarize
        summarize(files, base)
    else:
        report(files, recovery(), output)


if __name__ == '__main__':
    main()
