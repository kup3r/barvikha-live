"""Lua 5.1 tests of rendering data, frame FPS, touches and offline model actions.

The mock validates script logic only. A physical AL Loader run is still needed.
Install development dependency: pip install lupa==2.8
"""
from pathlib import Path
import json
from lupa.lua51 import LuaRuntime

lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute('''
texts={};reports={};skin=nil;currentCar=411;created=nil;time=0
PLAYER_PED=1;PLAYER_HANDLE=0;AL_DPI_SCALE=1
function script_name() end;function script_author() end;function script_version() end
function print() end
io.open=function() return {write=function(self,text) reports[#reports+1]=text end,close=function() end} end
function getGameDirectory() return '/test/Documents' end
function getScreenResolution() return 1280,591 end
function renderCreateFont() return 1 end
function renderLoadTextureFromFile(path) return path end
function renderFontDrawText(font,text,x,y,color) texts[#texts+1]=text end
function renderDrawBox() end;function renderDrawBoxWithBorder() end;function renderDrawTexture() end
function renderReleaseFont() end;function renderReleaseTexture() end
function isPlayerPlaying() return true end
function doesCharExist() return true end
function requestModel() end;function loadAllModelsNow() end;function hasModelLoaded() return true end
function setPlayerModel(player,id) skin=id end
function isCharInAnyCar() return true end
function storeCarCharIsIn() return 3 end
function getCarModel() return currentCar end
function getCharCoordinates() return 7,20,6.2 end
function createCar(id,x,y,z) created=id;return 7 end
function doesVehicleExist() return true end
function changeCarColour() end
function warpCharIntoCar(ped,car) warped=car end
function getTimeOfDay() return 10,7 end
function storeWantedLevel() return 2 end
function getCharHealth() return 100 end
function getCharArmour() return 80 end
function getCurrentCharWeapon() return 24 end
function getAmmoInCharWeapon() return 97 end
function getPlayerMoney() return 1234567 end
function wait(ms) coroutine.yield(ms) end
package.preload['socket']=function() return {gettime=function() return time end} end
''')
script=Path(__file__).parents[1]/'Resources/barvikha_hud.lua'
lua.execute(script.read_text(encoding='utf-8'))
lua.execute('co=coroutine.create(main); assert(coroutine.resume(co)); assert(coroutine.resume(co)); assert(coroutine.resume(co))')
assert lua.globals().skin==8
for frame in range(125):
    lua.globals().time=frame/60
    lua.eval('onD3DPresent')()
texts=list(lua.globals().texts.values())
assert '1.234.567' in texts and '100%' in texts and '80%' in texts and 'ID 24' in texts
fps=[s for s in texts if 'PING:' in s]
assert any('FPS: 60' in s or 'FPS: 61' in s for s in fps)
assert all('PING: —' in s for s in fps)
reports=[json.loads(s)for s in lua.globals().reports.values()]
assert any(r['skinApplied']and r['divoSeen']for r in reports)
assert any(r['frameCallbackObserved']for r in reports)
assert not any('error'in r['stage']for r in reports)
assert lua.eval('onTouch')(1,0,80,238) is False
lua.eval('onD3DPresent')()
lua.globals().currentCar=401
assert lua.eval('onTouch')(1,0,600,266) is False
lua.execute('assert(coroutine.resume(co))')
assert lua.globals().created==411 and lua.globals().warped==7
assert lua.eval('onTouch')(1,0,1200,500) is None
lua.eval('onExitScript')()
print('PASS Lua 5.1: actual-state HUD, rendered-frame FPS, offline ping, skin 8, Divo slot 411, touch action')
