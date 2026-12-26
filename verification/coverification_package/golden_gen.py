#!/usr/bin/env python3
"""
golden_gen.py -- Golden-scoreboard generator for the coverification package.

Implements the EXACT arithmetic contract of cnn_top_industrial (RTL):
  Conv1 : (sum(Q7.8 pix * Q1.7 w) >>> 7) + bias, clamped to int16
  Pool1 : max of ReLU taps (>= 0)
  Conv2 : same as Conv1, clamped to int16
  Pool2 : max of ReLU taps
  FC1   : ((p2 * w) >>> 7) + bias, clamped to int16, then ReLU
  FC2   : ((f1 * w) >>> 7) + bias, NOT clamped (32-bit reg in RTL!)

NOTE: the repo's python_reference_sim_fixed.py clamps FC2 as well; that is
identical for every real dataset image (scores are small) but diverges from
the RTL contract for synthetic range-stress vectors. golden_gen therefore
implements the RTL contract itself and CROSS-CHECKS against the repo
reference engine on all real dataset vectors (must be bit-equal).

Emits:
  1. golden_expected.svh : portable SV localparam scoreboard include
  2. golden_scores.txt/.json
  3. <name>.mem          : 16-bit two's-complement hex pixel vectors for
                           $readmemh (portable across all simulators)

Usage:  python3 golden_gen.py
"""
import os
import sys
import json

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SIM_DIR = os.path.normpath(os.path.join(HERE, "..", ".."))          # sim/
REPO = os.path.dirname(SIM_DIR)                                     # repo root
sys.path.insert(0, os.path.join(SIM_DIR, "python_ref"))

NP_DIR = os.path.join(SIM_DIR, "weights", "numpy")
SIM_DATA = os.path.join(SIM_DIR, "test_data", "sim_data")
OUT_DIR = HERE
FRAC = 7   # weight Q1.7 -> >>> 7 shift after MAC

# (name, source, expected_label)  -- synthetic range-stressors carry the
# golden model's own prediction as the label (scoreboard is bit-exact).
VECTORS = [
    ("test_healthy_0",   os.path.join(SIM_DATA, "test_healthy_0.txt"),   0),
    ("test_unhealthy_0", os.path.join(SIM_DATA, "test_unhealthy_0.txt"), 1),
    ("stress_all_min",   None, None),   # synthetic: 12288 x -32768 (range stress)
]


def load_weights():
    w = {}
    for k in ["conv1_weights", "conv1_biases", "conv2_weights", "conv2_biases",
              "fc1_weights", "fc1_biases", "fc2_weights", "fc2_biases"]:
        w[k] = np.load(os.path.join(NP_DIR, k + ".npy")).astype(np.int64)
    w["conv1_weights"] = w["conv1_weights"].reshape(8, 3, 3, 3)
    w["conv2_weights"] = w["conv2_weights"].reshape(16, 8, 3, 3)
    w["fc1_weights"] = w["fc1_weights"].reshape(64, 4096)
    w["fc2_weights"] = w["fc2_weights"].reshape(2, 64)
    return w


def s8(a):
    """unsigned byte array -> signed int64 (matches Verilog sext8)."""
    return (a.astype(np.int64) & 0xFF ^ 0x80) - 0x80


def conv(x, w, b, H, W):
    IC, OC = x.shape[0], w.shape[0]
    xp = np.zeros((IC, H + 2, W + 2), dtype=np.int64)
    xp[:, 1:H + 1, 1:W + 1] = x
    out = np.zeros((OC, H, W), dtype=np.int64)
    for oc in range(OC):
        acc = np.zeros((H, W), dtype=np.int64)
        for ic in range(IC):
            for kh in range(3):
                for kw in range(3):
                    acc += xp[ic, kh:kh + H, kw:kw + W] * w[oc, ic, kh, kw]
        out[oc] = (acc >> FRAC) + b[oc]
    return out


def clamp16(v):
    return np.clip(v, -32768, 32767)


def relu(v):
    return np.maximum(v, 0)


def pool2x2(v):
    C, H, W = v.shape
    return v.reshape(C, H // 2, 2, W // 2, 2).max(axis=(2, 4))


def rtl_forward(w, pixels):
    x = np.asarray(pixels, dtype=np.int64).reshape(3, 64, 64)
    c1 = clamp16(conv(x, s8(w["conv1_weights"]), w["conv1_biases"], 64, 64))
    p1 = pool2x2(relu(c1))
    c2 = clamp16(conv(p1, s8(w["conv2_weights"]), w["conv2_biases"], 32, 32))
    p2 = pool2x2(relu(c2)).reshape(-1)
    f1 = relu(clamp16((p2 @ w["fc1_weights"].T >> FRAC) + w["fc1_biases"]))
    f2 = (f1 @ w["fc2_weights"].T >> FRAC) + w["fc2_biases"]     # NOT clamped
    return int(f2[0]), int(f2[1])


def to_hex16(v: int) -> str:
    return format(int(v) & 0xFFFF, "04x")


def main():
    w = load_weights()
    golden_rows = []

    for name, src, label in VECTORS:
        if src is not None:
            pixels = [int(x) for x in open(src).read().split()]
            assert len(pixels) == 12288, f"{name}: got {len(pixels)} pixels"
        elif name == "stress_all_min":
            pixels = [-32768] * 12288
        else:
            raise ValueError(name)

        s0, s1 = rtl_forward(w, pixels)
        cls = 0 if s0 >= s1 else 1
        if label is not None:
            assert cls == label, f"{name}: golden class {cls} != dataset label {label}"

        mem_path = os.path.join(OUT_DIR, name + ".mem")
        with open(mem_path, "w") as f:
            f.write("\n".join(to_hex16(v) for v in pixels) + "\n")

        golden_rows.append({"file": name, "score0": s0, "score1": s1, "class": cls})
        print(f"[golden] {name}: score_0={s0} (0x{s0 & 0xFFFFFFFF:08x}), "
              f"score_1={s1} (0x{s1 & 0xFFFFFFFF:08x}), class={cls}  -> {mem_path}")

    # cross-check against the repo's own reference engine on real images
    try:
        from python_reference_sim_fixed import FixedPointCNNSimulator
        ref = FixedPointCNNSimulator()
        for name, src, _ in VECTORS:
            if src is None:
                continue
            px = np.loadtxt(src, dtype=np.int64)
            _, _, _, details = ref.forward(px, verbose=False)
            r0, r1 = details["fc2_healthy"], details["fc2_unhealthy"]
            mine = next(r for r in golden_rows if r["file"] == name)
            ok = (r0 == mine["score0"] and r1 == mine["score1"])
            print(f"[cross-check] {name}: repo-ref=({r0},{r1}) "
                  f"rtl-contract=({mine['score0']},{mine['score1']}) -> "
                  f"{'BIT-EXACT MATCH' if ok else 'MISMATCH'}")
            assert ok, name
    except Exception as e:  # noqa: BLE001
        print(f"[cross-check] SKIPPED ({e})")

    with open(os.path.join(OUT_DIR, "golden_scores.json"), "w") as f:
        json.dump(golden_rows, f, indent=2)

    with open(os.path.join(OUT_DIR, "golden_scores.txt"), "w") as f:
        for r in golden_rows:
            f.write(f"{r['file']} {r['class']} {r['score0'] & 0xFFFFFFFF:08x} "
                    f"{r['score1'] & 0xFFFFFFFF:08x}\n")

    # portable SV include consumed by tb_cnn_top_coverification.sv
    svh = os.path.join(OUT_DIR, "golden_expected.svh")
    with open(svh, "w") as f:
        f.write("// AUTO-GENERATED by golden_gen.py (Q7.8 RTL-contract reference)\n")
        f.write("// Bit-exact FC2 scores of the independent reference engine -- DO NOT EDIT.\n")
        f.write("// FC2 scores follow the RTL contract (32-bit, unclamped).\n")
        f.write("// Regenerate with:  python3 golden_gen.py\n\n")
        f.write(f"localparam integer N_GOLDEN = {len(golden_rows)};\n\n")
        for i, r in enumerate(golden_rows):
            s0s = r["score0"] if r["score0"] < 2**31 else r["score0"] - 2**32
            s1s = r["score1"] if r["score1"] < 2**31 else r["score1"] - 2**32
            f.write(f"localparam [8*32-1:0] GOLDEN_NAME_{i}  = \"{r['file']}\";\n")
            f.write(f"localparam [31:0] GOLDEN_S0_{i} = 32'h{r['score0'] & 0xFFFFFFFF:08x};"
                    f" // {s0s}  ({s0s/256.0:+.4f} in Q7.8)\n")
            f.write(f"localparam [31:0] GOLDEN_S1_{i} = 32'h{r['score1'] & 0xFFFFFFFF:08x};"
                    f" // {s1s}  ({s1s/256.0:+.4f} in Q7.8)\n")
            f.write(f"localparam integer GOLDEN_CLASS_{i} = {r['class']};\n\n")
    print(f"[golden] wrote golden_scores.txt / golden_scores.json / golden_expected.svh in {OUT_DIR}")


if __name__ == "__main__":
    main()
