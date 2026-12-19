// A real permanent wardrobe item, only for a model already supported by the base client.
// Keep the starter skin available for free. Do not sell expanded models by guessing IDs.
#define BV_OUTFIT_SALE_SKIN (7)
#define BV_OUTFIT_MAX_PRICE (1000000)
#define BV_CLOTHES_DIALOG_BASE (6800)
#define BV_CLOTHES_DIALOG_COUNT (200)
enum BV_CLOTHES_ACTION {clothesNone,clothesSelect,clothesBuy,clothesWardrobe}
enum BV_CLOTHES_INTENT {ciDialog,BV_CLOTHES_ACTION:ciAction,ciAccount,ciSession,ciEpoch,ciUntil,ciMarker,ciPrice,ciRevision,ciBusinessRevision}
new gClothesIntent[MAX_PLAYERS][BV_CLOTHES_INTENT],gClothesSerial[MAX_PLAYERS];

public bool:BVClothes_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS clothing_offers(marker_seq INTEGER PRIMARY KEY REFERENCES business_listings(marker_seq),price INTEGER NOT NULL CHECK(price BETWEEN 0 AND 1000000),revision INTEGER NOT NULL CHECK(revision BETWEEN 1 AND 2000000000),changed_by INTEGER NOT NULL REFERENCES accounts(id),changed_at INTEGER NOT NULL)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS clothing_wardrobe(account_id INTEGER NOT NULL REFERENCES accounts(id),skin INTEGER NOT NULL CHECK(skin=7),marker_seq INTEGER NOT NULL REFERENCES clothing_offers(marker_seq),paid INTEGER NOT NULL CHECK(paid BETWEEN 1 AND 1000000),bought_at INTEGER NOT NULL,PRIMARY KEY(account_id,skin))");
}

stock BVClothes_Reset(playerid) {
    gClothesIntent[playerid][ciDialog]=0;gClothesIntent[playerid][ciAction]=clothesNone;
}
stock bool:BVClothes_Owns(account) {
    new query[200],n;
    format(query,sizeof query,"SELECT count(*) AS value FROM clothing_wardrobe WHERE account_id=%d AND skin=%d",account,BV_OUTFIT_SALE_SKIN);
    return BV_Int(query,n) && n==1;
}
stock bool:BVClothes_Price(markerID,&price,&revision) {
    price=0;revision=0;
    new query[170];format(query,sizeof query,"SELECT price,revision FROM clothing_offers WHERE marker_seq=%d",markerID-BV_MARKER_OFFSET);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)==1){price=BVDB_Int(r,"price");revision=BVDB_Int(r,"revision");}
    BVDB_Free(r);return true;
}
stock bool:BVClothes_Set(playerid,markerID,price,const input[]) {
    new data[BV_MARKER_ROW],category,sale,bread,revision,buyer,reason[101],query[520],detail[155];
    if(!BVBusiness_Player(playerid) || !BVStaff_Level(playerid,6) || price<0 || price>BV_OUTFIT_MAX_PRICE ||
       !BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 || !BV_Begin())return false;
    if(!BVBusiness_Listing(markerID,data,category,sale,bread,revision,buyer) || category!=BV_BUSINESS_CLOTHES){
        BV_Rollback();return false;
    }
    new account=gA[playerid][aID];
    format(query,sizeof query,"INSERT INTO clothing_offers(marker_seq,price,revision,changed_by,changed_at) VALUES(%d,%d,1,%d,%d) ON CONFLICT(marker_seq) DO UPDATE SET price=excluded.price,revision=revision+1,changed_by=excluded.changed_by,changed_at=excluded.changed_at WHERE revision<2000000000",
        markerID-BV_MARKER_OFFSET,price,account,gettime());
    format(detail,sizeof detail,"marker:%d price:%d reason:%s",markerID,price,reason);
    if(!BVBusiness_Changed(query) || !BV_Audit(account,"clothes_offer_set",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    return true;
}
stock BVClothes_DialogID(playerid,BV_CLOTHES_ACTION:action,markerID=0,price=0,revision=0,businessRevision=0) {
    gClothesSerial[playerid]=(gClothesSerial[playerid]+1)%BV_CLOTHES_DIALOG_COUNT;
    gClothesIntent[playerid][ciDialog]=BV_CLOTHES_DIALOG_BASE+gClothesSerial[playerid];
    gClothesIntent[playerid][ciAction]=action;gClothesIntent[playerid][ciAccount]=gA[playerid][aID];
    gClothesIntent[playerid][ciSession]=gA[playerid][aSession];gClothesIntent[playerid][ciEpoch]=gAuthEpoch[playerid];
    gClothesIntent[playerid][ciUntil]=gettime()+60;gClothesIntent[playerid][ciMarker]=markerID;
    gClothesIntent[playerid][ciPrice]=price;gClothesIntent[playerid][ciRevision]=revision;
    gClothesIntent[playerid][ciBusinessRevision]=businessRevision;
    return gClothesIntent[playerid][ciDialog];
}
stock bool:BVClothes_Bound(playerid) {
    return BVBusiness_Player(playerid) && gClothesIntent[playerid][ciAccount]==gA[playerid][aID] &&
        gClothesIntent[playerid][ciSession]==gA[playerid][aSession] && gClothesIntent[playerid][ciEpoch]==gAuthEpoch[playerid] &&
        gettime()<gClothesIntent[playerid][ciUntil];
}
public BVClothes_Shop(playerid,markerID) {
    BVClothes_Reset(playerid);
    new data[BV_MARKER_ROW],category,sale,bread,businessRevision,buyer,price,revision,body[140],title[85];
    if(!BVBusiness_Listing(markerID,data,category,sale,bread,businessRevision,buyer) || category!=BV_BUSINESS_CLOTHES ||
       !BVBusiness_At(playerid,data) || !BVClothes_Price(markerID,price,revision))return 0;
    format(title,sizeof title,"Магазин одежды · %s",data[mkName]);
    if(BVClothes_Owns(gA[playerid][aID]))
        format(body,sizeof body,"Комплект #7 уже в вашем гардеробе.\nИспользуйте /wardrobe.");
    else if(!price)format(body,sizeof body,"Товары пока не выставлены.\nСтартовый комплект можно надеть через /wardrobe.");
    else {
        format(body,sizeof body,"Комплект #7 · %d руб.",price);
        ShowPlayerDialog(playerid,BVClothes_DialogID(playerid,clothesSelect,markerID,price,revision,businessRevision),DIALOG_STYLE_LIST,
            title,body,"Выбрать","Закрыть");
        return 1;
    }
    ShowPlayerDialog(playerid,BVClothes_DialogID(playerid,clothesNone),DIALOG_STYLE_MSGBOX,title,body,"Закрыть","");
    return 1;
}
stock bool:BVClothes_Quote(playerid) {
    if(gClothesIntent[playerid][ciAction]!=clothesSelect || !BVClothes_Bound(playerid))return false;
    new data[BV_MARKER_ROW],category,sale,bread,businessRevision,buyer,price,revision,body[200],
        markerID=gClothesIntent[playerid][ciMarker],wanted=gClothesIntent[playerid][ciPrice],
        expected=gClothesIntent[playerid][ciRevision],expectedBusiness=gClothesIntent[playerid][ciBusinessRevision];
    BVClothes_Reset(playerid);
    if(!BVBusiness_Listing(markerID,data,category,sale,bread,businessRevision,buyer) || category!=BV_BUSINESS_CLOTHES ||
       !BVBusiness_At(playerid,data) || !BVClothes_Price(markerID,price,revision) || price<1 ||
       price!=wanted || revision!=expected || businessRevision!=expectedBusiness || BVClothes_Owns(gA[playerid][aID]))return false;
    format(body,sizeof body,"Комплект #7 · %d руб. наличными.\nПосле покупки комплект останется в /wardrobe.\nОдежда не надевается автоматически.",price);
    ShowPlayerDialog(playerid,BVClothes_DialogID(playerid,clothesBuy,markerID,price,revision,businessRevision),DIALOG_STYLE_MSGBOX,
        "Подтверждение покупки",body,"Купить","Отмена");
    return true;
}
stock bool:BVClothes_Apply(playerid) {
    if(gClothesIntent[playerid][ciAction]!=clothesBuy || !BVClothes_Bound(playerid))return false;
    new data[BV_MARKER_ROW],category,sale,bread,businessRevision,buyer,price,revision,query[350],key[60],detail[110],
        markerID=gClothesIntent[playerid][ciMarker],wanted=gClothesIntent[playerid][ciPrice],
        expected=gClothesIntent[playerid][ciRevision],expectedBusiness=gClothesIntent[playerid][ciBusinessRevision],
        account=gClothesIntent[playerid][ciAccount],session=gClothesIntent[playerid][ciSession],epoch=gClothesIntent[playerid][ciEpoch];
    BVClothes_Reset(playerid);
    if(!BV_Begin())return false;
    if(gA[playerid][aID]!=account || gA[playerid][aSession]!=session || gAuthEpoch[playerid]!=epoch ||
       !BVBusiness_Listing(markerID,data,category,sale,bread,businessRevision,buyer) || category!=BV_BUSINESS_CLOTHES ||
       !BVBusiness_At(playerid,data) || !BVClothes_Price(markerID,price,revision) || price<1 ||
       price!=wanted || revision!=expected || businessRevision!=expectedBusiness || BVClothes_Owns(account)){
        BV_Rollback();return false;
    }
    format(query,sizeof query,"INSERT INTO clothing_wardrobe(account_id,skin,marker_seq,paid,bought_at) VALUES(%d,%d,%d,%d,%d)",
        account,BV_OUTFIT_SALE_SKIN,markerID-BV_MARKER_OFFSET,price,gettime());
    if(!BVBusiness_Changed(query)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",price,account,price);
    format(key,sizeof key,"clothes:%d:%d",account,BV_OUTFIT_SALE_SKIN);
    format(detail,sizeof detail,"marker:%d skin:%d cost:%d",markerID,BV_OUTFIT_SALE_SKIN,price);
    // The only paid outfit, #7, has a once-per-account entitlement. New paid items need an explicit sale ID.
    if(!BVBusiness_Changed(query) || !BVBank_InTxLedger(account,-price,key,"clothes_buy",true) ||
       !BVBusiness_FinanceCredit(markerID,account,price,3,account) || !BV_Audit(account,"clothes_bought",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    BV5_SyncCash(account);return true;
}
stock BVClothes_Wardrobe(playerid) {
    BVClothes_Reset(playerid);
    new body[145];format(body,sizeof body,"Стартовый комплект #%d%s",BV_START_SKIN,
        BVClothes_Owns(gA[playerid][aID]) ? "\nКупленный комплект #7":"");
    ShowPlayerDialog(playerid,BVClothes_DialogID(playerid,clothesWardrobe),DIALOG_STYLE_LIST,"Гардероб",body,"Надеть","Закрыть");
}
stock bool:BVClothes_Equip(playerid,skin) {
    new age=gettime()-gLastPacket[playerid];
    if(!BVBusiness_Player(playerid) || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0 || gTempSkin[playerid] ||
       gStaffFrozen[playerid] || age<0 || age>3 || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT ||
       (skin!=BV_START_SKIN && skin!=BV_OUTFIT_SALE_SKIN) || !BV_Begin())return false;
    new account=gA[playerid][aID],query[175],detail[45];
    if(skin==BV_OUTFIT_SALE_SKIN && !BVClothes_Owns(account)){BV_Rollback();return false;}
    if(skin==gA[playerid][aSkin] && !BVBP_HasSkinOverlay(playerid)){BV_Rollback();return true;}
    // Manually choosing a permanent outfit stows the rental without destroying its lease.
    if(BVBP_HasSkinOverlay(playerid) && !BVBP_StowSkinInTx(account)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE accounts SET skin=%d,updated_at=%d WHERE id=%d",skin,gettime(),account);
    format(detail,sizeof detail,"skin:%d",skin);
    // If applying the known model fails, the DB transaction rolls back.
    // If commit fails after applying it, immediately restore the previous model.
    if(!BVBusiness_Changed(query) || !BV_Audit(account,"clothes_equipped",detail) || !SetPlayerSkin(playerid,skin)){
        BV_Rollback();return false;
    }
    if(!BV_Commit()){SetPlayerSkin(playerid,gA[playerid][aSkin]);BVBP_ReloadLooks(playerid);return false;}
    gA[playerid][aSkin]=skin;BVBP_ReloadLooks(playerid);return true;
}
stock BVClothes_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<BV_CLOTHES_DIALOG_BASE || dialogid>=BV_CLOTHES_DIALOG_BASE+BV_CLOTHES_DIALOG_COUNT)return 0;
    if(dialogid!=gClothesIntent[playerid][ciDialog] || !BVClothes_Bound(playerid))return 1;
    if(!response){BVClothes_Reset(playerid);return 1;}
    gClothesIntent[playerid][ciDialog]=0;
    switch(gClothesIntent[playerid][ciAction]){
        case clothesSelect:{
            if(listitem!=0 || !BVClothes_Quote(playerid)){
                BVClothes_Reset(playerid);SendClientMessage(playerid,COLOR_INFO,"Предложение устарело. Откройте магазин заново.");
            }
        }
        case clothesBuy:SendClientMessage(playerid,COLOR_INFO,BVClothes_Apply(playerid) ?
            "Комплект добавлен в /wardrobe." : "Покупка не прошла. Ничего не списано.");
        case clothesWardrobe:{
            BVClothes_Reset(playerid);
            SendClientMessage(playerid,COLOR_INFO,listitem>=0 && listitem<=1 &&
                BVClothes_Equip(playerid,listitem==0 ? BV_START_SKIN:BV_OUTFIT_SALE_SKIN) ?
                "Одежда надета." : "Надеть комплект не удалось. Проверьте, что он куплен, а персонаж стоит на ногах.");
        }
        default:BVClothes_Reset(playerid);
    }
    return 1;
}
stock BVClothes_Command(playerid,const cmd[]) {
    new cursor,head[21];
    if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/wardrobe",true)){
        if(BVBusiness_Player(playerid) && !cmd[cursor])BVClothes_Wardrobe(playerid);
        return 1;
    }
    if(strcmp(head,"/clothesprice",true))return 0;
    if(!BVBusiness_Player(playerid) || !BVStaff_Level(playerid,6))return 1;
    new idText[15],priceText[13],id,price;
    if(!BV2_Word(cmd,cursor,idText,sizeof idText) || !BV2_Number(idText,id) ||
       !BV2_Word(cmd,cursor,priceText,sizeof priceText) || !BV2_Number(priceText,price) ||
       !BVClothes_Set(playerid,id,price,cmd[cursor]))
        SendClientMessage(playerid,COLOR_INFO,"/clothesprice ID ЦЕНА причина. Нужен опубликованный магазин одежды; 0 отключает продажу.");
    else SendClientMessage(playerid,COLOR_INFO,"Цена комплекта обновлена.");
    return 1;
}
