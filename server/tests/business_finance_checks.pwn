stock QFinance_Purchase(playerid,marker) {
    new cmd[68];gLastPacket[playerid]=gettime();
    format(cmd,sizeof cmd,"/business at %d",marker);
    BVBusiness_Command(playerid,cmd);BVBusiness_Dialog(playerid,qDialog[playerid],1,0);
    return qDialog[playerid];
}
stock QBusinessFinance() {
    new marker,owner=gA[1][aID],customer=gA[0][aID],ownerCash=qCash[1],customerCash=qCash[0];
    new cmd[95],query[390],balance,lifetime,shown,customerBread=BVStage_Qty(customer,BV_ITEM_BREAD);
    new Float:x[2],Float:y[2],Float:z[2];
    for(new i=0;i<2;i++){
        GetPlayerPos(i,x[i],y[i],z[i]);QPos(i,760.0,821.0,11.0);
        gLastPacket[i]=gettime();
    }
    Check(BVStaff_Unlock(1),"founder enters synthetic finance fixture");
    marker=BVMarker_Draft(1,2,"Касса проверки");
    Check(marker>0 && BVMarker_Review(1,marker) && BVMarker_Change(1,marker,true,"Проверен вход") &&
        BVBusiness_SetListing(1,marker,BV_BUSINESS_247,45,30,"Государственная продажа"),"draft verified state business, real bread price");
    format(cmd,sizeof cmd,"/business buy %d",marker);BVBusiness_Command(1,cmd);
    shown=qDialog[1];Check(strfind(qDialogBody[1],"у государства")>=0 && qCash[1]==ownerCash,"state purchase is explicitly shown and not charged before confirmation");
    BVBusiness_Dialog(1,shown,1,0);BVBusiness_Dialog(1,shown,1,0);
    Check(qCash[1]==ownerCash-45 && BVBusiness_FinanceRead(marker,owner,balance,lifetime) && !balance && !lifetime,
        "state purchase creates title once but does not fund the cashdesk");
    shown=QFinance_Purchase(0,marker);
    Check(BV_SQL("CREATE TEMP TRIGGER qa_finance_accrual_fail BEFORE INSERT ON business_income_receipts WHEN NEW.kind=1 BEGIN SELECT RAISE(ABORT,'fixture'); END"),"real income insert failure fixture");
    BVBusiness_Dialog(0,shown,1,0);BV_SQL("DROP TRIGGER qa_finance_accrual_fail");
    Check(qCash[0]==customerCash && BVBusiness_FinanceRead(marker,owner,balance,lifetime) && !balance && !lifetime,
        "cashdesk failure rolls back the buyer's money and accrual");
    shown=QFinance_Purchase(0,marker);BVBusiness_Dialog(0,shown,1,0);BVBusiness_Dialog(0,shown,1,0);
    Check(qCash[0]==customerCash-30 && BVStage_Qty(customer,BV_ITEM_BREAD)==customerBread+1 && qCash[1]==ownerCash-45 && BVBusiness_FinanceRead(marker,owner,balance,lifetime) && balance==3 && lifetime==3,
        "customer payment credits three once to separate treasury, not cash");
    format(query,sizeof query,"SELECT source_id AS value FROM business_income_receipts WHERE marker_seq=%d AND kind=1 AND gross=30 AND credit=3",
        marker-BV_MARKER_OFFSET);
    new receipt=Scalar(query);
    Check(receipt>0 && BV_Begin(),"read canonical purchase receipt for a replay test");
    Check(!BVBusiness_FinanceCredit(marker,customer,30,1,receipt),"the same receipt cannot credit cashdesk twice");
    BV_Rollback();
    BVBusiness_Command(1,"/business mine");
    new row=-1;
    for(new i=0;i<gBizRowCount[1];i++)if(gBizRows[1][i]==marker)row=i;
    Check(row>=0 && gBizIntent[1][biAction]==bizOwnedList,"mine list shows actual cashdesk and is selectable");
    BVBusiness_Dialog(1,qDialog[1],1,row);
    Check(gBizIntent[1][biAction]==bizCashDesk && strfind(qDialogBody[1],"В кассе: 3")>=0,"owned row opens the exact private cashdesk");
    format(cmd,sizeof cmd,"/business sales %d",marker);
    BVBusiness_Command(0,cmd);Check(strfind(qSLast[0],"История недоступна")==0,"non-owner cannot read sales history");
    BVBusiness_Command(1,cmd);
    Check(strfind(qDialogBody[1],"Хлеб · 30 / 3 руб.")>=0 && strfind(qDialogBody[1],"аккаунт")==-1,"owner sees exact source, gross and share without buyer identity");
    format(cmd,sizeof cmd,"/business cash %d 1",marker);
    BVBusiness_Command(0,cmd);Check(!gBizIntent[0][biDialog] && !BVBusiness_FinanceWithdraw(0,marker,1),"non-owner cannot draft or withdraw");
    BVBusiness_Command(1,cmd);shown=qDialog[1];gBizIntent[1][biUntil]=gettime();
    BVBusiness_Dialog(1,shown,1,0);
    Check(qCash[1]==ownerCash-45,"expired quote moves no cash");
    BVBusiness_Command(1,cmd);shown=qDialog[1];
    BVBusiness_Dialog(1,shown,0,0);BVBusiness_Dialog(1,shown,1,0);
    Check(qCash[1]==ownerCash-45,"cancellation is read-only and consumes the intent");
    BVBusiness_Command(1,cmd);shown=qDialog[1];gA[1][aSession]++;
    BVBusiness_Dialog(1,shown,1,0);gA[1][aSession]--;
    Check(qCash[1]==ownerCash-45,"withdrawal cannot cross sessions");
    BVBusiness_Command(1,cmd);shown=qDialog[1];
    new sale=QFinance_Purchase(0,marker);BVBusiness_Dialog(0,sale,1,0);
    BVBusiness_Dialog(1,shown,1,0);BVBusiness_Dialog(1,shown,1,0);
    Check(qCash[1]==ownerCash-44 && qCash[0]==customerCash-60 && BVBusiness_FinanceRead(marker,owner,balance,lifetime) && balance==5 && lifetime==6,
        "partial withdrawal pays the exact prior amount despite a new sale while dialog was open");
    BVBusiness_Command(1,cmd);shown=qDialog[1];
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",BV_MONEY_LIMIT,owner);BV_SQL(query);BV5_SyncCash(owner);
    BVBusiness_Dialog(1,shown,1,0);
    Check(qCash[1]==BV_MONEY_LIMIT && BVBusiness_FinanceRead(marker,owner,balance,lifetime) && balance==5 &&
        Scalar("SELECT count(*) AS value FROM business_finance_withdrawals")==1,"wallet cap rolls back treasury and confirmation receipt");
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",ownerCash-44,owner);BV_SQL(query);BV5_SyncCash(owner);
    BVBusiness_Command(1,cmd);shown=qDialog[1];
    Check(BV_SQL("CREATE TEMP TRIGGER qa_finance_audit_fail BEFORE INSERT ON audit WHEN NEW.kind='business_withdrawn' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"real late withdrawal audit failure fixture");
    BVBusiness_Dialog(1,shown,1,0);BV_SQL("DROP TRIGGER qa_finance_audit_fail");
    Check(qCash[1]==ownerCash-44 && BVBusiness_FinanceRead(marker,owner,balance,lifetime) && balance==5,
        "late audit failure rolls back wallet, treasury and ledger");
    gLastPacket[1]=gettime();
    Check(BVMarker_Review(1,marker) && BVMarker_Change(1,marker,false,"Магазин закрыт"),"archive closes retail without erasing proceeds");
    Check(!BVBusiness_Quote(0,marker,true),"archived property no longer accepts retail orders");
    format(cmd,sizeof cmd,"/business cash %d 2",marker);
    BVBusiness_Command(1,cmd);BVBusiness_Dialog(1,qDialog[1],1,0);
    Check(qCash[1]==ownerCash-42 && BVBusiness_FinanceRead(marker,owner,balance,lifetime) && balance==3 && lifetime==6,
        "owner can withdraw from archived business while lifetime remains unchanged");
    Check(Scalar("SELECT count(*) AS value FROM business_finance_withdrawals")==2 &&
        Scalar("SELECT sum(amount) AS value FROM wallet_ledger WHERE cause='business_withdraw'")==3,"only two confirmed withdrawals have wallet ledger records");
    // Preserve preexisting account fixtures; durable cashdesk and isolated test receipts remain.
    format(query,sizeof query,"UPDATE accounts SET cash=CASE id WHEN %d THEN %d ELSE %d END WHERE id IN(%d,%d)",
        owner,ownerCash,customerCash,owner,customer);
    BV_SQL(query);BV5_SyncCash(owner);BV5_SyncCash(customer);
    if(customerBread>0)format(query,sizeof query,"UPDATE inventory SET qty=%d WHERE account_id=%d AND item_id=%d",customerBread,customer,BV_ITEM_BREAD);
    else format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d",customer,BV_ITEM_BREAD);
    BV_SQL(query);
    for(new i=0;i<2;i++)QPos(i,x[i],y[i],z[i]);
    BVStaff_Close(1);
}
