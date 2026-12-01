# Limitations

- The engine uses offline synthetic input and a local outbound format. It has no exchange session, price feed, Ethernet MAC, or network egress.
- The default implementation is one symbol, eight live order IDs, and 16 contiguous wire-price units. It tracks displayed quantity and aggregate price levels. Queue priority, trade busts, auctions, directory discovery, trading halts, sequence gaps, replay recovery, and hidden liquidity are outside the implemented subset.
- The parser trusts the frame envelope to establish boundaries. A partial frame waits for more bytes or reset. Applying a dropped or malformed market update can leave a locally consistent but incomplete book. There is no feed-health latch or automatic resynchronization.
- The risk gate is a demonstration policy. It accepts in-order full fills and cancels, and uses one daily timestamp epoch. A kill applies to new authorizations. A pending authorization stays irrevocable under ready/valid until consumed or reset.
- Parameter preconditions are positive queue depths and capacities, at most 65,535 risk slots, nonzero base price, and a price window that fits in 32 bits. Very large parameter values can exceed the target device or timing. Regression runs the default top and uses minimal isolated configurations in unit tests.
- Cycle stamps and counters wrap modulo 2^32. Long-running capture consumers need wrap-aware deltas and session boundaries.
- The RTL has one synchronous clock. FPGA estimates are generated for a core without board pin, PLL, network, or external timing constraints. No physical FPGA execution has been performed.
- The CPU benchmark is one in-process replay implementation on one WSL workstation. Runtime depends on CPU scheduling, compiler, and workload. The dense stream has two live orders and intentionally exercises a high candidate rate.
