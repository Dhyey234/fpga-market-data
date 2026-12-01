# Streaming architecture

![NanoTrade hardware architecture](../portfolio/architecture.svg)

A byte parser assembles the length envelope and writes a normalized event into a ready/valid FIFO. The book updates its authoritative slots and aggregate levels, then presents a snapshot with the decision status. A strategy registers a candidate only when the mutation succeeded and BBO is valid. Risk registers an authorized binary record. The external simulated sink can accept the record or apply backpressure.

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

Cycle instrumentation counts accepted edges modulo 2^32. Clock cycles, byte accepts, ingress/egress stall cycles, parser outcomes, accepted and rejected book operations, risk outcomes, transmissions, retire errors, and FIFO peak are observable. Debug outputs are included in synthesis. Their width is significant when evaluating a chip-facing wrapper.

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

The risk stage allows one authorized unsent order, so another candidate cannot spend its capacity. A transmission inserts ledger state. Full fills shift position and release the corresponding reservation. Cancels only release the reservation. A coincident retirement and transmission update the ledger and reservations together. Same-edge policy evaluation sees the previous ledger state. A kill write blocks subsequent risk decisions once visible, and an already authorized ready/valid record can still drain. Synchronous reset flushes that record and restarts the simulated ID namespace. The receiver must discard pre-reset completions. Rejected candidates never reach the encoder's output register.

![Risk checks and simulated ledger](../assets/risk.svg)
