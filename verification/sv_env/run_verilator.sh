#!/bin/bash
# run_verilator.sh -- Compile & run the verification environment under
#                     Verilator 5.032 with --assert --coverage.
#                     This is the PRIMARY coverage run (full 31-test plan):
#                     line/toggle code coverage + SVA assertions +
#                     cover-property functional coverage.
set -e
ENV="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$ENV/../.." && pwd)"
RUN="$ENV/run/verilator"
LOG_DIR="$ENV/logs"

mkdir -p "$RUN" "$LOG_DIR"
cd "$RUN"

# stage data files ($readmemh reads from CWD) -- full test plan
cp "$ENV/pixels_all.mem" .
cp "$ENV/testlist.mem" .
# DUT weight ROMs are loaded via $readmemh from CWD
cp "$REPO_ROOT/sim/weights/mem/"*.mem .

verilator --binary -j 4 \
    --assert --coverage --timing \
    -I"$ENV" \
    -Wno-fatal -Wno-BLKSEQ -Wno-CMPCONST -Wno-WIDTHTRUNC \
    --top-module tb_cnn_verify \
    -o cnn_verify_vl --Mdir obj_dir \
    "$ENV/cnn_top_industrial_sim.v" \
    "$ENV/cnn_memories.v" \
    "$ENV/fc1_weight_rom_industrial.v" \
    "$ENV/cnn_checker.sv" \
    "$ENV/cnn_sva_props.sv" \
    "$ENV/tb_cnn_verify.sv"

echo "[run_verilator] compilation OK, running full 31-test coverage simulation"
./obj_dir/cnn_verify_vl | tee "$LOG_DIR/verilator_sim.log"

echo "[run_verilator] reports in $RUN/{test_results.txt,functional_coverage.txt}"
echo "[run_verilator] code coverage data in $RUN/coverage.dat"
