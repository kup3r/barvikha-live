// Player-to-player taxi. Uses existing public exterior landmarks and garage cars;
// no generated cars, NPCs, persistent holds, or new economy source.
#define BV_TAXI_INFO (9021)
#define BV_TAXI_FARE (150)
#define BV_TAXI_WAIT (180)
#define BV_TAXI_TRAVEL (900)

enum BV_TAXI_PHASE {TAXI_NONE, TAXI_OPEN, TAXI_ASSIGNED, TAXI_RIDING}
enum BV_TAXI_ORDER {
    BV_TAXI_PHASE:txPhase,txID,txRider,txRiderSession,txRiderEpoch,
    txDriver,txDriverAccount,txDriverSession,txDriverEpoch,txVehicle,txCarEpoch,
    txFrom,txTo,txUntil,txStarted
}
new gTaxi[MAX_PLAYERS][BV_TAXI_ORDER],gTaxiAssigned[MAX_PLAYERS],gTaxiLastCall[MAX_PLAYERS],gTaxiLastList[MAX_PLAYERS],gTaxiSerial;

stock bool:BVTaxi_Site(site) {
    return site==4 || site==5 || site==7 || site==8;
}
stock bool:BVTaxi_Player(playerid) {
    return playerid>=0 && playerid<MAX_PLAYERS && IsPlayerConnected(playerid) && BVFuel_Player(playerid) &&
        gA[playerid][aID]>0 && gA[playerid][aSession]>0;
}
stock bool:BVTaxi_Rider(rider) {
    return BVTaxi_Player(rider) && gTaxi[rider][txPhase]!=TAXI_NONE &&
        gA[rider][aID]==gTaxi[rider][txRider] && gA[rider][aSession]==gTaxi[rider][txRiderSession] &&
        gAuthEpoch[rider]==gTaxi[rider][txRiderEpoch];
}
stock bool:BVTaxi_Car(driver) {
    return BVTaxi_Player(driver) && GetPlayerState(driver)==PLAYER_STATE_DRIVER && BVFuel_OwnCar(driver) &&
        GetPlayerVehicleID(driver)==gFuelWorld[driver] && gFuelLevel[driver]>0;
}
stock bool:BVTaxi_Driver(rider) {
    new driver=gTaxi[rider][txDriver];
    return gTaxi[rider][txPhase]>=TAXI_ASSIGNED && BVTaxi_Car(driver) && gTaxiAssigned[driver]==rider+1 &&
        gA[driver][aID]==gTaxi[rider][txDriverAccount] && gA[driver][aSession]==gTaxi[rider][txDriverSession] &&
        gAuthEpoch[driver]==gTaxi[rider][txDriverEpoch] && gFuelWorld[driver]==gTaxi[rider][txVehicle] &&
        gFuelCarEpoch[driver]==gTaxi[rider][txCarEpoch];
}
stock bool:BVTaxi_AtStop(playerid,site) {
    if(!BVTaxi_Site(site))return false;
    new Float:x,Float:y,Float:z;
    return BVPublicSitePosition(site,x,y,z) && IsPlayerInRangeOfPoint(playerid,22.0,x,y,z);
}
stock bool:BVTaxi_Stationary(vehicle) {
    new Float:x,Float:y,Float:z;
    return GetVehicleVelocity(vehicle,x,y,z) && floatsqroot(x*x+y*y+z*z)<0.07;
}
stock bool:BVTaxi_Passenger(rider) {
    return GetPlayerState(rider)==PLAYER_STATE_PASSENGER && GetPlayerVehicleID(rider)==gTaxi[rider][txVehicle];
}
stock BVTaxi_Clear(rider,bool:notify) {
    if(gTaxi[rider][txPhase]==TAXI_NONE)return;
    if(gTaxi[rider][txPhase]>=TAXI_ASSIGNED) {
        new driver=gTaxi[rider][txDriver];
        if(driver>=0 && driver<MAX_PLAYERS && gTaxiAssigned[driver]==rider+1) {
            gTaxiAssigned[driver]=0;
            if(notify && IsPlayerConnected(driver) && gAuthEpoch[driver]==gTaxi[rider][txDriverEpoch])
                SendClientMessage(driver,COLOR_INFO,"Такси: заказ закрыт без оплаты.");
        }
    }
    if(notify && IsPlayerConnected(rider) && gAuthEpoch[rider]==gTaxi[rider][txRiderEpoch])
        SendClientMessage(rider,COLOR_INFO,"Такси: заказ закрыт без оплаты.");
    gTaxi[rider][txPhase]=TAXI_NONE;gTaxi[rider][txID]=0;
}
public BVTaxi_Depart(playerid) {
    if(gTaxiAssigned[playerid])BVTaxi_Clear(gTaxiAssigned[playerid]-1,true);
    BVTaxi_Clear(playerid,true);
}
public BVTaxi_Pulse(rider,now) {
    if(gTaxi[rider][txPhase]==TAXI_NONE)return;
    if(now>=gTaxi[rider][txUntil] || !BVTaxi_Rider(rider) ||
       (gTaxi[rider][txPhase]>=TAXI_ASSIGNED && !BVTaxi_Driver(rider)) ||
       (gTaxi[rider][txPhase]==TAXI_RIDING && !BVTaxi_Passenger(rider)))BVTaxi_Clear(rider,true);
}
stock BVTaxi_StateChanged(playerid,PLAYER_STATE:newstate) {
    if(gTaxiAssigned[playerid] && newstate!=PLAYER_STATE_DRIVER)BVTaxi_Clear(gTaxiAssigned[playerid]-1,true);
    if(gTaxi[playerid][txPhase]==TAXI_RIDING && newstate!=PLAYER_STATE_PASSENGER)BVTaxi_Clear(playerid,true);
}
stock bool:BVTaxi_Open(rider,from,to) {
    new now=gettime();
    if(!BVTaxi_Player(rider) || GetPlayerState(rider)!=PLAYER_STATE_ONFOOT ||
       gTaxi[rider][txPhase]!=TAXI_NONE || gTaxiAssigned[rider] || !BVTaxi_AtStop(rider,from) ||
       !BVTaxi_Site(to) || from==to || gTaxiSerial>=2000000000 ||
       (gTaxiLastCall[rider] && now-gTaxiLastCall[rider]<15))return false;
    BV5_SyncCash(gA[rider][aID]);
    if(gA[rider][aCash]<BV_TAXI_FARE)return false;
    new Float:ax,Float:ay,Float:az,Float:bx,Float:by,Float:bz;
    if(!BVPublicSitePosition(from,ax,ay,az) || !BVPublicSitePosition(to,bx,by,bz))return false;
    new Float:dx=ax-bx,Float:dy=ay-by;
    if(dx*dx+dy*dy<2500.0)return false;
    gTaxiLastCall[rider]=now;gTaxi[rider][txPhase]=TAXI_OPEN;gTaxi[rider][txID]=++gTaxiSerial;
    gTaxi[rider][txRider]=gA[rider][aID];gTaxi[rider][txRiderSession]=gA[rider][aSession];gTaxi[rider][txRiderEpoch]=gAuthEpoch[rider];
    gTaxi[rider][txFrom]=from;gTaxi[rider][txTo]=to;gTaxi[rider][txUntil]=now+BV_TAXI_WAIT;
    new line[145];format(line,sizeof line,"Такси: заказ №%d открыт. %d руб. только после поездки. /taxi — статус.",gTaxi[rider][txID],BV_TAXI_FARE);
    SendClientMessage(rider,COLOR_INFO,line);return true;
}
stock bool:BVTaxi_Accept(driver,order) {
    if(!BVTaxi_Car(driver) || BVShuttle_OnDuty(driver) || gTaxiAssigned[driver] || gTaxi[driver][txPhase]!=TAXI_NONE || order<=0)return false;
    new now=gettime();
    for(new rider=0;rider<MAX_PLAYERS;rider++){
        if(gTaxi[rider][txID]!=order || gTaxi[rider][txPhase]!=TAXI_OPEN)continue;
        if(!BVTaxi_Rider(rider) || now>=gTaxi[rider][txUntil] || gA[rider][aID]==gA[driver][aID])return false;
        gTaxi[rider][txPhase]=TAXI_ASSIGNED;gTaxi[rider][txDriver]=driver;gTaxi[rider][txDriverAccount]=gA[driver][aID];
        gTaxi[rider][txDriverSession]=gA[driver][aSession];gTaxi[rider][txDriverEpoch]=gAuthEpoch[driver];
        gTaxi[rider][txVehicle]=gFuelWorld[driver];gTaxi[rider][txCarEpoch]=gFuelCarEpoch[driver];gTaxi[rider][txUntil]=now+BV_TAXI_WAIT;
        gTaxiAssigned[driver]=rider+1;
        new line[145];format(line,sizeof line,"Такси: водитель ID %d взял заказ. Садитесь пассажиром у остановки, затем /taxi board.",driver);
        SendClientMessage(rider,COLOR_INFO,line);
        format(line,sizeof line,"Такси: принят заказ №%d, пассажир ID %d. /taxi gps — посадка.",order,rider);
        SendClientMessage(driver,COLOR_INFO,line);return true;
    }
    return false;
}
stock bool:BVTaxi_Board(rider) {
    new now=gettime(),from=gTaxi[rider][txFrom],driver=gTaxi[rider][txDriver];
    if(gTaxi[rider][txPhase]!=TAXI_ASSIGNED || now>=gTaxi[rider][txUntil] || !BVTaxi_Rider(rider) ||
       !BVTaxi_Driver(rider) || !BVTaxi_Passenger(rider) || !BVTaxi_AtStop(rider,from) ||
       !BVTaxi_AtStop(driver,from) || !BVTaxi_Stationary(gTaxi[rider][txVehicle]))return false;
    gTaxi[rider][txPhase]=TAXI_RIDING;gTaxi[rider][txStarted]=now;gTaxi[rider][txUntil]=now+BV_TAXI_TRAVEL;
    SendClientMessage(driver,COLOR_INFO,"Такси: пассажир сел. /taxi gps — пункт назначения.");
    SendClientMessage(rider,COLOR_INFO,"Такси: поездка началась. По прибытии и остановке — /taxi finish для оплаты.");
    return true;
}
stock bool:BVTaxi_Finish(rider) {
    new now=gettime(),to=gTaxi[rider][txTo],driver=gTaxi[rider][txDriver];
    if(gTaxi[rider][txPhase]!=TAXI_RIDING || now>=gTaxi[rider][txUntil] || now-gTaxi[rider][txStarted]<8 ||
       !BVTaxi_Rider(rider) || !BVTaxi_Driver(rider) || !BVTaxi_Passenger(rider) || !BVTaxi_AtStop(rider,to) ||
       !BVTaxi_AtStop(driver,to) || !BVTaxi_Stationary(gTaxi[rider][txVehicle]) || !BV_Begin())return false;
    new fromAccount=gA[rider][aID],toAccount=gA[driver][aID],query[260],changes,fromKey[65],toKey[65];
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",BV_TAXI_FARE,fromAccount,BV_TAXI_FARE);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE accounts SET cash=cash+%d WHERE id=%d AND cash<=%d",BV_TAXI_FARE,toAccount,BV_MONEY_LIMIT-BV_TAXI_FARE);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1){BV_Rollback();return false;}
    format(fromKey,sizeof fromKey,"taxi:%d:%d:fare",gTaxi[rider][txRiderSession],gTaxi[rider][txID]);
    format(toKey,sizeof toKey,"taxi:%d:%d:pay",gTaxi[rider][txRiderSession],gTaxi[rider][txID]);
    if(!BVBank_InTxLedger(fromAccount,-BV_TAXI_FARE,fromKey,"taxi_fare",true) ||
       !BVBank_InTxLedger(toAccount,BV_TAXI_FARE,toKey,"taxi_pay",true) || !BV_Commit()){BV_Rollback();return false;}
    BVTaxi_Clear(rider,false);BV5_SyncCash(fromAccount);BV5_SyncCash(toAccount);
    new line[145];format(line,sizeof line,"Такси: поездка завершена, оплачено %d руб.",BV_TAXI_FARE);
    SendClientMessage(rider,COLOR_INFO,line);format(line,sizeof line,"Такси: поездка завершена, получено %d руб.",BV_TAXI_FARE);
    SendClientMessage(driver,COLOR_INFO,line);return true;
}
public BVTaxi_Show(playerid) {
    new rider=gTaxiAssigned[playerid] ? gTaxiAssigned[playerid]-1:playerid,body[640],status[210];
    if(gTaxi[rider][txPhase]!=TAXI_NONE) {
        new from[48],to[48];
        BVJobs_SiteLabel(gTaxi[rider][txFrom],from,sizeof from);BVJobs_SiteLabel(gTaxi[rider][txTo],to,sizeof to);
        format(status,sizeof status,"Заказ №%d · %s\n%s > %s\n\n",gTaxi[rider][txID],
            gTaxi[rider][txPhase]==TAXI_OPEN ? "ждёт водителя":gTaxi[rider][txPhase]==TAXI_ASSIGNED ? "ждёт посадки":"в пути",
            from,to);
    }
    format(body,sizeof body,"%sТариф: %d руб. после подтверждения пассажиром.\n\nПассажир: /taxi call 4 8 — пример вызова. Остановки GPS: 4, 5, 7, 8. Подойдите к первой.\nВодитель на своей машине: /taxi list, /taxi accept НОМЕР.\nОба: /taxi gps — точка маршрута; /taxi cancel — отказ.\nПассажир в машине: /taxi board у посадки, /taxi finish у назначения.",status,BV_TAXI_FARE);
    ShowPlayerDialog(playerid,BV_TAXI_INFO,DIALOG_STYLE_MSGBOX,"Городское такси",body,"Закрыть","");
}
stock BVTaxi_Command(playerid,const command[]) {
    if(!strcmp(command,"/taxi",true)){BVTaxi_Show(playerid);return 1;}
    if(strfind(command,"/taxi ",true)!=0)return 0;
    new rider=gTaxiAssigned[playerid] ? gTaxiAssigned[playerid]-1:playerid,from,to;
    if(!strcmp(command,"/taxi cancel",true)){
        if(gTaxi[rider][txPhase]!=TAXI_NONE)BVTaxi_Clear(rider,true);
        else SendClientMessage(playerid,COLOR_INFO,"Такси: активного заказа нет.");
        return 1;
    }
    if(!strcmp(command,"/taxi list",true)){
        new now=gettime();
        if(!BVTaxi_Car(playerid)){SendClientMessage(playerid,COLOR_INFO,"Такси: откройте список за рулём своей машины (/mycars).");return 1;}
        if(gTaxiLastList[playerid] && now-gTaxiLastList[playerid]<3)return 1;
        gTaxiLastList[playerid]=now;
        new body[1024],line[145],fromName[48],toName[48],count;
        for(new i=0;i<MAX_PLAYERS && count<6;i++)if(gTaxi[i][txPhase]==TAXI_OPEN && now<gTaxi[i][txUntil] && BVTaxi_Rider(i) && i!=playerid){
            BVJobs_SiteLabel(gTaxi[i][txFrom],fromName,sizeof fromName);BVJobs_SiteLabel(gTaxi[i][txTo],toName,sizeof toName);
            format(line,sizeof line,"№%d  %s > %s\n",gTaxi[i][txID],fromName,toName);
            strcat(body,line,sizeof body);count++;
        }
        if(!count)format(body,sizeof body,"Открытых заявок нет. Проверьте позже.\n");
        strcat(body,"\nПринять: /taxi accept НОМЕР",sizeof body);
        ShowPlayerDialog(playerid,BV_TAXI_INFO,DIALOG_STYLE_MSGBOX,"Диспетчер · открытые заявки",body,"Закрыть","");return 1;
    }
    if(!strcmp(command,"/taxi gps",true)){
        if(gTaxi[rider][txPhase]!=TAXI_NONE)BV2_GPS(playerid,gTaxi[rider][txPhase]==TAXI_RIDING ? gTaxi[rider][txTo]:gTaxi[rider][txFrom]);
        else SendClientMessage(playerid,COLOR_INFO,"Такси: активного заказа нет.");
        return 1;
    }
    if(!strcmp(command,"/taxi board",true)){
        if(!BVTaxi_Board(playerid))SendClientMessage(playerid,COLOR_INFO,"Такси: сядьте пассажиром в назначенную машину у остановки. Машина должна стоять.");
        return 1;
    }
    if(!strcmp(command,"/taxi finish",true)){
        if(!BVTaxi_Finish(playerid))SendClientMessage(playerid,COLOR_INFO,"Такси: ещё не прибыли, машина не стоит или оплата недоступна. Деньги не списаны.");
        return 1;
    }
    if(strfind(command,"/taxi accept ",true)==0){
        if(!BV2_Number(command[13],to) || !BVTaxi_Accept(playerid,to))SendClientMessage(playerid,COLOR_INFO,"Такси: заказ уже занят или нужен собственный исправный автомобиль.");
        return 1;
    }
    if(strfind(command,"/taxi call ",true)==0 && strlen(command)==14 && command[12]==' '){
        if(command[11]>='0' && command[11]<='9' && command[13]>='0' && command[13]<='9'){
            from=command[11]-'0';to=command[13]-'0';
            if(BVTaxi_Open(playerid,from,to))return 1;
        }
        SendClientMessage(playerid,COLOR_INFO,"Такси: нужны разные остановки GPS 4, 5, 7, 8, наличные и место у остановки отправления.");return 1;
    }
    BVTaxi_Show(playerid);return 1;
}
