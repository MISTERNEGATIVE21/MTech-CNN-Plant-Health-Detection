# Vivado 2026.1 Implementation & Bitstream — `cnn_top_industrial` (ZedBoard)

Complete, timing-closed, DRC-clean **Vivado 2026.1** synthesis, placement, routing, bitstream generation, and `xsim` behavioral verification for the exact rolled industrial CNN DUT (`cnn_top_industrial`) targeting **Digilent ZedBoard (`xc7z020clg484-1`)**.

<p align="center">
  <img src="outputs/rtl_synthesized_schematic.png" width="49%" alt="Vivado 2026.1 Synthesized RTL Hierarchy & Netlist Schematic" />
  <img src="outputs/rtl_synthesized_placement.png" width="49%" alt="Vivado 2026.1 Post-Route Zynq-7020 Placement Map" />
</p>

---

## Final Implementation Summary

| Metric | Result | Utilization / Status |
| --- | ---: | --- |
| **Target Board / Part** | `xc7z020clg484-1` | Digilent ZedBoard |
| **Bitstream File** | `outputs/cnn_industrial_zedboard.bit` | **1.8 MB** (compressed), **0 DRC errors** |
| **Routing Status** | `3,446 / 3,446` routable nets | **0 routing errors** |
| **Slice LUTs** | **`1,480`** / `53,200` | `2.78%` |
| **Slice FFs** | **`1,739`** / `106,400` | `1.63%` |
| **Block RAM (`RAMB36E1`)** | **`102`** / `140` | `72.86%` (**0 black boxes**, all weights initialized) |
| **DSP48E1 Blocks** | **`7`** / `220` | `3.18%` |
| **Timing — `sys_clk_pin` (100 MHz)** | `WNS = +8.169 ns`, `WHS = +0.509 ns` | **MET** (`0` failing endpoints) |
| **Timing — `cnn_clk_gen` (25 MHz)** | `WNS = +3.479 ns`, `WHS = +0.082 ns` | **MET** (`0 / 7,368` failing endpoints) |
| **On-Chip Power** | **`0.149 W` total** | `0.037 W` dynamic + `0.112 W` static |
| **Inference Latency** | `2,339,011` cycles | `93.56 ms @ 25 MHz` (~10.7 FPS) |
| **Vivado `xsim` Verification** | **4 / 4 PASS (bit-exact)** | `75,412,092` assertions, `0` failures |

---

## Key Engineering Choices

1. **Zero-Replication 4-Bank BRAM36 Architecture (`cnn_memories_fpga.v`)**:
   - `conv1_out` (`64×64×8`) and `conv2_out` (`32×32×16`) require 4 simultaneous reads per `2×2` MaxPool window.
   - Banking disjointly by `{row_lsb, col_lsb}` maps each pool tap to its own BRAM bank with **zero memory duplication** (`16` + `8` BRAM36 instead of `64` + `32`), fitting comfortably inside Zynq-7020 (`102/140` BRAM36).
2. **`negedge clk` Synchronous BRAM Reads**:
   - Preserves the exact `0`-extra-cycle read contract of `cnn_top_industrial` (`2,339,011` cycles unchanged, verified bit-exact in `xsim` vs Verilator `5.054` and Icarus Verilog) while inferring real `RAMB36E1` primitives.
   - At `50 MHz` (`10 ns` half-cycle budget), `WNS` was `-5.660 ns`; dividing `100 MHz` by `4` to `25 MHz` (`20 ns` half-cycle) closes timing cleanly at **`WNS = +3.479 ns`**.
3. **ZedBoard Pinout Fixes (`zedboard_industrial.xdc`)**:
   - Moved `uart_rx`/`uart_tx` from invalid `Y4` (`LVCMOS18` conflict) / `V2` (PS MIO pad) in the legacy `zedboard.xdc` to valid Bank 13 `3.3V` Pmod JA pins **`Y11`** / **`AA11`**.
   - Removed the unsupported Zynq `BITSTREAM.CONFIG.CONFIGRATE` property.
4. **Weight Initialization (`cnn_top_industrial_fpga.v` & `fc1_weight_rom_fpga.v`)**:
   - Removed `// synopsys translate_off` pragmas around the `$readmemh` blocks so all 263,730 trained Q1.7 weights & Q7.8 biases are baked directly into the FPGA bitstream.

---

## Folder Contents

```text
fpga/vivado_dut/
├── README.md                          # This file
├── build_zedboard_bitstream.tcl       # Reproducible Vivado 2026.1 non-project build script
├── cnn_industrial_zedboard_top.v      # ZedBoard wrapper (100->25 MHz, UART 115200, LEDs, buttons)
├── cnn_top_industrial_fpga.v          # DUT with active weight/bias $readmemh initialization
├── cnn_memories_fpga.v                # 4-bank negedge-clk BRAM36 activation wrappers
├── fc1_weight_rom_fpga.v              # 262,144x8b BRAM36 ROM wrapper
├── zedboard_industrial.xdc            # Fixed ZedBoard xc7z020-1clg484 constraints
└── outputs/
    ├── cnn_industrial_zedboard.bit    # Final compressed ZedBoard bitstream (1.8 MB)
    ├── post_synth.dcp / post_route.dcp# Vivado design checkpoints
    ├── impl_utilization.rpt           # Post-route hierarchical utilization
    ├── impl_timing.rpt                # Post-route timing summary (WNS +3.479 ns)
    ├── impl_power.rpt                 # Post-route power report (0.149 W)
    ├── impl_drc.rpt                   # Post-route DRC (0 errors)
    ├── impl_route_status.rpt          # Route status (3,446/3,446 routed)
    ├── impl_clock_util.rpt            # Clock tree utilization
    ├── synth_{utilization,timing}.rpt # Post-synth reports
    ├── ooc_blackbox_*.rpt             # Baseline OOC synth (unmodified translate_off RTL)
    ├── vivado_build.log               # Full Vivado 2026.1 build log
    ├── xsim_orig_dut_verify.log       # xsim check of original DUT (4/4 PASS)
    └── xsim_fpga_bram_verify.log      # xsim check of 4-bank BRAM wrappers (4/4 PASS)
```

---

## How to Rebuild

```bash
source /path/to/Vivado/2026.1/settings64.sh
cd fpga/vivado_dut
vivado -mode batch -nojournal -log outputs/vivado_build.log -source build_zedboard_bitstream.tcl
```

## ZedBoard Pin Mapping

| Signal | Pin | I/O Standard | Function |
| --- | --- | --- | --- |
| `sys_clk` | `Y9` | `LVCMOS33` | 100 MHz GCLK (÷4 → 25 MHz `cnn_clk`) |
| `btn_reset` | `T18` | `LVCMOS18` | Active-high reset (`BTNU`) |
| `btn_start` | `P16` | `LVCMOS18` | Manual start inference (`BTNC`) |
| `uart_rx` / `uart_tx` | `Y11` / `AA11` | `LVCMOS33` | 115200-baud UART (Pmod JA1/JA2): 2B LE/pixel, 1B class reply |
| `led_status` | `T22` | `LVCMOS33` | `LD0` — heartbeat (faster while busy) |
| `led_result[3:0]` | `T21,U22,U21,V22` | `LVCMOS33` | `LD1` Unhealthy, `LD2` Healthy, `LD3` Done, `LD4` Frame Ready |
| `led_conf[3:0]` | `W22,U19,U14,V14` | `LVCMOS33` | `LD5–LD8` — `|score_0 - score_1|` confidence bar |
