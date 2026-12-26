#!/bin/bash
#============================================================================
# run_coverification.sh
#
# One-shot coverification flow for cnn_top_industrial (senior verification).
#
# Stages:
#   [1/5] Golden model    : Q7.8 Python reference -> golden_expected.svh
#   [2/5] Icarus runtime  : portable self-checking TB, immediate assertions,
#                           functional-coverage bins  (runtime functional sim)
#   [3/5] Verilator run   : same TB + concurrent SVA bind file (--assert)
#   [4/5] Code coverage   : Verilator --coverage-line/--coverage-user +
#                           cov_summary.py report
#   [5/5] Sign-off summary: key lines from all logs
#
# Requirements: iverilog (>=11), verilator (>=5.0), python3 (numpy).
# Usage:        bash run_coverification.sh
#============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RTL_DIR="$REPO_ROOT/rtl/industrial_rolled"
MEM_DIR="$REPO_ROOT/sim/weights/mem"

IV_BUILD="$SCRIPT_DIR/build_iverilog"
VL_BUILD="$SCRIPT_DIR/build_verilator"
LOGS="$SCRIPT_DIR/logs"

mkdir -p "$LOGS" "$IV_BUILD/logs" "$VL_BUILD/logs"

header() { echo ""; echo "================ $* ================"; }

# ---------------------------------------------------------------- [1/5]
header "[1/5] GOLDEN MODEL (Q7.8 Python reference)"
if [ ! -f "$SCRIPT_DIR/golden_expected.svh" ]; then
    (cd "$SCRIPT_DIR" && python3 golden_gen.py) || exit 1
else
    echo "golden_expected.svh present - reuse (delete it to force regeneration)"
fi

# weight ROM files must be visible to the simulators' $readmemh
cp "$MEM_DIR/"*.mem "$IV_BUILD/"
cp "$SCRIPT_DIR/"*.mem "$IV_BUILD/"
cp "$MEM_DIR/"*.mem "$VL_BUILD/"
cp "$SCRIPT_DIR/"*.mem "$VL_BUILD/"

# ---------------------------------------------------------------- [2/5]
header "[2/5] ICARUS VERILOG RUNTIME SIMULATION (portable assertions)"
IV_TB="$SCRIPT_DIR/tb_cnn_top_coverification.sv"
IVERILOG=iverilog; VVP=vvp
command -v $IVERILOG >/dev/null 2>&1 || { echo "ERROR: iverilog not found in PATH"; exit 1; }

$IVERILOG -g2012 -DICARUS_SIM \
    -I"$SCRIPT_DIR" -o "$IV_BUILD/tb_cover.elf" \
    "$IV_TB" \
    "$RTL_DIR/cnn_top_industrial.v" \
    "$RTL_DIR/cnn_memories.v" \
    "$RTL_DIR/fc1_weight_rom_industrial.v" \
    || { echo "ERROR: iverilog compile failed"; exit 1; }
echo "iverilog compile OK"

( cd "$IV_BUILD" && $VVP tb_cover.elf > "$LOGS/iverilog_stdout.log" 2>&1 ; echo "vvp exit=$?" > "$LOGS/iverilog_exit.txt" )
echo "iverilog run complete -> $LOGS/iverilog_stdout.log (DUT debug prints included)"
echo "clean TB log          -> $LOGS/coverification_iverilog.log"

# ---------------------------------------------------------------- [3/5]
header "[3/5] VERILATOR RUN (concurrent SVA bind, --assert)"
VERILATOR=verilator
command -v $VERILATOR >/dev/null 2>&1 || { echo "ERROR: verilator not found in PATH"; exit 1; }

$VERILATOR --binary --assert --timing \
    --coverage-line --coverage-user \
    -Wno-fatal -j 4 \
    -o Vtb_cover --top-module tb_cnn_top_coverification \
    -I"$SCRIPT_DIR" --Mdir "$VL_BUILD/obj_dir" \
    "$SCRIPT_DIR/tb_cnn_top_coverification.sv" \
    "$SCRIPT_DIR/cnn_top_industrial_sva.sv" \
    "$RTL_DIR/cnn_top_industrial.v" \
    "$RTL_DIR/cnn_memories.v" \
    "$RTL_DIR/fc1_weight_rom_industrial.v" \
    || { echo "ERROR: verilator compile failed"; exit 1; }
echo "verilator compile OK"

( cd "$VL_BUILD" && ./obj_dir/Vtb_cover +verilator+error+limit+50 \
    > "$LOGS/verilator_stdout.log" 2>&1 ; echo "vvp exit=$?" > "$LOGS/verilator_exit.txt" )
echo "verilator run complete -> $LOGS/verilator_stdout.log"
echo "clean TB log           -> $LOGS/coverification_verilator.log"

# ---------------------------------------------------------------- [4/5]
header "[4/5] CODE COVERAGE (line + SVA user coverage)"
if [ -f "$VL_BUILD/coverage.dat" ]; then
    cp "$VL_BUILD/coverage.dat" "$LOGS/"
    python3 "$SCRIPT_DIR/cov_summary.py" "$LOGS/coverage.dat" "$LOGS/coverage_report.txt" \
        > /dev/null 2>&1 || python3 "$SCRIPT_DIR/cov_summary.py" "$LOGS/coverage.dat"
    echo "coverage report -> $LOGS/coverage_report.txt"
else
    echo "WARNING: coverage.dat not produced"
fi

# ---------------------------------------------------------------- [5/5]
header "[5/5] SIGN-OFF SUMMARY"
for f in "$LOGS/coverification_iverilog.log" "$LOGS/coverification_verilator.log"; do
    if [ -f "$f" ]; then
        echo "--- $(basename $f) : verdict lines ---"
        grep -E "FINAL VERDICT|tests passed|assertion failures|TOTAL:.*bins|MATCH SUCCESS|MISMATCH" "$f" | head -20
    fi
done
if [ -f "$LOGS/coverage_report.txt" ]; then
    echo "--- code coverage summary ---"
    grep -E "v_line|v_user|TOTAL" "$LOGS/coverage_report.txt"
fi
header "DONE - all artifacts under $LOGS"
