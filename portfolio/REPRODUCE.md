# Reproduce the portfolio figures

Run from the NanoTrade repository root.

```sh
make setup
make lint test
make pnr
make sweep
make results
```

Use `make setup` on the pinned Ubuntu amd64 environment, or supply an equivalent toolchain in PATH. The final command reruns simulation and the single-process C++ benchmark, then writes charts, `benchmarks.json`, and compact evidence. Inspect `build/verification/pipeline.vcd` in a waveform viewer, `build/verification/latency.csv` for per-order stamps and `build/synthesis/pnr.json` for routed timing. [Full methodology](../docs/BENCHMARKS.md)
