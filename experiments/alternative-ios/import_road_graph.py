#!/usr/bin/env python3
"""Convert an operator-verified, owner-local SDRDv1 road graph to ReLive navigation JSON."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import stat
import struct
import tempfile

MAX_BINARY = 8 * 1024 * 1024
MAX_JSON = 16 * 1024 * 1024
CLOSED_MASK = 0x5E0  # NativeOriginalPathQuery.vehicleLinks: water/closures/non-driving nodes


class InvalidRoadData(ValueError):
    pass


def require(test, message):
    if not test:
        raise InvalidRoadData(message)


def bounded_file(path, limit):
    require(path.is_file(), f"not a regular file: {path.name}")
    with path.open("rb") as stream:
        st = os.fstat(stream.fileno())
        require(stat.S_ISREG(st.st_mode) and st.st_size <= limit, f"{path.name} too large or not regular")
        data = stream.read(limit + 1)
    require(0 < len(data) <= limit, f"{path.name}: empty or too large")
    return data


def unique_keys(pairs):
    result = {}
    for k, v in pairs:
        require(k not in result, f"duplicate JSON key: {k}")
        result[k] = v
    return result


def verified_profile(binding, map_id):
    require(type(binding) is dict and type(binding.get("version")) is int and binding["version"] == 1,
            "binding.version must be integer 1")
    require(isinstance(map_id, str) and re.fullmatch(r"[0-9a-f]{64}", map_id)
            and binding.get("mapID") == map_id, "mapID must equal the expected lowercase world-index SHA-256")
    require(binding.get("verifiedOnTargetMap") is True and binding.get("coordinates") == "gta-world-xy",
            "operator must first verify these paths in the target map's GTA-world XY coordinates")
    evidence = binding.get("verificationNote")
    require(isinstance(evidence, str) and bool(evidence.strip()) and len(evidence) <= 2048,
            "provide a nonempty operator verificationNote (max 2048 characters)")
    speeds = binding.get("speedClassKmh")
    require(type(speeds) is list and len(speeds) == 4 and
            all(type(v) in (int, float) and .1 <= v <= 1000 for v in speeds),
            "supply four finite speedClassKmh values in [0.1, 1000]")
    return speeds


def survey(points, controls):
    require(type(controls) is list and 3 <= len(controls) <= 16, "need 3..16 independent surveyed road-node controls")
    checked = []
    for c in controls:
        require(type(c) is dict and isinstance(c.get('label'), str) and c['label'].strip(),
                "missing survey control label")
        v = tuple(c.get(k) for k in ('x','y','z'))
        require(all(type(k) in (int,float) and abs(k)<=100000 for k in v), "invalid surveyed GTA-world position")
        require(any(math.dist(v[:2],p[:2])<=8 and abs(v[2]-p[2])<=3 for p in points),
                f"independent road-node survey mismatch: {c['label'][:80]}")
        checked.append(v)
    # Any two vectors from the first reference must span at least a 100x100m triangle (double area).
    a = checked[0]
    require(max(abs((b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]))
                for b in checked for c in checked) >= 10000,
            "survey control coverage is insufficient/collinear")


def make_graph(data, binding, map_id):
    speeds = verified_profile(binding, map_id)
    require(binding.get("sdrdSHA256") == hashlib.sha256(data).hexdigest(), "source SHA-256 != audited compact graph")
    require(32 <= len(data) <= MAX_BINARY, "invalid SDRDv1 size")
    magic, version, n, m, q, r1, r2, r3 = struct.unpack_from("<8I", data)
    require((magic, version, r1, r2, r3) == (0x44524453, 1, 0, 0, 0), "invalid SDRDv1 header")
    require(all(1 <= k <= 65535 for k in (n, m, q)), "invalid compact counts")
    at = 32

    def section(count, fmt):
        nonlocal at
        start = at
        end = start + count * struct.calcsize("<" + fmt)
        at = (end + 3) & ~3
        require(at <= len(data), "truncated compact section")
        return struct.unpack_from(f"<{count}{fmt}", data, start)

    xyz = section(3 * n, "h")
    offsets = section(n + 1, "I")
    flags = section(n, "I")
    section(n, "B")
    targets = section(m, "I")
    navs = section(m, "I")
    section(2 * q, "h")
    attached = section(q, "I")
    section(2 * q, "b")
    lanes = section(q, "I")
    require(at == len(data), "unexpected trailing bytes")
    require(offsets[0] == 0 and offsets[-1] == m and all(a <= b for a, b in zip(offsets, offsets[1:])),
            "invalid adjacency offsets")
    require(max(targets) < n and max(navs) < q and max(attached) < n, "invalid compact reference")
    coords = [(xyz[i] / 8, xyz[i + 1] / 8, xyz[i + 2] / 8) for i in range(0, 3*n, 3)]
    edges = {}
    used = set()
    for a in range(n):
        for link in range(offsets[a], offsets[a+1]):
            b, nav = targets[link], navs[link]
            require(attached[nav] in (a, b), "unresolved navigation attachment")
            if a == b or (flags[a] | flags[b]) & CLOSED_MASK:
                continue
            fa, fb = (lanes[nav] >> 8) & 7, (lanes[nav] >> 11) & 7
            # Matches NativeAmbientTrafficRoads.against; reject unmarked (0,0) links as well.
            if (fa if attached[nav] == b else fb) == 0:
                continue
            if coords[a][:2] == coords[b][:2]:
                continue  # Do not invent a transition between vertically stacked road nodes.
            seconds = math.dist(coords[a], coords[b]) * 3.6 / speeds[(flags[a] >> 12) & 3]
            require(math.isfinite(seconds) and 0.000001 <= seconds <= 86400, "nonpositive/invalid estimated travel time")
            edges[a, b] = min(seconds, edges.get((a, b), math.inf))
            used.update((a, b))
    require(edges, "no usable directed roads; navigation graph not produced")
    survey([coords[i] for i in used], binding.get("surveyedRoadNodes"))
    return {"version": 1, "mapID": map_id,
            "nodes": [{"id": i, "x": coords[i][0], "y": coords[i][1]} for i in sorted(used)],
            "edges": [{"from": a, "to": b, "seconds": cost} for (a, b), cost in edges.items()]}


def check_output(out, inputs):
    paths = [path.resolve() for path in inputs]
    require(out.resolve() not in paths and not out.is_symlink(), "output aliases input or is a symlink")
    for p in paths:
        require(not out.exists() or not out.samefile(p), "output hardlinked to input")


def write_graph(graph, out):
    payload = json.dumps(graph, ensure_ascii=True, separators=(",", ":"), allow_nan=False).encode() + b"\n"
    require(len(payload) <= MAX_JSON, "graph exceeds client byte budget")
    tmp = None
    try:
        with tempfile.NamedTemporaryFile(mode="wb", prefix=".relive-road-", dir=out.parent, delete=False) as f:
            tmp = Path(f.name)
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, out)
    finally:
        if tmp is not None:
            tmp.unlink(missing_ok=True)
    return {"mapID": graph["mapID"], "nodes": len(graph["nodes"]), "edges": len(graph["edges"]),
            "graphSHA256": hashlib.sha256(payload).hexdigest()}


def convert(src, binding_path, map_id, out):
    check_output(out, [src, binding_path])
    data = bounded_file(src, MAX_BINARY)
    binding = json.loads(bounded_file(binding_path, 16384), object_pairs_hook=unique_keys)
    graph = make_graph(data, binding, map_id)
    return {**write_graph(graph, out), "sourceSHA256": hashlib.sha256(data).hexdigest()}



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--roads", type=Path, required=True)
    parser.add_argument("--binding", type=Path, required=True)
    parser.add_argument("--map-id", required=True, help="SHA-256 of independently verified raw world index JSON bytes")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    try:
        print(json.dumps(convert(args.roads, args.binding, args.map_id, args.out)))
    except (ValueError, OSError, RecursionError) as exc:
        parser.exit(1, f"road import failed: {exc}\n")


if __name__ == "__main__":
    main()
