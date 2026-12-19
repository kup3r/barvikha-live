"""Run on the composed iOS App directory, not just the patch script."""
from pathlib import Path
import argparse, hashlib, json, os, tempfile, unittest.mock
from apply_road_map import install_optional_graph

def check(app):
    m=(app/"NativeCityMapViewController.swift").read_text()
    h=(app/"NativeGameHUD.swift").read_text()
    g=(app/"NativeGameViewController.swift").read_text()
    s=(app/"BarvikhaLauncher/NativeBarvikhaRoadWorker.swift").read_text()
    assert h.index("context.addPath(path)", h.index("if !circular, let path=barvikhaRoadPath")) < h.index("if showWorldMarkers {")
    for anchor in ("!intent.hasPersonal","map.waypoint==s.destination","roadGate.accepts(ticket,live:self.currentRoadSample())","Дорожный маршрут недоступен","roadTimer?.invalidate()"):
        assert anchor in m,anchor
    binding=g.split("map.roadSample=",1)[1].split("if let focus",1)[0]
    for anchor in ("isCurrentBarvikhaMapSession","client.state == .spawned","!client.spectating","client.interior==0","renderer.installedGameplayArea==0","routeDistance.confirmed","radar.waypoint==","let p=renderer.position","binding.playable"):
        assert anchor in binding,anchor
    assert 'sendChat' not in binding and 'URLSession' not in s
    assert 'expectedMapID:index.1.sha256' in s and 'store.runtimeBinding==binding' in s
    # Verify the optional local bundle path and identity receipt without packaging any real map data.
    with tempfile.TemporaryDirectory() as d:
        d=Path(d);out=d/"BarvikhaResources";out.mkdir()
        with unittest.mock.patch.dict(os.environ,{"BARVIKHA_ROAD_GRAPH":""}):
            install_optional_graph(d)
        assert not list(out.iterdir())
        f=d/"fixture.json";graph=dict(version=1,mapID="a"*64,nodes=[dict(id=1,x=0,y=0),dict(id=2,x=20,y=0)],edges=[{"from":1,"to":2,"seconds":2}])
        f.write_text(json.dumps(graph))
        with unittest.mock.patch.dict(os.environ,{"BARVIKHA_ROAD_GRAPH":str(f)}):
            install_optional_graph(d)
            data=(out/"barvikha-road-graph.json").read_bytes()
            stamp=json.loads((out/"barvikha-road-graph-info.json").read_text())
            assert data==f.read_bytes() and stamp==dict(version=1,bytes=len(data),sha256=hashlib.sha256(data).hexdigest(),mapID="a"*64)
            f.write_text('{"version":1,"mapID":"other"}')
            try:install_optional_graph(d)
            except ValueError:pass
            else:raise AssertionError("wrong map ID admitted")
    print("PASS: native city-map wiring, verified-resource fences, optional local bundle; no installed road asset assumed")
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("app",type=Path);check(p.parse_args().app)
