#!/usr/bin/env python3
"""
prep_env.py -- Package stimulus + golden data into $readmemh .mem files
for the portable verification environment (works identically in
Icarus Verilog and Verilator; no runtime file parsing needed).

Outputs (env/):
  pixels_all.mem  : 31 tests x 12288 signed-16bit hex values (two's complement)
  testlist.mem    : word0 = NTESTS, then 3 words per test:
                    W0 = golden score0, W1 = golden score1,
                    W2 = {class[7:0], mode[11:8], category[15:12]}
Modes: 0 NORMAL, 1 RESET_MID(CONV1), 2 RESET_MID_FC1, 3 BUSY_START, 4 B2B
"""
import json, os

import os
_HERE = os.path.dirname(os.path.abspath(__file__))
STIMS = os.path.normpath(os.path.join(_HERE, "..", "test_inputs_and_golden", "stims"))
GOLD  = os.path.normpath(os.path.join(_HERE, "..", "test_inputs_and_golden", "golden_vectors.json"))
ENV   = _HERE

MODE = {"R_test_healthy_0": 0, "R_test_unhealthy_0": 0,
        "R_test_healthy_2": 0, "R_test_unhealthy_11": 0,
        "R_test_healthy_3": 4, "R_test_unhealthy_10": 3,
        "C_all_zero": 1, "C_lsb_pos": 2}
DEFAULT_MODE = 0

def to16(v):
    v &= 0xFFFF
    return v

def to32(v):
    v &= 0xFFFFFFFF
    return v

def main():
    manifest = json.load(open(f"{STIMS}/manifest.json"))
    golden = {g["name"]: g for g in json.load(open(GOLD))}

    tests = manifest["tests"]
    n = len(tests)

    # pixels_all.mem
    px_lines = []
    for t in tests:
        with open(f"{STIMS}/{t['file']}") as f:
            for line in f:
                v = int(line.strip())
                assert -32768 <= v <= 32767
                px_lines.append(f"{to16(v):04x}")
    with open(f"{ENV}/pixels_all.mem", "w") as f:
        f.write("\n".join(px_lines) + "\n")

    # testlist.mem
    tl = [f"{n:08x}"]
    for i, t in enumerate(tests):
        g = golden[t["name"]]
        mode = MODE.get(t["name"], DEFAULT_MODE)
        category = {"REAL_IMAGE": 0, "CORNER": 1, "CONSTRAINED_RANDOM": 2}[t["category"]]
        cfg = (mode << 8) | ((g["class"] & 0xFF) << 0) | (category << 12)
        tl.append(f"{to32(g['score0']):08x}")
        tl.append(f"{to32(g['score1']):08x}")
        tl.append(f"{cfg:08x}")
    with open(f"{ENV}/testlist.mem", "w") as f:
        f.write("\n".join(tl) + "\n")

    # human-readable key for the report parsers
    key = {"ntests": n, "tests": []}
    for i, t in enumerate(tests):
        g = golden[t["name"]]
        key["tests"].append({
            "idx": i + 1, "name": t["name"], "category": t["category"],
            "description": t["description"],
            "mode": MODE.get(t["name"], DEFAULT_MODE),
            "score0": g["score0"], "score1": g["score1"], "class": g["class"],
            "margin": g["margin"], "fc1_acc_bound": g["fc1_acc_bound"],
            "overflow_risk": g["overflow_risk"]})
    with open(f"{ENV}/test_key.json", "w") as f:
        json.dump(key, f, indent=2)

    # ---- Icarus subset (bit-exact confirmation on a reduced run) ----
    SUBSET = ["R_test_healthy_0", "R_test_unhealthy_0", "C_all_zero",
              "C_sat_pos", "C_hot_corner", "N_rand_uniform",
              "N_noisy_healthy"]
    sub_tests = [t for t in tests if t["name"] in SUBSET]
    px_lines_sub = []
    for t in sub_tests:
        with open(f"{STIMS}/{t['file']}") as f:
            for line in f:
                px_lines_sub.append(f"{to16(int(line.strip())):04x}")
    with open(f"{ENV}/pixels_icarus.mem", "w") as f:
        f.write("\n".join(px_lines_sub) + "\n")
    tl_sub = [f"{len(sub_tests):08x}"]
    for t in sub_tests:
        g = golden[t["name"]]
        mode = MODE.get(t["name"], DEFAULT_MODE)
        category = {"REAL_IMAGE": 0, "CORNER": 1, "CONSTRAINED_RANDOM": 2}[t["category"]]
        cfg = (mode << 8) | ((g["class"] & 0xFF) << 0) | (category << 12)
        tl_sub.append(f"{to32(g['score0']):08x}")
        tl_sub.append(f"{to32(g['score1']):08x}")
        tl_sub.append(f"{cfg:08x}")
    with open(f"{ENV}/testlist_icarus.mem", "w") as f:
        f.write("\n".join(tl_sub) + "\n")

    key_sub = {"ntests": len(sub_tests), "tests": []}
    for i, t in enumerate(sub_tests):
        g = golden[t["name"]]
        key_sub["tests"].append({
            "idx": i + 1, "name": t["name"], "category": t["category"],
            "description": t["description"],
            "mode": MODE.get(t["name"], DEFAULT_MODE),
            "score0": g["score0"], "score1": g["score1"], "class": g["class"],
            "margin": g["margin"], "fc1_acc_bound": g["fc1_acc_bound"],
            "overflow_risk": g["overflow_risk"]})
    with open(f"{ENV}/test_key_icarus.json", "w") as f:
        json.dump(key_sub, f, indent=2)

    print(f"pixels_all.mem : {len(px_lines)} values ({n} x 12288)")
    print(f"pixels_icarus.mem : {len(px_lines_sub)} values ({len(sub_tests)} tests)")
    print(f"testlist.mem   : {n} tests")
    for t in key["tests"]:
        if t["mode"] != 0:
            print(f"  test {t['idx']:2d} {t['name']:22s} mode={t['mode']}")

if __name__ == "__main__":
    main()
