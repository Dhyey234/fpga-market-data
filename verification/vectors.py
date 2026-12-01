#!/usr/bin/env python3
"""Generate independent ITCH wire fixtures. Offsets come from the public protocol."""
import argparse
import random
import struct
from pathlib import Path

BASE = 1_000_000
ID = 0x0123456789ABC000
TS = 0x010203040500


def frame(payload):
    return struct.pack(">H", len(payload)) + payload


def header(kind, ts, order, locate=42):
    return (struct.pack(">cHH", kind.encode(), locate, 0xB3C5)
            + ts.to_bytes(6, "big") + struct.pack(">Q", order))


def add(order, ts, side=b"B", qty=3, price=BASE + 2, symbol=b"NANO    ",
        locate=42, attributed=False):
    data = header("F" if attributed else "A", ts, order, locate)
    data += struct.pack(">cI8sI", side, qty, symbol, price)
    return frame(data + (b"WXYZ" if attributed else b""))


def cut(kind, order, ts, qty=1, locate=42, printable=b"Y"):
    data = header(kind, ts, order, locate) + struct.pack(">I", qty)
    if kind in "EC":
        data += struct.pack(">Q", 0xA10B20C30D40E5F6)
    if kind == "C":
        data += struct.pack(">cI", printable, BASE + 18)
    return frame(data)


def delete(order, ts):
    return frame(header("D", ts, order))


def replace(order, new, ts, qty=2, price=BASE + 2):
    return frame(header("U", ts, order) + struct.pack(">QII", new, qty, price))


def parser_cases():
    sample = add(ID, TS)
    return [
        frame(b""), frame(b"Z" + bytes(512)), frame(b"A"), frame(sample[2:-1]),
        frame(sample[2:] + bytes(240)), add(ID, TS, side=b"Q"),
        add(ID, TS, qty=0), add(ID, TS, price=0), add(0, TS),
        add(ID, 86_400_000_000_000), cut("C", ID, TS, printable=b"?"),
        replace(ID, 0, TS), add(ID, TS, locate=65530), add(ID, TS, symbol=b"OTHER   "),
        cut("E", ID, TS, locate=65), add(ID, TS, qty=0xF2345678),
        add(ID + 1, TS + 1, b"S", 257, BASE + 15, attributed=True),
        cut("E", ID, TS + 2, 0x12345678), cut("C", ID + 1, TS + 3, 256, printable=b"N"),
        cut("X", ID + 1, TS + 4, 1), delete(ID, TS + 5),
    ]


def book_cases():
    return [
        add(1, 1, qty=0xFFFFFFFF), add(2, 2, qty=0xFFFFFFFF),
        add(3, 3, b"S", 6, BASE + 15), add(4, 4, b"S", 7, BASE + 15),
        add(5, 5, price=BASE), add(6, 6, price=BASE + 1),
        add(7, 7, b"S", price=BASE + 14), add(8, 8, price=BASE + 3),
        add(9, 9), add(6, 10), add(10, 11, price=BASE - 1),
        replace(3, 4, 12), replace(3, 3, 13), replace(3, 13, 14, price=BASE + 16),
        replace(3, 13, 15, 12, BASE + 15), replace(4, 14, 16, 99, BASE + 13),
        cut("E", 1, 17, 0x80000000), cut("X", 1, 18, 0x80000000),
        cut("E", 1, 19, 0x7FFFFFFF), cut("X", 7, 20, 3), delete(15, 21),
        replace(2, 15, 22, 4, BASE + 15), delete(15, 23),
        delete(13, 24), delete(14, 25), delete(5, 26), delete(6, 27), delete(8, 28),
    ]


def dense(count):
    records = [add(ID, TS), add(ID + 1, TS + 1, b"S", 5, BASE + 12, attributed=True)]
    for i in range(2, count):
        old = ID if i == 2 else ID + i - 1
        records.append(replace(old, ID + i, TS + i, 1 + i % 8, BASE + i % 6))
    return records


def random_case(seed, count, capacity=8, levels=16):
    rng = random.Random(seed)
    records = []
    live = {}
    next_id = ID
    for i in range(count):
        ts = TS + i
        if rng.randrange(14) == 0:
            records.append(rng.choice([frame(b"J" + rng.randbytes(5)), add(next_id, ts, locate=6),
                                       delete(9, ts), cut("X", 10, ts), frame(b"A?")]))
            continue
        if not live or (len(live) < capacity and rng.random() < 0.47):
            qty = rng.randint(1, 350)
            side = rng.choice([b"B", b"S"])
            price = BASE + rng.randrange(levels)
            records.append(add(next_id, ts, side, qty, price, attributed=rng.random() < 0.3))
            live[next_id] = qty
            next_id += 1
            continue
        order = rng.choice(tuple(live))
        kind = rng.choice("EECXXDUU")
        if kind == "D":
            records.append(delete(order, ts))
            del live[order]
        elif kind == "U":
            qty = rng.randint(1, 350)
            records.append(replace(order, next_id, ts, qty, BASE + rng.randrange(levels)))
            del live[order]
            live[next_id] = qty
            next_id += 1
        else:
            qty = rng.choice([rng.randint(1, live[order]), live[order], live[order] + 1])
            records.append(cut(kind, order, ts, qty, printable=rng.choice([b"Y", b"N"])))
            if qty == live[order]:
                del live[order]
            elif qty < live[order]:
                live[order] -= qty
    return records


def main():
    command = argparse.ArgumentParser(description=__doc__)
    command.add_argument("output", type=Path)
    command.add_argument("--bench-frames", type=int, default=10000)
    args = command.parse_args()
    if args.bench_frames < 64:
        command.error("--bench-frames must be at least 64 to exercise sustained backpressure")
    args.output.mkdir(parents=True, exist_ok=True)
    steady = dense(18)
    nonmonotonic = [add(1, 100), add(2, 1000, b"S", 1, BASE + 10),
                    replace(1, 3, 999), replace(3, 4, 1009),
                    replace(4, 5, 1010), replace(5, 6, 1011)]
    cross = [add(1, 1, b"B", 3, BASE + 9), add(2, 2, b"S", 1, BASE + 4),
             replace(2, 3, 3, 1, BASE + 9), replace(3, 4, 4, 1, BASE + 10),
             add(5, 5, b"B", 1, BASE), delete(1, 6), delete(4, 7)]
    fixed_point = [add(1, 1, qty=5), add(2, 2, b"S", 3, BASE + 12),
                   cut("E", 1, 3), cut("X", 2, 4), add(3, 5, qty=10),
                   add(4, 6, b"S", 100, BASE + 12)]
    fixtures = {
        "parser": parser_cases(), "book": book_cases(), "risk": steady,
        "rate": nonmonotonic, "cross": cross, "imbalance": fixed_point,
        "short": [add(1, 1, qty=1), add(2, 2, b"S", 10, BASE + 12),
                  add(3, 3, b"S", 10, BASE + 12)],
        "random_101": random_case(101, 4000), "random_202": random_case(202, 4000),
        "random_303": random_case(303, 4000),
        "dense": dense(args.bench_frames), "wave": dense(5),
    }
    for name, records in fixtures.items():
        (args.output / f"{name}.itch").write_bytes(b"".join(records))


if __name__ == "__main__":
    main()
