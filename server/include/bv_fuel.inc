// Garage-owned cars only. Published, explicitly priced fuel businesses only.
#define BV_FUEL_UNIT_METERS (250.0)
#define BV_FUEL_MAX_RATE (100000)
#define BV_FUEL_DIALOG_BASE (6600)
#define BV_FUEL_DIALOG_COUNT (200)

enum BV_FUEL_QUOTE {
    fqDialog,fqAccount,fqSession,fqEpoch,fqExpires,fqMarker,fqRate,fqPriceRev,fqListingRev,
    fqVehicle,fqOwned,fqCarEpoch,fqLevel,fqUnits
}
new gFuelQuote[MAX_PLAYERS][BV_FUEL_QUOTE],gFuelDialogSerial[MAX_PLAYERS];
new gFuelOwned[MAX_PLAYERS],gFuelWorld[MAX_PLAYERS],gFuelCarEpoch[MAX_PLAYERS],gFuelLevel[MAX_PLAYERS];
new gFuelWorldOwner[MAX_VEHICLES+1],gFuelSample[MAX_PLAYERS];
new Float:gFuelX[MAX_PLAYERS],Float:gFuelY[MAX_PLAYERS],Float:gFuelTravel[MAX_PLAYERS];

public bool:BVFuel_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS vehicle_fuel(owned_id INTEGER PRIMARY KEY REFERENCES owned_vehicles(id),units INTEGER NOT NULL CHECK(units BETWEEN 0 AND 100),updated_at INTEGER NOT NULL)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS fuel_prices(marker_seq INTEGER PRIMARY KEY REFERENCES business_listings(marker_seq),unit_price INTEGER NOT NULL CHECK(unit_price BETWEEN 0 AND 100000),revision INTEGER NOT NULL CHECK(revision BETWEEN 1 AND 2000000000),changed_by INTEGER NOT NULL REFERENCES accounts(id),changed_at INTEGER NOT NULL)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS fuel_receipts(id INTEGER PRIMARY KEY AUTOINCREMENT,marker_seq INTEGER NOT NULL REFERENCES fuel_prices(marker_seq),owned_id INTEGER NOT NULL REFERENCES owned_vehicles(id),account_id INTEGER NOT NULL REFERENCES accounts(id),units INTEGER NOT NULL CHECK(units BETWEEN 1 AND 100),unit_price INTEGER NOT NULL CHECK(unit_price BETWEEN 1 AND 100000),created_at INTEGER NOT NULL)");
}
stock BVFuel_Cancel(playerid) {gFuelQuote[playerid][fqDialog]=0;}
stock BVFuel_Clear(playerid) {
    new vehicle=gFuelWorld[playerid];
    if(vehicle>0 && vehicle<=MAX_VEHICLES && gFuelWorldOwner[vehicle]==playerid+1)gFuelWorldOwner[vehicle]=0;
    gFuelOwned[playerid]=0;gFuelWorld[playerid]=0;gFuelLevel[playerid]=0;
    gFuelSample[playerid]=0;gFuelTravel[playerid]=0.0;BVFuel_Cancel(playerid);
}
stock BVFuel_Bind(playerid,owned,vehicle,units) {
    BVFuel_Clear(playerid);
    if(vehicle<=0 || vehicle>MAX_VEHICLES)return;
    gFuelOwned[playerid]=owned;gFuelWorld[playerid]=vehicle;gFuelLevel[playerid]=units;
    gFuelCarEpoch[playerid]++;gFuelWorldOwner[vehicle]=playerid+1;
}
stock bool:BVFuel_Read(account,owned,&units) {
    new query[285];format(query,sizeof query,"SELECT COALESCE(f.units,%d) AS value FROM owned_vehicles o LEFT JOIN vehicle_fuel f ON f.owned_id=o.id WHERE o.id=%d AND o.account_id=%d",BV_FUEL_CAPACITY,owned,account);
    return BV_Int(query,units) && units>=0 && units<=BV_FUEL_CAPACITY;
}
stock bool:BVFuel_Player(playerid) {
    new age=gettime()-gLastPacket[playerid];
    return BVBusiness_Player(playerid) && gSpawned[playerid] && gA[playerid][aHealth]>0.0 && !gStaffFrozen[playerid] &&
        age>=0 && age<=3 && GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0;
}
stock bool:BVFuel_OwnCar(playerid) {
    new vehicle=gFuelWorld[playerid];
    return vehicle>0 && vehicle<=MAX_VEHICLES && gFuelOwned[playerid]>0 && gOwnedWorld[playerid]==vehicle &&
        gFuelWorldOwner[vehicle]==playerid+1 && IsValidVehicle(vehicle) &&
        GetVehicleInterior(vehicle)==0 && GetVehicleVirtualWorld(vehicle)==0;
}
stock BVFuel_DriverEnter(playerid) {
    new vehicle=GetPlayerVehicleID(playerid);
    if(vehicle<=0 || vehicle>MAX_VEHICLES || !gFuelWorldOwner[vehicle])return;
    if(gFuelWorldOwner[vehicle]!=playerid+1 || !BVBusiness_Player(playerid)){
        RemovePlayerFromVehicle(playerid,true);SendClientMessage(playerid,COLOR_INFO,"Личный автомобиль может вести только его владелец.");return;
    }
    if(!gFuelLevel[playerid]){
        RemovePlayerFromVehicle(playerid,true);SendClientMessage(playerid,COLOR_INFO,"Топливо кончилось. У АЗС — /fuel. Если далеко: /parkcar, затем вызовите машину у АЗС.");
    }
}
stock BVFuel_Destroyed(vehicleid) {
    if(vehicleid<=0 || vehicleid>MAX_VEHICLES || !gFuelWorldOwner[vehicleid])return;
    new owner=gFuelWorldOwner[vehicleid]-1;
    if(gFuelWorld[owner]!=vehicleid)return;
    BVFuel_Clear(owner);gOwnedWorld[owner]=INVALID_VEHICLE_ID;
    if(IsValidVehicle(vehicleid))DestroyVehicle(vehicleid);
}
stock bool:BVFuel_Save(account,owned,units) {
    new query[490];
    format(query,sizeof query,"INSERT INTO vehicle_fuel(owned_id,units,updated_at) SELECT id,%d,%d FROM owned_vehicles WHERE id=%d AND account_id=%d ON CONFLICT(owned_id) DO UPDATE SET units=excluded.units,updated_at=excluded.updated_at",units,gettime(),owned,account);
    return BVBusiness_Changed(query);
}
stock BVFuel_Pulse(playerid,now) {
    if(!BVFuel_Player(playerid) || !BVFuel_OwnCar(playerid) || GetPlayerState(playerid)!=PLAYER_STATE_DRIVER ||
       GetPlayerVehicleID(playerid)!=gFuelWorld[playerid]){
        gFuelSample[playerid]=0;return;
    }
    if(!gFuelLevel[playerid]){gFuelSample[playerid]=0;BVFuel_DriverEnter(playerid);return;}
    new Float:x,Float:y,Float:z;
    if(!GetVehiclePos(gFuelWorld[playerid],x,y,z)){gFuelSample[playerid]=0;return;}
    new delta=now-gFuelSample[playerid],Float:dx=x-gFuelX[playerid],Float:dy=y-gFuelY[playerid];
    gFuelSample[playerid]=now;gFuelX[playerid]=x;gFuelY[playerid]=y;
    // Skip initial/stale samples, relocations and small stationary sync jitter.
    if(delta<1 || delta>2)return;
    new Float:length=floatsqroot(dx*dx+dy*dy);
    if(length<1.5 || length>140.0*delta)return;
    gFuelTravel[playerid]+=length;
    if(gFuelTravel[playerid]>BV_FUEL_UNIT_METERS*2.0)gFuelTravel[playerid]=BV_FUEL_UNIT_METERS*2.0;
    new consumed=floatround(gFuelTravel[playerid]/BV_FUEL_UNIT_METERS,floatround_floor);
    if(consumed<1)return;
    new before=gFuelLevel[playerid],remaining=max(0,before-consumed);
    if(!BVFuel_Save(gA[playerid][aID],gFuelOwned[playerid],remaining))return;
    gFuelLevel[playerid]=remaining;gFuelTravel[playerid]-=consumed*BV_FUEL_UNIT_METERS;
    if(before>10 && remaining<=10 && remaining>0)SendClientMessage(playerid,COLOR_INFO,"Топлива мало. /fuel — уровень бака.");
    if(!remaining)BVFuel_DriverEnter(playerid);
}
stock bool:BVFuel_SetPrice(playerid,marker,rate,const input[]) {
    new data[BV_MARKER_ROW],category,price,bread,listingRev,buyer,reason[101],detail[180],query[600];
    if(!BVBusiness_Player(playerid) || !BVStaff_Level(playerid,6) || rate<0 || rate>BV_FUEL_MAX_RATE ||
       !BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 || !BV_Begin())return false;
    if(!BVBusiness_Listing(marker,data,category,price,bread,listingRev,buyer) || category!=BV_BUSINESS_FUEL){BV_Rollback();return false;}
    new account=gA[playerid][aID];
    format(query,sizeof query,"INSERT INTO fuel_prices(marker_seq,unit_price,revision,changed_by,changed_at) VALUES(%d,%d,1,%d,%d) ON CONFLICT(marker_seq) DO UPDATE SET unit_price=excluded.unit_price,revision=revision+1,changed_by=excluded.changed_by,changed_at=excluded.changed_at WHERE revision<2000000000",marker-BV_MARKER_OFFSET,rate,account,gettime());
    format(detail,sizeof detail,"marker:%d rate:%d reason:%s",marker,rate,reason);
    if(!BVBusiness_Changed(query) || !BV_Audit(account,"fuel_price_set",detail) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVFuel_Offer(marker,data[BV_MARKER_ROW],&rate,&priceRev,&listingRev) {
    new category,price,bread,buyer,query[300];
    if(!BVBusiness_Listing(marker,data,category,price,bread,listingRev,buyer) || category!=BV_BUSINESS_FUEL)return false;
    format(query,sizeof query,"SELECT unit_price,revision FROM fuel_prices WHERE marker_seq=%d AND unit_price>0",marker-BV_MARKER_OFFSET);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    new bool:found=BVDB_Rows(r)==1;
    if(found){rate=BVDB_Int(r,"unit_price");priceRev=BVDB_Int(r,"revision");}
    BVDB_Free(r);return found && rate<=BV_FUEL_MAX_RATE;
}
stock BVFuel_DirectoryRate(marker) {
    new data[BV_MARKER_ROW],rate,priceRev,listingRev;
    return BVFuel_Offer(marker,data,rate,priceRev,listingRev) ? rate:0;
}
stock bool:BVFuel_At(playerid,const data[BV_MARKER_ROW]) {
    if(!BVFuel_Player(playerid) || !BVFuel_OwnCar(playerid) ||
       !IsPlayerInRangeOfPoint(playerid,15.0,data[mkX],data[mkY],data[mkZ]))return false;
    new vehicle=gFuelWorld[playerid],Float:x,Float:y,Float:z,PLAYER_STATE:playerState=GetPlayerState(playerid);
    if(playerState==PLAYER_STATE_DRIVER){
        if(GetPlayerVehicleID(playerid)!=vehicle)return false;
    }else if(playerState!=PLAYER_STATE_ONFOOT)return false;
    if(!GetVehicleVelocity(vehicle,x,y,z) || x*x+y*y+z*z>0.0016)return false;
    if(!GetVehiclePos(vehicle,x,y,z) || !IsPlayerInRangeOfPoint(playerid,6.0,x,y,z))return false;
    x-=data[mkX];y-=data[mkY];z-=data[mkZ];
    return x*x+y*y+z*z<=225.0;
}
stock bool:BVFuel_Quote(playerid,marker,requested=0) {
    BVFuel_Cancel(playerid);
    new data[BV_MARKER_ROW],rate,priceRev,listingRev,level,body[415];
    if(!BVFuel_Offer(marker,data,rate,priceRev,listingRev) || !BVFuel_At(playerid,data) ||
       !BVFuel_Read(gA[playerid][aID],gFuelOwned[playerid],level))return false;
    new units=requested==0 ? BV_FUEL_CAPACITY-level:requested;
    if(units<1 || units>BV_FUEL_CAPACITY-level)return false;
    gFuelDialogSerial[playerid]=(gFuelDialogSerial[playerid]+1)%BV_FUEL_DIALOG_COUNT;
    gFuelQuote[playerid][fqDialog]=BV_FUEL_DIALOG_BASE+gFuelDialogSerial[playerid];
    gFuelQuote[playerid][fqAccount]=gA[playerid][aID];gFuelQuote[playerid][fqSession]=gA[playerid][aSession];
    gFuelQuote[playerid][fqEpoch]=gAuthEpoch[playerid];gFuelQuote[playerid][fqExpires]=gettime()+60;
    gFuelQuote[playerid][fqMarker]=marker;gFuelQuote[playerid][fqRate]=rate;gFuelQuote[playerid][fqPriceRev]=priceRev;gFuelQuote[playerid][fqListingRev]=listingRev;
    gFuelQuote[playerid][fqVehicle]=gFuelWorld[playerid];gFuelQuote[playerid][fqOwned]=gFuelOwned[playerid];
    gFuelQuote[playerid][fqCarEpoch]=gFuelCarEpoch[playerid];gFuelQuote[playerid][fqLevel]=level;gFuelQuote[playerid][fqUnits]=units;
    format(body,sizeof body,"%s · GPS %d\nБак: %d / %d -> %d / %d\n%d ед. x %d руб. = %d руб. наличными.\n\nОставайтесь у своей припаркованной машины.",data[mkName],marker,level,BV_FUEL_CAPACITY,level+units,BV_FUEL_CAPACITY,units,rate,units*rate);
    ShowPlayerDialog(playerid,gFuelQuote[playerid][fqDialog],DIALOG_STYLE_MSGBOX,"Заправка автомобиля",body,"Заправить","Отмена");
    return true;
}
stock bool:BVFuel_Refill(playerid) {
    new account=gA[playerid][aID],owned=gFuelOwned[playerid],marker=gFuelQuote[playerid][fqMarker],units=gFuelQuote[playerid][fqUnits];
    if(!BVFuel_Player(playerid) || gettime()>=gFuelQuote[playerid][fqExpires] || account!=gFuelQuote[playerid][fqAccount] ||
       gA[playerid][aSession]!=gFuelQuote[playerid][fqSession] || gAuthEpoch[playerid]!=gFuelQuote[playerid][fqEpoch] ||
       gFuelWorld[playerid]!=gFuelQuote[playerid][fqVehicle] || owned!=gFuelQuote[playerid][fqOwned] ||
       gFuelCarEpoch[playerid]!=gFuelQuote[playerid][fqCarEpoch] || !BV_Begin())return false;
    new data[BV_MARKER_ROW],rate,priceRev,listingRev,level,query[490],receipt,key[64],detail[110];
    if(!BVFuel_Offer(marker,data,rate,priceRev,listingRev) || rate!=gFuelQuote[playerid][fqRate] ||
       priceRev!=gFuelQuote[playerid][fqPriceRev] || listingRev!=gFuelQuote[playerid][fqListingRev] || !BVFuel_At(playerid,data) ||
       !BVFuel_Read(account,owned,level) || level!=gFuelQuote[playerid][fqLevel] || units<1 || units>BV_FUEL_CAPACITY-level){
        BV_Rollback();return false;
    }
    new total=rate*units,now=gettime();
    format(query,sizeof query,"INSERT INTO fuel_receipts(marker_seq,owned_id,account_id,units,unit_price,created_at) VALUES(%d,%d,%d,%d,%d,%d)",marker-BV_MARKER_OFFSET,owned,account,units,rate,now);
    if(!BVBusiness_Changed(query) || !BV_Int("SELECT last_insert_rowid() AS value",receipt) || receipt<1){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",total,account,total);
    format(key,sizeof key,"fuel:refill:%d",receipt);
    format(detail,sizeof detail,"marker:%d car:%d units:%d total:%d",marker,owned,units,total);
    if(!BVBusiness_Changed(query) || !BVFuel_Save(account,owned,level+units) || !BVBank_InTxLedger(account,-total,key,"fuel_refill",true) ||
       !BVBusiness_FinanceCredit(marker,account,total,2,receipt) || !BV_Audit(account,"fuel_refill",detail) || !BV_Commit()){BV_Rollback();return false;}
    gFuelLevel[playerid]=level+units;gFuelSample[playerid]=0;BV5_SyncCash(account);
    return true;
}
stock BVFuel_Dialog(playerid,dialogid,response) {
    if(dialogid<BV_FUEL_DIALOG_BASE || dialogid>=BV_FUEL_DIALOG_BASE+BV_FUEL_DIALOG_COUNT)return 0;
    if(dialogid!=gFuelQuote[playerid][fqDialog])return 1;
    BVFuel_Cancel(playerid);
    if(response)SendClientMessage(playerid,COLOR_INFO,BVFuel_Refill(playerid) ? "Топливо зачислено в бак. /fuel — уровень." :
        "Заправка отклонена. Проверьте цену, деньги и положение машины. Списания нет.");
    return 1;
}
// Voluntary storage, not a refill or repair; bound car fuel remains in SQLite.
stock bool:BVFuel_Park(playerid) {
    if(!BVFuel_Player(playerid) || !BVFuel_OwnCar(playerid) || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT)return false;
    new vehicle=gFuelWorld[playerid],Float:x,Float:y,Float:z;
    if(!GetVehicleVelocity(vehicle,x,y,z) || x*x+y*y+z*z>0.0016 ||
       !GetVehiclePos(vehicle,x,y,z) || !IsPlayerInRangeOfPoint(playerid,6.0,x,y,z))return false;
    for(new id=0;id<MAX_PLAYERS;id++){
        if(IsPlayerConnected(id) && GetPlayerVehicleID(id)==vehicle)return false;
    }
    if(!DestroyVehicle(vehicle))return false;
    BVFuel_Clear(playerid);gOwnedWorld[playerid]=INVALID_VEHICLE_ID;return true;
}
stock BVFuel_GarageIdentity(playerid,&world,&epoch) {
    if(!BVFuel_OwnCar(playerid))return 0;
    world=gFuelWorld[playerid];epoch=gFuelCarEpoch[playerid];return gFuelOwned[playerid];
}
stock bool:BVFuel_ParkBound(playerid,owned,world,epoch) {
    return owned>0 && owned==gFuelOwned[playerid] && world==gFuelWorld[playerid] && epoch==gFuelCarEpoch[playerid] &&
        BVFuel_Park(playerid);
}
stock BVFuel_Command(playerid,const cmd[]) {
    new cursor,head[16],value[13],marker,units;
    if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/fuelprice",true)){
        new bool:ok=BV2_Word(cmd,cursor,value,sizeof value) && BV2_Number(value,marker) &&
            BV2_Word(cmd,cursor,value,sizeof value) && BV2_Number(value,units) && BVFuel_SetPrice(playerid,marker,units,cmd[cursor]);
        SendClientMessage(playerid,COLOR_INFO,ok ? "Цена топлива сохранена." : "/fuelprice ID цена причина · роль 6; цена 0 отключает продажу топлива.");
        return 1;
    }
    if(!strcmp(head,"/parkcar",true)){
        SendClientMessage(playerid,COLOR_INFO,!cmd[cursor] && BVFuel_Park(playerid) ?
            "Машина убрана, топливо сохранено. /mycars — вызвать снова." :
            "Подойдите пешком к своей неподвижной машине без пассажиров, в основном мире.");
        return 1;
    }
    if(strcmp(head,"/fuel",true))return 0;
    if(gBizIntent[playerid][biAction]==bizFuelStations)BVBusiness_Reset(playerid);
    BVFuel_Cancel(playerid);
    if(!cmd[cursor]){
        new line[195];
        if(BVFuel_Player(playerid) && BVFuel_OwnCar(playerid))format(line,sizeof line,"Топливо личной машины: %d / %d. /fuel ID [количество] у АЗС. /fuel stations — список.",gFuelLevel[playerid],BV_FUEL_CAPACITY);
        else format(line,sizeof line,"Сначала вызовите свою машину через /mycars.");
        SendClientMessage(playerid,COLOR_INFO,line);return 1;
    }
    new bool:parsed=BV2_Word(cmd,cursor,value,sizeof value);
    if(parsed && (!strcmp(value,"stations",true) || !strcmp(value,"nearest",true))){
        if(!cmd[cursor])BVBusiness_FuelStations(playerid,!strcmp(value,"nearest",true));
        else SendClientMessage(playerid,COLOR_INFO,"/fuel stations — список; /fuel nearest — маршрут до ближайшей АЗС.");
        return 1;
    }
    new bool:ok=parsed && BV2_Number(value,marker);
    if(ok && cmd[cursor])ok=BV2_Word(cmd,cursor,value,sizeof value) && BV2_Number(value,units) && units>0 && units<=BV_FUEL_CAPACITY && !cmd[cursor];
    if(!ok || !BVFuel_Quote(playerid,marker,units))SendClientMessage(playerid,COLOR_INFO,"/fuel ID [ед.] · припаркуйте свою машину у действующей АЗС. Проверьте место в баке.");
    return 1;
}
