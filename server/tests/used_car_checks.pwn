// Real mode DB + dialog logic; synthetic account car; use two trades at the same price
// so the unrelated QA account balances and original showroom car are left intact.
stock QUsed_Open(p,kind,car,price=0) {
    new cmd[90];switch(kind){
        case ucPost:format(cmd,sizeof cmd,"/usedcars sell %d %d",car,price);
        case ucCancel:format(cmd,sizeof cmd,"/usedcars cancel %d",car);
        default:format(cmd,sizeof cmd,"/usedcars buy %d",car);
    }
    BVUsed_Command(p,cmd);return gUsedView[p][uvID];
}
stock QUsed_Accept(p,id) {new input[1];if(id>0)OnDialogResponse(p,id,1,0,input);}
stock QUsedCars() {
    new seller=gA[0][aID],buyer=gA[1][aID],beforeS=qCash[0],beforeB=qCash[1],sql[420],units;
    new bool:profile0=gExpandedProfile[0],bool:profile1=gExpandedProfile[1],Float:last0[3],Float:last1[3];
    QGetPos(0,last0[0],last0[1],last0[2]);QGetPos(1,last1[0],last1[1],last1[2]);QJobPlace(0,8);QJobPlace(1,8);
    gLastPacket[0]=gettime();gLastPacket[1]=gettime();gExpandedProfile[0]=true;gExpandedProfile[1]=true;
    format(sql,sizeof sql,"INSERT INTO owned_vehicles(account_id,catalog_row,source_model,runtime_model,price,created_at) VALUES(%d,4,15091,400,50000,0)",seller);
    Check(BVBusiness_Changed(sql),"synthetic garage owns a genuine supported catalogue row");
    new car=Scalar("SELECT last_insert_rowid() AS value");
    Check(car>0 && BVFuel_Save(seller,car,37),"owned ID holds a partial tank before resale");
    gFuelOwned[0]=car;
    Check(!QUsed_Open(0,ucPost,car,37),"even a pending/stale world binding prevents posting a personal vehicle");
    gFuelOwned[0]=0;
    Check(!QUsed_Open(1,ucPost,car,37) && !QUsed_Open(0,ucPost,car,0),"non-owner or invalid asking price cannot open a listing");
    new id=QUsed_Open(0,ucPost,car,37);Check(id>=BV_USED_BASE,"seller sees exact-price timed confirmation");
    gUsedView[0][uvUntil]=gettime();QUsed_Accept(0,id);
    Check(!Scalar("SELECT count(*) AS value FROM used_car_lots"),"expired post confirmation changes nothing");
    id=QUsed_Open(0,ucPost,car,37);QUsed_Accept(0,id);QUsed_Accept(0,id);
    new first=Scalar("SELECT id AS value FROM used_car_lots WHERE state=0");
    Check(first>0 && !QUsed_Open(0,ucPost,car,38) && !BVDealer_Call(0,car) && !QUsed_Open(0,ucBuy,first),"open lot locks garage call, duplicate listing and self-buy");
    Check(!QUsed_Open(1,ucCancel,first),"only original seller may cancel");
    BVDealer_Garage(0);Check(strfind(qDialogBody[0],"На авторынке")>=0,"seller garage marks its unsummonable listed vehicle");
    BVUsed_Command(1,"/usedcars");
    Check(gUsedIDs[1][0]==first && strfind(qDialogBody[1],"37")>=0,"public board shows real lot ID and asking price");
    QUsed_Accept(1,gUsedView[1][uvID]);new old=gUsedView[1][uvID];
    Check(gUsedView[1][uvKind]==ucBuy && strfind(qDialogBody[1],"37/100")>=0,"selecting board row quotes the same parked car and its actual tank");
    id=QUsed_Open(0,ucCancel,first);QUsed_Accept(0,id);
    Check(gUsedView[1][uvID]==old && old>0,"buyer confirmation remains outstanding as original seller cancels");
    QUsed_Accept(1,old);
    Check(BVUsed_Free(car) && qCash[0]==beforeS && qCash[1]==beforeB,"withdrawal releases car, without charging a stale buyer");
    id=QUsed_Open(0,ucPost,car,37);QUsed_Accept(0,id);
    new lot=Scalar("SELECT id AS value FROM used_car_lots WHERE state=0");
    Check(lot>first && !QUsed_Open(1,ucBuy,first),"new listing cannot be substituted into a quote for cancelled ID");
    gExpandedProfile[1]=false;
    Check(!QUsed_Open(1,ucBuy,lot),"client without admitted Oka model cannot buy it");
    gExpandedProfile[1]=true;id=QUsed_Open(1,ucBuy,lot);gExpandedProfile[1]=false;QUsed_Accept(1,id);gExpandedProfile[1]=true;
    Check(!BVUsed_Free(car),"profile is rechecked at confirmation");
    id=QUsed_Open(1,ucBuy,lot);QJobPlace(1,1);QUsed_Accept(1,id);QJobPlace(1,8);
    Check(!BVUsed_Free(car),"leaving the verified location invalidates the trade");
    id=QUsed_Open(1,ucBuy,lot);gA[1][aSession]++;QUsed_Accept(1,id);gA[1][aSession]--;
    Check(!BVUsed_Free(car) && qCash[1]==beforeB,"session replay cannot settle a purchase");
    id=QUsed_Open(1,ucBuy,lot);gFuelOwned[0]=car;QUsed_Accept(1,id);gFuelOwned[0]=0;
    Check(!BVUsed_Free(car) && qCash[1]==beforeB,"active car at acceptance rolls trade back");
    format(sql,sizeof sql,"UPDATE accounts SET cash=0 WHERE id=%d",buyer);BV_SQL(sql);
    QUsed_Accept(1,QUsed_Open(1,ucBuy,lot));
    Check(!BVUsed_Free(car) && BVFuel_Read(seller,car,units) && units==37 && qCash[0]==beforeS,"insufficient funds cannot grant ownership or credit seller");
    format(sql,sizeof sql,"UPDATE accounts SET cash=%d WHERE id=%d",beforeB,buyer);BV_SQL(sql);
    format(sql,sizeof sql,"INSERT INTO owned_vehicles(account_id,catalog_row,source_model,runtime_model,price,created_at) VALUES(%d,-99,0,0,1,-99)",buyer);
    for(new k=0;k<BVVIP_Slots(buyer);k++)BV_SQL(sql);
    QUsed_Accept(1,QUsed_Open(1,ucBuy,lot));
    Check(!BVUsed_Free(car) && qCash[1]==beforeB,"full VIP-adjusted garage fails closed");
    BV_SQL("DELETE FROM owned_vehicles WHERE created_at=-99 AND catalog_row=-99");
    BV_SQL("CREATE TEMP TRIGGER qa_used_ledger_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='used_car_sell' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    QUsed_Accept(1,QUsed_Open(1,ucBuy,lot));BV_SQL("DROP TRIGGER qa_used_ledger_fail");
    Check(!BVUsed_Free(car) && BVFuel_Read(seller,car,units) && !Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause LIKE 'used_car_%'") &&
        qCash[0]==beforeS && qCash[1]==beforeB,"failure on second ledger entry rolls back transfer, owner, lot and both balances");
    qConnected[0]=false;
    id=QUsed_Open(1,ucBuy,lot);QUsed_Accept(1,id);QUsed_Accept(1,id);
    Check(BVFuel_Read(buyer,car,units) && units==37 && !BVFuel_Read(seller,car,units) && qCash[1]==beforeB-37 &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause LIKE 'used_car_%'")==2,"offline sale and replay deliver the same car with fuel and exactly one ledger pair");
    qConnected[0]=true;BV5_SyncCash(seller);
    Check(qCash[0]==beforeS+37,"offline seller finds exact proceeds in cash");
    id=QUsed_Open(1,ucPost,car,37);QUsed_Accept(1,id);
    new back=Scalar("SELECT id AS value FROM used_car_lots WHERE state=0");
    id=QUsed_Open(0,ucBuy,back);QUsed_Accept(0,id);QUsed_Accept(0,id);
    Check(BVFuel_Read(seller,car,units) && units==37 && qCash[0]==beforeS && qCash[1]==beforeB &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause LIKE 'used_car_%'")==4 &&
        Scalar("SELECT sum(amount) AS value FROM wallet_ledger WHERE cause LIKE 'used_car_%'")==0,"second sale retains ID, fuel and original balances; total money conserved");
    QUsed_Accept(0,QUsed_Open(0,ucPost,car,59));
    Check(!BVUsed_Free(car) && !BVDealer_Call(0,car),"an open third listing remains for the second real process");
    gExpandedProfile[0]=profile0;gExpandedProfile[1]=profile1;QPos(0,last0[0],last0[1],last0[2]);QPos(1,last1[0],last1[1],last1[2]);
}
stock QUsedRestart() {
    new car=Scalar("SELECT owned_id AS value FROM used_car_lots WHERE state=0 AND price=59"),units;
    Check(car>0 && !BVUsed_Free(car) && BVFuel_Read(1,car,units) && units==37,"restart keeps the exact open listing, owner and tank");
    Check(Scalar("SELECT count(*) AS value FROM used_car_lots WHERE state=1 AND buyer IS NOT NULL")==2 &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause LIKE 'used_car_%'")==4 &&
        Scalar("SELECT sum(amount) AS value FROM wallet_ledger WHERE cause LIKE 'used_car_%'")==0,"two real sales and paired ledger survive restart without adding cash");
    Check(gUsedView[0][uvID]==0,"no market confirmation survives reboot");
    BVUsed_Command(0,"/usedcars mine");Check(gUsedView[0][uvKind]==ucBrowse && strfind(qDialogBody[0],"59")>=0,"owner can find unsold car after login");
}
