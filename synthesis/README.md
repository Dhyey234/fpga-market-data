# ECP5 tool flow

Run `make synth` for a technology-mapped Yosys JSON netlist and cell report. Run `make pnr` for synthesis followed by placement and routing in nextpnr. Run `make sweep` to map two other book/FIFO configurations with the same ECP5 synthesis pass. The scripts write under `build/synthesis/`.

The routed target is Lattice LFE5U-25F, package CABGA256, speed grade 6. The run uses a 25 MHz target clock, seed 1, one thread and out-of-context mode. The top exposes instrumentation and has no board pin or external timing constraints. The frequency estimate covers the routed core clock domain. nextpnr can retain a report if timing misses the requested clock. Read the reported achieved value and constraint to confirm closure.

`make setup` uses pinned Ubuntu package builds and extracts them locally. The packaged nextpnr expects an absolute system database path. The runner makes a repository-local copy of the executable with just the embedded database path relocated, and verifies that the original path is present exactly once. The package and chip database remain unmodified. An installed nextpnr in `PATH` can be used when the local package directory is absent.

| File | Evidence |
| --- | --- |
| `nanotrade.json` | Default Yosys-mapped technology netlist |
| `stat.json` and `yosys.log` | Mapped cells and structural checks |
| `pnr.json` and `pnr.log` | Routed resource usage, critical paths, and clock timing |
| `small.json` and `medium.json` | Alternate capacity cell counts |
