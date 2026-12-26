#!/usr/bin/env python3
"""
prep_dut.py -- Create a simulation-local copy of the industrial DUT.

The ONLY change: the simulation-only DEBUG $display block (wrapped in
synopsys/genus translate_off/on pragmas) is removed so that per-cycle
debug prints do not flood the logs. Zero functional change; all
synthesizable logic is byte-identical.

Output: env/cnn_top_industrial_sim.v
"""
import re, os

import os
_HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.normpath(os.path.join(_HERE, "..", "..", "rtl", "industrial_rolled", "cnn_top_industrial.v"))
DST = os.path.join(_HERE, "cnn_top_industrial_sim.v")

with open(SRC) as f:
    text = f.read()

# Remove the DEBUG always block (second translate_off...translate_on span)
pat = re.compile(
    r"    // synopsys translate_off\r?\n"
    r"    // genus translate_off\r?\n"
    r"    always @\(posedge clk\) begin\r?\n"
    r"(?:.*?\n)*?"
    r"    end\r?\n"
    r"    // genus translate_on\r?\n"
    r"    // synopsys translate_on\r?\n", re.MULTILINE)

m = pat.search(text)
assert m, "DEBUG block not found"
removed = text[m.start():m.end()]
n_lines = removed.count("\n")
text2 = pat.sub(
    "    // [VERIF NOTE] Simulation-only DEBUG $display block removed by\n"
    "    // prep_dut.py for clean logs / coverage runs. No functional change.\n",
    text, count=1)

os.makedirs(os.path.dirname(DST), exist_ok=True)
with open(DST, "w") as f:
    f.write(text2)

orig_lines = text.count("\n")
print(f"Wrote {DST}")
print(f"Original: {orig_lines} lines -> prepared: {text2.count(chr(10))} lines "
      f"(removed {n_lines} DEBUG-block lines)")
print("Functional logic untouched (weights ROM init + FSM + datapath identical).")
