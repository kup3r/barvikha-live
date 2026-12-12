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
 return {read=function() if path:find('barvikha-session.json',1,true) then return online_mode and '{"offlineOnly":false,"nickname":"Kuper_Test","host":"127.0.0.1","port":5125}' or '{"offlineOnly":true,"nickname":"Kuper_Test"}' elseif path:find('assets.json',1,true) then return asset_manifest else return '{"batteryLevel":0.8,"safeLeft":0.055,"safeRight":0.035,"safeBottom":0.025}' end end,close=function() end}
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
function sampIsLocalPlayerSpawned() return localSpawned or false end
function sampGetPlayerNickname() return 'Kuper_Test' end;function sampGetPlayerScore() return 7 end
function al_cp1251_to_utf8(s) return s end
function setTimeScale(value) timeScale=value end
handlers={};mockEvents={}
function addEventHandler(name,fn) handlers[name]=fn end
package.preload['samp.events']=function() return mockEvents end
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
def plain(v):
 if hasattr(v,'items'):
  values=dict(v.items())
  if values and all(isinstance(k,int) for k in values):return [plain(values[k]) for k in sorted(values)]
  return {str(k):plain(x) for k,x in values.items()}
 return v
lua.globals().pythonEncodeJSON=lambda value,*args:json.dumps(plain(value),ensure_ascii=False,separators=(',',':'))
lua.globals().pythonDecodeJSON=lambda value:lua.table_from(json.loads(value),recursive=True)
lua.execute('function encodeJson(v,c) return pythonEncodeJSON(v,c) end;function decodeJson(v) return pythonDecodeJSON(v) end')
network=lua.execute((base/'Resources/barvikha_network.lua').read_text(encoding='utf-8'))
lua.globals().network_module=network
lua.execute("package.preload['barvikha_network']=function() return network_module end")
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
  lua.globals().time=n/60;lua.eval('onD3DPresent')();lua.eval('drawFrame')();lua.execute('assert(coroutine.resume(co))')
 assert network.phase=='connecting' and not network.spawned
 assert lua.globals().hudVisible is None and not list(lua.globals().deleted.items())
 assert not any(v=='Сервер подключён.' for v in lua.globals().texts.values())
 lua.execute("mockEvents.onConnectionRequestAccepted();mockEvents.onInitGame(17,'Test Server');handlers.onReceiveRpc(93,123)")
 assert network.phase=='awaiting-spawn' and network.initialized and network.rpc['93']==1
 lua.execute("mockEvents.onShowDialog(1300,3,'Private title','a','b','Private body');mockEvents.onShowTextDraw()")
 lua.globals().dialogActive=True;lua.eval('onD3DPresent')();lua.execute('assert(coroutine.resume(co))');assert not lua.eval('frameCondition')()
 assert network.dialogCount==1 and network.lastDialogID==1300 and network.textdrawCount==1
 if a.native:assert snapshots[-1].get('suspended') is True
 lua.execute("mockEvents.onSendDialogResponse(1300,1,0,'not-logged-password')")
 lua.globals().dialogActive=False;lua.globals().localSpawned=True;lua.globals().time=3
 lua.eval('onD3DPresent')();lua.execute('assert(coroutine.resume(co))');assert lua.eval('frameCondition')()
 assert network.spawned and network.phase=='spawned'
 assert lua.globals().hudVisible is False and lua.globals().deleted[0]
 encoded=''.join(lua.globals().reports.values());assert 'not-logged-password' not in encoded and 'Private body' not in encoded
 assert lua.globals().skin is None and lua.globals().created is None
 lua.eval('onExitScript')()
 print('PASS online Lua: transport/init/dialog/spawn stages, no fake connected state, no password logs, native server dialogs retain touch access, no offline model/spawn changes')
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
# Native pause opens from the minimap; controls remain modal through ticks.
ps=591/720;ox=(1280-1280*ps)/2
def pause_click(index):
 x=ox+300*ps;y=(153+(index-1)*75+31)*ps
 touch(2,40,x,y);tick();touch(1,40,x,y);lua.globals().time+=0.05;lua.eval('drawFrame')()
assert touch(1,5,130,100) is None
assert touch(2,5,130,100) is False;assert touch(1,5,130,100) is False
lua.globals().time=3;lua.eval('drawFrame')();tick();assert lua.globals().timeScale==0
if a.native:assert snapshots[-1]['pause']['page']=='main' and snapshots[-1]['pause']['nickname']=='Kuper_Test'
pause_click(3)
if a.native:assert snapshots[-1]['pause']['page']=='settings'
lua.globals().currentCar=401
x=ox+720*ps;y=435*ps
touch(2,5,x,y);tick();touch(1,5,x,y);tick()
assert lua.globals().created==411 and lua.globals().warped==7
lua.eval('drawFrame')();tick();assert lua.globals().timeScale==1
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
pause_click(2)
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
 assert snapshots[-1]['pause']['page']=='main'
 pause_click(1)
 assert not snapshots[-1]['modal']
 active=snapshots[-1]
 assert len(active['images'])>=10 and active['touchWidth']==3840 and active['width']==1280
 assert any(d['name']=='radar_atlas' for d in active['images'])
 assert any(d['name']=='hud_weapon_desert_eagle' for d in active['images'])
 assert any(r['x']<130<r['x']+r['w'] and r['y']<100<r['y']+r['h'] for r in active['regions'])
 if a.native_snapshot:a.native_snapshot.write_text(json.dumps(active,indent=2),encoding='utf-8')
reports=[json.loads(s)for s in lua.globals().reports.values() if 'stage' in json.loads(s)]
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
