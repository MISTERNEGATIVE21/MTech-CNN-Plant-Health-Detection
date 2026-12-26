# SystemVerilog Verification & Coverification Suite (`cnn_top_industrial`)

Complete IEEE 1800 SystemVerilog verification collateral, bound SVA assertions, functional & code coverage closure, dual-engine coverification, and PDF architecture reports for **`rtl/industrial_rolled/cnn_top_industrial.v`**.

Re-verified end-to-end with **Verilator 5.054** (`--binary --timing --assert --coverage`).

---

## Key Sign-Off Reports (PDF)

| Document | Contents |
| --- | --- |
| [`reports/CNN_DUT_Testbench_Architecture.pdf`](reports/CNN_DUT_Testbench_Architecture.pdf) | **4-page vector architecture guide**: master DUT/TB block diagram, drivers, monitors, 43-signal `bind` tap, rolled datapath & FSM cycle budget, 21+1 SVA inventory, race-free `negedge` timing, coverage closure, disease accuracy, and audit findings. |
| [`reports/Coverification_Signoff_Report_CNN_Plant_Health_Accelerator.pdf`](reports/Coverification_Signoff_Report_CNN_Plant_Health_Accelerator.pdf) | Dual-engine coverification sign-off (Icarus Verilog + Verilator, 75.4M assertion checks). |
| [`reports/verification_report.pdf`](reports/verification_report.pdf) | Full first-pass verification report (architecture, 31-vector stimulus suite, coverage analysis). |
| [`verify_sim/results/Verification_SignOff_Report.pdf`](verify_sim/results/Verification_SignOff_Report.pdf) | Primary `verify_sim` sign-off report with fault-injection & toggle-exclusion register. |

---

## Verified Metrics (Verilator 5.054)

| Area | Result | Notes |
| --- | --- | --- |
| Primary SV regression (`verify_sim`) | **22 / 22 PASS** | Bit-exact `class_out`, `score_0`, `score_1` vs Q7.8 golden model; `0` unexpected SVA errors |
| Dual-engine coverification | **4 / 4 PASS** | `75,412,092` assertions executed, `0` failures; fresh Verilator log byte-identical to bundled |
| Fault injection (`mode 4`, FSM `4'hF`) | **3 / 3 expected** | Triggers illegal arc + encoding assertions, recovers via `default: S_IDLE`, passes bit-exact re-run |
| DUT code coverage — **line** | **100.00% (57/57)** | Up from 92.3% baseline |
| DUT code coverage — **branch** | **100.00% (64/64)** | Up from 94.4% baseline |
| DUT code coverage — **expr** | **100.00% (72/72)** | Full expression coverage |
| DUT code coverage — **toggle** | **84.00% (3755/4470)** | Remainder (715) documented as structural ROM/ReLU/MSB exclusions |
| Functional coverage (`cover property`) | **58 / 59 (98.31%)** | Single open bin `c_lat_long` is an intentional latency-regression guard |
| Inference latency | **2,339,011 cycles** | `46.78 ms @ 50 MHz` (`CONV1` 884,736 · `POOL1` 8,192 · `CONV2` 1,179,648 · `POOL2` 4,096 · `FC1` 262,208 · `FC2` 130 · `ARGMAX` 1 · `DONE` 1) |

### Independent Compute & Real-Leaf Checks
- **Unseen random image (seed `20261226`)**: Pure-Python golden `cls=1, s0=-14119, s1=33627` == Verilator RTL bit-exact.
- **Zeroed `fc2_weights.mem` perturbation**: Verilator outputs raw `fc2_biases` (`cls=0, s0=8, s1=-8`), proving live MAC execution.
- **40-image plant dataset (`sim/test_data/sim_data/`)**: **32 / 40 (80.0%)** accuracy (**19/20 = 95.0% Unhealthy recall**, **13/20 = 65.0% Healthy specificity**; **29/37 = 78.4%** excluding 3 exact duplicate files). The hardware faithfully implements the trained Q7.8 model; improving FP rate requires balanced retraining (dataset is 2:1 imbalanced: 182 Unhealthy vs 91 Healthy).

---

## Directory Layout

```text
verification/
├── README.md
├── verify_sim/                 # Primary SV regression + 43-signal bind SVA + 59-bin functional coverage
│   ├── tb/                     # tb_cnn_sv.sv, cnn_checker.sv, bind_cnn_checker.sv
│   ├── sim/                    # run_verilator.sh (portable), parse_coverage.py, golden_model.py, stim/
│   └── results/                # coverage_summary.txt, cover.{html,pdf}, toggle_gap_classification.json
├── coverification_package/     # Dual-engine (Verilator + Icarus) coverification kit
│   ├── tb_cnn_top_coverification.sv, cnn_top_industrial_sva.sv, golden_gen.py, golden_expected.svh
│   ├── cov_summary.py          # Updated for Verilator 5.054+ coverage.dat key format
│   └── run_coverification.sh   # Portable REPO_ROOT path fixed
├── sv_env/                     # Self-contained SV env (DUT sim wrapper + TB + SVA + golden scripts)
├── test_inputs_and_golden/     # 31 directed + constrained-random vectors (stims/, test_key.json)
└── reports/                    # Architecture PDF, sign-off PDFs, PNG diagram, JSON/TXT summaries
```

---

## Quickstart

```bash
# Primary 22-test SV regression + fault injection + coverage merge (Verilator 5+)
cd verification/verify_sim/sim && bash run_verilator.sh all

# Dual-engine coverification (Icarus Verilog + Verilator)
cd verification/coverification_package && bash run_coverification.sh

# Regenerate 31-vector golden stimulus table
cd verification/test_inputs_and_golden && python3 gen_stimulus.py && python3 run_golden.py
```

---

## Transparent Audit Notes

1. **`cnn_checker.sv:372` / `:271` 18-bit literal truncation**: `c_rom_oor` compares `fc1_rom_addr == 18'd262144` (truncates to `18'd0`, matching both `fc_n=0,fc_i=0` and the wrap -> 48 hits instead of 24); `A_ROM_DOUT_VALID` (`<= 18'd262143`) is always true for an 18-bit wire. Recommend widening the check to 19 bits.
2. **`coverification_package` unreachable-bin note**: Lists `conv2.clamp_saturate_high` as unreachable assuming all 16 kernel sums are negative. Direct inspection of `conv2_weights.mem` shows 5/16 channels (`oc=5,7,10,12,13`) have positive sums, and `verify_sim` hits `c_c2_clamp_hi` 245 times on corner-case inputs.
3. **Verilator 5.054 compatibility**: `coverification_package/cov_summary.py` and the runner scripts (`run_verilator.sh`, `run_coverification.sh`) have been patched in this repo to work cleanly out-of-the-box with Verilator `5.054+` and relative paths.
4. **RTL hardening**: Recommend gating `pixel_we` with `state == S_IDLE` in `cnn_top_industrial.v` and masking `fc1_rom_addr` on the final benign wrap cycle for gate-level X-safety.
