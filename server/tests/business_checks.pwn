stock QBusiness() {
    new Float:old0[3],Float:old1[3],oldPacket0=gLastPacket[0],oldPacket1=gLastPacket[1];
    GetPlayerPos(0,old0[0],old0[1],old0[2]);GetPlayerPos(1,old1[0],old1[1],old1[2]);
    QPos(0,250.0,281.0,10.0);QPos(1,250.0,281.0,10.0);
    gLastPacket[0]=gettime();gLastPacket[1]=gettime();
    new initial0=qCash[0],initial1=qCash[1],buyer=gA[1][aID],query[360],cmd[130],dialog;
    Check(Scalar("SELECT count(*) AS value FROM business_listings")==0 &&
        Scalar("SELECT count(*) AS value FROM business_ownership")==0,"business storage seeds no unauthorised stores or owners");
    Check(BVStaff_Unlock(1),"founder unlocks business configuration");
    new store=BVMarker_Draft(1,2,"Тестовый 24/7");
    Check(store>BV_MARKER_OFFSET && !BVBusiness_SetListing(1,store,1,65,10,"До публикации") &&
        !BVBusiness_SetListing(1,1001,1,65,10,"Дом не является бизнесом"),"unpublished and non-business marks cannot be configured");
    Check(BVMarker_Review(1,store) && BVMarker_Change(1,store,true,"Проверили магазин"),"test publishes exact store mark");
    Check(!BVBusiness_Quote(0,store) && !BVBusiness_IsServiceNear(0,BV_BUSINESS_247),"an unconfigured published mark isn't commerce");
    format(cmd,sizeof cmd,"/business set %d 247 65 10 Тест магазина",store);
    BVBusiness_Command(0,cmd);
    Check(!BVBusiness_Quote(0,store),"plain player cannot configure listing by command");
    BVBusiness_Command(1,cmd);
    Check(BVBusiness_IsServiceNear(0,BV_BUSINESS_247) && !BVBusiness_IsServiceNear(0,BV_BUSINESS_FUEL),
        "founder config enables exactly the selected service");
    Check(!BVBusiness_SetListing(1,store,2,65,10,"Хлеб не бензин") &&
        !BVBusiness_SetListing(1,store,1,1000000001,10,"Выше лимита"),"category and explicit configured price validated");
    BVBusiness_Command(1,"/business");
    dialog=qDialog[1];Check(gBizIntent[1][biAction]==bizOffers && gBizRowCount[1]==1 && gBizRows[1][0]==store,
        "purchase catalogue selects stable published ID");
    BVBusiness_Dialog(1,dialog,1,0);
    dialog=qDialog[1];Check(gBizIntent[1][biAction]==bizBuy && qCash[1]==initial1,"offer selection does not charge before confirmation");
    BVBusiness_Dialog(1,dialog,0,0);BVBusiness_Dialog(1,dialog,1,0);
    Check(qCash[1]==initial1 && Scalar("SELECT count(*) AS value FROM business_ownership")==0,"cancel consumes purchase confirmation");
    format(cmd,sizeof cmd,"/business buy %d",store);
    BVBusiness_Command(1,cmd);dialog=qDialog[1];
    Check(BVBusiness_SetListing(1,store,1,66,10,"Изменили цену"),"founder updates price and revision");
    BVBusiness_Dialog(1,dialog,1,0);
    Check(qCash[1]==initial1 && Scalar("SELECT count(*) AS value FROM business_ownership")==0,"stale purchase does not charge new price");
    Check(BVBusiness_SetListing(1,store,1,initial1+1,10,"Нет наличных"),"test configures price beyond buyer funds");
    BVBusiness_Command(1,cmd);BVBusiness_Dialog(1,qDialog[1],1,0);
    Check(qCash[1]==initial1 && Scalar("SELECT count(*) AS value FROM business_ownership")==0,"insufficient cash cannot claim business");
    Check(BVBusiness_SetListing(1,store,1,65,10,"Возврат цены"),"restore price for final purchase");
    BVBusiness_Command(1,cmd);dialog=qDialog[1];
    QPos(1,250.0,305.0,10.0);BVBusiness_Dialog(1,dialog,1,0);
    Check(qCash[1]==initial1 && Scalar("SELECT count(*) AS value FROM business_ownership")==0,"moving away cancels payment");
    QPos(1,250.0,281.0,10.0);gLastPacket[1]=gettime();
    BVBusiness_Command(1,cmd);dialog=qDialog[1];new session=gA[1][aSession];
    gA[1][aSession]=session+100;BVBusiness_Dialog(1,dialog,1,0);gA[1][aSession]=session;
    Check(qCash[1]==initial1 && Scalar("SELECT count(*) AS value FROM business_ownership")==0,"recycled session cannot use confirmation");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_business_payment_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='business_buy' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"post-debit ledger failure fixture");
    BVBusiness_Command(1,cmd);BVBusiness_Dialog(1,qDialog[1],1,0);
    Check(qCash[1]==initial1 && Scalar("SELECT count(*) AS value FROM business_ownership")==0,"ledger failure rolls back debit and title");
    BV_SQL("DROP TRIGGER qa_business_payment_fail");
    gLastPacket[0]=gettime();gLastPacket[1]=gettime();BVBusiness_Command(0,cmd);new other=qDialog[0];
    BVBusiness_Command(1,cmd);dialog=qDialog[1];BVBusiness_Dialog(1,dialog,1,0);BVBusiness_Dialog(1,dialog,1,0);
    BVBusiness_Dialog(0,other,1,0);
    format(query,sizeof query,"SELECT count(*) AS value FROM business_ownership WHERE marker_seq=%d AND buyer=%d AND price_paid=65",store-BV_MARKER_OFFSET,buyer);
    Check(Scalar(query)==1 && qCash[1]==initial1-65 && qCash[0]==initial0 &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='business_buy' AND amount=-65")==1,
        "double confirmation and competing quote yield one title and debit");
    BVBusiness_Command(1,"/business mine");
    Check(gBizIntent[1][biAction]==bizOwnedList && strfind(qDialogBody[1],"Тестовый 24/7")>=0,"bought property appears in the owner menu");
    BVBusiness_Command(0,"/business mine");
    Check(gBizIntent[0][biAction]==bizNone,"other account cannot browse this account's ownership");

    BVBusiness_Command(1,"/business services");
    Check(gBizIntent[1][biAction]==bizCategories,"public directory opens categories");
    BVBusiness_Dialog(1,qDialog[1],1,0);
    Check(gBizIntent[1][biAction]==bizDirectory && gBizRowCount[1]==1 && gBizRows[1][0]==store &&
        strfind(qDialogBody[1],"Ваш бизнес")>=0,"own bought store remains visible in 24/7");
    BVBusiness_Command(0,"/business services 247");
    Check(gBizRowCount[0]==1 && strfind(qDialogBody[0],"Продан")>=0,"visitors see sold store without owner details");
    BVBusiness_Dialog(0,qDialog[0],1,0);
    new directoryRoute=qDialog[0],oldDirectoryGPS=gGPSNext[0];
    Check(gBizIntent[0][biAction]==bizPlace && gBizIntent[0][biMarker]==store &&
        strfind(qDialogBody[0],"Купить бизнес")<0,"sold store has a stable place card but no purchase row");
    BVBusiness_Dialog(0,directoryRoute,1,0);
    Check(gGPSNext[0]==store && qCash[0]==initial0,"place card sets only the selected existing marker");
    BV2_GPS(0,oldDirectoryGPS);
    BVBusiness_Command(0,"/business services 247");BVBusiness_Dialog(0,qDialog[0],1,0);directoryRoute=qDialog[0];

    // Retail remains available after property purchase. The owner buying their own item does not earn a share.
    new bread=BVStage_Qty(buyer,BV_ITEM_BREAD);
    format(cmd,sizeof cmd,"/business at %d",store);BVBusiness_Command(1,cmd);
    dialog=qDialog[1];Check(gBizIntent[1][biAction]==bizShop,"the 24/7 service is reached from a nearby business entry");
    BVBusiness_Dialog(1,dialog,1,0);dialog=qDialog[1];
    Check(gBizIntent[1][biAction]==bizBread && BVStage_Qty(buyer,BV_ITEM_BREAD)==bread &&
        qCash[1]==initial1-65,"selecting bread opens separate confirmation");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_business_audit_fail BEFORE INSERT ON audit WHEN NEW.kind='business_bread_bought' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"retail late audit failure fixture");
    BVBusiness_Dialog(1,dialog,1,0);
    Check(qCash[1]==initial1-65 && BVStage_Qty(buyer,BV_ITEM_BREAD)==bread &&
        Scalar("SELECT count(*) AS value FROM business_retail_receipts")==0,"retail audit failure rolls back receipt, cash and item");
    BV_SQL("DROP TRIGGER qa_business_audit_fail");
    format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,100) ON CONFLICT(account_id,item_id) DO UPDATE SET qty=100",buyer,BV_ITEM_BREAD);
    Check(BV_SQL(query),"test seeds full bread stack");
    BVBusiness_Command(1,cmd);BVBusiness_Dialog(1,qDialog[1],1,0);BVBusiness_Dialog(1,qDialog[1],1,0);
    Check(qCash[1]==initial1-65 && BVStage_Qty(buyer,BV_ITEM_BREAD)==100 &&
        Scalar("SELECT count(*) AS value FROM business_retail_receipts")==0,"cap rejects purchase without adding a receipt");
    if(bread==0)format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d",buyer,BV_ITEM_BREAD);
    else format(query,sizeof query,"UPDATE inventory SET qty=%d WHERE account_id=%d AND item_id=%d",bread,buyer,BV_ITEM_BREAD);
    BV_SQL(query);gLastPacket[1]=gettime();
    BVBusiness_Command(1,cmd);BVBusiness_Dialog(1,qDialog[1],1,0);dialog=qDialog[1];
    BVBusiness_Dialog(1,dialog,1,0);BVBusiness_Dialog(1,dialog,1,0);
    Check(qCash[1]==initial1-75 && BVStage_Qty(buyer,BV_ITEM_BREAD)==bread+1 &&
        Scalar("SELECT count(*) AS value FROM business_retail_receipts")==1 &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='business_bread' AND amount=-10")==1,
        "one 24/7 purchase grants exactly one inventory item and charges once");
    new unchangedFinance,unchangedLifetime;
    Check(BVBusiness_FinanceRead(store,buyer,unchangedFinance,unchangedLifetime) && !unchangedFinance && !unchangedLifetime,
        "owner's own purchase pays retail price without producing cashdesk income");

    BVBusiness_Command(1,cmd);BVBusiness_Dialog(1,qDialog[1],1,0);dialog=qDialog[1];
    Check(BVMarker_Review(1,store) && BVMarker_Change(1,store,false,"Метка магазина закрыта"),"founder archives bought location");
    BVBusiness_Dialog(1,dialog,1,0);
    Check(qCash[1]==initial1-75 && !BVBusiness_IsServiceNear(1,BV_BUSINESS_247) &&
        Scalar("SELECT count(*) AS value FROM business_ownership")==1,"archiving blocks stale retail but retains title");

    BVBusiness_Dialog(0,directoryRoute,1,0);
    Check(gGPSNext[0]==oldDirectoryGPS && qCash[0]==initial0,"archived store invalidates previously displayed GPS action");
    BVBusiness_Command(0,"/business services 247");
    Check(gBizRowCount[0]==0 && strfind(qDialogBody[0],"нет настроенных точек")>=0,"archive and unconfigured commerce are excluded from public directory");

    new fuel=BVMarker_Draft(1,2,"Тестовая АЗС");
    Check(BVMarker_Review(1,fuel) && BVMarker_Change(1,fuel,true,"Проверили станцию") &&
        BVBusiness_SetListing(1,fuel,2,90,0,"Продажа АЗС"),"station also becomes purchasable");
    gLastPacket[1]=gettime();
    format(cmd,sizeof cmd,"/business at %d",fuel);BVBusiness_Command(1,cmd);
    Check(strfind(qDialogTitle[1],"АЗС")>=0 && strfind(qDialogBody[1],"/fuel")>=0,
        "station shows its own honest service status and not 24/7 products");
    new clothes=BVMarker_Draft(1,2,"Тестовая одежда");
    Check(BVMarker_Review(1,clothes) && BVMarker_Change(1,clothes,true,"Проверили одежду") &&
        BVBusiness_SetListing(1,clothes,3,95,0,"Продажа одежды"),"clothing shop can have a verified listing too");
    format(cmd,sizeof cmd,"/business at %d",clothes);BVBusiness_Command(1,cmd);
    Check(strfind(qDialogTitle[1],"Магазин одежды")>=0 && strfind(qDialogBody[1],"Товары пока не выставлены")>=0,
        "clothes shop is not presented as working retail before assets and stock are configured");
    BVBusiness_Command(1,"/business");
    Check(gBizRowCount[1]==2 && gBizRows[1][0]==fuel && gBizRows[1][1]==clothes,"offers exclude archived owned shop and show different categories");
    Check(BVBusiness_SetListing(1,fuel,BV_BUSINESS_FUEL,0,0,"Не продаём станцию"),"station property sale temporarily disabled");
    BVBusiness_Command(0,"/business services fuel");
    Check(gBizRowCount[0]==1 && gBizRows[0][0]==fuel && strfind(qDialogBody[0],"Не продаётся")>=0,
        "configured station remains public after property sale switches off");
    BVBusiness_Dialog(0,qDialog[0],1,0);
    Check(strfind(qDialogBody[0],"Заправка пока недоступна")>=0,"unpriced station card does not promise fuel sale");
    Check(BVBusiness_SetListing(1,fuel,BV_BUSINESS_FUEL,90,0,"Вернули цену"),"restore station fixture for fuel checks");
    BVBusiness_Command(0,"/business services clothes");
    Check(gBizRowCount[0]==1 && gBizRows[0][0]==clothes,"clothes category does not include station or archived shop");
    BVBusiness_Reset(0);BVBusiness_Reset(1);BVStaff_Close(1);
    QPos(0,old0[0],old0[1],old0[2]);QPos(1,old1[0],old1[1],old1[2]);
    gLastPacket[0]=oldPacket0;gLastPacket[1]=oldPacket1;
}
