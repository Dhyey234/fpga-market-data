# Reproduce the portfolio figures

Run offline from the repository root with compatible local tooling available. Two compilation workers are sufficient.

```sh
make -j2 JOBS=2 lint test
make -j2 JOBS=2 benchmark
make -j2 JOBS=2 pnr
make -j2 JOBS=2 results
```

Run `make -j2 JOBS=2 sweep` before `results` if you need to regenerate the alternate capacity mappings. The assembler reads source-matched synthesis and route artifacts from `build/synthesis/`. When those artifacts are already available, `make results` can reuse them. It reruns the simulation and CPU trial suite, then writes JSON, compact CSVs and SVGs. A clean workspace needs the tools installed or cached for offline execution.

Inspect `build/verification/pipeline.vcd` for waveforms, `build/verification/latency.csv` for per-order stamps, and `build/synthesis/pnr.json` for final routed timing. [Audit scope](../docs/AUDIT.md) · [Full measurement methodology](../docs/BENCHMARKS.md)
