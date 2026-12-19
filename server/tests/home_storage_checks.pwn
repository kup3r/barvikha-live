// Called while player 1 holds the first real paid test lease. Controlled
// inventory/lease/position changes never reach a production server.
stock bool:QHomeBag(account,qty){
    new sql[220];
    if(qty)format(sql,sizeof sql,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,1,%d) ON CONFLICT(account_id,item_id) DO UPDATE SET qty=excluded.qty",account,qty);
    else format(sql,sizeof sql,"DELETE FROM inventory WHERE account_id=%d AND item_id=1",account);
    return BV_SQL(sql);
}
stock QHomeDialog(playerid,bool:desk=false){
    BVHousing_Command(playerid,desk ? "/housing reclaim":"/housing storage");return gHomeIntent[playerid][hsDialog];
}
stock QHomeStorage(rental,house){
    new owner=gA[1][aID],other=gA[0][aID],original=BVStage_Qty(owner,BV_ITEM_BREAD),sql[430],dlg,paid,ends,live,marker,now=gettime();
    new Float:x,Float:y,Float:z,Float:dx,Float:dy,Float:dz;
    GetPlayerPos(1,x,y,z);BVPublicSitePosition(4,dx,dy,dz);
    Check(QHomeBag(owner,2) && BVHome_Bread(owner,rental)==0,"private cupboard is empty before first deposit");
    BVHousing_Command(1,"/housing mine");
    Check(strfind(qDialogBody[1],"Личный шкаф")>=0,"paid household menu exposes cupboard");
    BVHousing_Dialog(1,qDialog[1],1,2);dlg=gHomeIntent[1][hsDialog];
    Check(dlg>=14000 && dlg<14500 && strfind(qDialogBody[1],"Положить 1 хлеб")>=0 && strfind(qDialogBody[1],"Забрать 1 хлеб")>=0,"cupboard shows both one-item actions");
    BVHousing_Dialog(1,dlg,1,0);BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1 && gHomeIntent[1][hsDialog]!=dlg && gHomeIntent[1][hsDialog]>=14000,
        "one deposit plus duplicate reply moves exactly one bread, refreshed menu has a new one-shot id");
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,0,0);BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1,"cancel consumes cupboard selection");
    dlg=QHomeDialog(1);QPos(1,x+60.0,y,z);BVHousing_Dialog(1,dlg,1,0);QPos(1,x,y,z);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1,"moved renter cannot move bread through stale home dialog");
    dlg=QHomeDialog(1);gA[1][aID]=other;BVHousing_Dialog(1,dlg,1,1);gA[1][aID]=owner;
    Check(BVHome_Bread(owner,rental)==1 && BVHome_Bread(other,rental)==0 && !QHomeDialog(0),"another account does not gain access to renter's contents");
    dlg=QHomeDialog(1);gAuthEpoch[1]++;BVHousing_Dialog(1,dlg,1,1);gAuthEpoch[1]--;
    dlg=QHomeDialog(1);gA[1][aSession]++;BVHousing_Dialog(1,dlg,1,1);gA[1][aSession]--;
    dlg=QHomeDialog(1);gHomeIntent[1][hsUntil]=gettime();BVHousing_Dialog(1,dlg,1,1);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1,"account epoch, session and timeout guards preserve balances");
    dlg=QHomeDialog(1);qInterior[1]=5;BVHousing_Dialog(1,dlg,1,0);qInterior[1]=0;
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1,"interior change after opening denies deposit");
    dlg=QHomeDialog(1);gLastPacket[1]=gettime()-4;BVHousing_Dialog(1,dlg,1,0);gLastPacket[1]=gettime();
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1,"stale position denies access");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_cup_audit BEFORE INSERT ON audit WHEN NEW.kind IN('cupboard_put','cupboard_take') BEGIN SELECT RAISE(ABORT,'fixture'); END"),"install failure after both inventory writes");
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,0);dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,1);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1 && BV_SQL("DROP TRIGGER qa_cup_audit"),"late audit failures roll back deposit and withdrawal");
    Check(QHomeBag(owner,100),"seed full inventory bread stack");
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,1);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==100 && QHomeBag(owner,0),"stack at 100 blocks withdrawal, no lost item");
    new slots=BVStage_CountItems(owner);
    for(new i=slots;i<BV_INVENTORY_SLOTS;i++){
        format(sql,sizeof sql,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1)",owner,9900+i);BV_SQL(sql);
    }
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,1);
    Check(BVStage_CountItems(owner)==BV_INVENTORY_SLOTS && BVStage_Qty(owner,1)==0 && BVHome_Bread(owner,rental)==1,"48 occupied slots cannot pull a new bread stack");
    format(sql,sizeof sql,"DELETE FROM inventory WHERE account_id=%d AND item_id>=9900",owner);Check(BV_SQL(sql),"remove synthetic filler slots");
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,1);BVHousing_Dialog(1,dlg,1,1);
    Check(BVStage_Qty(owner,1)==1 && BVHome_Bread(owner,rental)==0,"withdrawal consumes last cupboard row and cannot replay");
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,0);
    Check(BVStage_Qty(owner,1)==0 && BVHome_Bread(owner,rental)==1,"deposit last bread frees inventory slot");
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,0);
    Check(BVStage_Qty(owner,1)==0 && BVHome_Bread(owner,rental)==1,"empty inventory cannot create cupboard bread");
    format(sql,sizeof sql,"UPDATE housing_cupboards SET bread=100 WHERE rental_id=%d",rental);
    Check(BV_SQL(sql) && QHomeBag(owner,1),"simulate full cupboard");
    dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==100 && BVStage_Qty(owner,1)==1,"full cupboard cannot consume additional inventory");
    format(sql,sizeof sql,"UPDATE housing_cupboards SET bread=1 WHERE rental_id=%d",rental);BV_SQL(sql);
    Check(!QHomeDialog(1,true),"bureau refuses an accessible active lease");
    dlg=QHomeDialog(1);format(sql,sizeof sql,"UPDATE map_markers SET status=3 WHERE seq=%d",house-BV_MARKER_OFFSET);BV_SQL(sql);
    BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1 && !QHomeDialog(1) && !QHomeDialog(1,true),"archiving invalidates open cupboard; remote bureau not allowed");
    QPos(1,dx,dy,dz);dlg=QHomeDialog(1,true);
    Check(dlg>=14000 && strfind(qDialogBody[1],"Положить")<0,"archived active lease gets retrieval only at station");
    BVHousing_Dialog(1,dlg,1,1);BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==1,"forged bureau row and repeated reply are harmless");
    dlg=QHomeDialog(1,true);format(sql,sizeof sql,"UPDATE map_markers SET status=2 WHERE seq=%d",house-BV_MARKER_OFFSET);BV_SQL(sql);
    BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1,"republished active home invalidates bureau selection");
    Check(BVHousing_Current(owner,now,live,marker,paid,ends) && live==rental,"read original lease for controlled expiry");
    format(sql,sizeof sql,"UPDATE housing_rentals SET started_at=%d,expires_at=%d WHERE id=%d",now-86400,now,rental);BV_SQL(sql);
    dlg=QHomeDialog(1,true);
    Check(dlg>=14000 && !QHomeDialog(0,true),"exact expiry opens owner's bureau without waiting for a timer");
    QPos(1,x,y,z);BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==1 && BVStage_Qty(owner,1)==1,"walking off before bureau confirmation preserves goods");
    // Old rental closed, same property gets a new tenant. No charges/seeds in production.
    format(sql,sizeof sql,"UPDATE housing_rentals SET started_at=%d,expires_at=%d,status=2,closed_at=%d WHERE id=%d",ends-86400,ends,now,rental);BV_SQL(sql);
    format(sql,sizeof sql,"INSERT INTO housing_rentals(marker_seq,account_id,paid,started_at,expires_at,status) VALUES(%d,%d,1,%d,%d,1)",house-BV_MARKER_OFFSET,other,now,now+86400);BV_SQL(sql);
    new otherLease=Scalar("SELECT last_insert_rowid() AS value");gLastPacket[0]=gettime();
    dlg=QHomeDialog(0);
    Check(otherLease!=rental && dlg>=14000 && BVHome_Bread(other,otherLease)==0 && strfind(qDialogBody[0],"в шкафу 0/100")>=0,"next tenant sees a new empty cupboard");
    BVHousing_Dialog(0,dlg,1,1);
    Check(BVHome_Bread(owner,rental)==1 && BVHome_Bread(other,otherLease)==0,"new tenant cannot withdraw previous tenant's goods");
    QPos(1,dx,dy,dz);gLastPacket[1]=gettime();dlg=QHomeDialog(1,true);BVHousing_Dialog(1,dlg,1,0);BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==0 && BVStage_Qty(owner,1)==2 && !QHomeDialog(1,true),"old renter retrieves exactly once while another account holds the house");
    format(sql,sizeof sql,"DELETE FROM housing_rentals WHERE id=%d",otherLease);BV_SQL(sql);
    format(sql,sizeof sql,"UPDATE housing_rentals SET status=1,closed_at=NULL WHERE id=%d",rental);BV_SQL(sql);
    QPos(1,x,y,z);dlg=QHomeDialog(1);BVHousing_Dialog(1,dlg,1,0);
    Check(BVHome_Bread(owner,rental)==1 && QHomeBag(owner,original),"leave exactly one stored item for restart, restore fixture inventory");
    return 1;
}
