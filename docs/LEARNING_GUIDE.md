# Learning FPGA Market Data Processing Engine from the clock edge up

Follow two add messages in `build/vectors/wave.itch`. The first makes a bid; the second makes an ask and enables a two-sided signal. Run `make test`, load `build/verification/pipeline.vcd` in a waveform viewer, and correlate it with the `wave` rows in `latency.csv`. Use the `cycles` bus as the edge number.

## Logic, registers, and timing

Combinational gates continuously calculate the function of their current inputs. A flip-flop captures its input on a clock edge and holds the result until the next edge. On FPGAs, lookup tables implement small Boolean functions, carry chains implement arithmetic, distributed RAM can reuse LUT fabric for storage, block RAM provides deeper dedicated storage, and DSP blocks implement multipliers efficiently. In SystemVerilog, `always @*` computes present values, while `always @(posedge clk)` with nonblocking assignments models synchronous state. In the book, the decision and quantity deltas settle before the edge that commits the mutation.

A clock period must accommodate launch clock-to-output, logic and routing, destination setup, and timing margins. Static timing analysis walks register paths under a model of the target. Placement and routing affect delay because the design has finite switch and wire resources. Read the reported worst path, identify which functional stage owns it, and inspect logic versus routing. A new pipeline register can improve achievable frequency while adding latency in cycles. Report both before drawing conclusions.

## Exchange mechanics and binary data

An exchange maintains resting limit orders and matches eligible incoming instructions. Best bid is the maximum resting bid and best ask is the minimum resting ask. Their difference is the spread when the market is unlocked and uncrossed. Order-by-order feed messages identify individual resting orders; an aggregated price ladder reports total size per price. FPGA Market Data Processing Engine uses the IDs for modifications and the aggregates for signals. It reconstructs visible quantities from a replay. It does not implement matching priority or exchange state.

Open [PROTOCOL.md](PROTOCOL.md) and manually decode the test fixture. The first two bytes say how many bytes to consume next. The common ITCH timestamp is a 48-bit unsigned network-order integer. The price in a C execution is the execution price. Resting quantity is deducted at the stored display price. On U, the old reference ceases to exist and the existing side belongs to the new reference.

## Elastic pipelines and determinism

A producer presents valid whenever it has a token and keeps the token stable until the transfer edge. A consumer presents ready when it can accept. The event FIFO queues tokens during short output stalls. If every holding stage fills, ready propagates all the way to ingress. A full FIFO may pop and push on the same edge. Draw read pointer, write pointer, and count for a depth-3 FIFO during this event. Check that count stays constant and the prior head is the transferred word.

Per-frame service latency and sustained throughput are different. Observe six cycles from the terminal byte to a ready sink in the nominal design and a much longer frame data interval on the eight-bit ingress. Use the instrumented stages to explain which wait moves each timestamp under backpressure. The exchange timestamp travels as payload. The simulated cycle timestamp measures local progress.

## Numerical representation and risk

An integer price of 1,000,012 represents 100.0012 in quote currency. The fixed-point imbalance threshold `64/256` equals 0.25. For a bid quantity of five and ask quantity of three, the absolute difference is two and the sum is eight. The comparison `2 × 256 >= 8 × 64` holds at equality. For two maximum 32-bit shares at one price, the aggregate requires at least 33 bits. Sign extension matters when combining filled position with unsigned quantities.

Sketch the exposure interval after a buy and sell are both outstanding. Starting flat with a buy of three and a sell of four, any fill subset yields extremes −4 and +3. A net of −1 hides both extremes. Follow the ledger reservations through a fill and a cancel. Authorization reserves a single holding slot until transfer, then shares move to the ledger. Completing a sell lowers settled position and releases its sell-side reservation.

## Why these structures were chosen

- The fixed input envelope determines frame boundaries independent of inside fields. A bounded capture buffer permits direct bit slicing and the length counter drains oversized payloads.
- An associative slot array gives parallel ID checks and atomic replacement for a small book. The price window reduces the level lookup to a subtract and bounds test. The BBO tree makes priority selection logarithmic in level count.
- Registered transfer ownership makes stalled data stable. The separate FIFO absorbs changes in downstream service. A registered risk output prevents two candidates from spending the same outstanding capacity.
- Fixed-point cross multiplication gives exact comparisons for the chosen representation. A typed C++ map independently tests the RTL's aggregate and BBO behavior.
- RTL edge counters measure pipeline timing. CPU wall time, Yosys cell counts, and nextpnr route-derived frequency answer different engineering questions.

Read [ORDER_BOOK.md](ORDER_BOOK.md) for the BRAM and hash trade-offs, [ARCHITECTURE.md](ARCHITECTURE.md) for stage ownership, and [BENCHMARKS.md](BENCHMARKS.md) for the measurement definitions.

## Lab 1 — Trace a real token

1. Run `make -j2 JOBS=2 lint test`. Open the `wave` rows in `build/verification/latency.csv` and set a waveform cursor at cycle 89 in `build/verification/pipeline.vcd`.
2. Follow the first order through edges 89, 90, 91, 92, 93, 94, and 95. Match each edge to a transfer or register update. Edge 91 is the FIFO write, so it has no separate stamp in the latency CSV.
3. Subtract the first length-byte edge (48) and the final payload edge (89) from the transmit edge (95). Explain the 47-cycle and six-cycle answers. Use order 2 to see how a 37-byte framed replacement gives 42 and six cycles.

[Annotated timing diagram](../assets/timing.svg) · [Waveform](../assets/waveform.svg) · [Sample cycle stamps](../results/pipeline-sample.csv)

## Lab 2 — Explain where the time went

1. In `build/verification/scenarios.csv`, verify that dense and stalled accept the same bytes and send the same 9,999 orders. Calculate `(10,000 / 370,013) × 1,000` frames per 1,000 cycles for dense and compare with stalled. Explain why the nominal six-cycle latency cannot be used to infer one order every six cycles.
2. Use the latency rows to recompute stalled P99. Sort `transmit - last` and select the 9,900th value in the 9,999-sample list. Check that the four-entry FIFO peaked at capacity and explain why input could still advance during parts of the sink stall.
3. Read `build/synthesis/pnr.json` after a routed run. Compare the `clk` constraint and achieved frequency, and sum the critical path's routing contributions. Compare that sum to the full path delay. Separately calculate the CPU median from per-trial elapsed time divided by 100,000 frames.

[Measurement methods](BENCHMARKS.md) · [Backpressure and production constraints](ARCHITECTURE.md#bottlenecks-and-production-design)
