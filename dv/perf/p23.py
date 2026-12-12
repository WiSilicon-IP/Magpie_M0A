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


def defines(name):
    if name not in ALL:
        return ['+define+PERF_' + name.upper().replace('-', '_')]
    n, mode, compact, size = ALL[name]
    return ['+define+PERF_P23', f'+define+P23_DEPTH={n}', f'+define+P23_MODE={mode}',
            f'+define+P23_COMPACT={compact}', f'+define+P23_LINES={size//32 or 1}']


if __name__ == "__main__":
    print(*ALL)
