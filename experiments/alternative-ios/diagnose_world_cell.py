"""Locate an installed WRL2 cell and compare local prepared builds without mutating them."""
import argparse
import hashlib
import json
import math
import sys
from pathlib import Path, PurePosixPath, PureWindowsPath

from audit_barvikha_cache import world


def cell_name(x, y, prefix):
    gx = min(15, max(0, math.floor((x + 3000) / 375)))
    gy = min(15, max(0, math.floor((y + 3000) / 375)))
    return f"{prefix}{gy * 16 + gx}"


def source_location(row):
    name = row["source"]
    if (PurePosixPath(name).is_absolute() or PureWindowsPath(name).drive
            or PureWindowsPath(name).root or ".." in PurePosixPath(name).parts
            or ":" in name or any(ord(char) < 32 for char in name)):
        return None
    return f'{name}:{row["line"]}'


def source_candidates(cache, x, y, radius, prefix):
    issues = []
    definitions, placements = world(cache, issues)
    candidates = []
    for placement in placements:
        area = placement["interior"] & 255
        authored_prefix = "c" if area in (0, 13) else "i"
        if authored_prefix != prefix:
            continue
        px, py, pz = placement["position"]
        if not all(map(math.isfinite, (px, py, pz))):
            continue
        distance = math.hypot(px - x, py - y)
        definition = definitions.get(placement["id"])
        if distance > radius or definition is None:
            continue
        candidates.append((distance, {
            "modelID": placement["id"], "model": definition["name"], "txd": definition["txd"],
            "distanceToOriginM": round(distance, 3), "position": [px, py, pz], "sourceArea": area,
            "ipl": source_location(placement), "ide": source_location(definition),
        }))
    candidates.sort(key=lambda row: (row[0], row[1]["ipl"] or "", row[1]["modelID"]))
    return {"scope": "Nearby placement origins only; no facade, mesh extent, or texture binding proof.",
            "radiusM": radius, "placementParseIssues": len(issues), "totalCandidates": len(candidates),
            "candidates": [row for _, row in candidates[:12]]}


def fingerprint(folder, name):
    path = folder / name
    if path.is_symlink():
        raise ValueError(f"Refusing symlink for {name}")
    if not path.exists():
        return None
    if not path.is_file():
        raise ValueError(f"Not a regular file: {name}")
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def compare(before, after, cell):
    for root in (before, after):
        if not root.is_dir():
            raise ValueError("Expected an existing prepared game/world directory")
    result = {}
    for suffix, label in ((".bin", "mesh"), (".png", "atlas"), (".col.bin", "collision")):
        a, b = (fingerprint(root, cell + suffix) for root in (before, after))
        result[label] = {"file": cell + suffix, "beforeSHA256": a, "afterSHA256": b,
                         "changed": (a != b) if a is not None and b is not None else None}
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("x", type=float)
    parser.add_argument("y", type=float)
    parser.add_argument("--mode", choices=("exterior", "interior"), required=True)
    parser.add_argument("--before-world", type=Path, help="Authorized prepared game/world directory")
    parser.add_argument("--after-world", type=Path, help="Authorized prepared game/world directory")
    parser.add_argument("--source-cache", type=Path, help="Authorized local cache; reads DAT/IDE/IPL map metadata")
    parser.add_argument("--radius", type=float, default=30)
    a = parser.parse_args(argv)
    if not math.isfinite(a.x) or not math.isfinite(a.y) or not 0 < a.radius <= 100:
        parser.error("Coordinates must be finite and radius must be in (0,100].")
    if (a.before_world is None) != (a.after_world is None):
        parser.error("Supply both prepared world directories or neither.")
    prefix = "i" if a.mode == "interior" else "c"
    cell = cell_name(a.x, a.y, prefix)
    report = {"x": a.x, "y": a.y, "mode": a.mode, "cell": cell,
              "nearbyCells": sorted({cell_name(a.x + dx, a.y + dy, prefix)
                                     for dx in (-90, 0, 90) for dy in (-90, 0, 90)},
                                    key=lambda name: int(name[1:])),
              "scope": "Grid and local bytes only; not package or device validation."}
    try:
        if a.before_world is not None:
            report["comparison"] = compare(a.before_world, a.after_world, cell)
        if a.source_cache is not None:
            report["source"] = source_candidates(a.source_cache, a.x, a.y, a.radius, prefix)
    except (ValueError, OSError, KeyError, IndexError):
        print("World diagnostic: could not read the selected prepared files or map metadata. Check directory layout and permissions.", file=sys.stderr)
        return 1
    print(json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
