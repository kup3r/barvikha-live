// Prepaid in-game rentals for existing published house markers. Never owns, moves or spawns players.
#define BV_HOUSING_SECONDS (86400)
#define BV_HOUSING_MAX_RATE (1000000)
#define BV_HOUSING_DIALOG_BASE (5600)
#define BV_HOUSING_DIALOG_COUNT (200)
#define BV_HOUSING_LIST_CAP (24)

enum BV_HOUSING_ACTION {hNone,hList,hRent,hMine,hReturn}
enum BV_HOUSING_INTENT {
    hiDialog,BV_HOUSING_ACTION:hiAction,hiAccount,hiSession,hiEpoch,hiUntil,
    hiMarker,hiRate,hiRevision,hiRental
}
new gHousingIntent[MAX_PLAYERS][BV_HOUSING_INTENT],gHousingSerial[MAX_PLAYERS];
new gHousingRows[MAX_PLAYERS][BV_HOUSING_LIST_CAP],gHousingRowCount[MAX_PLAYERS];
new gHousingNextExpiry;

forward bool:BVHome_Migrate();
public bool:BVHousing_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS housing_listings(marker_seq INTEGER PRIMARY KEY REFERENCES map_markers(seq),daily_rate INTEGER NOT NULL CHECK(daily_rate BETWEEN 0 AND 1000000),revision INTEGER NOT NULL CHECK(revision BETWEEN 1 AND 2000000000),changed_by INTEGER NOT NULL REFERENCES accounts(id),changed_at INTEGER NOT NULL)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS housing_rentals(id INTEGER PRIMARY KEY AUTOINCREMENT,marker_seq INTEGER NOT NULL REFERENCES housing_listings(marker_seq),account_id INTEGER NOT NULL REFERENCES accounts(id),paid INTEGER NOT NULL CHECK(paid BETWEEN 1 AND 1000000),started_at INTEGER NOT NULL,expires_at INTEGER NOT NULL CHECK(expires_at=started_at+86400),status INTEGER NOT NULL CHECK(status IN(1,2,3)),closed_at INTEGER,CHECK((status=1 AND closed_at IS NULL) OR (status IN(2,3) AND closed_at IS NOT NULL)))") &&
        BV_SQL("CREATE UNIQUE INDEX IF NOT EXISTS housing_one_active_house ON housing_rentals(marker_seq) WHERE status=1") &&
        BV_SQL("CREATE UNIQUE INDEX IF NOT EXISTS housing_one_active_account ON housing_rentals(account_id) WHERE status=1") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS housing_expiry ON housing_rentals(status,expires_at)") &&
        BVHome_Migrate() && BVHousing_ExpireDue(gettime());
}

public bool:BVHousing_ExpireDue(now) {
    new query[220];
    format(query,sizeof query,"UPDATE housing_rentals SET status=3,closed_at=expires_at WHERE status=1 AND expires_at<=%d",now);
    return BV_SQL(query);
}
stock BVHousing_Pulse(now) {
    if(now>=gHousingNextExpiry){
        gHousingNextExpiry=now+60;
        BVHousing_ExpireDue(now);
    }
}
stock BVHousing_Reset(playerid) {
    BVHome_Reset(playerid);
    gHousingIntent[playerid][hiDialog]=0;
    gHousingIntent[playerid][hiAction]=hNone;
    gHousingRowCount[playerid]=0;
}
stock bool:BVHousing_Player(playerid) {
    return BVAuth_Logged(playerid) && gEntered[playerid] && gA[playerid][aSession]>0;
}
stock bool:BVHousing_AtHouse(playerid,const data[BV_MARKER_ROW]) {
    new age=gettime()-gLastPacket[playerid];
    return BVHousing_Player(playerid) && gSpawned[playerid] && gA[playerid][aHealth]>0.0 &&
        !gStaffFrozen[playerid] && age>=0 && age<=3 && GetPlayerState(playerid)==PLAYER_STATE_ONFOOT &&
        GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0 &&
        IsPlayerInRangeOfPoint(playerid,12.0,data[mkX],data[mkY],data[mkZ]);
}
stock bool:BVHousing_Changed(const query[]) {
    new changes;
    return BV_SQL(query) && BV_Int("SELECT changes() AS value",changes) && changes==1;
}
stock bool:BVHousing_SetRate(playerid,markerID,price,const input[]) {
    new data[BV_MARKER_ROW],reason[101],query[490],detail[160];
    if(!BVHousing_Player(playerid) || !BVStaff_Level(playerid,6) || price<0 || price>BV_HOUSING_MAX_RATE ||
       !BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 || !BV_Begin())return false;
    if(!BVMarker_FindRow(markerID,data) || data[mkKind]!=1 || (price>0 && data[mkStatus]!=BV_MARKER_PUBLISHED)){
        BV_Rollback();return false;
    }
    new seq=markerID-BV_MARKER_OFFSET,actor=gA[playerid][aID],now=gettime();
    if(price){
        format(query,sizeof query,"INSERT INTO housing_listings(marker_seq,daily_rate,revision,changed_by,changed_at) VALUES(%d,%d,1,%d,%d) ON CONFLICT(marker_seq) DO UPDATE SET daily_rate=excluded.daily_rate,revision=revision+1,changed_by=excluded.changed_by,changed_at=excluded.changed_at WHERE revision<2000000000",
            seq,price,actor,now);
    }else{
        format(query,sizeof query,"UPDATE housing_listings SET daily_rate=0,revision=revision+1,changed_by=%d,changed_at=%d WHERE marker_seq=%d AND daily_rate>0 AND revision<2000000000",
            actor,now,seq);
    }
    format(detail,sizeof detail,"marker:%d rate:%d reason:%s",markerID,price,reason);
    if(!BVHousing_Changed(query) || !BV_Audit(actor,"housing_listing_changed",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    return true;
}

// Live terms are re-read under BEGIN IMMEDIATE at confirmation time.
stock bool:BVHousing_Offer(markerID,now,data[BV_MARKER_ROW],&price,&revision) {
    if(!BVMarker_FindRow(markerID,data) || data[mkKind]!=1 || data[mkStatus]!=BV_MARKER_PUBLISHED)return false;
    new query[350];
    format(query,sizeof query,"SELECT daily_rate,revision FROM housing_listings l WHERE l.marker_seq=%d AND daily_rate>0 AND NOT EXISTS(SELECT 1 FROM housing_rentals r WHERE r.marker_seq=l.marker_seq AND r.status=1 AND r.expires_at>%d)",
        markerID-BV_MARKER_OFFSET,now);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    new bool:exists=BVDB_Rows(r)==1;
    if(exists){price=BVDB_Int(r,"daily_rate");revision=BVDB_Int(r,"revision");}
    BVDB_Free(r);return exists;
}

stock bool:BVHousing_Current(account,now,&rental,&markerID,&paid,&ends) {
    rental=0;markerID=0;paid=0;ends=0;
    new query[240];
    format(query,sizeof query,"SELECT id,marker_seq,paid,expires_at FROM housing_rentals WHERE account_id=%d AND status=1 AND expires_at>%d",account,now);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)==1){
        rental=BVDB_Int(r,"id");markerID=BVDB_Int(r,"marker_seq")+BV_MARKER_OFFSET;
        paid=BVDB_Int(r,"paid");ends=BVDB_Int(r,"expires_at");
    }
    BVDB_Free(r);return true;
}

stock BVHousing_NewDialog(playerid,BV_HOUSING_ACTION:action) {
    gHousingSerial[playerid]=(gHousingSerial[playerid]+1)%BV_HOUSING_DIALOG_COUNT;
    gHousingIntent[playerid][hiDialog]=BV_HOUSING_DIALOG_BASE+gHousingSerial[playerid];
    gHousingIntent[playerid][hiAction]=action;gHousingIntent[playerid][hiAccount]=gA[playerid][aID];
    gHousingIntent[playerid][hiSession]=gA[playerid][aSession];gHousingIntent[playerid][hiEpoch]=gAuthEpoch[playerid];
    gHousingIntent[playerid][hiUntil]=gettime()+60;
    return gHousingIntent[playerid][hiDialog];
}
stock bool:BVHousing_Bound(playerid) {
    return BVHousing_Player(playerid) && gHousingIntent[playerid][hiAccount]==gA[playerid][aID] &&
        gHousingIntent[playerid][hiSession]==gA[playerid][aSession] && gHousingIntent[playerid][hiEpoch]==gAuthEpoch[playerid] &&
        gettime()<gHousingIntent[playerid][hiUntil];
}
stock BVHousing_Browse(playerid) {
    BVHousing_Reset(playerid);
    new query[390],body[1600],line[68],hex[57],name[29];
    format(query,sizeof query,"SELECT m.seq,m.name_hex,l.daily_rate FROM housing_listings l JOIN map_markers m ON m.seq=l.marker_seq WHERE m.kind=1 AND m.status=2 AND l.daily_rate>0 AND NOT EXISTS(SELECT 1 FROM housing_rentals r WHERE r.marker_seq=m.seq AND r.status=1 AND r.expires_at>%d) ORDER BY m.seq LIMIT %d",
        gettime(),BV_HOUSING_LIST_CAP);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Список аренды временно недоступен.");return;}
    new count=BVDB_Rows(r),shown;
    for(new i=0;i<count;i++){
        new seq=BVDB_Int(r,"seq");
        BVDB_String(r,"name_hex",hex,sizeof hex);
        if(seq>=1 && seq<=BV_MARKER_LAST-BV_MARKER_OFFSET && BV_Unhex(hex,name,sizeof name) && name[0]){
            gHousingRows[playerid][shown++]=seq+BV_MARKER_OFFSET;
            format(line,sizeof line,"%d · %s · %d руб.\n",seq+BV_MARKER_OFFSET,name,BVDB_Int(r,"daily_rate"));
            strcat(body,line,sizeof body);
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);gHousingRowCount[playerid]=shown;
    if(!shown){SendClientMessage(playerid,COLOR_INFO,"Свободных домов в аренду пока нет. /housing mine — текущий договор.");return;}
    ShowPlayerDialog(playerid,BVHousing_NewDialog(playerid,hList),DIALOG_STYLE_LIST,"Жильё · аренда на 24 часа",body,"Выбрать","Закрыть");
}
stock bool:BVHousing_Quote(playerid,markerID) {
    BVHousing_Reset(playerid);
    new now=gettime(),data[BV_MARKER_ROW],price,revision,rental,current,paid,ends;
    if(!BVHousing_Player(playerid) || !BVHousing_Current(gA[playerid][aID],now,rental,current,paid,ends) || rental ||
       !BVHousing_Offer(markerID,now,data,price,revision))return false;
    if(!BVHousing_AtHouse(playerid,data)){
        new line[130];format(line,sizeof line,"Для аренды подойдите к дому пешком на 12 м. /gps %d",markerID);
        SendClientMessage(playerid,COLOR_INFO,line);return true;
    }
    new body[330];format(body,sizeof body,"%s · GPS %d\nСтоимость: %d руб. наличными за 24 часа.\nПродления и возврата оплаты нет.\n\nМетка не открывает интерьер и не передаёт собственность.",data[mkName],markerID,price);
    new dialog=BVHousing_NewDialog(playerid,hRent);
    gHousingIntent[playerid][hiMarker]=markerID;gHousingIntent[playerid][hiRate]=price;
    gHousingIntent[playerid][hiRevision]=revision;
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_MSGBOX,"Подтверждение аренды",body,"Арендовать","Отмена");return true;
}

stock bool:BVHousing_ApplyRent(playerid) {
    if(gHousingIntent[playerid][hiAction]!=hRent || !BVHousing_Bound(playerid))return false;
    new markerID=gHousingIntent[playerid][hiMarker],wanted=gHousingIntent[playerid][hiRate],version=gHousingIntent[playerid][hiRevision];
    new boundAccount=gHousingIntent[playerid][hiAccount],boundSession=gHousingIntent[playerid][hiSession],boundEpoch=gHousingIntent[playerid][hiEpoch];
    BVHousing_Reset(playerid);
    new now=gettime(),account=gA[playerid][aID],price,revision,data[BV_MARKER_ROW],rental,current,paid,ends;
    if(now<=0 || now>2147397247 || !BV_Begin())return false;
    if(!BVHousing_ExpireDue(now) || !BVHousing_Offer(markerID,now,data,price,revision) ||
       price!=wanted || revision!=version || account!=boundAccount || gA[playerid][aID]!=boundAccount ||
       gA[playerid][aSession]!=boundSession || gAuthEpoch[playerid]!=boundEpoch || !BVHousing_AtHouse(playerid,data) ||
       !BVHousing_Current(account,now,rental,current,paid,ends) || rental){
        BV_Rollback();return false;
    }
    new query[340],key[60],detail[160];
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",price,account,price);
    if(!BVHousing_Changed(query)){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO housing_rentals(marker_seq,account_id,paid,started_at,expires_at,status) VALUES(%d,%d,%d,%d,%d,1)",
        markerID-BV_MARKER_OFFSET,account,price,now,now+BV_HOUSING_SECONDS);
    if(!BVHousing_Changed(query) || !BV_Int("SELECT last_insert_rowid() AS value",rental) || rental<1){
        BV_Rollback();return false;
    }
    format(key,sizeof key,"housing:%d:rent",rental);
    format(detail,sizeof detail,"rental:%d marker:%d paid:%d ends:%d",rental,markerID,price,now+BV_HOUSING_SECONDS);
    if(!BVBank_InTxLedger(account,-price,key,"housing_rent",true) || !BV_Audit(account,"housing_rented",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    BV5_SyncCash(account);return true;
}
// A zero rate removes the offer, not the paid renter's route. Recheck the
// actual listing and published House record, not the old quote or UI snapshot.
stock bool:BVHousing_RouteDestination(markerID,data[BV_MARKER_ROW]) {
    if(!BVMarker_FindRow(markerID,data) || data[mkKind]!=1 || data[mkStatus]!=BV_MARKER_PUBLISHED)return false;
    new query[120],exists;
    format(query,sizeof query,"SELECT EXISTS(SELECT 1 FROM housing_listings WHERE marker_seq=%d) AS value",markerID-BV_MARKER_OFFSET);
    return BV_Int(query,exists) && exists==1;
}
stock BVHousing_Mine(playerid) {
    BVHousing_Reset(playerid);
    new rental,markerID,paid,ends,now=gettime(),body[260],title[65],data[BV_MARKER_ROW];
    if(!BVHousing_Current(gA[playerid][aID],now,rental,markerID,paid,ends)){
        SendClientMessage(playerid,COLOR_INFO,"Договор аренды сейчас недоступен.");return;
    }
    if(!rental){SendClientMessage(playerid,COLOR_INFO,"Активной аренды нет. /housing — свободные дома; /housing reclaim — забытые вещи.");return;}
    new bool:route=BVHousing_RouteDestination(markerID,data);
    new name[29];
    if(data[mkKind]==1)format(name,sizeof name,"%s",data[mkName]);
    else format(name,sizeof name,"Дом");
    format(title,sizeof title,"Договор #%d · %s",rental,name);
    format(body,sizeof body,"%d руб. · Осталось: %d мин.%s\n%sВернуть жильё\n%s",
        paid,(ends-now+59)/60,route ? "" : " · Метка снята с карты",route ? "Маршрут до дома\n" : "",route ? "Личный шкаф":"Бюро находок");
    new dialog=BVHousing_NewDialog(playerid,hMine);
    gHousingIntent[playerid][hiRental]=rental;
    gHousingIntent[playerid][hiMarker]=route ? markerID : 0;
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_TABLIST_HEADERS,title,body,"Выбрать","Закрыть");
}
stock bool:BVHousing_Route(playerid,expected,expectedMarker) {
    new rental,markerID,paid,ends,data[BV_MARKER_ROW];
    if(!BVHousing_Player(playerid) || expected<1 || expectedMarker<=BV_MARKER_OFFSET ||
       !BVHousing_Current(gA[playerid][aID],gettime(),rental,markerID,paid,ends) ||
       rental!=expected || markerID!=expectedMarker || !BVHousing_RouteDestination(markerID,data))return false;
    BV2_GPS(playerid,markerID);return true;
}
stock bool:BVHousing_RequestReturn(playerid,expected=0) {
    BVHousing_Reset(playerid);
    new rental,markerID,paid,ends;
    if(!BVHousing_Current(gA[playerid][aID],gettime(),rental,markerID,paid,ends) || !rental || (expected && expected!=rental))return false;
    new dialog=BVHousing_NewDialog(playerid,hReturn);
    gHousingIntent[playerid][hiRental]=rental;
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_MSGBOX,"Вернуть арендованный дом",
        "Договор закончится сразу. Оплата за уже начатые 24 часа не возвращается.", "Вернуть","Отмена");
    return true;
}
stock bool:BVHousing_ApplyReturn(playerid) {
    if(gHousingIntent[playerid][hiAction]!=hReturn || !BVHousing_Bound(playerid))return false;
    new rental=gHousingIntent[playerid][hiRental],account=gA[playerid][aID],now=gettime(),query[310],detail[70];
    BVHousing_Reset(playerid);
    if(rental<1 || !BV_Begin())return false;
    format(query,sizeof query,"UPDATE housing_rentals SET status=2,closed_at=%d WHERE id=%d AND account_id=%d AND status=1 AND expires_at>%d",now,rental,account,now);
    format(detail,sizeof detail,"rental:%d",rental);
    if(!BVHousing_Changed(query) || !BV_Audit(account,"housing_returned",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    return true;
}

stock BVHousing_Dialog(playerid,dialogid,response,listitem) {
    if(BVHome_Reply(playerid,dialogid,response,listitem))return 1;
    if(dialogid<BV_HOUSING_DIALOG_BASE || dialogid>=BV_HOUSING_DIALOG_BASE+BV_HOUSING_DIALOG_COUNT)return 0;
    if(dialogid!=gHousingIntent[playerid][hiDialog])return 1;
    if(!BVHousing_Bound(playerid) || !response){BVHousing_Reset(playerid);return 1;}
    gHousingIntent[playerid][hiDialog]=0;
    switch(gHousingIntent[playerid][hiAction]){
        case hList: {
            if(listitem>=0 && listitem<gHousingRowCount[playerid] && BVHousing_Quote(playerid,gHousingRows[playerid][listitem]))return 1;
            BVHousing_Reset(playerid);SendClientMessage(playerid,COLOR_INFO,"Предложение недоступно. /housing обновляет список.");
        }
        case hRent: SendClientMessage(playerid,COLOR_INFO,BVHousing_ApplyRent(playerid) ?
            "Аренда оплачена на 24 часа. /housing mine — договор." :
            "Аренда не оформлена: проверьте условия, цену, деньги и расстояние. Ничего не списано.");
        case hMine: {
            new expected=gHousingIntent[playerid][hiRental],markerID=gHousingIntent[playerid][hiMarker];
            BVHousing_Reset(playerid);
            if(listitem==0 && markerID){
                if(!BVHousing_Route(playerid,expected,markerID))
                    SendClientMessage(playerid,COLOR_INFO,"Маршрут больше недоступен. /housing mine");
            }else if(listitem==(markerID ? 1 : 0)){
                if(!BVHousing_RequestReturn(playerid,expected))
                    SendClientMessage(playerid,COLOR_INFO,"Этот договор больше не активен. /housing mine");
            }else if(listitem==(markerID ? 2 : 1)){
                BVHome_Open(playerid,!markerID,markerID ? expected:0);
            }
        }
        case hReturn: SendClientMessage(playerid,COLOR_INFO,BVHousing_ApplyReturn(playerid) ?
            "Дом возвращён. Списание не повторялось, оплата не возвращается." :
            "Вернуть дом не удалось: договор изменился либо хранилище недоступно.");
        case hNone:BVHousing_Reset(playerid);
    }
    return 1;
}
stock BVHousing_Command(playerid,const cmd[]) {
    new cursor,head[15],action[12],value[16],markerID,rate;
    if(!BV2_Word(cmd,cursor,head,sizeof head) || strcmp(head,"/housing",true))return 0;
    if(!BVHousing_Player(playerid))return 1;
    if(!cmd[cursor])BVHousing_Browse(playerid);
    else if(BV2_Word(cmd,cursor,action,sizeof action)){
        if(!strcmp(action,"mine",true) && !cmd[cursor])BVHousing_Mine(playerid);
        else if(!strcmp(action,"storage",true) && !cmd[cursor])BVHome_Open(playerid,false);
        else if(!strcmp(action,"reclaim",true) && !cmd[cursor])BVHome_Open(playerid,true);
        else if(!strcmp(action,"return",true) && !cmd[cursor]){
            if(!BVHousing_RequestReturn(playerid))SendClientMessage(playerid,COLOR_INFO,"Активного договора для возврата нет или данные недоступны.");
        }
        else if(!strcmp(action,"rent",true) && BV2_Word(cmd,cursor,value,sizeof value) && !cmd[cursor] && BV2_Number(value,markerID)){
            if(!BVHousing_Quote(playerid,markerID))SendClientMessage(playerid,COLOR_INFO,"Дом недоступен или у вас уже есть аренда. /housing");
        }
        else if(!strcmp(action,"set",true) && BV2_Word(cmd,cursor,value,sizeof value) && BV2_Number(value,markerID) &&
            BV2_Word(cmd,cursor,value,sizeof value) && BV2_Number(value,rate)){
            SendClientMessage(playerid,COLOR_INFO,BVHousing_SetRate(playerid,markerID,rate,cmd[cursor]) ?
                "Условия аренды сохранены. Действующие договоры не изменены." :
                "Тариф не изменён. Нужны права Основателя, опубликованный дом и причина.");
        }
        else SendClientMessage(playerid,COLOR_INFO,"/housing · /housing rent ID · /housing mine · /housing storage · /housing reclaim · /housing return");
    }
    return 1;
}

#include <bv_home_storage>
