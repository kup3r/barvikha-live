stock QQuest_Arrival() {
    new account=gA[1][aID],dialog;
    gA[1][aHealth]=100.0;gSpawned[1]=true;QJobPlace(1,4);
    Check(BV4_Command(1,"/mm")==1 && strfind(qDialogBody[1],"Первые шаги")>=0,"/mm lists starter quests");
    BV4_Dialog(1,gMenuDialog[1],1,19,"");
    Check(gQuestDialog[1]>0 && BVQuest_Stage(account)==0,"opening /mm starter quest row does not start or advance it");
    dialog=gQuestDialog[1];BVQuest_Reply(1,dialog,0);
    Check(BVQuest_Stage(account)==0 && !BVQuest_Reply(1,dialog,1),"cancelled start cannot be replayed");
    BVQuest_Command(1,"/quests");dialog=gQuestDialog[1];gA[1][aSession]++;
    BVQuest_Reply(1,dialog,1);gA[1][aSession]--;
    Check(BVQuest_Stage(account)==0,"a stale authenticated session cannot start the quest");
    BVQuest_Command(1,"/quest");BVQuest_Reply(1,gQuestDialog[1],1);
    Check(BVQuest_Stage(account)==1,"explicit confirmation starts the persisted quest exactly once");
    Check(BVQuest_Stage(gA[0][aID])==0,"quest state is isolated to the starting account");
    BVQuest_Reply(1,gQuestDialog[1],1);
    Check(gGPSNext[1]==5 && BVQuest_Stage(account)==1,"quest route sets actual GPS station without fake progress");
    BV2_CheckGPS(1);
    Check(BVQuest_Stage(account)==1 && gGPSNext[1]==5,"far player cannot complete the station objective");
    QJobPlace(1,5);qWorld[1]=17;BV2_CheckGPS(1);
    Check(BVQuest_Stage(account)==1 && gGPSNext[1]==5,"private world cannot complete the public station objective");qWorld[1]=0;
    gLastPacket[1]=gettime()-8;BV2_CheckGPS(1);
    Check(BVQuest_Stage(account)==1,"stale movement cannot complete the station objective");
    QJobPlace(1,5);BVQuest_Command(1,"/quests");BVQuest_Reply(1,gQuestDialog[1],1);BV2_CheckGPS(1);
    Check(BVQuest_Stage(account)==2 && gGPSNext[1]==0,"fresh arrival at the existing station advances a single stage");
    BVQuest_Command(1,"/quests");dialog=gQuestDialog[1];
    Check(strfind(qDialogTitle[1],"1/3")>=0 && strfind(qDialogBody[1],"Остановка")>=0,"starter journal shows completed count and verified next location");
    BVQuest_Reply(1,dialog,1,99);Check(gGPSNext[1]==0,"hidden journal row cannot route");
    BVQuest_Command(1,"/quests");dialog=gQuestDialog[1];BVQuest_Reply(1,dialog,0,1);
    Check(gGPSNext[1]==0,"closing starter journal keeps GPS untouched");
    BVQuest_Command(1,"/quests");BVQuest_Reply(1,gQuestDialog[1],1,1);
    Check(gGPSNext[1]==4 && BVQuest_Stage(account)==2,"journey shortcut sets normal work meetup waypoint without credit");

    BVQuest_Command(1,"/quests");BVQuest_Reply(1,gQuestDialog[1],1);
    Check(gJobsDialog[1]==qDialog[1] && BVQuest_Stage(account)==2,"quest opens actual jobs menu without giving credit");
    Check(!BVQuest_Claim(1) && BVQuest_Stage(account)==2,"forged early claim grants no reward");
    return 1;
}
stock QQuest_Reward() {
    new account=gA[1][aID],base=qCash[1],dialog;
    Check(BVQuest_Stage(account)==4 && BVQuest_Stage(gA[0][aID])==0,"only the player who did all objectives may claim");
    BVQuest_Command(1,"/quests");dialog=gQuestDialog[1];
    BVQuest_Reply(0,dialog,1);
    Check(BVQuest_Stage(account)==4 && qCash[1]==base,"another player cannot answer the claimant's dialog");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_quest_claim_audit BEFORE INSERT ON audit WHEN NEW.kind='starter_quest_claimed' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"install real quest transaction audit failure");
    BVQuest_Reply(1,dialog,1);
    Check(BVQuest_Stage(account)==4 && qCash[1]==base && Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='starter_quest'")==0,"claim audit failure rolls back progress and reward together");
    BV_SQL("DROP TRIGGER qa_quest_claim_audit");
    new query[180];format(query,sizeof query,"UPDATE accounts SET cash=2000000000 WHERE id=%d",account);
    BV_SQL(query);BV5_SyncCash(account);BVQuest_Command(1,"/quests");BVQuest_Reply(1,gQuestDialog[1],1);
    Check(BVQuest_Stage(account)==4 && qCash[1]==BV_MONEY_LIMIT,"cash cap cannot consume claim or exceed maximum");
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",base,account);
    BV_SQL(query);BV5_SyncCash(account);
    BVQuest_Command(1,"/quests");dialog=gQuestDialog[1];BVQuest_Reply(1,dialog,1);
    Check(BVQuest_Stage(account)==5 && qCash[1]==base+BV_QUEST_REWARD && Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='starter_quest'")==1,"completion and exactly one reward commit together");
    Check(!BVQuest_Reply(1,dialog,1) && !BVQuest_Claim(1) && qCash[1]==base+BV_QUEST_REWARD,"dialog replay and direct repeat cannot duplicate the reward");
    return 1;
}
