# FPGA Market Data Processing Engine specification

FPGA Market Data Processing Engine reconstructs the displayed book of one configured Nasdaq stock locate from a length-prefixed stream of ITCH 5.0 payloads. It evaluates a configurable policy after each successful mutation and may emit a simulated order. It works offline with synchronous ready/valid interfaces.

- Input width is eight bits. A transfer occurs on a rising edge when ready and valid are both high. The two-byte big-endian length counts the payload only. Use reset to abandon a partial frame.
- Input and output producers hold valid and data stable while stalled. A synchronous active-high reset flushes pipeline, book, configuration, and risk state. No crossings are present.
- The parser validates supported message shapes before filtering on stock locate. Add messages also verify the configured eight-byte stock code. Unknown types are skipped and counted.
- The book holds a parameterized number of IDs and a contiguous price window in wire price units. All failing operations are atomic. Aggregate quantities and top of book reflect the state after each committed event.
- Strategy modes select disabled, imbalance, spread, BBO change, or passive quote. Risk evaluates every candidate against configuration and the simulated order ledger. Wire output transfers one complete local binary record at a time.
- A simulated receiver can settle only the oldest transmitted order with a full fill or cancel. Risk accounts for all outstanding shares on each side independently. It uses exchange timestamps for its minimum spacing rule.
- Cycle stamps denote accepted clock edges. Report inclusive byte framing separately from tick-to-order latency. A receiver may stall indefinitely, so stalled latency has no fixed upper bound.
