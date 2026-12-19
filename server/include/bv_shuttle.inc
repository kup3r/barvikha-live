// Free public circle run, using ordinary player-owned passenger cars, not a bus asset.
// All stops are published site IDs resolved at use time, including admin overrides.
#define BV_SHUTTLE_INFO (12501)
#define BV_SHUTTLE_DWELL (5)
#define BV_SHUTTLE_RADIUS (15.0)
#define BV_SHUTTLE_TTL (1200)
new const gShuttleSites[]={4,8,1,5,4};

enum BV_SHUTTLE_RUN {
    srAccount,srSession,srEpoch,srOwned,srVehicle,srCarEpoch,srAt,srExpires,
    srFirstSample,srLastSample,bool:srBell
}
new gShuttle[MAX_PLAYERS][BV_SHUTTLE_RUN];

public bool:BVShuttle_OnDuty(playerid) {
    return playerid>=0 && playerid<MAX_PLAYERS && gShuttle[playerid][srAccount]>0;
}

public BVShuttle_Reset(playerid) {
    for(new i=0;i<sizeof gShuttle[];i++)gShuttle[playerid][BV_SHUTTLE_RUN:i]=0;
}

stock bool:BVShuttle_Live(playerid,now) {
    return BVShuttle_OnDuty(playerid) && now<gShuttle[playerid][srExpires] && BVTaxi_Car(playerid) &&
        gA[playerid][aID]==gShuttle[playerid][srAccount] && gA[playerid][aSession]==gShuttle[playerid][srSession] &&
        gAuthEpoch[playerid]==gShuttle[playerid][srEpoch] && gFuelOwned[playerid]==gShuttle[playerid][srOwned] &&
        gFuelWorld[playerid]==gShuttle[playerid][srVehicle] && gFuelCarEpoch[playerid]==gShuttle[playerid][srCarEpoch];
}

// Never accept overlapping stop radii if an administrator moves either end of a leg.
stock bool:BVShuttle_Separated(from,to) {
    new Float:x,Float:y,Float:z,Float:tx,Float:ty,Float:tz;
    if(!BVPublicSitePosition(from,x,y,z) || !BVPublicSitePosition(to,tx,ty,tz))return false;
    return (tx-x)*(tx-x)+(ty-y)*(ty-y)>4.0*BV_SHUTTLE_RADIUS*BV_SHUTTLE_RADIUS;
}

stock bool:BVShuttle_StoppedAt(playerid,site) {
    new Float:x,Float:y,Float:z,Float:vx,Float:vy,Float:vz,vehicle=gFuelWorld[playerid];
    if(!BVPublicSitePosition(site,x,y,z) || !IsPlayerInRangeOfPoint(playerid,BV_SHUTTLE_RADIUS,x,y,z) ||
        !GetVehiclePos(vehicle,vx,vy,vz) || (vx-x)*(vx-x)+(vy-y)*(vy-y)+(vz-z)*(vz-z)>BV_SHUTTLE_RADIUS*BV_SHUTTLE_RADIUS)
        return false;
    if(!GetVehicleVelocity(vehicle,vx,vy,vz))return false;
    return vx*vx+vy*vy+vz*vz<=0.000025;
}

stock bool:BVShuttle_Start(id) {
    if(BVShuttle_OnDuty(id) || !BVTaxi_Car(id) || gTaxiAssigned[id] || gTaxi[id][txPhase]!=TAXI_NONE ||
        !BVShuttle_StoppedAt(id,gShuttleSites[0]))return false;
    for(new k=1;k<sizeof gShuttleSites;k++)if(!BVShuttle_Separated(gShuttleSites[k-1],gShuttleSites[k]))return false;
    BVShuttle_Reset(id);
    gShuttle[id][srAccount]=gA[id][aID];gShuttle[id][srSession]=gA[id][aSession];gShuttle[id][srEpoch]=gAuthEpoch[id];
    gShuttle[id][srOwned]=gFuelOwned[id];gShuttle[id][srVehicle]=gFuelWorld[id];gShuttle[id][srCarEpoch]=gFuelCarEpoch[id];
    gShuttle[id][srExpires]=gettime()+BV_SHUTTLE_TTL;
    SendClientMessage(id,COLOR_INFO,"Рейс Л1 открыт. На каждой остановке стойте 5 секунд. Посадка и проезд бесплатны.");
    return true;
}

public BVShuttle_Pulse(id,now) {
    if(!BVShuttle_OnDuty(id))return;
    new at=gShuttle[id][srAt];
    if(!BVShuttle_Live(id,now) || (at && !BVShuttle_Separated(gShuttleSites[at-1],gShuttleSites[at]))){
        new bool:notify=gAuthEpoch[id]==gShuttle[id][srEpoch] && gA[id][aID]==gShuttle[id][srAccount];
        BVShuttle_Reset(id);
        if(notify)SendClientMessage(id,COLOR_INFO,"Рейс Л1 закрыт. Для нового рейса вернитесь к остановке у вокзала.");
        return;
    }
    if(!BVShuttle_StoppedAt(id,gShuttleSites[at])){
        gShuttle[id][srFirstSample]=0;gShuttle[id][srLastSample]=0;return;
    }
    new last=gShuttle[id][srLastSample];
    if(last==now)return;
    if(!last || now!=last+1)gShuttle[id][srFirstSample]=now;
    gShuttle[id][srLastSample]=now;
    if(now-gShuttle[id][srFirstSample]<BV_SHUTTLE_DWELL)return;
    gShuttle[id][srFirstSample]=0;gShuttle[id][srLastSample]=0;gShuttle[id][srBell]=false;
    if(++gShuttle[id][srAt]>=sizeof gShuttleSites){
        BVShuttle_Reset(id);
        SendClientMessage(id,COLOR_INFO,"Рейс Л1 завершён: все остановки обслужены. Новый круг: /shuttle start.");return;
    }
    new label[48],line[145];BVJobs_SiteLabel(gShuttleSites[at+1],label,sizeof label);
    format(line,sizeof line,"Посадка окончена. Следующая остановка: %s. Метка: /shuttle gps.",label);
    SendClientMessage(id,COLOR_INFO,line);
}

stock bool:BVShuttle_Bell(rider) {
    if(!BVTaxi_Player(rider) || GetPlayerState(rider)!=PLAYER_STATE_PASSENGER)return false;
    new v=GetPlayerVehicleID(rider);
    if(v<=0 || v>MAX_VEHICLES || !gFuelWorldOwner[v])return false;
    new id=gFuelWorldOwner[v]-1;
    if(id==rider || !BVShuttle_Live(id,gettime()) || gShuttle[id][srVehicle]!=v || !gShuttle[id][srAt] || gShuttle[id][srBell])return false;
    gShuttle[id][srBell]=true;
    new label[48],line[145];BVJobs_SiteLabel(gShuttleSites[gShuttle[id][srAt]],label,sizeof label);
    format(line,sizeof line,"Звонок Л1: пассажир выходит на следующей остановке: %s.",label);
    SendClientMessage(id,COLOR_INFO,line);SendClientMessage(rider,COLOR_INFO,"Водителю передан сигнал остановки.");return true;
}

public BVShuttle_Show(playerid) {
    if(!BVAuth_Logged(playerid) || !gEntered[playerid])return;
    new body[1200],line[128],label[48],count,shown,now=gettime();
    strcat(body,"Л1 · круговой рейс на личных авто. Проезд бесплатный.\n",sizeof body);
    for(new i=0;i<sizeof gShuttleSites;i++){
        BVJobs_SiteLabel(gShuttleSites[i],label,sizeof label);
        format(line,sizeof line,"%d. %s (GPS %d)\n",i+1,label,gShuttleSites[i]);strcat(body,line,sizeof body);
    }
    strcat(body,"\nВодители на линии · ближайшая остановка:\n",sizeof body);
    for(new id=0;id<MAX_PLAYERS;id++)if(BVShuttle_Live(id,now)){
        count++;
        if(shown>=6)continue;
        BVJobs_SiteLabel(gShuttleSites[gShuttle[id][srAt]],label,sizeof label);
        format(line,sizeof line,"ID %d: %s · %s\n",id,label,gShuttle[id][srFirstSample] ? "посадка":"следует");
        strcat(body,line,sizeof body);shown++;
    }
    if(!count)strcat(body,"Сейчас рейсов нет.\n",sizeof body);
    if(count>shown){format(line,sizeof line,"Ещё рейсов: %d\n",count-shown);strcat(body,line,sizeof body);}
    strcat(body,"\nПассажирам: у остановки сядьте обычной кнопкой посадки. /shuttle bell — попросить остановку. /shuttle gps ID — метка остановки.\nВодителю: /shuttle start у GPS 4, /shuttle gps — ваша следующая остановка, /shuttle stop — закрыть рейс.",sizeof body);
    ShowPlayerDialog(playerid,BV_SHUTTLE_INFO,DIALOG_STYLE_MSGBOX,"Городская линия · Л1",body,"Закрыть","");
}

stock BVShuttle_Command(id,const cmd[]) {
    if(strcmp(cmd,"/shuttle",true) && strfind(cmd,"/shuttle ",true)!=0)return 0;
    if(!BVAuth_Logged(id) || !gEntered[id])return 1;
    if(!strcmp(cmd,"/shuttle start",true)){
        if(!BVShuttle_Start(id))SendClientMessage(id,COLOR_INFO,"Для рейса остановите свою заправленную машину у GPS 4. Закройте другие рейсы и заказы такси.");return 1;
    }
    if(!strcmp(cmd,"/shuttle stop",true)){
        if(BVShuttle_OnDuty(id)){BVShuttle_Reset(id);SendClientMessage(id,COLOR_INFO,"Рейс Л1 закрыт.");}
        else SendClientMessage(id,COLOR_INFO,"У вас нет открытого рейса.");return 1;
    }
    if(!strcmp(cmd,"/shuttle bell",true)){
        if(!BVShuttle_Bell(id))SendClientMessage(id,COLOR_INFO,"Сигнал доступен пассажиру этой линии после отправления, один раз на остановку.");return 1;
    }
    if(!strcmp(cmd,"/shuttle gps",true)){
        BV2_GPS(id,BVShuttle_Live(id,gettime()) ? gShuttleSites[gShuttle[id][srAt]]:gShuttleSites[0]);return 1;
    }
    if(strfind(cmd,"/shuttle gps ",true)==0){
        new site;
        if(BV2_Number(cmd[13],site))for(new i=0;i<sizeof gShuttleSites;i++)if(site==gShuttleSites[i]){BV2_GPS(id,site);return 1;}
        SendClientMessage(id,COLOR_INFO,"Л1: остановки GPS 4, 8, 1, 5.");return 1;
    }
    BVShuttle_Show(id);return 1;
}
