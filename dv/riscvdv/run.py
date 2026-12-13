# SPDX-License-Identifier: Apache-2.0
"""Standalone M0A differential regression. Run from the repository root."""
import json
import os
import shutil
import subprocess as sp
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from compare import reference, retired, check, check_events
from summary import summarize

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'perf'))
from p23 import P4

PROFILES = {'tiny': (0, 0), 'small': P4['p4a1'][:2],
            'balanced': P4['p4c1'][:2], 'performance': P4['p4d1'][:2]}
ISA = 'rv32imc_zicsr_zifencei'
GCC = 'riscv64-unknown-elf-'
ROOT = Path.cwd()


def run(args, cwd, log, timeout=180):
    with (cwd / log).open('w') as f:
        print(*args, file=f, flush=True)
        try:
            sp.run(args, cwd=cwd, stdout=f, stderr=sp.STDOUT, check=True, timeout=timeout)
        except (sp.SubprocessError, OSError) as e:
            raise RuntimeError(f'{cwd / log}: {e}') from e


def setup(out):
    # Keep the upstream checkout read-only. Python 3.12 removed imp.
    src = Path(os.environ['RISCV_DV_ROOT']).resolve()
    if not (src / 'run.py').is_file() or src in out.parents:
        raise ValueError('set RISCV_DV_ROOT to a separate RISCV-DV checkout')
    gen = out / 'generator'
    shutil.copytree(src, gen, ignore=shutil.ignore_patterns('.git', '__pycache__', 'out_*'))
    path = gen / 'pygen/pygen_src/isa/riscv_instr.py'
    path.write_text(path.read_text().replace('from imp import reload',
                                             'from importlib import reload'))
    os.environ['PYTHONPATH'] = str(gen / 'pygen') + os.pathsep + os.getenv('PYTHONPATH', '')
    run([sys.executable, '-c', 'import yaml,vsc'], out, 'dependencies.log')


def generate(d, seed):
    if os.getenv('DV_REPLAY'):
        replay = Path(os.environ['DV_REPLAY'])
        if not (replay / 'seed.txt').is_file():
            replay = replay / f'seed_{seed}'
        if int((replay / 'seed.txt').read_text()) != seed:
            raise ValueError(f'wrong replay seed in {replay}')
        shutil.copyfile(replay / 'input.S', d / 'input.S')
        return
    run([sys.executable, d.parent / 'generator/run.py', '--target', 'rv32imc',
         '--simulator', 'pyflow', '--steps', 'gen', '--testlist', HERE / 'testlist.yaml',
         '--test', 'm0a_random', '--iterations', '1', '--seed', str(seed),
         '--output', d / 'generated', '--isa', ISA, '--priv', 'm', '--mabi', 'ilp32'],
        d, 'gen.log', 600)
    shutil.copyfile(d / 'generated/asm_test/m0a_random_0.S', d / 'input.S')


def build(out, profile, cov):
    depth, mode = PROFILES['tiny' if profile == 'rnmi' else profile]
    flags = ['--coverage-line', '--coverage-branch', '--coverage-toggle'] if cov else []
    run(['verilator', '--binary', '--timing', '--assert', '-j', '4',
         '-Irtl', '-DRV32_RVFI', '-Wno-fatal', '-Wno-PINMISSING', '--top-module', 'tb',
         '-GRNMI='+str(int(profile == 'rnmi')), f'-GDEPTH={depth}', f'-GMODE={mode}', '--Mdir', out / profile, *flags,
         *sorted(Path('rtl').glob('*.v')), 'dv/riscvdv/tb.sv'],
        ROOT, out / f'{profile}.log', 600)


def image_for(d):
    run([GCC+'gcc', '-march='+ISA, '-mabi=ilp32', '-nostdlib',
         f'-Wl,--no-relax,-T,{HERE}/link.ld', 'test.S', '-o', 'test.elf'], d, 'gcc.log')
    run([GCC+'objcopy', '-O', 'binary', 'test.elf', 'mem.bin'], d, 'objcopy.log')
    image = (d / 'mem.bin').read_bytes()
    if len(image) != 0xc000:
        raise ValueError('unexpected memory image size')
    (d / 'mem.hex').write_text(''.join(image[i:i+4][::-1].hex()+'\n'
                                      for i in range(0, len(image), 4)))

def rnmi(out, stalls):
    d = out / 'preemption'
    d.mkdir()
    shutil.copyfile(HERE / 'rnmi.S', d / 'test.S')
    image_for(d)
    work = d / 'rtl'
    work.mkdir()
    run([out / 'rnmi/Vtb', '+seed=12415', *(['+stalls'] if stalls else [])], work, 'rtl.log')
    if 'DONE records=' not in (work / 'rtl.log').read_text():
        raise ValueError('RNMI completion missing')
    print('PASS RNMI priority, MNRET, retry, EBREAK and MRET (RTL only)', flush=True)


def spike(d, seed, priv):
    run([sys.executable, HERE / 'prepare.py', str(seed), *(['--priv'] if priv else [])],
        d, 'prepare.log')
    image_for(d)
    isa = ISA + ('_zicclsm' if priv else '')
    run(['spike', '--isa='+isa, '--priv=m', '-m0x4000:0xc000', '--log-commits',
         '--log=spike.log', *(['-l'] if priv else []), '--instructions=60000', 'test.elf'],
        d, 'iss.log')
    events = []
    with (d / 'spike.log').open() as log:
        rows = reference(log, events if priv else None)
    return rows, events


def simulate(d, seed, profile, ref, events, stalls):
    work = d / profile
    work.mkdir()
    args = [d.parent / profile / 'Vtb', f'+seed={seed}']
    if stalls:
        args.append('+stalls')
    run(args, work, 'rtl.log')
    lines = (work / 'rtl.log').read_text().splitlines()
    check(ref, retired(lines))
    check_events(lines, events)
    done = next(line for line in lines if line.startswith('DONE '))
    print('PASS', d.name, profile, done, flush=True)
    return int(done.split('hit_cycles=')[1])


def main(target):
    env = os.environ
    priv = target == 'dv-priv'
    cov = priv or target in ('dv-random-cov', 'dv-nightly')
    profiles = env['DV_PROFILES'].split(',') if priv or target.startswith(('dv-random', 'dv-nightly')) else []
    jobs = int(env['DV_JOBS'])
    count = int(env['DV_RUNS'] or (100 if target == 'dv-nightly' else 1))
    start = int(env['DV_SEED'])
    if env.get('DV_REPLAY') and (Path(env['DV_REPLAY']) / 'seed.txt').is_file():
        if count != 1:
            raise ValueError('single seed replay requires DV_RUNS=1')
        start = int((Path(env['DV_REPLAY']) / 'seed.txt').read_text())
    if not (jobs > 0 and count > 0 and 0 < start <= start+count-1 < 2**31):
        raise ValueError('use positive jobs, runs and signed 32-bit seeds')
    if len(set(profiles)) != len(profiles) or set(profiles)-PROFILES.keys():
        raise ValueError(f'choose distinct profiles from {list(PROFILES)}')
    if env['DV_STALLS'] not in ('0', '1'):
        raise ValueError('DV_STALLS must be 0 or 1')
    stalls = env['DV_STALLS'] == '1'
    base = ROOT / 'build/riscvdv'
    base.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix=target+'-', dir=base))
    print('Artifacts:', out, flush=True)
    (out / 'python3').symlink_to(sys.executable)
    env['PATH'] = str(out)+os.pathsep+env['PATH']
    env['MAKEFLAGS'] = f'PYTHON3={sys.executable} OPT_FAST=-O0 OPT_SLOW=-O0'
    run([sys.executable, '-m', 'unittest', 'test_compare'], HERE, out / 'unit.log')
    if not env.get('DV_REPLAY'):
        setup(out)

    def case(seed):
        d = out / f'seed_{seed}'
        d.mkdir()
        (d / 'seed.txt').write_text(str(seed)+'\n')
        results = dict(seed=seed, stalls=stalls, profiles=profiles)
        try:
            generate(d, seed)
            if target != 'dv-riscvdv':
                ref, events = spike(d, seed, priv)
                results['records'] = len(ref)
                results['retired'] = len(ref) - sum(e[1] for e in events)
                results['events'] = events
                hits = {}
                for profile in profiles:
                    results['profile'] = profile
                    hits[profile] = simulate(d, seed, profile, ref, events, stalls)
                results.pop('profile', None)
                results['hit_cycles'] = hits
            results['status'] = 'PASS'
            if not profiles:
                print('PASS', d.name, results, flush=True)
        except Exception as exc:
            results.update(status='FAIL', error=str(exc))
            print('FAIL', d, results, file=sys.stderr, flush=True)
        (d / 'result.json').write_text(json.dumps(results, indent=2)+'\n')
        return results

    with ThreadPoolExecutor(jobs) as pool:
        list(pool.map(lambda p: build(out, p, cov), profiles + (['rnmi'] if priv else [])))
        if priv:
            rnmi(out, stalls)
        results = list(pool.map(case, range(start, start+count)))
    (out / 'summary.json').write_text(json.dumps(results, indent=2)+'\n')
    if any(r['status'] != 'PASS' for r in results):
        sys.exit('FAIL: see '+str(out / 'summary.json'))
    if cov:
        files = sorted(out.glob('seed_*/*/coverage.dat'))
        if len(files) != count*len(profiles):
            sys.exit('missing coverage files')
        if priv:
            files.append(out / 'preemption/rtl/coverage.dat')
        run(['verilator_coverage', '--write', 'coverage.dat', *files], out, 'merge.log', 600)
        summarize(out)
    print(f'PASS {count} seeds, {count*len(profiles)} RTL comparisons', out)


if __name__ == '__main__':
    main(sys.argv[1])
