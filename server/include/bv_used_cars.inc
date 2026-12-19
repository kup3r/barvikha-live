// Local parked-car exchange at the original confirmed dealership, GPS 8.
// Ownership is updated in place. Fuel, original model and purchase receipt never move to another ID.
#define BV_USED_PAGE (8)
#define BV_USED_MAX (200000000)
#define BV_USED_BASE (14500)
enum {ucBrowse=1,ucPost,ucBuy,ucCancel}
enum E_USED_VIEW {uvID,uvKind,uvAccount,uvSession,uvEpoch,uvUntil,uvLot,uvCar,uvPrice,uvSeller,uvRow,uvFuel,uvCount,uvAfter,bool:uvMine,bool:uvMore}
new gUsedView[MAX_PLAYERS][E_USED_VIEW],gUsedIDs[MAX_PLAYERS][BV_USED_PAGE],gUsedSerial[MAX_PLAYERS],gUsedBlockUntil[MAX_PLAYERS][5];
public bool:BVUsed_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS used_car_lots(id INTEGER PRIMARY KEY AUTOINCREMENT,owned_id INTEGER NOT NULL REFERENCES owned_vehicles(id),seller INTEGER NOT NULL REFERENCES accounts(id),price INTEGER NOT NULL CHECK(price BETWEEN 1 AND 200000000),state INTEGER NOT NULL DEFAULT 0 CHECK(state BETWEEN 0 AND 2),buyer INTEGER REFERENCES accounts(id),opened INTEGER NOT NULL,closed INTEGER,CHECK((state=0 AND closed IS NULL AND buyer IS NULL) OR (state=1 AND closed IS NOT NULL AND buyer IS NOT NULL AND buyer<>seller) OR (state=2 AND closed IS NOT NULL AND buyer IS NULL)))") &&
        BV_SQL("CREATE UNIQUE INDEX IF NOT EXISTS used_one_open_car ON used_car_lots(owned_id) WHERE state=0") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS used_open_ids ON used_car_lots(state,id)");
}
stock BVUsed_Reset(p) {gUsedView[p][uvID]=0;}
stock BVUsed_View(p,kind) {
    // Do not recycle a dialog ID while any quote from its previous block can still live.
    new next=(gUsedSerial[p]+1)%500,block=next/100,now=gettime();
    if(next%100==0 && gUsedBlockUntil[p][block]>now)return 0;
    gUsedBlockUntil[p][block]=now+60;gUsedSerial[p]=next;
    gUsedView[p][uvID]=BV_USED_BASE+gUsedSerial[p];gUsedView[p][uvKind]=kind;
    gUsedView[p][uvAccount]=gA[p][aID];gUsedView[p][uvSession]=gA[p][aSession];gUsedView[p][uvEpoch]=gAuthEpoch[p];gUsedView[p][uvUntil]=gettime()+60;
    return gUsedView[p][uvID];
}
stock bool:BVUsed_At(p) {
    new name[29],Float:x,Float:y,Float:z;BVDealer_LegacyShowroom(name,sizeof name,x,y,z);return BVDealer_Near(p,x,y,z);
}
// Check all live bindings by immutable owned ID, even if a stale owner slot is disconnecting.
stock bool:BVUsed_Parked(car) {
    if(car<1)return false;
    for(new p=0;p<MAX_PLAYERS;p++)if(gFuelOwned[p]==car)return false;
    return true;
}
stock bool:BVUsed_Car(car,account,&row,&fuel) {
    if(car<1 || account<1)return false;
    new q[210];format(q,sizeof q,"SELECT catalog_row,source_model,runtime_model FROM owned_vehicles WHERE id=%d AND account_id=%d",car,account);
    new DBResult:r=BVDB_Query(gDatabase,q);if(!r)return false;
    new bool:ok=BVDB_Rows(r)==1;
    if(ok){
        row=BVDB_Int(r,"catalog_row");
        ok=row>=0 && row<sizeof gDealer && BVDealer_Model(gDealer[row][dRuntime]) &&
            gDealer[row][dSource]==BVDB_Int(r,"source_model") && gDealer[row][dRuntime]==BVDB_Int(r,"runtime_model");
    }
    BVDB_Free(r);return ok && BVFuel_Read(account,car,fuel);
}
stock bool:BVUsed_Lot(id,&car,&seller,&price) {
    new q[175];format(q,sizeof q,"SELECT owned_id,seller,price FROM used_car_lots WHERE state=0 AND id=%d",id);
    new DBResult:r=BVDB_Query(gDatabase,q);if(!r)return false;
    new bool:ok=BVDB_Rows(r)==1;
    if(ok){car=BVDB_Int(r,"owned_id");seller=BVDB_Int(r,"seller");price=BVDB_Int(r,"price");}
    BVDB_Free(r);return ok;
}
stock bool:BVUsed_Free(car) {
    new q[155],n;format(q,sizeof q,"SELECT count(*) AS value FROM used_car_lots WHERE state=0 AND owned_id=%d",car);
    return BV_Int(q,n) && n==0;
}
stock bool:BVUsed_Quote(p,kind,target,price=0) {
    BVUsed_Reset(p);
    if(!BVBusiness_Player(p))return false;
    new actor=gA[p][aID],car=target,seller=actor,lot,row=-1,fuel,body[440],title[45],button[23];
    if(kind==ucPost){
        if(price<1 || price>BV_USED_MAX || !BVUsed_At(p) || !BVUsed_Parked(car) || !BVUsed_Free(car) ||
           !BVUsed_Car(car,actor,row,fuel))return false;
        format(title,sizeof title,"Выставить на продажу");format(button,sizeof button,"Выставить");
        format(body,sizeof body,"%s · машина #%d · бак %d/%d\nЦена: %d руб.\nПосле подтверждения машину нельзя вызвать до продажи или снятия лота. Она останется на рынке после выхода.",gDealer[row][dName],car,fuel,BV_FUEL_CAPACITY,price);
    }else{
        lot=target;
        if(!BVUsed_Lot(lot,car,seller,price))return false;
        if(kind==ucCancel){
            if(seller!=actor)return false;
            format(title,sizeof title,"Снять с продажи");format(button,sizeof button,"Снять");
            format(body,sizeof body,"Лот #%d · машина #%d · %d руб.\nСнять объявление и разблокировать вызов машины?",lot,car,price);
        }else if(kind==ucBuy){
            if(actor==seller || !BVUsed_At(p) || !BVUsed_Parked(car) || !BVUsed_Car(car,seller,row,fuel) ||
                !BVDealer_ClientModel(p,gDealer[row][dRuntime]))return false;
            format(title,sizeof title,"Купить с рук");format(button,sizeof button,"Купить");
            format(body,sizeof body,"Лот #%d · %s · машина #%d\nБак: %d/%d\nЦена: %d руб. наличными. Без комиссии.\nПокупка поместит эту машину в ваш гараж.",lot,gDealer[row][dName],car,fuel,BV_FUEL_CAPACITY,price);
        }else return false;
    }
    new id=BVUsed_View(p,kind);if(!id)return false;gUsedView[p][uvLot]=lot;gUsedView[p][uvCar]=car;gUsedView[p][uvPrice]=price;
    gUsedView[p][uvSeller]=seller;gUsedView[p][uvRow]=row;gUsedView[p][uvFuel]=fuel;
    ShowPlayerDialog(p,id,DIALOG_STYLE_MSGBOX,title,body,button,"Назад");return true;
}
stock bool:BVUsed_Execute(p,kind) {
    new actor=gA[p][aID],car=gUsedView[p][uvCar],seller=gUsedView[p][uvSeller],price=gUsedView[p][uvPrice],lot=gUsedView[p][uvLot];
    if(!BVBusiness_Player(p) || price<1 || price>BV_USED_MAX || (kind!=ucCancel && !BVUsed_At(p)) || !BV_Begin())return false;
    new q[420],detail[100],row,fuel,checkCar,checkSeller,checkPrice;
    format(detail,sizeof detail,"car:%d price:%d lot:%d",car,price,lot);
    if(kind==ucPost){
        if(actor!=seller || !BVUsed_Parked(car) || !BVUsed_Car(car,actor,row,fuel) || row!=gUsedView[p][uvRow] ||
           fuel!=gUsedView[p][uvFuel] || !BVUsed_Free(car)){BV_Rollback();return false;}
        format(q,sizeof q,"INSERT INTO used_car_lots(owned_id,seller,price,opened) VALUES(%d,%d,%d,%d)",car,actor,price,gettime());
        if(!BVBusiness_Changed(q) || !BV_Audit(actor,"used_car_post",detail) || !BV_Commit()){BV_Rollback();return false;}
        return true;
    }
    if(!BVUsed_Lot(lot,checkCar,checkSeller,checkPrice) || checkCar!=car || checkSeller!=seller || checkPrice!=price){BV_Rollback();return false;}
    if(kind==ucCancel){
        format(q,sizeof q,"UPDATE used_car_lots SET state=2,closed=%d WHERE id=%d AND state=0 AND seller=%d",gettime(),lot,actor);
        if(actor!=seller || !BVBusiness_Changed(q) || !BV_Audit(actor,"used_car_cancel",detail) || !BV_Commit()){BV_Rollback();return false;}
        return true;
    }
    new n,debit[64],credit[64];
    format(q,sizeof q,"SELECT count(*) AS value FROM owned_vehicles WHERE account_id=%d",actor);
    if(kind!=ucBuy || actor==seller || !BVUsed_Parked(car) || !BVUsed_Car(car,seller,row,fuel) || row!=gUsedView[p][uvRow] ||
       fuel!=gUsedView[p][uvFuel] || !BVDealer_ClientModel(p,gDealer[row][dRuntime]) || !BV_Int(q,n) || n>=BVVIP_Slots(actor)){
        BV_Rollback();return false;
    }
    format(q,sizeof q,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",price,actor,price);
    if(!BVBusiness_Changed(q)){BV_Rollback();return false;}
    format(q,sizeof q,"UPDATE accounts SET cash=cash+%d WHERE id=%d AND cash<=2000000000-%d",price,seller,price);
    if(!BVBusiness_Changed(q)){BV_Rollback();return false;}
    format(q,sizeof q,"UPDATE owned_vehicles SET account_id=%d WHERE id=%d AND account_id=%d",actor,car,seller);
    if(!BVBusiness_Changed(q)){BV_Rollback();return false;}
    format(q,sizeof q,"UPDATE used_car_lots SET state=1,buyer=%d,closed=%d WHERE id=%d AND state=0 AND seller=%d",actor,gettime(),lot,seller);
    format(debit,sizeof debit,"used:buy:%d",lot);format(credit,sizeof credit,"used:sell:%d",lot);
    if(!BVBusiness_Changed(q) || !BVBank_InTxLedger(actor,-price,debit,"used_car_buy",true) ||
       !BVBank_InTxLedger(seller,price,credit,"used_car_sell",true) || !BV_Audit(actor,"used_car_buy",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    BV5_SyncCash(actor);BV5_SyncCash(seller);
    new online=BV2_Online(seller);if(online!=INVALID_PLAYER_ID){
        new line[100];format(line,sizeof line,"Авторынок: машина #%d продана, получено %d руб.",car,price);SendClientMessage(online,COLOR_INFO,line);
    }
    return true;
}
stock BVUsed_Browse(p,bool:mine=false,after=0) {
    BVUsed_Reset(p);if(!BVBusiness_Player(p))return;
    new q[510],tail[42],body[1250]="Лот / машина\tЦена, руб.\tДействие\n",line[110];
    if(mine)format(tail,sizeof tail," AND l.seller=%d",gA[p][aID]);
    format(q,sizeof q,"SELECT l.id,l.seller,l.price,o.catalog_row,o.runtime_model FROM used_car_lots l JOIN owned_vehicles o ON o.id=l.owned_id AND o.account_id=l.seller WHERE l.state=0 AND l.id>%d%s ORDER BY l.id LIMIT %d",after,tail,BV_USED_PAGE+1);
    new DBResult:r=BVDB_Query(gDatabase,q);if(!r){SendClientMessage(p,COLOR_INFO,"Авторынок сейчас недоступен.");return;}
    new n=BVDB_Rows(r),k;
    for(;k<n && k<BV_USED_PAGE;k++){
        new row=BVDB_Int(r,"catalog_row"),id=BVDB_Int(r,"id"),model=BVDB_Int(r,"runtime_model"),name[38];
        if(row>=0 && row<sizeof gDealer && gDealer[row][dRuntime]==model)format(name,sizeof name,"%s",gDealer[row][dName]);
        else format(name,sizeof name,"Модель #%d",model);
        format(line,sizeof line,"#%d · %s\t%d\t%s\n",id,name,BVDB_Int(r,"price"),BVDB_Int(r,"seller")==gA[p][aID] ? "Снять":"Купить");strcat(body,line,sizeof body);
        gUsedIDs[p][k]=id;BVDB_Next(r);
    }
    BVDB_Free(r);
    if(n>BV_USED_PAGE)strcat(body,"Следующая страница\t \t \n",sizeof body);
    if(!n){SendClientMessage(p,COLOR_INFO,"Активных лотов пока нет. /mycars — ваши машины. /usedcars sell ID цена у GPS 8.");return;}
    new id=BVUsed_View(p,ucBrowse);
    if(!id){
        SendClientMessage(p,COLOR_INFO,"Слишком много запросов. Попробуйте через минуту.");return;
    }
    gUsedView[p][uvCount]=k;gUsedView[p][uvAfter]=gUsedIDs[p][k-1];gUsedView[p][uvMore]=n>BV_USED_PAGE;gUsedView[p][uvMine]=mine;
    ShowPlayerDialog(p,id,DIALOG_STYLE_TABLIST_HEADERS,mine ? "Мои лоты · снять с продажи":"Авторынок · GPS 8",body,"Выбрать","Закрыть");
}
stock BVUsed_Dialog(p,id,response,listitem) {
    if(id<BV_USED_BASE || id>=BV_USED_BASE+500)return 0;
    if(id!=gUsedView[p][uvID])return 1;
    BVUsed_Reset(p);
    if(!response || !BVBusiness_Player(p) || gA[p][aID]!=gUsedView[p][uvAccount] || gA[p][aSession]!=gUsedView[p][uvSession] ||
       gAuthEpoch[p]!=gUsedView[p][uvEpoch] || gettime()>=gUsedView[p][uvUntil])return 1;
    new kind=gUsedView[p][uvKind];
    if(kind==ucBrowse){
        new n=gUsedView[p][uvCount],car,seller,price;
        if(listitem==n && gUsedView[p][uvMore]){BVUsed_Browse(p,gUsedView[p][uvMine],gUsedView[p][uvAfter]);return 1;}
        if(listitem<0 || listitem>=n)return 1;
        new lot=gUsedIDs[p][listitem];
        if(!BVUsed_Lot(lot,car,seller,price) || !BVUsed_Quote(p,seller==gA[p][aID] ? ucCancel:ucBuy,lot))
            SendClientMessage(p,COLOR_INFO,"Лот недоступен. Для покупки подойдите пешком к GPS 8 с пакетом моделей этой машины.");
        return 1;
    }
    if(!BVUsed_Execute(p,kind))SendClientMessage(p,COLOR_INFO,"Операция отклонена. Проверьте лот, деньги, свободный слот и положение у GPS 8. Списания нет.");
    else if(kind==ucBuy)SendClientMessage(p,COLOR_INFO,"Машина куплена и уже в /mycars.");
    else if(kind==ucPost)SendClientMessage(p,COLOR_INFO,"Машина на рынке. /usedcars mine — ваши объявления.");
    else SendClientMessage(p,COLOR_INFO,"Лот снят. Машину снова можно вызвать через /mycars.");
    return 1;
}
stock BVUsed_Command(p,const cmd[]) {
    new pos,head[20],act[12],word[13],id,price;
    if(!BV2_Word(cmd,pos,head,sizeof head) || strcmp(head,"/usedcars",true))return 0;
    BVUsed_Reset(p);if(!BVBusiness_Player(p))return 1;
    if(!cmd[pos]){
        SendClientMessage(p,COLOR_INFO,"/usedcars gps · /usedcars mine · /usedcars sell ID_машины цена (ID из /mycars)");
        BVUsed_Browse(p);return 1;
    }
    if(BV2_Word(cmd,pos,act,sizeof act)){
        if(!strcmp(act,"gps",true) && !cmd[pos]){BV2_GPS(p,8);return 1;}
        if(!strcmp(act,"mine",true) && !cmd[pos]){BVUsed_Browse(p,true);return 1;}
        if(BV2_Word(cmd,pos,word,sizeof word) && BV2_Number(word,id) && id>0){
            if(!strcmp(act,"sell",true) && BV2_Word(cmd,pos,word,sizeof word) && BV2_Number(word,price) && !cmd[pos] && BVUsed_Quote(p,ucPost,id,price))return 1;
            if(!strcmp(act,"buy",true) && !cmd[pos] && BVUsed_Quote(p,ucBuy,id))return 1;
            if(!strcmp(act,"cancel",true) && !cmd[pos] && BVUsed_Quote(p,ucCancel,id))return 1;
        }
    }
    SendClientMessage(p,COLOR_INFO,"/usedcars sell ID цена (1–200 млн) · buy ЛОТ · cancel ЛОТ. Для сделки: машина в гараже, игрок пешком у GPS 8.");
    return 1;
}
