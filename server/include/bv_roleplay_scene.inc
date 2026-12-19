// Bilateral, temporary roleplay scene. No inventory, currency, or persistence changes.
#define BV_SCENE_SENT (1)
#define BV_SCENE_OFFER (2)
#define BV_SCENE_ACTIVE (3)
#define BV_SCENE_INVITE_MS (30000)
#define BV_SCENE_ACTIVE_MS (900000)
new gScenePeer[MAX_PLAYERS],gScenePhase[MAX_PLAYERS],gSceneStamp[MAX_PLAYERS];
new gSceneAccount[MAX_PLAYERS],gSceneSession[MAX_PLAYERS],gSceneEpoch[MAX_PLAYERS];
new gSceneInviteLast[MAX_PLAYERS],gSceneRollLast[MAX_PLAYERS];

stock bool:BVScene_Ready(playerid) {
    return playerid>=0 && playerid<MAX_PLAYERS && IsPlayerConnected(playerid) &&
        BVAuth_Logged(playerid) && gEntered[playerid] && gSpawned[playerid] &&
        gA[playerid][aID]>0 && gA[playerid][aSession]>0;
}
stock bool:BVScene_Near(playerid,other) {
    if(playerid==other || !BVScene_Ready(playerid) || !BVScene_Ready(other) ||
        gA[playerid][aID]==gA[other][aID] || GetPlayerInterior(playerid)!=GetPlayerInterior(other) ||
        GetPlayerVirtualWorld(playerid)!=GetPlayerVirtualWorld(other))return false;
    new Float:x,Float:y,Float:z;
    return GetPlayerPos(playerid,x,y,z) && IsPlayerInRangeOfPoint(other,12.0,x,y,z);
}
stock BVScene_Clear(playerid) {
    new other=gScenePeer[playerid]-1;
    gScenePeer[playerid]=0;gScenePhase[playerid]=0;
    if(other>=0 && other<MAX_PLAYERS && gScenePeer[other]==playerid+1){gScenePeer[other]=0;gScenePhase[other]=0;}
}
stock BVScene_Reset(playerid) {
    BVScene_Clear(playerid);gSceneInviteLast[playerid]=0;gSceneRollLast[playerid]=0;
}
stock BVScene_Bind(playerid,other,phase,now) {
    gScenePeer[playerid]=other+1;gScenePhase[playerid]=phase;gSceneStamp[playerid]=now;
    gSceneAccount[playerid]=gA[playerid][aID];gSceneSession[playerid]=gA[playerid][aSession];gSceneEpoch[playerid]=gAuthEpoch[playerid];
}
stock bool:BVScene_Bound(playerid) {
    return gSceneAccount[playerid]==gA[playerid][aID] && gSceneSession[playerid]==gA[playerid][aSession] &&
        gSceneEpoch[playerid]==gAuthEpoch[playerid];
}
stock BVScene_Current(playerid) {
    new other=gScenePeer[playerid]-1,phase=gScenePhase[playerid];
    if(!phase)return INVALID_PLAYER_ID;
    new age=GetTickCount()-gSceneStamp[playerid];
    if(age<0 || age>=(phase==BV_SCENE_ACTIVE ? BV_SCENE_ACTIVE_MS:BV_SCENE_INVITE_MS) ||
        !BVScene_Near(playerid,other) || gScenePeer[other]!=playerid+1 || !BVScene_Bound(playerid) || !BVScene_Bound(other) ||
        (phase==BV_SCENE_ACTIVE ? gScenePhase[other]!=BV_SCENE_ACTIVE:gScenePhase[other]!=3-phase)){
        BVScene_Clear(playerid);return INVALID_PLAYER_ID;
    }
    return other;
}
stock BVScene_Command(playerid,const cmd[]) {
    new at,head[12],arg[16],tail[16],target,line[144],name[25],now=GetTickCount();
    if(!BV2_Word(cmd,at,head,sizeof head) || strcmp(head,"/scene",true))return 0;
    if(!BVScene_Ready(playerid))return 1;
    new other=BVScene_Current(playerid);
    if(!cmd[at]){
        if(other!=INVALID_PLAYER_ID){
            BVName_GetDisplay(other,name,sizeof name);
            format(line,sizeof line,"%s[%d]: сцена %s",name,other,gScenePhase[playerid]==BV_SCENE_ACTIVE ? "идёт":"ожидает ответа");
            SendClientMessage(playerid,COLOR_INFO,line);
        }
        SendClientMessage(playerid,COLOR_INFO,"/scene ID — предложить сцену; /scene accept ID, /scene decline ID; /scene roll 6 или 20; /scene leave.");return 1;
    }
    if(!BV2_Word(cmd,at,arg,sizeof arg))return 1;
    if(!strcmp(arg,"leave",true) && !cmd[at]){
        if(other==INVALID_PLAYER_ID){SendClientMessage(playerid,COLOR_INFO,"У вас нет активной сцены или приглашения.");return 1;}
        BVScene_Clear(playerid);SendClientMessage(playerid,COLOR_INFO,"Вы вышли из RP-сцены.");
        SendClientMessage(other,COLOR_INFO,"Другой игрок закрыл RP-сцену или отменил приглашение.");return 1;
    }
    if(!strcmp(arg,"accept",true) || !strcmp(arg,"decline",true)){
        if(!BV2_Word(cmd,at,tail,sizeof tail) || cmd[at] || !BV2_Number(tail,target) ||
            other==INVALID_PLAYER_ID || target!=other || gScenePhase[playerid]!=BV_SCENE_OFFER){
            SendClientMessage(playerid,COLOR_INFO,"Нет действующего приглашения от этого игрока рядом.");return 1;
        }
        if(!strcmp(arg,"decline",true)){
            BVScene_Clear(playerid);SendClientMessage(playerid,COLOR_INFO,"Приглашение отклонено.");
            SendClientMessage(other,COLOR_INFO,"Игрок отклонил приглашение в RP-сцену.");return 1;
        }
        if(BVMod_Muted(playerid) || BVMod_Muted(other)){
            BVScene_Clear(playerid);SendClientMessage(playerid,COLOR_INFO,"Сцена недоступна из-за ограничения чата.");return 1;
        }
        BVScene_Bind(playerid,other,BV_SCENE_ACTIVE,now);BVScene_Bind(other,playerid,BV_SCENE_ACTIVE,now);
        SendClientMessage(playerid,COLOR_INFO,"RP-сцена началась. Броски видны только участникам: /scene roll 6 или 20.");
        SendClientMessage(other,COLOR_INFO,"RP-сцена началась. Броски видны только участникам: /scene roll 6 или 20.");return 1;
    }
    if(BVMod_Muted(playerid))return 1;
    if(!strcmp(arg,"roll",true)){
        if(!BV2_Word(cmd,at,tail,sizeof tail) || cmd[at] || !BV2_Number(tail,target) || (target!=6 && target!=20) ||
            other==INVALID_PLAYER_ID || gScenePhase[playerid]!=BV_SCENE_ACTIVE){
            SendClientMessage(playerid,COLOR_INFO,"Бросок доступен рядом с участником активной сцены: /scene roll 6 или 20.");return 1;
        }
        if(gSceneRollLast[playerid] && now-gSceneRollLast[playerid]<2000)return 1;
        gSceneRollLast[playerid]=now;BVName_GetDisplay(playerid,name,sizeof name);
        format(line,sizeof line,"[RP-сцена] %s[%d]: бросок D%d — %d.",name,playerid,target,1+random(target));
        SendClientMessage(playerid,0xD9B3FFFF,line);SendClientMessage(other,0xD9B3FFFF,line);return 1;
    }
    if(cmd[at] || !BV2_Number(arg,target) || other!=INVALID_PLAYER_ID || !BVScene_Near(playerid,target) ||
        BVScene_Current(target)!=INVALID_PLAYER_ID){
        SendClientMessage(playerid,COLOR_INFO,"Пригласите свободного игрока в пределах 12 метров: /scene ID.");return 1;
    }
    if(gSceneInviteLast[playerid] && now-gSceneInviteLast[playerid]<10000){SendClientMessage(playerid,COLOR_INFO,"Следующее приглашение можно отправить через несколько секунд.");return 1;}
    gSceneInviteLast[playerid]=now;
    BVScene_Bind(playerid,target,BV_SCENE_SENT,now);BVScene_Bind(target,playerid,BV_SCENE_OFFER,now);
    BVName_GetDisplay(playerid,name,sizeof name);
    format(line,sizeof line,"%s[%d] предлагает RP-сцену. 30 сек.: /scene accept %d или /scene decline %d.",name,playerid,playerid,playerid);
    SendClientMessage(target,COLOR_INFO,line);SendClientMessage(playerid,COLOR_INFO,"Приглашение отправлено на 30 секунд.");return 1;
}
