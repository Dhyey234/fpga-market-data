# Recorded evidence

- `metrics.json` contains the verified run summary, parameters, latency distributions, occupancy, CPU aggregates, build artifact hashes, and FPGA reports.
- `regression.csv` and `cpu-trials.csv` retain scenario counters and each CPU trial.
- `pipeline-sample.csv` retains the four on-wire orders from the waveform fixture.
- `parser-baseline.csv` retains the continuous, burst, and stalled traces from the verified pre-overlap implementation at commit `0cc8a41`.

Raw generated captures, full latency records, VCDs, and FPGA netlists are reproducible under `build/`. See [measurement methodology](../docs/BENCHMARKS.md) and [portfolio reproduction](../portfolio/REPRODUCE.md).
