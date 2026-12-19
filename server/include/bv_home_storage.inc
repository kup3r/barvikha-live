// Personal renter's bread cupboard. A lease is never a shared container.
// All moves re-read both balances, access and capacity inside BEGIN IMMEDIATE.
#define BV_HOME_DIALOG_BASE (14000)
#define BV_HOME_DIALOG_COUNT (500)
#define BV_HOME_LIMIT (100)
#define BV_HOME_DESK (4)

enum BV_HOME_INTENT {hsDialog,hsAccount,hsSession,hsEpoch,hsUntil,hsLease,hsMarker,bool:hsDesk}
new gHomeIntent[MAX_PLAYERS][BV_HOME_INTENT],gHomeSerial[MAX_PLAYERS];

public bool:BVHome_Migrate() {
    return BV_SQL("CREATE UNIQUE INDEX IF NOT EXISTS housing_owner_lease ON housing_rentals(id,account_id)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS housing_cupboards(rental_id INTEGER PRIMARY KEY,account_id INTEGER NOT NULL,bread INTEGER NOT NULL CHECK(bread BETWEEN 1 AND 100),FOREIGN KEY(rental_id,account_id) REFERENCES housing_rentals(id,account_id))") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS housing_cupboards_owner ON housing_cupboards(account_id,rental_id)");
}
stock BVHome_Reset(playerid){gHomeIntent[playerid][hsDialog]=0;}
// Distinguish a read failure from a real empty cupboard.
stock BVHome_Bread(account,rental){
    new query[160],qty;
    format(query,sizeof query,"SELECT COALESCE(MAX(bread),0) AS value FROM housing_cupboards WHERE rental_id=%d AND account_id=%d",rental,account);
    return BV_Int(query,qty) ? qty:-1;
}
stock bool:BVHome_Reclaimable(account,now,&lease,&markerID){
    lease=0;markerID=0;
    new query[580];
    format(query,sizeof query,"SELECT r.id,r.marker_seq FROM housing_cupboards c JOIN housing_rentals r ON r.id=c.rental_id AND r.account_id=c.account_id LEFT JOIN map_marker_rows m ON m.seq=r.marker_seq WHERE c.account_id=%d AND (r.status<>1 OR r.expires_at<=%d OR m.seq IS NULL OR m.kind<>1 OR m.status<>2) ORDER BY r.id LIMIT 1",account,now);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)==1){lease=BVDB_Int(r,"id");markerID=BVDB_Int(r,"marker_seq")+BV_MARKER_OFFSET;}
    BVDB_Free(r);return true;
}
stock bool:BVHome_AtDesk(playerid){
    new point[BV_MARKER_ROW];
    return BVPublicSitePosition(BV_HOME_DESK,point[mkX],point[mkY],point[mkZ]) && BVHousing_AtHouse(playerid,point);
}
stock BVHome_Open(playerid,bool:desk,expected=0){
    BVHousing_Reset(playerid);
    if(!BVHousing_Player(playerid))return 0;
    new account=gA[playerid][aID],lease,markerID,paid,ends,data[BV_MARKER_ROW],line[168],title[65],body[245],now=gettime();
    if(desk){
        if(!BVHome_Reclaimable(account,now,lease,markerID))return SendClientMessage(playerid,COLOR_INFO,"Не удалось прочитать оставленные вещи.");
        if(!lease)return SendClientMessage(playerid,COLOR_INFO,"Нет оставленных вещей для выдачи на вокзале.");
        if(!BVHome_AtDesk(playerid))return SendClientMessage(playerid,COLOR_INFO,"Забытые вещи выдают на остановке у вокзала. /gps 4, затем /housing reclaim пешком у метки.");
    }else{
        if(!BVHousing_Current(account,now,lease,markerID,paid,ends))return SendClientMessage(playerid,COLOR_INFO,"Не удалось проверить договор аренды.");
        if(!lease || !BVHousing_RouteDestination(markerID,data))return SendClientMessage(playerid,COLOR_INFO,"Нет доступного дома. Оставленные вещи: /housing reclaim у вокзала (/gps 4).");
        if(!BVHousing_AtHouse(playerid,data)){
            format(line,sizeof line,"Шкаф у входа в арендованный дом. /gps %d, затем /housing storage в пределах 12 м пешком.",markerID);
            return SendClientMessage(playerid,COLOR_INFO,line);
        }
    }
    if(expected && lease!=expected)return SendClientMessage(playerid,COLOR_INFO,"Договор изменился. Откройте шкаф заново.");
    new stored=BVHome_Bread(account,lease),bag=BVStage_Qty(account,BV_ITEM_BREAD);
    if(stored<0 || bag<0)return SendClientMessage(playerid,COLOR_INFO,"Не удалось прочитать вещи.");
    format(title,sizeof title,"%s · договор #%d",desk ? "Бюро находок":"Личный шкаф",lease);
    format(body,sizeof body,"Хлеб: при себе %d · в шкафу %d/%d\n%sЗабрать 1 хлеб",bag,stored,BV_HOME_LIMIT,desk ? "":"Положить 1 хлеб\n");
    gHomeSerial[playerid]=(gHomeSerial[playerid]+1)%BV_HOME_DIALOG_COUNT;
    new dialog=BV_HOME_DIALOG_BASE+gHomeSerial[playerid];
    gHomeIntent[playerid][hsDialog]=dialog;gHomeIntent[playerid][hsAccount]=account;gHomeIntent[playerid][hsSession]=gA[playerid][aSession];
    gHomeIntent[playerid][hsEpoch]=gAuthEpoch[playerid];gHomeIntent[playerid][hsUntil]=now+60;
    gHomeIntent[playerid][hsLease]=lease;gHomeIntent[playerid][hsMarker]=markerID;gHomeIntent[playerid][hsDesk]=desk;
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_TABLIST_HEADERS,title,body,"Переместить","Закрыть");return 1;
}
stock bool:BVHome_Move(playerid,dialogid,bool:put){
    if(dialogid<BV_HOME_DIALOG_BASE || dialogid!=gHomeIntent[playerid][hsDialog])return false;
    BVHome_Reset(playerid);
    new account=gHomeIntent[playerid][hsAccount],lease=gHomeIntent[playerid][hsLease],marker=gHomeIntent[playerid][hsMarker],
        bool:desk=gHomeIntent[playerid][hsDesk],now=gettime();
    if(!BVHousing_Player(playerid) || account!=gA[playerid][aID] || gA[playerid][aSession]!=gHomeIntent[playerid][hsSession] ||
       gAuthEpoch[playerid]!=gHomeIntent[playerid][hsEpoch] || now>=gHomeIntent[playerid][hsUntil] || (desk && put) || !BV_Begin())return false;
    new live,site,paid,ends,data[BV_MARKER_ROW];
    if(desk){
        if(!BVHome_Reclaimable(account,now,live,site) || live!=lease || site!=marker || !BVHome_AtDesk(playerid)){BV_Rollback();return false;}
    }else if(!BVHousing_Current(account,now,live,site,paid,ends) || live!=lease || site!=marker ||
             !BVHousing_RouteDestination(marker,data) || !BVHousing_AtHouse(playerid,data)){BV_Rollback();return false;}
    new bag=BVStage_Qty(account,BV_ITEM_BREAD),stored=BVHome_Bread(account,lease),slots=BVStage_CountItems(account);
    if(bag<0 || stored<0 || slots<0 || (put && (bag<1 || stored>=BV_HOME_LIMIT)) ||
        (!put && (stored<1 || bag>=100 || (!bag && slots>=BV_INVENTORY_SLOTS)))){BV_Rollback();return false;}
    new query[320],detail[96];
    if(put){
        if(bag==1)format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d AND qty=1",account,BV_ITEM_BREAD);
        else format(query,sizeof query,"UPDATE inventory SET qty=qty-1 WHERE account_id=%d AND item_id=%d AND qty=%d",account,BV_ITEM_BREAD,bag);
        if(!BVHousing_Changed(query)){BV_Rollback();return false;}
        format(query,sizeof query,"INSERT INTO housing_cupboards(rental_id,account_id,bread) VALUES(%d,%d,1) ON CONFLICT(rental_id) DO UPDATE SET bread=bread+1 WHERE account_id=%d AND bread<100",lease,account,account);
    }else{
        if(stored==1)format(query,sizeof query,"DELETE FROM housing_cupboards WHERE rental_id=%d AND account_id=%d AND bread=1",lease,account);
        else format(query,sizeof query,"UPDATE housing_cupboards SET bread=bread-1 WHERE rental_id=%d AND account_id=%d AND bread=%d",lease,account,stored);
        if(!BVHousing_Changed(query)){BV_Rollback();return false;}
        format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1) ON CONFLICT(account_id,item_id) DO UPDATE SET qty=qty+1 WHERE qty<100",account,BV_ITEM_BREAD);
    }
    format(detail,sizeof detail,"lease:%d marker:%d desk:%d",lease,marker,_:desk);
    if(!BVHousing_Changed(query) || !BV_Audit(account,put ? "cupboard_put":"cupboard_take",detail) || !BV_Commit()){BV_Rollback();return false;}
    BV2_InventorySnapshot(playerid,false);return true;
}
stock BVHome_Reply(playerid,dialogid,response,listitem){
    if(dialogid<BV_HOME_DIALOG_BASE || dialogid>=BV_HOME_DIALOG_BASE+BV_HOME_DIALOG_COUNT)return 0;
    if(dialogid!=gHomeIntent[playerid][hsDialog])return 1;
    new bool:desk=gHomeIntent[playerid][hsDesk];
    if(!response || listitem<0 || listitem>(desk ? 0:1)){BVHome_Reset(playerid);return 1;}
    new bool:put=!desk && listitem==0;
    new lease=gHomeIntent[playerid][hsLease];
    if(BVHome_Move(playerid,dialogid,put)){
        SendClientMessage(playerid,COLOR_INFO,put ? "В шкаф положен 1 хлеб.":"Вы забрали 1 хлеб.");
        // A fresh one-shot dialog lets a renter move multiple items without retyping.
        if(!desk || BVHome_Bread(gA[playerid][aID],lease)>0)BVHome_Open(playerid,desk,lease);
    }else SendClientMessage(playerid,COLOR_INFO,"Ничего не перемещено. Проверьте остатки, свободное место и расстояние, затем откройте шкаф заново.");
    return 1;
}
