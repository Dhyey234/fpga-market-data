#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/local-env.sh
mkdir -p build/synthesis
rm -f build/synthesis/sweep-sources.sha256
for design in small medium; do
    case "$design" in
        small) slots=4; levels=8; fifo=2 ;;
        medium) slots=16; levels=32; fifo=4 ;;
    esac
    output="build/synthesis/$design"
    yosys -Q -T -p "read_verilog -sv rtl/*.sv; chparam -set ORDER_SLOTS $slots -set PRICE_LEVELS $levels -set EVENT_FIFO_DEPTH $fifo nanotrade; synth_ecp5 -top nanotrade; check -assert; tee -o $output.json stat -json" >"$output.log"
    echo "$design. $slots order slots, $levels levels per side, FIFO depth $fifo"
done
sha256sum rtl/*.sv >build/synthesis/sweep-sources.sha256
