#!/bin/bash
# run_icarus.sh -- Compile & run the portable verification environment
#                  under Icarus Verilog 12 (bit-exact confirmation subset).
set -e
ENV="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$ENV/../.." && pwd)"
RUN="$ENV/run/icarus"
LOG_DIR="$ENV/logs"

mkdir -p "$RUN" "$LOG_DIR"
cd "$RUN"

# stage data files ($readmemh reads from CWD) -- Icarus uses the subset
cp "$ENV/pixels_icarus.mem" pixels_all.mem
cp "$ENV/testlist_icarus.mem" testlist.mem
# DUT weight ROMs are loaded via $readmemh from CWD
cp "$REPO_ROOT/sim/weights/mem/"*.mem .

iverilog -g2012 \
    -o cnn_verify_iv \
    -I "$ENV" \
    "$ENV/cnn_top_industrial_sim.v" \
    "$ENV/cnn_memories.v" \
    "$ENV/fc1_weight_rom_industrial.v" \
    "$ENV/cnn_checker.sv" \
    "$ENV/tb_cnn_verify.sv"

echo "[run_icarus] compilation OK, running simulation (7-test subset)"
vvp cnn_verify_iv +LAT_ADJ=1 | tee "$LOG_DIR/icarus_sim.log"

echo "[run_icarus] reports in $RUN/{test_results.txt,functional_coverage.txt}"
