// Called after the family's normal transfer/rejoin scenario: 1 is leader, 0 is a member.
stock QCFOpen(p) {BVCF_Menu(p);return gCFWindow[p][cfDialog];}
stock QCFCheck(family) {
    new r,ph,one,ledger=Scalar("SELECT count(*) AS value FROM wallet_ledger"),inv=Scalar("SELECT sum(qty) AS value FROM inventory");
    new Float:pos[2][3],packet[2],world[2],interior[2],bool:spawn[2],Float:health[2],PLAYER_STATE:savedState[2],bool:frozen[2];
    for(new p=0;p<2;p++){
        QGetPos(p,pos[p][0],pos[p][1],pos[p][2]);packet[p]=gLastPacket[p];world[p]=qWorld[p];interior[p]=qInterior[p];
        spawn[p]=gSpawned[p];health[p]=gA[p][aHealth];savedState[p]=qTestVehicleState[p];frozen[p]=gStaffFrozen[p];
        gSpawned[p]=true;gA[p][aHealth]=100.0;qTestVehicleState[p]=PLAYER_STATE_ONFOOT;gStaffFrozen[p]=false;
    }
    Check(BVCF_Command(0,"/fcontract") && !BVCF_Command(0,"/fcontracts") && strfind(qDialogBody[0],"Ожидать лидера")>=0,
        "civic dispatch command opens only the current member's family");
    QJobSendDialog(0,QCFOpen(0),1,0);
    Check(BVCF_State(family,r,ph,one) && r==0 && ph==0,"ordinary member cannot issue a civic dispatch");
    BVFamily_Menu(1);BV4_Dialog(1,gMenuDialog[1],1,3,"");new stale=gCFWindow[1][cfDialog];
    Check(stale>=BVCF_BASE && strfind(qDialogBody[1],"Взять контракт")>=0,"leader can open the dispatch from the real family menu");
    gAuthEpoch[1]++;QJobSendDialog(1,stale,1,0);
    Check(BVCF_State(family,r,ph,one) && !r,"old auth epoch cannot issue dispatch");
    stale=QCFOpen(1);gCFWindow[1][cfIssued]-=60;QJobSendDialog(1,stale,1,0);
    Check(BVCF_State(family,r,ph,one) && !r,"expired civic input cannot issue dispatch");
    new q[185];stale=QCFOpen(1);
    if(BV_Begin()){
        format(q,sizeof q,"DELETE FROM family_members WHERE account_id=%d",gA[0][aID]);BV_SQL(q);QJobSendDialog(1,stale,1,0);
        Check(BVCF_State(family,r,ph,one) && !r,"single-member family cannot open a cooperative delivery");
        BV_Rollback();
    }
    stale=QCFOpen(1);QJobSendDialog(1,stale,1,0);QJobSendDialog(1,stale,1,0);
    Check(BVCF_State(family,r,ph,one) && r>0 && ph==1 && !one && Scalar("SELECT count(*) AS value FROM family_civic_runs")==1,
        "leader issues one order; replay cannot duplicate it");
    new run=r;
    QJobPlace(1,3);QJobSendDialog(1,QCFOpen(1),1,0);
    QJobPlace(1,5);qWorld[1]=5;QJobSendDialog(1,QCFOpen(1),1,0);qWorld[1]=0;
    qInterior[1]=9;QJobSendDialog(1,QCFOpen(1),1,0);qInterior[1]=0;
    qTestVehicleState[1]=PLAYER_STATE_DRIVER;QJobSendDialog(1,QCFOpen(1),1,0);qTestVehicleState[1]=PLAYER_STATE_ONFOOT;
    gStaffFrozen[1]=true;QJobSendDialog(1,QCFOpen(1),1,0);gStaffFrozen[1]=false;
    gLastPacket[1]=gettime()-8;QJobSendDialog(1,QCFOpen(1),1,0);
    Check(BVCF_State(family,r,ph,one) && ph==1 && !one,"wrong place, world, interior, vehicle, freeze or stale movement cannot earn the first stamp");
    QJobPlace(1,5);
    BV_SQL("INSERT INTO gps_overrides(site_id,x,y,z,updated_by,at) VALUES(5,310,2850,4,1,1)");BV5_LoadGPS();
    QJobSendDialog(1,QCFOpen(1),1,0);
    Check(BVCF_State(family,r,ph,one) && ph==1,"old station position is refused after runtime GPS override");
    stale=QCFOpen(0);QPos(1,310.0,2850.0,4.0);gLastPacket[1]=gettime();
    QJobSendDialog(1,QCFOpen(1),1,0);
    BV_SQL("DELETE FROM gps_overrides WHERE site_id=5");BV5_LoadGPS();
    QJobPlace(0,3);QJobSendDialog(0,stale,1,0);
    QJobPlace(1,3);QJobSendDialog(1,QCFOpen(1),1,0);
    Check(BVCF_State(family,r,ph,one) && r==run && ph==2 && one==gA[1][aID],"new station confirms first stamp; old-stage dialog and same account cannot close dispatch");
    stale=QCFOpen(0);gA[0][aSession]++;QJobSendDialog(0,stale,1,0);gA[0][aSession]--;
    Check(BVCF_State(family,r,ph,one) && ph==2,"old account session cannot deliver");
    stale=QCFOpen(0);
    if(BV_Begin()){
        format(q,sizeof q,"DELETE FROM family_members WHERE account_id=%d",gA[0][aID]);BV_SQL(q);
        QJobSendDialog(0,stale,1,0);Check(BVCF_State(family,r,ph,one) && ph==2 && !gCFWindow[0][cfDialog],"departed participant cannot deliver or read a fresh private form");
        BV_Rollback();
    }
    if(BV_Begin()){
        format(q,sizeof q,"DELETE FROM family_members WHERE account_id=%d",gA[1][aID]);BV_SQL(q);QJobSendDialog(0,QCFOpen(0),1,0);
        Check(BVCF_State(family,r,ph,one) && ph==1 && !one,"departed first actor reopens pickup instead of stranding the family or granting stale credit");
        BV_Rollback();
    }
    BV_SQL("CREATE TEMP TRIGGER qa_cf_fail BEFORE UPDATE ON family_civic_runs BEGIN SELECT RAISE(ABORT,'fixture'); END");
    QJobSendDialog(0,QCFOpen(0),1,0);BV_SQL("DROP TRIGGER qa_cf_fail");
    Check(BVCF_State(family,r,ph,one) && ph==2,"failed DB write never marks a delivery complete");
    // Fail the second participant's BP write; neither delivery, first participant's mark nor XP may commit.
    new x1,x2,xp,pr,season=BVBP_SeasonAt(gettime());
    BVBP_State(gA[1][aID],season,x1,pr);BVBP_State(gA[0][aID],season,x2,pr);
    format(q,sizeof q,"CREATE TEMP TRIGGER qa_bp_post_fail BEFORE INSERT ON bp_quest_marks WHEN NEW.quest=4 AND NEW.account_id=%d BEGIN SELECT RAISE(ABORT,'fixture'); END",gA[0][aID]);
    BV_SQL(q);QJobPlace(0,3);QJobSendDialog(0,QCFOpen(0),1,0);BV_SQL("DROP TRIGGER qa_bp_post_fail");
    Check(BVCF_State(family,r,ph,one) && ph==2 && Scalar("SELECT count(*) AS value FROM bp_quest_marks WHERE quest=4")==0 &&
        BVBP_State(gA[1][aID],season,xp,pr) && xp==x1,"BP quests: failed second award rolls back first actor's XP and the family delivery");
    QJobPlace(0,3);stale=QCFOpen(0);QJobSendDialog(0,stale,1,0);QJobSendDialog(0,stale,1,0);
    Check(BVBP_State(gA[1][aID],season,xp,pr) && xp==x1+100 && BVBP_State(gA[0][aID],season,xp,pr) && xp==x2+100 &&
        Scalar("SELECT count(*) AS value FROM bp_quest_marks WHERE quest=4")==2,"BP quests: real cooperative delivery + replay pays both actors once");
    Check(BVCF_State(family,r,ph,one) && r==run && !ph && Scalar("SELECT count(*) AS value FROM family_civic_runs WHERE active IS NULL")==1,
        "second distinct member completes at the medical centre, exactly once");
    QJobSendDialog(0,QCFOpen(0),1,1);Check(strfind(qDialogTitle[0],"Журнал")>=0 && strfind(qDialogBody[0],"медцентр: #")>=0,
        "members see actual recorded receipts from the family history");
    QJobSendDialog(1,QCFOpen(1),1,0);QJobPlace(1,5);QJobSendDialog(1,QCFOpen(1),1,0);
    Check(BVCF_State(family,r,ph,one) && r!=run && ph==2 && one==gA[1][aID] && ledger==Scalar("SELECT count(*) AS value FROM wallet_ledger") &&
        inv==Scalar("SELECT sum(qty) AS value FROM inventory"),"next delivery can coexist with closed history; no money or inventory side effects");
    for(new p=0;p<2;p++){
        QPos(p,pos[p][0],pos[p][1],pos[p][2]);gLastPacket[p]=packet[p];qWorld[p]=world[p];qInterior[p]=interior[p];
        gSpawned[p]=spawn[p];gA[p][aHealth]=health[p];qTestVehicleState[p]=savedState[p];gStaffFrozen[p]=frozen[p];BVCF_Reset(p);
    }
}
