# Design decisions and next experiments

| Decision | Consequence | Follow-up experiment |
| --- | --- | --- |
| Length-prefixed 8-bit replay | Makes byte order and backpressure visible and sets the default initiation rate | Compare 32/64-bit beats with a lane keep mask and frames that cross beats |
| Keep only one stock locate | Every mutation has one owner and a single total order | Route by locate into independent books and compare replicated LUT cost with banked RAM |
| Parallel ID search, direct levels | Bounded stage count and fast BBO with a narrow depth and window | Sweep capacity, then replace with a set-associative BRAM dictionary and specify collision behavior |
| Track top of each side in a tree | Selection depth grows logarithmically | Register occupancy and split BBO, quantity selection, and strategy before the DSP comparison |
| Inline BBO and strategy boundary | One edge from apply to proposal, with a potentially long combinational path | Compare post-route frequency and cycles before and after a BBO register |
| Register the authorization | Isolates receiver stalls and makes one pending reservation unambiguous | Use a queue of explicit reservations if a wider parser increases candidate arrival rate |
| Timestamp spacing | Repeatable risk decisions when simulation stalls, deterministic backwards-time rule | Evaluate rolling token bucket with widened fixed-point credit and a defined rollover epoch |
| Explicit synthetic receiver settlement | Reproduces fill, cancel, and duplicate retirement behavior offline | Add per-ID out-of-order completions, partial fills, and a richer lifecycle |

A parallel parser can decode independent frames, but two book updates targeting the same ID or level serialize unless the design forwards all dependent fields. Cross-symbol banking avoids this conflict with separate capacity and ordering per bank. Multi-clock Ethernet ingress would require CDC for stream payload, status counters and resets. An asynchronous FIFO typically uses dual-clock storage, Gray-coded pointers and synchronized pointer crossing. Verify it with independent clocks and reset release sequencing before integrating UDP.

Ethernet/IPv4/UDP and MoldUDP64 belong in a transport layer ahead of ITCH. It would need packet lengths, checksums as appropriate, sequence and gap handling, and alignment of message boundaries. Cut-through parsing would capture needed fields as bytes arrive and validate at the terminal beat before making any book mutation. A balanced hash/delete design needs explicit behavior for tombstones, bounded probes, and replacement atomicity. These remain architecture investigations.
