# Progress and verification record

| Phase | Delivered evidence |
| --- | --- |
| Protocol and architecture | Nasdaq field map, replay envelope, message validation, control semantics, and pipeline design |
| Parser and independent model | Binary SystemVerilog decoder, synthetic fixture encoder, and separately implemented C++ decode and reference book |
| Hardware book | Parallel ID/duplicate lookup, atomic replacement, bounded two-sided levels, and BBO tree |
| Differential verification | Independent reference, directed module checks, three random seeds, backpressure, reset, and dynamic invariants |
| Signal and risk pipeline | Four strategies, fixed-point threshold, limit checks, authorization, encoder, fill/cancel accounting |
| Performance | RTL stamps and traffic profiles, CPU benchmark, overlap experiment, latency and throughput SVGs |
| FPGA implementation | ECP5 mapped netlist, structural verification, capacity sweep, and routed core report |
| Engineering handoff | Reproduction, documented boundaries, portfolio package, learning guide, and interview exercises |

The verified initial implementation is commit `0cc8a41`. It incurred one ingress bubble per completed nonempty frame. The follow-up overlaps decode with the high length byte of the next frame and rechecks the same workload. [Initial measurements](../results/parser-baseline.csv) · [Current measurements](../results/metrics.json)

A directed short-fill regression detected a side decode error in the internal retirement path. The verified baseline fixes the bit mapping. The current implementation retains side, quantity, and ID as typed fields through authorization so the ledger no longer depends on slices of the wire record.

Follow-on experiments are documented in [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md). The current tree contains the single-symbol offline baseline. Physical hardware, feed recovery, CDC, and board integration remain outside the measured scope.
