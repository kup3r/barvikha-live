// In-game cashdesk. New retail only; never backfills or pays a business purchase.
#define BV_BUSINESS_INCOME_DIVISOR (10)

public bool:BVBusiness_MigrateFinance() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS business_finance(marker_seq INTEGER PRIMARY KEY REFERENCES business_ownership(marker_seq),balance INTEGER NOT NULL CHECK(balance BETWEEN 0 AND 2000000000),lifetime INTEGER NOT NULL CHECK(lifetime>=balance))") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS business_income_receipts(marker_seq INTEGER NOT NULL REFERENCES business_ownership(marker_seq),kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 5),source_id INTEGER NOT NULL CHECK(source_id>0),owner_account INTEGER NOT NULL REFERENCES accounts(id),buyer_account INTEGER NOT NULL REFERENCES accounts(id),gross INTEGER NOT NULL CHECK(gross BETWEEN 1 AND 2000000000),credit INTEGER NOT NULL CHECK(credit=gross/10 AND credit>0),at INTEGER NOT NULL,CHECK(owner_account<>buyer_account),PRIMARY KEY(kind,source_id))") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS business_income_by_owner ON business_income_receipts(marker_seq,owner_account,at DESC,kind,source_id DESC)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS business_finance_withdrawals(id INTEGER PRIMARY KEY AUTOINCREMENT,marker_seq INTEGER NOT NULL REFERENCES business_ownership(marker_seq),owner_account INTEGER NOT NULL REFERENCES accounts(id),amount INTEGER NOT NULL CHECK(amount BETWEEN 1 AND 2000000000),at INTEGER NOT NULL)");
}

stock BVBusiness_FinanceRead(markerID,ownerAccount,&balance,&lifetime) {
    balance=0;lifetime=0;
    if(markerID<BV_MARKER_FIRST || markerID>BV_MARKER_LAST || ownerAccount<=0)return 0;
    new query[340];
    format(query,sizeof query,"SELECT COALESCE(f.balance,0) AS balance,MIN(%d,COALESCE(f.lifetime,0)) AS lifetime FROM business_ownership o LEFT JOIN business_finance f ON f.marker_seq=o.marker_seq WHERE o.marker_seq=%d AND o.buyer=%d",
        BV_MONEY_LIMIT,markerID-BV_MARKER_OFFSET,ownerAccount);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return 0;
    new bool:found=BVDB_Rows(r)==1;
    if(found){balance=BVDB_Int(r,"balance");lifetime=BVDB_Int(r,"lifetime");}
    BVDB_Free(r);return _:found;
}

// Caller already holds the purchase transaction and supplies its canonical receipt.
stock BVBusiness_FinanceCredit(markerID,buyerAccount,gross,kind,receiptId) {
    if(!gInTransaction || buyerAccount<=0 || gross<=0 || gross>BV_MONEY_LIMIT || kind<1 || kind>5 || receiptId<=0)return 0;
    new data[BV_MARKER_ROW],category,price,bread,revision,owner;
    if(!BVBusiness_Listing(markerID,data,category,price,bread,revision,owner))return 0;
    new expected=(kind==2 ? BV_BUSINESS_FUEL : (kind==3 ? BV_BUSINESS_CLOTHES : BV_BUSINESS_247));
    if(category!=expected)return 0;
    new credit=gross/BV_BUSINESS_INCOME_DIVISOR;
    if(owner==0 || owner==buyerAccount || !credit)return 1;
    new seq=markerID-BV_MARKER_OFFSET,query[425],now=gettime();
    format(query,sizeof query,"INSERT INTO business_income_receipts(marker_seq,kind,source_id,owner_account,buyer_account,gross,credit,at) VALUES(%d,%d,%d,%d,%d,%d,%d,%d)",
        seq,kind,receiptId,owner,buyerAccount,gross,credit,now);
    if(!BVBusiness_Changed(query))return 0;
    format(query,sizeof query,"INSERT INTO business_finance(marker_seq,balance,lifetime) VALUES(%d,%d,%d) ON CONFLICT(marker_seq) DO UPDATE SET balance=balance+excluded.balance,lifetime=lifetime+excluded.lifetime WHERE balance<=%d",
        seq,credit,credit,BV_MONEY_LIMIT-credit);
    return _:BVBusiness_Changed(query);
}
stock BVBusiness_FinanceWithdraw(playerid,markerID,amount) {
    if(!BVBusiness_Player(playerid) || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0 ||
       markerID<BV_MARKER_FIRST || markerID>BV_MARKER_LAST || amount<1 || amount>BV_MONEY_LIMIT || !BV_Begin())return 0;
    new seq=markerID-BV_MARKER_OFFSET,owner=gA[playerid][aID],query[410],receipt,key[72],detail[110];
    // Ownership persists when the marker is archived; this is a cash move, not a retail sale.
    format(query,sizeof query,"UPDATE business_finance SET balance=balance-%d WHERE marker_seq=%d AND balance>=%d AND EXISTS(SELECT 1 FROM business_ownership WHERE marker_seq=%d AND buyer=%d)",
        amount,seq,amount,seq,owner);
    if(!BVBusiness_Changed(query)){BV_Rollback();return 0;}
    format(query,sizeof query,"INSERT INTO business_finance_withdrawals(marker_seq,owner_account,amount,at) VALUES(%d,%d,%d,%d)",seq,owner,amount,gettime());
    if(!BVBusiness_Changed(query) || !BV_Int("SELECT last_insert_rowid() AS value",receipt) || receipt<=0){BV_Rollback();return 0;}
    format(key,sizeof key,"business:cash:%d",receipt);
    format(detail,sizeof detail,"marker:%d amount:%d receipt:%d",markerID,amount,receipt);
    if(!BVWallet_InTxCredit(owner,amount,key,"business_withdraw") || !BV_Audit(owner,"business_withdrawn",detail) || !BV_Commit()){
        BV_Rollback();return 0;
    }
    BV5_SyncCash(owner);return 1;
}

stock BVBusiness_FinanceHistory(playerid,markerID) {
    BVBusiness_Reset(playerid);
    new balance,lifetime,owner=gA[playerid][aID],query[455],body[545],line[95],label[22];
    if(!BVBusiness_Player(playerid) || !BVBusiness_FinanceRead(markerID,owner,balance,lifetime))return 0;
    format(query,sizeof query,"SELECT kind,gross,credit FROM business_income_receipts WHERE marker_seq=%d AND owner_account=%d ORDER BY at DESC,kind DESC,source_id DESC LIMIT 5",
        markerID-BV_MARKER_OFFSET,owner);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return 0;
    new count=BVDB_Rows(r);
    if(count)format(body,sizeof body,"Последние начисления по продажам (цена / в кассу):\n\n");
    else format(body,sizeof body,"Новых начислений пока нет. Старые чеки не пересчитываются.");
    for(new i=0;i<count;i++){
        switch(BVDB_Int(r,"kind")){
            case 1:format(label,sizeof label,"Хлеб");
            case 2:format(label,sizeof label,"Топливо");
            case 3:format(label,sizeof label,"Одежда");
            case 4:format(label,sizeof label,"Телефон");
            case 5:format(label,sizeof label,"SIM-карта");
        }
        format(line,sizeof line,"%s · %d / %d руб.\n",label,BVDB_Int(r,"gross"),BVDB_Int(r,"credit"));
        strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    ShowPlayerDialog(playerid,BVBusiness_NewDialog(playerid,bizOwned),DIALOG_STYLE_MSGBOX,"История продаж бизнеса",body,"Закрыть","");
    return 1;
}
