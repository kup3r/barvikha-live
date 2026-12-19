"""Road navigation overlay in the native city map. Does not change GPS RPC ownership."""
from pathlib import Path
import hashlib
import json
import os
import re
import shutil


def install_optional_graph(app: Path):
    # No default asset, download, implicit discovery or use of test fixtures.
    supplied = os.environ.get("BARVIKHA_ROAD_GRAPH", "").strip()
    if not supplied:
        return
    source = Path(supplied)
    if not source.is_file():
        raise ValueError("BARVIKHA_ROAD_GRAPH must name a local regular file")
    with source.open("rb") as f:
        data = f.read(16 * 1024 * 1024 + 1)
    if not 0 < len(data) <= 16 * 1024 * 1024:
        raise ValueError("Road graph exceeds byte limit")
    graph = json.loads(data)
    if not isinstance(graph, dict) or graph.get("version") != 1 or not isinstance(graph.get("mapID"),str) or not re.fullmatch("[0-9a-f]{64}",graph["mapID"]):
        raise ValueError("Road graph must bind to the SHA-256 of game/world/index.json")
    if not all(isinstance(graph.get(k),list) and graph[k] for k in ("nodes","edges")):
        raise ValueError("Road graph has no road network")
    spec=dict(version=1, bytes=len(data), sha256=hashlib.sha256(data).hexdigest(), mapID=graph["mapID"])
    resources=app / "BarvikhaResources"
    (resources / "barvikha-road-graph.json").write_bytes(data)
    (resources / "barvikha-road-graph-info.json").write_text(json.dumps(spec), encoding="utf-8")


def patch(app: Path):
    install_optional_graph(app)
    here = Path(__file__).resolve().parent
    for name in ("NativeBarvikhaRoadGraph.swift", "NativeBarvikhaRoadGate.swift", "NativeBarvikhaRoadWorker.swift"):
        shutil.copy2(here / name, app / "BarvikhaLauncher" / name)

    def edit(filename, before, after):
        p = app / filename
        s = p.read_text(encoding="utf-8")
        assert s.count(before) == 1, (filename, before[:100])
        p.write_text(s.replace(before, after), encoding="utf-8")

    radar = "NativeGameHUD.swift"
    edit(radar, "    var waypoint: SIMD2<Float>?", """    var barvikhaRoadPath: CGPath? { didSet { setNeedsDisplay() } }
    var waypoint: SIMD2<Float>?""")
    # Insert after tile transform restoration, before all pins, with the map's clip still active.
    edit(radar, "        if showWorldMarkers {", """        if !circular, let path=barvikhaRoadPath, span>0, rect.width>0 {
            let projection=NativeRadarProjection(center:position,span:span,bounds:rect,bearing:bearing)
            let scale=rect.width/span
            context.saveGState()
            context.concatenate(projection.mapTransform)
            context.translateBy(x:rect.midX-CGFloat(position.x)*scale,y:rect.midY+CGFloat(position.y)*scale)
            context.scaleBy(x:scale,y:-scale)
            context.setLineJoin(.round);context.setLineCap(.round)
            context.addPath(path);context.setLineWidth(5/scale)
            context.setStrokeColor(UIColor.black.withAlphaComponent(0.72).cgColor);context.strokePath()
            context.addPath(path);context.setLineWidth(3/scale)
            context.setStrokeColor(UIColor.systemCyan.cgColor);context.strokePath()
            context.restoreGState()
        }
        if showWorldMarkers {""")
    marker="        let mapClient=barvikhaObservedClient,mapGeneration=barvikhaGeneration"
    edit("NativeGameViewController.swift", marker, marker + """
        map.roadSample={[weak self,weak mapClient] in
            guard let self,let client=mapClient,self.isCurrentBarvikhaMapSession(client,mapGeneration),
                  client.state == .spawned,!client.spectating,client.interior==0,
                  let renderer=self.renderer,renderer.installedGameplayArea==0,
                  let place=self.barvikhaClientState.routeDistance.confirmed,
                  self.barvikhaClientState.activeWaypoint==place,
                  self.gameHUD.radar.waypoint==SIMD2(place.x,place.y) else{return nil}
            let p=renderer.position,binding=NativeResourceStore.shared.runtimeBinding
            let admitted=binding.mode == .installed && binding.playable && binding.contentID != nil
            return BarvikhaRoadGate.Sample(admission:admitted ? binding.generation : nil,
                placeID:place.id,destination:SIMD2(place.x,place.y),origin:SIMD2(p.x,p.y))
        }""")
