# FPGA Market Data Processing Engine

FPGA Market Data Processing Engine is an offline FPGA-oriented market-data pipeline. It decodes binary Nasdaq ITCH 5.0 messages, reconstructs a bounded single-symbol limit order book, applies configurable signals and pre-trade checks, and emits simulated order records. An independent C++ engine checks book snapshots, risk decisions, ledger state, and outbound bytes at their corresponding simulation boundaries.

![FPGA Market Data Processing Engine hardware architecture](portfolio/architecture.svg)

The parser decodes a framed payload, the book updates bounded per-symbol state, and the signal/risk pipeline decides whether to emit a local order record. Ready/valid links and a small output FIFO propagate sink stalls upstream. [Architecture](docs/ARCHITECTURE.md) · [Local wire and control interfaces](docs/PROTOCOL.md)

## Quick start

Install GNU Make, Python 3.11+, a C++20 compiler and Verilator. Ubuntu 26.04 x86-64 provides a tested Verilator 5.032 package.

```sh
sudo apt-get install make g++ python3 verilator
make JOBS=2 lint test
```

The run generates synthetic fixtures locally and compares RTL with the C++ reference. Outputs go under `build/`. Optional `make setup` extracts the pinned Ubuntu amd64 simulation and FPGA packages under `.tools/`. It expects the documented Yosys, nextpnr, Boost and Tcl package set for that release.

## Regenerate benchmark and FPGA reports

```sh
make JOBS=2 benchmark          # CPU wall-clock trials and repeat simulation
make JOBS=2 pnr                # optional ECP5 synthesis and out-of-context routing
make JOBS=2 results            # regenerates tracked JSON, CSV and SVG evidence
```

The core requires Python 3.11+, a C++20 compiler, GNU Make, and Verilator. FPGA tooling requires Yosys with ECP5 support and nextpnr-ecp5 with a device database. Use the installed tools or the existing local tool cache for offline reproduction. The capacity sweep is optional and maps two alternate configurations. Use `JOBS=1` on a memory-constrained host. Build artifacts, waveforms, fixtures, and tools are written beneath `build/` and `.tools/`. All captures are synthetic.

## Audited baseline

- The dense 10,000-frame RTL replay accepts **27.03 frames per 1,000 simulated cycles** and transmits 9,999 simulated orders.
- In the dense 10,000-frame replay, P99 from the first accepted length byte / final accepted payload byte to order transfer is **42 / 6 simulated cycles**. Under periodic sink stalls the corresponding P99s are **435 / 399 cycles** and the four-entry FIFO fills. These intervals depend on traffic and receiver readiness.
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

The project implementation and initial measurements were produced with an engineering agent. [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [Release notes](CHANGELOG.md) Hardware cycle results come from simulation. The FPGA flow produced implementation estimates for a core, with no physical FPGA execution or live exchange connection.
