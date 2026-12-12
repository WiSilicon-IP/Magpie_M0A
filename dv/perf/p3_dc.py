# SPDX-License-Identifier: Apache-2.0
"""Build a CPU + AXI fetch synthesis boundary using the CPU's actual ports."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def macro(size, corner):
    suffix = {'ss125':'125', 'ssm40':'m40'}[corner]
    db, = (ROOT / 'build/ram').glob(f'*a{size//4}x32m4m*/NLDM/*_ssg0p81v{suffix}c.db')
    cell = re.search(r'(?m)^\s*cell\s*\(\s*(\w+)', db.with_suffix('.lib').read_text())[1]
    return db, cell


def wrapper(out, params, size, ways=1, wrap=0):
    rtl = (ROOT / 'rtl/rv32i.v').read_text().split('module rv32i #(', 1)[1]
    ports = rtl.split(') (', 1)[1].split('\n);', 1)[0]
    ports = re.sub(r'`ifdef RV32_RVFI.*?`endif', '', ports, flags=re.S)
    wires, connections, bridge = [], [], []
    for width, name in re.findall(r'(?:input|output)\s+wire\s+(\[\d+:0\]\s+)?(\w+)', ports):
        signal = name
        if name.startswith('i_') and name != 'i_arprot':
            signal = 'c_' + name
            wires.append(f'wire {width}{signal};')
            bridge.extend([f'.{name}({signal})', f'.{name[2:]}({name})'])
        connections.append(f'.{name}({signal})')
    assert len(bridge) == 14
    settings = ', '.join(f'.{k}({v})' for k,v in params.items())
    (out / 'front.v').write_text(f"""module front (
    output wire [7:0] i_arlen, input wire i_rlast, {ports});
    {' '.join(wires)}
    rv32i #({settings}) cpu ({', '.join(connections)});
    m0_axi_ifetch #(.ENABLE(1), .LINES({size//32}), .LINE_BYTES(32), .SYNC_RAM(1),
                     .WAYS({ways}), .WRAP({wrap}))
    adapter_i (.inv_valid(1'b0), .inv_word(14'b0), .clk(clk), .rst_n(rst_n), .flush_i(fence_i_o || debug_mode_o),
        .arlen(i_arlen), .rlast(i_rlast), {', '.join(bridge)});
endmodule
""")


def front_saif(raw, out):
    """Keep the CPU and adapter subtrees. Rebuild the wrapper's port activity."""
    header, dut = raw.split('  (INSTANCE dut\n', 1)
    def child(name):
        return dut.split(f'   (INSTANCE {name}\n', 1)[1].split('\n   )', 1)[0]

    cpu, adapter = child('cpu'), child('adapter_i')
    ports = (out / 'front.v').read_text().split(');', 1)[0]
    rows = []
    for width, name in re.findall(r'(?:input|output)\s+wire\s+(?:\[(\d+):0\]\s+)?(\w+)', ports):
        external = name.startswith('i_') and name != 'i_arprot'
        signal = name[2:] if external else name
        nets = (adapter if external else cpu).split('\n    )', 1)[0]
        matches = [line.strip() for line in nets.splitlines()
                   if line.strip().startswith(('(' + signal + ' ', '(' + signal + r'\['))]
        if len(matches) != int(width or 0) + 1:
            raise ValueError(f'Invalid wrapper activity: {name}')
        rows.extend(line.replace('(' + signal, '(' + name, 1) for line in matches)
    saif = out / 'front.saif'
    saif.write_text(header + '  (INSTANCE dut\n   (NET\n' + '\n'.join(rows) +
                    '\n   )\n   (INSTANCE cpu\n' + cpu + '\n   )\n   (INSTANCE adapter_i\n' +
                    adapter + '\n   )\n  )\n )\n)\n')
    return saif
