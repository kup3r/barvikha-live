script_name('Barvikha HUD and offline test')
script_author('barvikha-live')
script_version('0.13.0')

local imgui = require('mimgui')
local socket = require('socket')
local network = require('barvikha_network')
local ready, menu, firstDraw, drawFailed = false, false, false, false
local skinApplied, divoSeen = false, false
local root, action, font, dl, viewW, viewH, scale = nil, nil, nil, nil, 1280, 591, 1
local textures, buttons, fingers, previousKeys = {}, {}, {}, {}
local nativeImages, nativeSubmit, lastSubmit = {}, nil, -1
local mapOpen, mapZoom, mapU, mapV, mapRect = false, 1, 0.5, 0.5, nil
local okFFI, ffi = pcall(require, 'ffi')
if okFFI then
    ffi.cdef('int BarvikhaHUDSubmit(const char *json, size_t length);')
    local ok, fn = pcall(function() return ffi.C.BarvikhaHUDSubmit end)
    if ok then nativeSubmit=fn end
end
local fps, frames, sampleAt, lastFrame = nil, 0, nil, nil
local now = socket.gettime
local device, notice, noticeUntil = {}, nil, 0
local controlsInstalled, frameCount, lastCar = false, 0, nil
local offlineOnly, suspended = true, false
local pausePage, pauseState, showMetrics, showChat = 'main', nil, true, true
local offlineFrozen = false
imgui.DisableInput = true -- consume only our own hit regions, retain camera swipes

local function ped()
    local value = PLAYER_PED
    if type(value) == 'function' then value = value() end
    return value
end
local function player()
    local value = PLAYER_HANDLE
    if type(value) == 'function' then value = value() end
    return type(value) == 'number' and value or 0
end
local function report(stage, message)
    print('[Barvikha] ' .. stage .. ': ' .. tostring(message or ''))
    if not root then return end
    local f = io.open(root .. '/barvikha-hud-runtime.json', 'w')
    if f then
        f:write(string.format('{"stage":%q,"message":%q,"skinApplied":%s,"divoSeen":%s,"frameCallbackObserved":%s,"nativeHudHidden":%s,"squareRadar":%s,"offlineOnly":%s}',
            stage, tostring(message or ''), tostring(skinApplied), tostring(divoSeen), tostring(firstDraw), tostring(controlsInstalled), tostring(firstDraw), tostring(offlineOnly)))
        f:close()
    end
end
local function loadModel(id)
    requestModel(id)
    loadAllModelsNow()
    for _ = 1, 300 do
        if hasModelLoaded(id) then return true end
        wait(0)
    end
    return false
end
local function applySkin()
    if not loadModel(8) then report('skin-failed', 'Model 8 did not load'); return end
    setPlayerModel(player(), 8)
    skinApplied = true
    report('skin-applied', '1chel_v_kepke, model 8')
end
local function spawnDivo()
    local p = ped()
    if not p or not doesCharExist(p) then return end
    if isCharInAnyCar(p) then
        local vehicle = storeCarCharIsIn(p)
        if getCarModel(vehicle) == 411 then divoSeen = true; report('divo-ready', 'Existing offline slot 411'); return end
    end
    if not loadModel(411) then report('car-failed', 'Divo slot 411 did not load'); return end
    local x,y,z = getCharCoordinates(p)
    local vehicle = createCar(411, x+3, y, z+0.5)
    if vehicle and doesVehicleExist(vehicle) then
        changeCarColour(vehicle, 0, 1)
        warpCharIntoCar(p, vehicle)
        divoSeen = true
        report('divo-created', 'bugattidivo geometry in offline slot 411')
    else report('car-failed', 'createCar returned no vehicle') end
end
local function money(value)
    local sign = value < 0 and '-' or ''
    local result = tostring(math.floor(math.abs(value)))
    while true do
        local nextValue, n = result:gsub('^(%d+)(%d%d%d)', '%1.%2')
        result = nextValue
        if n == 0 then break end
    end
    return sign .. result
end

local function color(r,g,b,a) return r+g*256+b*65536+(a or 255)*16777216 end
local white, panelColor = color(245,247,250), color(35,45,55,195)
local function point(x,y) return imgui.ImVec2(x,y) end
local function box(x,y,w,h,c,r)
    dl:AddRectFilled(point(x,y),point(x+w,y+h),c or panelColor,(r or 10)*scale)
end
local function line(x,y,x2,y2,c,width)
    dl:AddLine(point(x,y),point(x2,y2),c or white,(width or 1)*scale)
end
local function text(value,x,y,size,c)
    dl:AddTextFontPtr(font,(size or 14)*scale,point(x,y),c or white,tostring(value))
end
local function nativeImage(name,x,y,w,h,c,extra)
    local entry=extra or {};entry.name=name;entry.x=x;entry.y=y;entry.w=w;entry.h=h
    entry.alpha=math.floor((c or white)/16777216)%256/255
    nativeImages[#nativeImages+1]=entry
end
local function submitNative(force)
    if not nativeSubmit or (not force and now()-lastSubmit<0.04) then return end
    lastSubmit=now()
    local sprites,regions={},{}
    for _,d in ipairs(nativeImages) do
        sprites[#sprites+1]=string.format('{"name":%q,"x":%.3f,"y":%.3f,"w":%.3f,"h":%.3f,"u":%.6f,"v":%.6f,"u2":%.6f,"v2":%.6f,"alpha":%.4f,"radius":%.3f,"radar":%s,"north":%s,"playerU":%.6f,"playerV":%.6f,"heading":%.3f}',d.name,d.x,d.y,d.w,d.h,d.u or 0,d.v or 0,d.u2 or 1,d.v2 or 1,d.alpha,d.radius or 0,tostring(d.radar or false),tostring(d.north or false),d.playerU or 0.5,d.playerV or 0.5,d.heading or 0)
    end
    for _,b in ipairs(buttons) do regions[#regions+1]=string.format('{"x":%.3f,"y":%.3f,"w":%.3f,"h":%.3f}',b.x,b.y,b.w,b.h) end
    local sw,sh=getScreenResolution()
    local json=string.format('{"active":true,"width":%.3f,"height":%.3f,"touchWidth":%.3f,"touchHeight":%.3f,"modal":%s,"images":[%s],"regions":[%s]}',viewW,viewH,sw,sh,tostring(menu or mapOpen),table.concat(sprites,','),table.concat(regions,','))
    if pauseState then json=json:sub(1,-2)..',"pause":'..encodeJson(pauseState,true)..'}' end
    nativeSubmit(json,#json)
end
local function icon(name,x,y,w,h,c)
    if nativeSubmit then nativeImage(name,x,y,w,h,c);return end
    local texture=textures[name]
    if texture then dl:AddImage(texture,point(x,y),point(x+w,y+h),point(0,0),point(1,1),c or white) end
end
local function message(value) notice=value; noticeUntil=now()+5 end
local function circle(x,y,r,c) dl:AddCircleFilled(point(x,y),r,c or panelColor,48) end
local function hit(id,x,y,w,h,key)
    buttons[#buttons+1]={id=id,x=x,y=y,w=w,h=h,key=key}
end
local function rectButton(id,label,x,y,w,h)
    box(x,y,w,h,panelColor,8);text(label,x+12*scale,y+9*scale,14);hit(id,x,y,w,h)
end
local function control(id,key,x,y,r,symbol,enabled)
    circle(x,y,r,enabled==false and color(35,45,55,165) or color(35,45,55,230))
    local c=enabled==false and color(245,247,250,85) or white
    if symbol=='gas' then
        box(x-13*scale,y-24*scale,26*scale,47*scale,c,5)
        for a=-1,1 do for b=-1,2 do circle(x+a*7*scale,y+b*9*scale-5*scale,2.2*scale,color(65,73,82)) end end
    elseif symbol=='brake' then
        box(x-24*scale,y-14*scale,48*scale,28*scale,c,5)
        for a=-1,1 do line(x+a*10*scale-5*scale,y+7*scale,x+a*10*scale+4*scale,y-7*scale,color(65,73,82),3) end
    elseif symbol=='park' then
        dl:AddCircle(point(x,y),r*0.57,c,32,2*scale)
        text('P',x-8*scale,y-15*scale,25,c)
        dl:AddCircle(point(x,y),r*0.76,c,32,2*scale)
    elseif symbol=='horn' then
        line(x-17*scale,y-6*scale,x+4*scale,y-6*scale,c,4)
        line(x-17*scale,y+6*scale,x+4*scale,y+6*scale,c,4)
        line(x-17*scale,y-6*scale,x-17*scale,y+6*scale,c,4)
        line(x+4*scale,y-6*scale,x+16*scale,y-14*scale,c,3)
        line(x+4*scale,y+6*scale,x+16*scale,y+14*scale,c,3)
        line(x+16*scale,y-14*scale,x+16*scale,y+14*scale,c,3)
    elseif symbol=='car' then icon('global_car',x-23*scale,y-19*scale,46*scale,38*scale,c)
    elseif symbol=='left' or symbol=='right' then icon('s_turn_'..symbol,x-r*0.60,y-r*0.60,r*1.20,r*1.20,c)
    elseif symbol=='run' then
        circle(x+3*scale,y-16*scale,5*scale,c)
        line(x+2*scale,y-8*scale,x-5*scale,y+4*scale,c,4)
        line(x-5*scale,y+4*scale,x-17*scale,y+18*scale,c,4)
        line(x-5*scale,y+4*scale,x+10*scale,y+9*scale,c,4)
        line(x+10*scale,y+9*scale,x+14*scale,y+22*scale,c,4)
        line(x,y-4*scale,x+15*scale,y-4*scale,c,3)
        line(x-2*scale,y-6*scale,x-14*scale,y-10*scale,c,3)
    elseif symbol=='jump' then text('^',x-12*scale,y-22*scale,36,c)
    elseif symbol=='fire' then
        dl:AddCircle(point(x,y),r*0.40,c,24,2*scale)
        line(x-r*0.68,y,x+r*0.68,y,c,2);line(x,y-r*0.68,x,y+r*0.68,c,2)
    elseif symbol=='trailer' then
        box(x-22*scale,y-9*scale,30*scale,18*scale,c,2)
        line(x+9*scale,y+5*scale,x+21*scale,y+5*scale,c,2)
        circle(x-12*scale,y+14*scale,4*scale,c);circle(x+3*scale,y+14*scale,4*scale,c)
    end
    hit(id,x-r,y-r,r*2,r*2,enabled~=false and key or nil)
end
local function hasPlayer() return ped() and doesCharExist(ped()) and isPlayerPlaying(player()) end
local function playerInCar() return hasPlayer() and isCharInAnyCar(ped()) end
local function radar(left,top)
    local size=174*scale
    local x,y=getCharCoordinates(ped())
    local span=720/6000
    local u=math.max(span/2,math.min(1-span/2,(x+3000)/6000))
    local v=math.max(span/2,math.min(1-span/2,(3000-y)/6000))
    if nativeSubmit then
        nativeImage('radar_atlas',left,top,size,size,white,{u=u-span/2,v=v-span/2,u2=u+span/2,v2=v+span/2,radius=14*scale,radar=true,north=true,playerU=math.max(0.05,math.min(0.95,0.5+((x+3000)/6000-u)/span)),playerV=math.max(0.05,math.min(0.95,0.5+((3000-y)/6000-v)/span)),heading=getCharHeading(ped())})
    else
        dl:AddImageRounded(textures.radar_atlas,point(left,top),point(left+size,top+size),point(u-span/2,v-span/2),point(u+span/2,v+span/2),white,14*scale)
    end
    hit('map',left,top,size,size)
    dl:AddRect(point(left,top),point(left+size,top+size),color(242,246,250,205),14*scale,nil,1.5*scale)
    local cx=left+size/2+((x+3000)/6000-u)/span*size
    local cy=top+size/2+((3000-y)/6000-v)/span*size
    cx=math.max(left+8*scale,math.min(left+size-8*scale,cx));cy=math.max(top+8*scale,math.min(top+size-8*scale,cy))
    local heading=math.rad(getCharHeading(ped()))
    local function arrowPoint(dx,dy)
        return point(cx+(dx*math.cos(heading)+dy*math.sin(heading))*scale,cy+(-dx*math.sin(heading)+dy*math.cos(heading))*scale)
    end
    dl:AddTriangleFilled(arrowPoint(0,-12),arrowPoint(-8,8),arrowPoint(8,8),color(15,24,29))
    dl:AddTriangleFilled(arrowPoint(0,-9),arrowPoint(-5,6),arrowPoint(5,6),white)
    circle(left+size/2,top+3*scale,11*scale,color(12,19,25,230))
    text('N',left+size/2-5*scale,top-6*scale,14)
end
local weapons={[0]='unarmed',[1]='brassknuckle',[2]='golfclub',[3]='nightstick',[4]='knife',[5]='baseballbat',[6]='shovel',[7]='poolcue',[8]='katana',[9]='chainsaw',[10]='dildo1',[11]='dildo2',[12]='vibe1',[13]='vibe2',[14]='flowers',[15]='cane',[16]='grenade',[17]='teargas',[18]='molotov',[22]='pistol',[23]='pistol_silenced',[24]='desert_eagle',[25]='shotgun',[26]='sawnoff',[27]='spas12',[28]='micro_uzi',[29]='mp5',[30]='ak47',[31]='m4',[32]='tec9',[33]='countryrifle',[34]='sniperrifle',[35]='rlauncher',[36]='rlauncher_hs',[37]='fthrower',[38]='minigun',[39]='satchel_charge',[40]='detonator',[41]='spraycan',[42]='extinguisher',[43]='camera',[44]='nightvision',[45]='infrared'}
local function draw()
    local io=imgui.GetIO();viewW,viewH=io.DisplaySize.x,io.DisplaySize.y
    if viewW<=0 or viewH<=0 then return end
    scale=viewH/591
    dl=imgui.GetBackgroundDrawList();buttons={};nativeImages={}
    local left=math.max(18*scale,viewW*(device.safeLeft or 0.055))
    local right=math.max(18*scale,viewW*(device.safeRight or 0.035))
    local top=math.max(0,viewH*(device.safeTop or 0))
    local bottom=math.max(16*scale,viewH*(device.safeBottom or 0.025))
    box(left+19*scale,top+14*scale,25*scale,9*scale,color(220,231,235,180),3)
    if device.batteryLevel and device.batteryLevel>=0 then box(left+21*scale,top+16*scale,21*scale*device.batteryLevel,5*scale,color(106,241,79),1) end
    box(left+44*scale,top+17*scale,2*scale,4*scale,color(220,231,235,180),1)
    if menu then
        pauseState=network.profile(ped(),player());pauseState.page=pausePage;pauseState.showMetrics=showMetrics;pauseState.showChat=showChat
        local ps=viewH/720;local ox=(viewW-1280*ps)/2
        local function region(id,x,y,w,h) hit(id,ox+x*ps,y*ps,w*ps,h*ps) end
        for i,id in ipairs({'pause-resume','pause-map','pause-settings','pause-stats','pause-help','pause-exit'}) do region(id,128,153+(i-1)*75,400,63) end
        if pausePage=='settings' then
            region('pause-metrics',602,247,523,58);region('pause-chat',602,321,523,58)
            if offlineOnly then region('divo',602,410,250,52);region('skin',866,410,259,52) end
        elseif pausePage=='exit' then region('pause-exit-confirm',602,388,250,59);region('pause-cancel',875,388,250,59) end
        -- All pause pixels (including text) are drawn in one UIKit layer.
        -- A full-screen PNG above ImGui would otherwise cover its labels.
        if not nativeSubmit then
            box(0,0,viewW,viewH,color(12,12,12,248),0)
            text('ПАУЗА · '..pauseState.nickname,ox+575*ps,164*ps,26)
            local labels={'Продолжить','Карта','Настройки','Статистика','Справка','Выход из игры'}
            for i,v in ipairs(labels) do box(ox+128*ps,(153+(i-1)*75)*ps,400*ps,63*ps,panelColor,15);text(v,ox+160*ps,(170+(i-1)*75)*ps,22) end
        end
        submitNative(false);return
    end
    pauseState=nil
    if not offlineOnly and not network.spawned then
        -- Preserve original class-selection, textdraw and login controls until
        -- an observed InitGame plus the native spawned state confirm gameplay.
        box(left,viewH-bottom-29*scale,math.min(660*scale,viewW-left-right),28*scale,panelColor,8)
        text(network.status(),left+10*scale,viewH-bottom-24*scale,12)
        icon('global_settings',viewW-right-35*scale,top+12*scale,27*scale,27*scale)
        hit('menu',viewW-right-44*scale,top+5*scale,44*scale,44*scale)
        submitNative(false)
        if not firstDraw then firstDraw=true;report('waiting-server','Native authentication and class controls preserved') end
        return
    end
    local ping='-'
    if not offlineOnly and network.initialized and type(isSampAvailable)=='function' and isSampAvailable() then
        local ok,id=sampGetPlayerIdByCharHandle(ped())
        if ok then ping=tostring(sampGetPlayerPing(id)) end
    end
    if showMetrics then text('PING: '..ping..'   FPS: '..(fps and string.format('%.0f',fps) or '-'),left+54*scale,top+11*scale,11) end
    radar(left,top+33*scale)
    box(left,top+220*scale,39*scale,38*scale,panelColor,8)
    icon('global_settings',left+8*scale,top+227*scale,23*scale,23*scale);hit('menu',left,top+220*scale,39*scale,45*scale)
    text('МЕНЮ',left+4*scale,top+263*scale,9)
    box(left+64*scale,top+220*scale,39*scale,38*scale,panelColor,8)
    -- Calendar is a vector, not a missing Unicode glyph.
    dl:AddRect(point(left+73*scale,top+230*scale),point(left+94*scale,top+249*scale),white,3*scale,nil,1.5*scale)
    line(left+73*scale,top+235*scale,left+94*scale,top+235*scale)
    line(left+78*scale,top+227*scale,left+78*scale,top+232*scale);line(left+89*scale,top+227*scale,left+89*scale,top+232*scale)
    text('ЗАДАНИЯ',left+61*scale,top+263*scale,9);hit('tasks',left+64*scale,top+220*scale,39*scale,45*scale)
    box(left+128*scale,top+220*scale,39*scale,38*scale,color(162,42,33,225),8)
    icon('hud2_logo',left+137*scale,top+223*scale,21*scale,32*scale);hit('project',left+128*scale,top+220*scale,39*scale,45*scale)
    text('БАРВИХА РП',left+120*scale,top+263*scale,9)
    box(left+65*scale,top+284*scale,44*scale,27*scale,panelColor,6)
    line(left+80*scale,top+294*scale,left+87*scale,top+300*scale);line(left+87*scale,top+300*scale,left+94*scale,top+294*scale)
    hit('menu',left+65*scale,top+284*scale,44*scale,27*scale)

    local x=viewW-right-328*scale
    box(x+66*scale,top+24*scale,262*scale,39*scale,panelColor,10)
    box(x+20*scale,top+24*scale,38*scale,39*scale,panelColor,8)
    dl:AddRect(point(x+28*scale,top+37*scale),point(x+50*scale,top+51*scale),white,2*scale,nil,1.4*scale)
    line(x+28*scale,top+37*scale,x+39*scale,top+45*scale);line(x+39*scale,top+45*scale,x+50*scale,top+37*scale)
    hit('messages',x+20*scale,top+24*scale,38*scale,39*scale)
    local h,m=getTimeOfDay();text(string.format('%02d:%02d',h,m),x+80*scale,top+29*scale,23)
    text(os.date('%d.%m.%Y'),x+245*scale,top+27*scale,9)
    local wanted=math.max(0,math.min(6,storeWantedLevel(player())))
    for i=1,6 do icon('hud2_icon_wanted',x+(221+i*15)*scale,top+44*scale,13*scale,13*scale,i<=wanted and color(255,193,82) or color(121,129,139,120)) end
    box(x,top+71*scale,328*scale,89*scale,panelColor,14)
    local hp,armour=getCharHealth(ped()),getCharArmour(ped())
    local stats={{hp,'hud1_icon_health',color(253,62,94)},{armour,'hud2_icon_armour',color(26,194,239)},{nil,'hud2_icon_satiety',color(255,169,47)}}
    for i,stat in ipairs(stats) do
        local sy=top+(88+(i-1)*24)*scale
        icon(stat[2],x+13*scale,sy-5*scale,17*scale,17*scale)
        box(x+40*scale,sy,147*scale,9*scale,color(20,27,33,180),5)
        if stat[1] then box(x+40*scale,sy,147*scale*math.max(0,math.min(100,stat[1]))/100,9*scale,stat[3],5) end
        text(stat[1] and string.format('%d%%',stat[1]) or '-',x+195*scale,sy-4*scale,13)
    end
    box(x+244*scale,top+77*scale,76*scale,76*scale,color(48,61,71,200),11)
    dl:AddRect(point(x+244*scale,top+77*scale),point(x+320*scale,top+153*scale),color(177,194,205,140),11*scale,nil,scale)
    local weapon=getCurrentCharWeapon(ped())
    icon('hud_weapon_'..(weapons[weapon] or 'unarmed'),x+255*scale,top+86*scale,54*scale,54*scale)
    if weapon>15 then text(getAmmoInCharWeapon(ped(),weapon),x+264*scale,top+139*scale,10) end
    hit('weapon',x+244*scale,top+77*scale,76*scale,76*scale,5)
    box(x+125*scale,top+170*scale,203*scale,35*scale,panelColor,10)
    box(x+75*scale,top+170*scale,43*scale,35*scale,panelColor,9)
    icon('global_wallet_icon',x+83*scale,top+179*scale,27*scale,20*scale)
    text(money(getPlayerMoney(player())),x+137*scale,top+174*scale,24)
    local chatX=left+190*scale;local chatW=x-chatX-24*scale
    if chatW>160*scale and showChat then
        box(chatX,top+21*scale,chatW,42*scale,panelColor,12)
        text(notice and now()<noticeUntil and notice or network.status(),chatX+12*scale,top+31*scale,13,color(219,228,236))
    end
    local cx=left+96*scale;local cy=viewH-bottom-99*scale
    circle(cx,cy,68*scale,color(23,32,40,100));dl:AddCircle(point(cx,cy),68*scale,color(221,229,235,100),64,scale)
    local dx,dy=0,0
    for _,finger in pairs(fingers) do if finger.id=='joystick' then dx,dy=finger.dx or 0,finger.dy or 0 end end
    circle(cx+dx*40*scale,cy+dy*40*scale,29*scale,color(222,226,230,165))
    hit('joystick',cx-72*scale,cy-72*scale,144*scale,144*scale)
    local rx=viewW-right-44*scale;local base=viewH-bottom-70*scale
    if playerInCar() then
        control('horn',18,rx,top+255*scale,27*scale,'horn')
        control('trailer',nil,rx,top+326*scale,32*scale,'trailer',false)
        control('park',6,rx,top+405*scale,36*scale,'park')
        -- Turn signals require a vehicle/network indicator API; show their
        -- unavailable state rather than sending unrelated steering keys.
        control('signal-left',nil,rx-172*scale,top+366*scale,24*scale,'left',false)
        control('signal-right',nil,rx-113*scale,top+366*scale,24*scale,'right',false)
        control('brake',14,rx-133*scale,base,45*scale,'brake')
        control('gas',16,rx,base,45*scale,'gas')
        control('exit',15,rx-80*scale,top+270*scale,25*scale,'car')
    else
        control('enter',15,rx,top+285*scale,31*scale,'car')
        control('fire',17,rx,top+365*scale,36*scale,'fire')
        control('jump',14,rx-95*scale,base,32*scale,'jump')
        control('run',16,rx,base,43*scale,'run')
    end
    if mapOpen then
        nativeImages={};buttons={}
        box(0,0,viewW,viewH,color(12,18,24,245),0)
        local side=math.min(viewH-110*scale,viewW-230*scale)
        mapRect={x=viewW/2-side/2,y=70*scale,w=side,h=side}
        local span=1/mapZoom
        mapU=math.max(span/2,math.min(1-span/2,mapU));mapV=math.max(span/2,math.min(1-span/2,mapV))
        local px,py=getCharCoordinates(ped());local pu=0.5+((px+3000)/6000-mapU)/span;local pv=0.5+((3000-py)/6000-mapV)/span
        if nativeSubmit then
            nativeImage('radar_atlas',mapRect.x,mapRect.y,side,side,white,{u=mapU-span/2,v=mapV-span/2,u2=mapU+span/2,v2=mapV+span/2,radius=12*scale,radar=pu>=0 and pu<=1 and pv>=0 and pv<=1,playerU=pu,playerV=pv,heading=getCharHeading(ped())})
        else dl:AddImageRounded(textures.radar_atlas,point(mapRect.x,mapRect.y),point(mapRect.x+side,mapRect.y+side),point(mapU-span/2,mapV-span/2),point(mapU+span/2,mapV+span/2),white,12*scale) end
        text('КАРТА БАРВИХИ',mapRect.x,23*scale,23)
        text('Перетаскивай карту пальцем',mapRect.x,viewH-28*scale,12)
        hit('map-pan',mapRect.x,mapRect.y,side,side)
        rectButton('map-close','ЗАКРЫТЬ',viewW-right-125*scale,23*scale,125*scale,37*scale)
        rectButton('map-plus','+',mapRect.x+side+15*scale,100*scale,48*scale,42*scale)
        rectButton('map-minus','-',mapRect.x+side+15*scale,152*scale,48*scale,42*scale)
        rectButton('map-center','Я',mapRect.x+side+15*scale,204*scale,48*scale,42*scale)
    end
    submitNative(false)
    if not firstDraw then firstDraw=true;report('hud-drawing' ,'ImGui, cache font and original Barvikha sprites; native HUD replacement ready') end
end

local function releaseKeys()
    for key in pairs(previousKeys) do setGameKeyState(key,0) end
    previousKeys={}
end
local function releaseInputs() fingers={};releaseKeys() end
local function inside(b,x,y) return x>=b.x and x<=b.x+b.w and y>=b.y and y<=b.y+b.h end
local function touchAction(id)
    if id=='menu' or id=='map' then menu=true;pausePage='main';releaseInputs()
    elseif id=='pause-resume' then menu=false;mapOpen=false;pauseState=nil;releaseInputs()
    elseif id=='pause-map' then
        mapOpen=true;menu=false;releaseInputs();local x,y=getCharCoordinates(ped());mapU,mapV=(x+3000)/6000,(3000-y)/6000
    elseif id=='map-close' then mapOpen=false;menu=true;pausePage='main';releaseInputs()
    elseif id=='pause-settings' then pausePage='settings'
    elseif id=='pause-stats' then pausePage='stats'
    elseif id=='pause-help' then pausePage='help'
    elseif id=='pause-exit' then pausePage='exit'
    elseif id=='pause-cancel' then pausePage='main'
    elseif id=='pause-exit-confirm' then
        if nativeSubmit then local json='{"command":"exit"}';nativeSubmit(json,#json) end
    elseif id=='pause-metrics' or id=='pause-chat' then
        if id=='pause-metrics' then showMetrics=not showMetrics else showChat=not showChat end
        local f=io.open(root..'/barvikha-hud-settings.json','w');if f then f:write(encodeJson({showMetrics=showMetrics,showChat=showChat},true));f:close() end
    elseif id=='map-plus' then mapZoom=math.min(12,mapZoom*1.5)
    elseif id=='map-minus' then mapZoom=math.max(1,mapZoom/1.5)
    elseif id=='map-center' then local x,y=getCharCoordinates(ped());mapU,mapV=(x+3000)/6000,(3000-y)/6000
    elseif id=='close' then menu=false
    elseif (id=='divo' or id=='skin') and offlineOnly then action=id;menu=false
    elseif id=='tasks' then message('Задания появятся после подключения игрового мода.')
    elseif id=='messages' then message('Сообщения сервера недоступны в автономном режиме.')
    elseif id=='project' then message('Барвиха РП · автономная проверка клиента')
    elseif id=='trailer' then message('В этой версии нет подключения прицепа к HUD.')
    elseif id=='signal-left' or id=='signal-right' then message('Поворотники пока недоступны.') end
end
function onTouch(kind,id,x,y)
    if not ready or drawFailed or not firstDraw then return end
    local sw,sh=getScreenResolution()
    -- AL touch coordinates and ImGui pixels can differ on a Retina display.
    x,y=x*viewW/sw,y*viewH/sh
    local finger=fingers[id]
    if kind==1 then
        fingers[id]=nil
        if finger then
            if not finger.key and finger.id~='joystick' and inside(finger.bounds,x,y) then touchAction(finger.id) end
            return false
        end
    elseif finger then
        if finger.id=='map-pan' then
            mapU=mapU-(x-(finger.x or x))/mapRect.w/mapZoom
            mapV=mapV-(y-(finger.y or y))/mapRect.h/mapZoom
            finger.x,finger.y=x,y
        elseif finger.id=='joystick' then
            local b=finger.bounds;local dx=(x-b.x-b.w/2)/(b.w*0.35);local dy=(y-b.y-b.h/2)/(b.h*0.35)
            local length=math.max(1,math.sqrt(dx*dx+dy*dy));finger.dx,finger.dy=dx/length,dy/length
        elseif finger.key then finger.inside=inside(finger.bounds,x,y) end
        return false
    elseif kind==2 then
        for i=#buttons,1,-1 do
            local b=buttons[i]
            if inside(b,x,y) then
                fingers[id]={id=b.id,key=b.key,bounds=b,inside=true,dx=0,dy=0,x=x,y=y};return false
            end
        end
    end
    if menu or mapOpen then return false end
end
local function tickInputs()
    if isGamePaused() or isPauseMenuActive() then releaseInputs();return end
    if menu or mapOpen then releaseKeys();return end
    local keys={}
    for _,finger in pairs(fingers) do
        if finger.id=='joystick' then
            keys[0]=math.floor((finger.dx or 0)*127);if not playerInCar() then keys[1]=math.floor((finger.dy or 0)*127) end
        elseif finger.key and finger.inside then keys[finger.key]=255 end
    end
    for key in pairs(previousKeys) do if keys[key]==nil then setGameKeyState(key,0) end end
    for key,value in pairs(keys) do setGameKeyState(key,value) end
    previousKeys=keys
end
local function installControls()
    -- Do this only after a complete successful ImGui frame, keeping camera/look
    -- regions. Own multi-touch actions send documented game keys each tick.
    displayHud(false);displayRadar(false)
    for _,id in ipairs({0,1,2,3,4,5,6,7,11,12,16,17,18,19,20,21,22,23,24,27,29,30,31,33,34,0x9e,0xa0,0xa1,0xa7,0xa8,0xac,0xad}) do deleteWidget(id) end
    if not controlsInstalled then controlsInstalled=true;report('hud-replaced','Native HUD hidden; custom multi-touch controls active') end
end
imgui.OnInitialize(function()
    local folder=getGameDirectory()..'/mods/AL Loader/barvikha-hud/'
    font=imgui.GetIO().Fonts:AddFontFromFileTTF(getGameDirectory()..'/SAMP/fonts/ttnorms-bold.ttf',64,nil,imgui.GetIO().Fonts:GetGlyphRangesCyrillic())
    assert(font~=nil,'Barvikha Cyrillic font did not load')
    local file=assert(io.open(folder..'assets.json','r'));local manifest=file:read('*a');file:close()
    for name in manifest:gmatch('"name"%s*:%s*"([%w_%-]+)"') do
        if not nativeSubmit and not name:match('^radar%d+$') then textures[name]=imgui.CreateTextureFromFile(folder..name..'.png') end
    end
    if not nativeSubmit then
        textures.radar_atlas=imgui.CreateTextureFromFile(folder..'radar_atlas.png')
        assert(textures.radar_atlas and textures.hud_weapon_unarmed and textures.hud1_icon_health,'Required Barvikha HUD texture did not load')
    end
    report('image-backend',nativeSubmit and 'UIKit images and native finger capture' or 'Fallback mimgui images; native adapter unavailable')
end)
local subscription=imgui.OnFrame(function()
    return ready and not drawFailed and not suspended and not isPauseMenuActive() and hasPlayer()
end,function()
    local ok,err=pcall(draw)
    if not ok then
        drawFailed=true;releaseInputs();displayHud(true);displayRadar(true);report('hud-draw-error',err)
    end
end)
subscription.HideCursor=true;subscription.LockPlayer=false
function onD3DPresent()
    local time=now()
    local dialog=not offlineOnly and type(sampIsDialogActive)=='function' and sampIsDialogActive()
    if dialog and not suspended then
        suspended=true;menu=false;mapOpen=false;pauseState=nil;releaseInputs()
        if nativeSubmit then local json='{"active":true,"suspended":true}';nativeSubmit(json,#json) end
    elseif not dialog then suspended=false end
    if (lastFrame and time-lastFrame>0.5) or isGamePaused() or isPauseMenuActive() or (ready and not hasPlayer()) then releaseInputs() end
    lastFrame=time
    if not sampleAt or time<sampleAt or time-sampleAt>5 then sampleAt=time;frames=0;fps=nil end
    frames=frames+1
    if time-sampleAt>=1 then fps=frames/(time-sampleAt);frames=0;sampleAt=time end
end
function main()
    root=getGameDirectory()
    network.init(root)
    local prefs=io.open(root..'/barvikha-hud-settings.json','r')
    if prefs then local body=prefs:read('*a');prefs:close();local ok,value=pcall(decodeJson,body);if ok and type(value)=='table' then showMetrics=value.showMetrics~=false;showChat=value.showChat~=false end end
    local session=io.open(root..'/barvikha-session.json','r')
    if session then local body=session:read('*a');session:close();offlineOnly=not body:match('"offlineOnly"%s*:%s*false') end
    local f=io.open(root..'/barvikha-device.json','r')
    if f then local json=f:read('*a');f:close();for k,v in json:gmatch('"([%w]+)"%s*:%s*([%d%.%-]+)') do device[k]=tonumber(v) end end
    report('script-loaded','Waiting for real player')
    while not isPlayerPlaying(player()) or not ped() or not doesCharExist(ped()) do network.poll();wait(0) end
    ready=true
    local ok,err
    if offlineOnly then
        wait(1500)
        ok,err=pcall(applySkin);if not ok then report('skin-error',err) end
        wait(250)
        ok,err=pcall(spawnDivo);if not ok then report('car-error',err) end
    end
    while true do
        wait(0);frameCount=frameCount+1;network.poll()
        local freeze=offlineOnly and (menu or mapOpen) and not suspended
        if freeze~=offlineFrozen then if type(setTimeScale)=='function' then setTimeScale(freeze and 0 or 1) end;offlineFrozen=freeze end
        if firstDraw and not drawFailed and not suspended and hasPlayer() and (offlineOnly or network.spawned) then
            if not controlsInstalled or frameCount%30==0 then installControls() end
            local car=playerInCar();if lastCar~=nil and lastCar~=car then releaseInputs() end;lastCar=car
            tickInputs()
        else
            releaseInputs()
        end
        local pending=action;action=nil
        if pending and offlineOnly then ok,err=pcall(pending=='divo' and spawnDivo or applySkin);if not ok then report('action-error',err) end end
    end
end
function onExitScript()
    if offlineFrozen and type(setTimeScale)=='function' then setTimeScale(1) end
    releaseInputs();displayHud(true);displayRadar(true)
    if nativeSubmit then local json='{"active":false}';nativeSubmit(json,#json) end
end
