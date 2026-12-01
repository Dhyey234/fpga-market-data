# Hardware order book

`order_book.sv` stores eight live ID slots and two banks of 16 contiguous price levels at default elaboration. One slot contains a valid bit, a side bit, a 64-bit order reference, a 32-bit remaining quantity, and a level index. Two parallel ID comparators per slot find the source and detect a replacement collision. A priority encoder selects the lowest free slot. Lookup, validation, and next-state arithmetic occur before the apply edge. The BBO is derived from the updated level banks during the following cycle.

The level index is `price - BASE_PRICE`. The default price grid runs from 1,000,000 to 1,000,015 in ITCH wire units. Aggregate width is `32 + ceil(log2(ORDER_SLOTS))`, sufficient to sum every live order on one side at one level. Removal and insertion use shared arithmetic. Each level has its own write enable. A same-price replacement performs subtract-then-add on one value, and a different-price replacement writes the old and new levels together. Replacements reuse the original slot, so they can succeed in a full book.

A balanced binary tree picks the highest occupied bid and lowest occupied ask. The tree pads a depth that falls between powers of two with empty leaves. The selected indices drive quantity reads. Price zero and quantity zero denote a missing side on the audit interface. Spread is positive only with two sides and ask above bid. Locked and crossed snapshots remain observable and suppress strategies.

| Status | Meaning |
| ---: | --- |
| 0 | Applied |
| 1 | Unknown original ID |
| 2 | Duplicate live ID, including a replacement using its original ID |
| 3 | No free add slot |
| 4 | Price outside the window |
| 5 | Zero reduction or quantity, or a reduction larger than the resting order |
| 6 | Invalid event or zero ID in standalone use |

A complete execution, a complete cancellation, or a delete frees the slot. Failed writes leave slots, levels, and count unchanged. Assertions dynamically recompute both aggregate banks from live slots, check uniqueness and quantity, and check the reported occupancy.

## Alternatives

| Structure | Latency and resource trade-off |
| --- | --- |
| Parallel associative lookup | Constant apply stage count at fixed depth, with equality fanout, selection logic, and register cost that grow with depth |
| BRAM-scanned IDs | Compact synchronous storage with latency that grows with depth and needs collision or stall policy during scans |
| Banked set-associative hash | Bounded probes and BRAM footprint, with admission policy for full buckets and forwarding for consecutive updates |
| Sparse price tree | Wider price coverage, at the cost of tree maintenance and pointer or search latency |
| Direct level indexing | Shared arithmetic and logarithmic BBO selection depth, with storage proportional to the configured window |

A BRAM version would need synchronous read scheduling, an address conflict policy, and bypasses for back-to-back dependent updates. Current side banks expose all occupancy flags combinationally and permit a two-level update. That access pattern favors registers. The synthesis tool may map other queues or memories into distributed RAM.
