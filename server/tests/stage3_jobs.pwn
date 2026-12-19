stock QJobPlace(playerid,site) {
    // Independent known-floor fixtures, also recorded in the map validation.
    switch(site){
        case 1:QPos(playerid,607.5,2000.0,14.2);
        case 2:QPos(playerid,-710.0,2224.0,29.05);
        case 3:QPos(playerid,380.0,1515.0,4.079);
        case 4:QPos(playerid,212.27,2854.0,4.198);
        case 5:QPos(playerid,242.0,2897.0,4.05);
        case 6:QPos(playerid,215.0,2854.0,4.198);
        case 7:QPos(playerid,-335.0,1842.0,4.05);
        case 8:QPos(playerid,-32.0,2717.0,4.05);
        default:return 0;
    }
    qInterior[playerid]=0;qWorld[playerid]=0;gLastPacket[playerid]=gettime();return 1;
}
stock QJobReady(run) {
    new query[180];format(query,sizeof query,"UPDATE route_runs SET seconds=required_seconds WHERE id=%d",run);return BV_SQL(query);
}
stock QJobSendDialog(playerid,dialogid,response,listitem) {
    new input[1];return OnDialogResponse(playerid,dialogid,response,listitem,input);
}
stock QJobAskCancel(playerid,packing) {
    BVJobs_Command(playerid,"/jobs");
    new menu=qDialog[playerid];
    QJobSendDialog(playerid,menu,1,packing ? 1:3);
    return qDialog[playerid];
}
stock QPackingCancel() {
    new account=gA[1][aID],cash=qCash[1];
    Check(BVStage_Start(1),"packing cancellation fixture starts a real order");
    new run=BVStage_ActiveRun(account),dialogid=QJobAskCancel(1,1);
    Check(dialogid>=BV_JOB_CANCEL_MIN && qDialogStyle[1]==_:DIALOG_STYLE_MSGBOX &&
        strfind(qDialogBody[1],"Материал вернётся")>=0 && BVStage_ActiveRun(account)==run &&
        BVStage_Qty(account,BV_ITEM_MATERIAL)==1 && qCash[1]==cash,"packing preview leaves the unpaid order and material intact");
    QJobSendDialog(1,dialogid,0,-1);QJobSendDialog(1,dialogid,1,-1);
    Check(BVStage_ActiveRun(account)==run && BVStage_Qty(account,BV_ITEM_MATERIAL)==1,"packing decline consumes the old confirmation");
    dialogid=QJobAskCancel(1,1);
    gLastPacket[1]=gettime();BVStage_TickJob(1);BVStage_TickJob(1);
    QJobSendDialog(1,dialogid,1,-1);
    Check(BVStage_CancelPhase(1,run)==2 && BVStage_Qty(account,BV_ITEM_PARCEL)==1 && qCash[1]==cash,
        "a pending confirmation cannot cancel a parcel after the packing phase advances");
    dialogid=QJobAskCancel(1,1);
    Check(strfind(qDialogBody[1],"Готовая посылка")>=0 && strfind(qDialogBody[1],"готов к сдаче")>=0,"ready packing confirmation names the actual reserved item");
    QJobSendDialog(1,dialogid,1,-1);QJobSendDialog(1,dialogid,1,-1);
    Check(BVStage_ActiveRun(account)==0 && !BVStage_Qty(account,BV_ITEM_PARCEL) && qCash[1]==cash,
        "explicit packing cancellation returns a finished parcel without payment, once");
}
stock QStage3Jobs() {
    new account=gA[1][aID],base=qCash[1],query[300],data[BV_ROUTE_DATA];
    gNativeUI[1]=false;gA[1][aHealth]=100.0;gSpawned[1]=true;QJobPlace(1,4);QPackingCancel();
    qWorld[1]=1;Check(!BVJobs_Start(1,1),"route work cannot begin in a private virtual world");qWorld[1]=0;
    QJobPlace(1,7);Check(!BVJobs_Start(1,1),"route work requires the configured employment point");
    QJobPlace(1,4);Check(!BVJobs_Start(1,3),"unknown route job kind is rejected");
    BVJobs_Command(1,"/jobs");new jobsDialog=qDialog[1];
    Check(strfind(qDialogBody[1],"Статистика работ")>=0,"jobs adds statistics after existing choices");
    BVJobs_Dialog(1,jobsDialog,1,4);
    Check(strfind(qDialogBody[1],"Курьер: 0 зак. · 0 эт. · 0 XP")>=0 && strfind(qDialogBody[1],"Маршрутного заказа нет")>=0 && !BVJobs_Active(account),
        "new player sees honest zeroes without starting work");
    Check(BVJobs_Start(1,1),"courier starts at the real configured transport point");
    new run=BVJobs_Active(account);Check(run>0 && BVStage_Qty(account,BV_ITEM_COURIER)==1,"route reserves exactly one bound parcel");
    BV2_GPS(1,0);BVQuest_Command(1,"/quests");
    Check(strfind(qDialogBody[1],"Этап 1/3")>=0 && strfind(qDialogBody[1],"0/20 с")>=0,"journal reads actual active job step and time");
    BVQuest_Reply(1,gQuestDialog[1],1,1);
    Check(gGPSNext[1]==BVJobs_Site(1,0) && BVQuest_Stage(account)==2,"active job shortcut routes to exact required current work site");

    Check(!BVJobs_Start(1,2) && !BVStage_Start(1),"route and packing orders are mutually exclusive");
    Check(!BVJobs_Complete(0,run,0),"another account cannot claim a route reward");
    QJobPlace(1,7);BVJobs_Tick(1);BVJobs_Read(account,run,data);
    Check(data[jrSeconds]==1 && !BVJobs_Complete(1,run,0),"route requires committed work before handing in");
    BVJobs_Command(1,"/jobs");jobsDialog=qDialog[1];
    Check(strfind(qDialogBody[1],"Статистика работ")>=0,"active job menu has statistics shortcut");
    BVJobs_Dialog(1,jobsDialog,1,4);BVJobs_Dialog(1,jobsDialog,1,3);
    Check(strfind(qDialogBody[1],"этап 1/3 · 1/20 с")>=0 && strfind(qDialogBody[1],"GPS 7:")>=0 && BVJobs_Active(account)==run && qCash[1]==base,
        "current server job is shown and replay cannot cancel it");

    gLastPacket[1]=gettime()-5;BVJobs_Tick(1);BVJobs_Read(account,run,data);
    Check(data[jrSeconds]==1,"stale player sync cannot advance route work");gLastPacket[1]=gettime();
    QJobReady(run);QJobPlace(1,4);Check(!BVJobs_Complete(1,run,0),"ready route cannot pay away from its destination");
    QJobPlace(1,7);qInterior[1]=5;Check(!BVJobs_Complete(1,run,0),"route cannot pay in an unrelated interior");qInterior[1]=0;
    gA[1][aHealth]=0.0;Check(!BVJobs_Complete(1,run,0),"dead player cannot hand in a route");gA[1][aHealth]=100.0;
    format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d",account,BV_ITEM_COURIER);BV_SQL(query);
    Check(!BVJobs_Complete(1,run,0) && qCash[1]==base,"missing bound parcel cannot produce money");
    format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1)",account,BV_ITEM_COURIER);BV_SQL(query);
    BV_SQL("CREATE TEMP TRIGGER qa_route_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='route_pay' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVJobs_Complete(1,run,0),"route payout respects a real SQLite write failure");
    BVJobs_Read(account,run,data);Check(data[jrStep]==0 && qCash[1]==base && BVStage_Qty(account,BV_ITEM_COURIER)==1,"failed route payout rolls progress, item and money back together");
    BV_SQL("DROP TRIGGER qa_route_fail");
    BV2_Command(1,"/gps 7");
    Check(!gGPSJobRun[1] && gGPSNext[1]==7,"manual same-ID choice relinquishes job waypoint ownership");
    BV2_Command(1,"/bvui2");
    Check(!gGPSJobRun[1] && gGPSNext[1]==7,"native handshake preserves the independent current target");gNativeUI[1]=false;
    new oldPhase=QJobAskCancel(1,0);
    Check(BVJobs_Complete(1,run,0) && qCash[1]==base+BV_COURIER_PAY,"first courier stage pays once after commit");
    QJobSendDialog(1,oldPhase,1,-1);
    Check(BVJobs_Read(account,run,data) && data[jrStep]==1 && BVStage_Qty(account,BV_ITEM_COURIER)==1 &&
        qCash[1]==base+BV_COURIER_PAY && gGPSNext[1]==7,"route phase change rejects an old confirmation without changing cash, item or manual GPS");
    Check(gGPSNext[1]==7 && !gGPSJobRun[1],"successful stage handover does not replace manually selected same-ID target");
    Check(!BVJobs_Complete(1,run,0) && qCash[1]==base+BV_COURIER_PAY,"repeated stage confirmation cannot duplicate cash");
    Check(BVQuest_Stage(account)==2,"partial work does not complete starter job objective");
    BVJobs_Mark(1);
    QJobReady(run);QJobPlace(1,BVJobs_Site(1,1));BV2_CheckGPS(1);
    Check(!gGPSNext[1] && gGPSJobRun[1]==run,"arrival closes checkpoint but retains exact job continuation intent");
    BVJobs_Command(1,"/work");
    Check(gGPSNext[1]==BVJobs_Site(1,2) && gGPSJobRun[1]==run,"owned waypoint advances after actual arrival and handover");
    BV2_Command(1,"/gps 8");
    QJobReady(run);QJobPlace(1,BVJobs_Site(1,2));
    BV_SQL("CREATE TEMP TRIGGER qa_quest_work_audit BEFORE INSERT ON audit WHEN NEW.kind='route_completed' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BVJobs_Command(1,"/work");
    Check(BVQuest_Stage(account)==2 && BVJobs_Active(account)==run,"final job audit rollback also rolls back quest advancement");
    BV_SQL("DROP TRIGGER qa_quest_work_audit");
    BVJobs_Command(1,"/work");
    Check(BVQuest_Stage(account)==3,"actual final /work handover advances job objective");
    Check(gGPSNext[1]==8 && !gGPSJobRun[1],"final paid handover preserves manual navigation");
    Check(BVJobs_Active(account)==0 && BVStage_Qty(account,BV_ITEM_COURIER)==0,"finished courier route removes only its bound parcel");
    Check(!BVJobs_Complete(1,run,2) && qCash[1]==base+3*BV_COURIER_PAY,"completed route cannot be paid again");
    Check(BVJobs_Progress(account,1)==3 && gA[1][aXP]==6,"courier professional and character progress are stored");
    Check(Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='route_pay'")==3,"one ledger record exists per completed route stage");
    QJobPlace(1,4);Check(BVJobs_Start(1,2),"maintenance job has its own persisted contract");run=BVJobs_Active(account);
    Check(BVStage_Qty(account,BV_ITEM_TOOLS)==1,"maintenance reserves its actual tool item");
    QJobReady(run);QJobPlace(1,BVJobs_Site(2,0));Check(BVJobs_Complete(1,run,0),"maintenance completes its own public-site task");
    new earned=qCash[1];Check(earned==base+3*BV_COURIER_PAY+BV_MAINTENANCE_PAY,"job rates are snapshotted separately");
    BV2_Command(1,"/gps 1");
    new cancelID=QJobAskCancel(1,0);
    Check(cancelID>=BV_JOB_CANCEL_MIN && qDialogStyle[1]==_:DIALOG_STYLE_MSGBOX && strfind(qDialogBody[1],"этап 2/3")>=0 &&
        strfind(qDialogBody[1],"уже полученные деньги и опыт останутся")>=0 && BVJobs_Active(account)==run &&
        BVStage_Qty(account,BV_ITEM_TOOLS)==1 && qCash[1]==earned && gGPSNext[1]==1,"route preview explains impact but leaves order, item, earnings and GPS untouched");
    QJobSendDialog(1,cancelID,0,-1);QJobSendDialog(1,cancelID,1,-1);
    Check(BVJobs_Active(account)==run && BVStage_Qty(account,BV_ITEM_TOOLS)==1,"route decline consumes the old confirmation");
    cancelID=QJobAskCancel(1,0);gJobCancel[1][jcIssued]-=BV_JOB_CANCEL_SECONDS;
    QJobSendDialog(1,cancelID,1,-1);
    Check(BVJobs_Active(account)==run && !gJobCancel[1][jcDialog],"expiry blocks and consumes the route confirmation");
    cancelID=QJobAskCancel(1,0);gAuthEpoch[1]++;
    QJobSendDialog(1,cancelID,1,-1);gAuthEpoch[1]--;
    Check(BVJobs_Active(account)==run && !gJobCancel[1][jcDialog],"auth epoch change invalidates a route confirmation");
    cancelID=QJobAskCancel(1,0);gA[1][aSession]++;
    QJobSendDialog(1,cancelID,1,-1);gA[1][aSession]--;
    Check(BVJobs_Active(account)==run && !gJobCancel[1][jcDialog],"session change invalidates a route confirmation");
    cancelID=QJobAskCancel(1,0);gA[1][aID]=gA[0][aID];
    QJobSendDialog(1,cancelID,1,-1);gA[1][aID]=account;
    Check(BVJobs_Active(account)==run && !gJobCancel[1][jcDialog],"a different account on the same slot cannot confirm the old player's order");
    cancelID=QJobAskCancel(1,0);BVJobs_Command(1,"/jobstats");QJobSendDialog(1,cancelID,1,-1);
    Check(BVJobs_Active(account)==run && !gJobCancel[1][jcDialog],"opening another work dialog invalidates the earlier prompt");
    cancelID=QJobAskCancel(1,0);
    BV_SQL("CREATE TEMP TRIGGER qa_cancel_failure BEFORE INSERT ON audit WHEN NEW.kind='route_cancelled' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    QJobSendDialog(1,cancelID,1,-1);
    BV_SQL("DROP TRIGGER qa_cancel_failure");
    QJobSendDialog(1,cancelID,1,-1);
    Check(BVJobs_Active(account)==run && BVStage_Qty(account,BV_ITEM_TOOLS)==1 && !gJobCancel[1][jcDialog],
        "failed SQLite cancellation rolls back and an old response cannot retry it");
    cancelID=QJobAskCancel(1,0);
    QJobSendDialog(1,cancelID,1,-1);QJobSendDialog(1,cancelID,1,-1);
    Check(BVJobs_Active(account)==0 && qCash[1]==earned && BVStage_Qty(account,BV_ITEM_TOOLS)==0,
        "explicit route cancellation returns tools with no unearned payout, once");
    Check(gGPSNext[1]==1 && !gGPSJobRun[1],"cancelling a job does not clear a manual waypoint");
    Check(!BVJobs_Cancel(1,run) && !BVJobs_Complete(1,run,1),"cancelled contract cannot be cancelled or paid twice");
    QJobPlace(1,4);Check(BVJobs_Start(1,1),"another order can start after normal cancellation");
    new oldConfirm=QJobAskCancel(1,0);
    gSpawned[1]=false;Check(BVJobs_Stop(1) && BVJobs_Active(account)==0 && BVStage_Qty(account,BV_ITEM_COURIER)==0 && qCash[1]==earned,"death cleanup removes bound work without reward");gSpawned[1]=true;
    Check(!gGPSNext[1] && !gGPSJobRun[1],"cancelling the owning job clears its waypoint");
    Check(BVJobs_Start(1,1),"final incomplete courier order starts for real restart regression");
    new current=BVJobs_Active(account),freshConfirm=QJobAskCancel(1,0);
    QJobSendDialog(1,oldConfirm,1,-1);
    Check(oldConfirm!=freshConfirm && BVJobs_Active(account)==current && gJobCancel[1][jcDialog]==freshConfirm &&
        BVStage_Qty(account,BV_ITEM_COURIER)==1,"delayed old route reply cannot consume or cancel the replacement order's active confirmation");
    QJobSendDialog(1,freshConfirm,0,-1);
    new savedSerial=gJobCancelSerial[1];
    gJobCancelSerial[1]=BV_JOB_CANCEL_MAX-BV_JOB_CANCEL_MIN;
    Check(QJobAskCancel(1,0)==BV_JOB_CANCEL_MAX,"last confirmation uses the valid signed 16-bit dialog ID");
    QJobSendDialog(1,BV_JOB_CANCEL_MAX,0,-1);QJobAskCancel(1,0);
    Check(!gJobCancel[1][jcDialog] && BVJobs_Active(account)==current,"exhausted IDs fail closed instead of wrapping to an old prompt");
    gJobCancelSerial[1]=savedSerial;
    QJobPlace(1,7);BVJobs_Tick(1);BVAuth_Capture(1);BVAuth_Save(1);
    BVJobs_Read(account,0,data);Check(data[jrSeconds]==1 && data[jrStep]==0,"only committed active work is left for process restart");
    gGPSNext[1]=0;gGPSJobRun[1]=0;gGPSManual[1]=false; // New session starts with empty transient GPS state.
    BV2_Command(1,"/bvui2");Check(gGPSNext[1]==7,"native UI handshake restores the persisted work destination after reconnect");gNativeUI[1]=false;
    Check(BVJobs_Progress(account,2)==1 && gA[1][aXP]==9,"maintenance experience is independent and survives cancellation");
    new before=qDialog[0];
    Check(!BVJobs_Command(0,"/jobstats 2") && qDialog[0]==before,"jobstats rejects another account argument");
    BVJobs_Command(0,"/jobstats");
    Check(strfind(qDialogBody[0],"Курьер: 0 зак. · 0 эт. · 0 XP")>=0,"another account's completed work never appears");
    BVJobs_Command(1,"/jobstats");
    Check(strfind(qDialogBody[1],"Курьер: 1 зак. · 3 эт. · 6 XP")>=0 && strfind(qDialogBody[1],"Подсобный рабочий: 0 зак. · 1 эт. · 3 XP")>=0 && qCash[1]==earned,
        "completed routes, paid stages and earned XP are distinct and read-only");
    QJournal();
    return 1;
}
