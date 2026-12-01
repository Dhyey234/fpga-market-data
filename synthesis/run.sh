#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/local-env.sh
mkdir -p build/synthesis
case "${1:-}" in
    synth|pnr)
        rm -f build/synthesis/pnr.json build/synthesis/pnr.log build/synthesis/mapped-sources.sha256
        yosys -Q -T -l build/synthesis/yosys.log -p 'read_verilog -sv rtl/*.sv; synth_ecp5 -top nanotrade -json build/synthesis/nanotrade.json; check -assert; tee -o build/synthesis/stat.json stat -json' >build/synthesis/synth-console.log
        yosys -V >build/synthesis/yosys.version
        sha256sum rtl/*.sv >build/synthesis/mapped-sources.sha256
        echo 'ECP5 mapped netlist and cell counts in build/synthesis'
        ;;
    *) echo 'Usage: synthesis/run.sh synth|pnr' >&2; exit 2 ;;
esac
if [[ "$1" == pnr ]]; then
    runner=nextpnr-ecp5
    if [[ "$(command -v nextpnr-ecp5)" == "$PWD/.tools/root/usr/bin/nextpnr-ecp5" ]]; then
        python3 synthesis/local_nextpnr.py
        runner=.tools/nextpnr-ecp5
    fi
    "$runner" --version >build/synthesis/nextpnr.version 2>&1
    "$runner" --25k --package CABGA256 --speed 6 --json build/synthesis/nanotrade.json \
        --out-of-context --threads 1 --freq 25 --seed 1 --timing-allow-fail \
        --report build/synthesis/pnr.json >build/synthesis/pnr.log 2>&1
    echo 'ECP5 out-of-context routing and timing report in build/synthesis/pnr.json'
fi
