#define BV_ADMIN_WORLD_DIALOG (7600)
#define BV_ADMIN_WORLD_DIALOGS (200)
static const gAdminWorldModels[]={411,420,400,401,402,404,405};
enum BV_ADMIN_CAR_INTENT {awDialog,awAccount,awAuth,awSession,awStaff,awUntil,awRows}
new gAdminWorldCar[MAX_PLAYERS][BV_ADMIN_CAR_INTENT],gAdminWorldSerial[MAX_PLAYERS];
new gAdminWorldModelRows[MAX_PLAYERS][sizeof gAdminWorldModels],gAdminWorldGrantTime[MAX_PLAYERS];

stock BVAdminWorld_Close(playerid) {
    gAdminWorldCar[playerid][awDialog]=0;gAdminWorldGrantTime[playerid]=0;
}
stock bool:BVAdminWorld_Ready(playerid) {
    if(playerid<0 || playerid>=MAX_PLAYERS || !IsPlayerConnected(playerid) ||
       !BVAuth_Logged(playerid) || !gEntered[playerid] || !gSpawned[playerid] ||
       gA[playerid][aHealth]<=0.0 || gStaffFrozen[playerid] || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT)return false;
    new age=gettime()-gLastPacket[playerid];return age>=0 && age<=3;
}
stock bool:BVAdminWorld_Exterior(playerid) {
    return BVAdminWorld_Ready(playerid) && GetPlayerVirtualWorld(playerid)==0 && GetPlayerInterior(playerid)==0;
}
stock bool:BVAdminWorld_SameWorld(first,second) {
    return BVAdminWorld_Ready(first) && BVAdminWorld_Ready(second) &&
        GetPlayerVirtualWorld(first)==GetPlayerVirtualWorld(second) && GetPlayerInterior(first)==GetPlayerInterior(second);
}
stock bool:BVAdminWorld_Bounds(Float:x,Float:y,Float:z) {
    return x>=-3000.0 && x<=3000.0 && y>=-3000.0 && y<=3000.0 && z>=-50.0 && z<=1500.0;
}
stock bool:BVAdminWorld_Position(playerid,&Float:x,&Float:y,&Float:z) {
    return GetPlayerPos(playerid,x,y,z) && BVAdminWorld_Bounds(x,y,z);
}
stock bool:BVAdminWorld_CarModel(playerid,model) {
    return BVDealer_Model(model) && (model==411 || model==420 || gExpandedProfile[playerid]);
}
stock bool:BVAdminWorld_CarMenu(playerid) {
    gAdminWorldCar[playerid][awDialog]=0;
    if(!BVStaff_Level(playerid,3) || !BVAdminWorld_Exterior(playerid))return false;
    new body[310],line[70],rows;
    for(new i=0;i<sizeof gAdminWorldModels;i++){
        new model=gAdminWorldModels[i];
        if(!BVAdminWorld_CarModel(playerid,model))continue;
        format(line,sizeof line,"%sМодель %d%s",rows ? "\n":"",model,model==411 ? " · спорткар":model==420 ? " · такси":"");
        gAdminWorldModelRows[playerid][rows++]=model;strcat(body,line,sizeof body);
    }
    if(!rows)return false;
    gAdminWorldSerial[playerid]=(gAdminWorldSerial[playerid]+1)%BV_ADMIN_WORLD_DIALOGS;
    gAdminWorldCar[playerid][awDialog]=BV_ADMIN_WORLD_DIALOG+gAdminWorldSerial[playerid];
    gAdminWorldCar[playerid][awAccount]=gA[playerid][aID];gAdminWorldCar[playerid][awAuth]=gAuthEpoch[playerid];
    gAdminWorldCar[playerid][awSession]=gA[playerid][aSession];gAdminWorldCar[playerid][awStaff]=gStaffSession[playerid];
    gAdminWorldCar[playerid][awUntil]=gettime()+30;gAdminWorldCar[playerid][awRows]=rows;
    ShowPlayerDialog(playerid,gAdminWorldCar[playerid][awDialog],DIALOG_STYLE_LIST,"Временный транспорт",body,"Создать","Закрыть");
    return true;
}
stock BVAdminWorld_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<BV_ADMIN_WORLD_DIALOG || dialogid>=BV_ADMIN_WORLD_DIALOG+BV_ADMIN_WORLD_DIALOGS)return 0;
    if(dialogid!=gAdminWorldCar[playerid][awDialog])return 1;
    gAdminWorldCar[playerid][awDialog]=0;
    if(response!=1 || listitem<0 || listitem>=gAdminWorldCar[playerid][awRows] ||
       gettime()>=gAdminWorldCar[playerid][awUntil] || gAdminWorldCar[playerid][awAccount]!=gA[playerid][aID] ||
       gAdminWorldCar[playerid][awAuth]!=gAuthEpoch[playerid] || gAdminWorldCar[playerid][awSession]!=gA[playerid][aSession] ||
       gAdminWorldCar[playerid][awStaff]!=gStaffSession[playerid])return 1;
    SendClientMessage(playerid,COLOR_INFO,BVStaff_Car(playerid,gAdminWorldModelRows[playerid][listitem]) ?
        "Временный транспорт создан." : "Транспорт недоступен. Проверьте /alogin, место, пакет моделей и паузу между вызовами.");
    return 1;
}
stock bool:BVAdminWorld_GameWeapon(weapon) {return weapon>=22 && weapon<=34;}
stock bool:BVAdminWorld_Givegun(playerid,target,weapon,ammo) {
    if(target==playerid || !BV5_ControlAllowed(playerid,target,5) || !BVAdminWorld_SameWorld(playerid,target) ||
       !BVAdminWorld_GameWeapon(weapon) || BVMP_HasEffects(target,BV_MP_GEAR) || ammo<1 || ammo>250 || gettime()<gAdminWorldGrantTime[playerid])return false;
    new Float:x,Float:y,Float:z;
    if(!BVAdminWorld_Position(playerid,x,y,z) || !IsPlayerInRangeOfPoint(target,12.0,x,y,z))return false;
    new detail[100];format(detail,sizeof detail,"target:%d game_weapon:%d ammo:%d",gA[target][aID],weapon,ammo);
    if(!BV_Audit(gA[playerid][aID],"staff_game_weapon_grant",detail))return false;
    if(!GivePlayerWeapon(target,WEAPON:weapon,ammo))return false;
    gAdminWorldGrantTime[playerid]=gettime()+5;
    SendClientMessage(target,COLOR_INFO,"Администратор выдал временный игровой предмет. Он не сохраняется в аккаунте.");
    return true;
}
stock bool:BVAdminWorld_ReadZone(&Float:x,&Float:y,&Float:z) {
    new DBResult:r=BVDB_Query(gDatabase,"SELECT count(*) AS n,MAX(CASE WHEN name='admin_zone_x' THEN value END) AS x,MAX(CASE WHEN name='admin_zone_y' THEN value END) AS y,MAX(CASE WHEN name='admin_zone_z' THEN value END) AS z FROM server_security WHERE name IN('admin_zone_x','admin_zone_y','admin_zone_z')");
    if(!r)return false;
    new bool:ok=BVDB_Rows(r)==1 && BVDB_Int(r,"n")==3;
    if(ok){x=float(BVDB_Int(r,"x"))/1000.0;y=float(BVDB_Int(r,"y"))/1000.0;z=float(BVDB_Int(r,"z"))/1000.0;}
    BVDB_Free(r);return ok && BVAdminWorld_Bounds(x,y,z);
}
stock bool:BVAdminWorld_ConfigureZone(playerid,bool:reset,const input[]) {
    if(!BVStaff_Level(playerid,6) || !BVAdminWorld_Exterior(playerid))return false;
    new reason[101],Float:x,Float:y,Float:z;
    if(!BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 ||
       (!reset && !BVAdminWorld_Position(playerid,x,y,z)) || !BV_Begin())return false;
    new query[350],detail[185],now=gettime();
    if(reset)format(query,sizeof query,"DELETE FROM server_security WHERE name IN('admin_zone_x','admin_zone_y','admin_zone_z')");
    else format(query,sizeof query,"INSERT INTO server_security(name,value,at) VALUES('admin_zone_x',%d,%d),('admin_zone_y',%d,%d),('admin_zone_z',%d,%d) ON CONFLICT(name) DO UPDATE SET value=excluded.value,at=excluded.at",
        floatround(x*1000.0),now,floatround(y*1000.0),now,floatround(z*1000.0),now);
    format(detail,sizeof detail,"reset:%d xyz:%.3f,%.3f,%.3f reason:%s",reset,x,y,z,reason);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"staff_admin_zone_config",detail) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVAdminWorld_Move(playerid,Float:x,Float:y,Float:z) {
    new run=BVStage_ActiveRun(gA[playerid][aID]);
    if(run>0 && !BVStage_Cancel(playerid,run))return false;
    if(!BVJobs_Stop(playerid) || !SetPlayerPos(playerid,x,y,z))return false;
    SetCameraBehindPlayer(playerid);BVAuth_Capture(playerid);BVAuth_Save(playerid);return true;
}
stock bool:BVAdminWorld_Visit(playerid) {
    new Float:x,Float:y,Float:z;
    return BVStaff_Level(playerid,3) && BVAdminWorld_Exterior(playerid) && BVAdminWorld_ReadZone(x,y,z) &&
        BV_Audit(gA[playerid][aID],"staff_admin_zone_visit") && BVAdminWorld_Move(playerid,x,y,z);
}
stock BVAdminWorld_Command(playerid,const cmd[]) {
    new cursor,head[20],word[20],target,weapon,ammo;
    if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/givegun",true)){
        new bool:ok=BV2_Word(cmd,cursor,word,sizeof word) && BV2_Number(word,target) &&
            BV2_Word(cmd,cursor,word,sizeof word) && BV2_Number(word,weapon) && BV2_Word(cmd,cursor,word,sizeof word) &&
            BV2_Number(word,ammo) && !cmd[cursor] && BVAdminWorld_Givegun(playerid,target,weapon,ammo);
        SendClientMessage(playerid,COLOR_INFO,ok ? "Игровой предмет выдан." :
            "/givegun ID GAME_ID AMMO: /alogin, 5+, ID предмета 22–34, 1–250, игрок ниже рангом рядом в том же мире.");
        return 1;
    }
    if(strcmp(head,"/adminzone",true))return 0;
    if(!cmd[cursor]){
        SendClientMessage(playerid,COLOR_INFO,BVAdminWorld_Visit(playerid) ? "Вы на назначенной точке администрации." :
            "Точка недоступна: нужна настройка Основателя, /alogin и уровень 3+, пешком на улице.");
        return 1;
    }
    if(!BV2_Word(cmd,cursor,word,sizeof word) || (strcmp(word,"set",true) && strcmp(word,"reset",true))){
        SendClientMessage(playerid,COLOR_INFO,"/adminzone set причина или /adminzone reset причина — Основатель6.");return 1;
    }
    SendClientMessage(playerid,COLOR_INFO,BVAdminWorld_ConfigureZone(playerid,!strcmp(word,"reset",true),cmd[cursor]) ?
        "Настройка точки администрации сохранена." : "Точка не изменена. Нужны права Основателя, улица и причина от 5 знаков.");
    return 1;
}
