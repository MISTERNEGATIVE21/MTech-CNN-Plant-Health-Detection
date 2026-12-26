#!/bin/bash
#============================================================================
# run_verilator.sh - Full coverage-driven regression for cnn_top_industrial
#
# Stages:
#   1. baseline : repo's original tb_cnn_top_industrial.v (2 tests, no SVA,
#                 no coverage instrumentation) with Verilator --coverage
#                 -> code-coverage BEFORE the new verification environment
#   2. main     : new SV regression (tb_cnn_sv + bound SVA checker),
#                 21 manifest tests, --coverage --assert
#                 -> code coverage AFTER + functional coverage bins
#   3. wave     : single-test FST wave capture (+WAVE)
#
# Usage: ./run_verilator.sh [stage]   (default: all)
#============================================================================
set -e

SIM_DIR="$(cd "$(dirname "$0")" && pwd)"
PKG_DIR="$(cd "$SIM_DIR/.." && pwd)"
REPO="$(cd "$SIM_DIR/../../.." && pwd)"
WORK="$SIM_DIR/work"

STAGE="${1:-all}"

# ---------------------------------------------------------------- stage setup
setup_work() {
    mkdir -p "$WORK/stim"
    cp "$SIM_DIR"/stim/stim_*.mem "$WORK/stim/" 2>/dev/null || true
    cp "$SIM_DIR"/stim/tests.lst "$WORK/" 2>/dev/null || true
    # DUT $readmemh uses CWD-relative paths -> weight mem files live here
    cp "$REPO"/sim/weights/mem/*.mem "$WORK/" 2>/dev/null || true
}

run_stage_baseline() {
    echo "=== [1/3] BASELINE: original TB, code coverage BEFORE ==="
    local B="$WORK/baseline"
    rm -rf "$B"; mkdir -p "$B/run" "$WORK/test_data/sim_data"
    cp "$REPO"/sim/weights/mem/*.mem "$B/run/"
    cp "$REPO"/sim/test_data/sim_data/test_healthy_0.txt "$WORK/test_data/sim_data/"
    cp "$REPO"/sim/test_data/sim_data/test_unhealthy_0.txt "$WORK/test_data/sim_data/"
    cd "$B/run"
    verilator --binary --timing --coverage -j 4 -Wno-fatal \
        --top-module tb_cnn_top_industrial \
        -CFLAGS "-O2" \
        "$REPO/rtl/industrial_rolled/cnn_top_industrial.v" \
        "$REPO/rtl/industrial_rolled/cnn_memories.v" \
        "$REPO/rtl/industrial_rolled/fc1_weight_rom_industrial.v" \
        "$REPO/sim/industrial_tb/tb_cnn_top_industrial.v" \
        -o baseline_sim 2>&1 | tail -3
    ./obj_dir/baseline_sim +verilator+coverage+file+coverage_base.dat \
        > "$PKG_DIR/results/baseline_sim.log" 2>&1 || true
    grep -E "SCOREBOARD|MATCH|STATUS" "$PKG_DIR/results/baseline_sim.log" | tail -8 || true
    cp coverage_base.dat "$WORK/coverage_base_merged.dat"
    echo "baseline coverage data: $WORK/coverage_base_merged.dat"
}

run_stage_main() {
    echo "=== [2/3] MAIN: SV regression with SVA checker + functional coverage ==="
    setup_work
    cd "$WORK"
    verilator --binary --timing --assert --coverage -j 4 -Wno-fatal \
        --top-module tb_cnn_sv \
        -CFLAGS "-O2" \
        "$REPO/rtl/industrial_rolled/cnn_top_industrial.v" \
        "$REPO/rtl/industrial_rolled/cnn_memories.v" \
        "$REPO/rtl/industrial_rolled/fc1_weight_rom_industrial.v" \
        "$PKG_DIR/tb/tb_cnn_sv.sv" \
        "$PKG_DIR/tb/cnn_checker.sv" \
        "$PKG_DIR/tb/bind_cnn_checker.sv" \
        -o cnn_reg_sim 2>&1 | tail -5
    ./obj_dir/cnn_reg_sim +TESTS=tests.lst \
        > "$PKG_DIR/results/main_regression.log" 2>&1 || true
    grep -E "RESULT_LINE|PASS|FAIL|SCOREBOARD|CHK_ASSERT_ERRORS" "$PKG_DIR/results/main_regression.log" | tail -40
    cp coverage.dat "$PKG_DIR/results/coverage_main.dat"
    echo "main coverage data: $PKG_DIR/results/coverage_main.dat"
}

run_stage_wave() {
    echo "=== [3/3] WAVE: runtime simulation trace (FST) ==="
    setup_work
    cd "$WORK"
    if [ ! -f obj_dir_wav/cnn_wave_sim ]; then
        verilator --binary --timing --assert -j 4 -Wno-fatal --trace-fst \
            --top-module tb_cnn_sv -Mdir obj_dir_wav \
            -CFLAGS "-O2" \
            "$REPO/rtl/industrial_rolled/cnn_top_industrial.v" \
            "$REPO/rtl/industrial_rolled/cnn_memories.v" \
            "$REPO/rtl/industrial_rolled/fc1_weight_rom_industrial.v" \
            "$PKG_DIR/tb/tb_cnn_sv.sv" \
            "$PKG_DIR/tb/cnn_checker.sv" \
            "$PKG_DIR/tb/bind_cnn_checker.sv" \
            -o cnn_wave_sim 2>&1 | tail -3
    fi
    printf "10 0 0 134 -154\n" > tests_wave.lst
    ./obj_dir_wav/cnn_wave_sim +TESTS=tests_wave.lst +WAVE \
        > "$PKG_DIR/results/wave_run.log" 2>&1 || true
    if [ -f wave.fst ]; then
        mv wave.fst "$PKG_DIR/results/wave_inference.fst"
        gzip -f "$PKG_DIR/results/wave_inference.fst"
        echo "wave: $PKG_DIR/results/wave_inference.fst.gz ($(du -h "$PKG_DIR/results/wave_inference.fst.gz" | cut -f1))"
    fi
    grep -E "RESULT_LINE|PASS|FAIL" "$PKG_DIR/results/wave_run.log" | tail -3
}

run_stage_fault() {
    echo "=== [4] FAULT-INJECTION: FSM corruption + recovery (covers RTL default branch) ==="
    setup_work
    cd "$WORK"
    printf '0 4 0 622 325\n' > tests_fault.lst
    ./obj_dir/cnn_reg_sim +TESTS=tests_fault.lst \
        > "$PKG_DIR/results/fault_injection.log" 2>&1 || true
    grep -E "RESULT_LINE|CHK_ASSERT_ERRORS|SCOREBOARD-FAIL" "$PKG_DIR/results/fault_injection.log" | tail -5
    cp coverage.dat "$PKG_DIR/results/coverage_fault.dat"
}

run_stage_merge() {
    echo "=== [5] MERGE coverage (main + fault) ==="
    verilator_coverage --write "$WORK/coverage_all.dat" \
        "$PKG_DIR/results/coverage_main.dat" "$PKG_DIR/results/coverage_fault.dat"
    cp "$WORK/coverage_all.dat" "$PKG_DIR/results/coverage_all.dat"
    echo "merged: $PKG_DIR/results/coverage_all.dat"
}

case "$STAGE" in
    baseline) run_stage_baseline ;;
    main)     run_stage_main ;;
    wave)     run_stage_wave ;;
    fault)    run_stage_fault ;;
    merge)    run_stage_merge ;;
    all)      run_stage_baseline; run_stage_main; run_stage_fault; run_stage_merge; run_stage_wave ;;
    *) echo "usage: $0 [baseline|main|wave|all]"; exit 1 ;;
esac
echo "DONE stage=$STAGE"
