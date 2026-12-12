"""Behavioral Lua 5.1 test. Does not claim physical iOS rendering works."""
from pathlib import Path
import json,argparse
from lupa.lua51 import LuaRuntime
p=argparse.ArgumentParser();p.add_argument('--preview',type=Path);p.add_argument('--native',action='store_true');p.add_argument('--online',action='store_true');p.add_argument('--native-snapshot',type=Path);a=p.parse_args()
base=Path(__file__).resolve().parents[1]
manifest=(base/'Resources/HUD/assets.json').read_text()
lua=LuaRuntime(unpack_returned_tuples=True)
lua.globals().asset_manifest=manifest
lua.globals().online_mode=a.online
lua.execute(r"""
texts={};reports={};commands={};keys={};deleted={};skin=nil;currentCar=411;inCar=true;time=0;paused=false;playerExists=true
PLAYER_PED=1;PLAYER_HANDLE=0;AL_DPI_SCALE=3
function script_name() end;function script_author() end;function script_version() end;function print() end
io.open=function(path,mode)
 if mode=='w' then return {write=function(self,s) reports[#reports+1]=s end,close=function() end} end
 return {read=function() if path:find('barvikha-session.json',1,true) then return online_mode and '{"offlineOnly":false}' or '{"offlineOnly":true}' elseif path:find('assets.json',1,true) then return asset_manifest else return '{"batteryLevel":0.8,"safeLeft":0.055,"safeRight":0.035,"safeBottom":0.025}' end end,close=function() end}
end
function getGameDirectory() return '/test/Documents' end
function getScreenResolution() return 3840,1773 end
function isPlayerPlaying() return playerExists end;function doesCharExist() return playerExists end
function requestModel() end;function loadAllModelsNow() end;function hasModelLoaded() return true end
function setPlayerModel(player,id) skin=id end
function isCharInAnyCar() return inCar end;function storeCarCharIsIn() return 3 end
function getCarModel() return currentCar end
function getCharCoordinates() return 7,20,6.2 end;function getCharHeading() return 90 end
function createCar(id,x,y,z) created=id;return 7 end;function doesVehicleExist() return true end
function changeCarColour() end;function warpCharIntoCar(ped,car) warped=car end
function getTimeOfDay() return 10,7 end;function storeWantedLevel() return 2 end
function getCharHealth() return 100 end;function getCharArmour() return 80 end
function getCurrentCharWeapon() return 24 end;function getAmmoInCharWeapon() return 97 end
function getPlayerMoney() return 1234567 end
function isSampAvailable() return true end;function sampGetPlayerIdByCharHandle() return true,17 end;function sampGetPlayerPing() return 51 end
function sampIsDialogActive() return dialogActive or false end
function isGamePaused() return paused end;function isPauseMenuActive() return paused end
function setGameKeyState(key,value) keys[key]=value end
function deleteWidget(id) deleted[id]=true end
function displayHud(v) hudVisible=v end;function displayRadar(v) radarVisible=v end
function wait(ms) coroutine.yield(ms) end
package.preload['socket']=function() return {gettime=function() return time end} end
local d={}
for _,name in ipairs({'AddRectFilled','AddRect','AddCircleFilled','AddCircle','AddLine','AddImage','AddImageRounded','AddTriangleFilled'}) do
 d[name]=function(self,...) commands[#commands+1]={name,...} end
end
d.AddTextFontPtr=function(self,font,size,pos,col,value)
 texts[#texts+1]=value;commands[#commands+1]={'Text',size,pos,col,value}
end
local io={DisplaySize={x=1280,y=591},Fonts={}}
io.Fonts.GetGlyphRangesCyrillic=function() return 'cyrillic' end
io.Fonts.AddFontFromFileTTF=function(self,path,size,conf,glyphs) assert(glyphs=='cyrillic');fontPath=path;return 1 end
local m={}
m.ImVec2=function(x,y) return {x=x,y=y} end
m.GetIO=function() return io end;m.GetBackgroundDrawList=function() return d end
m.CreateTextureFromFile=function(path) return path:match('/([^/]+)%.png$') end
m.OnInitialize=function(f) initialize=f end
m.OnFrame=function(condition,draw) frameCondition=condition;drawFrame=draw;return {} end
package.preload['mimgui']=function() return m end
""")
snapshots=[]
if a.native:
 def submit(value,length):
  assert len(value.encode('utf-8'))==length
  snapshots.append(json.loads(value));return 1
 lua.globals().native_submit=submit
 lua.execute("package.preload['ffi']=function() return {cdef=function() end,C={BarvikhaHUDSubmit=native_submit}} end")
lua.execute((base/'Resources/barvikha_hud.lua').read_text(encoding='utf-8'))
lua.execute('co=coroutine.create(main);assert(coroutine.resume(co));assert(coroutine.resume(co));assert(coroutine.resume(co));initialize()')
if a.online:
 assert lua.globals().skin is None and lua.globals().created is None
 for n in range(65):
  lua.globals().time=n/60;lua.eval('onD3DPresent')();lua.eval('drawFrame')()
 assert any('PING: 51' in v for v in lua.globals().texts.values())
 lua.globals().dialogActive=True;lua.eval('onD3DPresent')();assert not lua.eval('frameCondition')()
 if a.native:assert snapshots[-1].get('suspended') is True
 lua.globals().dialogActive=False;lua.eval('onD3DPresent')();assert lua.eval('frameCondition')()
 assert lua.globals().skin is None and lua.globals().created is None
 lua.eval('onExitScript')()
 print('PASS online Lua: no offline model/spawn changes, real player ping, native server dialogs retain touch access')
 raise SystemExit(0)
assert lua.globals().skin==8
for frame in range(125):
 lua.globals().time=frame/60;lua.eval('onD3DPresent')();lua.eval('drawFrame')()
lua.execute('assert(coroutine.resume(co))')
assert lua.globals().hudVisible is False and lua.globals().radarVisible is False
assert lua.globals().deleted[0] and lua.globals().deleted[0xa7] and lua.globals().deleted[0xaf] is None
texts=list(lua.globals().texts.values())
assert '1.234.567'in texts and '100%'in texts and '80%'in texts
assert any('FPS: 60'in s or 'FPS: 61'in s for s in texts)
assert all('PING: -'in s for s in texts if 'PING:'in s)
assert not any('ID 24'in s or '?'in s or 'РђР’РўРћРќРћРњРќР«Р™ РўР•РЎРў'in s for s in texts)
assert lua.globals().fontPath.endswith('/SAMP/fonts/ttnorms-bold.ttf')
# Retina scaling, hold/release, two simultaneous touches and cancel-on-drift.
def touch(kind,id,x,y):return lua.eval('onTouch')(kind,id,x*3,y*3)
def tick():lua.execute('assert(coroutine.resume(co))')
assert touch(2,1,1191,505) is False;tick();assert lua.globals()['keys'][16]==255
assert touch(2,2,1058,505) is False;tick();assert lua.globals()['keys'][14]==255 and lua.globals()['keys'][16]==255
assert touch(1,1,1191,505) is False;tick();assert lua.globals()['keys'][16]==0 and lua.globals()['keys'][14]==255
assert touch(3,2,800,505) is False;tick();assert lua.globals()['keys'][14]==0
touch(1,2,800,505)
assert touch(2,3,166,476) is False;assert touch(3,3,210,476) is False;tick();assert lua.globals()['keys'][0]>90
touch(1,3,210,476);tick();assert lua.globals()['keys'][0]==0
assert touch(2,4,700,400) is None # camera swipe remains native
# Menu actions come only from a real down/up pair; model actions run in main.
assert touch(1,5,85,235) is None
assert touch(2,5,85,235) is False;assert touch(1,5,85,235) is False
lua.eval('drawFrame')();lua.globals().currentCar=401
touch(2,5,600,260);touch(1,5,600,260);tick()
assert lua.globals().created==411 and lua.globals().warped==7
# Background gap releases a stuck accelerator, and leaving the car does too.
lua.eval('drawFrame')();touch(2,6,1191,505);tick();assert lua.globals()['keys'][16]==255
lua.globals().time=10;lua.eval('onD3DPresent')();assert lua.globals()['keys'][16]==0
touch(1,6,1191,505);touch(2,7,1191,505);tick();assert lua.globals()['keys'][16]==255
lua.globals().paused=True;lua.eval('onD3DPresent')();assert lua.globals()['keys'][16]==0
assert not lua.eval('frameCondition')();lua.globals().paused=False
lua.globals().playerExists=False;assert not lua.eval('frameCondition')();tick();lua.globals().playerExists=True
lua.globals().inCar=False;tick();lua.globals().commands=lua.table();lua.eval('drawFrame')()
# Map opens by a down/up pair, keeps ownership over ticks, pans and closes.
lua.eval('drawFrame')();touch(2,32,130,100);tick();touch(1,32,130,100);lua.globals().time=11;lua.eval('drawFrame')()
assert 'КАРТА БАРВИХИ' in list(lua.globals().texts.values())
if a.native:
 assert snapshots[-1]['modal'] and snapshots[-1]['images'][0]['name']=='radar_atlas'
 before=snapshots[-1]['images'][0]
 # Zoom by the real + button before panning.
 touch(2,33,910,116);tick();touch(1,33,910,116);lua.globals().time=11.1;lua.eval('drawFrame')()
 assert snapshots[-1]['images'][0]['u2']-snapshots[-1]['images'][0]['u'] < before['u2']-before['u']
 beforePan=snapshots[-1]['images'][0]['u']
 touch(2,34,620,210);tick();touch(3,34,680,210);tick();touch(1,34,680,210);lua.globals().time=11.2;lua.eval('drawFrame')()
 assert snapshots[-1]['images'][0]['u'] < beforePan
 touch(2,35,1150,40);tick();touch(1,35,1150,40);lua.globals().time=11.3;lua.eval('drawFrame')()
 assert not snapshots[-1]['modal']
 active=snapshots[-1]
 assert len(active['images'])>=10 and active['touchWidth']==3840 and active['width']==1280
 assert any(d['name']=='radar_atlas' for d in active['images'])
 assert any(d['name']=='hud_weapon_desert_eagle' for d in active['images'])
 assert any(r['x']<130<r['x']+r['w'] and r['y']<100<r['y']+r['h'] for r in active['regions'])
 if a.native_snapshot:a.native_snapshot.write_text(json.dumps(active,indent=2),encoding='utf-8')
reports=[json.loads(s)for s in lua.globals().reports.values()]
assert any(r['skinApplied'] and r['divoSeen'] for r in reports)
assert any(r['frameCallbackObserved']for r in reports)
assert not any('error'in r['stage']for r in reports)
if a.preview:
 # Save the script's exact draw commands for a local design preview.
 def plain(v):
  if hasattr(v,'items'):
   items=dict(v.items())
   if items and all(isinstance(k,int)for k in items):return [plain(items[k])for k in sorted(items)]
   return {str(k):plain(x)for k,x in items.items()}
  return v
 a.preview.write_text(json.dumps(plain(lua.globals().commands),ensure_ascii=False),encoding='utf-8')
lua.eval('onExitScript')();assert lua.globals().hudVisible is True
if a.native:assert snapshots[-1]=={'active':False}
print('PASS Lua 5.1: real state + FPS, font, square radar, old HUD hidden, Retina multi-touch, gas/brake/joystick, releases, camera passthrough and model actions')
