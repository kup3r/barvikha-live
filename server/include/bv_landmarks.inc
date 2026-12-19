// Voluntary city passport. Only the first manual stamp per account/site is stored.
// No new world positions, background location tracking, progression or currency.
#define BV_LAND_DIALOG_MIN (12000)
#define BV_LAND_DIALOG_COUNT (500)
#define BV_LAND_RADIUS (10.0)
static const gLandSites[]={5,1,3,7,8};
static const gLandClue[][]={
    "Найдите площадку у железнодорожного вокзала.",
    "Выйдите к фасаду здания правительства.",
    "Подойдите к медцентру с улицы, не заходя внутрь.",
    "Найдите наружную площадку перед ГИБДД.",
    "Завершите прогулку у общего автосалона."
};
enum BV_LAND_WINDOW {lwID,lwRow,lwAccount,lwSession,lwEpoch,lwIssued}
new gLandWindow[MAX_PLAYERS][BV_LAND_WINDOW],gLandSerial[MAX_PLAYERS];
new bool:gLandReady;

stock BVLand_Init() {
    gLandReady=BV_SQL("CREATE TABLE IF NOT EXISTS city_passport_stamps(account_id INTEGER NOT NULL REFERENCES accounts(id),site_id INTEGER NOT NULL CHECK(site_id IN(1,3,5,7,8)),PRIMARY KEY(account_id,site_id))");
    if(!gLandReady)print("[Barviha] City passport disabled: stamp storage unavailable.");
}
stock BVLand_Reset(playerid) {gLandWindow[playerid][lwID]=0;}
stock bool:BVLand_Player(playerid) {
    return BVAuth_Logged(playerid) && gEntered[playerid] && gSpawned[playerid] &&
        gA[playerid][aID]>0 && gA[playerid][aSession]>0 && gA[playerid][aHealth]>0.0;
}
stock bool:BVLand_Mask(account,&mask) {
    if(!gLandReady || account<=0)return false;
    new query[150];
    format(query,sizeof query,"SELECT COALESCE(SUM(1 << site_id),0) AS value FROM city_passport_stamps WHERE account_id=%d",account);
    return BV_Int(query,mask);
}
stock BVLand_Count(mask) {
    new n;for(new k=0;k<sizeof gLandSites;k++)if(mask & (1<<gLandSites[k]))n++;
    return n;
}
stock BVLand_ID(playerid,row) {
    // Distinct ID lanes by card keep a late answer for one place off another.
    new lane=row+1;gLandSerial[playerid]=(gLandSerial[playerid]+1)%80;
    new id=BV_LAND_DIALOG_MIN+gLandSerial[playerid]*6+lane;
    gLandWindow[playerid][lwID]=id;gLandWindow[playerid][lwRow]=row;
    gLandWindow[playerid][lwAccount]=gA[playerid][aID];gLandWindow[playerid][lwSession]=gA[playerid][aSession];
    gLandWindow[playerid][lwEpoch]=gAuthEpoch[playerid];gLandWindow[playerid][lwIssued]=gettime();
    return id;
}
stock BVLand_Menu(playerid) {
    BVLand_Reset(playerid);
    if(!BVLand_Player(playerid))return;
    new mask;
    if(!BVLand_Mask(gA[playerid][aID],mask)){SendClientMessage(playerid,COLOR_INFO,"Альбом сейчас недоступен.");return;}
    new title[66],body[490]="Место\tШтамп\n",line[80],n=BVLand_Count(mask);
    if(n==sizeof gLandSites)format(title,sizeof title,"Альбом города · собран %d/%d",n,sizeof gLandSites);
    else format(title,sizeof title,"Альбом города · %d/%d",n,sizeof gLandSites);
    for(new k=0;k<sizeof gLandSites;k++){
        new site=gLandSites[k],label[48];
        if(!BVJobs_SiteLabel(site,label,sizeof label))return;
        format(line,sizeof line,"%s\t%s%s",label,(mask & (1<<site)) ? "Есть":"Нет",k+1<sizeof gLandSites ? "\n":"");
        strcat(body,line,sizeof body);
    }
    ShowPlayerDialog(playerid,BVLand_ID(playerid,-1),DIALOG_STYLE_TABLIST_HEADERS,title,body,"Открыть","Закрыть");
}
stock BVLand_Card(playerid,row) {
    if(row<0 || row>=sizeof gLandSites || !BVLand_Player(playerid))return;
    new mask;
    if(!BVLand_Mask(gA[playerid][aID],mask)){SendClientMessage(playerid,COLOR_INFO,"Альбом сейчас недоступен.");return;}
    new site=gLandSites[row],body[490],label[48];
    if(!BVJobs_SiteLabel(site,label,sizeof label))return;
    format(body,sizeof body,"Действие\tПодсказка\nПоставить GPS\tЗаменит текущую метку\n%s\t%s\nОб альбоме\tКак собирать штампы",
        (mask & (1<<site)) ? "Штамп уже есть":"Поставить штамп",gLandClue[row]);
    ShowPlayerDialog(playerid,BVLand_ID(playerid,row),DIALOG_STYLE_TABLIST_HEADERS,label,body,"Выбрать","Назад");
}
stock BVLand_Stamp(playerid,row) {
    if(row<0 || row>=sizeof gLandSites || !BVLand_Player(playerid) || !gLandReady)return;
    new site=gLandSites[row],age=gettime()-gLastPacket[playerid],Float:x,Float:y,Float:z;
    if(!BVPublicSitePosition(site,x,y,z))return;
    if(gStaffFrozen[playerid] || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT ||
        GetPlayerInterior(playerid)!=0 || GetPlayerVirtualWorld(playerid)!=0 || age<0 || age>3 ||
        !IsPlayerInRangeOfPoint(playerid,BV_LAND_RADIUS,x,y,z)){
        SendClientMessage(playerid,COLOR_INFO,"Для штампа подойдите пешком к точке GPS на улице (не дальше 10 м).");return;
    }
    // Single SQLite statement is atomic. Concurrent/repeated visits have no award or other side effects.
    new query[195],changed;
    format(query,sizeof query,"INSERT INTO city_passport_stamps(account_id,site_id) VALUES(%d,%d) ON CONFLICT(account_id,site_id) DO NOTHING",gA[playerid][aID],site);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed)){SendClientMessage(playerid,COLOR_INFO,"Не удалось проверить запись. Откройте альбом ещё раз.");return;}
    SendClientMessage(playerid,COLOR_INFO,changed ? "Новый штамп в альбоме!":"Этот штамп уже есть в альбоме.");
}
stock BVLand_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<BV_LAND_DIALOG_MIN || dialogid>=BV_LAND_DIALOG_MIN+BV_LAND_DIALOG_COUNT)return 0;
    if(dialogid!=gLandWindow[playerid][lwID])return 1;
    new row=gLandWindow[playerid][lwRow],age=gettime()-gLandWindow[playerid][lwIssued];
    BVLand_Reset(playerid);
    if(!BVLand_Player(playerid) || age<0 || age>=60 || gLandWindow[playerid][lwAccount]!=gA[playerid][aID] ||
        gLandWindow[playerid][lwSession]!=gA[playerid][aSession] || gLandWindow[playerid][lwEpoch]!=gAuthEpoch[playerid])return 1;
    if(response!=1){if(!response && row>=0)BVLand_Menu(playerid);return 1;}
    if(row<0){if(listitem>=0 && listitem<sizeof gLandSites)BVLand_Card(playerid,listitem);return 1;}
    if(row>=sizeof gLandSites)return 1;
    switch(listitem){
        case 0:BV2_GPS(playerid,gLandSites[row]);
        case 1:{BVLand_Stamp(playerid,row);BVLand_Menu(playerid);}
        case 2:{
            SendClientMessage(playerid,COLOR_INFO,"Соберите пять штампов в любом порядке. Откройте карточку на месте и выберите «Поставить штамп».");
            SendClientMessage(playerid,COLOR_INFO,"Штампы хранятся на вашем аккаунте. Денег и опыта за них не начисляется.");
            BVLand_Card(playerid,row);
        }
    }
    return 1;
}
stock BVLand_Command(playerid,const cmd[]) {
    if(strcmp(cmd,"/landmarks",true))return 0;
    BVLand_Menu(playerid);return 1;
}
