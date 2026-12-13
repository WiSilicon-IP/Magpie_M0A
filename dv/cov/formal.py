# SPDX-License-Identifier: Apache-2.0
"""Configuration-specific SAT evidence. Never modifies coverage or waiver files."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile


def bits(name, hi, lo=0, value=0):
    assert 0 <= value < 2 ** (hi - lo + 1)
    return {f"{name}[{i}]": (value >> (i - lo)) & 1 for i in range(lo, hi + 1)}


def reset_invariant(targets):
    # Synchronous reset establishes the invariant at sample 2. For induction
    # constrain only the current invariant, leaving all other state arbitrary.
    assume = " ".join(f"-set-at 1 {k} {v}" for k, v in targets.items())
    return [("base", "-seq 2 -prove-skip 1 -set-at 1 rst 1", targets),
            ("step", "-seq 2 -prove-skip 1 " + assume, targets)]


def debug_jobs():
    dm = "soc/rtl/dm.v"
    dtm = dm + " soc/rtl/dtm.v"
    direct = bits("dmi_resp_op", 1) | bits("dmstatus_read", 15, 14)
    direct.update(bits("sbcs_read", 9, 3) | bits("sbcs_read", 11, 11))
    state = bits("sbtxn_size_r", 2, 2) | bits("ac_state_r", 1, 1)
    state.update(bits("abstractcs_cmderr_r", 0) | bits("abstractcs_read", 8, 8))
    status = bits("dmistat_r", 1) | bits("dtmcs_view", 11, 10)
    for auth in (0, 1):
        yield f"dm{auth}", "dm", dm, dict(AUTH=auth), [
            ("any", "-seq 1", direct), *reset_invariant(state)]
        yield f"dtm{auth}", "dtm", dtm, dict(AUTH=auth), [
            ("any", "-seq 1", bits("dmi_resp_op", 1)), *reset_invariant(status)]
    yield "debug_wrapper", "rv_debug_dtm", dtm + " soc/rtl/rv_debug_dtm.v", {}, [
        ("any", "-seq 1", {"authdata_we_unused": 0})]


# Project bridge properties onto their connected SoC outputs only.
# Each tuple identifies the bridge port and the wire at magpie_m0_top.
ROUTES = {"clint": ("reg_addr", "clint_addr"), "plic": ("reg_addr", "plic_addr"),
          "apb3": ("paddr", "paddr"), "apb4": ("paddr", "paddr")}


def peripheral_jobs():
    yield "lite", "axil2axi4", "rtl/axil2axi4.v", dict(ID_WIDTH=1, ID=0), [
        ("any", "-seq 1", bits("m_axi_awid", 0) | bits("m_axi_arid", 0) |
         {"m_axi_awlock": 0, "m_axi_arlock": 0, "m_axi_wlast": 1})]
    bus = "ip/periph/apb_i2c/rtl/*.v"
    pins = {"scl_o": 0, "sda_o": 0}
    yield "i2c", "apb_i2c", bus, {}, [("any", "-seq 1", pins | {"pready": 1})]
    yield "i2c_core", "apb_i2c_core", bus, {}, [("any", "-seq 1", pins)]
    # Address registers start at zero. A valid SoC route only admits a
    # matching prefix. FIXED and INCR preserve the prefix and word alignment.
    for name, low, prefix in [("clint", 16, 0x0200), ("plic", 26, 3),
                              ("apb3", 16, 0x1000), ("apb4", 16, 0x1000)]:
        port, _ = ROUTES[name]
        apb = name.startswith("apb")
        top = "axi2apb" if apb else "axi4_to_reg"
        source = "ip/bus/axi2apb/rtl/axi2apb.v" if apb else "soc/rtl/axi4_to_reg.v"
        params = dict(IDW=3, NSLV=int(name[-1])) if apb else dict(IDW=3, READ_LATENCY=0)
        zeros = {k: v for k, v in bits(port, 31, low, prefix).items() if not v}
        if not apb:
            zeros.update(bits(port, 1))
        assume = " ".join(f"-set-at 1 {k} 0" for k in zeros)
        for channel in ("s_axi_awaddr", "s_axi_araddr"):
            assume += f" -set-at 1 {channel}[31:{low}] {prefix}"
            if not apb:
                assume += f" -set-at 1 {channel}[1:0] 0"
        yield name, top, source, params, [
            ("base", "-seq 1 -set rst_n 0", zeros),
            ("step", "-seq 2 -prove-skip 1 " + assume, zeros)]


def jobs():
    yield from peripheral_jobs()
    yield from debug_jobs()
    bus = "ip/bus/axi_xbar/rtl/*.v"
    xbar = {}
    for i in range(3):
        prefix = f"g_mst[{i}]."
        xbar.update(bits(prefix + "conn", 4, 0, 31))
        xbar.update(bits(prefix + "g_par.dec_rchk", 3, 0, 15))
        xbar.update(bits(prefix + "g_par.dec_bchk", 1, 1, 1))
    yield "crossbar", "axi_xbar", bus, dict(NM=3, NS=5, IDW=1, MAXO=1, PARITY=2,
                                           CONN=32767), [("any", "-seq 1", xbar)]

    # A legal single-beat byte read distinguishes address capture from APB alignment.
    read = ("-seq 3 -prove-skip 2 -set-at 1 rst_n 0 -set-at 2 rst_n 1 -set-at 3 rst_n 1 "
            "-set s_axi_awvalid 0 -set-at 1 s_axi_arvalid 0 -set-at 2 s_axi_arvalid 1 "
            "-set-at 2 s_axi_arready 1 -set-at 3 s_axi_arvalid 0 -set s_axi_arlen 0 -set s_axi_arburst 1 "
            "-set s_axi_araddr 268435459 -set s_axi_arsize 0 -set pclken 1 "
            "-show rst_n -show s_axi_arvalid -show s_axi_arready -show s_axi_araddr "
            "-show s_axi_arsize -show addr_q -show paddr")
    bridge = "ip/bus/axi2apb/rtl/axi2apb.v ip/bus/axi_xbar/rtl/axi_par_lib.v"
    yield "bridge", "axi2apb", bridge, dict(PARITY=2, APB_PARITY=1), [
        ("any", "-seq 1", bits("paddr", 1) | bits("incr", 11, 8)),
        ("control0", read, bits("addr_q", 0)), ("control1", read, bits("addr_q", 1, 1))]

    for sync in (0, 1):
        cache = bits("arlen", 7, 3) | bits("g_cache.inv_addr", 31, 16, 32768)
        cache.update(bits("g_cache.inv_addr", 1))
        for prefix in ("g_cache.", "g_cache.inv_"):
            cache.update(bits(prefix + "first", 4, 4))
            cache.update(bits(prefix + "second", 4, 4, 1))
        yield f"cache{sync}", "m0_axi_ifetch", "soc/rtl/m0_axi_ifetch.v", dict(
            ENABLE=1, LINES=32, WAYS=2, SYNC_RAM=sync, LINE_BYTES=32,
            WRAP=1, CACHE_REGION2=1, LINE_INVAL=1), [("any", "-seq 1", cache)]

    for mode, entries in [(0, 128), (2, 256)]:
        fetch = {"unused_inputs": 0, "g_compressed.unused_c_illegal": 0}
        for name in ("i_araddr", "seq_addr", "fetch_addr", "tgt_addr"):
            fetch.update(bits(name, 1))
        if mode == 0:
            for signal in ("rfold", "wfold"):
                fetch.update(bits("g_ibuf.g_direct." + signal, 15, 12))
        parcel = bits("g_compressed.cbuf_addr_q", 0)
        yield f"ifu{mode}", "rv32_ifu", "rtl/*.v", dict(
            C_EXT=1, ROM_FAST=1, FETCH_EARLY=2, IBUF=1, IBUF_COMPACT=1,
            IBUF_MODE=mode, IBUF_ENTRIES=entries, IBUF_SUPPRESS=1), [
                ("any", "-seq 1", fetch),
                ("base", "-seq 1 -set rst_n 0", parcel),
                ("step", "-seq 2 -prove-skip 1 -set-at 1 g_compressed.cbuf_addr_q[0] 0", parcel)]

    direct = {"unused_err_cnt": 0}
    for prefix in ("", "s_"):
        for port in ("i_ar", "d_ar", "d_aw"):
            direct.update(bits(prefix + port + "addr", 1))
            direct.update(bits(prefix + port + "prot", 2, 0, 5 if port == "i_ar" else 1))
        direct.update(bits("s_halt_cause" if prefix else "halt_cause_o", 2))
    for vector in ("m_out", "s_out"):
        for offset, value in [(152, 5), (115, 1), (78, 1)]:
            direct.update(bits(vector, offset + 4, offset, value))
        direct.update(bits(vector, 2))
    delayed = {k.replace("m_out", "m_dly"): 0 for k, v in direct.items()
               if k.startswith("m_out") and not v}
    yield "lockstep", "rv32i_dcls", "rtl/*.v", dict(
        C_EXT=1, MISALIGN=1, ZICSR=1, M_EXT=1, DEBUG_STD=1, RNMI=1,
        LSU_EARLY=1, FETCH_EARLY=2, DELAY=2), [
            ("any", "-seq 1", direct),
            ("reset", "-seq 2 -set-at 1 rst_n 0", delayed),
            ("window", "-seq 3 -prove-skip 2", delayed)]


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def run(out, name, top, files, params, checks):
    source = next(str(p) for pattern in files.split() for p in Path().glob(pattern)
                  if p.name == top + ".v")
    options = " ".join(f"-set {k} {v}" for k, v in params.items())
    commands = [f"read_verilog -sv -Irtl {files}"]
    if options:
        commands.append(f"chparam {options} {top}")
    commands += [f"hierarchy -check -top {top}", "proc", "flatten", "opt -fast",
                 "memory_map", "async2sync", "opt_clean", "check -assert"]
    for label, args, targets in checks:
        terms = " ".join(f"-prove {k} {v}" for k, v in targets.items())
        commands.append(f"sat -timeout 30 {args} {terms} -dump_vcd {out}/{name}-{label}.vcd")
    script = out / (name + ".ys")
    script.write_text("\n".join(commands) + "\n")
    log = script.with_suffix(".log")
    with log.open("w") as f:
        rc = subprocess.run(["yosys", "-s", script], stdout=f, stderr=subprocess.STDOUT).returncode
    results = re.findall(r"^SAT proof finished - (no model found: SUCCESS!|model found: FAIL!)$",
                         log.read_text(), re.M)
    valid = rc == 0 and len(results) == len(checks)
    records = []
    for i, (label, args, targets) in enumerate(checks):
        status = ("proved" if results[i].startswith("no ") else "counterexample") if valid else "unknown"
        control = label.startswith("control")
        ok = (status == "counterexample" and (out / f"{name}-{label}.vcd").is_file()
              if control else status == "proved")
        records.append(dict(label=label, constraints=args, targets=targets, status=status, ok=ok))
        print(name, label, status, flush=True)
    return dict(source=source, params=params, checks=records, script_sha256=digest(script),
                log_sha256=digest(log), ok=all(r["ok"] for r in records))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--remaining", type=Path)
    args = parser.parse_args()
    root = Path("build/formal")
    root.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(dir=root, prefix="run-")).resolve().relative_to(Path.cwd())
    print(out, flush=True)
    cases = list(jobs())
    inputs = {str(p): digest(p) for _, _, files, _, _ in cases
              for pattern in files.split() + ["rtl/*.vh"] for p in Path().glob(pattern)}
    result = dict(yosys=subprocess.check_output(["yosys", "-V"], text=True).strip(),
                  inputs=inputs, driver=digest(__file__), jobs={})
    for case in cases:
        result["jobs"][case[0]] = run(out, *case)
    success = all(job["ok"] for job in result["jobs"].values())
    if success and args.remaining:
        result["remaining_sha256"] = digest(args.remaining)
        index = {}
        controls = set()
        conditional = set()
        for name, job in result["jobs"].items():
            for check in job["checks"]:
                for bit, value in check["targets"].items():
                    key = (job["source"], bit)
                    if name in ROUTES:
                        port, wire = ROUTES[name]
                        key = ("soc/rtl/magpie_m0_top.v", bit.replace(port, wire))
                        conditional.add(key)
                    if check["status"] == "counterexample":
                        controls.add(key)
                    index.setdefault(key, []).append(
                        f'{name}/{check["label"]} {check["status"]} {bit}={value}')
        counts = {}
        with args.remaining.open() as src, (out / "review.csv").open("w", newline="") as dst:
            rows = csv.DictReader(src)
            writer = csv.DictWriter(dst, rows.fieldnames + ["review", "sat"])
            writer.writeheader()
            for row in rows:
                if row["status"] != "unresolved":
                    continue
                key = row["file"], row["point"].split(":")[0]
                evidence = index.get(key, [])
                tag = "unreviewed"
                if evidence:
                    tag = "test_candidate" if key in controls else "scoped_constant"
                if key in conditional:
                    tag = "conditional_route"
                counts[tag] = counts.get(tag, 0) + 1
                writer.writerow(dict(row, review=tag, sat=" | ".join(evidence)))
        result["directions"] = counts
        print(counts)
    (out / "summary.json").write_text(json.dumps(result, indent=2) + "\n")
    if not success:
        raise SystemExit(f"Unexpected SAT outcome, see {out}/*.log")


if __name__ == "__main__":
    main()
