#!/usr/bin/env python3
"""
golden_model.py -- Bit-exact fixed-point golden reference for the
CNN Plant Health Accelerator (industrial rolled DUT contract).

Semantics modelled EXACTLY from the RTL:
  * Activations : signed 16-bit  Q7.8   (scale 256)
  * Weights     : signed 8-bit   Q0.7   (scale 128)
  * Accumulator : signed 32-bit with two's-complement wrap-around
                  (mod 2^32), matching reg signed [31:0] mac_acc
  * Post-MAC    : arithmetic shift right by 7  (floor division)
  * Bias add    : Q7.8 bias, then clamp16 to signed 16-bit
  * ReLU        : max(0, x) where the RTL applies it
  * FC2 output  : 32-bit, NO clamp (matches RTL score output)

Modulo-2^32 addition is associative, so vectorised (numpy int64)
accumulation followed by one wrap32() is bit-exact against the
sequential 32-bit RTL accumulator for ANY input.

Pipeline:
  Conv1(3->8, pad1, s1) -> ReLU+MaxPool2x2 -> Conv2(8->16, pad1, s1)
  -> ReLU+MaxPool2x2 -> FC1(4096->64, ReLU, clamp) -> FC2(64->2) -> argmax
"""
import numpy as np

import os
_HERE = os.path.dirname(os.path.abspath(__file__))
W_NP = os.path.normpath(os.path.join(_HERE, "..", "..", "sim", "weights", "numpy"))

IMAGENET_MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
IMAGENET_STD  = np.array([0.229, 0.224, 0.225], dtype=np.float32)

def wrap32(x):
    """Two's-complement wrap of an int64 sum into signed 32-bit."""
    x = np.asarray(x, dtype=np.int64) & 0xFFFFFFFF
    return x - ((1 << 32) * (x >= (1 << 31)).astype(np.int64))

def wrap32_scalar(x):
    x &= 0xFFFFFFFF
    return x - (1 << 32) if x >= (1 << 31) else x

def sext8(w):
    w = np.asarray(w, dtype=np.int64) & 0xFF
    return w - 256 * (w >= 128).astype(np.int64)

def sext16(a):
    a = np.asarray(a, dtype=np.int64) & 0xFFFF
    return a - 65536 * (a >= 32768).astype(np.int64)

def clamp16(v):
    return np.clip(v, -32768, 32767)

class GoldenCNN:
    def __init__(self, wdir=W_NP):
        self.conv1_w = sext8(np.load(f"{wdir}/conv1_weights.npy"))
        self.conv1_b = sext16(np.load(f"{wdir}/conv1_biases.npy"))
        self.conv2_w = sext8(np.load(f"{wdir}/conv2_weights.npy"))
        self.conv2_b = sext16(np.load(f"{wdir}/conv2_biases.npy"))
        self.fc1_w   = sext8(np.load(f"{wdir}/fc1_weights.npy"))
        self.fc1_b   = sext16(np.load(f"{wdir}/fc1_biases.npy"))
        self.fc2_w   = sext8(np.load(f"{wdir}/fc2_weights.npy"))
        self.fc2_b   = sext16(np.load(f"{wdir}/fc2_biases.npy"))

    def conv(self, x, w, b, IC, OC, IH, IW):
        """x: (IC, IH, IW) int64. pad=1 stride=1 kernel=3. Returns (OC,OH,OW)."""
        OH, OW = IH, IW
        xp = np.zeros((IC, IH + 2, IW + 2), dtype=np.int64)
        xp[:, 1:1 + IH, 1:1 + IW] = x
        acc = np.zeros((OC, OH, OW), dtype=np.int64)
        biases = np.asarray(b, dtype=np.int64).reshape(OC, 1, 1)
        for oc in range(OC):
            base = oc * IC * 9
            for ic in range(IC):
                for kh in range(3):
                    for kw in range(3):
                        wv = w[base + ic * 9 + kh * 3 + kw]
                        if wv == 0:
                            continue
                        acc[oc] += xp[ic, kh:kh + OH, kw:kw + OW] * wv
        out = (wrap32(acc) >> 7) + biases
        return clamp16(out)

    def pool(self, x):
        C, H, W = x.shape
        return x.reshape(C, H // 2, 2, W // 2, 2).max(axis=(2, 4))

    def fc(self, x, w, b, clamp_relu):
        n_out = w.shape[0] // x.size
        acc = w.reshape(n_out, x.size) @ x.astype(np.int64)
        out = (wrap32(acc) >> 7) + np.asarray(b[:n_out], dtype=np.int64)
        if clamp_relu:
            out = np.maximum(0, clamp16(out))
        return out

    def forward(self, pixels):
        """pixels: flat array of 12288 signed Q7.8 values (CHW)."""
        x = np.asarray(pixels, dtype=np.int64).reshape(3, 64, 64)
        env = {}
        x = self.conv(x, self.conv1_w, self.conv1_b, 3, 8, 64, 64)
        x = np.maximum(0, x)          # ReLU1 (fused with pool in RTL)
        x = self.pool(x)
        x = self.conv(x, self.conv2_w, self.conv2_b, 8, 16, 32, 32)
        x = np.maximum(0, x)          # ReLU2
        x = self.pool(x)
        flat = x.reshape(-1)
        env["fc1_in_max"] = int(np.abs(flat).max())
        # FC1 envelope: worst-case |accumulator| bound (4096 taps, |w|<=128)
        env["fc1_acc_bound"] = env["fc1_in_max"] * 128 * 4096
        x = self.fc(flat, self.fc1_w, self.fc1_b, clamp_relu=True)
        scores = self.fc(x, self.fc2_w, self.fc2_b, clamp_relu=False)
        s0, s1 = int(scores[0]), int(scores[1])
        cls = 0 if s0 >= s1 else 1
        env["fc2_margin"] = s0 - s1
        return {"score0": s0, "score1": s1, "class": cls, "margin": s0 - s1,
                "envelope": env}

if __name__ == "__main__":
    import argparse, json
    ap = argparse.ArgumentParser()
    ap.add_argument("--pixels", required=True)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    px = np.loadtxt(args.pixels, dtype=np.int64)
    assert px.size == 12288, f"expected 12288 pixels, got {px.size}"
    r = GoldenCNN().forward(px)
    if args.json:
        print(json.dumps(r))
    else:
        print(f"score0={r['score0']} score1={r['score1']} class={r['class']} "
              f"margin={r['margin']} fc1_acc_bound={r['envelope']['fc1_acc_bound']}")
