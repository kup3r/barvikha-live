stock QPhoneShopSIM(playerid,const number[]) {
    BVPhone_Command(playerid,"/simshop");
    BVPhone_Dialog(playerid,qDialog[playerid],1,1,"");
    BVPhone_Dialog(playerid,qDialog[playerid],1,0,number);
    return qDialog[playerid];
}
stock QPhoneShopDevice(playerid) {
    BVPhone_Command(playerid,"/simshop");
    BVPhone_Dialog(playerid,qDialog[playerid],1,0,"");
    return qDialog[playerid];
}
stock QPhone() {
    new first=gA[0][aID],second=gA[1][aID],query[330],number[7],balance,inserted,dialog;
    format(query,sizeof query,"SELECT cash AS value FROM accounts WHERE id=%d",first);new priorFirst=Scalar(query);
    format(query,sizeof query,"SELECT cash AS value FROM accounts WHERE id=%d",second);new priorSecond=Scalar(query);
    QPos(0,320.0,380.0,10.0);QPos(1,320.0,380.0,10.0);
    gLastPacket[0]=gettime();gLastPacket[1]=gettime();
    Check(BVStaff_Unlock(1),"founder can configure the synthetic shop used by phone");
    new store=BVMarker_Draft(1,2,"Телефонная проверка");
    Check(store>BV_MARKER_OFFSET && !BVPhone_OpenShop(0),"unconfigured phone shop cannot sell");
    Check(BVMarker_Review(1,store) && BVMarker_Change(1,store,true,"Проверили вход") &&
          BVBusiness_SetListing(1,store,BV_BUSINESS_247,500,0,"Проверка связи"),"phones use the actual configured published 24/7 gate");
    new storeCommand[48];format(storeCommand,sizeof storeCommand,"/business at %d",store);
    BVBusiness_Command(0,storeCommand);
    Check(strfind(qDialogBody[0],"SIM-карта и телефон")>=0,"24/7 with no bread still includes a direct SIM and phone row");
    BVBusiness_Dialog(0,qDialog[0],1,1);
    Check(gPhoneIntent[0][piAction]==pShop,"direct 24/7 row routes to the real phone shop");
    format(query,sizeof query,"UPDATE accounts SET cash=5000 WHERE id IN(%d,%d)",first,second);BV_SQL(query);
    BVPhone_Wallet(0,5000);BVPhone_Wallet(1,5000);
    Check(!BVPhone_Number("0123") && !BVPhone_Number("1234567") && !BVPhone_Number("00a12") &&
          !BVPhone_Number("номер") && BVPhone_Number("00123") && BVPhone_Number("000456"),"numbers accept only exact ASCII 5/6 digits");
    dialog=QPhoneShopSIM(0,"00123");
    Check(gPhoneIntent[0][piAction]==pBuySim && qCash[0]==5000,"show number confirmation without charge");
    BVPhone_Dialog(0,dialog,1,0,"");BVPhone_Dialog(0,dialog,1,0,"");
    Check(BVStage_Qty(first,BV_ITEM_SIM)==1 && qCash[0]==4900 && BVPhone_Sim(first,number,sizeof number,balance,inserted) &&
          !strcmp(number,"00123") && !inserted && !balance,"one confirmed SIM item and leading zeroes persist once");
    Check(!BVPhone_Insert(0,true),"SIM cannot be inserted before buying owned phone");
    dialog=QPhoneShopSIM(1,"00123");BVPhone_Dialog(1,dialog,1,0,"");
    Check(qCash[1]==5000 && !BVStage_Qty(second,BV_ITEM_SIM),"another player's duplicate number grants nothing");
    dialog=QPhoneShopSIM(1,"000456");BVPhone_Dialog(1,dialog,1,0,"");
    Check(qCash[1]==4900 && BVStage_Qty(second,BV_ITEM_SIM)==1,"six-digit number can be purchased independently");

    dialog=QPhoneShopDevice(0);QPos(0,350.0,410.0,10.0);BVPhone_Dialog(0,dialog,1,0,"");
    Check(qCash[0]==4900 && !BVStage_Qty(first,BV_ITEM_PHONE),"moving away before confirmation cannot buy a phone");
    QPos(0,320.0,380.0,10.0);gLastPacket[0]=gettime();
    Check(BV_SQL("CREATE TEMP TRIGGER qa_phone_wallet_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='phone_shop' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"seed late phone payment failure");
    dialog=QPhoneShopDevice(0);BVPhone_Dialog(0,dialog,1,0,"");
    Check(qCash[0]==4900 && !BVStage_Qty(first,BV_ITEM_PHONE) && Scalar("SELECT count(*) AS value FROM phone_cash_ops")==2,
        "failed ledger atomically rolls back cash, receipt and inventory");
    BV_SQL("DROP TRIGGER qa_phone_wallet_fail");
    dialog=QPhoneShopDevice(0);BVPhone_Dialog(0,dialog,1,0,"");BVPhone_Dialog(0,dialog,1,0,"");
    dialog=QPhoneShopDevice(1);BVPhone_Dialog(1,dialog,1,0,"");
    Check(qCash[0]==4400 && qCash[1]==4400 && BVStage_Qty(first,BV_ITEM_PHONE)==1 && BVStage_Qty(second,BV_ITEM_PHONE)==1,
        "both purchase their own devices exactly once");
    BV2_Command(0,"/bvui2");BV2_InventorySnapshot(0,false);new token=gInvToken[0];
    Check(!BV2_UseItem(0,token-1,BV_ITEM_SIM) && BV2_UseItem(0,token,BV_ITEM_SIM) && !BV2_UseItem(0,token,BV_ITEM_SIM),
        "native use inserts owned SIM with only a current one-shot inventory token");
    BVPhone_Command(1,"/phone insert");
    Check(BVPhone_Active(1,number,sizeof number,balance) && !strcmp(number,"000456"),"second user activates their own six-digit SIM");
    BV4_Command(0,"/mm");BV4_Dialog(0,gMenuDialog[0],1,20,"");
    Check(gPhoneIntent[0][piAction]==pMenu && strfind(qDialogTitle[0],"00123")>=0,"phone menu accessed from existing player menu with the owned number");

    BVPhone_Command(0,"/phone topup 100");dialog=qDialog[0];gAuthEpoch[0]++;
    BVPhone_Dialog(0,dialog,1,0,"");
    Check(qCash[0]==4400,"old account session cannot approve a topup");
    BVPhone_Command(0,"/phone topup 100");dialog=qDialog[0];BVPhone_Dialog(0,dialog,1,0,"");BVPhone_Dialog(0,dialog,1,0,"");
    Check(qCash[0]==4300 && BVPhone_Active(0,number,sizeof number,balance) && balance==100 &&
          Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='phone_topup'")==1,"balance, cash and ledger change once at confirmation");

    qConnected[1]=false;BVPhone_Command(0,"/sms 000456 Секретная_Проверка");qConnected[1]=true;
    Check(BVPhone_Active(0,number,sizeof number,balance) && balance==95 && Scalar("SELECT count(*) AS value FROM phone_sms")==1,"offline SMS persisted once with the declared in-game fee");
    BVPhone_Command(0,"/phone inbox");
    Check(strfind(qDialogBody[0],"Секретная_Проверка")==-1,"sender cannot see another inbox");
    BVPhone_Command(1,"/phone inbox");
    Check(strfind(qDialogBody[1],"От 00123: Секретная_Проверка")>=0,"only recipient reads its stored SMS");
    Check(Scalar("SELECT count(*) AS value FROM audit WHERE kind LIKE 'phone_sms%'")==0,"SMS payload is not copied to the admin audit");

    BVPhone_Command(0,"/phone call 000456");
    Check(gPhoneCall[0][pcPhase]==BV_PHONE_DIALING && gPhoneCall[1][pcPhase]==BV_PHONE_RINGING,"call rings independently of SMS");
    BVPhone_Command(1,"/phone answer");BVPhone_Command(1,"/phone answer");
    Check(gPhoneCall[0][pcPhase]==BV_PHONE_CONNECTED && gPhoneCall[1][pcPhase]==BV_PHONE_CONNECTED &&
          BVPhone_Active(0,number,sizeof number,balance) && balance==85,"answered call charges only once");
    gPhoneNextText[0]=0;new seen=qSCount[2];
    BVPhone_Command(0,"/pchat Личный_Разговор");
    Check(strfind(qSLast[1],"Личный_Разговор")>=0 && qSCount[2]==seen,"connected call text only reaches its counterpart and sender");
    BVPhone_Command(1,"/phone eject");
    Check(!gPhoneCall[0][pcPhase] && !gPhoneCall[1][pcPhase] && !BVPhone_Active(1,number,sizeof number,balance) &&
          BVStage_Qty(second,BV_ITEM_SIM)==1,"eject ends call without losing the SIM item");
    BVPhone_Command(1,"/phone insert");
    gPhoneNextRing[0]=0;BVPhone_Command(0,"/phone call 000456");gPhoneCall[1][pcUntil]=gettime();
    BVPhone_Pulse(1,gettime());
    Check(!gPhoneCall[0][pcPhase] && !gPhoneCall[1][pcPhase] && BVPhone_Active(0,number,sizeof number,balance) &&
          balance==85,"unanswered call expires without any charge");
    BVPhone_Command(1,"/phone eject");
    Check(BVPhone_Sim(second,number,sizeof number,balance,inserted) && !inserted && BVStage_Qty(second,BV_ITEM_SIM)==1,"second SIM remains in inventory without being inserted before restart");
    // Restore the shared fixture wallets without clearing the phone rows or receipts under restart test.
    format(query,sizeof query,"UPDATE accounts SET cash=CASE id WHEN %d THEN %d ELSE %d END WHERE id IN(%d,%d)",first,priorFirst,priorSecond,first,second);
    Check(BV_SQL(query) && BVStage_RefreshWallet(0) && BVStage_RefreshWallet(1) &&
          qCash[0]==priorFirst && qCash[1]==priorSecond,"phone fixture restores previously tested wallets");
    BVStaff_Close(1);
}
