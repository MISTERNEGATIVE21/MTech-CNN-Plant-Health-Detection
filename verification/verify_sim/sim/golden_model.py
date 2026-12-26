#!/usr/bin/env python3
"""
golden_model.py - Bit-exact golden reference model for cnn_top_industrial.

Mirrors the RTL arithmetic exactly:
  conv  : acc(32-bit wrapping) = sum(pixel * weight); out = clamp16((acc >>>7) + bias)
  pool  : relu16 then 2x2 max
  fc1   : out = relu16(clamp16((acc >>>7) + bias))   acc is 32-bit wrapping
  fc2   : score = ((acc >>>7) + bias), 32-bit, no clamp
  argmax: class = 0 if score_0 >= score_1 else 1

Also performs coverage-targeting stimulus synthesis: it reports which RTL
corner branches (clamp16 hi/lo, relu16 negative, zero-padding, score tie)
each candidate image would exercise, so directed corner images can be
crafted to maximise functional coverage.

Outputs (into sim/work):
  stim/stim_<idx>.mem      stimulus images, $readmemh format, 16-bit hex
  tests.lst                manifest: idx mode exp_class exp_s0 exp_s1
  branch_flags.json        per-test RTL branch-hit flags (coverage targeting)
  expected_summary.txt     human-readable summary

Usage:
  python3 golden_model.py --mem-dir <weights/mem> --repo-sim <repo/sim> --out <sim/work>
"""
import argparse, json, os, random
import numpy as np

INT16_MIN, INT16_MAX = -32768, 32767
WRAP = 1 << 32


def wrap32(v):
    v &= 0xFFFFFFFF
    return v - WRAP if v >= (1 << 31) else v


def wrap32_np(a):
    a = a & 0xFFFFFFFF
    return np.where(a >= (1 << 31), a - WRAP, a)


def s8(v):
    v = int(v, 16)
    return v - 256 if v >= 128 else v


def s16(v):
    v = int(v, 16)
    return v - 65536 if v >= 32768 else v


def load_weights(mem_dir):
    W = {}
    def rd(name, conv):
        with open(os.path.join(mem_dir, name)) as f:
            return [conv(tok) for tok in f.read().split()]
    W['conv1_w'] = np.array([rd('conv1_weights.mem', s8)], dtype=np.int64).reshape(8, 3, 3, 3)   # oc, ic, kh, kw (file idx = oc*27 + ic*9 + kh*3 + kw)
    W['conv1_b'] = np.array(rd('conv1_biases.mem', s16), dtype=np.int64)
    W['conv2_w'] = np.array([rd('conv2_weights.mem', s8)], dtype=np.int64).reshape(16, 8, 3, 3)  # oc, ic, kh, kw (file idx = oc*72 + ic*9 + kh*3 + kw)
    W['conv2_b'] = np.array(rd('conv2_biases.mem', s16), dtype=np.int64)
    W['fc1_w'] = np.array(rd('fc1_weights.mem', s8), dtype=np.int64).reshape(64, 4096)           # n, i
    W['fc1_b'] = np.array(rd('fc1_biases.mem', s16), dtype=np.int64)
    W['fc2_w'] = np.array(rd('fc2_weights.mem', s8), dtype=np.int64).reshape(2, 64)
    W['fc2_b'] = np.array(rd('fc2_biases.mem', s16), dtype=np.int64)
    return W


def conv2d(x, w, b):
    """x: (ic,H,W) int64, w: (oc,kh,kw,ic), b: (oc,) -> (oc,H,W) post clamp16, plus flags."""
    ic, H, Wd = x.shape
    oc = w.shape[0]
    xp = np.zeros((ic, H + 2, Wd + 2), dtype=np.int64)
    xp[:, 1:-1, 1:-1] = x
    acc = np.zeros((oc, H, Wd), dtype=np.int64)
    for o in range(oc):
        for c in range(ic):
            for kh in range(3):
                for kw in range(3):
                    acc[o] += xp[c, kh:kh + H, kw:kw + Wd] * w[o, c, kh, kw]
        acc[o] = wrap32_np(acc[o]).reshape(H, Wd)
    shifted = (acc >> 7) + b[:, None, None]
    flags = {
        'clamp_hi': int((shifted > INT16_MAX).sum()),
        'clamp_lo': int((shifted < INT16_MIN).sum()),
    }
    out = np.clip(shifted, INT16_MIN, INT16_MAX)
    return out, flags


def maxpool2(oc_map):
    """relu16 then 2x2 max pool. Returns pooled map and relu_neg flag."""
    relu_neg = bool((oc_map < 0).any())
    r = np.maximum(oc_map, 0)
    _, H, Wd = r.shape
    r = r.reshape(r.shape[0], H // 2, 2, Wd // 2, 2).max(axis=(2, 4))
    return r, relu_neg


def infer(image_flat, W):
    """Full bit-exact inference. image_flat: (12288,) int64, order ic*4096+ih*64+iw."""
    img = image_flat.reshape(3, 64, 64)
    flags = {}
    c1, f = conv2d(img, W['conv1_w'], W['conv1_b']); flags['conv1'] = f
    p1, f = maxpool2(c1); flags['pool1_relu_neg'] = f
    c2, f = conv2d(p1, W['conv2_w'], W['conv2_b']); flags['conv2'] = f
    p2, f = maxpool2(c2); flags['pool2_relu_neg'] = f
    flat = p2.reshape(4096)                                   # ch*256 + oh*16 + ow (matches RTL)
    acc1 = wrap32_np(W['fc1_w'] @ flat).astype(np.int64)      # (64,)
    sh1 = (acc1 >> 7) + W['fc1_b']
    flags['fc1'] = {
        'clamp_hi': int((sh1 > INT16_MAX).sum()),
        'clamp_lo': int((sh1 < INT16_MIN).sum()),
        'relu_neg': int((sh1 < 0).sum()),
    }
    fc1 = np.maximum(np.clip(sh1, INT16_MIN, INT16_MAX), 0)
    acc2 = wrap32_np(W['fc2_w'] @ fc1).astype(np.int64)       # (2,)
    scores = (acc2 >> 7) + W['fc2_b']
    s0, s1 = int(scores[0]), int(scores[1])
    flags['fc2'] = {'score_neg': bool(s0 < 0 or s1 < 0), 'tie': bool(s0 == s1)}
    cls = 0 if s0 >= s1 else 1
    return cls, s0, s1, flags


def load_real_image(path):
    with open(path) as f:
        vals = [int(tok) for tok in f.read().split()]
    assert len(vals) == 12288, f"{path}: got {len(vals)} pixels"
    return np.array(vals, dtype=np.int64)


def write_stim(out_dir, idx, name, image_flat):
    path = os.path.join(out_dir, f"stim_{idx}.mem")
    v = np.clip(image_flat, INT16_MIN, INT16_MAX).astype(np.int64)
    hx = (v & 0xFFFF)
    with open(path, 'w') as f:
        f.write('\n'.join(f"{t:04x}" for t in hx) + '\n')
    return name


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--mem-dir', required=True)
    ap.add_argument('--repo-sim', required=True, help='repo sim/ dir (for test_data)')
    ap.add_argument('--out', required=True)
    ap.add_argument('--skip-tie-hunt', action='store_true')
    args = ap.parse_args()

    out = args.out
    stim_dir = os.path.join(out, 'stim')
    os.makedirs(stim_dir, exist_ok=True)
    W = load_weights(args.mem_dir)

    # ---------------- anchors: repo's own prior Verilator results --------------
    # sim/results/verilator_results_20260524_173104.json holds RAW DUT register
    # values (score_0/score_1/predicted_class) per test image, cross-confirmed
    # against sim/industrial_tb/logs/xcelium_simulation.log (healthy_0: 622/325).
    anchors = [
        ('test_healthy_0.txt', 0, 622, 325),
        ('test_healthy_1.txt', 1, 927, 1317),
        ('test_healthy_2.txt', 1, -362, 528),
        ('test_healthy_3.txt', 0, 518, 182),
        ('test_healthy_4.txt', 0, 349, -241),
        ('test_healthy_5.txt', 1, 341, 393),
        ('test_unhealthy_0.txt', 1, -1115, 1003),
    ]
    td = os.path.join(args.repo_sim, 'test_data/sim_data')
    print("=== ANCHOR VALIDATION (golden model vs repo's prior Verilator runs, score/256) ===")
    ok_anchors = 0
    for fn, exp_cls, r0, r1 in anchors:
        p = os.path.join(td, fn)
        if not os.path.exists(p):
            continue
        cls, s0, s1, _ = infer(load_real_image(p), W)
        match = (s0 == r0 and s1 == r1 and cls == exp_cls)
        ok_anchors += match
        print(f"  {fn:26s} golden s0={s0:9d} s1={s1:9d} cls={cls} | anchor "
              f"s0={r0:9d} s1={r1:9d} cls={exp_cls} -> {'OK' if match else 'MISMATCH'}")
    print(f"  anchors matched: {ok_anchors}/{len(anchors)}")

    # ---------------- test plan ------------------------------------------------
    tests = []   # (idx, name, mode, exp_cls, s0, s1, image, flags)
    rng = random.Random(31337)

    def add(name, mode, image, flags_src=None):
        idx = len(tests)
        if flags_src is None:
            cls, s0, s1, fl = infer(image, W)
        else:
            cls, s0, s1, fl = flags_src
        tests.append(dict(idx=idx, name=name, mode=mode, cls=cls, s0=s0, s1=s1,
                          image=image, flags=fl))
        return idx

    REAL = [f"test_healthy_{i}.txt" for i in (0, 1, 2, 3, 4)] + \
           [f"test_unhealthy_{i}.txt" for i in (0, 1, 2, 3, 4)]
    for fn in REAL:
        img = load_real_image(os.path.join(td, fn))
        add(fn.replace('.txt', ''), 'NORMAL', img)

    zero = np.zeros(12288, dtype=np.int64)
    add('corner_all_zero', 'NORMAL', zero)

    maxp = np.full(12288, 32767, dtype=np.int64)
    add('corner_all_max_pos', 'NORMAL', maxp)

    maxn = np.full(12288, -32768, dtype=np.int64)
    add('corner_all_max_neg', 'NORMAL', maxn)

    idxs = np.arange(12288)
    alt = np.where((idxs % 2) == 0, 32767, -32768).astype(np.int64)
    add('corner_alt_sign', 'NORMAL', alt)

    ru = np.array([rng.randint(-32768, 32767) for _ in range(12288)], dtype=np.int64)
    add('corner_random_uniform16', 'NORMAL', ru)

    rs = np.array([rng.randint(-542, 469) for _ in range(12288)], dtype=np.int64)
    add('corner_random_small', 'NORMAL', rs)

    stripes = np.zeros(12288, dtype=np.int64)
    stripes[0:4096] = 32767          # ch0 max
    stripes[4096:8192] = -32768      # ch1 min
    stripes[8192:12288] = 0          # ch2 zero
    add('corner_channel_stripes', 'NORMAL', stripes)

    grad = np.tile(((idxs[:4096] // 64) * 512 - 16384), 3).astype(np.int64)
    add('corner_row_gradient', 'NORMAL', grad)

    # protocol stress variants reuse stimuli (mode changes the TB behaviour)
    b2b_src = tests[0]                      # test_healthy_0
    add('proto_back_to_back', 'B2B', b2b_src['image'], (b2b_src['cls'], b2b_src['s0'], b2b_src['s1'], b2b_src['flags']))
    sb_src = tests[6]                       # corner_all_zero
    add('proto_start_while_busy', 'START_BUSY', sb_src['image'], (sb_src['cls'], sb_src['s0'], sb_src['s1'], sb_src['flags']))
    rm_src = tests[0]
    add('proto_reset_midrun', 'RESET_MID', rm_src['image'], (rm_src['cls'], rm_src['s0'], rm_src['s1'], rm_src['flags']))

    # ---------------- tie hunt (score_0 == score_1 -> class 0 via >=) -----------
    # Hill-climbing on |score_0 - score_1|: single-pixel nudges accepted when
    # they shrink the decision margin. This drives the argmax comparator into
    # its exact-tie boundary condition (class 0 wins ties via '>=').
    tie_found = False
    if not args.skip_tie_hunt:
        print("\n=== TIE HUNT: hill-climbing on |score_0 - score_1| ===")
        nrng = np.random.default_rng(999)
        tries = 0
        best_overall = None
        for attempt in range(6):
            img = nrng.integers(-60, 61, size=12288).astype(np.int64)
            _, s0, s1, _ = infer(img, W)
            diff = s0 - s1
            tries += 1
            if diff == 0:
                best_overall = img.copy(); tie_found = True; break
            for it in range(400):
                pos = int(nrng.integers(0, 12288))
                delta = int(nrng.choice([-16, -8, -4, -2, -1, 1, 2, 4, 8, 16]))
                img2 = img.copy()
                img2[pos] = np.clip(img2[pos] + delta, INT16_MIN, INT16_MAX)
                _, a, b, _ = infer(img2, W)
                tries += 1
                d2 = a - b
                if d2 == 0:
                    best_overall = img2.copy(); tie_found = True; break
                if abs(d2) < abs(diff):
                    img, diff = img2, d2
            if tie_found:
                break
            print(f"  attempt {attempt+1}: best |diff| so far={abs(diff)} ({tries} evals)")
        if tie_found:
            cls, s0, s1, _ = infer(best_overall, W)
            add('corner_score_tie', 'NORMAL', best_overall)
            print(f"  EXACT TIE FOUND after {tries} evals: s0={s0} s1={s1} cls={cls}")
        else:
            print(f"  no exact tie after {tries} evals -> tie bin = documented "
                  f"uncovered-by-attempt (comparator boundary is statistically improbable)")

    # ---------------- emit files -----------------------------------------------
    mode_num = {'NORMAL': 0, 'B2B': 1, 'START_BUSY': 2, 'RESET_MID': 3}
    lines = []
    names = []
    flags_json = {}
    for t in tests:
        write_stim(stim_dir, t['idx'], t['name'], t['image'])
        lines.append(f"{t['idx']} {mode_num[t['mode']]} {t['cls']} {t['s0']} {t['s1']}")
        names.append(f"{t['idx']} {t['name']}")
        flags_json[str(t['idx'])] = {'name': t['name'], 'mode': t['mode'],
                                     'class': t['cls'], 's0': t['s0'], 's1': t['s1'],
                                     'flags': t['flags']}
    with open(os.path.join(out, 'tests.lst'), 'w') as f:
        f.write('\n'.join(lines) + '\n')
    with open(os.path.join(out, 'names.lst'), 'w') as f:
        f.write('\n'.join(names) + '\n')
    with open(os.path.join(out, 'branch_flags.json'), 'w') as f:
        json.dump(flags_json, f, indent=1)

    # ---------------- branch-coverage targeting summary -------------------------
    print("\n=== RTL BRANCH-HIT SUMMARY (functional coverage targeting) ===")
    agg = {}
    for t in tests:
        fl = t['flags']
        agg.setdefault('conv1', []).append(fl['conv1'])
        agg.setdefault('conv2', []).append(fl['conv2'])
    def agg_tot(key, sub):
        return sum(x[sub] for x in agg.get(key, []))
    print(f"  conv1 clamp_hi hits : {agg_tot('conv1','clamp_hi'):>10d}")
    print(f"  conv1 clamp_lo hits : {agg_tot('conv1','clamp_lo'):>10d}")
    print(f"  conv2 clamp_hi hits : {agg_tot('conv2','clamp_hi'):>10d}")
    print(f"  conv2 clamp_lo hits : {agg_tot('conv2','clamp_lo'):>10d}")
    pool1neg = sum(1 for t in tests if t['flags'].get('pool1_relu_neg'))
    pool2neg = sum(1 for t in tests if t['flags'].get('pool2_relu_neg'))
    fc1neg = sum(1 for t in tests if t['flags']['fc1']['relu_neg'] > 0)
    fc1hi = sum(1 for t in tests if t['flags']['fc1']['clamp_hi'] > 0)
    fc1lo = sum(1 for t in tests if t['flags']['fc1']['clamp_lo'] > 0)
    scoreneg = sum(1 for t in tests if t['flags']['fc2']['score_neg'])
    ties = sum(1 for t in tests if t['flags']['fc2']['tie'])
    print(f"  tests with pool1 relu_neg: {pool1neg}/{len(tests)}")
    print(f"  tests with pool2 relu_neg: {pool2neg}/{len(tests)}")
    print(f"  tests with fc1 relu_neg  : {fc1neg}/{len(tests)}")
    print(f"  tests with fc1 clamp_hi  : {fc1hi}/{len(tests)}")
    print(f"  tests with fc1 clamp_lo  : {fc1lo}/{len(tests)}")
    print(f"  tests with negative score: {scoreneg}/{len(tests)}")
    print(f"  tests with exact tie     : {ties}/{len(tests)}")

    with open(os.path.join(out, 'expected_summary.txt'), 'w') as f:
        f.write("idx name mode exp_class exp_score0 exp_score1\n")
        for t in tests:
            f.write(f"{t['idx']:3d} {t['name']:28s} {t['mode']:10s} cls={t['cls']} "
                    f"s0={t['s0']:12d} s1={t['s1']:12d}\n")
    print(f"\nwrote {len(tests)} tests -> {out}/tests.lst, stim_*.mem, branch_flags.json")
    class_dist = [t['cls'] for t in tests]
    print(f"class distribution: class0={class_dist.count(0)} class1={class_dist.count(1)}")


if __name__ == '__main__':
    main()
