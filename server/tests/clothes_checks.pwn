stock QClothes() {
    new store=BV_MARKER_OFFSET+Scalar("SELECT marker_seq AS value FROM business_listings WHERE category=3");
    new fuel=BV_MARKER_OFFSET+Scalar("SELECT marker_seq AS value FROM business_listings WHERE category=2");
    new data[BV_MARKER_ROW],Float:old[3],oldPacket=gLastPacket[1],account=gA[1][aID],cash=qCash[1],ownerCash=qCash[0],dialog,cmd[125],q[390];
    GetPlayerPos(1,old[0],old[1],old[2]);
    Check(BVMarker_FindRow(store,data),"clothes test uses the published configured marker");
    QPos(1,data[mkX],data[mkY],data[mkZ]);gLastPacket[1]=gettime();
    Check(BVStaff_Unlock(1),"founder starts trusted clothes price session");
    Check(!BVClothes_Set(0,store,17,"Не основатель") && !BVClothes_Set(1,fuel,17,"Не магазин одежды") &&
        !BVClothes_Set(1,store,1000001,"Цена за пределом") &&
        Scalar("SELECT count(*) AS value FROM clothing_offers")==0,"prices restricted to trusted configured clothes store");
    format(cmd,sizeof cmd,"/clothesprice %d 17 Тест одежды",store);BVClothes_Command(1,cmd);
    format(cmd,sizeof cmd,"/business at %d",store);BVBusiness_Command(1,cmd);dialog=qDialog[1];
    Check(gClothesIntent[1][ciAction]==clothesSelect && strfind(qDialogBody[1],"17 руб.")>=0,"business entry opens a priced catalog");
    BVClothes_Dialog(1,dialog,1,0);dialog=qDialog[1];
    Check(gClothesIntent[1][ciAction]==clothesBuy && qCash[1]==cash && !BVClothes_Owns(account),
        "catalog selection doesn't give costume or charge before confirmation");
    Check(BVClothes_Set(1,store,18,"Изменили цену"),"price changes with revision");
    BVClothes_Dialog(1,dialog,1,0);
    Check(qCash[1]==cash && !BVClothes_Owns(account),"updated price invalidates unchanged confirmation");
    Check(BVClothes_Set(1,store,cash+1,"Нет денег"),"configure insolvent offer");
    BVBusiness_Command(1,cmd);BVClothes_Dialog(1,qDialog[1],1,0);BVClothes_Dialog(1,qDialog[1],1,0);
    Check(qCash[1]==cash && !BVClothes_Owns(account),"too little cash cannot create wardrobe entry");
    Check(BVClothes_Set(1,store,17,"Вернули тариф"),"return to configured final test price");
    format(q,sizeof q,"INSERT INTO business_ownership(marker_seq,buyer,price_paid,purchased_at) VALUES(%d,%d,95,1)",store-BV_MARKER_OFFSET,gA[0][aID]);
    Check(BV_SQL(q),"clothes fixture assigns shop to another account");

    BVBusiness_Command(1,cmd);BVClothes_Dialog(1,qDialog[1],1,0);dialog=qDialog[1];
    qWorld[1]=1;BVClothes_Dialog(1,dialog,1,0);qWorld[1]=0;
    Check(qCash[1]==cash && !BVClothes_Owns(account),"retail confirmation cannot leave configured world");
    gLastPacket[1]=gettime();BVBusiness_Command(1,cmd);BVClothes_Dialog(1,qDialog[1],1,0);dialog=qDialog[1];
    Check(BV_SQL("CREATE TEMP TRIGGER qa_clothes_ledger_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='clothes_buy' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"late ledger rollback fixture");
    BVClothes_Dialog(1,dialog,1,0);BV_SQL("DROP TRIGGER qa_clothes_ledger_fail");
    Check(!BVClothes_Owns(account) && qCash[1]==cash &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='clothes_buy'")==0,"ledger failure rolls back the wardrobe and debit");
    gLastPacket[1]=gettime();BVBusiness_Command(1,cmd);BVClothes_Dialog(1,qDialog[1],1,0);dialog=qDialog[1];
    Check(BV_SQL("CREATE TEMP TRIGGER qa_clothes_income_fail BEFORE INSERT ON business_income_receipts WHEN NEW.kind=3 BEGIN SELECT RAISE(ABORT,'fixture'); END"),"clothes income write failure fixture");
    BVClothes_Dialog(1,dialog,1,0);BV_SQL("DROP TRIGGER qa_clothes_income_fail");
    Check(!BVClothes_Owns(account) && qCash[1]==cash && Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind=3")==0,"income write failure rolls back outfit, debit and revenue");
    gLastPacket[1]=gettime();BVBusiness_Command(1,cmd);BVClothes_Dialog(1,qDialog[1],1,0);dialog=qDialog[1];
    new prior=qSkin[1];
    BVClothes_Dialog(1,dialog,1,0);BVClothes_Dialog(1,dialog,1,0);
    Check(BVClothes_Owns(account) && qCash[1]==cash-17 && qSkin[1]==prior &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='clothes_buy' AND amount=-17")==1,
        "one purchase grants permanent rights, debits once and doesn't auto-equip");
    format(q,sizeof q,"SELECT count(*) AS value FROM business_income_receipts r JOIN clothing_wardrobe w ON w.account_id=r.source_id AND w.marker_seq=r.marker_seq WHERE r.kind=3 AND r.marker_seq=%d AND r.owner_account=%d AND r.buyer_account=%d AND r.gross=17 AND r.credit=1 AND w.skin=7",store-BV_MARKER_OFFSET,gA[0][aID],account);
    Check(Scalar(q)==1 && qCash[0]==ownerCash,"canonical wardrobe purchase credits one ruble to shop, not owner wallet");
    format(q,sizeof q,"SELECT balance AS value FROM business_finance WHERE marker_seq=%d AND lifetime=1",store-BV_MARKER_OFFSET);
    Check(Scalar(q)==1,"clothing accrual reaches shop cashdesk exactly once");

    BVBusiness_Command(1,cmd);
    Check(gClothesIntent[1][ciAction]==clothesNone && strfind(qDialogBody[1],"уже")>=0,"already owned outfit isn't resold");
    BVClothes_Command(0,"/wardrobe");dialog=qDialog[0];gLastPacket[0]=gettime();new old0=qSkin[0];
    BVClothes_Dialog(0,dialog,1,1);
    Check(qSkin[0]==old0 && !BVClothes_Owns(gA[0][aID]),"forged wardrobe row cannot equip another player's outfit");
    BVClothes_Command(1,"/wardrobe");dialog=qDialog[1];
    Check(strfind(qDialogBody[1],"#8")>=0 && strfind(qDialogBody[1],"#7")>=0,"wardrobe includes purchased and starter outfits");
    gTempSkin[1]=true;BVClothes_Dialog(1,dialog,1,1);gTempSkin[1]=false;
    Check(qSkin[1]==prior,"wardrobe can't bypass a temporary admin skin");
    gLastPacket[1]=gettime();BVClothes_Command(1,"/wardrobe");BVClothes_Dialog(1,qDialog[1],1,1);
    format(q,sizeof q,"SELECT skin AS value FROM accounts WHERE id=%d",account);
    Check(qSkin[1]==7 && gA[1][aSkin]==7 && Scalar(q)==7,"owned outfit changes game skin and persistent snapshot");
    BVClothes_Command(1,"/wardrobe");BVClothes_Dialog(1,qDialog[1],1,0);
    Check(qSkin[1]==BV_START_SKIN && Scalar(q)==BV_START_SKIN && qCash[1]==cash-17,"starter comes back for free");
    BVClothes_Command(1,"/wardrobe");BVClothes_Dialog(1,qDialog[1],1,1);
    Check(BVMarker_Review(1,store) && BVMarker_Change(1,store,false,"Закрыли шоу-рум"),"clothes location can be archived");
    Check(!BVClothes_Shop(1,store) && BVClothes_Owns(account),"archived shop stays closed without removing wardrobe");
    BVClothes_Reset(0);BVClothes_Reset(1);BVStaff_Close(1);
    QPos(1,old[0],old[1],old[2]);gLastPacket[1]=oldPacket;
}
