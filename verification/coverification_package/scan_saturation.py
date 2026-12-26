#!/usr/bin/env python3
"""
scan_saturation.py -- Coverage-directed test selection.

Scans ALL 40 test vectors through a vectorised Q7.8 model of the DUT
datapath and reports, per image:
  - max |pre-clamp| excursions in Conv1 / Conv2 / FC1 (saturation potential)
  - predicted class and score margin (argmax tie potential)

Finds images that would close the clamp-saturation coverage bins.
"""
import os
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SIM_DIR = os.path.normpath(os.path.join(HERE, "..", ".."))
NP_DIR = os.path.join(SIM_DIR, "weights", "numpy")
SIM_DATA = os.path.join(SIM_DIR, "test_data", "sim_data")
FRAC = 7  # weight fractional bits -> shift

w1 = np.load(os.path.join(NP_DIR, "conv1_weights.npy")).astype(np.int64).reshape(8, 3, 3, 3)
b1 = np.load(os.path.join(NP_DIR, "conv1_biases.npy")).astype(np.int64)
w2 = np.load(os.path.join(NP_DIR, "conv2_weights.npy")).astype(np.int64).reshape(16, 8, 3, 3)
b2 = np.load(os.path.join(NP_DIR, "conv2_biases.npy")).astype(np.int64)
wf1 = np.load(os.path.join(NP_DIR, "fc1_weights.npy")).astype(np.int64).reshape(64, 4096)
bf1 = np.load(os.path.join(NP_DIR, "fc1_biases.npy")).astype(np.int64)
wf2 = np.load(os.path.join(NP_DIR, "fc2_weights.npy")).astype(np.int64).reshape(2, 64)
bf2 = np.load(os.path.join(NP_DIR, "fc2_biases.npy")).astype(np.int64)

sext8 = lambda v: v.astype(np.int64)
# weights stored as unsigned bytes -> reinterpret signed
def s8(a): return (a.astype(np.int64) ^ 0x80) - 0x80 if a.dtype != np.int64 else a


def conv(x, w, b, H, W):
    """x: (IC,H,W) int64, w: (OC,IC,3,3) signed int64 -> pre-clamp int64 (OC,H,W)."""
    IC, OC = x.shape[0], w.shape[0]
    xp = np.zeros((IC, H + 2, W + 2), dtype=np.int64)
    xp[:, 1:H+1, 1:W+1] = x
    out = np.zeros((OC, H, W), dtype=np.int64)
    for oc in range(OC):
        acc = np.zeros((H, W), dtype=np.int64)
        for ic in range(IC):
            for kh in range(3):
                for kw in range(3):
                    acc += xp[ic, kh:kh+H, kw:kw+W] * w[oc, ic, kh, kw]
        out[oc] = ((acc >> FRAC) + b[oc])
    return out


def pool(x):
    C, H, W = x.shape
    return x.reshape(C, H//2, 2, W//2, 2).max(axis=(2, 4))


def relu(x):
    return np.maximum(x, 0)


def analyze(pixels):
    x = pixels.reshape(3, 64, 64).astype(np.int64)
    c1 = conv(x, s8(w1), b1, 64, 64)
    p1 = pool(relu(c1))
    c2 = conv(p1, s8(w2), b2, 32, 32)
    p2 = pool(relu(c2)).flatten()
    f1 = ((p2 @ wf1.T) >> FRAC) + bf1
    f1r = relu(f1)
    f2 = ((f1r @ wf2.T) >> FRAC) + bf2
    return {
        "conv1_min": int(c1.min()), "conv1_max": int(c1.max()),
        "conv2_min": int(c2.min()), "conv2_max": int(c2.max()),
        "fc1_min": int(f1.min()), "fc1_max": int(f1.max()),
        "fc2": (int(f2[0]), int(f2[1])),
    }


def main():
    files = sorted(f for f in os.listdir(SIM_DATA) if f.endswith(".txt"))
    sat_any = []
    margins = []
    for f in files:
        px = np.loadtxt(os.path.join(SIM_DATA, f), dtype=np.int64)
        r = analyze(px)
        sats = []
        if r["conv1_min"] < -32768 or r["conv1_max"] > 32767: sats.append("conv1")
        if r["conv2_min"] < -32768 or r["conv2_max"] > 32767: sats.append("conv2")
        if r["fc1_min"] < -32768 or r["fc1_max"] > 32767: sats.append("fc1")
        s0, s1 = r["fc2"]
        cls = 0 if s0 >= s1 else 1
        margin = abs(s0 - s1)
        margins.append((margin, f, cls))
        flag = ",".join(sats) if sats else "-"
        if sats:
            sat_any.append((f, flag, cls))
        print(f"{f:28s} conv1[{r['conv1_min']:7d},{r['conv1_max']:7d}] "
              f"conv2[{r['conv2_min']:7d},{r['conv2_max']:7d}] "
              f"fc1[{r['fc1_min']:8d},{r['fc1_max']:8d}] "
              f"cls={cls} margin={margin:6d} sat={flag}")
    print("\nImages saturating a clamp:", sat_any if sat_any else "NONE in dataset")
    margins.sort()
    print("Smallest argmax margins:", margins[:3])
    print("Largest argmax margins :", margins[-3:])


if __name__ == "__main__":
    main()
