"""Test the composed GPS HUD readout using a clock-free display and session recorder."""
import os
from pathlib import Path
import subprocess
import tempfile
import argparse
from check_quick_deck_wiring import method

def run(engine):
    app = engine / "ios/App"
    vc = (app / "NativeGameViewController.swift").read_text()
    view = (app / "NativeGameHUD.swift").read_text()
    maps = (app / "NativeCityMapViewController.swift").read_text()
    options = (app / "BarvikhaLauncher/NativeBarvikhaInterface.swift").read_text()
    assert 'if elapsed>=1 {\n            refreshBarvikhaRouteRange()' in vc
    assert 'gameHUD.radar.waypoint=nil;gameHUD.setBarvikhaRouteRange(nil)' in vc
    assert 'map.onPersonalPin=' in vc and 'self.barvikhaClientState.suppressLocalPinRange()' in vc
    assert 'intent.personal(point);onPersonalPin?();resetRoad();map.waypoint=point' in maps
    assert 'onPersonalPin?();resetRoad();intent.clear();activeServerGPS=nil;' in maps
    assert 'case .waypoint(let place):' in vc and 'gameHUD.radar.waypoint=point' in vc
    assert 'barvikha.hud.gpsDistance' in view and 'До цели GPS по прямой: ' in view
    assert 'barvikha.options.gpsDistance' in options and 'settings.update{$0.gpsDistanceVisible=v}' in options
    # The unrelated cash decoder in the same source file only needs this error type.
    # No RPC or GPS decoding behaviour is stubbed. The display recorder collects text.
    harness = r'''
import Foundation
enum NativeSAMPProtocol {enum Error:Swift.Error{case invalid}}
enum State{case spawned,selecting}
class NativeSAMPClient{var gameplayGeneration:UInt64=9;var state=State.spawned,spectating=false,interior=0}
class NativeSAMPWorldConnection{var client=NativeSAMPClient()}
class Net{var legacy:AnyObject?=NativeSAMPWorldConnection()}
class Render{var installedGameplayArea=0,position=SIMD3<Float>(0,0,42)}
class Settings{struct Snapshot{var gpsDistanceVisible=false};var snapshot=Snapshot()}
class HUD{class Radar{var isHidden=false,waypoint:SIMD2<Float>?}
    var radar=Radar(),last:String?;func setBarvikhaRouteRange(_ next:String?){last=next}}
class Host{
    var appSettings=Settings(),gameHUD=HUD(),network=Net(),barvikhaClientState=BarvikhaClientState()
    var gameStopped=false,sessionPlayable=true,presentedViewController:Int?,renderer:Render?=Render()
    var barvikhaGeneration:UInt64?=9
    var barvikhaObservedClient:NativeSAMPClient?
    init(){barvikhaObservedClient=(network.legacy as! NativeSAMPWorldConnection).client}
    func gps(_ line:String){if case .waypoint(let p)?=barvikhaClientState.consume("~BVU2~"+line){
        gameHUD.radar.waypoint=p.map{SIMD2($0.x,$0.y)}
    }}
'''
    harness += method(vc, "isCurrentBarvikhaMapSession")+"\n"+method(vc,"refreshBarvikhaRouteRange")+"\n}"
    harness += r'''
var checks=0
func check(_ ok:Bool,_ why:String){precondition(ok,why);checks+=1}
let h=Host(),origin=SIMD2<Float>(0,0),pin=SIMD2<Float>(300,400)
func read(_ expected:String?,_ why:String){h.refreshBarvikhaRouteRange();check(h.gameHUD.last==expected,why)}
func frames(_ xs:[String]){xs.forEach(h.gps)}
frames(["NB|1|1","N|1|57|4|300|400|25|C0","NE|1|0"])
check(h.barvikhaClientState.places.first?.name=="А","real CP1251 row decoded")
h.appSettings.snapshot.gpsDistanceVisible=true;h.gameHUD.radar.waypoint=pin
read(nil,"catalogue, local map marker and preview are not an ACK")
h.gps("W|777");read(nil,"unknown server ID")
h.gps("W|57");read("500 м","3-4-5 XY actual HUD; Z is intentionally irrelevant")
h.renderer?.position=SIMD3(300,-850,0);read("1,3 км","moving player; one decimal in Russian")
h.renderer?.position=SIMD3(300,-600,0);read("1 км","whole km")
h.renderer?.position=SIMD3(300,400,91);read("0 м","arrived XY, not a reward")
h.renderer?.position=SIMD3(0,0,42)
h.appSettings.snapshot.gpsDistanceVisible=false;read(nil,"opt out");h.appSettings.snapshot.gpsDistanceVisible=true
h.gameHUD.radar.isHidden=true;read(nil,"hidden map");h.gameHUD.radar.isHidden=false
h.presentedViewController=1;read(nil,"covered");h.presentedViewController=nil
h.barvikhaObservedClient?.spectating=true;read(nil,"spectator");h.barvikhaObservedClient?.spectating=false
h.barvikhaObservedClient?.state = .selecting;read(nil,"not spawned");h.barvikhaObservedClient?.state = .spawned
h.barvikhaObservedClient?.interior=2;read(nil,"network interior");h.barvikhaObservedClient?.interior=0
h.renderer?.installedGameplayArea=3;read(nil,"rendered interior");h.renderer?.installedGameplayArea=0
h.barvikhaGeneration=10;read(nil,"stale epoch");h.barvikhaGeneration=9
let original=h.network.legacy;h.network.legacy=NativeSAMPWorldConnection();read(nil,"wrong client");h.network.legacy=original
h.sessionPlayable=false;read(nil,"not admitted");h.sessionPlayable=true
h.gameStopped=true;read(nil,"stopped");h.gameStopped=false
h.renderer?.position=SIMD3(.nan,0,0);read(nil,"invalid coordinates")
h.renderer?.position=SIMD3(.greatestFiniteMagnitude,0,0);read(nil,"finite input with distance overflow")
h.renderer?.position=SIMD3(0,0,0);h.gameHUD.radar.waypoint=SIMD2(25,25);read(nil,"pin differs from confirmed row")
h.gameHUD.radar.waypoint=pin;h.barvikhaClientState.suppressLocalPinRange();read(nil,"personal marker even when coordinates equal")
h.gps("W|57");read("500 м","fresh ACK restores")
frames(["NB|2|1","N|2|57|4|301|400|25|C0"]);read("500 м","incomplete replacement does not change target")
h.gps("NE|2|0");read(nil,"committed movement invalidates old row")
h.gps("W|57");read("501 м","fresh ACK selects new coords")
h.gps("W|0");read(nil,"GPS off")
h.gps("W|57");frames(["NB|3|0","NE|3|0"]);read(nil,"removed row hides")
frames(["NB|4|1","N|4|57|4|300|400|25|C0","NE|4|0","W|57"]);h.barvikhaClientState.reset();read(nil,"reset")
print("Confirmed GPS distance: "+String(checks)+" checks; sample labels GPS · 500 м | GPS · 1,3 км")
'''
    with tempfile.TemporaryDirectory() as t:
        d=Path(t)
        (d/"main.swift").write_text(harness)
        subprocess.run([os.environ.get("SWIFTC","swiftc"),"-module-cache-path",str(d/"modules"),
                        str(app/"BarvikhaLauncher/NativeBarvikhaClientState.swift"),str(d/"main.swift"),"-o",str(d/"probe")],check=True)
        subprocess.run([str(d/"probe")],check=True)

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__);p.add_argument("engine",type=Path);run(p.parse_args().engine)
