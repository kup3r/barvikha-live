stock QHousing() {
    new Float:old0X,Float:old0Y,Float:old0Z,Float:old1X,Float:old1Y,Float:old1Z;
    GetPlayerPos(0,old0X,old0Y,old0Z);GetPlayerPos(1,old1X,old1Y,old1Z);
    new initial0=qCash[0],initial1=qCash[1],owner=gA[1][aID],member=gA[0][aID],dialog,query[340];
    QPos(1,190.0,260.0,10.0);gLastPacket[1]=gettime();gLastPacket[0]=gettime();
    Check(Scalar("SELECT count(*) AS value FROM housing_listings")==0,"fresh housing has no seed prices or offers");
    Check(BVStaff_Unlock(1),"founder starts verified housing staff session");
    Check(!BVHousing_SetRate(0,1002,70,"Игрок не основатель") &&
        !BVHousing_SetRate(1,1002,70,"Бизнес не жильё") &&
        !BVHousing_SetRate(1,1001,70,"Точка в архиве"),"only founder can list a published House, not a business or archive");
    new house=BVMarker_Draft(1,1,"Дом для теста");
    Check(house>1002 && !BVHousing_SetRate(1,house,70,"Черновик не жильё"),"unpublished house cannot have rental offer");
    Check(BVMarker_Review(1,house) && BVMarker_Change(1,house,true,"Дом проверен"),"test publishes first House");
    new secondHouse=BVMarker_Draft(1,1,"Второй тестовый дом");
    Check(secondHouse>house && BVMarker_Review(1,secondHouse) &&
        BVMarker_Change(1,secondHouse,true,"Второй дом проверен"),"test publishes second House");
    Check(!BVHousing_Quote(1,house),"published marker without explicitly configured rate is not rentable");
    Check(!BVHousing_SetRate(1,house,1000001,"Цена вне границ"),"invalid rate cannot become listing");
    Check(BVHousing_SetRate(1,house,initial1+1,"Проверка остатка"),"founder explicitly lists first house");
    Check(BVHousing_Quote(1,house) && !BVHousing_ApplyRent(1) && qCash[1]==initial1 &&
        Scalar("SELECT count(*) AS value FROM housing_rentals")==0,"insufficient cash creates neither debit nor lease");
    Check(BVHousing_SetRate(1,house,70,"Тестовый тариф") &&
        BVHousing_SetRate(1,secondHouse,90,"Второй тариф"),"both rates explicitly configured");
    Check(BVHousing_Quote(1,house) && BVHousing_SetRate(1,house,71,"Поменяли тариф") &&
        !BVHousing_ApplyRent(1) && qCash[1]==initial1,"changed listing revision invalidates a displayed quote");
    Check(BVHousing_SetRate(1,house,70,"Вернули тариф"),"founder may restore earlier amount without reusing revision");
    QPos(0,200.0,400.0,10.0);gLastPacket[0]=gettime();
    Check(BVHousing_Quote(0,house) && gHousingIntent[0][hiAction]==hNone,"remote browsing suggests GPS but does not open a paid confirmation");
    QPos(0,190.0,260.0,10.0);
    Check(BVHousing_Quote(0,house),"public fresh nearby account can quote");
    qInterior[0]=1;Check(!BVHousing_ApplyRent(0) && qCash[0]==initial0,"confirmation rechecks public exterior");
    qInterior[0]=0;gLastPacket[0]=gettime();
    Check(BVHousing_Quote(0,house),"nearby player may quote again");
    gLastPacket[0]=gettime()-4;Check(!BVHousing_ApplyRent(0) && qCash[0]==initial0,"confirmation rejects stale synchronization");
    gLastPacket[0]=gettime();
    Check(BVHousing_Quote(0,house),"quote created for current account session");
    dialog=gHousingIntent[0][hiDialog];new session=gA[0][aSession];
    gA[0][aSession]=session+999;BVHousing_Dialog(0,dialog,1,0);gA[0][aSession]=session;
    Check(qCash[0]==initial0 && Scalar("SELECT count(*) AS value FROM housing_rentals")==0,"replaced session cannot confirm earlier quote");
    BVHousing_Command(1,"/housing");dialog=gHousingIntent[1][hiDialog];
    Check(gHousingIntent[1][hiAction]==hList && gHousingRows[1][0]==house,"housing list opens with stable house rows");
    BVHousing_Dialog(1,dialog,1,0);dialog=gHousingIntent[1][hiDialog];
    BVHousing_Dialog(1,dialog,0,0);BVHousing_Dialog(1,dialog,1,0);
    Check(qCash[1]==initial1 && Scalar("SELECT count(*) AS value FROM housing_rentals")==0,"cancelled confirmation is consumed without payment");
    BV_SQL("CREATE TEMP TRIGGER qa_housing_ledger_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='housing_rent' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(BVHousing_Quote(1,house) && !BVHousing_ApplyRent(1) && qCash[1]==initial1 &&
        Scalar("SELECT count(*) AS value FROM housing_rentals")==0,"failed wallet ledger rolls back lease and debit");
    BV_SQL("DROP TRIGGER qa_housing_ledger_fail");
    BV_SQL("CREATE TEMP TRIGGER qa_housing_audit_fail BEFORE INSERT ON audit WHEN NEW.kind='housing_rented' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(BVHousing_Quote(1,house) && !BVHousing_ApplyRent(1) && qCash[1]==initial1 &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='housing_rent'")==0 &&
        Scalar("SELECT count(*) AS value FROM housing_rentals")==0,"failed audit rolls back lease, cash and ledger");
    BV_SQL("DROP TRIGGER qa_housing_audit_fail");
    Check(BVHousing_Quote(0,house) && BVHousing_Quote(1,house),"two separate accounts can see the same open offer");
    dialog=gHousingIntent[1][hiDialog];BVHousing_Dialog(1,dialog,1,0);BVHousing_Dialog(1,dialog,1,0);
    new rental,markerID,paid,ends;
    Check(BVHousing_Current(owner,gettime(),rental,markerID,paid,ends) && rental && markerID==house && paid==70 &&
        ends-gettime()<=86400 && ends-gettime()>=86398 && qCash[1]==initial1-70 &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='housing_rent' AND amount=-70")==1,"confirmed quote charges exactly once for 24 hours");
    QHomeStorage(rental,house);
    Check(!BVHousing_ApplyRent(0) && qCash[0]==initial0 && !BVHousing_Quote(1,secondHouse),"competing renter and same-account second lease cannot acquire");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    new expectedLine[60],Float:beforeX,Float:beforeY,Float:beforeZ;
    format(expectedLine,sizeof expectedLine,"Договор #%d",rental);
    Check(strfind(qDialogTitle[1],expectedLine)==0 && strfind(qDialogTitle[1],"Дом для теста")>=0 &&
        strfind(qDialogBody[1],"Осталось: 1440")>=0,"active lease dialog shows house, contract ID and remaining term");
    Check(qDialogStyle[1]==_:DIALOG_STYLE_TABLIST_HEADERS && !strcmp(qDialogCancel[1],"Закрыть") &&
        strfind(qDialogBody[1],"\nМаршрут до дома\nВернуть жильё")>=0,"housing mine shows two distinct selectable actions and Close");
    QPos(1,200.0,400.0,10.0);
    new bool:wasNative=gNativeUI[1],audits=Scalar("SELECT count(*) AS value FROM audit");
    gNativeUI[1]=true;BVHousing_Dialog(1,dialog,1,0);GetPlayerPos(1,beforeX,beforeY,beforeZ);
    format(expectedLine,sizeof expectedLine,"~BVU2~W|%d",house);
    Check(gGPSNext[1]==house && strfind(qSLast[1],expectedLine)==0 && beforeX==200.0 && beforeY==400.0 && beforeZ==10.0 &&
        qCash[1]==initial1-70 && Scalar("SELECT count(*) AS value FROM housing_rentals WHERE status=1")==1 &&
        Scalar("SELECT count(*) AS value FROM audit")==audits,"route uses normal native GPS from a distance without teleport, debit, audit or lease change");
    gNativeUI[1]=wasNative;BV2_GPS(1,0);BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0,"replayed route selection cannot restore a cleared waypoint");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    BVHousing_Dialog(1,dialog,0,0);BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0 && gHousingIntent[1][hiAction]==hNone,"Close consumes the prompt without selecting GPS");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    BVHousing_Dialog(1,dialog,1,-1);BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0,"invalid list row cannot set GPS or keep the dialog usable");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];session=gA[1][aSession];
    gA[1][aSession]=session+999;BVHousing_Dialog(1,dialog,1,0);gA[1][aSession]=session;
    BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0,"replaced session cannot select route even if its old reply is repeated");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    gHousingIntent[1][hiUntil]=gettime();BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0,"expired route prompt cannot set waypoint");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];new epoch=gAuthEpoch[1];
    gAuthEpoch[1]++;BVHousing_Dialog(1,dialog,1,0);gAuthEpoch[1]=epoch;
    Check(gGPSNext[1]==0,"route prompt cannot cross connection epoch");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    gA[1][aID]=member;BVHousing_Dialog(1,dialog,1,0);gA[1][aID]=owner;
    Check(gGPSNext[1]==0,"another account cannot use the active lease's prompt");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];qInterior[1]=1;
    BVHousing_Dialog(1,dialog,1,0);qInterior[1]=0;
    Check(gGPSNext[1]==0 && strfind(qSLast[1],"Для навигации выйдите")==0,"route still applies ordinary GPS open-world restriction");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    Check(BVHousing_SetRate(1,house,0,"Сняли с предложения"),"founder removes listing from new offers");
    BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==house,"a paid lease keeps navigation after unlisting, even for an already open dialog");
    BV2_GPS(1,0);QPos(1,190.0,260.0,10.0);gLastPacket[1]=gettime();
    Check(BVHousing_SetRate(1,house,70,"Вернули предложение"),"test restores price after unlisting");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    BVHousing_Dialog(1,dialog,1,1);BVHousing_Dialog(1,dialog,1,0);
    Check(gHousingIntent[1][hiAction]==hReturn && gHousingIntent[1][hiRental]==rental && qDialog[1]!=dialog &&
        !strcmp(qDialogTitle[1],"Вернуть арендованный дом") &&
        Scalar("SELECT count(*) AS value FROM housing_rentals WHERE status=1")==1 && gGPSNext[1]==0,
        "Return opens separate one-shot confirmation for the same lease; it does not itself terminate the contract");
    BVHousing_Dialog(1,qDialog[1],0,0);

    Check(!BVHousing_RequestReturn(0,rental),"another account cannot return owner's lease");
    BV_SQL("CREATE TEMP TRIGGER qa_housing_return_fail BEFORE INSERT ON audit WHEN NEW.kind='housing_returned' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(BVHousing_RequestReturn(1) && !BVHousing_ApplyReturn(1) &&
        Scalar("SELECT count(*) AS value FROM housing_rentals WHERE status=1")==1,"failed return audit preserves paid lease");
    BV_SQL("DROP TRIGGER qa_housing_return_fail");
    BVHousing_Command(1,"/housing return");dialog=qDialog[1];
    BVHousing_Dialog(1,dialog,1,0);BVHousing_Dialog(1,dialog,1,0);
    Check(!BVHousing_ApplyReturn(1) && qCash[1]==initial1-70 &&
        Scalar("SELECT count(*) AS value FROM housing_rentals WHERE status=2")==1,"standalone return command still ends once without charge or refund");
    Check(BVHousing_Quote(1,house) && BVHousing_ApplyRent(1),"returned house can be rented again by a new confirmation");
    // Simulate competing state actually persisted after a mine prompt was displayed.
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    format(query,sizeof query,"UPDATE housing_rentals SET status=2,closed_at=%d WHERE account_id=%d AND status=1",gettime(),owner);
    Check(BV_SQL(query),"fixture ends a paid lease independently of its open dialog");
    BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0 && strfind(qSLast[1],"Маршрут больше недоступен")==0,"returned lease cannot set route through a still open dialog");
    format(query,sizeof query,"UPDATE housing_rentals SET status=1,closed_at=NULL WHERE id=(SELECT max(id) FROM housing_rentals WHERE account_id=%d)",owner);
    Check(BV_SQL(query),"fixture restores competing lease for expiry test");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    new now=gettime();
    format(query,sizeof query,"UPDATE housing_rentals SET started_at=%d,expires_at=%d WHERE account_id=%d AND status=1",now-86400,now,owner);BV_SQL(query);
    BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0,"lease reaching exact expiry cannot set route through a still open dialog");
    BVHousing_Command(1,"/housing mine");
    Check(strfind(qSLast[1],"Активной аренды нет")==0 && gHousingIntent[1][hiAction]==hNone,"expired lease no longer appears as active in UI");
    Check(BVHousing_Current(owner,now,rental,markerID,paid,ends) && !rental &&
        BVHousing_Quote(1,house) && BVHousing_ApplyRent(1) &&
        Scalar("SELECT count(*) AS value FROM housing_rentals WHERE status=3")==1,"exact expiry frees the offer without waiting on the timer");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    Check(BVMarker_Review(1,house) && BVMarker_Change(1,house,false,"Архив после аренды") &&
        BVHousing_Current(owner,gettime(),rental,markerID,paid,ends) && rental && markerID==house &&
        !BVHousing_Quote(0,house),"archived marker blocks new leases but preserves prepaid term");
    BVHousing_Dialog(1,dialog,1,0);
    Check(gGPSNext[1]==0 && strfind(qSLast[1],"Маршрут больше недоступен")==0,"archive invalidates an already displayed route choice");
    BVHousing_Command(1,"/housing mine");dialog=qDialog[1];
    Check(strfind(qDialogBody[1],"Метка снята с карты")>=0 && strfind(qDialogBody[1],"Маршрут до дома")<0 &&
        strfind(qDialogBody[1],"\nВернуть жильё")>=0,"archived house shows existing contract, Return and lost-property office");
    BVHousing_Dialog(1,dialog,1,0);
    Check(gHousingIntent[1][hiAction]==hReturn && gHousingIntent[1][hiRental]==rental,"archived house's first row still opens Return confirmation");
    BVHousing_Dialog(1,qDialog[1],0,0);
    gLastPacket[0]=gettime();gLastPacket[1]=gettime();
    Check(BVHousing_Quote(0,secondHouse) && BVMarker_Review(1,secondHouse) &&
        BVMarker_Change(1,secondHouse,false,"Архив после предложения") && !BVHousing_ApplyRent(0) &&
        qCash[0]==initial0,"archiving a previously quoted house prevents confirmation and debit");

    Check(qCash[0]==initial0 && qCash[1]==initial1-210 &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='housing_rent'")==3 &&
        Scalar("SELECT sum(amount) AS value FROM wallet_ledger WHERE cause='housing_rent'")==-210,"failed, returned and expired flows never add a debit or refund");
    // Model expiry during offline time without touching either test account's cash.
    now=gettime();
    format(query,sizeof query,"INSERT INTO housing_rentals(marker_seq,account_id,paid,started_at,expires_at,status) VALUES(%d,%d,1,%d,%d,1)",
        secondHouse-BV_MARKER_OFFSET,member,now-86401,now-1);
    Check(BV_SQL(query),"synthetic offline-expired lease is left for the next process");
    QPos(0,old0X,old0Y,old0Z);QPos(1,old1X,old1Y,old1Z);BVStaff_Close(1);
    return 1;
}
