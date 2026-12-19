// Real production transactions and SQLite constraints. Player/UI natives are fixtures.
stock QStage5Request(target,kind,amount=0,tier=0,days=0) {
    if(!BV5_Request(1,target,kind,amount,tier,days,"Проверка выдачи"))return 0;
    return gStaffOperation[1];
}
stock QStaffEdits(ordinary,owner) {
    new cash=qCash[0],level=gA[0][aLevel],xp=gA[0][aXP],query[220],dialog;
    new staffEdits=Scalar("SELECT count(*) AS value FROM audit WHERE kind='staff_stat'");
    BV5_Command(0,"/setstat 0 level 17 Проверка прав");
    Check(gStaffEdit[0][seField]==0 && gA[0][aLevel]==level,"rank4 cannot edit even own progression");
    BV5_Command(1,"/setstat 0 cash 9000 Запрещенное поле");
    BV5_Command(1,"/setstat 0 level 0 Нарушение минимального уровня");
    BV5_Command(1,"/setstat 0 xp 100 Нарушение порога опыта");
    BV5_Command(1,"/setstat 0 xp 7 нет");
    Check(gStaffEdit[1][seField]==0 && qCash[0]==cash,"stats command rejects money fields, invalid boundaries and short reasons");
    BV5_Command(1,"/setstat 0 level 17 Проверка с отменой");dialog=qDialog[1];
    BV5_Dialog(1,dialog,0,0);BV5_Dialog(1,dialog,1,0);
    Check(gA[0][aLevel]==level && Scalar("SELECT count(*) AS value FROM audit WHERE kind='staff_stat'")==staffEdits,
        "cancelled stats dialog consumes confirmation without writes");
    BV5_Command(1,"/setstat 0 level 17 Проверка наложения");dialog=qDialog[1];
    format(query,sizeof query,"UPDATE accounts SET level=%d WHERE id=%d",level+1,ordinary);BV_SQL(query);
    BV5_Dialog(1,dialog,1,0);
    format(query,sizeof query,"SELECT level AS value FROM accounts WHERE id=%d",ordinary);
    Check(Scalar(query)==level+1,"changed database stat refuses overwrite from earlier confirmation");
    format(query,sizeof query,"UPDATE accounts SET level=%d WHERE id=%d",level,ordinary);BV_SQL(query);
    BV5_Command(1,"/setstat 0 level 17 Проверка сессии");dialog=qDialog[1];
    gA[0][aSession]++;BV5_Dialog(1,dialog,1,0);gA[0][aSession]--;
    Check(gA[0][aLevel]==level,"stat confirmation cannot cross target login session");
    BV5_Command(1,"/setstat 0 level 17 Проверка повышения");dialog=qDialog[1];BVStaff_Grant(ordinary,6);
    BV5_Dialog(1,dialog,1,0);BVStaff_Grant(ordinary,4);BVStaff_Unlock(0);
    Check(gA[0][aLevel]==level,"stats confirmation respects target rank changes");
    BV5_Command(1,"/setstat 0 level 17 Проверка выхода");dialog=qDialog[1];BVStaff_Close(1);BVStaff_Unlock(1);
    BV5_Dialog(1,dialog,1,0);
    Check(gA[0][aLevel]==level,"stats confirmation cannot cross actor staff re-login");
    BV5_Command(1,"/setstat 0 level 17 Проверка времени");dialog=qDialog[1];
    gStaffEdit[1][seUntil]=gettime();BV5_Dialog(1,dialog,1,0);
    Check(gA[0][aLevel]==level,"expired stats confirmation cannot change progression");
    BV5_Command(1,"/setstat 0 level 17 Исправление уровня");dialog=qDialog[1];
    BV_SQL("CREATE TEMP TRIGGER qa_stat_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_stat' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BV5_Dialog(1,dialog,1,0);BV_SQL("DROP TRIGGER qa_stat_fail");
    format(query,sizeof query,"SELECT level AS value FROM accounts WHERE id=%d",ordinary);
    Check(Scalar(query)==level && gA[0][aLevel]==level,"stats audit failure rolls back persisted and live changes");
    BV5_Command(1,"/setstat 0 level 17 Исправление уровня");dialog=qDialog[1];
    Check(strfind(qDialogBody[1],"Исправление уровня")>=0 && gA[0][aLevel]==level,"stats dialog previews edit and reason before mutation");
    BV5_Dialog(1,dialog,1,0);BV5_Dialog(1,dialog,1,0);
    Check(Scalar(query)==17 && gA[0][aLevel]==17 && qScore[0]==17,
        "confirmed stats command updates the stored level and live scoreboard exactly once");
    BV5_Command(1,"/setstat 0 xp 41 Исправление опыта");BV5_Dialog(1,qDialog[1],1,0);
    BV4_Command(0,"/stats");
    Check(gA[0][aXP]==41 && qCash[0]==cash && strfind(qDialogBody[0],"Опыт: 41 / 100")>=0 &&
        Scalar("SELECT count(*) AS value FROM audit WHERE kind='staff_stat'")==staffEdits+2,
        "XP and level are displayed by normal stats, with two audits and no wallet change");
    format(query,sizeof query,"UPDATE accounts SET level=%d,xp=%d WHERE id=%d",level,xp,ordinary);
    BV_SQL(query);BVStage_RefreshWallet(0);

    BV5_Command(0,"/giveacc cap Проверка роли");
    BV5_Command(1,"/giveacc 99999 Проверка произвольного предмета");
    Check(gStaffEdit[0][seField]==0 && gStaffEdit[1][seField]==0 && BVStage_Qty(owner,BV_ITEM_STAFF_CAP)==0,
        "rank4 and arbitrary accessory IDs cannot get an inventory item");
    BV5_Command(1,"/giveacc cap Кепка для проверки");dialog=qDialog[1];
    format(query,sizeof query,"WITH RECURSIVE n(i) AS (SELECT 100 UNION ALL SELECT i+1 FROM n WHERE i<147) INSERT INTO inventory SELECT %d,i,1 FROM n",owner);
    Check(BV_SQL(query),"synthetic inventory filled after accessory offer");
    BV5_Dialog(1,dialog,1,0);
    Check(BVStage_Qty(owner,BV_ITEM_STAFF_CAP)==0,"accessory confirmation rechecks inventory capacity");
    format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id BETWEEN 100 AND 147",owner);BV_SQL(query);
    BV5_Command(1,"/giveacc cap Кепка для проверки");dialog=qDialog[1];
    BV_SQL("CREATE TEMP TRIGGER qa_accessory_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_accessory' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BV5_Dialog(1,dialog,1,0);BV_SQL("DROP TRIGGER qa_accessory_fail");
    Check(BVStage_Qty(owner,BV_ITEM_STAFF_CAP)==0,"accessory audit failure rolls back inventory grant");
    BV5_Command(1,"/giveacc cap Кепка для проверки");dialog=qDialog[1];
    Check(strfind(qDialogBody[1],"Экипировка и продажа не доступны")>=0 && BVStage_Qty(owner,BV_ITEM_STAFF_CAP)==0,
        "self-grant previews inventory-only accessory without immediate mutation");
    BV5_Dialog(1,dialog,1,0);BV5_Dialog(1,dialog,1,0);
    BV5_Command(1,"/giveacc cap Дубликат запрещен");
    BVStage_Inventory(1);
    Check(BVStage_Qty(owner,BV_ITEM_STAFF_CAP)==1 && BVStage_Qty(ordinary,BV_ITEM_STAFF_CAP)==0 &&
        strfind(qDialogBody[1],"Кепка администратора (без экипировки)")>=0 &&
        Scalar("SELECT count(*) AS value FROM audit WHERE kind='staff_accessory'")==1,
        "one persisted self-granted cap appears in normal inventory and replay cannot grant a duplicate");
    gNativeUI[1]=true;BV2_InventorySnapshot(1,false);
    Check(!BV2_UseItem(1,gInvToken[1],BV_ITEM_STAFF_CAP),"inventory-only accessory cannot be used as another item or equipped");
    gNativeUI[1]=false;
}
stock QStage5() {
    new account=gA[1][aID],other=gA[0][aID],query[500],base0=qCash[0],base1=qCash[1],op,dialog;
    gNativeUI[0]=false;gNativeUI[1]=false;gExpandedProfile[1]=true;gSpawned[0]=true;gSpawned[1]=true;
    gA[0][aHealth]=100.0;gA[1][aHealth]=100.0;QJobPlace(0,4);QJobPlace(1,8);
    Check(!BV5_Request(1,0,1,500,0,0,"Проверка выдачи"),"locked owner cannot adjust money");
    Check(BVStaff_Unlock(1),"owner opens separate session for stage5 operations");
    Check(!BV5_Request(0,0,1,500,0,0,"Проверка выдачи"),"rank4 has no economy permission");
    Check(BVStaff_Grant(other,5) && BVStaff_Unlock(0),"rank5 setup uses real persisted role and session");
    Check(!BV5_Request(0,0,1,1000001,0,0,"Проверка выдачи") && !BV5_Request(0,0,3,100,0,0,"Проверка выдачи"),"rank5 is cash limited and cannot grant coins");
    Check(!BV5_Request(0,1,1,1,0,0,"Проверка выдачи"),"economy commands protect higher rank targets");
    Check(BV5_Request(0,0,1,100,0,0,"Проверка выдачи"),"rank5 can prepare bounded cash adjustment");BV5_CancelStaff(0);
    Check(BVStaff_Grant(account,0) && BVStaff_Role(account)==0 && qConnected[1] && BVAuth_Logged(1),"fixture has a logged-in ordinary target with staff rank zero");
    new previousProgress=gA[1][aLevel];
    gA[1][aLevel]=0; // Only the fixture; persisted progression starts at one.
    BV5_Command(0,"/givemoney 1 11 Проверка обычного игрока");dialog=qDialog[0];
    Check(gStaffOperation[0]>0 && qCash[1]==base1,"actual rank5 command opens confirmation for ordinary recipient, regardless of progression display");
    BV5_Dialog(0,dialog,1,0);BV5_Dialog(0,dialog,1,0);
    Check(qCash[1]==base1+11,"confirmed rank5 cash grant reaches ordinary target exactly once");
    gA[1][aLevel]=previousProgress;
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",base1,account);BV_SQL(query);BV5_SyncCash(account);
    Check(BVStaff_Grant(account,6) && BVStaff_Unlock(1),"synthetic owner credentials restored for the rest of the suite");
    Check(BVStaff_Grant(other,4) && BVStaff_Unlock(0),"rank4 restored without changing ownership");
    Check(!QStage5Request(0,1,-1) && !QStage5Request(0,1,100000001) && !BV5_Request(1,0,1,1,0,0,"bad"),"invalid amounts and short reasons cannot create drafts");
    op=QStage5Request(0,1,5000);Check(op>0 && qCash[0]==base0,"money draft never changes HUD or balance before confirmation");
    dialog=gDonateDialog[1];Check(BV5_Dialog(1,dialog,1,0)==1 && qCash[0]==base0+5000,"confirmed cash grant updates canonical database and HUD");
    Check(!BV5_Dialog(1,dialog,1,0) && !BV5_ApplyStaff(1,op) && qCash[0]==base0+5000,"replayed dialog and operation never duplicate money");
    op=QStage5Request(0,2,base0+5001);Check(op>0 && !BV5_ApplyStaff(1,op) && qCash[0]==base0+5000,"cash withdrawal cannot overdraw account");BV5_CancelStaff(1);
    op=QStage5Request(0,2,5000);Check(op>0 && BV5_ApplyStaff(1,op) && qCash[0]==base0,"audited cash withdrawal synchronises HUD after commit");
    op=QStage5Request(0,1,99);
    BV_SQL("CREATE TEMP TRIGGER qa_economy_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_economy' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BV5_ApplyStaff(1,op) && qCash[0]==base0,"audit failure rolls cash back without changing live HUD");
    format(query,sizeof query,"SELECT status AS value FROM staff_adjustments WHERE id=%d",op);Check(Scalar(query)==0,"failed transaction leaves operation unapplied");
    BV_SQL("DROP TRIGGER qa_economy_fail");Check(BV5_ApplyStaff(1,op) && qCash[0]==base0+99,"same failed draft may commit once after storage recovers");
    op=QStage5Request(0,1,1);Check(op>0,"session stale draft created");BVStaff_Close(1);
    Check(!BV5_ApplyStaff(1,op) && qCash[0]==base0+99,"admin logout cancels pending economic authority");Check(BVStaff_Unlock(1),"owner logs in again");
    op=QStage5Request(0,1,1);BVStaff_Grant(other,6);
    Check(!BV5_ApplyStaff(1,op),"role changes are rechecked at confirmation");BV5_CancelStaff(1);BVStaff_Grant(other,4);BVStaff_Unlock(0);
    BV5_Command(1,"/givemoney 0 7 Проверка смены игрока");dialog=qDialog[1];gA[0][aID]=999999;
    BV5_Dialog(1,dialog,1,0);
    Check(qCash[0]==base0+99,"cash confirmation refuses reused player slot");
    gA[0][aID]=other;BV5_SyncCash(other);Check(qCash[0]==base0+99,"no cash credit posts to the now offline original recipient");
    BV5_Command(1,"/givemoney 0 7 Проверка отключения");dialog=qDialog[1];qConnected[0]=false;
    BV5_Dialog(1,dialog,1,0);qConnected[0]=true;
    Check(qCash[0]==base0+99,"cash confirmation refuses disconnected target");
    BV5_Command(1,"/givemoney 0 7 Проверка истечения");dialog=qDialog[1];gCashTarget[1][ctUntil]=gettime();
    BV5_Dialog(1,dialog,1,0);Check(qCash[0]==base0+99,"expired cash confirmation does not post money");
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",base0,other);BV_SQL(query);BV5_SyncCash(other);
    op=QStage5Request(1,3,1000);Check(op>0 && BV5_ApplyStaff(1,op) && BV5_Coins(account)==1000,"coins have a separate persisted balance");
    Check(!BV5_ApplyStaff(1,op) && BV5_Coins(account)==1000,"coins operation is exactly once");
    op=QStage5Request(1,6,1001);Check(op>0 && !BV5_ApplyStaff(1,op) && BV5_Coins(account)==1000,"coins cannot be overdrawn");BV5_CancelStaff(1);
    Check(!QStage5Request(1,4,0,4,30) && !QStage5Request(1,4,0,1,366),"VIP grants enforce tier and duration bounds");
    op=QStage5Request(1,4,0,3,30);Check(op>0 && BV5_ApplyStaff(1,op) && BVVIP_ReserveCount(account)==1,"staff VIP grant creates a reserved pass rather than silently activating");
    new platinum=Scalar("SELECT id AS value FROM vip_passes WHERE account_id=2 AND tier=3");
    Check(BVVIP_Slots(account)==3 && !BVVIP_Activate(0,platinum),"reserved VIP grants no privileges and cannot be stolen");
    new order=BV5_Order(1,1);Check(order>0 && BV5_Coins(account)==1000,"shop confirmation snapshots offer without spending coins");
    BV_SQL("CREATE TEMP TRIGGER qa_shop_fail BEFORE INSERT ON vip_passes WHEN NEW.source_key LIKE 'vipshop:%' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BV5_Buy(1,order) && BV5_Coins(account)==1000 && BVVIP_ReserveCount(account)==1,"failed pass write restores coin debit and leaves no reward");BV_SQL("DROP TRIGGER qa_shop_fail");
    dialog=gDonateDialog[1];BV5_Dialog(1,dialog,1,0);
    Check(BV5_Coins(account)==900 && BVVIP_ReserveCount(account)==2,"confirmed VIP shop purchase commits coins and reserved pass together");
    Check(!BV5_Dialog(1,dialog,1,0) && !BV5_Buy(1,order) && BV5_Coins(account)==900,"shop response replay cannot duplicate purchase");
    order=BV5_Order(0,2);Check(order>0 && !BV5_Buy(0,order) && BV5_Coins(other)==0 && BVVIP_ReserveCount(other)==0,"insufficient coins never create VIP");BV5_CancelOrder(0);
    new silver=Scalar("SELECT id AS value FROM vip_passes WHERE account_id=2 AND tier=1");
    BV_SQL("CREATE TEMP TRIGGER qa_activate_fail BEFORE INSERT ON audit WHEN NEW.kind='vip_activated' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVVIP_Activate(1,platinum) && BVVIP_ReserveCount(account)==2 && BVVIP_Slots(account)==3,"failed activation preserves unused pass and old permissions");BV_SQL("DROP TRIGGER qa_activate_fail");
    Check(BVVIP_Activate(1,platinum) && BVVIP_Slots(account)==6 && gChatVIP[1],"activated Platinum enables six garage slots and VIP channel");
    Check(!BVVIP_Activate(1,platinum) && !BVVIP_Activate(1,silver) && BVVIP_ReserveCount(account)==1,"active VIP cannot consume another reserved pass");
    BV_SQL("CREATE TEMP TRIGGER qa_bonus_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='vip_bonus' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVVIP_Bonus(1) && qCash[1]==base1,"failed VIP reward keeps wallet unchanged");BV_SQL("DROP TRIGGER qa_bonus_fail");
    Check(BVVIP_Bonus(1) && qCash[1]==base1+5000 && !BVVIP_Bonus(1),"Platinum daily reward credits once and enforces 24 hours");
    // Base fixture already owns one Divo. Add two real ownership rows, then buy fourth.
    BV_SQL("INSERT INTO owned_vehicles(account_id,catalog_row,source_model,runtime_model,price,created_at) VALUES(2,4,15091,400,25000,1),(2,4,15091,400,25000,1)");
    format(query,sizeof query,"UPDATE accounts SET cash=cash+1000000 WHERE id=%d",account);BV_SQL(query);BV5_SyncCash(account);QJobPlace(1,8);
    Check(BVDealer_Buy(1,4) && Scalar("SELECT count(*) AS value FROM owned_vehicles WHERE account_id=2")==4,"VIP extends actual transactional purchase limit beyond three");
    BV_SQL("UPDATE account_vip SET expires_at=1 WHERE account_id=2");BVVIP_Refresh(1);BVDealer_Garage(1);
    Check(!gChatVIP[1] && BVVIP_Slots(account)==3 && gGarageRows[1][3]>0,"expired VIP removes extra buying capacity but keeps purchased vehicles accessible");
    Check(!BVDealer_Buy(1,4) && Scalar("SELECT count(*) AS value FROM owned_vehicles WHERE account_id=2")==4,"expired VIP cannot bypass base garage limit");
    gChatVIP[1]=true;gChatLast[1]=0;new messages=qSCount[0];BVChat_Send(1,BV_CHAT_VIP,"Expired message");
    Check(!gChatVIP[1] && qSCount[0]==messages,"VIP chat reloads entitlement and rejects stale in-memory permission");
    Check(BVVIP_Activate(1,silver) && BVVIP_Slots(account)==4 && !BVVIP_Bonus(1),"replacement VIP preserves prior daily bonus cooldown");
    op=QStage5Request(1,5);Check(op>0 && BV5_ApplyStaff(1,op) && BVVIP_Slots(account)==3,"owner can revoke active VIP without manipulating coins");
    order=BV5_Order(1,2);Check(BV5_Buy(1,order) && BV5_Coins(account)==650,"Gold purchase uses configured 250 coin price");
    new gold=Scalar("SELECT id AS value FROM vip_passes WHERE account_id=2 AND tier=2");Check(BVVIP_Activate(1,gold) && BVVIP_Slots(account)==5,"Gold activates with its own privileges");
    Check(!BV5_Control(0,1,1,0,"Проверка заморозки"),"lower staff cannot freeze owner");
    BV_SQL("CREATE TEMP TRIGGER qa_control_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_world_tool' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BV5_Control(1,0,1,0,"Проверка заморозки") && !gStaffFrozen[0],"unaudited world tool never takes effect");BV_SQL("DROP TRIGGER qa_control_fail");
    Check(BV5_Control(1,0,1,0,"Проверка заморозки") && gStaffFrozen[0] && !qControllable[0],"freeze changes actual controllability after audit");
    Check(!BV5_Control(1,0,1,0,"Проверка заморозки"),"freeze cannot replace existing issuer ownership");BVStaff_Close(1);
    Check(!gStaffFrozen[0] && qControllable[0],"issuer session closure releases frozen player");Check(BVStaff_Unlock(1),"owner reauthorises world tools");
    Check(!BV5_Control(1,0,4,101,"Проверка брони") && BV5_Control(1,0,4,75,"Проверка брони") && qArmour[0]==75.0,"armour tool enforces bounds and updates actor");
    qHealth[0]=30.0;gA[0][aHealth]=30.0;Check(BV5_Control(1,0,3,0,"Проверка лечения") && qHealth[0]==100.0,"heal updates canonical health and native actor");
    QJobPlace(0,3);gLastPacket[0]=gettime()-10;Check(!BV5_Control(1,0,5,0,"Проверка перехода"),"player teleport refuses stale destination sync");
    gLastPacket[0]=gettime();gLastPacket[1]=gettime();
    BV_SQL("CREATE TEMP TRIGGER qa_teleport_job_fail BEFORE UPDATE ON route_runs WHEN NEW.status=3 BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BV5_Control(1,0,5,0,"Проверка перехода") && !QRange(1,0.1,380.0,1515.0,4.079) && BVJobs_Active(account)>0,"failed work cancellation prevents administrator teleport without losing active order");BV_SQL("DROP TRIGGER qa_teleport_job_fail");
    Check(BV5_Control(1,0,5,0,"Проверка перехода") && QRange(1,0.1,380.0,1515.0,4.079),"goto follows live target position and world");
    // The preceding fault-injection uses the original active job; admin-world fixture moves only after it.
    QAdminWorld();
    Check(!BV5_SaveGPS(0,1,false,"Новая точка GPS"),"GPS configuration is restricted to owner");
    QPos(1,605.0,2001.0,14.2);qInterior[1]=1;Check(!BV5_SaveGPS(1,1,false,"Новая точка GPS"),"GPS override refuses interior positions");qInterior[1]=0;
    BV_SQL("CREATE TEMP TRIGGER qa_gps_fail BEFORE INSERT ON audit WHEN NEW.kind='gps_config' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BV5_SaveGPS(1,1,false,"Новая точка GPS") && BVStaff_Teleport(1,1) && floatabs(qPos[1][0]-607.5)<0.01,"failed GPS audit leaves saved point and live configuration untouched");BV_SQL("DROP TRIGGER qa_gps_fail");QPos(1,605.0,2001.0,14.2);
    Check(BV5_SaveGPS(1,1,false,"Новая точка GPS") && BVStaff_Teleport(1,1) && floatabs(qPos[1][0]-605.0)<0.01,"owner can save deliberate point adjustment");
    QPos(1,0.0,0.0,0.0);BV5_LoadGPS();Check(BVStaff_Teleport(1,1) && floatabs(qPos[1][0]-605.0)<0.01,"GPS override reloads from durable database");
    Check(BV5_SaveGPS(1,1,true,"Вернуть точку GPS") && BVStaff_Teleport(1,1) && floatabs(qPos[1][0]-607.5)<0.01,"reset restores active-map source default");
    QJobPlace(1,4);gLastPacket[1]=gettime();new Float:coordinate;
    Check(!BV5_Coordinate("nan",coordinate) && !BV5_Coordinate("inf",coordinate) && !BV5_Coordinate("1e5",coordinate) && !BV5_Coordinate("--1",coordinate),"map coordinates reject nonfinite and malformed numeric strings");
    Check(BV5_Coordinate("-32.125",coordinate) && floatabs(coordinate+32.125)<0.001,"map decimal coordinate parser preserves signed fractions");
    Check(!BV5_MapPrompt(1,0,3001.0,0.0,4.0) && !BV5_MapPrompt(1,0,0.0,0.0,1501.0),"map prompt rejects out of bounds destination");
    BV2_GPS(1,8);Check(!BV5_MapPrompt(1,7),"client cannot claim a different server GPS target");
    Check(BV5_MapPrompt(1,8) && QRange(1,0.1,212.27,2854.0,4.198),"closing map with GPS only offers a teleport without moving actor");
    dialog=gDonateDialog[1];BV5_Dialog(1,dialog,0,0);Check(!BV5_MapTeleport(1) && QRange(1,0.1,212.27,2854.0,4.198),"cancel leaves position untouched and consumes pending request");
    BV5_Command(1,"/bvmapclosed 8");Check(gMapTeleportUntil[1]>gettime(),"real GPS map-close command opens server confirmation");
    dialog=gDonateDialog[1];BV5_Dialog(1,dialog,1,0);Check(QRange(1,0.1,-32.0,2717.0,4.05) && !BV5_Dialog(1,dialog,1,0),"confirmation teleports to exact server GPS point only once");
    BV5_Command(1,"/bvmapclosed 0 380.000 1515.000 4.079");Check(gMapTeleportUntil[1]>gettime(),"personal marker wire coordinates create confirmation");
    gMapTeleportUntil[1]=gettime()-1;Check(!BV5_MapTeleport(1) && QRange(1,0.1,-32.0,2717.0,4.05),"expired marker confirmation cannot move actor");
    Check(BV5_MapPrompt(1,0,380.0,1515.0,4.079),"personal marker can be proposed again");
    BV_SQL("CREATE TEMP TRIGGER qa_marker_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_marker_teleport' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BV5_MapTeleport(1) && QRange(1,0.1,-32.0,2717.0,4.05),"marker audit write failure prevents teleport");BV_SQL("DROP TRIGGER qa_marker_fail");
    Check(BV5_MapPrompt(1,0,380.0,1515.0,4.079) && BV5_MapTeleport(1) && QRange(1,0.1,380.0,1515.0,4.079),"personal marker applies actor position after explicit accepted request");
    BV5_MapPrompt(1,0,242.0,2897.0,4.05);BVStaff_Close(1);Check(!BV5_MapTeleport(1),"logout invalidates outstanding map teleport");
    BVStaff_Unlock(1);Check(BVStaff_Grant(other,2) && BVStaff_Unlock(0) && !BV5_MapPrompt(0,0,380.0,1515.0,4.079),"rank2 cannot use map teleport");
    BVStaff_Grant(other,3);BVStaff_Unlock(0);gLastPacket[0]=gettime();Check(BV5_MapPrompt(0,0,380.0,1515.0,4.079),"rank3 authorised staff may request map teleport");
    BVStaff_Grant(other,2);Check(!BV5_MapTeleport(0),"role revoked after prompt blocks actual teleport");BVStaff_Grant(other,4);BVStaff_Unlock(0);
    Check(BVStaff_Unlock(1),"owner authorised for stats and accessory commands");
    QStaffEdits(other,account);
    // Restore legacy restart invariants, retaining new coins/Gold as restart evidence.
    BV_SQL("DELETE FROM owned_vehicles WHERE account_id=2 AND id<>(SELECT min(id) FROM owned_vehicles WHERE account_id=2)");
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",base1,account);BV_SQL(query);BV5_SyncCash(account);
    QJobPlace(1,4);Check(BVJobs_Start(1,1),"new route can start after administrative teleport cancels previous work");QJobPlace(1,7);BVJobs_Tick(1);
    gNativeUI[0]=false;gNativeUI[1]=false;BVStaff_Close(1);return 1;
}

stock QStage5WeeklyShop() {
    new other=gA[0][aID];
    Check(BV5_Command(0,"/donate")==1 && gDonateAction[0]==2,"donate command opens the coins-only shop");
    BV5_Dialog(0,gDonateDialog[0],1,0);
    Check(gDonateAction[0]==5 && strfind(qDialogBody[0],"Silver\t30\t100")>=0 && strfind(qDialogBody[0],"Platinum\t7\t117")>=0,"catalogue exposes monthly and weekly offers");
    BV5_Dialog(0,gDonateDialog[0],1,3);
    new dialog=gDonateDialog[0],order=gDonateOrder[0],query[240];
    Check(order>0 && strfind(qDialogBody[0],"24 coins")>=0 && BV5_Coins(other)==0,"weekly menu quotes without spending coins");
    BV5_Dialog(0,dialog,1,0);
    Check(!BV5_Dialog(0,dialog,1,0) && BV5_Coins(other)==0 && BVVIP_ReserveCount(other)==0,"insufficient coins/repeat confirm grant nothing");
    Check(BVStaff_Unlock(1),"weekly fixture opens a separate founder session");
    new grant=QStage5Request(0,3,24);
    Check(grant>0 && BV5_ApplyStaff(1,grant) && BV5_Coins(other)==24,"weekly fixture funds one purchase");
    Check(BV5_Command(0,"/donat")==1 && gDonateAction[0]==2,"legacy shop alias still works");
    BV5_Dialog(0,gDonateDialog[0],1,0);BV5_Dialog(0,gDonateDialog[0],1,3);
    order=gDonateOrder[0];dialog=gDonateDialog[0];
    format(query,sizeof query,"SELECT count(*) AS value FROM donate_orders WHERE id=%d AND account_id=%d AND tier=1 AND days=7 AND cost=24 AND status=0",order,other);
    Check(order>0 && Scalar(query)==1,"weekly SKU snapshots terms in the order");
    BV5_Dialog(0,dialog,1,0);
    Check(BV5_Coins(other)==0 && BVVIP_ReserveCount(other)==1 && BVVIP_Slots(other)==3,"weekly debit and reserved pass commit without auto-activation");
    format(query,sizeof query,"SELECT count(*) AS value FROM coin_ledger WHERE account_id=%d AND operation_key='vipshop:%d' AND amount=-24",other,order);
    Check(!BV5_Dialog(0,dialog,1,0) && !BV5_Buy(0,order) && Scalar(query)==1 && BVVIP_ReserveCount(other)==1,"weekly buy replay cannot debit or award twice");
    BV5_Command(0,"/back");BV5_Dialog(0,gDonateDialog[0],1,0);
    new started=gettime();BV5_Dialog(0,gDonateDialog[0],1,0);
    new tier,expires;BVVIP_Get(other,tier,expires);
    Check(tier==1 && expires>=started+7*86400 && expires<=gettime()+7*86400 && BVVIP_ReserveCount(other)==0,"reserve confirmation activates exactly seven days");
    BVStaff_Close(1);
}
