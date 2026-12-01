# NanoTrade

NanoTrade is an offline FPGA-oriented market-data pipeline. It decodes binary Nasdaq ITCH 5.0 messages, reconstructs a bounded single-symbol limit order book, applies configurable signals and pre-trade checks, and emits simulated order records. The SystemVerilog implementation is checked cycle by cycle against an independent C++ engine.

![NanoTrade hardware architecture](portfolio/architecture.svg)

## Reproduce

```sh
make setup                      # local tooling for Ubuntu 26.04 amd64
make lint                       # Verilator lint with assertions
make test                       # module tests, differential replay, and VCD traces
make pnr                        # ECP5 synthesis, then out-of-context placement and routing
make sweep                      # optional capacity/resource experiment
make results                    # replay, CPU benchmark, JSON/CSV reports and SVGs
```

The core requires Python 3.11+, a C++20 compiler, GNU Make, and Verilator. FPGA tooling requires Yosys with ECP5 support and nextpnr-ecp5 with a device database. An installed compatible toolchain in `PATH` can substitute for setup. Use `JOBS=1` on a shared or memory-constrained host. Build artifacts, waveforms, fixtures, and tools are written beneath `build/` and `.tools/`. All captures are synthetic.

## Results

- The dense 10,000-frame RTL replay accepts **27.03 frames per 1,000 simulated cycles** and transmits 9,999 simulated orders.
- Continuous and burst-input replays deliver every authorized order **6 simulated cycles** after the final accepted payload byte. Periodic output stalls raise tick-to-order P99 to **399 cycles** and fill the four-entry FIFO.
- The parser overlaps decode with the first length byte of the next frame. The continuous profile improves from 380,012 to 370,013 cycles, a **2.70% throughput increase** for the same capture.
- Out-of-context ECP5 routing passes the 25 MHz target with a **29.48 MHz** estimated core frequency.
- The C++ replay, routed ECP5 estimate, and raw counter definitions are recorded with their measurement boundaries. [Benchmark report](docs/BENCHMARKS.md) · [Machine-readable results](results/metrics.json)

## Engineering notes

| Topic | Document |
| --- | --- |
| Requirements and interfaces | [Specification](docs/SPEC.md) · [Protocol and controls](docs/PROTOCOL.md) |
| Data path and implementation | [Architecture](docs/ARCHITECTURE.md) · [Order book](docs/ORDER_BOOK.md) |
| Validation and performance | [Verification](docs/VERIFICATION.md) · [Synthesis flow](synthesis/README.md) |
| Trade-offs and boundaries | [Design decisions](docs/DESIGN_DECISIONS.md) · [Limitations](docs/LIMITATIONS.md) · [Progress](docs/PROGRESS.md) |
| Study and portfolio | [Learning guide](docs/LEARNING_GUIDE.md) · [Interview preparation](docs/INTERVIEW_PREP.md) · [Portfolio](docs/PORTFOLIO.md) |

The project implementation and initial measurements were produced with an engineering agent. Hardware cycle results come from simulation. The FPGA flow produced implementation estimates for a core, with no physical FPGA execution or live exchange connection.
