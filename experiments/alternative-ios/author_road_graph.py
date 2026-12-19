#!/usr/bin/env python3
"""Build road graph v1 from an operator's own directed, in-game road survey. No map data included."""
import argparse
import csv
import hashlib
import io
import json
import math
import os
from pathlib import Path
import re
import stat
import struct
import tempfile

MAX_INDEX = 2 * 1024 * 1024  # keep in sync with NativeBarvikhaRoadWorker
MAX_CSV = 16 * 1024 * 1024
MAX_GRAPH = 16 * 1024 * 1024
MAX_NODES = 75_000
MAX_EDGES = 180_000


def bounded(path, limit):
    if not path.is_file():
        raise ValueError(f"not a regular file: {path}")
    with path.open("rb") as stream:
        meta = os.fstat(stream.fileno())
        if not stat.S_ISREG(meta.st_mode) or not 0 < meta.st_size <= limit:
            raise ValueError(f"invalid file size: {path} (max {limit} bytes)")
        data = stream.read(limit + 1)
    if not 0 < len(data) <= limit:
        raise ValueError(f"invalid file size: {path}")
    return data


def rows(path, header, limit):
    reader = csv.reader(io.StringIO(bounded(path, MAX_CSV).decode("utf-8-sig"), newline=""), strict=True)
    if next(reader, None) != header:
        raise ValueError(f"{path}: expected header {','.join(header)}")
    for i, row in enumerate(reader, 1):
        if i > limit or len(row) != len(header):
            raise ValueError(f"{path}:{reader.line_num}: too many rows or wrong column count")
        yield f"{path}:{reader.line_num}", [v.strip() for v in row]


def ident(raw, loc):
    if not re.fullmatch(r"0|[1-9][0-9]{0,9}", raw) or int(raw) > 2147483647:
        raise ValueError(f"{loc}: invalid junction ID {raw[:24]!r}")
    return int(raw)


def finite(raw, loc):
    try:
        v = float(raw)
        if math.isfinite(v):
            return v
    except ValueError:
        pass
    raise ValueError(f"{loc}: expected a finite numeric value")


def coord(raw, loc):
    v = finite(raw, loc)
    if abs(v) > 100_000:
        raise ValueError(f"{loc}: coordinate outside supported world")
    # NativeBarvikhaRoadGraph decodes coordinates as Float, not Double.
    return struct.unpack("<f", struct.pack("<f", v))[0]


def build(index, expected_sha256, junctions, segments, output):
    if any(output.resolve() == p.resolve() or (output.exists() and p.exists() and output.samefile(p))
           for p in (index, junctions, segments)):
        raise ValueError("output must not replace an input")
    raw = bounded(index, MAX_INDEX)
    digest = hashlib.sha256(raw).hexdigest()
    if not re.fullmatch(r"[0-9a-f]{64}", expected_sha256) or digest != expected_sha256:
        raise ValueError("installed world index bytes differ from the expected SHA-256")
    if not isinstance(json.loads(raw.decode("utf-8-sig")), dict):
        raise ValueError("world index is not a JSON object")

    points = {}
    for loc, (sid, x, y) in rows(junctions, ["id", "x", "y"], MAX_NODES):
        n = ident(sid, loc)
        if n in points:
            raise ValueError(f"{loc}: duplicate junction ID {n}")
        points[n] = (coord(x, loc), coord(y, loc))
    if len(points) < 2:
        raise ValueError("at least two junctions are required")

    arcs = {}
    for loc, (sid, tid, speed, seconds) in rows(segments, ["from", "to", "speed_kmh", "seconds"], MAX_EDGES):
        a, b = ident(sid, loc), ident(tid, loc)
        if a not in points or b not in points or a == b or points[a] == points[b] or (a, b) in arcs:
            raise ValueError(f"{loc}: missing endpoint, self/zero-length edge, or duplicate {a}->{b}")
        if bool(speed) == bool(seconds):
            raise ValueError(f"{loc}: fill exactly one of speed_kmh and seconds")
        if speed:
            v = finite(speed, loc)
            if v <= 0:
                raise ValueError(f"{loc}: speed must be positive")
            cost = math.dist(points[a], points[b]) * 3.6 / v
        else:
            cost = finite(seconds, loc)
        if not 0.000001 <= cost <= 86_400:
            raise ValueError(f"{loc}: segment time outside supported range")
        arcs[(a, b)] = cost
    if not arcs:
        raise ValueError("at least one directed segment is required")
    graph = {"version": 1, "mapID": digest,
             "nodes": [{"id": n, "x": points[n][0], "y": points[n][1]} for n in sorted(points)],
             "edges": [{"from": a, "to": b, "seconds": arcs[a, b]} for a, b in sorted(arcs)]}
    payload = (json.dumps(graph, separators=(",", ":"), allow_nan=False) + "\n").encode("ascii")
    if len(payload) > MAX_GRAPH:
        raise ValueError("graph exceeds native 16 MiB limit")
    tmp = None
    try:
        with tempfile.NamedTemporaryFile(dir=output.parent, prefix=".road-survey-", delete=False) as f:
            tmp = Path(f.name)
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, output)
    finally:
        if tmp is not None:
            tmp.unlink(missing_ok=True)
    return len(points), len(arcs), digest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("world-index", "nodes", "segments", "output"):
        parser.add_argument("--" + key, required=True, type=Path)
    parser.add_argument("--expected-index-sha256", required=True, help="trusted hash from the installed cache manifest")
    args = parser.parse_args()
    try:
        n, e, digest = build(args.world_index, args.expected_index_sha256, args.nodes, args.segments, args.output)
    except (OSError, ValueError, csv.Error, RecursionError) as err:
        parser.exit(1, f"survey rejected: {err}\n")
    print(f"wrote {n} nodes, {e} directed segments; mapID={digest}")


if __name__ == "__main__":
    main()
