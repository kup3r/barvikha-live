// Barvikha Live foundation. Standard SA-MP RPCs; no client spoofing/plugins.
// Dialog 1300 is deliberately a development entrance, not password registration.
#include <open.mp>
#define DIALOG_ENTER (1300)
#define DIALOG_STATS (1301)
#define COLOR_INFO 0xF2CC68FF
new bool:gEntered[MAX_PLAYERS];
new gVehicle[MAX_PLAYERS];
#include <bv_names>
#include <bv_chat>

main() {}
public OnGameModeInit()
{
    SetGameModeText("Barvikha Foundation 0.3");
    ShowPlayerMarkers(PLAYER_MARKERS_MODE_GLOBAL);
    ShowNameTags(true);
    SetWorldTime(12);
    SetWeather(1);
    AddPlayerClass(8,7.0,20.0,8.0,90.0,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    print("[Barvikha] Foundation ready: entrance dialog -> response -> server spawn.");
    return 1;
}
public OnPlayerConnect(playerid)
{
    gEntered[playerid]=false;gVehicle[playerid]=INVALID_VEHICLE_ID;
    BVChat_Reset(playerid);
    BVName_Init(playerid);
    TogglePlayerSpectating(playerid,true);
    SetPlayerCameraPos(playerid,7.0,3.0,18.0);
    SetPlayerCameraLookAt(playerid,7.0,20.0,8.0);
    SendClientMessage(playerid,COLOR_INFO,"Barvikha Live: development server. No account/password is requested.");
    ShowPlayerDialog(playerid,DIALOG_ENTER,DIALOG_STYLE_MSGBOX,"Barvikha Live | Test entrance",
        "The server connection works.\nPress Enter to test server-side spawn on the Barvikha map.\n\nPersistent accounts and registration will be developed separately.","Enter","Disconnect");
    printf("[Barvikha] player=%d connected; entrance dialog sent",playerid);
    return 1;
}
public OnDialogResponse(playerid,dialogid,response,listitem,inputtext[])
{
    if(gEntered[playerid] && BVName_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    if(dialogid==DIALOG_ENTER)
    {
        if(!response){Kick(playerid);return 1;}
        if(gEntered[playerid])return 1;
        gEntered[playerid]=true;
        BVName_SyncFor(playerid);
        SetSpawnInfo(playerid,NO_TEAM,8,7.0,20.0,8.0,90.0,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
        TogglePlayerSpectating(playerid,false);
        SpawnPlayer(playerid);
        printf("[Barvikha] player=%d accepted entrance; spawn requested",playerid);
        return 1;
    }
    return dialogid==DIALOG_STATS;
}
public OnPlayerRequestClass(playerid,classid)
{
    #pragma unused classid
    if(!gEntered[playerid])return 0;
    SpawnPlayer(playerid);return 1;
}
public OnPlayerRequestSpawn(playerid){return gEntered[playerid];}
public OnPlayerSpawn(playerid)
{
    if(!gEntered[playerid]){TogglePlayerSpectating(playerid,true);return 1;}
    SetPlayerInterior(playerid,0);SetPlayerVirtualWorld(playerid,0);
    SetPlayerPos(playerid,7.0,20.0,8.0);SetPlayerFacingAngle(playerid,90.0);
    SetPlayerHealth(playerid,100.0);SetPlayerArmour(playerid,0.0);
    SetPlayerScore(playerid,1);ResetPlayerMoney(playerid);GivePlayerMoney(playerid,1000);
    SetCameraBehindPlayer(playerid);
    SendClientMessage(playerid,COLOR_INFO,"Server spawn completed. /help /stats /pos /car");
    printf("[Barvikha] player=%d spawned",playerid);
    return 1;
}
public OnPlayerCommandText(playerid,cmdtext[])
{
    if(!gEntered[playerid])return 1;
    if(BVName_Command(playerid,cmdtext))return 1;
    if(BVChat_Command(playerid,cmdtext))return 1;
    if(!strcmp(cmdtext,"/help",true))
    {
        SendClientMessage(playerid,COLOR_INFO,"/stats - profile, /pos - coordinates, /car - test Bugatti, /respawn - safe start");
        SendClientMessage(playerid,COLOR_INFO,"Чаты: обычный рядом, /b NRP, /fam семья, /vip VIP, /a админы, /work работа.");
        SendClientMessage(playerid,COLOR_INFO,"/nick — русский ник, /tab — игроки, /id ник — поиск по русскому/латинскому имени.");return 1;
    }
    if(!strcmp(cmdtext,"/stats",true))
    {
        new body[230],name[25];BVName_GetDisplay(playerid,name,sizeof name);
        format(body,sizeof body,"Имя: %s\nЛогин: %s\nID: %d\nУровень: %d\nДеньги: %d\n\nТестовый сеанс. Аккаунты будут добавлены отдельно.",name,gNameLatin[playerid],playerid,GetPlayerScore(playerid),GetPlayerMoney(playerid));
        ShowPlayerDialog(playerid,DIALOG_STATS,DIALOG_STYLE_MSGBOX,"Barvikha | Statistics",body,"Close","");return 1;
    }
    if(!strcmp(cmdtext,"/pos",true))
    {
        new Float:x,Float:y,Float:z,text[100];GetPlayerPos(playerid,x,y,z);format(text,sizeof text,"Position: %.2f %.2f %.2f",x,y,z);SendClientMessage(playerid,COLOR_INFO,text);return 1;
    }
    if(!strcmp(cmdtext,"/respawn",true)){SpawnPlayer(playerid);return 1;}
    if(!strcmp(cmdtext,"/car",true))
    {
        new Float:x,Float:y,Float:z;GetPlayerPos(playerid,x,y,z);
        if(gVehicle[playerid]!=INVALID_VEHICLE_ID)DestroyVehicle(gVehicle[playerid]);
        // The own-server client profile maps standard slot 411 to bugattidivo.
        gVehicle[playerid]=CreateVehicle(411,x+3.0,y,z+0.8,90.0,0,1,-1);
        if(gVehicle[playerid]!=INVALID_VEHICLE_ID)PutPlayerInVehicle(playerid,gVehicle[playerid],0);
        return 1;
    }
    return 0;
}
public OnPlayerDisconnect(playerid,reason)
{
    BVName_Disconnect(playerid);
    BVChat_Reset(playerid);
    if(gVehicle[playerid]!=INVALID_VEHICLE_ID)DestroyVehicle(gVehicle[playerid]);
    gVehicle[playerid]=INVALID_VEHICLE_ID;gEntered[playerid]=false;
    printf("[Barvikha] player=%d disconnected reason=%d",playerid,reason);return 1;
}
public OnPlayerText(playerid,text[]) {BVChat_Send(playerid,BV_CHAT_NEAR,text);return 0;}
public OnRconCommand(cmd[]) {return BVChat_Console(cmd);}
