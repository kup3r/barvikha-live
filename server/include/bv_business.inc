// A reviewed GPS Business marker is a location, not an automatically priced property.
#define BV_BUSINESS_DIALOG_BASE (5800)
#define BV_BUSINESS_DIALOG_COUNT (200)
#define BV_BUSINESS_MAX_PRICE (1000000000)
#define BV_BUSINESS_MAX_BREAD (100000)
#define BV_BUSINESS_GENERAL (0)
#define BV_BUSINESS_247 (1)
#define BV_BUSINESS_FUEL (2)
#define BV_BUSINESS_CLOTHES (3)

enum BV_BIZ_ACTION {bizNone,bizOffers,bizOwned,bizBuy,bizShop,bizBread,bizCategories,bizDirectory,bizPlace,bizFuelStations,bizCashDesk,bizCashConfirm,bizOwnedList}
enum BV_BIZ_INTENT {
    biDialog,BV_BIZ_ACTION:biAction,biAccount,biSession,biEpoch,biUntil,biMarker,biPrice,biRevision
}
new gBizIntent[MAX_PLAYERS][BV_BIZ_INTENT],gBizSerial[MAX_PLAYERS];
new gBizRows[MAX_PLAYERS][BV_MARKER_PUBLISHED_CAP],gBizRowCount[MAX_PLAYERS];

public bool:BVBusiness_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS business_listings(marker_seq INTEGER PRIMARY KEY REFERENCES map_markers(seq),category INTEGER NOT NULL CHECK(category BETWEEN 0 AND 3),sale_price INTEGER NOT NULL CHECK(sale_price BETWEEN 0 AND 1000000000),bread_price INTEGER NOT NULL CHECK(bread_price BETWEEN 0 AND 100000),revision INTEGER NOT NULL CHECK(revision BETWEEN 1 AND 2000000000),changed_by INTEGER NOT NULL REFERENCES accounts(id),changed_at INTEGER NOT NULL,CHECK(bread_price=0 OR category=1))") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS business_ownership(marker_seq INTEGER PRIMARY KEY REFERENCES business_listings(marker_seq),buyer INTEGER NOT NULL REFERENCES accounts(id),price_paid INTEGER NOT NULL CHECK(price_paid BETWEEN 1 AND 1000000000),purchased_at INTEGER NOT NULL)") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS business_ownership_buyer ON business_ownership(buyer,marker_seq)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS business_retail_receipts(id INTEGER PRIMARY KEY AUTOINCREMENT,marker_seq INTEGER NOT NULL REFERENCES business_listings(marker_seq),buyer INTEGER NOT NULL REFERENCES accounts(id),item_id INTEGER NOT NULL,amount INTEGER NOT NULL CHECK(amount BETWEEN 1 AND 100000),purchased_at INTEGER NOT NULL)");
}

stock BVBusiness_Reset(playerid) {
    gBizIntent[playerid][biDialog]=0;gBizIntent[playerid][biAction]=bizNone;
    gBizRowCount[playerid]=0;
}

stock bool:BVBusiness_Player(playerid) {
    return BVAuth_Logged(playerid) && gEntered[playerid] && gA[playerid][aSession]>0;
}

stock bool:BVBusiness_At(playerid,const data[BV_MARKER_ROW]) {
    new age=gettime()-gLastPacket[playerid];
    return BVBusiness_Player(playerid) && gSpawned[playerid] && gA[playerid][aHealth]>0.0 &&
        !gStaffFrozen[playerid] && age>=0 && age<=3 && GetPlayerState(playerid)==PLAYER_STATE_ONFOOT &&
        GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0 &&
        IsPlayerInRangeOfPoint(playerid,12.0,data[mkX],data[mkY],data[mkZ]);
}

stock bool:BVBusiness_Changed(const query[]) {
    new changes;
    return BV_SQL(query) && BV_Int("SELECT changes() AS value",changes) && changes==1;
}

stock bool:BVBusiness_Listing(markerID,data[BV_MARKER_ROW],&category,&price,&bread,&revision,&buyer) {
    if(!BVMarker_FindRow(markerID,data) || data[mkKind]!=2 || data[mkStatus]!=BV_MARKER_PUBLISHED)return false;
    new query[330];format(query,sizeof query,"SELECT category,sale_price,bread_price,revision,COALESCE(o.buyer,0) AS buyer FROM business_listings l LEFT JOIN business_ownership o ON o.marker_seq=l.marker_seq WHERE l.marker_seq=%d",markerID-BV_MARKER_OFFSET);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    new bool:found=BVDB_Rows(r)==1;
    if(found){
        category=BVDB_Int(r,"category");price=BVDB_Int(r,"sale_price");bread=BVDB_Int(r,"bread_price");
        revision=BVDB_Int(r,"revision");buyer=BVDB_Int(r,"buyer");
    }
    BVDB_Free(r);return found;
}

stock bool:BVBusiness_SetListing(playerid,markerID,category,price,bread,const input[]) {
    new data[BV_MARKER_ROW],reason[101],detail[165],query[620];
    if(!BVBusiness_Player(playerid) || !BVStaff_Level(playerid,6) ||
       category<BV_BUSINESS_GENERAL || category>BV_BUSINESS_CLOTHES || price<0 || price>BV_BUSINESS_MAX_PRICE ||
       bread<0 || bread>BV_BUSINESS_MAX_BREAD || (bread && category!=BV_BUSINESS_247) ||
       !BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 || !BV_Begin())return false;
    if(!BVMarker_FindRow(markerID,data) || data[mkKind]!=2 || data[mkStatus]!=BV_MARKER_PUBLISHED){
        BV_Rollback();return false;
    }
    new account=gA[playerid][aID];
    format(query,sizeof query,"INSERT INTO business_listings(marker_seq,category,sale_price,bread_price,revision,changed_by,changed_at) VALUES(%d,%d,%d,%d,1,%d,%d) ON CONFLICT(marker_seq) DO UPDATE SET category=excluded.category,sale_price=excluded.sale_price,bread_price=excluded.bread_price,revision=revision+1,changed_by=excluded.changed_by,changed_at=excluded.changed_at WHERE revision<2000000000",
        markerID-BV_MARKER_OFFSET,category,price,bread,account,gettime());
    format(detail,sizeof detail,"marker:%d category:%d price:%d bread:%d reason:%s",markerID,category,price,bread,reason);
    if(!BVBusiness_Changed(query) || !BV_Audit(account,"business_listing_set",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    return true;
}

// A category is not inferred from the marker name. Unconfigured markers and archives
// never enable commerce. Call this again inside a dependent service's confirmation.
stock BVBusiness_IsServiceNear(playerid,category) {
    if(category<BV_BUSINESS_GENERAL || category>BV_BUSINESS_CLOTHES || !BVBusiness_Player(playerid))return 0;
    for(new i=0;i<gMarkerPublishedCount;i++){
        if(gMarkerPublished[i][mkKind]!=2 || !BVBusiness_At(playerid,gMarkerPublished[i]))continue;
        new data[BV_MARKER_ROW],actual,price,bread,revision,buyer;
        if(BVBusiness_Listing(gMarkerPublished[i][mkID],data,actual,price,bread,revision,buyer) && actual==category &&
           BVBusiness_At(playerid,data))return 1;
    }
    return 0;
}

stock BVBusiness_Title(category,dest[],size) {
    switch(category){
        case BV_BUSINESS_247:format(dest,size,"24/7");
        case BV_BUSINESS_FUEL:format(dest,size,"АЗС");
        case BV_BUSINESS_CLOTHES:format(dest,size,"Магазин одежды");
        default:format(dest,size,"Бизнес");
    }
}
stock BVBusiness_NewDialog(playerid,BV_BIZ_ACTION:action,markerID=0,price=0,revision=0) {
    gBizSerial[playerid]=(gBizSerial[playerid]+1)%BV_BUSINESS_DIALOG_COUNT;
    gBizIntent[playerid][biDialog]=BV_BUSINESS_DIALOG_BASE+gBizSerial[playerid];
    gBizIntent[playerid][biAction]=action;gBizIntent[playerid][biAccount]=gA[playerid][aID];
    gBizIntent[playerid][biSession]=gA[playerid][aSession];gBizIntent[playerid][biEpoch]=gAuthEpoch[playerid];
    gBizIntent[playerid][biUntil]=gettime()+60;gBizIntent[playerid][biMarker]=markerID;
    gBizIntent[playerid][biPrice]=price;gBizIntent[playerid][biRevision]=revision;
    return gBizIntent[playerid][biDialog];
}
stock bool:BVBusiness_Bound(playerid) {
    return BVBusiness_Player(playerid) && gBizIntent[playerid][biAccount]==gA[playerid][aID] &&
        gBizIntent[playerid][biSession]==gA[playerid][aSession] && gBizIntent[playerid][biEpoch]==gAuthEpoch[playerid] &&
        gettime()<gBizIntent[playerid][biUntil];
}

stock BVBusiness_Browse(playerid,bool:mine=false) {
    BVBusiness_Reset(playerid);
    new query[440],body[2000],line[100],hex[57],name[29];
    if(mine)format(query,sizeof query,"SELECT m.seq,m.name_hex,m.status,COALESCE(f.balance,0) AS price FROM business_ownership o JOIN map_marker_rows m ON m.seq=o.marker_seq LEFT JOIN business_finance f ON f.marker_seq=o.marker_seq WHERE o.buyer=%d ORDER BY m.seq LIMIT %d",gA[playerid][aID],BV_MARKER_PUBLISHED_CAP);
    else format(query,sizeof query,"SELECT m.seq,m.name_hex,m.status,l.sale_price AS price FROM business_listings l JOIN map_marker_rows m ON m.seq=l.marker_seq LEFT JOIN business_ownership o ON o.marker_seq=l.marker_seq WHERE m.kind=2 AND m.status=2 AND l.sale_price>0 AND o.buyer IS NULL ORDER BY m.seq LIMIT %d",BV_MARKER_PUBLISHED_CAP);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Бизнесы временно недоступны.");return;}
    new count=BVDB_Rows(r),shown;
    if(mine)format(body,sizeof body,"Бизнес\tВ кассе\tСтатус\n");
    for(new i=0;i<count && shown<BV_MARKER_PUBLISHED_CAP;i++){
        BVDB_String(r,"name_hex",hex,sizeof hex);
        if(BV_Unhex(hex,name,sizeof name) && name[0]){
            new id=BVDB_Int(r,"seq")+BV_MARKER_OFFSET,price=BVDB_Int(r,"price");
            gBizRows[playerid][shown]=id;
            if(mine)format(line,sizeof line,"#%d · %s\t%d руб.\t%s\n",id,name,price,
                BVDB_Int(r,"status")==BV_MARKER_PUBLISHED ? "На карте":"Архив");
            else format(line,sizeof line,"#%d · %s · %d руб.\n",id,name,price);
            if(strlen(body)+strlen(line)>=sizeof body)break;
            shown++;strcat(body,line,sizeof body);
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);
    if(!shown){SendClientMessage(playerid,COLOR_INFO,mine ? "У вас ещё нет купленных бизнесов." : "Свободных бизнесов с заданной ценой пока нет.");return;}
    gBizRowCount[playerid]=shown;
    if(mine)ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizOwnedList),DIALOG_STYLE_TABLIST_HEADERS,"Мои бизнесы · /business cash ID",body,"Открыть кассу","Закрыть");
    else {
        ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizOffers),DIALOG_STYLE_LIST,"Госпродажа бизнесов",body,"Выбрать","Закрыть");
    }
}

stock bool:BVBusiness_CashCap(playerid,balance,&cap) {
    cap=0;
    new query[125],cash;
    format(query,sizeof query,"SELECT cash AS value FROM accounts WHERE id=%d",gA[playerid][aID]);
    if(balance<0 || !BV_Int(query,cash) || cash<0 || cash>BV_MONEY_LIMIT)return false;
    cap=min(balance,BV_MONEY_LIMIT-cash);return true;
}
stock bool:BVBusiness_MineOne(playerid,markerID) {
    BVBusiness_Reset(playerid);
    new detail[BV_MARKER_ROW],query[250],body[680],line[215],paid;
    if(!BVBusiness_Player(playerid) || !BVMarker_FindRow(markerID,detail) || detail[mkKind]!=BV_MARKER_BUSINESS)return false;
    format(query,sizeof query,"SELECT price_paid FROM business_ownership WHERE marker_seq=%d AND buyer=%d",markerID-BV_MARKER_OFFSET,gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    new bool:found=BVDB_Rows(r)==1;
    if(found)paid=BVDB_Int(r,"price_paid");
    BVDB_Free(r);if(!found)return false;
    format(body,sizeof body,"%s · #%d\nСтоимость покупки: %d руб.\n%s",detail[mkName],markerID,paid,
        detail[mkStatus]==BV_MARKER_PUBLISHED ? "Точка на карте.":"Метка в архиве. Касса остаётся доступной.");
    new balance,lifetime,cap;
    if(!BVBusiness_FinanceRead(markerID,gA[playerid][aID],balance,lifetime) || !BVBusiness_CashCap(playerid,balance,cap)){
        strcat(body,"\n\nКасса временно недоступна.",sizeof body);
    }else{
        format(line,sizeof line,"\n\nВ кассе: %d руб.\nВсего начислено: %d%s руб.\nСейчас можно снять: %d руб.",balance,
            lifetime,lifetime==BV_MONEY_LIMIT ? "+":"",cap);
        strcat(body,line,sizeof body);
        format(line,sizeof line,"\nИстория: /business sales %d",markerID);strcat(body,line,sizeof body);
        if(cap){
            format(line,sizeof line,"\nДругая сумма: /business cash %d СУММА",markerID);strcat(body,line,sizeof body);
            ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizCashDesk,markerID,cap),DIALOG_STYLE_MSGBOX,
                "Касса бизнеса",body,"Снять","Закрыть");
            return true;
        }
        if(balance)strcat(body,"\nНет места в кошельке. Освободите его перед выводом.",sizeof body);
    }
    ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizOwned),DIALOG_STYLE_MSGBOX,"Касса бизнеса",body,"Закрыть","");
    return true;
}
stock bool:BVBusiness_RequestCash(playerid,markerID,amount) {
    BVBusiness_Reset(playerid);
    new balance,lifetime,cap,body[240];
    if(!BVBusiness_Player(playerid) || amount<1 ||
       !BVBusiness_FinanceRead(markerID,gA[playerid][aID],balance,lifetime) ||
       !BVBusiness_CashCap(playerid,balance,cap) || amount>cap)return false;
    format(body,sizeof body,"Бизнес #%d\nСнять из кассы: %d руб.\nДеньги поступят в наличные вашего персонажа.\nПосле подтверждения сумма не изменится.",markerID,amount);
    ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizCashConfirm,markerID,amount),DIALOG_STYLE_MSGBOX,
        "Подтверждение вывода",body,"Снять","Отмена");
    return true;
}

stock bool:BVBusiness_Quote(playerid,markerID,bool:retail=false) {
    BVBusiness_Reset(playerid);
    new data[BV_MARKER_ROW],category,price,bread,revision,buyer,body[330];
    if(!BVBusiness_Player(playerid) || !BVBusiness_Listing(markerID,data,category,price,bread,revision,buyer))return false;
    if(retail ? (category!=BV_BUSINESS_247 || !bread) : (!price || buyer))return false;
    if(!BVBusiness_At(playerid,data)){
        format(body,sizeof body,"Подойдите к входу пешком на 12 м. Маршрут: /gps %d",markerID);
        SendClientMessage(playerid,COLOR_INFO,body);return true;
    }
    if(retail){
        format(body,sizeof body,"%s · GPS %d\nТовар: хлеб, 1 шт.\nСтоимость: %d руб. наличными.\nХлеб попадёт в инвентарь.",data[mkName],markerID,bread);
        ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizBread,markerID,bread,revision),DIALOG_STYLE_MSGBOX,
            "24/7 · покупка",body,"Купить","Отмена");
    }else{
        format(body,sizeof body,"%s · GPS %d\nПокупка у государства: %d руб. наличными.\nКасса и продажи: /business mine. Перепродажа не подключена.",data[mkName],markerID,price);
        ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizBuy,markerID,price,revision),DIALOG_STYLE_MSGBOX,
            "Купить бизнес",body,"Купить","Отмена");
    }
    return true;
}

stock bool:BVBusiness_Apply(playerid,bool:retail) {
    if(gBizIntent[playerid][biAction]!=(retail ? bizBread:bizBuy) || !BVBusiness_Bound(playerid))return false;
    new markerID=gBizIntent[playerid][biMarker],wanted=gBizIntent[playerid][biPrice],version=gBizIntent[playerid][biRevision],
        account=gBizIntent[playerid][biAccount],session=gBizIntent[playerid][biSession],epoch=gBizIntent[playerid][biEpoch];
    BVBusiness_Reset(playerid);
    new data[BV_MARKER_ROW],category,price,bread,revision,buyer,receipt,query[380],key[56],detail[85];
    if(!BV_Begin())return false;
    if(!BVBusiness_Listing(markerID,data,category,price,bread,revision,buyer) || revision!=version ||
       gA[playerid][aID]!=account || gA[playerid][aSession]!=session || gAuthEpoch[playerid]!=epoch || !BVBusiness_At(playerid,data) ||
       (retail ? (category!=BV_BUSINESS_247 || !bread || bread!=wanted) : (!price || price!=wanted || buyer))){
        BV_Rollback();return false;
    }
    new seq=markerID-BV_MARKER_OFFSET;
    if(retail){
        new qty=BVStage_Qty(account,BV_ITEM_BREAD),slots=BVStage_CountItems(account);
        if(qty<0 || qty>=100 || slots<0 || (qty==0 && slots>=BV_INVENTORY_SLOTS)){BV_Rollback();return false;}
        format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1) ON CONFLICT(account_id,item_id) DO UPDATE SET qty=qty+1 WHERE qty<100",account,BV_ITEM_BREAD);
        if(!BVBusiness_Changed(query)){BV_Rollback();return false;}
        format(query,sizeof query,"INSERT INTO business_retail_receipts(marker_seq,buyer,item_id,amount,purchased_at) VALUES(%d,%d,%d,%d,%d)",
            seq,account,BV_ITEM_BREAD,wanted,gettime());
        if(!BVBusiness_Changed(query) || !BV_Int("SELECT last_insert_rowid() AS value",receipt) || receipt<=0){BV_Rollback();return false;}
        format(key,sizeof key,"business:bread:%d",receipt);
    }else{
        format(query,sizeof query,"INSERT INTO business_ownership(marker_seq,buyer,price_paid,purchased_at) VALUES(%d,%d,%d,%d)",
            seq,account,wanted,gettime());
        if(!BVBusiness_Changed(query)){BV_Rollback();return false;}
        format(key,sizeof key,"business:buy:%d",seq);
    }
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",wanted,account,wanted);
    format(detail,sizeof detail,"marker:%d amount:%d receipt:%d",markerID,wanted,receipt);
    if(!BVBusiness_Changed(query) || !BVBank_InTxLedger(account,-wanted,key,retail ? "business_bread":"business_buy",true) ||
       (retail && !BVBusiness_FinanceCredit(markerID,account,wanted,1,receipt)) ||
       !BV_Audit(account,retail ? "business_bread_bought":"business_bought",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    BV5_SyncCash(account);return true;
}

stock bool:BVBusiness_Service(playerid,markerID) {
    BVBusiness_Reset(playerid);
    new data[BV_MARKER_ROW],category,price,bread,revision,buyer,title[100],label[30],body[320];
    if(!BVBusiness_Player(playerid) || !BVBusiness_Listing(markerID,data,category,price,bread,revision,buyer))return false;
    if(!BVBusiness_At(playerid,data)){
        format(body,sizeof body,"Подойдите ко входу пешком на 12 м. Маршрут: /gps %d",markerID);
        SendClientMessage(playerid,COLOR_INFO,body);return true;
    }
    BVBusiness_Title(category,label,sizeof label);format(title,sizeof title,"%s · %s",label,data[mkName]);
    if(category==BV_BUSINESS_247){
        if(bread)format(body,sizeof body,"Хлеб · %d руб.\nSIM-карта и телефон",bread);
        else format(body,sizeof body,"Хлеб временно недоступен\nSIM-карта и телефон");
        ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizShop,markerID,bread,revision),DIALOG_STYLE_LIST,
            title,body,"Выбрать","Закрыть");
    }else{
        switch(category){
            case BV_BUSINESS_FUEL:format(body,sizeof body,"Чтобы заправиться, остановите свой автомобиль рядом и введите /fuel ID_АЗС [единицы]. Продажа доступна после настройки цены.");
            case BV_BUSINESS_CLOTHES:return BVClothes_Shop(playerid,markerID)!=0;
            default:format(body,sizeof body,"Точка бизнеса открыта на карте. Услуги пока не подключены.");
        }
        ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizOwned),DIALOG_STYLE_MSGBOX,title,body,"Закрыть","");
    }
    return true;
}

// Public services include owned and unlisted businesses; title is not disclosed.
stock BVBusiness_Category(const value[]) {
    if(!strcmp(value,"247",true))return BV_BUSINESS_247;
    if(!strcmp(value,"fuel",true))return BV_BUSINESS_FUEL;
    if(!strcmp(value,"clothes",true))return BV_BUSINESS_CLOTHES;
    if(!strcmp(value,"general",true))return BV_BUSINESS_GENERAL;
    return -1;
}
stock BVBusiness_Categories(playerid) {
    BVBusiness_Reset(playerid);
    ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizCategories),DIALOG_STYLE_LIST,
        "Городские услуги","24/7\nАЗС\nМагазины одежды\nПрочие бизнесы","Выбрать","Закрыть");
}
stock BVBusiness_SaleText(playerid,price,buyer,dest[],size) {
    if(buyer && buyer==gA[playerid][aID])format(dest,size,"Ваш бизнес");
    else if(buyer)format(dest,size,"Продан");
    else if(price>0)format(dest,size,"%d руб.",price);
    else format(dest,size,"Не продаётся");
}
stock BVBusiness_Directory(playerid,category) {
    BVBusiness_Reset(playerid);
    new query[405],body[2048],line[87],title[40],sale[32],shown;
    format(query,sizeof query,"SELECT m.seq,m.kind,m.status,m.name_hex,m.x,m.y,m.z,l.sale_price,COALESCE(o.buyer,0) AS buyer FROM business_listings l JOIN map_marker_rows m ON m.seq=l.marker_seq LEFT JOIN business_ownership o ON o.marker_seq=l.marker_seq WHERE m.kind=2 AND m.status=2 AND l.category=%d ORDER BY m.seq LIMIT %d",category,BV_MARKER_PUBLISHED_CAP);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Справочник временно недоступен.");return;}
    format(body,sizeof body,"Место\tБизнес\n");
    new count=BVDB_Rows(r),data[BV_MARKER_ROW];
    for(new row=0;row<count && shown<BV_MARKER_PUBLISHED_CAP;row++){
        if(BVMarker_ReadRow(r,data)){
            BVBusiness_SaleText(playerid,BVDB_Int(r,"sale_price"),BVDB_Int(r,"buyer"),sale,sizeof sale);
            format(line,sizeof line,"#%d · %s\t%s\n",data[mkID],data[mkName],sale);
            if(strlen(body)+strlen(line)>=sizeof body)break;
            gBizRows[playerid][shown++]=data[mkID];strcat(body,line,sizeof body);
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);BVBusiness_Title(category,title,sizeof title);
    if(!shown){
        ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizOwned),DIALOG_STYLE_MSGBOX,title,
            "В этой категории пока нет настроенных точек. /business services — все категории.","Закрыть","");
        return;
    }
    gBizRowCount[playerid]=shown;
    ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizDirectory,0,0,category),DIALOG_STYLE_TABLIST_HEADERS,
        title,body,"Открыть","Закрыть");
}
stock bool:BVBusiness_Place(playerid,markerID,expectedCategory) {
    BVBusiness_Reset(playerid);
    new data[BV_MARKER_ROW],category,price,bread,revision,buyer,body[270],title[90],sale[32];
    if(!BVBusiness_Listing(markerID,data,category,price,bread,revision,buyer) || category!=expectedCategory)return false;
    BVBusiness_SaleText(playerid,price,buyer,sale,sizeof sale);
    format(title,sizeof title,"#%d · %s (%s)",markerID,data[mkName],sale);
    if(category==BV_BUSINESS_FUEL){
        new rate=BVFuel_DirectoryRate(markerID);
        if(rate>0)
            format(body,sizeof body,"Поставить GPS-метку\nЗаправить личное авто · %d руб./ед.",rate);
        else format(body,sizeof body,"Поставить GPS-метку\nЗаправка пока недоступна");
    }else format(body,sizeof body,"Поставить GPS-метку\nОткрыть услуги на месте");
    if(!buyer && price>0)strcat(body,"\nКупить бизнес",sizeof body);
    strcat(body,"\nНазад к списку",sizeof body);
    ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizPlace,markerID,!buyer && price>0,category),DIALOG_STYLE_LIST,
        title,body,"Выбрать","Закрыть");
    return true;
}
stock BVBusiness_PlaceReply(playerid,listitem) {
    new markerID=gBizIntent[playerid][biMarker],expectedCategory=gBizIntent[playerid][biRevision],shownBuy=gBizIntent[playerid][biPrice];
    BVBusiness_Reset(playerid);
    if(listitem==(shownBuy ? 3:2)){BVBusiness_Directory(playerid,expectedCategory);return;}
    new data[BV_MARKER_ROW],category,price,bread,revision,buyer;
    if(!BVBusiness_Listing(markerID,data,category,price,bread,revision,buyer) || category!=expectedCategory){
        SendClientMessage(playerid,COLOR_INFO,"Точка изменилась или снята с карты. Откройте справочник заново.");return;
    }
    switch(listitem){
        case 0:BV2_GPS(playerid,markerID);
        case 1:{
            if(category==BV_BUSINESS_FUEL){new command[40];format(command,sizeof command,"/fuel %d",markerID);BVFuel_Command(playerid,command);}
            else BVBusiness_Service(playerid,markerID);
        }
        case 2:if(shownBuy && !BVBusiness_Quote(playerid,markerID))SendClientMessage(playerid,COLOR_INFO,"Бизнес больше не выставлен на продажу.");
    }
}

enum BV_BIZ_FUEL_ROW {bfsID,bfsName[29],bfsRate,Float:bfsDist}
stock BVBusiness_FuelStations(playerid,bool:direct=false) {
    BVBusiness_Reset(playerid);
    if(!BVBusiness_Player(playerid))return;
    new query[385];format(query,sizeof query,
        "SELECT m.seq,m.kind,m.status,m.name_hex,m.x,m.y,m.z,f.unit_price FROM fuel_prices f JOIN business_listings l ON l.marker_seq=f.marker_seq JOIN map_marker_rows m ON m.seq=l.marker_seq WHERE m.kind=2 AND m.status=2 AND l.category=%d AND f.unit_price>0 ORDER BY m.seq LIMIT %d",
        BV_BUSINESS_FUEL,BV_MARKER_PUBLISHED_CAP);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Список АЗС временно недоступен.");return;}
    new Float:x,Float:y,Float:z,age=gettime()-gLastPacket[playerid];
    new bool:nearby=gSpawned[playerid] && age>=0 && age<=3 && GetPlayerInterior(playerid)==0 &&
        GetPlayerVirtualWorld(playerid)==0 && GetPlayerPos(playerid,x,y,z) && BVMarker_ValidPosition(x,y,z);
    if(direct && !nearby){
        BVDB_Free(r);
        SendClientMessage(playerid,COLOR_INFO,"Для ближайшей АЗС нужна свежая позиция на улице. Список: /fuel stations.");
        return;
    }
    new stations[BV_MARKER_PUBLISHED_CAP][BV_BIZ_FUEL_ROW],count=BVDB_Rows(r),shown,data[BV_MARKER_ROW];
    for(new row=0;row<count && shown<BV_MARKER_PUBLISHED_CAP;row++){
        if(BVMarker_ReadRow(r,data)){
            new Float:distance=0.0;
            if(nearby){
                new Float:dx=x-data[mkX],Float:dy=y-data[mkY],Float:dz=z-data[mkZ];
                distance=dx*dx+dy*dy+dz*dz;
            }
            new at=shown;
            // Stable on ties, since rows arrive in marker ID order.
            while(at>0 && stations[at-1][bfsDist]>distance){
                stations[at][bfsID]=stations[at-1][bfsID];stations[at][bfsRate]=stations[at-1][bfsRate];
                stations[at][bfsDist]=stations[at-1][bfsDist];
                format(stations[at][bfsName],29,"%s",stations[at-1][bfsName]);at--;
            }
            stations[at][bfsID]=data[mkID];stations[at][bfsRate]=BVDB_Int(r,"unit_price");
            stations[at][bfsDist]=distance;format(stations[at][bfsName],29,"%s",data[mkName]);shown++;
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);
    if(!shown){
        ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizOwned),DIALOG_STYLE_MSGBOX,"Действующие АЗС",
            "Пока нет опубликованных АЗС с действующей ценой.","Закрыть","");
        return;
    }
    if(direct){
        new chosen=stations[0][bfsID],notice[135];
        if(!BVFuel_DirectoryRate(chosen)){SendClientMessage(playerid,COLOR_INFO,"Ближайшая АЗС закрылась. Повторите /fuel nearest.");return;}
        BV2_GPS(playerid,chosen);
        if(gGPSNext[playerid]==chosen){
            format(notice,sizeof notice,"Ближайшая АЗС: %s · %d м по прямой. GPS поставлен.",stations[0][bfsName],floatround(floatsqroot(stations[0][bfsDist])));
            SendClientMessage(playerid,COLOR_INFO,notice);
        }
        return;
    }
    new body[1900],line[80],distanceText[18];format(body,sizeof body,"АЗС\tруб./ед.\tПо прямой\n");
    for(new i=0;i<shown;i++){
        if(nearby)format(distanceText,sizeof distanceText,"%d м",floatround(floatsqroot(stations[i][bfsDist])));
        else format(distanceText,sizeof distanceText,"—");
        format(line,sizeof line,"#%d · %s\t%d\t%s\n",stations[i][bfsID],stations[i][bfsName],stations[i][bfsRate],distanceText);
        gBizRows[playerid][i]=stations[i][bfsID];strcat(body,line,sizeof body);
    }
    gBizRowCount[playerid]=shown;
    ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizFuelStations),DIALOG_STYLE_TABLIST_HEADERS,
        "Действующие АЗС",body,"Поставить GPS","Закрыть");
}

stock BVBusiness_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<BV_BUSINESS_DIALOG_BASE || dialogid>=BV_BUSINESS_DIALOG_BASE+BV_BUSINESS_DIALOG_COUNT)return 0;
    if(dialogid!=gBizIntent[playerid][biDialog] || !BVBusiness_Bound(playerid))return 1;
    if(!response){BVBusiness_Reset(playerid);return 1;}
    gBizIntent[playerid][biDialog]=0;
    switch(gBizIntent[playerid][biAction]){
        case bizOwnedList:{
            if(listitem>=0 && listitem<gBizRowCount[playerid]){
                new selected=gBizRows[playerid][listitem];
                if(!BVBusiness_MineOne(playerid,selected))SendClientMessage(playerid,COLOR_INFO,"Касса недоступна или бизнес не ваш.");
            }else BVBusiness_Reset(playerid);
        }
        case bizCashDesk:{
            new markerID=gBizIntent[playerid][biMarker],amount=gBizIntent[playerid][biPrice];
            if(!BVBusiness_RequestCash(playerid,markerID,amount))
                SendClientMessage(playerid,COLOR_INFO,"Касса или лимит наличных изменились. Откройте кассу заново.");
        }
        case bizCashConfirm:{
            new markerID=gBizIntent[playerid][biMarker],amount=gBizIntent[playerid][biPrice];
            BVBusiness_Reset(playerid);
            SendClientMessage(playerid,COLOR_INFO,
                BVBusiness_FinanceWithdraw(playerid,markerID,amount) ? "Деньги из кассы зачислены в наличные." :
                "Вывод не выполнен. Проверьте кассу, право собственности и лимит наличных.");
        }
        case bizFuelStations:{
            new markerID=0;
            if(listitem>=0 && listitem<gBizRowCount[playerid])markerID=gBizRows[playerid][listitem];
            BVBusiness_Reset(playerid);
            if(!markerID)return 1;
            if(!BVFuel_DirectoryRate(markerID)){
                SendClientMessage(playerid,COLOR_INFO,"АЗС больше не активна. Обновите список: /fuel stations.");return 1;
            }
            if(GetPlayerInterior(playerid)!=0 || GetPlayerVirtualWorld(playerid)!=0){
                SendClientMessage(playerid,COLOR_INFO,"Выйдите на улицу, затем выберите АЗС заново.");return 1;
            }
            BV2_GPS(playerid,markerID);
            if(gGPSNext[playerid]==markerID){
                new tip[125];format(tip,sizeof tip,"У АЗС остановите личную машину и введите /fuel %d [ед.].",markerID);
                SendClientMessage(playerid,COLOR_INFO,tip);
            }
        }
        case bizCategories:{
            switch(listitem){
                case 0:BVBusiness_Directory(playerid,BV_BUSINESS_247);
                case 1:BVBusiness_Directory(playerid,BV_BUSINESS_FUEL);
                case 2:BVBusiness_Directory(playerid,BV_BUSINESS_CLOTHES);
                case 3:BVBusiness_Directory(playerid,BV_BUSINESS_GENERAL);
                default:BVBusiness_Reset(playerid);
            }
        }
        case bizDirectory:{
            if(listitem<0 || listitem>=gBizRowCount[playerid])BVBusiness_Reset(playerid);
            else if(!BVBusiness_Place(playerid,gBizRows[playerid][listitem],gBizIntent[playerid][biRevision]))
                SendClientMessage(playerid,COLOR_INFO,"Точка изменилась или снята с карты.");
        }
        case bizPlace:BVBusiness_PlaceReply(playerid,listitem);

        case bizOffers:{
            if(listitem<0 || listitem>=gBizRowCount[playerid] || !BVBusiness_Quote(playerid,gBizRows[playerid][listitem]))
                SendClientMessage(playerid,COLOR_INFO,"Предложение недоступно. /business обновляет список.");
        }
        case bizBuy,bizBread:{
            new bool:retail=gBizIntent[playerid][biAction]==bizBread;
            SendClientMessage(playerid,COLOR_INFO,BVBusiness_Apply(playerid,retail) ?
                (retail ? "Хлеб добавлен в /inv.":"Бизнес куплен. /business mine") :
                "Покупка не прошла. Проверьте цену, расстояние, остаток денег и инвентарь. Ничего не списано.");
        }
        case bizShop:{
            new markerID=gBizIntent[playerid][biMarker];
            if(listitem==0){
                if(!BVBusiness_Quote(playerid,markerID,true))SendClientMessage(playerid,COLOR_INFO,"Товар больше не доступен.");
            }else if(listitem==1){
                new revision=gBizIntent[playerid][biRevision];
                BVBusiness_Reset(playerid);BVPhone_OpenShop(playerid,markerID,revision);
            }else BVBusiness_Reset(playerid);
        }
        default:BVBusiness_Reset(playerid);
    }
    return 1;
}

stock BVBusiness_Command(playerid,const cmd[]) {
    new cursor,head[24],action[15],idText[13],kindText[12],priceText[13],breadText[13],id,category=-1,price,bread;
    if(!BV2_Word(cmd,cursor,head,sizeof head) || strcmp(head,"/business",true))return 0;
    if(!BVBusiness_Player(playerid))return 1;
    BVBusiness_Reset(playerid);
    if(!cmd[cursor]){BVBusiness_Browse(playerid);return 1;}
    if(!BV2_Word(cmd,cursor,action,sizeof action))return 1;
    if(!strcmp(action,"services",true)){
        if(!cmd[cursor])BVBusiness_Categories(playerid);
        else if(BV2_Word(cmd,cursor,kindText,sizeof kindText) && !cmd[cursor] && (category=BVBusiness_Category(kindText))>=0)
            BVBusiness_Directory(playerid,category);
        else SendClientMessage(playerid,COLOR_INFO,"/business services [247|fuel|clothes|general]");
        return 1;
    }

    if(!strcmp(action,"mine",true) && !cmd[cursor]){BVBusiness_Browse(playerid,true);return 1;}
    if(BV2_Word(cmd,cursor,idText,sizeof idText) && BV2_Number(idText,id) && id>=BV_MARKER_FIRST && id<=BV_MARKER_LAST){
        if(!strcmp(action,"sales",true) && !cmd[cursor]){
            if(!BVBusiness_FinanceHistory(playerid,id))SendClientMessage(playerid,COLOR_INFO,"История недоступна или бизнес не ваш.");
            return 1;
        }
        if(!strcmp(action,"cash",true)){
            if(!cmd[cursor]){
                if(!BVBusiness_MineOne(playerid,id))SendClientMessage(playerid,COLOR_INFO,"Касса недоступна или бизнес не ваш.");
            }else{
                if(!BV2_Word(cmd,cursor,priceText,sizeof priceText) || !BV2_Number(priceText,price) || cmd[cursor] ||
                   !BVBusiness_RequestCash(playerid,id,price))
                    SendClientMessage(playerid,COLOR_INFO,"/business cash ID СУММА. Проверьте владельца, кассу и лимит наличных.");
            }
            return 1;
        }
        if(!strcmp(action,"buy",true) && !cmd[cursor]){
            if(!BVBusiness_Quote(playerid,id))SendClientMessage(playerid,COLOR_INFO,"Бизнес не выставлен на продажу.");
            return 1;
        }
        if(!strcmp(action,"at",true) && !cmd[cursor]){
            if(!BVBusiness_Service(playerid,id))SendClientMessage(playerid,COLOR_INFO,"Точка не настроена или снята с карты.");
            return 1;
        }
        if(!strcmp(action,"mine",true) && !cmd[cursor]){
            if(!BVBusiness_MineOne(playerid,id))SendClientMessage(playerid,COLOR_INFO,"Бизнес не принадлежит вам.");
            return 1;
        }
        if(!strcmp(action,"set",true) && BV2_Word(cmd,cursor,kindText,sizeof kindText) &&
           BV2_Word(cmd,cursor,priceText,sizeof priceText) && BV2_Number(priceText,price) &&
           BV2_Word(cmd,cursor,breadText,sizeof breadText) && BV2_Number(breadText,bread)){
            if(!strcmp(kindText,"general",true))category=BV_BUSINESS_GENERAL;
            else if(!strcmp(kindText,"247",true))category=BV_BUSINESS_247;
            else if(!strcmp(kindText,"fuel",true))category=BV_BUSINESS_FUEL;
            else if(!strcmp(kindText,"clothes",true))category=BV_BUSINESS_CLOTHES;
            SendClientMessage(playerid,COLOR_INFO,BVBusiness_SetListing(playerid,id,category,price,bread,cmd[cursor]) ?
                "Настройки точки обновлены. Право прежнего владельца не менялось." :
                "Настройки не изменились. Нужны /alogin, уровень 6, опубликованный бизнес, допустимые цены и причина.");
            return 1;
        }
    }
    SendClientMessage(playerid,COLOR_INFO,"/business | /business services | /business buy ID | /business at ID | /business mine [ID] | /business cash ID [сумма]");
    if(BVStaff_Level(playerid,6))SendClientMessage(playerid,COLOR_INFO,
        "/business set ID general|247|fuel|clothes ЦЕНА ЦЕНА_ХЛЕБА причина (0 отключает продажу; хлеб только для 247)");
    return 1;
}
