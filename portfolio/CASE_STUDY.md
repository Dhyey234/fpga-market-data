# FPGA Market Data Processing Engine technical case study

FPGA Market Data Processing Engine is an offline implementation of the path from an exchange market-data update to a simulated order. Its engineering question is whether byte framing, order-book mutation, strategy, and risk can maintain fixed uncontended latency while absorbing bursts and preserving exact state.

![Architecture](architecture.svg)

## Data path and correctness

An eight-bit length-framed stream carries a subset of Nasdaq TotalView-ITCH 5.0. Supported frames normalize to one event format. The bounded associative ID table and directly indexed bid/ask banks make a replacement atomic, including at capacity. A BBO tree feeds a configurable strategy. A risk stage checks usable limits, timestamp spacing, and worst-case fill exposure before a local wire record can be emitted. The settlement ledger tracks full fills and cancels offline.

An independent C++ engine uses ordered price maps and a hashed ID table. It checks parse outcomes, book snapshots, risk decisions, ledger state, and all outbound bytes. Three seeded streams add 12,000 mixed frames. Directed standalone tests cover the parser, book, FIFO, and risk gate.

## Performance experiment

Overlapping decode with the next high length byte eliminated 9,999 input stall cycles on the 10,000-frame dense fixture. Total cycles fell from 380,012 to 370,013. The nominal last-byte-to-output distribution stayed fixed at six cycles. With periodic sink stalls on the same data, the FIFO filled and measured latency ranged from six to 651 cycles, with P99 at 399.

![Latency distribution](visuals/latency.svg)

The C++ replay measures per-frame batch runtime and the RTL simulation reports clock edges. Yosys maps the design to ECP5 resources and nextpnr estimates routed core timing. The audit reproduced the RTL counters and a 29.48 MHz routed ECP5 core estimate against a 25 MHz constraint. The routed bottleneck runs from a book quantity register into the strategy stage. The one-byte input still sets the dense profile’s event rate. [Benchmark data](benchmarks.json) · [Audit](../docs/AUDIT.md) · [Production design differences](../docs/ARCHITECTURE.md#bottlenecks-and-production-design)

## Résumé wording after independent reproduction

The following descriptions are appropriate once the owner has actually done the stated work.

- Reproduced an agent-assisted SystemVerilog ITCH replay pipeline and validated book snapshots, risk outcomes, and outbound order bytes against an independent C++ oracle on 12,000 fixed-seed randomized frames. [Regression evidence](../results/regression.csv)
- Measured six simulated cycles from final market-data byte to accepted order output and a 2.70% dense-replay throughput gain from decode overlap. Quantified periodic backpressure at P99 of 399 cycles. [RTL evidence](benchmarks.json)
- Reproduced Yosys synthesis and nextpnr out-of-context routing for an ECP5 core, compared memory and logic utilization across book capacities, and documented the routed critical path. [FPGA evidence and reproduction](../synthesis/README.md)

The project implementation and original measurements were generated with an engineering agent. The build runs on synthetic inputs and has no physical FPGA or live trading deployment.
