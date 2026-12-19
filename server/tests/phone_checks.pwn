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
stock QPhoneOpenReply(playerid) {
    BVPhone_Command(playerid,"/phone inbox");
    BVPhone_Dialog(playerid,qDialog[playerid],1,0,"");
    BVPhone_Dialog(playerid,qDialog[playerid],1,0,"");
    return qDialog[playerid];
}
stock QPhoneReply(first,second) {
    new query[300],number[7],balance,compose,unused[82],epoch;
    format(query,sizeof query,"UPDATE phone_sims SET balance=15 WHERE account_id=%d",second);
    Check(BV_SQL(query),"seed a real SMS fee on the reply SIM");
    compose=QPhoneOpenReply(1);
    Check(gPhoneIntent[1][piAction]==pInboxReply && qDialogStyle[1]==_:DIALOG_STYLE_INPUT &&
          strfind(qDialogBody[1],"Кому: 00123")>=0 && BVPhone_Active(1,number,sizeof number,balance) && balance==15,
          "Reply uses the exact number with leading zeros and opening it does not debit");
    BVPhone_Dialog(1,compose,0,0,"cancel is not a send");
    Check(gPhoneIntent[1][piAction]==pInboxRead && strfind(qDialogBody[1],"Секретная_Проверка")>=0,
          "Cancel returns to the exact source SMS without sending");
    BVPhone_Dialog(1,qDialog[1],0,0,"");
    Check(gPhoneIntent[1][piAction]==pInboxList,"secondary button in message detail returns to the list");

    compose=QPhoneOpenReply(1);
    for(new i=0;i<81;i++)unused[i]='a';
    BVPhone_Dialog(1,compose,1,0,unused);
    compose=QPhoneOpenReply(1);BVPhone_Dialog(1,compose,1,0,"   ");
    Check(BVPhone_Active(1,number,sizeof number,balance) && balance==15 &&
          Scalar("SELECT count(*) AS value FROM phone_sms")==1,"empty and overlong SMS replies debit nothing");
    compose=QPhoneOpenReply(1);epoch=gAuthEpoch[1];gAuthEpoch[1]++;
    BVPhone_Dialog(1,compose,1,0,"wrong session");gAuthEpoch[1]=epoch;
    Check(!gPhoneIntent[1][piDialog] && Scalar("SELECT count(*) AS value FROM phone_sms")==1,"wrong auth epoch consumes intent without sending");
    compose=QPhoneOpenReply(1);gPhoneIntent[1][piUntil]=gettime();
    BVPhone_Dialog(1,compose,1,0,"expired draft");
    Check(!gPhoneIntent[1][piDialog] && Scalar("SELECT count(*) AS value FROM phone_sms")==1,"expired draft does not send");
    compose=QPhoneOpenReply(1);BVPhone_Command(1,"/phone eject");
    BVPhone_Dialog(1,compose,1,0,"SIM absent");BVPhone_Command(1,"/phone insert");
    Check(BVPhone_Active(1,number,sizeof number,balance) && balance==15 && Scalar("SELECT count(*) AS value FROM phone_sms")==1,
          "removing SIM before pressing Send does not charge or send");

    format(query,sizeof query,"INSERT INTO phone_sms(sender,recipient,body_hex,created_at) VALUES(%d,%d,'726574656e74696f6e',1704067200)",first,second);
    Check(BV_SQL(query),"seed one source row that can expire during a draft");
    compose=QPhoneOpenReply(1);
    Check(gPhoneIntent[1][piAction]==pInboxReply && BV_SQL("DELETE FROM phone_sms WHERE created_at=1704067200"),
          "drop exact retained source while its valid reply draft is open");
    BVPhone_Dialog(1,compose,1,0,"source expired");
    Check(BVPhone_Active(1,number,sizeof number,balance) && balance==15 && Scalar("SELECT count(*) AS value FROM phone_sms")==1,
          "removed source cannot be replaced by another incoming SMS from the same number");
    format(query,sizeof query,"INSERT INTO account_moderation(account_id,kind,issuer,reason_hex,created_at,expires_at) VALUES(%d,1,%d,'666978747572652d7265706c79',%d,%d)",
        second,first,gettime(),gettime()+60);
    gPhoneNextText[1]=0;
    Check(BV_SQL(query) && BVMod_Muted(1),"seed the existing real SMS moderation gate");
    compose=QPhoneOpenReply(1);BVPhone_Dialog(1,compose,1,0,"muted");
    Check(BVPhone_Active(1,number,sizeof number,balance) && balance==15 && Scalar("SELECT count(*) AS value FROM phone_sms")==1,
          "Reply uses the existing mute gate and makes no debit");
    Check(BV_SQL("DELETE FROM account_moderation WHERE reason_hex='666978747572652d7265706c79'"),"restore synthetic moderation state");

    compose=QPhoneOpenReply(1);qConnected[0]=false;
    BVPhone_Dialog(1,compose,1,0,"Ответ без номера");BVPhone_Dialog(1,compose,1,0,"replay");qConnected[0]=true;
    Check(BVPhone_Active(1,number,sizeof number,balance) && balance==10 && Scalar("SELECT count(*) AS value FROM phone_sms")==2,
          "explicit Send for an offline recipient stores exactly one reply and charges one fee despite replay");
    compose=QPhoneOpenReply(1);BVPhone_Dialog(1,compose,1,0,"rapid second reply");
    Check(BVPhone_Active(1,number,sizeof number,balance) && balance==10 && Scalar("SELECT count(*) AS value FROM phone_sms")==2,
          "Reply uses the existing SMS cooldown even if a fresh dialog is opened");
    BVPhone_Command(0,"/phone inbox");BVPhone_Dialog(0,qDialog[0],1,0,"");
    Check(strfind(qDialogBody[0],"От 000456")>=0 && strfind(qDialogBody[0],"Ответ без номера")>=0 &&
          Scalar("SELECT count(*) AS value FROM audit WHERE kind LIKE 'phone_sms%'")==0,
          "intended recipient alone receives the real reply with the sender's unchanged six digits");
    format(query,sizeof query,"DELETE FROM phone_sms WHERE sender=%d AND recipient=%d",second,first);
    Check(BV_SQL(query),"clear only synthetic reply traffic before restart");
    format(query,sizeof query,"UPDATE phone_sims SET balance=0 WHERE account_id=%d",second);
    Check(BV_SQL(query),"restore original SIM funds for shared restart fixture");
}
stock QPhoneInbox(first,second) {
    new query[300],line[24],hex[48],list,detail,anchor,id,session,number[7],previous,after;
    Check(BVPhone_Active(0,number,sizeof number,previous) && previous==95,"inbox fixture starts after one real offline SMS");
    BVPhone_Command(0,"/phone inbox");
    Check(strfind(qDialogBody[0],"Входящих нет.")>=0,"only the recipient sees the inbox row");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];
    Check(qDialogStyle[1]==_:DIALOG_STYLE_LIST && strfind(qDialogBody[1],"От 00123")>=0 &&
          strfind(qDialogBody[1],"Секретная_Проверка")<0 && strfind(qDialogTitle[1],"1/1")>=0,
          "inbox is a dated list and hides text until the row is opened");
    BVPhone_Dialog(0,list,1,0,"");BVPhone_Dialog(1,list,1,0,"");detail=qDialog[1];
    Check(qDialogStyle[1]==_:DIALOG_STYLE_MSGBOX && strfind(qDialogBody[1],"Секретная_Проверка")>=0,
          "only the recipient can select their persisted SMS by its displayed row");
    BVPhone_Dialog(1,list,1,0,"");
    Check(qDialog[1]==detail && gPhoneIntent[1][piAction]==pInboxRead,"consumed inbox list cannot be replayed");

    for(new i=1;i<=18;i++){
        format(line,sizeof line,"fixture-sms-%02d",i);BV_Hex(line,hex,sizeof hex);
        format(query,sizeof query,"INSERT INTO phone_sms(sender,recipient,body_hex,created_at) VALUES(%d,%d,'%s',1704067200)",first,second,hex);
        if(!BV_SQL(query)){Check(false,"seed paginated private inbox");return;}
    }
    // A new delivery during browsing must not move selection or shift the traversed page boundary.
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];anchor=gPhoneInboxAnchor[1];id=gPhoneInboxRows[1][0];
    Check(strfind(qDialogTitle[1],"1/4")>=0 && strfind(qDialogBody[1],"01.01.2024 00:00")>=0 &&
          gPhoneInboxRows[1][5]==BV_PHONE_INBOX_OLDER && gPhoneInboxRows[1][6]==0,
          "newest page shows UTC time, five messages and only older navigation");
    format(query,sizeof query,"INSERT INTO phone_sms(sender,recipient,body_hex,created_at) VALUES(%d,%d,'6e65772d6172726976616c',1704067200)",first,second);
    Check(BV_SQL(query) && Scalar("SELECT count(*) AS value FROM phone_sms")==20,"new delivery reaches existing retention cap");
    BVPhone_Dialog(1,list,1,0,"");
    Check(strfind(qDialogBody[1],"fixture-sms-18")>=0 && strfind(qDialogBody[1],"new-arrival")<0,
          "new arrival does not replace selected SMS in the current list");
    BVPhone_Dialog(1,qDialog[1],0,0,"");
    Check(gPhoneInboxAnchor[1]==anchor && gPhoneInboxRows[1][0]==id && strfind(qDialogTitle[1],"1/4")>=0,"detail Back returns to the same snapshot");
    BVPhone_Dialog(1,qDialog[1],1,5,""); // older
    Check(strfind(qDialogTitle[1],"2/4")>=0 && gPhoneInboxRows[1][5]==BV_PHONE_INBOX_NEWER &&
          gPhoneInboxRows[1][6]==BV_PHONE_INBOX_OLDER,"middle page exposes both directions");
    BVPhone_Dialog(1,qDialog[1],1,5,""); // newer
    Check(strfind(qDialogTitle[1],"1/4")>=0 && gPhoneInboxRows[1][0]==id,"newer returns to first anchored page without shifting");
    BVPhone_Dialog(1,qDialog[1],1,5,"");
    BVPhone_Dialog(1,qDialog[1],1,6,"");
    BVPhone_Dialog(1,qDialog[1],1,6,"");
    Check(strfind(qDialogTitle[1],"4/4")>=0 && gPhoneInboxRows[1][4]==BV_PHONE_INBOX_NEWER &&
          gPhoneInboxRows[1][5]==0,"last page exposes the oldest four retained messages and only newer navigation");
    BVPhone_Dialog(1,qDialog[1],1,3,"");
    Check(strfind(qDialogBody[1],"Секретная_Проверка")>=0,"the oldest retained SMS is now readable");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];
    Check(gPhoneInboxAnchor[1]>anchor,"reopening the inbox sees the newly delivered twentieth message");
    BVPhone_Dialog(1,list,1,0,"");
    Check(strfind(qDialogBody[1],"new-arrival")>=0,"new delivery appears at the top only after refresh");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];session=gA[1][aSession];gA[1][aSession]++;
    BVPhone_Dialog(1,list,1,0,"");gA[1][aSession]=session;
    Check(!gPhoneIntent[1][piDialog] && strfind(qDialogBody[1],"new-arrival")<0,"different session cannot open a previously displayed item");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];gA[1][aID]=first;
    BVPhone_Dialog(1,list,1,0,"");gA[1][aID]=second;
    Check(!gPhoneIntent[1][piDialog] && strfind(qDialogBody[1],"new-arrival")<0,"different account cannot use an inbox intent");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];gPhoneIntent[1][piUntil]=gettime();
    BVPhone_Dialog(1,list,1,0,"");
    Check(!gPhoneIntent[1][piDialog] && strfind(qDialogBody[1],"new-arrival")<0,"expired intent exposes no message");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];
    BVPhone_Dialog(1,list,1,99,"");
    Check(!gPhoneIntent[1][piDialog] && strfind(qDialogBody[1],"new-arrival")<0,"out-of-range list selection opens nothing");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];
    BVPhone_Command(1,"/phone eject");BVPhone_Dialog(1,list,1,0,"");
    Check(!gPhoneIntent[1][piDialog] && strfind(qDialogBody[1],"new-arrival")<0,"SIM removal blocks reading an already displayed row");
    BVPhone_Command(1,"/phone insert");
    Check(BVPhone_Active(0,number,sizeof number,after) && after==previous &&
          BVPhone_Active(1,number,sizeof number,after) && after==0 &&
          Scalar("SELECT count(*) AS value FROM phone_sms")==20 &&
          Scalar("SELECT count(*) AS value FROM audit WHERE kind LIKE 'phone_sms%'")==0,
          "browsing does not charge, delete or log message content");
    BVPhone_Command(1,"/phone inbox");list=qDialog[1];id=gPhoneInboxRows[1][0];
    format(query,sizeof query,"DELETE FROM phone_sms WHERE id=%d AND created_at=1704067200",id);
    Check(BV_SQL(query),"simulate older row dropping out of retention after a list is open");
    BVPhone_Dialog(1,list,1,0,"");
    Check(gPhoneIntent[1][piAction]==pInboxList && strfind(qDialogBody[1],"fixture-sms-18")<0,
          "expired row refreshes safely instead of substituting another message");
    // Keep the original live-send SMS and the other Stage fixture restart expectations.
    Check(BV_SQL("DELETE FROM phone_sms WHERE created_at=1704067200"),"clean only synthetic pagination rows");
    QPhoneReply(first,second);
}
stock QPhoneShopAt(playerid,markerID) {
    new command[48];format(command,sizeof command,"/business at %d",markerID);
    BVBusiness_Command(playerid,command);
    BVBusiness_Dialog(playerid,qDialog[playerid],1,1);
    return qDialog[playerid];
}
stock QPhoneFixtureStore(playerid,const name[]) {
    new markerID=BVMarker_Draft(playerid,2,name);
    if(markerID<=BV_MARKER_OFFSET || !BVMarker_Review(playerid,markerID) ||
       !BVMarker_Change(playerid,markerID,true,"Телефонная проверка") ||
       !BVBusiness_SetListing(playerid,markerID,BV_BUSINESS_247,501,0,"Проверка магазина"))return 0;
    return markerID;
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
    Check(gPhoneIntent[0][piAction]==pShop && gPhoneIntent[0][piMarker]==store,"direct 24/7 row retains the exact shop ID");
    format(query,sizeof query,"UPDATE accounts SET cash=5000 WHERE id IN(%d,%d)",first,second);BV_SQL(query);
    BVPhone_Wallet(0,5000);BVPhone_Wallet(1,5000);
    Check(!BVPhone_Number("0123") && !BVPhone_Number("1234567") && !BVPhone_Number("00a12") &&
          !BVPhone_Number("номер") && BVPhone_Number("00123") && BVPhone_Number("000456"),"numbers accept only exact ASCII 5/6 digits");
    QPos(1,326.0,380.0,10.0);gLastPacket[1]=gettime();
    new nearby=QPhoneFixtureStore(1,"Соседний магазин"),archive=QPhoneFixtureStore(1,"Точка на закрытие");
    Check(nearby>store && archive>nearby,"two reviewed 24/7 locations overlap the initial phone shop");
    format(query,sizeof query,"INSERT INTO business_ownership(marker_seq,buyer,price_paid,purchased_at) VALUES(%d,%d,1,%d)",nearby-BV_MARKER_OFFSET,second,gettime());
    Check(BV_SQL(query),"synthetic controlled 24/7 has an owner");
    QPos(0,323.0,380.0,10.0);gLastPacket[0]=gettime();
    BVPhone_Command(0,"/simshop");
    Check(gPhoneIntent[0][piMarker]==store,"nearby command picks the lower ID when live shops are equidistant");
    QPos(0,325.0,380.0,10.0);gLastPacket[0]=gettime();
    BVPhone_Command(0,"/simshop");
    Check(gPhoneIntent[0][piMarker]==nearby,"nearby command prefers the closest shop, then the lower ID");
    QPos(0,320.0,380.0,10.0);gLastPacket[0]=gettime();
    BVPhone_Dialog(0,QPhoneShopAt(0,archive),1,0,"");dialog=qDialog[0];
    Check(gPhoneIntent[0][piAction]==pBuyPhone && gPhoneIntent[0][piMarker]==archive,
          "explicit route quotes the specified shop instead of the closest shop");
    Check(BVMarker_Review(1,archive) && BVMarker_Change(1,archive,false,"Закрыли соседнюю точку"),"archive a selected quote after opening");
    BVPhone_Dialog(0,dialog,1,0,"");
    Check(qCash[0]==5000 && !BVStage_Qty(first,BV_ITEM_PHONE) && Scalar("SELECT count(*) AS value FROM phone_cash_ops")==0,
          "archived selected shop cannot fall back to another live 24/7");
    BVPhone_Dialog(0,QPhoneShopAt(0,nearby),1,1,"");dialog=qDialog[0];
    Check(gPhoneIntent[0][piAction]==pChooseNumber && gPhoneIntent[0][piMarker]==nearby,"number entry keeps the selected shop");
    BVPhone_Dialog(0,dialog,1,0,"00123");dialog=qDialog[0];
    Check(BVBusiness_SetListing(1,nearby,BV_BUSINESS_247,502,0,"Изменили настройки"),"change listing revision after confirmation displays");
    BVPhone_Dialog(0,dialog,1,0,"");
    Check(qCash[0]==5000 && !BVStage_Qty(first,BV_ITEM_SIM) && Scalar("SELECT count(*) AS value FROM phone_cash_ops")==0,
          "revised listing invalidates its displayed SIM quote without purchase");
    BVPhone_Dialog(0,QPhoneShopAt(0,nearby),1,1,"");
    BVPhone_Dialog(0,qDialog[0],1,0,"00123");dialog=qDialog[0];
    QPos(1,320.0,380.0,10.0);gLastPacket[1]=gettime();
    Check(gPhoneIntent[0][piAction]==pBuySim && qCash[0]==5000,"show number confirmation without charge");
    BVPhone_Dialog(0,dialog,1,0,"");BVPhone_Dialog(0,dialog,1,0,"");
    Check(BVStage_Qty(first,BV_ITEM_SIM)==1 && qCash[0]==4900 && BVPhone_Sim(first,number,sizeof number,balance,inserted) &&
          !strcmp(number,"00123") && !inserted && !balance,"one confirmed SIM item and leading zeroes persist once");
    format(query,sizeof query,"SELECT count(*) AS value FROM business_income_receipts r JOIN phone_cash_ops p ON p.id=r.source_id WHERE r.marker_seq=%d AND r.kind=5 AND r.buyer_account=%d AND r.owner_account=%d AND r.gross=100 AND r.credit=10 AND p.kind=2 AND p.amount=100",nearby-BV_MARKER_OFFSET,first,second);
    Check(Scalar(query)==1,"only the explicitly chosen SIM shop gets its share, keyed by the successful cash receipt");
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
    QPos(0,325.0,380.0,10.0);gLastPacket[0]=gettime();
    Check(BV_SQL("CREATE TEMP TRIGGER qa_phone_finance_fail BEFORE INSERT ON business_income_receipts WHEN NEW.kind=4 BEGIN SELECT RAISE(ABORT,'fixture'); END"),
          "seed income insertion failure after phone wallet debit inside transaction");
    dialog=QPhoneShopDevice(0);BVPhone_Dialog(0,dialog,1,0,"");
    Check(qCash[0]==4900 && !BVStage_Qty(first,BV_ITEM_PHONE) && Scalar("SELECT count(*) AS value FROM phone_cash_ops")==2 &&
          Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind=4")==0,
          "failed finance credit atomically rolls back phone purchase, inventory and cash receipt");
    BV_SQL("DROP TRIGGER qa_phone_finance_fail");
    dialog=QPhoneShopDevice(0);BVPhone_Dialog(0,dialog,1,0,"");BVPhone_Dialog(0,dialog,1,0,"");
    dialog=QPhoneShopDevice(1);BVPhone_Dialog(1,dialog,1,0,"");
    Check(qCash[0]==4400 && qCash[1]==4400 && BVStage_Qty(first,BV_ITEM_PHONE)==1 && BVStage_Qty(second,BV_ITEM_PHONE)==1,
        "both purchase their own devices exactly once");
    format(query,sizeof query,"SELECT count(*) AS value FROM business_income_receipts r JOIN phone_cash_ops p ON p.id=r.source_id WHERE r.marker_seq=%d AND r.kind=4 AND r.buyer_account=%d AND r.owner_account=%d AND r.gross=500 AND r.credit=50 AND p.kind=1 AND p.amount=500",nearby-BV_MARKER_OFFSET,first,second);
    Check(Scalar(query)==1 && Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind IN(4,5)")==2,
          "nearest owned shop receives one phone share; the unowned shop and replays do not credit any owner");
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

    QContacts(first,second);
    BVPhone_Command(1,"/phone");
    Check(strfind(qDialogBody[1],"Магазин 24/7\nНе беспокоить: выкл.")>=0,"DND is appended after all existing phone menu rows");
    BVPhone_Dialog(1,qDialog[1],1,10,"");
    Check(gPhoneDnd[1] && strfind(qDialogBody[1],"Не беспокоить: вкл.")>=0,"phone menu enables and displays current session DND");
    BVPhone_Command(1,"/phone dnd on");BVPhone_Command(1,"/phone dnd off extra");
    Check(gPhoneDnd[1],"explicit on is idempotent and malformed options do not change DND");
    new beforeRing=qSCount[1],missingNumberResult[145];
    gPhoneNextRing[0]=0;BVPhone_Command(0,"/phone call 99999");
    format(missingNumberResult,sizeof missingNumberResult,"%s",qSLast[0]);
    gPhoneNextRing[0]=0;BVPhone_Command(0,"/phone call 000456");
    Check(qSCount[1]==beforeRing && !strcmp(qSLast[0],missingNumberResult) &&
          !gPhoneCall[0][pcPhase] && !gPhoneCall[1][pcPhase] &&
          BVPhone_Active(0,number,sizeof number,balance) && balance==100,
          "DND does not ring or charge and reports exactly the same result as a missing number");

    BVPhone_Command(0,"/sms 000456 Секретная_Проверка");
    Check(BVPhone_Active(0,number,sizeof number,balance) && balance==95 && Scalar("SELECT count(*) AS value FROM phone_sms")==1 &&
          qSCount[1]==beforeRing+1 && strfind(qSLast[1],"Новое игровое SMS")>=0,
          "DND does not block online SMS notifications, receipt or the regular SMS fee");
    QPhoneInbox(first,second);

    BVPhone_Command(1,"/phone dnd off");
    Check(!gPhoneDnd[1],"explicit off re-enables incoming calls in the same session");
    gPhoneNextRing[0]=0;BVPhone_Command(0,"/phone call 000456");
    Check(gPhoneCall[0][pcPhase]==BV_PHONE_DIALING && gPhoneCall[1][pcPhase]==BV_PHONE_RINGING,"call rings independently of SMS");
    BVPhone_Command(1,"/phone answer");BVPhone_Command(1,"/phone answer");
    Check(gPhoneCall[0][pcPhase]==BV_PHONE_CONNECTED && gPhoneCall[1][pcPhase]==BV_PHONE_CONNECTED &&
          BVPhone_Active(0,number,sizeof number,balance) && balance==85,"answered call charges only once");
    BVPhone_Command(1,"/phone dnd");
    Check(gPhoneDnd[1] && gPhoneCall[0][pcPhase]==BV_PHONE_CONNECTED && gPhoneCall[1][pcPhase]==BV_PHONE_CONNECTED,
          "DND toggled during an accepted call leaves that call active");
    gPhoneNextText[0]=0;new seen=qSCount[2];
    BVPhone_Command(0,"/pchat Личный_Разговор");
    Check(strfind(qSLast[1],"Личный_Разговор")>=0 && qSCount[2]==seen,"connected call text only reaches its counterpart and sender");
    BVPhone_Command(1,"/phone eject");
    Check(!gPhoneCall[0][pcPhase] && !gPhoneCall[1][pcPhase] && !BVPhone_Active(1,number,sizeof number,balance) &&
          BVStage_Qty(second,BV_ITEM_SIM)==1,"eject ends call without losing the SIM item");
    BVPhone_Command(1,"/phone insert");
    Check(gPhoneDnd[1],"DND belongs to the current account session, not a SIM insertion");
    BVPhone_Reset(1);
    Check(!gPhoneDnd[1],"the shared login and disconnect hook clears DND for a new session");
    gPhoneNextRing[0]=0;BVPhone_Command(0,"/phone call 000456");gPhoneCall[1][pcUntil]=gettime();
    BVPhone_Pulse(1,gettime());
    Check(!gPhoneCall[0][pcPhase] && !gPhoneCall[1][pcPhase] && BVPhone_Active(0,number,sizeof number,balance) &&
          balance==85,"unanswered call expires without any charge");
    QMissedCalls(first,second);
    BVPhone_Command(1,"/phone eject");
    Check(BVPhone_Sim(second,number,sizeof number,balance,inserted) && !inserted && BVStage_Qty(second,BV_ITEM_SIM)==1,"second SIM remains in inventory without being inserted before restart");
    Check(Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind IN(4,5)")==2,
          "topups, SMS and call fees are not attributed to the 24/7 shop");
    // Restore the shared fixture wallets without clearing the phone rows or receipts under restart test.
    format(query,sizeof query,"UPDATE accounts SET cash=CASE id WHEN %d THEN %d ELSE %d END WHERE id IN(%d,%d)",first,priorFirst,priorSecond,first,second);
    Check(BV_SQL(query) && BVStage_RefreshWallet(0) && BVStage_RefreshWallet(1) &&
          qCash[0]==priorFirst && qCash[1]==priorSecond,"phone fixture restores previously tested wallets");
    BVStaff_Close(1);
}
