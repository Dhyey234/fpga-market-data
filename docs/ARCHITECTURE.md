# Streaming architecture

![FPGA Market Data Processing Engine hardware architecture](../portfolio/architecture.svg)

A byte parser assembles the length envelope and writes a normalized event into a ready/valid FIFO. The book updates its authoritative slots and aggregate levels, then presents a snapshot with the decision status. A strategy registers a candidate only when the mutation succeeded and BBO is valid. Risk registers the authorized fields, and a combinational encoder packs them into a stable binary record. The external simulated sink can accept the record or apply backpressure.

The four-entry default event FIFO stores a 345-bit event, including three 32-bit timestamps. Its read and write cursors wrap at the configured depth. A full FIFO can accept a simultaneous read/write. The parser can collect a frame while an earlier normalized event waits. If it fills both units, it holds the complete frame until the FIFO accepts the earlier output. Snapshot and candidate holding stages extend this slack. A stalled existing snapshot prevents the book from changing underneath it.

| Uncontended cycle offset | Transfer or register update |
| ---: | --- |
| 0 | Final payload byte transfer |
| 1 | Parser produces normalized event |
| 2 | Normalized event writes the FIFO |
| 3 | FIFO event applies to the book |
| 4 | BBO snapshot feeds strategy, candidate registers |
| 5 | Risk authorizes and registers the encoded wire record |
| 6 | Receiver accepts the record |

Cycle stamps capture the modulo-2^32 cycle index on each observed transfer or register update. Clock cycles, byte accepts, ingress/egress stall cycles, parser outcomes, accepted and rejected book operations, risk outcomes, transmissions, retire errors, and FIFO peak are observable. Debug outputs are included in synthesis. Their width is significant when evaluating a chip-facing wrapper.

## Policies

Every successful mutation updates the previous BBO view. Only a positive spread can produce a candidate.

| Mode | Proposal policy |
| ---: | --- |
| 0 | Disabled |
| 1 | Join the greater-quantity side when the absolute BBO quantity difference scaled by 256 is at least the threshold times total BBO quantity. Equal quantities emit nothing. |
| 2 | Join the bid when the spread meets the threshold. |
| 3 | On price change, join the changed side. A simultaneous bid and ask change selects the bid. Quantity-only changes do not trigger. |
| 4 | At the configured spread, join the side with less BBO volume. A tie selects the bid. |

The Q8 threshold has a resolution of 1/256 and a valid range of 0–256. Multiplication and comparison avoid division and retain exact integer threshold behavior. Arithmetic widths cover the entire 32-bit share input and configured aggregation capacity.

## Risk and ledger

Risk evaluates, in order, kill, invalid state, quantity, price, outstanding count, exposure, and timestamp spacing. Invalid state includes exhausted ID space, reversed price bounds, and timestamp regression relative to the last authorization. Exposure checks both endpoints independently. For settled position p, outstanding buy shares B, and outstanding sell shares S, the possible settled interval is [p − S, p + B] before including the candidate. The candidate adds to the appropriate endpoint. Both endpoints must stay within the position limit. Opposite open orders cannot offset each other.

The risk stage allows one authorized unsent order, so another candidate cannot spend its capacity. A transmission inserts ledger state. Full fills shift position and release the corresponding reservation. Cancels only release the reservation. A coincident retirement and transmission update the ledger and reservations together. Same-edge policy evaluation sees the previous ledger state. A kill write blocks subsequent risk decisions once visible, and an already authorized ready/valid record can still drain. Synchronous reset flushes that record and restarts the simulated ID namespace. The receiver must discard pre-reset completions. A rejected candidate leaves the authorized fields untouched and generates no wire transfer.

![Risk checks and simulated ledger](../assets/risk.svg)

## Bottlenecks and production design

| Boundary | What limits this core | What a production design would need |
| --- | --- | --- |
| Byte ingress | The dense 37-byte framed replacement stream is already near one byte per cycle. A faster book alone leaves that serialization cost in place. | A wider ingress with lane-valid masks, framing across beats, sequence tracking, duplicate suppression, and gap recovery. An external clock boundary requires a CDC-safe queue. |
| Book apply | Parallel ID comparators, metadata selection, aggregate arithmetic, and write fanout cost more as capacity grows. A two-level replace is one atomic commit. | Per-symbol ownership, sparse or banked memory, and explicit same-ID/level forwarding. Size the collision and overflow recovery paths, and preserve atomic replace across banks. |
| Book to strategy | The reproduced worst path starts at an ask aggregate register and reaches a strategy clock enable. Routing contributes about 22.17 ns of the 33.93 ns path. | Evaluate registered BBO/quantity cuts and split the imbalance arithmetic. Measure the extra cycles and use a fresh route to see whether the shorter period compensates. |
| Authorization and egress | A successful candidate occupies the output register until transfer. With an always-ready sink, the next decision can occur two edges after authorization. A long sink stall fills all upstream storage and raises tail latency. | Explicit admission and buffering budgets, stress under venue bursts, an egress session with acknowledgements, and reconciliation of open orders, partial fills, and cancels. |
| Feed and system state | The core begins from a trusted frame boundary and has one local clock, simple limits, and a fresh simulated ID space after reset. | Recovery from gaps and reconnects, coordinated control updates, a feed-health interlock, independent risk supervision, and durable session/order state. |
| Timing evidence | The current route covers a core clock domain with debug enabled. | Board-specific clocks, constraints, PHY/MAC and I/O timing, plus calibrated hardware timestamps and repeatable end-to-end tests. |

A network source cannot necessarily honor this core's ready signal. An ingress buffer can absorb a finite burst. Once capacity is exhausted, a production system needs a defined drop and recovery policy before it can trust its book again.
