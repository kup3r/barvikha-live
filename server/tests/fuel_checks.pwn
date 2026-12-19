stock QFuelTest() {
    new owned=Scalar("SELECT id AS value FROM owned_vehicles WHERE account_id=2"),account=gA[1][aID],base=qCash[1],ownerCash=qCash[0],sql[390];
    new marker=BV_MARKER_OFFSET+Scalar("SELECT marker_seq AS value FROM business_listings WHERE category=2"),cmd[130];
    new store=BV_MARKER_OFFSET+Scalar("SELECT marker_seq AS value FROM business_listings WHERE category=1");
    gA[1][aHealth]=100.0;gSpawned[1]=true;QJobPlace(1,4);gGarageLast[1]=0;
    BV4_Command(1,"/mycars");
    Check(strfind(qDialogBody[1],"Топливо")>=0 && strfind(qDialogBody[1],"100 / 100")>=0,"garage shows default fuel before first summons without creating a fuel row");
    Check(BVDealer_Call(1,owned) && gFuelOwned[1]==owned && gFuelLevel[1]==100,"actual owned garage summon binds a default full tank to the stored ID");
    new vehicle=gFuelWorld[1],now=gettime(),units,dialog;
    qFuelDriver[0]=vehicle;BVFuel_DriverEnter(0);
    Check(qFuelEject[0]==1,"non-owner cannot drive a registered garage vehicle");
    qFuelDriver[1]=vehicle;qTestVehicleState[1]=PLAYER_STATE_DRIVER;BVFuel_DriverEnter(1);
    Check(!qFuelEject[1],"owner with fuel can drive");
    qFuelPos[vehicle][0]=100.0;BVFuel_Pulse(1,now);
    qFuelPos[vehicle][0]=700.0;BVFuel_Pulse(1,now+1);
    Check(gFuelLevel[1]==100,"relocation outlier does not count as driving");
    for(new step=2;step<=4;step++){qFuelPos[vehicle][0]+=100.0;BVFuel_Pulse(1,now+step);}
    Check(gFuelLevel[1]==99 && BVFuel_Read(account,owned,units) && units==99,"actual driving distance decrements own stored tank");
    qTestVehicleState[1]=PLAYER_STATE_PASSENGER;qFuelPos[vehicle][0]+=100.0;BVFuel_Pulse(1,now+5);
    Check(gFuelLevel[1]==99 && gFuelSample[1]==0,"passenger state cannot consume car fuel");
    Check(BVFuel_Save(account,owned,1),"fixture seeds one remaining fuel unit");
    gFuelLevel[1]=1;qTestVehicleState[1]=PLAYER_STATE_DRIVER;BVFuel_Pulse(1,now+6);
    for(new step=7;step<=8;step++){qFuelPos[vehicle][0]+=120.0;BVFuel_Pulse(1,now+step);}
    Check(!gFuelLevel[1] && qFuelEject[1]==1 && BVFuel_Read(account,owned,units) && units==0,"empty tank is committed before driving is stopped");
    qTestVehicleState[1]=PLAYER_STATE_ONFOOT;
    QPos(1,250.0,281.0,10.0);gLastPacket[1]=gettime();
    qFuelPos[vehicle][0]=250.0;qFuelPos[vehicle][1]=281.0;qFuelPos[vehicle][2]=10.0;
    format(cmd,sizeof cmd,"/fuel %d 25",marker);BVFuel_Command(1,cmd);
    Check(!gFuelQuote[1][fqDialog] && qCash[1]==base,"published station without founder unit price cannot sell fuel");
    BVFuel_Command(1,"/fuel stations");
    Check(gBizRowCount[1]==0 && strfind(qDialogBody[1],"действующей ценой")>=0,"unpriced stations are absent from navigation list");

    Check(BVStaff_Unlock(1),"founder fuel configuration session unlocked");
    format(cmd,sizeof cmd,"/fuelprice %d 2 Цена для проверки",marker);BVFuel_Command(0,cmd);
    Check(Scalar("SELECT count(*) AS value FROM fuel_prices")==0 && !BVFuel_SetPrice(1,store,2,"Не АЗС"),"ordinary player and nonstation cannot set fuel price");
    BVFuel_Command(1,cmd);
    Check(Scalar("SELECT unit_price AS value FROM fuel_prices")==2,"founder command configures explicit station price");
    format(sql,sizeof sql,"INSERT INTO business_ownership(marker_seq,buyer,price_paid,purchased_at) VALUES(%d,%d,90,1)",marker-BV_MARKER_OFFSET,gA[0][aID]);
    Check(BV_SQL(sql),"fuel fixture assigns published station to another account");

    BVBusiness_Command(1,"/business services fuel");BVBusiness_Dialog(1,qDialog[1],1,0);
    Check(strfind(qDialogBody[1],"2 руб./ед.")>=0,"station card shows current founder-set per-unit price");
    BVBusiness_Dialog(1,qDialog[1],1,1);
    Check(gFuelQuote[1][fqDialog]==qDialog[1] && gFuelQuote[1][fqUnits]==100 && qCash[1]==base,
        "station card opens existing full-refill quote without automatic debit");
    BVFuel_Dialog(1,qDialog[1],0);

    format(cmd,sizeof cmd,"/fuel %d 25",marker);BVFuel_Command(1,cmd);dialog=qDialog[1];
    Check(gFuelQuote[1][fqUnits]==25 && gFuelQuote[1][fqDialog]==dialog && qCash[1]==base,"quote on foot beside stalled vehicle never charges before confirmation");
    Check(BVFuel_SetPrice(1,marker,3,"Изменили цену"),"founder updates the published price");
    BVFuel_Dialog(1,dialog,1);
    Check(qCash[1]==base && !gFuelLevel[1],"changed station offer invalidates prior confirmation");
    BVFuel_Command(1,cmd);dialog=qDialog[1];qFuelVelocity[vehicle][0]=0.2;BVFuel_Dialog(1,dialog,1);
    Check(qCash[1]==base && !gFuelLevel[1],"moving vehicle invalidates refill confirmation");qFuelVelocity[vehicle][0]=0.0;
    BVFuel_Command(1,cmd);dialog=qDialog[1];qFuelVirtualWorld[vehicle]=1;BVFuel_Dialog(1,dialog,1);
    Check(qCash[1]==base && !gFuelLevel[1],"different vehicle world invalidates refill confirmation");qFuelVirtualWorld[vehicle]=0;
    BVFuel_Command(1,cmd);dialog=qDialog[1];
    Check(BV_SQL("CREATE TEMP TRIGGER qa_fuel_audit BEFORE INSERT ON audit WHEN NEW.kind='fuel_refill' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"install real late fuel audit failure");
    BVFuel_Dialog(1,dialog,1);
    Check(qCash[1]==base && !gFuelLevel[1] && Scalar("SELECT count(*) AS value FROM fuel_receipts")==0,"late audit failure rolls back debit, fuel and receipt");
    BV_SQL("DROP TRIGGER qa_fuel_audit");
    Check(Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind=2")==0,"late audit failure rolls back owner income");
    BVFuel_Command(1,cmd);dialog=qDialog[1];
    Check(BV_SQL("CREATE TEMP TRIGGER qa_fuel_income_fail BEFORE INSERT ON business_income_receipts WHEN NEW.kind=2 BEGIN SELECT RAISE(ABORT,'fixture'); END"),"fuel income write failure fixture");
    BVFuel_Dialog(1,dialog,1);BV_SQL("DROP TRIGGER qa_fuel_income_fail");
    Check(qCash[1]==base && !gFuelLevel[1] && Scalar("SELECT count(*) AS value FROM fuel_receipts")==0,"fuel income write failure rolls back buyer cash, fuel and receipt");

    BVFuel_Command(1,cmd);dialog=qDialog[1];new originalSession=gA[1][aSession];gA[1][aSession]++;
    BVFuel_Dialog(1,dialog,1);gA[1][aSession]=originalSession;
    Check(qCash[1]==base && !gFuelLevel[1],"stale player session never pays or refuels");
    BVFuel_Command(1,cmd);dialog=qDialog[1];BVFuel_Dialog(1,dialog,1);BVFuel_Dialog(1,dialog,1);
    Check(qCash[1]==base-75 && gFuelLevel[1]==25 && Scalar("SELECT count(*) AS value FROM fuel_receipts")==1,"refill adds selected units once for exact canonical amount");
    format(sql,sizeof sql,"SELECT count(*) AS value FROM business_income_receipts b JOIN fuel_receipts f ON f.id=b.source_id AND f.marker_seq=b.marker_seq WHERE b.kind=2 AND b.marker_seq=%d AND b.owner_account=%d AND b.buyer_account=%d AND b.gross=75 AND b.credit=7",marker-BV_MARKER_OFFSET,gA[0][aID],account);
    Check(Scalar(sql)==1 && qCash[0]==ownerCash,"canonical fuel receipt credits 7 to station, not owner wallet");
    format(sql,sizeof sql,"SELECT balance AS value FROM business_finance WHERE marker_seq=%d AND lifetime=7",marker-BV_MARKER_OFFSET);
    Check(Scalar(sql)==7,"fuel accrual reaches owned station cashdesk exactly once");

    qFuelDriver[0]=vehicle;BVFuel_Command(1,"/parkcar");Check(IsValidVehicle(vehicle),"park command cannot remove vehicle with a passenger");
    BV4_Command(1,"/mycars");dialog=qDialog[1];new parkRow=gGaragePark[1][gpRow];
    Check(gGarageRows[1][0]==owned && parkRow==1 && strfind(qDialogBody[1]," · в мире")>=0 &&
        strfind(qDialogBody[1],"Припарковать активную")>=0,"garage labels exact active row and appends a separate park action");
    BV4_Dialog(1,dialog,1,parkRow,"");Check(IsValidVehicle(vehicle),"garage park uses the existing passenger guard");qFuelDriver[0]=0;
    BV4_Command(1,"/mycars");dialog=qDialog[1];qWorld[1]=9;
    BV4_Dialog(1,dialog,1,parkRow,"");qWorld[1]=0;
    Check(IsValidVehicle(vehicle),"garage park cannot cross worlds");
    BV4_Command(1,"/mycars");dialog=qDialog[1];gA[1][aSession]++;
    BV4_Dialog(1,dialog,1,parkRow,"");gA[1][aSession]=originalSession;
    Check(IsValidVehicle(vehicle),"old garage reply cannot park after session replacement");
    BV4_Command(1,"/mycars");dialog=qDialog[1];BVFuel_Bind(1,owned,vehicle,25);
    BV4_Dialog(1,dialog,1,parkRow,"");
    Check(IsValidVehicle(vehicle) && gFuelOwned[1]==owned,"old garage reply cannot park a new car epoch even with reused owned and world IDs");
    BV4_Command(1,"/mycars");dialog=qDialog[1];
    BV4_Dialog(1,dialog,1,parkRow,"");Check(!BV4_Dialog(1,dialog,1,parkRow,""),"successful garage park cannot be replayed");
    Check(!IsValidVehicle(vehicle) && !gFuelOwned[1] && BVFuel_Read(account,owned,units) && units==25,"garage parking removes the world vehicle but retains stored fuel");
    BV4_Command(1,"/mycars");
    Check(strfind(qDialogBody[1],"25 / 100")>=0 && gGarageRows[1][0]==owned && !gFuelOwned[1],"garage reads the saved fuel after parking without summoning");
    BV4_Command(0,"/mycars");
    Check(strfind(qDialogBody[0],"25 / 100")==-1 && gGarageRows[0][0]==0,"garage cannot reveal another account's fuel");
    gGarageLast[1]=0;Check(BVDealer_Call(1,owned) && gFuelLevel[1]==25,"resummoning vehicle cannot refill it for free");
    vehicle=gFuelWorld[1];BVFuel_Destroyed(vehicle);
    Check(!gFuelOwned[1] && gOwnedWorld[1]==INVALID_VEHICLE_ID && BVFuel_Read(account,owned,units) && units==25,"destroyed owned instance clears tracking but keeps fuel");
    new Float:navX,Float:navY,Float:navZ,navPacket=gLastPacket[1],navGPS=gGPSNext[1];
    GetPlayerPos(1,navX,navY,navZ);
    QPos(1,340.0,388.0,10.0);gLastPacket[1]=gettime();
    new secondStation=BVMarker_Draft(1,2,"Ближайшая АЗС");
    Check(secondStation>marker && BVMarker_Review(1,secondStation) && BVMarker_Change(1,secondStation,true,"Проверка навигации") &&
        BVBusiness_SetListing(1,secondStation,BV_BUSINESS_FUEL,0,0,"Продажа не нужна") &&
        BVFuel_SetPrice(1,secondStation,7,"Тест второй цены"),"fixture enables an active station not for property sale");
    BVFuel_Command(1,"/fuel stations");
    Check(gBizIntent[1][biAction]==bizFuelStations && gBizRowCount[1]==2 && gBizRows[1][0]==secondStation &&
        gBizRows[1][1]==marker && strfind(qDialogBody[1],"\t7\t0 м")>=0,"fresh position puts the nearer priced station first");
    dialog=qDialog[1];gBizIntent[1][biUntil]=gettime();
    BVBusiness_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==navGPS,"expired station list cannot set a waypoint");
    gLastPacket[1]=gettime()-4;BVFuel_Command(1,"/fuel nearest");
    Check(gGPSNext[1]==navGPS && !gFuelQuote[1][fqDialog],"nearest does not invent route from stale position");
    gLastPacket[1]=gettime()-4;BVFuel_Command(1,"/fuel stations");
    Check(gBizRowCount[1]==2 && gBizRows[1][0]==marker,"without fresh position fallback preserves stable marker order");
    gLastPacket[1]=gettime();BVFuel_Command(1,"/fuel stations");dialog=qDialog[1];
    BVBusiness_Dialog(1,dialog,1,0);BVBusiness_Dialog(1,dialog,1,1);
    Check(gGPSNext[1]==secondStation && qCash[1]==base-75 && !gFuelQuote[1][fqDialog] &&
        Scalar("SELECT count(*) AS value FROM fuel_receipts")==1,"selected station sets only one waypoint, not a quote, receipt or debit");
    BV2_GPS(1,0);BVFuel_Command(1,"/fuel nearest");
    Check(gGPSNext[1]==secondStation && qCash[1]==base-75 && !gFuelQuote[1][fqDialog],"nearest sets direct GPS to current closest active station without a purchase");
    BV2_GPS(1,0);
    BVFuel_Command(1,"/fuel stations");dialog=qDialog[1];
    Check(BVFuel_SetPrice(1,secondStation,0,"Топливо закончилось"),"second station closes after rendering menu");
    BVBusiness_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0,"closing fuel price suppresses stale GPS selection");
    BVFuel_Command(1,"/fuel stations");
    Check(gBizRowCount[1]==1 && gBizRows[1][0]==marker,"refresh excludes fuel-disabled station");
    Check(BVFuel_SetPrice(1,secondStation,7,"Снова есть топливо"),"station reopens before archive test");
    BVFuel_Command(1,"/fuel stations");dialog=qDialog[1];
    Check(BVMarker_Review(1,secondStation) && BVMarker_Change(1,secondStation,false,"Сняли со справочника"),"archive a listed fuel station");
    BVBusiness_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0 && qCash[1]==base-75,"archive revalidation leaves GPS and money unchanged");
    BV2_GPS(1,navGPS);QPos(1,navX,navY,navZ);gLastPacket[1]=navPacket;
    BVStaff_Close(1);return 1;
}
