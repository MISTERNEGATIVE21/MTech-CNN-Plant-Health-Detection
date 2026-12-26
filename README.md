<div align="center">

# CNN Accelerator for Plant Health Detection

**End-to-End Hardware–Software Co-Design: Edge AI · Zynq FPGA (Vivado 2026.1) · SystemVerilog Verification (Verilator 5.054) · 7-PDK ASIC (7 nm – 180 nm)**

*M.Tech Dissertation — Centre for VLSI and Nanotechnology, VNIT Nagpur (2026)*  
**Rajarshi Mondal** (`MT24MVD018`) &nbsp;|&nbsp; Supervisor: **Prof. Sanjay B. Dhok**

[![Website](https://img.shields.io/badge/Live%20Site-GitHub%20Pages-2563eb?style=flat-square)](https://misternegative21.github.io/MTech-CNN-Plant-Health-Detection/)
[![Verilator 5.054](https://img.shields.io/badge/SV%20Verification-100%25%20L%2FB%2FE%20%7C%2058%2F59%20FC-16a34a?style=flat-square)](verification/)
[![Vivado 2026.1](https://img.shields.io/badge/Vivado%202026.1-ZedBoard%20.bit%20%7C%20Zybo%20Z10-0f766e?style=flat-square)](fpga/vivado_dut/)
[![ASIC Multi-PDK](https://img.shields.io/badge/ASIC-7%20PDKs%20(7nm--180nm)-7c3aed?style=flat-square)](asic/)
[![Release Models](https://img.shields.io/badge/Models-v1.0.0--models-b45309?style=flat-square)](https://github.com/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Detection/releases/tag/v1.0.0-models)
[![License: MIT](https://img.shields.io/badge/License-MIT-475569?style=flat-square)](LICENSE)

[**Website**](https://misternegative21.github.io/MTech-CNN-Plant-Health-Detection/) · [**DUT & TB Architecture PDF**](verification/reports/CNN_DUT_Testbench_Architecture.pdf) · [**Vivado ZedBoard & Zybo**](fpga/vivado_dut/) · [**Model Assets**](https://github.com/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Detection/releases/tag/v1.0.0-models) · [**Final Thesis PDF**](docs/thesis/Rajarshi_Mondal_MT24MVD018_final.pdf) · [**Slides**](docs/presentations/Rajarshi_Mondal_MT24MVD18.pdf)

</div>

---

## Highlights at a Glance

| Pillar | Key Headline |
| --- | --- |
| **SV Verification (`Verilator 5.054`)** | **22/22 PASS** + FSM `4'hF` fault injection · **100% Line (57/57), Branch (64/64), Expr (72/72)** · **84.0% Toggle** · **58/59 (98.3%) Functional** |
| **Coverification (`VL + IVL + xsim`)** | **4/4 bit-exact PASS** across all 3 engines · **75,412,092 assertions, 0 failures** · `2,339,011` cycles/inference |
| **Vivado `2026.1` ZedBoard (`xc7z020`)** | **102/140 BRAM36**, **1,480 LUTs**, **1,739 FFs**, **7 DSPs** · **`WNS +3.479 ns` @ 25 MHz** · **`0.149 W`** · **1.8 MB `.bit`** (0 DRC/route errors) |
| **Vivado `2026.1` Zybo Z10 (`xc7z010`)** | Full ROM overflows (`102/60 BRAM36`) · DDR3-stream FC1 core: **38/60 BRAM36**, **`WNS +2.854 ns`**, **`0.122 W`**, `2,583/2,583` routed |
| **Multi-PDK ASIC (7 Nodes)** | **140× area reduction** (`25,293 µm²` TSMC 180 nm → `181.48 µm²` ASAP7 7 nm) · **40× power drop** (`2.07 mW` → `52.65 µW`) |
| **Edge AI (`Arduino UNO Q`)** | Dockerized LiteRT Web UI + camera feed deploying **9 Float32 & INT8 `.tflite` models** (`16 KiB`–`56.6 MiB`) |
| **Training & Assets** | PyTorch/Keras/MergeNet scripts + **273 leaf images** + 12 in-repo models + [3 large checkpoints (`v1.0.0-models`)](https://github.com/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Detection/releases/tag/v1.0.0-models) |

---

## System Architecture

```mermaid
flowchart LR
    A["Leaf Image / Camera<br/>(64×64×3 RGB, Q7.8)"] --> B["Training & QAT<br/>(PyTorch / Keras / LiteRT)"]
    B --> C{"Deployment Target"}
    C -->|"Edge AI"| D["Arduino UNO Q<br/>Docker + 9 TFLite Models"]
    C -->|"FPGA (Vivado 2026.1)"| E["ZedBoard (xc7z020, .bit)<br/>Zybo Z10 (xc7z010, DDR3 FC1)"]
    C -->|"ASIC (7 PDKs)"| F["OpenROAD GDSII<br/>Sky130 · IHP130 · GF180"]
    C -->|"ASIC (Commercial)"| G["Genus & Design Compiler<br/>ASAP7 7nm · SAED32 · Nangate45 · TSMC180"]
    E --> H["IEEE 1800 SV + SVA<br/>Verilator 5.054 · Icarus · xsim"]
    F --> H
```

The hardware CNN (`Conv1 3→8` → `ReLU` → `Pool 2×2` → `Conv2 8→16` → `ReLU` → `Pool 2×2` → `FC1 4096→64` → `ReLU` → `FC2 64→2` → `Argmax`, **263,642** Q0.7 weights) uses a **sequential rolled FSM with a single shared MAC**, eliminating the **166.5 GB RAM OOM** hit during flat elaboration of the unrolled behavioral RTL.

---

## 1. SystemVerilog Verification & Functional Coverage

<p align="center">
  <img src="docs/assets/img/dut_tb_arch-1.png" width="96%" alt="CNN Plant Health Detection — Master DUT & Testbench Architecture" />
</p>

| Engine / Suite | Target | Scope & Result | Artifacts |
| --- | --- | --- | --- |
| **Verilator 5.054 + Bind SVA** | `cnn_top_industrial.v` | **22/22 PASS** + FSM `4'hF` fault injection · **100% L/B/E**, **84.0% T**, **58/59 FC** | [Architecture PDF](verification/reports/CNN_DUT_Testbench_Architecture.pdf) · [verification/](verification/) |
| **Coverification (VL + IVL + xsim)** | `cnn_top_industrial.v` | **4/4 PASS** (incl. all `-32768` stress) · **75.4M assertions, 0 failures** | [Coverification PDF](verification/reports/Coverification_Signoff_Report_CNN_Plant_Health_Accelerator.pdf) |
| **Commercial VCS & Xcelium** | `cnn_top_industrial.v` | **2/2 PASS**, bit-exact scoreboard (`622/325`, `-1115/1003`) | [sim/industrial_tb/logs/](sim/industrial_tb/logs/) |
| **Cross-Engine (VL / IVL / Python)** | `cnn_top_vl.v` / `cnn_top.v` | **100% bit-identical scores** across all 3 engines | [cross_engine_validation.txt](docs/reports/cross_engine_validation.txt) |
| **40-Image Real Leaf Dataset** | Q7.8 RTL / Golden | **32/40 (80.0%)** · **95.0% Unhealthy recall (19/20)** · **65.0% Healthy spec (13/20)** · **29/37 (78.4%)** unique | [verification/README.md](verification/README.md) |
| **Compute Probes** | `cnn_top_industrial.v` | Unseen random seed (`20261226`) & zeroed `fc2_weights.mem` both match pure-Python golden bit-exact | [verification/README.md](verification/README.md) |

> **Audit transparency** (documented in [`verification/README.md`](verification/README.md)): hardware fidelity is 100% bit-exact to the Q7.8 model. False positives on healthy leaves (7/20) stem from the 2:1 training dataset imbalance (`182` Unhealthy vs `91` Healthy). Minor checker findings (`c_rom_oor` 18-bit literal truncation, `conv2.clamp_saturate_high` reachability, and Verilator `5.054` `coverage.dat` format) are fixed or noted in `verification/`.

---

## 2. Vivado `2026.1` FPGA Implementation (ZedBoard & Zybo Z10)

<p align="center">
  <img src="fpga/vivado_dut/outputs/rtl_synthesized_schematic.png" width="32.5%" alt="Vivado Synthesized RTL Schematic" />
  <img src="fpga/vivado_dut/outputs/rtl_synthesized_placement.png" width="32.5%" alt="ZedBoard 7020 Post-Route Placement Map" />
  <img src="fpga/vivado_dut/outputs_7010/rtl_synthesized_placement_7010.png" width="32.5%" alt="Zybo Z10 7010 Post-Route Placement Map" />
</p>

| Metric | **ZedBoard (`xc7z020clg484-1`)** | **Zybo Z10 (`xc7z010clg400-1`)** |
| --- | ---: | ---: |
| **Full on-chip ROM fit?** | **YES** (`102 / 140` BRAM36 = `72.9%`) | **NO** (`102 / 60` BRAM36, DRC `UTLZ-1`) |
| **Architecture** | `cnn_industrial_zedboard_top` (standalone + UART `Y11/AA11`) | `cnn_top_industrial_7010_ddr` (external `fc1_rom` for PS DDR3) |
| **Slice LUTs / FFs** | **`1,480`** (`2.8%`) / **`1,739`** (`1.6%`) | **`1,317`** (`7.5%`) / **`1,174`** (`3.3%`) |
| **BRAM36 / DSP48E1** | **`102`** (`72.9%`) / **`7`** (`3.2%`) | **`38`** (`63.3%`) / **`7`** (`8.8%`) |
| **Timing @ `25 MHz`** | **`WNS +3.479 ns`**, `WHS +0.082 ns` (**MET**) | **`WNS +2.854 ns`**, `WHS +0.168 ns` (**MET**) |
| **On-Chip Power** | **`0.149 W`** (`37 mW` dynamic) | **`0.122 W`** (`30 mW` dynamic) |
| **Routing / Bitstream** | `3,446/3,446` nets · **[`cnn_industrial_zedboard.bit`](fpga/vivado_dut/outputs/cnn_industrial_zedboard.bit)** (`1.8 MB`) | `2,583/2,583` nets · OOC routed DCP |

Zero-replication **4-bank `negedge clk` BRAM36** wrappers (`conv1_out` 16 + `conv2_out` 8 instead of 64 + 32) cut BRAM usage from 172 down to 102 and passed Vivado `xsim` **4/4 bit-exact**. See [`fpga/vivado_dut/README.md`](fpga/vivado_dut/README.md) for pinouts and build steps.

---

## 3. Multi-PDK ASIC Synthesis & Physical Design

### OpenROAD RTL-to-GDSII (`cnn_asic_top`, 4×4×3 Demo)

| PDK | Synth / Total Cells | Vias | StdCell Area | Total Footprint | Scaling |
| --- | ---: | ---: | ---: | ---: | ---: |
| **SkyWater 130nm (`sky130hd`)** | 499 / 824 | 3,688 | 7,096.81 µm² | **21,785.80 µm²** (~147×147 µm) | **1.00×** |
| **IHP 130nm (`sg13g2`)** | 553 / 659 | 3,556 | 11,846.20 µm² | **40,691.00 µm²** (~202×202 µm) | 1.87× |
| **GF 180nm (`gf180mcu`)** | 552 / 954 | 3,077 | 30,202.50 µm² | **85,764.10 µm²** (~293×293 µm) | 3.94× |

<p align="center">
  <img src="docs/assets/img/skywater130_cnn.png" width="23%" alt="SkyWater 130nm Layout" />
  <img src="docs/assets/img/ihp130_cnn.png" width="23%" alt="IHP 130nm Layout" />
  <img src="docs/assets/img/gf180_cnn.png" width="23%" alt="GF 180nm Layout" />
  <img src="docs/assets/img/mysoc_gds2.jpg" width="23%" alt="Synopsys ICCII Layout" />
</p>

### Cadence Genus & Synopsys DC Synthesis (`cnn_top_industrial`, 50 MHz)

| Node / Corner | Tool | Cells | Cell Area | Slack | Max Delay | Total Power |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| **ASAP7 7nm (TT)** | Genus | 1,767 | **181.48 µm²** | +14.10 ns | **0.88 ns** | **52.65 µW** |
| **SAED 32nm (TT)** | Genus / DC | 1,277 / 1,440 | 4,099.60 / 4,443.71 µm² | +14.02 / +13.47 ns | 0.89 / 1.43 ns | 73.36 / 59.68 µW |
| **SAED 32nm (SS)** | Genus / DC | 1,400 / 1,464 | 4,380.43 / 4,498.35 µm² | +4.60 / +0.12 ns | 14.78 / 19.29 ns | 61.80 / 41.79 µW |
| **SAED 32nm (FF)** | DC | 1,494 | 4,527.32 µm² | +1.87 ns | 13.11 ns | 34.19 mW |
| **Nangate 45nm (TT)** | Genus | 1,814 | 3,036.39 µm² | +4.99 ns | 13.90 ns | 52.08 µW |
| **TSMC 180nm (TT)** | Genus | 1,195 | 25,293.09 µm² | +13.51 ns | 1.14 ns | 2.07 mW |

---

## 4. Training Pipeline, Dataset & Edge AI Models

- **Leaf dataset (in-repo)**: `sim/test_data/images/` — **273 real JPG leaf photos** (`91` Healthy, `182` Unhealthy) + `40` Q7.8 vectors (`sim/test_data/sim_data/`).
- **Training scripts (`training/`)**: PyTorch, Keras, Hybrid MergeNet (`train.py`, `new_train.py`, `advanced_train.py`, `hybrid_mergenet_pytorch.py`), IP export helpers, 5 training curve plots, and `final_hybrid_mergenet_pytorch.pth`.
- **In-repo models**: `sim/weights/{best_model,best_fp_model}.pt`, `.mem/.hex/.npy` hardware weights, and **9 `.tflite` models** in `edge_ai_uno_q/models/` (VGG16 `56.6 → 14.3 MiB`, MobileNetV2 `9.0 → 2.7 MiB`, Custom CNN `16.4 MiB`, ESP32 QNN `312 → 129 KiB`, GhostNet-Lite `21 → 16 KiB`).
- **Large baseline models (GitHub Release [`v1.0.0-models`](https://github.com/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Detection/releases/tag/v1.0.0-models))**: `trained_keras_model.h5` (97.2 MiB), `trained_pytorch_model_cleaned.onnx` (59.6 MiB), `trained_pytorch_model.onnx` (32.4 MiB), + `SHA256SUMS.txt`.

---

## Repository Map

```text
MTech-CNN-Plant-Health-Detection/
├── rtl/                  # 4 RTL variants: industrial_rolled, synthesizable_rolled, behavioral_unrolled, asic_demo_4x4
├── verification/         # verify_sim (SVA + 59-bin FC), coverification_package (VL+IVL), sv_env, stimulus, PDFs
├── fpga/
│   ├── vivado_dut/       # Vivado 2026.1 ZedBoard (.bit + DCPs + reports + PNGs) & Zybo Z10 (outputs_7010/)
│   ├── rtl/, tb/, constraints/, scripts/, logs/legacy_builds/
│   └── qemu_arm_dma/     # Bare-metal QEMU xilinx-zynq-a9 + AXI DMA co-simulation
├── asic/                 # OpenROAD 3-PDK GDSII, Genus/DC multi-PDK & PVT reports, unrolled OOM study
├── sim/                  # Q7.8 Python reference, weights (.pt/.mem/.hex/.npy), 273 images, 40 vectors, VCS/Xcelium logs
├── training/             # PyTorch/Keras/MergeNet training scripts, plots, Docker, small .pth checkpoint
├── edge_ai_uno_q/        # Arduino UNO Q Docker LiteRT Flask/OpenCV app + 9 .tflite models
└── docs/                 # GitHub Pages showcase, thesis PDFs/DOCX, defense slides, published verification PDFs
```

---

## Quickstart

```bash
# Clone
git clone https://github.com/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Detection.git
cd MTech-CNN-Plant-Health-Detection

# 1. SystemVerilog 22-test regression + FSM fault injection + coverage (Verilator 5+)
cd verification/verify_sim/sim && bash run_verilator.sh all

# 2. Dual-engine coverification (Icarus Verilog + Verilator)
cd verification/coverification_package && bash run_coverification.sh

# 3. Rebuild ZedBoard (.bit) or Zybo Z10 (DDR3-stream core) in Vivado 2026.1
cd fpga/vivado_dut
vivado -mode batch -nojournal -source build_zedboard_bitstream.tcl
vivado -mode batch -nojournal -source build_zybo_7010_ddr.tcl

# 4. Run Edge AI container locally (Arduino UNO Q / Docker)
cd edge_ai_uno_q && docker build -t uno-q-edge-ai . && docker run --rm -p 5000:5000 uno-q-edge-ai

# 5. Preview GitHub Pages website locally
python3 -m http.server 8000 --directory docs
```

---

## Citation & License

> **Rajarshi Mondal** (`MT24MVD018`), *"Design and Implementation of a CNN Accelerator for Plant Health Detection on FPGA"*, M.Tech Dissertation, Centre for VLSI and Nanotechnology, Visvesvaraya National Institute of Technology (VNIT), Nagpur, 2026. Guided by **Prof. Sanjay B. Dhok**.

Released under the [MIT License](LICENSE).
