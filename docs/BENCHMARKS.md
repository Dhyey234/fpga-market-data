# Benchmarks

Measured baseline is the default top with eight order slots, 16 levels per side, a four-entry event FIFO, and a four-entry simulated risk ledger. All three throughput scenarios replay the same 10,000 frames and transmit 9,999 orders. The capture starts with two adds and continues with 9,998 replaces. See [machine-readable metrics](../results/metrics.json) and [per-scenario counters](../results/regression.csv).

## Simulated RTL

A cycle stamp is the index of the rising edge at which the named event occurs. The measuring interval starts after register configuration and ends on quiescence after the last transfer and simulated completion. Throughput is complete frames divided by cycles in that interval. Ingress and egress stalls count edges with valid and without ready. The burst source offers traffic for 192 of every 256 cycles, holding any presented byte while blocked. The stalled sink first opens at cycle 730, then opens on offsets 425–1249 in a 1,250-cycle period. Between transmit events the harness cancels each simulated order on the next available edge.

| Profile | Cycles | Frames / 1,000 cycles | Bytes / cycle | Ingress stalls | Egress stalls | FIFO peak |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Continuous | 370,013 | 27.03 | 1.000 | 0 | 0 | 1/4 |
| Periodic source gaps | 493,341 | 20.27 | 0.750 | 0 | 0 | 1/4 |
| Periodic sink stalls | 403,562 | 24.78 | 0.917 | 33,549 | 127,219 | 4/4 |

The stalled profile takes 9.07% more cycles than continuous replay. In all three profiles, active book usage peaks at 2/8 and outstanding ledger usage peaks at 1/4. The full-book and full-ledger directed cases reach 8/8 and 4/4. Default logical array payloads are 816 bits for order slots, 1,120 bits for level totals, 1,380 bits for the event FIFO, and 260 bits for risk ledger records. These exclude pipeline registers, pointers, counters, and controls. The one-byte/cycle analytical limit for a steady 37-byte framed U message is 1/37 frame/cycle, or 27.027 per 1,000 cycles. The continuous profile completes 0.02703 book event and 0.02702 risk decision per cycle. Measured ready/valid throughput for a workload will depend on traffic and stalls.

Percentiles use the nearest rank among transmitted orders. Tick-to-order starts at the last accepted payload byte and ends at the wire transfer edge. First-byte latency starts with the first length byte. The decode-to-apply interval includes the FIFO write and read/apply edges. The book mutation commits on its event acceptance edge, and the post-mutation BBO feeds the following signal edge.

| Profile and boundary | Minimum | Median | P95 | P99 | Maximum |
| --- | ---: | ---: | ---: | ---: | ---: |
| Continuous tick-to-order | 6 | 6 | 6 | 6 | 6 |
| Burst tick-to-order | 6 | 6 | 6 | 6 | 6 |
| Stalled tick-to-order | 6 | 6 | 364 | 399 | 651 |
| Continuous first-byte-to-order | 42 | 42 | 42 | 42 | 47 |
| Burst first-byte-to-order | 42 | 42 | 106 | 106 | 106 |
| Stalled first-byte-to-order | 42 | 42 | 400 | 435 | 692 |

| Stage interval | Continuous cycles | Stalled P99 cycles | Stalled maximum cycles |
| --- | ---: | ---: | ---: |
| Last byte → decode | 1 | 104 | 356 |
| Decode → book apply | 2 | 288 | 540 |
| Book apply → signal | 1 | 323 | 575 |
| Signal → risk authorization | 1 | 359 | 611 |
| Risk authorization → wire accept | 1 | 394 | 646 |

Individual stage percentiles can correspond to different orders. The first authorized frame is the longer attributed add. Periodic source gaps also extend frame reception.

![Simulation latency distribution](../assets/latency.svg)

### Decode overlap

The initial verified parser used a dedicated decode cycle before reading the next frame. The current state machine accepts the next upper length byte on a successful decode edge. It holds the completed frame when the normalized event slot is blocked. This removes 9,999 ingress bubbles on the continuous capture and improves throughput by 2.70%, from 380,012 to 370,013 cycles. Compare [baseline measurements](../results/parser-baseline.csv) with [optimized measurements](../results/metrics.json).

## Measured CPU runtime

The C++20 engine ran with GCC 15.2 at `-O3` on an Intel Core i7-11370H in WSL2. The capture loads before timing. A warm-up precedes 15 trials, each of 10 complete replays with a fresh book. Each replay includes binary parse, map updates, strategy, risk, encoding, checksum, and immediate synthetic cancel settlement. No capture disk I/O or logging occurs during a trial. This is per-frame wall time averaged over each 100,000-frame trial, with no CPU affinity and a shared host. [Trial timings](../results/cpu-trials.csv)

The audit run measured **69.75 ns per frame** at the median, with trial averages ranging from 68.17 to 72.97 ns per frame. The earlier run in commit `09f27ab` measured a 190.23 ns/frame median with the same workload and checksum. The CPU values describe their individual runs on a shared host. The CPU measurement uses a per-frame batch boundary. The simulated RTL reports cycle latency and throughput at explicitly defined ready/valid boundaries. At the assumed 25 MHz clock target, six cycles correspond to 240 ns and the dense rate corresponds to approximately 676,000 frames per second. These arithmetic projections cover the measured core boundaries and assume that clock period.

## ECP5 synthesis and routing

Yosys 0.52 mapped the default design to 7,480 LUT4 primitives, 4,077 flip-flops, 112 distributed RAM primitives, two DSP multipliers, and zero block RAMs. nextpnr 0.9 routed the design out of context for LFE5U-25F CABGA256 speed grade 6, using seed 1. Packed use is 9,972/24,288 logic sites, 4,077/24,288 flip-flops, 112/3,036 RAM write sites, 2/28 multipliers, and 0/56 block RAMs. Carry chains and distributed memory contribute to the packed logic-site count.

The 25 MHz target passes with a **29.48 MHz routed core estimate**. The 33.925 ns critical path launches at an ask aggregate register and reaches a strategy candidate register's clock enable. The report attributes 22.17 ns to routing and 11.76 ns to launch, logic, and setup. Resource counts and static timing are tool estimates for the core with diagnostics enabled. No board IO, PLL, PHY, or physical timing measurements are included. [Reproduce synthesis](../synthesis/README.md)

![Routed resource utilization](../assets/resources.svg)

### Capacity sweep

The same Yosys flow mapped two alternate capacities. The larger lookup and level-window configuration increases LUT4 use from 7,480 to 14,282. Slot count and levels changed together, so this sweep measures total configuration cost. It provides no routed frequency estimate for the alternate points.

| Slots | Levels per side | FIFO depth | Mapped LUT4 | Flip-flops | Distributed RAM primitives |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 4 | 8 | 2 | 4,549 | 3,228 | 112 |
| 8 | 16 | 4 | 7,480 | 4,077 | 112 |
| 16 | 32 | 4 | 14,282 | 5,793 | 113 |
