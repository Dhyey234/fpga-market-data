# Verification

Run `make -j2 JOBS=2 lint test`. Both the unit testbench and integration harness run with Verilator assertions enabled. The builds use at most two compilation jobs by default.

| Layer | What is checked |
| --- | --- |
| Parser module | Big-endian ID and timestamp, exact framing latency, state and output under decoder backpressure |
| Book module | One order slot, a non-power-of-two ladder, maximum shares, stable snapshot, full-book replace, oversize execution, full cancellation |
| Risk module | Inclusive quantity, position and price bounds, wire byte fields, kill with an already authorized record, negative fill, bad/duplicate retire, ID wrap exhaustion |
| FIFO module | Non-power-of-two depth, full stall, simultaneous push and pop, wrap, drain |
| Differential replay | Parser outcome counts, event order and timestamp, decision status, BBO flags and prices, BBO quantities, spread, occupancy, candidate outcomes, all 20 output bytes, filled position, outstanding count |
| Reset integration | Abandon a partial frame, flush a pending output, clear counters and book, then replay successfully |
| Random traffic | Seeds 101, 202, and 303, each with 4,000 frames covering mixed types, missing IDs, malformed frames, filters and crossing |
| Flow control | 10,000-frame replacement-heavy capture with continuous ingress, periodic source gaps, and periodic sink stalls. The stalled case must fill the FIFO and stall both interfaces. |

The recorded run covers 29 differential scenarios, with a separate reset recovery run. The C++ oracle uses an independent span decoder, a hash map of orders, and ordered maps for side aggregates. It parses fixtures independently and queues expected events. The testbench takes RTL handshakes as observation points. The expected model advances on those points, and compares result data and ordered outbound decisions. Finite drain, exact directed outcome counts, and redundant RTL counters detect drops and extra outputs. Risk retirement is modeled against the previous ledger, so coincident events use the same edge semantics. The harness tests static register configurations per replay. The standalone risk test covers a policy change while a record is pending.

RTL assertions check stable input and output across stalls, FIFO and ledger bounds, authorization accounting, order uniqueness and size, and aggregate agreement at every configured level. These are dynamic properties checked on exercised traces. Tests compare all price levels through invariants and compare top-of-book outputs through the oracle.

Artifacts under `build/verification/`

- `scenarios.csv` captures pass-case counters, workload sizes, occupancy peaks, and outcome coverage.
- `latency.csv` records each transmitted order with six internal edge stamps and the transfer edge.
- `pipeline.vcd` and `reset.vcd` capture the nominal pipeline and reset recovery. The checked-in waveform SVG renders digital transitions from the VCD.
- `results/regression.csv`, `results/metrics.json`, and `results/pipeline-sample.csv` are compact evidence exported by `make results`.

Read [BENCHMARKS.md](BENCHMARKS.md) for traffic and measurement definitions. The scoreboard has no dependence on FPGA timing estimates.
