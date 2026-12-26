#!/usr/bin/env python3
"""
run_golden.py -- Compute golden expected results for every stimulus file.

Output: results/golden_vectors.txt with one line per test:
  name score0 score1 predicted_class margin fc1_acc_bound fc1_in_max overflow_risk
"""
import numpy as np, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from golden_model import GoldenCNN

import os
_HERE = os.path.dirname(os.path.abspath(__file__))
STIMS = os.path.normpath(os.path.join(_HERE, "..", "test_inputs_and_golden", "stims"))
OUT   = _HERE

def main():
    with open(f"{STIMS}/manifest.json") as f:
        manifest = json.load(f)
    g = GoldenCNN()
    rows = []
    for t in manifest["tests"]:
        px = np.loadtxt(f"{STIMS}/{t['file']}", dtype=np.int64)
        r = g.forward(px)
        env = r["envelope"]
        # RTL contract: reg signed [31:0] mac_acc wraps. Overflow risk if the
        # worst-case FC1 accumulator bound exceeds signed 32-bit range.
        risk = "YES" if env["fc1_acc_bound"] > (1 << 31) - 1 else "no"
        rows.append({"name": t["name"], "category": t["category"],
                     "description": t["description"],
                     "score0": r["score0"], "score1": r["score1"],
                     "class": r["class"], "margin": r["margin"],
                     "fc1_acc_bound": env["fc1_acc_bound"],
                     "fc1_in_max": env["fc1_in_max"],
                     "fc2_margin": env["fc2_margin"],
                     "overflow_risk": risk})
        print(f"{t['name']:18s} s0={r['score0']:9d} s1={r['score1']:9d} "
              f"cls={r['class']} margin={r['margin']:8d} "
              f"fc1_bound={env['fc1_acc_bound']:12d} risk={risk}")

    with open(f"{OUT}/golden_vectors.txt", "w") as f:
        f.write("# name score0 score1 class margin fc1_acc_bound fc1_in_max overflow_risk\n")
        for r in rows:
            f.write(f"{r['name']} {r['score0']} {r['score1']} {r['class']} "
                    f"{r['margin']} {r['fc1_acc_bound']} {r['fc1_in_max']} "
                    f"{r['overflow_risk']}\n")
    with open(f"{OUT}/golden_vectors.json", "w") as f:
        json.dump(rows, f, indent=2)
    n_risk = sum(1 for r in rows if r["overflow_risk"] == "YES")
    print(f"\nGolden vectors: {len(rows)} tests -> {OUT}/golden_vectors.txt "
          f"({n_risk} with FC1 overflow risk)")

if __name__ == "__main__":
    main()
