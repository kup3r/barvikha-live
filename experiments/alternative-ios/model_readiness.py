"""Inspect a ReLive authored model without installing, fetching or admitting it."""
import argparse
import json
import math
from pathlib import Path
import re
import struct
import sys


ROOT = Path(__file__).resolve().parents[2]
SAFE_NAME = re.compile(r"[a-z0-9_-]{1,40}")
FAMILIES = (".bin", ".png", ".rig.json", ".rig.bin", ".rig.png", ".rig.normals.bin")
TABLES = ("vehicles.physics", "riders", "seating")


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def select(rows, selector):
    if not selector or len(selector) > 40:
        raise ValueError("Use an authored numeric ID or exact model name")
    if re.fullmatch(r"[0-9]+", selector):
        matches = [row for row in rows if row["id"] == int(selector)]
    else:
        matches = [row for row in rows if row["model"] == selector.lower()]
    if len(matches) != 1:
        hint = ", ".join(str(row["id"]) for row in matches)
        raise ValueError(f"Ambiguous model name; use numeric ID ({hint})" if hint else "No exact authored model match")
    if not SAFE_NAME.fullmatch(matches[0]["model"]):
        raise ValueError("Unexpected model name in authored catalog")
    return matches[0]


def package_records(root, kind, source):
    proof = read_json(root / "research/stage4-model-expansion-validation.json")
    declaration = read_json(root / "research/stage4-model-expansion.json")
    if proof["status"] != "PASS" or proof["package"] != declaration:
        raise ValueError("Committed expansion receipt and package metadata disagree")
    id_key = "sourceID" if kind == "vehicles" else "id"
    matches = [row for row in proof[kind] if row[id_key] == source["id"]]
    if len(matches) > 1 or matches and matches[0]["model"] != source["model"]:
        raise ValueError("Committed expansion evidence disagrees with authored model identity")
    rejected = next((row["reason"] for row in proof["rejected"] if kind == "skins" and row["id"] == source["id"]), None)
    return matches[0] if matches else None, rejected, declaration["contentID"]


def dealer_mapping(root, source):
    text = (root / "server/gamemodes/barviha.pwn").read_text(encoding="utf-8")
    table = re.search(r"new const gDealer\[\]\[BV_DEALER_ROW\]=\{(.*?)\n\};", text, re.DOTALL)
    if not table:
        raise ValueError("Pawn dealership table could not be located")
    rows = re.findall(r'\{"([^"\n]+)",\s*([0-9]+),\s*([0-9]+),\s*([0-9]+)\}', table[1])
    if not rows or len(rows) != table[1].count("{"):
        raise ValueError("Unrecognized row in Pawn dealership table")
    return [{"title": name, "runtimeID": int(runtime) or None}
            for name, _, ident, runtime in rows if int(ident) == source["id"]]


def verify_vehicle_stage(native, source):
    """Use the existing CPU geometry/atlas/rig validator on an owner-provided stage."""
    models = native / "models"
    ident, name = str(source["id"]), source["model"]
    required = [models / (name + suffix) for suffix in FAMILIES]
    required += [models / "full-vehicles-index.json", models / "animations.clips.bin"] + [native / (table + ".json") for table in TABLES]
    missing = [str(path.relative_to(native)) for path in required if not path.is_file()]
    if missing:
        return {"status": "missing", "files": missing}
    if read_json(models / "full-vehicles-index.json").get(ident) != name:
        raise ValueError("Local stage index does not match the authored ID and name")
    rig_document = read_json(models / (name + ".rig.json"))
    if rig_document.get("id") != source["id"] or not rig_document.get("nodes") or not rig_document.get("draws"):
        raise ValueError("Local rig has the wrong model ID or an empty family")
    rows = [read_json(native / (table + ".json"))["models"].get(ident) for table in TABLES]
    if not all(isinstance(row, dict) and row for row in rows):
        raise ValueError("Local stage lacks physics, rider or seating entry for this source ID")
    physics, riders, seating = rows
    points = physics.get("seatPositions")
    if (physics.get("id") != source["id"] or not isinstance(points, list) or not points or
            any(not isinstance(point, list) or len(point) != 3 or
                any(type(axis) not in (float, int) or not math.isfinite(axis) for axis in point) for point in points) or
            riders.get("model", name) != name or not riders.get("seats") or not riders.get("group") or not seating.get("clips")):
        raise ValueError("Local stage has inconsistent physics ID, authored seats, rider model or seating clips")
    # Optional dependencies are deliberately imported only once the local inputs exist.
    from validate_prepared_cpu import durations, mesh, rig
    clips = durations(models / "animations.clips.bin")
    if not riders.get("clips") or any(not clips.get(clip, 0) > 0 for clip in riders["clips"].values()):
        raise ValueError("Local stage rider clips are missing from the actual animation library")
    mesh_points, _, _ = mesh(models / (name + ".bin"), columns=8)
    error = float(rig(models / (name + ".rig.json"), mesh_points))
    return {"status": "cpu-files-verified", "restError": error, "authoredSeats": len(points),
            "scope": "Local mesh, atlas, rig hashes/rest pose, matching physics/seating and rider animation clips; not runtime admission"}


def inspect(kind, selector, native=None, root=ROOT):
    if kind == "accessory":
        return {"kind": kind, "selector": selector, "packagedModelEvidence": None, "runtimeVerified": False,
                "blockers": ["No authored wearable catalog or iOS equipment admission manifest in this revision"]}
    plural = "vehicles" if kind == "vehicle" else "skins"
    catalog = read_json(root / "research/full-source-content-catalog.json")
    if catalog["runtimeAdmission"] is not False:
        raise ValueError("The staging catalog is not a runtime admission receipt")
    source = select(catalog[plural], selector)
    packaged, rejected, content_id = package_records(root, plural, source)
    result = {"kind": kind, "source": source, "packagedModelEvidence": packaged,
              "expansionContentID": content_id, "runtimeVerified": False,
              "scope": "Committed repository receipts only; no IPA, Metal, spawn or device test", "blockers": []}
    if not source["sourceResolved"]:
        result["blockers"].append("Authored source assets are unresolved")
    if rejected:
        result["blockers"].append(rejected)
    if kind == "vehicle":
        server_rows = dealer_mapping(root, source)
        result["dealership"] = server_rows
        if packaged and any(row["runtimeID"] not in (None, packaged["runtimeID"]) for row in server_rows):
            raise ValueError("Pawn dealership runtime ID disagrees with committed expansion evidence")
        if not source["nativeCPUConverted"]:
            result["blockers"].append("Native vehicle CPU conversion not recorded")
        if not any(row["runtimeID"] for row in server_rows):
            result["blockers"].append("No active dealership mapping for this source ID")
        if native:
            result["localStage"] = verify_vehicle_stage(native, source)
        elif not packaged:
            result["blockers"].append("Supply the authorized converter output via --native-dir for local family validation")
    if not packaged:
        result["blockers"].append("No matching model recorded in the committed expansion delta; the base package is not inspected")
    result["blockers"].append("In-game render, handling/seating and spawn are not verified" if kind == "vehicle" else
                              "In-game skin rendering, animations and spawn are not verified")
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=("vehicle", "skin", "accessory"))
    parser.add_argument("model", metavar="ID_OR_AUTHORED_NAME")
    parser.add_argument("--native-dir", type=Path, help="Owner-provided converter output: stage/game/native (vehicle only)")
    parser.add_argument("--require-packaged", action="store_true", help="Return 3 when the committed expansion does not list this model")
    args = parser.parse_args(argv)
    if args.native_dir and args.kind != "vehicle":
        parser.error("--native-dir is currently supported only for vehicles")
    try:
        report = inspect(args.kind, args.model, args.native_dir)
    except (ImportError, KeyError, OSError, ValueError, TypeError, struct.error) as exc:
        print(f"Model readiness error: {exc}", file=sys.stderr)
        return 2
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 3 if args.require_packaged and not report["packagedModelEvidence"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
