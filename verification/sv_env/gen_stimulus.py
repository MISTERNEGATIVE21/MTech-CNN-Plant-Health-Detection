#!/usr/bin/env python3
"""
gen_stimulus.py -- Test stimulus generator for the CNN Plant Health
Accelerator verification environment.

Generates directed, corner-case and constrained-random 64x64x3 Q7.8
pixel files (CHW, one signed decimal value per line, 12288 lines),
plus a manifest describing each test's stimulus class and the
functional-coverage intent it targets.

Categories:
  R*  Real leaf images from the repo dataset (Healthy / Unhealthy)
  C*  Synthetic corner patterns (zero, saturation, LSB, checkerboard,
      gradient, single-hot pixel for padding paths, alternating sign)
  N*  Constrained-random images (seeded, multi-distribution)
"""
import numpy as np
import os, json

import os
HERE = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(HERE, "..", "test_inputs_and_golden", "stims")
REPO_SIM = os.path.join(REPO_ROOT, "sim", "test_data", "sim_data")
IMG = 64
TOT = 3 * IMG * IMG

def save(name, pixels, category, description, targets):
    px = np.asarray(pixels, dtype=np.int64).reshape(-1)
    assert px.size == TOT, name
    px = np.clip(px, -32768, 32767)
    np.savetxt(f"{OUT}/{name}.txt", px, fmt="%d")
    return {"name": name, "file": f"{name}.txt", "category": category,
            "description": description, "targets": targets,
            "min": int(px.min()), "max": int(px.max()),
            "mean": float(px.mean())}

def pattern(fn):
    return fn().reshape(-1)

def p_zero():
    return np.zeros((3, IMG, IMG), dtype=np.int64)

def p_sat_pos():
    return np.full((3, IMG, IMG), 32767, dtype=np.int64)

def p_sat_neg():
    return np.full((3, IMG, IMG), -32768, dtype=np.int64)

def p_lsb_pos():
    return np.ones((3, IMG, IMG), dtype=np.int64)

def p_lsb_neg():
    return -np.ones((3, IMG, IMG), dtype=np.int64)

def p_checkerboard():
    yy, xx = np.mgrid[0:IMG, 0:IMG]
    cb = np.where(((yy // 2 + xx // 2) % 2) == 0, 1024, -1024).astype(np.int64)
    return np.stack([cb] * 3)

def p_gradient():
    g = np.linspace(-4096, 4096, IMG, dtype=np.int64)
    gg = np.tile(g, (IMG, 1))
    return np.stack([gg, gg.T, np.roll(gg, 8, axis=0)])

def p_hot_center():
    x = np.zeros((3, IMG, IMG), dtype=np.int64)
    x[:, 32, 32] = 32767
    return x

def p_hot_corner():
    x = np.zeros((3, IMG, IMG), dtype=np.int64)
    x[:, 0, 0] = -32768       # tests pad path on both borders (row 0, col 0)
    x[:, 63, 63] = 32767      # and bottom-right border
    return x

def p_alternating():
    x = np.zeros((3, IMG, IMG), dtype=np.int64)
    x[0::2, ::2] = 4096
    x[0::2, 1::2] = -4096
    x[1::2, ::2] = -4096
    x[1::2, 1::2] = 4096
    return x

def p_half_sat():
    x = np.zeros((3, IMG, IMG), dtype=np.int64)
    x[:, :, :32] = 32767
    x[:, :, 32:] = -32768
    return x

def p_q_one():
    return np.full((3, IMG, IMG), 256, dtype=np.int64)   # exactly 1.0 in Q7.8

def p_q_negone():
    return np.full((3, IMG, IMG), -256, dtype=np.int64)

def _zero_blk256():
    x = np.zeros((3, IMG, IMG), dtype=np.int64)
    x[:, 28:36, 28:36] = 256
    return x

def rand_image(rng, lo, hi, dtype="uniform"):
    if dtype == "uniform":
        return rng.integers(lo, hi + 1, size=(3, IMG, IMG))
    if dtype == "normal":
        a = rng.normal(0, 300, size=(3, IMG, IMG)).astype(np.int64)
        return np.clip(a, lo, hi)
    if dtype == "binary":
        return rng.integers(0, 2, size=(3, IMG, IMG)) * hi
    if dtype == "extreme_tails":
        a = rng.integers(lo, hi + 1, size=(3, IMG, IMG))
        mask = rng.random((3, IMG, IMG)) < 0.05
        a[mask] = rng.choice([lo, hi], size=mask.sum())
        return a
    raise ValueError(dtype)

def main():
    os.makedirs(OUT, exist_ok=True)
    tests = []

    # ---- Real dataset images (directed, bit-exact anchors) ----
    for f, cls in [("test_healthy_0", "Healthy"), ("test_unhealthy_0", "Unhealthy"),
                   ("test_healthy_2", "Healthy"), ("test_healthy_3", "Healthy"),
                   ("test_unhealthy_10", "Unhealthy"), ("test_unhealthy_11", "Unhealthy")]:
        px = np.loadtxt(f"{REPO_SIM}/{f}.txt", dtype=np.int64)
        tests.append(save(f"R_{f}", px, "REAL_IMAGE",
                          f"Real leaf image ({cls}) from repo dataset",
                          ["cg_stimulus:realistic", "cg_input:realistic_range",
                           "cg_result:class"]))

    # ---- Corner patterns ----
    tests.append(save("C_all_zero", pattern(p_zero), "CORNER",
                      "All-zero image (bias-only path, zero MAC products)",
                      ["cg_input:zero", "cg_stimulus:corner", "cg_result:tie_margin",
                       "cg_datapath:relu_zero"]))
    tests.append(save("C_sat_pos", pattern(p_sat_pos), "CORNER",
                      "All +32767 saturation (positive full scale)",
                      ["cg_input:sat_pos", "cg_datapath:clamp_hi", "cg_datapath:fc1_overflow_risk"]))
    tests.append(save("C_sat_neg", pattern(p_sat_neg), "CORNER",
                      "All -32768 saturation (negative full scale)",
                      ["cg_input:sat_neg", "cg_datapath:clamp_lo", "cg_datapath:fc1_overflow_risk"]))
    tests.append(save("C_lsb_pos", pattern(p_lsb_pos), "CORNER",
                      "All +1 (LSB positive sensitivity)",
                      ["cg_input:tiny_pos"]))
    tests.append(save("C_lsb_neg", pattern(p_lsb_neg), "CORNER",
                      "All -1 (LSB negative sensitivity)",
                      ["cg_input:tiny_neg"]))
    tests.append(save("C_checkerboard", pattern(p_checkerboard), "CORNER",
                      "Checkerboard +-1024 (high-frequency spatial energy)",
                      ["cg_input:mid_pos_neg", "cg_stimulus:pattern"]))
    tests.append(save("C_gradient", pattern(p_gradient), "CORNER",
                      "Horizontal/vertical gradient -4096..+4096",
                      ["cg_input:mid_pos_neg", "cg_stimulus:pattern"]))
    tests.append(save("C_hot_center", pattern(p_hot_center), "CORNER",
                      "Single hot pixel at center (+32767)",
                      ["cg_input:isolated_hot", "cg_datapath:conv_center"]))
    tests.append(save("C_hot_corner", pattern(p_hot_corner), "CORNER",
                      "Hot pixels at (0,0)=-32768 and (63,63)=+32767 (zero-padding path)",
                      ["cg_input:isolated_hot", "cg_datapath:padding_path"]))
    tests.append(save("C_alternating", pattern(p_alternating), "CORNER",
                      "Alternating +-4096 blocks",
                      ["cg_input:mid_pos_neg", "cg_stimulus:pattern"]))
    tests.append(save("C_half_sat", pattern(p_half_sat), "CORNER",
                      "Left half +32767 / right half -32768",
                      ["cg_input:sat_pos", "cg_input:sat_neg", "cg_datapath:clamp_hi",
                       "cg_datapath:clamp_lo"]))
    tests.append(save("C_q_one", pattern(p_q_one), "CORNER",
                      "Uniform +1.0 (Q7.8 exact 256)",
                      ["cg_input:mid_pos"]))
    tests.append(save("C_q_negone", pattern(p_q_negone), "CORNER",
                      "Uniform -1.0 (Q7.8 exact -256)",
                      ["cg_input:mid_neg"]))
    tests.append(save("C_zero_blk256", None or _zero_blk256(),
                      "CORNER", "All-zero with 8x8 +256 center block (pp score signs)",
                      ["cg_input:zero", "cg_datapath:conv_center", "cg_result:sign_pp_corner"]))

    # ---- Constrained-random images (seeded for reproducibility) ----
    rng = np.random.default_rng(20260412)
    specs = [("N_rand_uniform", -542, 469, "uniform",
              "Constrained-random, realistic leaf range [-542,469] (uniform)"),
             ("N_rand_normal", -1024, 1024, "normal",
              "Constrained-random, Gaussian sigma=300 clipped [-1024,1024]"),
             ("N_rand_binary", 0, 32767, "binary",
              "Constrained-random, binary 0/+32767 dither"),
             ("N_rand_tails", -32768, 32767, "extreme_tails",
              "Constrained-random full range with 5% saturation tails"),
             ("N_rand_uniform2", -2048, 2048, "uniform",
              "Constrained-random widened range [-2048,2048] (uniform)"),
             ("N_rand_pos", 0, 16384, "uniform",
              "Constrained-random positive-only [0,16384]")]
    for name, lo, hi, dt, desc in specs:
        tests.append(save(name, rand_image(rng, lo, hi, dt), "CONSTRAINED_RANDOM",
                          desc, ["cg_stimulus:random", "cg_input:random_mix"]))

    # ---- Random tests engineered for result-space coverage ----
    # Healthy images + small noise -> predicted class 0 with various
    # score-sign combinations (pp / pn), plus a negative-offset random
    # for the (neg,neg) sign pair under the CONSTRAINED_RANDOM category.
    h0 = np.loadtxt(f"{REPO_SIM}/test_healthy_0.txt", dtype=np.int64).reshape(3, IMG, IMG)
    h3 = np.loadtxt(f"{REPO_SIM}/test_healthy_3.txt", dtype=np.int64).reshape(3, IMG, IMG)
    tests.append(save("N_noisy_healthy", h0 + rng.integers(-30, 31, (3, IMG, IMG)),
                      "CONSTRAINED_RANDOM",
                      "Healthy_0 + uniform noise +-30 (class-0 random, pp signs)",
                      ["cg_stimulus:random", "cg_result:class0_random", "cg_result:sign_pp"]))
    tests.append(save("N_noisy_healthy3", h3 + rng.integers(-30, 31, (3, IMG, IMG)),
                      "CONSTRAINED_RANDOM",
                      "Healthy_3 + uniform noise +-30 (class-0 random, pn signs)",
                      ["cg_stimulus:random", "cg_result:sign_pn"]))
    tests.append(save("N_rand_negative", rng.integers(-2048, -512, (3, IMG, IMG)),
                      "CONSTRAINED_RANDOM",
                      "Constrained-random negative-only [-2048,-512] (nn signs)",
                      ["cg_stimulus:random", "cg_result:sign_nn"]))
    h2 = np.loadtxt(f"{REPO_SIM}/test_healthy_2.txt", dtype=np.int64).reshape(3, IMG, IMG)
    tests.append(save("N_noisy_healthy2", h2 + rng.integers(-15, 16, (3, IMG, IMG)),
                      "CONSTRAINED_RANDOM",
                      "Healthy_2 + uniform noise +-15 (class-0 random, pn signs)",
                      ["cg_stimulus:random", "cg_result:sign_pn"]))
    hc = pattern(p_hot_corner).reshape(3, IMG, IMG)
    tests.append(save("N_noisy_hotcorner", hc + rng.integers(-40, 41, (3, IMG, IMG)),
                      "CONSTRAINED_RANDOM",
                      "Corner hot-pixel image + noise +-40 (random, nn signs)",
                      ["cg_stimulus:random", "cg_result:sign_nn", "cg_input:isolated_hot"]))

    manifest = {"generated_by": "gen_stimulus.py",
                "seed": 20260412,
                "pixel_format": "signed Q7.8 decimal, CHW 3x64x64, 12288 lines",
                "tests": tests}
    with open(f"{OUT}/manifest.json", "w") as f:
        json.dump(manifest, f, indent=2)
    print(f"Generated {len(tests)} stimulus files in {OUT}")
    for t in tests:
        print(f"  {t['name']:16s} {t['category']:18s} min={t['min']:7d} max={t['max']:6d}")

if __name__ == "__main__":
    main()
