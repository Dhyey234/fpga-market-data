# FPGA Market Data Processing Engine interview preparation

The implementation was generated with an engineering agent. Use these questions to build and demonstrate independent understanding. Reproduce the baseline and complete an exercise yourself before discussing personal contributions.

### How does the RTL guarantee an atomic replacement when the book is full?

The original live slot is the allocation. A parallel lookup validates the old ID and detects a collision with the new ID. Bounds and quantity checks run before any next-state writes. On success, the commit edge overwrites the slot, subtracts the original quantity from its level, and adds the new quantity at the replacement level. A same-level replacement folds both operations into a single write. On failure, no slot or level changes. Live count stays constant for both successful and unsuccessful replacements.

### What combinational paths would become costly if capacity increased 16×?

The ID search compares two 64-bit references across all live slots, then selects an old slot and muxes its metadata. The selected level feeds aggregate memory reads, subtract/add logic, and the next-state fanout. BBO occupancy uses a balanced tree but still has a quantity mux and downstream arithmetic. Moving slots to BRAM limits ports and adds synchronous read latency. Bounded hashing, forwarding, and lane ownership become central. Measure small parameter sweeps before picking an optimization.

### What fires when valid remains high for four stalled cycles and ready pulses once?

Exactly one transfer occurs at the intersection of ready and valid. A source that advances on valid alone loses the unaccepted words. A destination that counts ready alone invents work on idle cycles. In this design, stalled output retains the exact encoded bytes and timing tags. The top assertions check that stability and the accounting identity between authorized, transmitted, and pending records.

### Can a fill make a previously safe authorization unsafe?

With fixed risk limits and full fills in a single session, each open buy is included in the worst-case high endpoint and each open sell in the low endpoint. Settling a buy shifts position up and removes its buy reservation, preserving the prior high endpoint. It raises the low endpoint, which remains within the approved interval. A sell is symmetric. A controls update can change the permitted interval after authorization, and same-edge evaluation conservatively uses the old ledger.

### How can unsigned arithmetic break signed position checks?

SystemVerilog expression signedness depends on its operands. If a negative position becomes unsigned before comparison, it can look like a large positive value. The gate extends position and zero-extends share magnitudes before converting them to signed arithmetic. Use the short-fill fixture and directly inspect the 33-bit position. In C++, promote to a wide signed type before negating shares.

### Where can the C++ model accidentally copy an RTL bug?

If it reused the same byte shifts, slot search, or register paths, an error could appear in both outputs. The model parses spans by offsets and uses a hash map for IDs plus ordered maps for aggregates. Directed big-endian, same-level replacement, strongly negative fill, and duplicate cases provide explicit checks on expected outcomes. Differential tests still share the written protocol interpretation, so literal expected values and specification review matter.

### How would you ingest MoldUDP64, including dropped packets?

Add framing and sequence handling before ITCH normalization. Validate lengths before indexing, track session and next sequence, and classify duplicate, new, and gapped packets. A gap can break book completeness even when local invariants hold. A recovery owner must replay the missing sequence or rebuild from a snapshot and resume at a known boundary. For independent network and book clocks, pass payload and metadata through a CDC-safe asynchronous FIFO.

### How would you interpret a six-cycle result at 200 MHz?

The arithmetic would yield 30 ns under an explicit 200 MHz assumption. That hypothesis says nothing about whether the current logic can route at 200 MHz. The result also starts on the final payload byte and ends at the simulated sink handshake. A physical test would require clock and board setup, a defined transport arrival timestamp, a calibrated measurement point, and repeatable traffic.

### What benchmark could distinguish CPU parsing from map overhead?

Use the same capture bytes and run variants that decode only, decode with book application, and execute the full encode/settlement path. Count and checksum results to avoid dead-code elimination. Validate boundaries before timing, pin the process if permitted, report compiler and trials, and compare profiles across book occupancy and operation distribution. Keep the original whole-engine benchmark for the end-to-end comparison.

### What makes an ingress width change harder than replacing 8 with 64?

Messages and two-byte lengths are not generally aligned to beats. A beat can contain the end of one frame, all of a short envelope, and the start of another. Lane validity, parsing state, and output capacity must be defined for partial and cross-boundary beats. A buffered gearbox can decouple the external width from parsing, but the inner processing rate still determines sustained throughput.

## Independent exercises

1. Write a Python script that hand-decodes the first two frames from `wave.itch` without importing the vector generator. Print the 64-bit ID, timestamp, shares, price, and side.
2. Implement a depth-3 ready/valid FIFO without wildcard pin connections. Verify full simultaneous push/pop, cursor wrap, stalls, and reset at nonzero occupancy.
3. Build a tiled ID comparator with a registered intermediate result. Write a forwarding test for an add immediately followed by an execution of the same ID.
4. Add a software-only out-of-order partial-fill ledger. Derive how a partially filled sell should affect filled position, open reservation, and order count. Test overfills and duplicate completion IDs.
5. Generate a latency-critical path report for a different seed or slot count and explain whether the estimated change comes primarily from routing, logic depth, or placement.
6. Write a separate generator for locked, crossed, and uncrossed BBO transitions, then predict the differences among strategy modes before running it.

## Defend the audit findings

**What limits throughput and what limits frequency?** Dense replay spends almost all its time accepting bytes. A typical replace consumes 37 bytes including the length envelope, yielding about 27 frames per 1,000 cycles. Frequency is governed by the placed logic and routing. For the default seed, the routed worst path runs from an ask aggregate register to a strategy register enable, with routing contributing about two thirds of its delay. A wider input would raise the offered event rate and expose downstream scheduling limits. With an always-ready sink, the single pending authorization allows at most one successful authorization every two cycles.

**What would you trust about the backpressure result?** The same replay sent 9,999 records in each traffic profile. Periodic sink stalls reached depth four, and the harness compared each offered order with the oracle while the RTL assertions checked stability. The stalled P99 of 399 cycles and maximum of 651 describe that schedule. A receiver held closed indefinitely can block the pipeline indefinitely. An Ethernet feed needs buffering sized to burst requirements and recovery after overflow.

**What would you change first for production and how would you test it?** Establish a trusted sequence and a recovery protocol at ingress before relying on book state. Treat stale data or unrecoverable gaps as a condition that inhibits new authorizations. Design a recovery exercise that drops, duplicates, and reorders input, then verifies the reconstructed book at a known sequence. For egress, reconcile orders by session and ID across acknowledgements, partial fills, cancels, and reconnects. Measure each stage with defined clock and I/O boundaries once a board is available.

**What do the CPU and FPGA numbers let you compare?** The CPU is a host wall-clock batch average, the simulator counts rising-edge intervals, and nextpnr estimates a clock-domain limit for a routed core. To compare end-to-end performance, define equivalent arrival and departure points, account for transport and queuing, and collect measurements for both implementations under the same workload. Keep the six-cycle simulated result, the 25 MHz constraint, and the 29.48 MHz route estimate distinct.

[Audit evidence](AUDIT.md) · [Measurement definitions](BENCHMARKS.md)
