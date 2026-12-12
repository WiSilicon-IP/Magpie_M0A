# SPDX-License-Identifier: Apache-2.0
"""One set of knobs for CoreMark, latency sweeps and Design Compiler."""
# IBUF entries, indexing mode, compact payload, synchronous cache bytes
P2 = dict(p2a=(128,0,0,0), p2b=(256,0,0,0), p2c=(128,2,0,0),
          p2d=(128,3,0,0), p2e=(128,4,0,0), p2f=(128,1,0,0),
          p2g=(128,0,1,0))
P3 = {f'p3d{n}c{size}': (n,0,0,size) for n,size in
      [(64,512),(64,1024),(128,512),(128,1024),(128,2048),(256,1024)]}
JOINT = {f'{name}c1024': (depth,mode,compact,1024)
         for name,(depth,mode,compact,_) in P2.items() if mode or compact}
ALL = {**P2, **P3, **JOINT}


P4 = {f'p4{letter}{gate}': (depth,mode,1,0)
      for letter,mode,depth in [('a',0,128),('b',0,256),('c',2,128),('d',2,256),
                                ('e',4,128),('f',4,256)] for gate in (0,1)}
# L1 ways, WRAP, line invalidation, executable L0 SRAM KiB, cache SRAM.
P5_L0 = {'p5dual': 2, 'p5victim': 4}
P5 = {'p5incr': (1,0,0,0,0), 'p5wrap': (1,1,0,0,0),
      'p5two': (2,0,0,0,0), 'p5both': (2,1,0,0,0),
      'p5dual': (2,1,0,0,0), 'p5victim': (2,1,0,0,0),
      'p5ramlocal': (1,0,0,0,0), 'p5ramflush': (1,0,0,0,1),
      'p5ramline': (1,0,1,0,1), 'p5raml0': (1,0,1,40,1),
      'p5ramfast': (1,0,0,40,0), 'p5ramboth': (2,1,1,40,1)}
PROFILES = {**ALL, **P4, **{k: (256, P5_L0.get(k, 0), 1,
                             0 if k in ('p5ramfast', 'p5ramlocal') else 1024)
                           for k in P5}}


def defines(name):
    if name not in PROFILES:
        return ['+define+PERF_' + name.upper().replace('-', '_')]
    if name in P5:
        ways, wrap, inv, kb, ram = P5[name]
        return ['+define+PERF_P5', f'+define+P5_MODE={P5_L0.get(name,0)}', f'+define+P5_WAYS={ways}', f'+define+P5_WRAP={wrap}',
                f'+define+P5_INV={inv}', f'+define+P5_KB={kb}', f'+define+P5_RAM={ram}',
                f'+define+P5_LOCAL={64 if name.startswith("p5ram") else 0}']
    n, mode, compact, size = PROFILES[name]
    return ([f'+define+PERF_P4={name[-1]}'] if name in P4 else []) + [
            '+define+PERF_P23', f'+define+P23_DEPTH={n}', f'+define+P23_MODE={mode}',
            f'+define+P23_COMPACT={compact}', f'+define+P23_LINES={size//32 or 1}']


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--p45", action="store_true")
    print(*({**P4, **P5} if parser.parse_args().p45 else ALL))
