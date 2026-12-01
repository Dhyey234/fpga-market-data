#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for host_tool in apt-get dpkg-deb g++ make python3; do
    command -v "$host_tool" >/dev/null || { echo "Required host tool: $host_tool" >&2; exit 1; }
done
if [[ "$(dpkg --print-architecture)" != amd64 ]]; then
    echo "The pinned local package set targets amd64. Supply Verilator and FPGA tools in PATH." >&2
    exit 1
fi
mkdir -p .tools/debs .tools/root
cd .tools/debs
apt-get download verilator=5.032-1 yosys=0.52-2 yosys-abc=0.52-2 \
    nextpnr-ecp5=0.9-3 nextpnr-ecp5-chipdb=0.9-3 libtcl8.6 \
    libboost-iostreams1.90.0 libboost-program-options1.90.0 libboost-thread1.90.0
for package in ./*.deb; do
    dpkg-deb -x "$package" ../root
done
