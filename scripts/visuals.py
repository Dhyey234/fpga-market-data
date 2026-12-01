"""Produce portable SVGs using the RTL stage layout and measured result files."""
from collections import Counter
from html import escape
from pathlib import Path

INK = "#122639"
MUTED = "#425b70"
TEAL = "#0b706e"
ORANGE = "#a54f10"
BLUE = "#254fd4"
PALE = "#edf4fa"
GRID = "#d5e1ec"
WHITE = "#ffffff"


class Svg:
    def __init__(self, title, subtitle, width=1120, height=370):
        self.width, self.height = width, height
        self.items = [
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" '
            'role="img" aria-labelledby="title description">',
            f'<title id="title">{escape(title)}</title>',
            f'<desc id="description">{escape(subtitle)}</desc>',
            '<defs><marker id="arrow" markerWidth="8" markerHeight="8" refX="6" refY="4" '
            'orient="auto"><path d="M0 0 L8 4 L0 8 Z" fill="#425b70"/></marker></defs>',
        ]
        self.rect(0, 0, width, height, WHITE)
        self.rect(38, 27, 29, 4, TEAL)
        self.text(38, 64, title, 32, weight=700)
        self.text(39, 91, subtitle, 16, MUTED)

    def text(self, x, y, label, size=16, color=INK, weight=400, anchor="start"):
        self.items.append(
            f'<text x="{x}" y="{y}" font-family="Inter,DejaVu Sans,sans-serif" '
            f'font-size="{size}" fill="{color}" font-weight="{weight}" text-anchor="{anchor}">'
            f'{escape(str(label))}</text>')
        return self

    def rect(self, x, y, w, h, fill, stroke="none", radius=0):
        self.items.append(
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{radius}" '
            f'fill="{fill}" stroke="{stroke}"/>')
        return self

    def line(self, x1, y1, x2, y2, color=GRID, width=1, arrow=False):
        marker = ' marker-end="url(#arrow)"' if arrow else ""
        self.items.append(
            f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" '
            f'stroke="{color}" stroke-width="{width}"{marker}/>')
        return self

    def path(self, d, color=TEAL, width=2):
        self.items.append(
            f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}" '
            'stroke-linejoin="round"/>')
        return self

    def box(self, x, y, w, h, title, details, color=TEAL):
        self.rect(x, y, w, h, PALE, GRID, 10)
        self.rect(x + 13, y + 14, 20, 3, color, radius=1)
        self.text(x + 13, y + 40, title, 16, weight=700)
        for i, item in enumerate(details):
            self.text(x + 13, y + 62 + 21*i, item, 13, MUTED)
        return self

    def save(self, path):
        Path(path).write_text("\n".join(self.items + ["</svg>\n"]), encoding="utf-8")


def architecture():
    svg = Svg("FPGA market data streaming core",
              "Default single-clock RTL and local simulation interfaces", height=410)
    boxes = [
        ("ITCH parser", ["8-bit framed ingress", "Decode and filter"]),
        ("Event FIFO", ["4 × 345 bits", "Normalized events"]),
        ("Order book", ["8 order slots", "16 levels per side"]),
        ("Strategy", ["Post-update BBO", "One candidate slot"]),
        ("Risk & encode", ["Limits and exposure", "One pending order"]),
        ("Replay sink", ["20-byte order", "Full fill or cancel"]),
    ]
    svg.line(39, 118, 898, 118, TEAL, 2)
    svg.text(39, 141, "RTL core", 14, TEAL, 700)
    svg.text(924, 141, "TEST HARNESS", 13, BLUE, 700)
    for i, (name, details) in enumerate(boxes):
        x = 39 + i*177
        svg.box(x, 158, 151, 103, name, details, TEAL if i < 5 else BLUE)
        if i:
            svg.line(x-22, 208, x-5, 208, MUTED, 2, True)
    svg.line(999, 263, 999, 300, MUTED, 2)
    svg.line(999, 300, 822, 300, MUTED, 2)
    svg.line(822, 300, 822, 266, MUTED, 2, True)
    svg.text(910, 323, "Completion by order ID", 14, MUTED, anchor="middle")
    svg.line(741, 300, 47, 300, MUTED, 2, True)
    svg.text(394, 323, "Ready propagates toward ingress as holding stages fill.", 14, MUTED, anchor="middle")
    svg.text(39, 369, "Sideband interfaces", 15, TEAL, 700)
    svg.text(227, 369, "Configuration writes · cycle stamps · book and risk audits · stall counters", 15, MUTED)
    svg.save("portfolio/architecture.svg")


def internals():
    svg = Svg("ITCH parser", "Length-framed big-endian input, bounded payload storage and decode overlap")
    for i, (title, details) in enumerate([
        ("Length high", ["Capture upper length byte"]),
        ("Length low", ["Capture lower length byte", "Zero length → malformed"]),
        ("Payload", ["Store first 40 bytes", "Drain declared length"]),
        ("Decode", ["Validate shape and fields", "Filter locate and stock"]),
    ]):
        x = 39 + 257*i
        svg.box(x, 132, 222, 115, title, details)
        if i:
            svg.line(x-29, 185, x-7, 185, MUTED, 2, True)
    svg.line(918, 271, 411, 271, MUTED, 2, True)
    svg.text(665, 298, "With space at decode, accept the next high byte and enter Length low.",
             15, MUTED, anchor="middle")
    svg.text(39, 337, "Without a next byte, decode returns to Length high. If blocked, it holds the frame.", 15, MUTED)
    svg.save("assets/parser.svg")

    svg = Svg("Book memory organization",
              "Associative order IDs and two directly indexed aggregate banks")
    svg.box(39, 140, 236, 112, "8 live-order slots",
            ["ID 64 b  ·  quantity 32 b", "side 1 b  ·  level 4 b  ·  valid 1 b"])
    svg.box(320, 140, 230, 112, "Validate and apply",
            ["Parallel old/new ID lookup", "Release or reuse original slot"])
    svg.box(595, 124, 202, 88, "Bid bank", ["16 × 35-bit totals"])
    svg.box(595, 229, 202, 88, "Ask bank", ["16 × 35-bit totals"])
    svg.box(842, 140, 239, 112, "Balanced BBO tree",
            ["Highest bid / lowest ask", "Level quantity and spread"])
    svg.line(279, 196, 314, 196, MUTED, 2, True)
    for y in (167, 266):
        svg.line(555, 196, 589, y, MUTED, 2, True)
        svg.line(802, y, 837, 196, MUTED, 2, True)
    svg.text(39, 339, "Two different levels can update together during one replacement.", 16, MUTED)
    svg.save("assets/book.svg")

    svg = Svg("Pre-trade authorization and order ledger",
              "One pending authorization; in-order simulated settlement after transmission", height=391)
    risk_boxes = [
        ("Candidate", ["Side · price · qty", "Exchange timestamp"]),
        ("Risk decision", ["Kill, limits, exposure", "ID and timestamp spacing"]),
        ("Authorized register", ["One stable ready/valid word", "Monotonic 32-bit ID"]),
        ("Transmitted ledger", ["Outstanding side reservations", "Oldest full fill or cancel"]),
    ]
    for i, (label, details) in enumerate(risk_boxes):
        x = 39 + i*270
        svg.box(x, 132, 231, 114, label, details)
        if i:
            svg.line(x-33, 188, x-7, 188, MUTED, 2, True)
    svg.line(1021, 282, 423, 282, MUTED, 2, True)
    svg.text(725, 310, "Position, reservations and count feed the next risk decision.", 15, MUTED, anchor="middle")
    svg.text(39, 354, "A rejected candidate increments the risk counter and produces no outbound record.",
             15, MUTED)
    svg.save("assets/risk.svg")


def timing(sample):
    stamps = [("Last payload", "last"), ("Decode", "parse"),
              ("FIFO write", None), ("Apply", "apply"),
              ("Signal", "signal"), ("Authorize", "risk"), ("Transmit", "transmit")]
    svg = Svg("Cycle timing of one approved event",
              f"Verilator wave fixture · simulated order {sample['id']} · final byte to output handshake")
    last = sample["last"]
    for cycle in range(7):
        x = 96 + 147*cycle
        svg.line(x, 134, x, 260)
        svg.text(x, 136, f"+{cycle}", 15, MUTED, anchor="middle")
    svg.line(96, 198, 978, 198, GRID, 4)
    for data, key in stamps:
        offset = sample[key] - last if key else sample["parse"] - last + 1
        x = 96 + 147*offset
        svg.rect(x-8, 190, 16, 16, TEAL if key != "transmit" else BLUE, radius=8)
        svg.text(x, 239, data, 16, weight=700, anchor="middle")
    svg.text(39, 319, f"Absolute cycles {last}–{sample['transmit']} · ready sink and no queued events.", 16, MUTED)
    svg.save("assets/timing.svg")


def waveform(path, sample):
    names = ["clk", "in_valid", "in_ready", "p_valid", "f_valid",
             "audit_book_valid", "s_valid", "audit_risk_valid", "out_valid", "out_ready"]
    ids = {}
    scopes = []
    state = {}
    values = {}
    timestamp = None

    def capture():
        if timestamp is not None:
            values[timestamp] = state.copy()

    for line in path.read_text().splitlines():
        line = line.strip()
        if line.startswith("$scope"):
            scopes.append(line.split()[2])
        elif line.startswith("$upscope"):
            scopes.pop()
        elif line.startswith("$var") and scopes in (["TOP"], ["TOP", "nanotrade"]):
            _, _, _, code, name, *_ = line.split()
            if name in names or name == "cycles":
                ids[code] = name
        elif line.startswith("#"):
            capture()
            timestamp = int(line[1:])
        elif timestamp is not None and line and line[0] in "01b":
            if line[0] == "b":
                value, code = line[1:].split()
            else:
                value, code = line[0], line[1:]
            if code in ids:
                state[ids[code]] = int(value, 2)
    capture()
    start = next(t for t, s in values.items()
                 if s.get("cycles") == sample["last"] - 1 and s.get("clk") == 0)
    end = start + 19
    events = {t: s for t, s in values.items() if start <= t <= end}
    svg = Svg("Verilator stream waveform",
              "Digital transitions rendered from pipeline.vcd around the first simulated order", height=550)
    left, step = 205, 45
    for delta in range(0, 20, 2):
        x = left + delta*step
        svg.line(x, 121, x, 512)
        svg.text(x, 533, str(sample["last"] - 1 + delta//2), 13, MUTED, anchor="middle")
    for i, name in enumerate(names):
        low = 150 + i*39
        svg.text(39, low-5, name, 15, INK)
        selected = list(events.items())
        first_value = selected[0][1].get(name, 0)
        d = f"M {left} {low - 17*first_value}"
        for t, item in selected[1:]:
            d += f" H {left + (t-start)*step} V {low - 17*item.get(name, 0)}"
        svg.path(d, BLUE if name in ("out_valid", "audit_risk_valid") else TEAL)
    svg.save("assets/waveform.svg")


def metrics(report, latencies):
    scenarios = report["rtl_scenarios"]
    ready = report["latency"]["dense"]["tick_to_order"]
    stalled = report["latency"]["stalled"]["tick_to_order"]
    svg = Svg("Tick-to-order latency distribution",
              f"Final payload byte → outbound handshake · {ready['samples']:,} orders per replay",
              height=445)
    bins = [(6, 6), (7, 49), (50, 149), (150, 249), (250, 349), (350, 449),
            (450, float("inf"))]
    distribution = {
        name: Counter(row["transmit"]-row["last"] for row in latencies[name])
        for name in ("dense", "stalled")
    }
    maximum = max(sum(dist.values()) for dist in distribution.values())
    for i, (low, high) in enumerate(bins):
        x = 49 + i*150
        for j, (name, color) in enumerate((("dense", TEAL), ("stalled", BLUE))):
            hits = sum(n for cycle, n in distribution[name].items() if low <= cycle <= high)
            h = round(210*hits/maximum, 2)
            if hits:
                svg.rect(x+6+j*55, 344-h, 49, h, color, radius=2)
                svg.text(x+30+j*55, 337-h, f"{hits:,}", 11, MUTED, anchor="middle")
        label = str(low) if low == high else f"{low}+" if high == float("inf") else f"{low}–{high}"
        svg.text(x+55, 368, label, 14, MUTED, anchor="middle")
    svg.text(39, 413, f"Continuous · P99 {ready['p99']} cycles", 16, TEAL, 700)
    svg.text(370, 413, f"Stalled · P99 {stalled['p99']} cycles · maximum {stalled['max']}",
             16, BLUE, 700)
    svg.save("assets/latency.svg")

    svg = Svg("Sustained throughput under three traffic profiles",
              f"Same {scenarios['dense']['frames']:,}-frame replay · frames per 1,000 simulated cycles")
    for i, name in enumerate(("dense", "burst", "stalled")):
        row = scenarios[name]
        y = 141 + 66*i
        rate = row["frames_per_cycle"]*1000
        svg.text(40, y+21, name.capitalize(), 17, weight=700)
        svg.rect(174, y, round(rate*27, 2), 27, TEAL if i == 0 else BLUE, radius=4)
        svg.text(191 + round(rate*27, 2), y+20, f"{rate:.2f} frames", 15, MUTED)
    svg.text(39, 343, "Continuous source · periodic source gaps · periodic sink stalls", 16, MUTED)
    svg.save("assets/throughput.svg")

    chip = report.get("place_and_route")
    if chip:
        svg = Svg("Placed resource utilization",
                  "nextpnr · Lattice LFE5U-25F · out of context · debug and cycle counters included")
        for i, (key, label) in enumerate((("TRELLIS_COMB", "Logic sites"),
                                         ("TRELLIS_FF", "Flip-flops"),
                                         ("DP16KD", "Block RAM"),
                                         ("MULT18X18D", "DSP multipliers"))):
            item = chip["utilization"][key]
            n, limit = item["used"], item["available"]
            y = 126 + 56*i
            svg.text(39, y+19, label, 16, weight=700)
            svg.rect(223, y, 675, 23, PALE, radius=4)
            if n:
                svg.rect(223, y, round(675*n/limit, 2), 23, TEAL, radius=4)
            svg.text(916, y+18, f"{n:,} / {limit:,}", 15, MUTED)
        svg.text(39, 357, "Logic sites include packed carry and distributed-memory resources.", 15, MUTED)
        svg.save("assets/resources.svg")

    cpu = report["cpu"]["ns_per_frame"]
    dense = scenarios["dense"]
    svg = Svg("CPU replay and RTL timing",
              "Identical input fixture · separate metrics and measurement boundaries", height=331)
    svg.box(39, 127, 494, 129, "C++ CPU replay",
            [f"{cpu['p50']:.2f} median ns per frame (measured wall time)",
             f"{report['cpu']['trials']} trials · parse, update, signal, risk, encode and settle"])
    svg.box(548, 127, 533, 129, "RTL cycle simulation",
            [f"{1/dense['frames_per_cycle']:.2f} cycles per frame (sustained input)",
             f"{ready['p50']} cycles median from last byte to wire transfer"], BLUE)
    svg.text(39, 294, "CPU batch timing and RTL post-arrival latency use different endpoints.", 16, MUTED)
    svg.save("assets/cpu-rtl.svg")
