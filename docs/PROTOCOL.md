# Protocol and control interface

Payload layouts follow Nasdaq TotalView-ITCH 5.0 sections 4.3 and 4.4. Offset zero is the first payload byte. Each frame begins with an unsigned two-byte big-endian payload length. This envelope is the FPGA Market Data Processing Engine replay input contract. [Nasdaq TotalView-ITCH 5.0 specification](https://www.nasdaqtrader.com/content/technicalsupport/specifications/dataproducts/NQTVITCHSpecification_5.0.pdf#page=12)

| Type | Bytes | Message-specific payload fields |
| --- | ---: | --- |
| A | 36 | Side at 19, quantity at 20, stock at 24, price at 32 |
| F | 40 | A fields plus four-byte attribution at 36 |
| E | 31 | Executed quantity at 19, match number at 23 |
| C | 36 | E fields plus printable at 31 and execution price at 32 |
| X | 23 | Canceled quantity at 19 |
| D | 19 | No fields beyond the common header and order ID |
| U | 35 | New ID at 19 (eight bytes), quantity at 27, price at 31 |

Each common header contains type at 0, stock locate at 1 (two bytes), tracking number at 3 (two bytes), timestamp at 5 (six bytes), and original order ID at 11 (eight bytes). Quantities and prices are four bytes. Prices use integer units of 0.0001 quote currency. Timestamp units are nanoseconds since midnight. F normalizes to A and ignores attribution. C normalizes to E and reduces the resting level regardless of its reported execution price. Match and tracking numbers are ignored.

The parser counts complete frames. Zero length, incorrect length for a recognized type, zero ID, invalid timestamp (at least one day), zero required quantity or price, zero replacement ID, invalid add side, and invalid C printable flag are malformed. Unknown types are counted as unsupported after consuming their declared payload. Validation precedes filtering. Locate is checked on all supported types and the exact space-padded stock code is checked on A/F. Default locate is 42 and stock is `NANO    `. There is no resynchronization marker. A reset or an external aligned replay boundary is required after length corruption or truncation. The parser stores at most 40 bytes and drains oversized records using its 16-bit remaining count.

## Configuration writes

Drive `cfg_valid`, `cfg_addr[3:0]`, and `cfg_data[31:0]` for one rising edge. Writes have priority only over the previous register value. Pipeline stages sample the old value on the write edge and observe the new value from the next edge. Configure while idle for a reproducible run. Strategy parameters are sampled when the book snapshot transfers. Risk parameters are sampled when the candidate transfers. Addresses 10–15 have no effect.

| Address | Register | Reset |
| --- | --- | --- |
| 0 | Strategy mode in bits 2:0, kill in bit 8 | Disabled, kill set |
| 1 | Imbalance threshold in bits 8:0, denominator 256 | 64 |
| 2 | Minimum spread, wire price units | 1 |
| 3 | Proposed shares | 1 |
| 4 | Maximum shares per order | 1 |
| 5 | Maximum absolute position after potential fills | 4 |
| 6 | Inclusive minimum price | Base price |
| 7 | Inclusive maximum price | Top of configured window |
| 8 | Maximum outstanding, bits 15:0 | Physical ledger depth |
| 9 | Minimum exchange timestamp spacing, ns | 0 |

## Simulated outbound order

A transfer carries one 160-bit record, most significant byte first. This is a local format.

| Byte offset | Width in bytes | Field |
| --- | ---: | --- |
| 0 | 1 | ASCII N |
| 1 | 1 | Flags, bit 0 sells when set |
| 2 | 4 | Monotonic simulated order ID |
| 6 | 4 | Wire price |
| 10 | 4 | Shares |
| 14 | 6 | Triggering ITCH timestamp |

Set `retire_valid` with the oldest already-transmitted ID. `retire_fill` selects full fill when high and cancel when low. Completion inputs have no backpressure and bad IDs increment `retire_errors`. A record first sent on a given edge becomes eligible to retire on a subsequent edge.
