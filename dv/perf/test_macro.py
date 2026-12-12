# SPDX-License-Identifier: Apache-2.0
"""Check concurrent fill, synchronous read and output hold on local models."""
import subprocess
from p3_dc import ROOT, macro

for aw in (7, 8, 9):
    db, cell = macro(4 << aw, 'ss125')
    model, = (db.parents[1] / 'VERILOG').glob('*_tt0p9v25c.v')
    obj = ROOT / 'build' / f'ram{aw}'
    subprocess.run(['iverilog', '-g2012', '-s', 'tb_icache_ram', '-o', obj,
                    f'-Ptb_icache_ram.AW={aw}', f'-DM0A_SRAM_AW={aw}',
                    f'-DM0A_SRAM_CELL={cell}', model, 'soc/rtl/m0_axi_ifetch.v',
                    'dv/soc/tb_icache_ram.sv'], cwd=ROOT, check=True)
    subprocess.run(['vvp', obj], check=True)

    # Repeat the self-modifying code test with the same model in the SoC.
    files = (ROOT / 'dv/soc/files.f').read_text().splitlines()
    filelist = ROOT / 'build' / f'ram{aw}.f'
    filelist.write_text('\n'.join(f for f in files if 'm0_boot_image.v' not in f) + '\n')
    for p5 in (0, 1):
        subprocess.run(['iverilog', '-g2012', '-s', 'tb_burst_soc', '-o', obj,
                        '-DM0_DCLS', f'-Ptb_burst_soc.P5={p5}', '-Ptb_burst_soc.P23=1', f'-Ptb_burst_soc.LINES={1<<(aw-3)}',
                        f'-DM0A_SRAM_AW={aw}', f'-DM0A_SRAM_CELL={cell}', '-f', filelist,
                        'dv/soc/tb_burst_soc.sv', model], cwd=ROOT, check=True)
        subprocess.run(['vvp', obj], check=True)
