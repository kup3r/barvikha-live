-- Observe ordinary SA-MP events. Never forge login packets or dialog IDs.
local M={offline=true,phase='offline',rpc={},events={},messages={},transportAccepted=false,initialized=false,spawned=false,dialogCount=0,textdrawCount=0}
local clock=require('socket').gettime
local root,lastWrite,started=nil,-1,clock()
local function safe(fn,...)
    if type(fn)~='function' then return nil end
    local ok,a,b=pcall(fn,...);if ok then return a,b end
end
local function utf8(value)
    value=tostring(value or '')
    -- The server uses the legacy Cyrillic code page. ASCII is unchanged.
    return safe(al_cp1251_to_utf8,value) or value
end
local function event(name)
    if M.offline then return end
    M.events[name]=(M.events[name] or 0)+1
end
function M.init(path)
    root=path
    local f=io.open(root..'/barvikha-session.json','r')
    if f then local body=f:read('*a');f:close();M.session=safe(decodeJson,body) end
    M.session=M.session or {};M.offline=M.session.offlineOnly~=false
    M.phase=M.offline and 'offline' or 'connecting';started=clock();lastWrite=-1
end
local ok,ev=pcall(require,'samp.events')
M.eventAPI=ok
if ok then
    function ev.onConnectionRequestAccepted() event('transportAccepted');if not M.offline then M.transportAccepted=true;M.phase='awaiting-init' end end
    function ev.onInitGame(id,name)
        event('initGame');if M.offline then return end
        M.initialized=true;M.playerID=id;M.serverName=utf8(name);M.phase='awaiting-spawn'
    end
    function ev.onShowDialog(id,style)
        event('showDialog');if M.offline then return end
        M.dialogCount=M.dialogCount+1;M.lastDialogID=id;M.lastDialogStyle=style
        -- Do not log title/body/input or intercept the genuine server dialog.
    end
    function ev.onSendDialogResponse(id,button)
        event('dialogResponse');if not M.offline then M.lastResponseDialogID=id;M.lastResponseButton=button end
    end
    function ev.onShowTextDraw() event('showTextDraw');if not M.offline then M.textdrawCount=M.textdrawCount+1 end end
    function ev.onSetSpawnInfo() event('spawnInfo') end
    function ev.onSetPlayerPos() event('setPlayerPos') end
    function ev.onRequestClassResponse() event('classResponse') end
    function ev.onRequestSpawnResponse() event('spawnResponse') end
    function ev.onSendRequestSpawn() event('requestSpawn') end
    function ev.onSendSpawn() event('sendSpawn') end
    function ev.onServerMessage(_,text)
        event('serverMessage');if M.offline then return end
        -- Display transient chat only. No chat/password bodies in diagnostics.
        local value=utf8(text):gsub('{%x%x%x%x%x%x}',''):sub(1,600)
        M.messages[#M.messages+1]=value;if #M.messages>16 then table.remove(M.messages,1) end
    end
    for name,phase in pairs({onConnectionLost='connection-lost',onConnectionClosed='closed',onConnectionAttemptFailed='failed',onConnectionBanned='banned',onConnectionNoFreeSlot='full',onConnectionPasswordInvalid='server-password',onConnectionRejected='rejected'}) do
        local eventName,phaseName=name,phase
        ev[name]=function(reason) event(eventName);if not M.offline then M.phase=phaseName;M.spawned=false;M.lastRejection=tonumber(reason) end end
    end
end
if type(addEventHandler)=='function' then
    addEventHandler('onReceiveRpc',function(id)
        if not M.offline and type(id)=='number' and id>=0 and id<=255 then M.rpc[tostring(id)]=(M.rpc[tostring(id)] or 0)+1 end
    end)
end
function M.poll()
    if not root then return end
    if not M.offline then
        M.available=safe(isSampAvailable)==true
        M.spawned=M.initialized and M.available and safe(sampIsLocalPlayerSpawned)==true
        M.dialogActive=safe(sampIsDialogActive)==true
        if not M.dialogActive and M.phase=='server-dialog' then M.phase='awaiting-spawn' end
        if M.available then
            local found,id=safe(sampGetPlayerIdByCharHandle,type(PLAYER_PED)=='function' and PLAYER_PED() or PLAYER_PED)
            if found then M.playerID=id end
        end
        if M.spawned then M.phase='spawned' elseif M.dialogActive then M.phase='server-dialog' end
    end
    if clock()-lastWrite<1 then return end;lastWrite=clock()
    local data={offlineOnly=M.offline,launchID=M.session.launchID,version=M.session.version,endpoint=M.session.host and (M.session.host..':'..tostring(M.session.port)),phase=M.phase,
        eventAPI=M.eventAPI,transportAccepted=M.transportAccepted,initGameObserved=M.initialized,sampAvailable=M.available,
        localPlayerSpawned=M.spawned,dialogActive=M.dialogActive,dialogCount=M.dialogCount,textdrawCount=M.textdrawCount,
        lastDialogID=M.lastDialogID,lastDialogStyle=M.lastDialogStyle,lastResponseDialogID=M.lastResponseDialogID,
        lastResponseButton=M.lastResponseButton,lastRejection=M.lastRejection,seconds=math.floor(clock()-started),events=M.events,rpc=M.rpc}
    local encoded=safe(encodeJson,data,true)
    if encoded then local f=io.open(root..'/barvikha-network.json','w');if f then f:write(encoded);f:close() end end
end
function M.status()
    if M.offline then return 'Автономный режим. Сервер не подключён.' end
    local labels={connecting='Подключение к серверу…',['awaiting-init']='Транспорт подключён. Ожидание сервера…',
        ['awaiting-spawn']='Сервер ответил. Ожидание входа или спавна.', ['server-dialog']='Сервер открыл окно входа.',
        spawned='Игровой персонаж получен от сервера.',failed='Сервер не отвечает.',closed='Сервер закрыл соединение.',
        ['connection-lost']='Соединение потеряно.',banned='Сервер отказал во входе.',full='Сервер заполнен.',
        ['server-password']='Сервер требует пароль подключения.',rejected='Сервер отклонил клиент.'}
    return labels[M.phase] or 'Ожидание сервера…'
end
function M.profile(ped,player)
    local id=M.initialized and M.playerID or nil
    local name=not M.offline and id and safe(sampGetPlayerNickname,id) or M.session.nickname
    return {nickname=name and utf8(name) or 'Игрок',id=not M.offline and id or -1,score=not M.offline and id and safe(sampGetPlayerScore,id) or -1,
        money=safe(getPlayerMoney,player) or 0,health=safe(getCharHealth,ped) or 0,armour=safe(getCharArmour,ped) or 0,
        server=M.serverName or M.session.host or 'Автономная игра',status=M.status(),offline=M.offline,phase=M.phase}
end
return M
