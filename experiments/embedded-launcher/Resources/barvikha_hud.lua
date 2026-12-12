script_name('Barvikha HUD and offline test')
script_author('barvikha-live')
script_version('0.10.0')

local font, small, ready, menu = nil, nil, false, false
local textures, buttons, chat = {}, {}, {}
local fps, frames, sampleAt, now = nil, 0, nil, nil
local skinApplied, divoSeen, firstDraw = false, false, false
local drawFailed, root, scale = false, nil, 1
local action = nil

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
        f:write(string.format('{"stage":%q,"message":%q,"skinApplied":%s,"divoSeen":%s,"frameCallbackObserved":%s,"offlineOnly":true}',
            stage, tostring(message or ''), tostring(skinApplied), tostring(divoSeen), tostring(firstDraw)))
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
local function text(value,x,y,color)
    renderFontDrawText(font,tostring(value),x,y,color or 0xFFFFFFFF)
end
local function panel(x,y,w,h)
    renderDrawBoxWithBorder(x,y,w,h,0xE039414C,scale,0x887B8797)
end
local function icon(name,x,y,w,h)
    if textures[name] then renderDrawTexture(textures[name],x,y,w,h,0,0xFFFFFFFF) end
end
local function button(id,label,x,y,w,h)
    panel(x,y,w,h)
    text(label,x+9*scale,y+6*scale)
    buttons[#buttons+1]={id=id,x=x,y=y,w=w,h=h}
end
local function bar(x,y,w,value,color,label)
    renderDrawBox(x,y,w,9*scale,0xAA161D26)
    renderDrawBox(x,y,w*math.max(0,math.min(100,value))/100,9*scale,color)
    renderFontDrawText(small,label,x+w+8*scale,y-4*scale,0xFFFFFFFF)
end
local function draw()
    if not ready then return end
    local sw,sh = getScreenResolution()
    if sw <= 0 or sh <= 0 then return end
    scale=sh/591
    buttons={}
    local time = now()
    if not sampleAt or time < sampleAt or time-sampleAt > 5 then sampleAt=time; frames=0; fps=nil end
    frames=frames+1
    if time-sampleAt >= 1 then fps=frames/(time-sampleAt); frames=0; sampleAt=time end
    local p=ped()
    if not p or not doesCharExist(p) then return end
    local left=math.max(18*scale,sw*0.05)
    renderDrawBox(left,7*scale,218*scale,21*scale,0xB52C3541)
    renderFontDrawText(small,string.format('PING: —   FPS: %s',fps and string.format('%.0f',fps) or '—'),left+9*scale,10*scale,0xFFEAF3FA)
    -- Native radar and touch controls retain their live world/input bindings.
    button('menu','МЕНЮ',left+5*scale,223*scale,91*scale,32*scale)
    local x=sw-352*scale
    panel(x,19*scale,322*scale,39*scale)
    local hours,minutes=getTimeOfDay()
    text(string.format('%02d:%02d',hours,minutes),x+14*scale,25*scale)
    renderFontDrawText(small,os.date('%d.%m.%Y'),x+209*scale,23*scale,0xFFCAD4DF)
    local wanted=storeWantedLevel(player())
    text(string.rep('★',math.max(0,math.min(6,wanted))),x+207*scale,38*scale,0xFFFFCA60)
    panel(x,66*scale,322*scale,92*scale)
    local health,armour=getCharHealth(p),getCharArmour(p)
    text('♥',x+13*scale,75*scale,0xFFFF475E)
    icon('armoricon',x+12*scale,105*scale,18*scale,18*scale)
    text('≡',x+14*scale,132*scale,0xFFFFB846)
    bar(x+39*scale,82*scale,145*scale,health,0xFFFF405B,string.format('%d%%',health))
    bar(x+39*scale,109*scale,145*scale,armour,0xFF15BFFF,string.format('%d%%',armour))
    bar(x+39*scale,136*scale,145*scale,0,0xFFFFAB3C,'—') -- hunger requires Barvikha server state
    panel(x+244*scale,74*scale,69*scale,76*scale)
    local weapon=getCurrentCharWeapon(p)
    text(weapon==0 and 'КУЛАК' or ('ID '..weapon),x+252*scale,98*scale)
    if weapon~=0 then renderFontDrawText(small,tostring(getAmmoInCharWeapon(p,weapon)),x+253*scale,124*scale,0xFFE6EDF7) end
    panel(x+87*scale,168*scale,235*scale,35*scale)
    icon('global_wallet_icon',x+98*scale,176*scale,23*scale,21*scale)
    text(money(getPlayerMoney(player())),x+133*scale,174*scale)
    local chatX=left+225*scale
    local chatW=x-chatX-21*scale
    if chatW > 180*scale then
        panel(chatX,19*scale,chatW,70*scale)
        renderFontDrawText(small,'БАРВИХА · АВТОНОМНЫЙ ТЕСТ',chatX+12*scale,29*scale,0xFFB4E96F)
        renderFontDrawText(small,'Сервер не подключён',chatX+12*scale,51*scale,0xFFD0D8E2)
    end
    if menu then
        local mx,my=sw/2-180*scale,sh/2-105*scale
        panel(mx,my,360*scale,210*scale)
        text('БАРВИХА · ТЕСТ КЛИЕНТА',mx+22*scale,my+16*scale)
        button('divo','BUGATTI DIVO',mx+22*scale,my+58*scale,316*scale,37*scale)
        button('skin','СКИН БАРВИХИ',mx+22*scale,my+106*scale,316*scale,37*scale)
        button('close','ЗАКРЫТЬ',mx+22*scale,my+154*scale,316*scale,37*scale)
    end
    if not firstDraw then firstDraw=true; report('hud-drawing','Render callback active; native controls retained') end
end
function onD3DPresent()
    if drawFailed then return end
    local ok,err=pcall(draw)
    if not ok then drawFailed=true; report('hud-draw-error',err) end
end
function onTouch(kind,id,x,y)
    if not ready or drawFailed then return end
    for i=#buttons,1,-1 do
        local b=buttons[i]
        if x>=b.x and x<=b.x+b.w and y>=b.y and y<=b.y+b.h then
            if kind==1 then
                if b.id=='menu' then menu=not menu
                elseif b.id=='close' then menu=false
                else action=b.id; menu=false end
            end
            return false
        end
    end
    if menu then return false end
end
function main()
    root=getGameDirectory()
    local socket=require('socket')
    now=socket.gettime -- elapsed wall time, sampled from actual rendered frames
    local sw,sh=getScreenResolution(); scale=sh/591
    font=renderCreateFont('Arial',17*scale,5)
    small=renderCreateFont('Arial',12*scale,5)
    local folder=root..'/mods/AL Loader/barvikha-hud/'
    for _,name in ipairs({'armoricon','global_wallet_icon','s_turn_left','s_turn_right'}) do
        textures[name]=renderLoadTextureFromFile(folder..name..'.png')
    end
    report('script-loaded','Waiting for real player')
    while not isPlayerPlaying(player()) or not ped() or not doesCharExist(ped()) do wait(0) end
    ready=true
    wait(1500)
    local ok,err=pcall(applySkin)
    if not ok then report('skin-error',err) end
    wait(250)
    ok,err=pcall(spawnDivo)
    if not ok then report('car-error',err) end
    while true do
        wait(0)
        local pending=action; action=nil
        if pending then
            ok,err=pcall(pending=='divo' and spawnDivo or applySkin)
            if not ok then report('action-error',err) end
        end
    end
end
function onExitScript()
    if font then renderReleaseFont(font) end
    if small then renderReleaseFont(small) end
    for _,texture in pairs(textures) do if texture then renderReleaseTexture(texture) end end
end
