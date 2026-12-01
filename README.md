# NanoTrade

NanoTrade is an offline FPGA-oriented market-data pipeline. It decodes binary Nasdaq ITCH 5.0 messages, reconstructs a bounded single-symbol limit order book, applies configurable signals and pre-trade checks, and emits simulated order records. An independent C++ engine checks book snapshots, risk decisions, ledger state, and outbound bytes at their corresponding simulation boundaries.

![NanoTrade hardware architecture](portfolio/architecture.svg)

## Reproduce offline

```sh
make -j2 JOBS=2 lint test       # assertions, module tests, differential replay, and VCD traces
make -j2 JOBS=2 benchmark       # CPU wall-clock trials and repeat simulation
make -j2 JOBS=2 pnr             # optional fresh ECP5 synthesis and out-of-context routing
make -j2 JOBS=2 results         # rerun benchmark and refresh compact JSON, CSV, and SVG evidence
```

The core requires Python 3.11+, a C++20 compiler, GNU Make, and Verilator. FPGA tooling requires Yosys with ECP5 support and nextpnr-ecp5 with a device database. Use the installed tools or the existing local tool cache for offline reproduction. The capacity sweep is optional and maps two alternate configurations. Use `-j1 JOBS=1` on a memory-constrained host. Build artifacts, waveforms, fixtures, and tools are written beneath `build/` and `.tools/`. All captures are synthetic.

## Audited baseline

- The dense 10,000-frame RTL replay accepts **27.03 frames per 1,000 simulated cycles** and transmits 9,999 simulated orders.
- Continuous and burst-input replays deliver every authorized order **6 simulated cycles** after the final accepted payload byte. Periodic output stalls raise tick-to-order P99 to **399 cycles** and fill the four-entry FIFO.
- The parser overlaps decode with the first length byte of the next frame. The continuous profile improves from 380,012 to 370,013 cycles, a **2.70% throughput increase** for the same capture.
- Out-of-context ECP5 routing passes the 25 MHz target with a **29.48 MHz** estimated core frequency. Yosys maps the default core to 7,480 LUT4s and 4,077 flip-flops.
- The C++ benchmark measured **69.75 ns per frame** at the median across in-memory replay trials on this WSL host. CPU timing is amortized across each trial. [Benchmark report](docs/BENCHMARKS.md) · [Machine-readable results](results/metrics.json)

## Engineering notes

| Topic | Document |
| --- | --- |
| Requirements and interfaces | [Specification](docs/SPEC.md) · [Protocol and controls](docs/PROTOCOL.md) |
| Data path and implementation | [Architecture](docs/ARCHITECTURE.md) · [Order book](docs/ORDER_BOOK.md) |
| Validation and performance | [Audit findings](docs/AUDIT.md) · [Verification](docs/VERIFICATION.md) · [Benchmarks](docs/BENCHMARKS.md) · [Synthesis flow](synthesis/README.md) |
| Trade-offs and boundaries | [Design decisions](docs/DESIGN_DECISIONS.md) · [Limitations](docs/LIMITATIONS.md) · [Progress](docs/PROGRESS.md) |
| Study and portfolio | [Learning guide](docs/LEARNING_GUIDE.md) · [Interview preparation](docs/INTERVIEW_PREP.md) · [Portfolio](docs/PORTFOLIO.md) · [Machine-readable export](portfolio/project.json) |

The project implementation and initial measurements were produced with an engineering agent. Hardware cycle results come from simulation. The FPGA flow produced implementation estimates for a core, with no physical FPGA execution or live exchange connection.
