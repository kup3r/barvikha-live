// Synthetic player 0, at the end of initial VM fixture. Other test cases retain original balances.
stock QBPCoreOpen(row){
    BVBP_Command(0,"/bp");QJobSendDialog(0,qDialog[0],1,row);return qDialog[0];
}
stock QBPCoreChecks(){
    new p=0,acc=gA[p][aID],coins=BV5_Coins(acc),cash=qCash[p],season=BVBP_SeasonAt(gettime()),oldStart=gBPStart,
        q[240],id,xp,premium;
    Check(season==1 && gBPEnd-oldStart==30*86400 && !BVBP_SeasonAt(oldStart-1) && BVBP_SeasonAt(oldStart)==1 &&
        BVBP_SeasonAt(gBPEnd-1)==1 && !BVBP_SeasonAt(gBPEnd),"season window is inclusive start/exclusive UTC end and never infinite");
    Check(BVBP_Init() && gBPStart==oldStart && gBPEnd==oldStart+30*86400,"restart/re-init does not reset or extend test season");
    BV_SQL("CREATE TEMP TRIGGER qa_bp_init_fail BEFORE INSERT ON bp_seasons BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVBP_Init() && !gBPReady && !gBPRReady && !BVBP_SeasonAt(gettime()) && BV_Begin() && BVBP_StowSkinInTx(acc),
        "optional initialization failure closes only BP and leaves the ordinary wardrobe independent");
    BV_Rollback();BV_SQL("DROP TRIGGER qa_bp_init_fail");
    Check(BVBP_Init() && gBPRReady && gBPStart==oldStart,"store recovers the unchanged season after optional init failure");
    BV4_Command(p,"/mm");QJobSendDialog(p,qDialog[p],1,24);
    Check(strfind(qDialogTitle[p],"Городские истории")>=0 && strfind(qDialogBody[p],"Бесплатные награды")>=0 &&
        strfind(qDialogBody[p],"Премиальные награды")>=0 && !BVBP_Command(p,"/bpx"),"appended /mm entry opens real two-track Battle Pass with no prefix command collisions");
    new questForm=QBPCoreOpen(0);Check(strfind(qDialogTitle[p],"адани")>=0,"main route shows BP quests");
    QJobSendDialog(p,questForm,0,-1);Check(strfind(qDialogTitle[p],"Городские истории")>=0,"quest back returns to season");
    format(q,sizeof q,"INSERT OR IGNORE INTO account_coins(account_id,balance) VALUES(%d,0)",acc);BV_SQL(q);
    format(q,sizeof q,"UPDATE account_coins SET balance=0 WHERE account_id=%d",acc);BV_SQL(q);
    format(q,sizeof q,"INSERT OR REPLACE INTO bp_progress(account_id,season,xp,premium) VALUES(%d,1,0,0)",acc);BV_SQL(q);
    id=QBPCoreOpen(4);QJobSendDialog(p,id,1,0);
    Check(BVBP_State(acc,1,xp,premium) && !xp && !premium && BV5_Coins(acc)==0,"insufficient synthetic coin balance rolls back XP change and charge");
    Check(BV_Begin() && BV5_InTxCoins(acc,400,"bp_qa_allowance","qa_seed") && BVBP_AddXPInTx(acc,1,15) && BV_Commit(),"fixture adds play currency and a partial XP level");
    id=QBPCoreOpen(4);QJobSendDialog(p,id,0,0);QJobSendDialog(p,id,1,0);
    Check(BV5_Coins(acc)==400,"cancel, followed by replay, cannot spend currency");
    id=QBPCoreOpen(4);QJobSendDialog(p,id,7,0);QJobSendDialog(p,id,1,0);
    Check(BV5_Coins(acc)==400,"malformed response cannot count as paid confirmation");
    id=QBPCoreOpen(4);gAuthEpoch[p]++;QJobSendDialog(p,id,1,0);gAuthEpoch[p]--;
    Check(BV5_Coins(acc)==400,"stale auth epoch cannot purchase after reconnect");
    id=QBPCoreOpen(4);Check(BV_Begin() && BVBP_AddXPInTx(acc,1,1) && BV_Commit(),"fixture gains XP while quote is open");
    QJobSendDialog(p,id,1,0);Check(BV5_Coins(acc)==400,"a changed XP quote does not spend coins");
    id=QBPCoreOpen(4);Check(strfind(qDialogBody[p],"16 на 116")>=0,"quote names exact old and new XP");
    QJobSendDialog(p,id,1,0);QJobSendDialog(p,id,1,0);
    Check(BVBP_State(acc,1,xp,premium) && xp==116 && !premium && BV5_Coins(acc)==370 &&
        Scalar("SELECT count(*) AS value FROM coin_ledger WHERE cause='bp_level'")==1,"accepting the real level dialog twice buys only one tier, retains partial XP");
    Check(!BVBP_Claim(p,1,2,0) && !BVBP_Claim(p,1,1,1) && !BVBP_Claim(p,1,11,0),"insufficient level, premium lock and bounds refuse claims");
    BV_SQL("CREATE TEMP TRIGGER qa_bp_claim_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='battle_pass' BEGIN SELECT RAISE(ABORT,'qa'); END");
    Check(!BVBP_Claim(p,1,1,0) && qCash[p]==cash && Scalar("SELECT count(*) AS value FROM bp_claims WHERE account_id=1")==0,"failing a real reward rolls claim back for a retry");
    BV_SQL("DROP TRIGGER qa_bp_claim_fail");
    QBPCoreOpen(1);QJobSendDialog(p,qDialog[p],1,0);id=qDialog[p];QJobSendDialog(p,id,1,0);QJobSendDialog(p,id,1,0);
    Check(qCash[p]==cash+500 && Scalar("SELECT count(*) AS value FROM bp_claims WHERE account_id=1 AND tier=1 AND track=0")==1 &&
        !BVBP_Claim(p,1,1,0),"free tier reward reaches HUD/receipt once and survives duplicate request");
    id=QBPCoreOpen(3);QJobSendDialog(p,id,1,0);QJobSendDialog(p,id,1,0);
    Check(BVBP_State(acc,1,xp,premium) && xp==116 && premium==1 && BV5_Coins(acc)==120 && !BVBP_Buy(p,1,3,xp) &&
        Scalar("SELECT count(*) AS value FROM coin_ledger WHERE cause='bp_premium'")==1,"premium charges once and preserves earned tiers");
    Check(BV_Begin() && BVBP_AddXPInTx(acc,1,1000) && BVBP_AddXPInTx(acc,1,40) && BV_Commit() &&
        BVBP_State(acc,1,xp,premium) && xp==1000 && !BVBP_Buy(p,1,4,1000) && BV5_Coins(acc)==120,"XP caps at 1000 and further level purchases do not debit");
    new ends=gBPEnd;gBPEnd=gettime();
    Check(!BVBP_Claim(p,1,10,1) && !BVBP_Buy(p,1,4,xp),"expired season rejects new awards and spending");
    gBPEnd=ends;
    // Refund isolated test actor's legacy balances only; durable pass claims/coins ledger are verified on reload.
    format(q,sizeof q,"UPDATE accounts SET cash=%d WHERE id=%d",cash,acc);BV_SQL(q);BV5_SyncCash(acc);
    format(q,sizeof q,"UPDATE account_coins SET balance=%d WHERE account_id=%d",coins,acc);BV_SQL(q);
}
stock QBPCoreRestart(){
    new xp,premium;
    Check(BVBP_State(1,1,xp,premium) && xp==1000 && premium==1 &&
        Scalar("SELECT count(*) AS value FROM bp_claims WHERE account_id=1 AND season=1 AND tier=1 AND track=0")==1 &&
        Scalar("SELECT count(*) AS value FROM coin_ledger WHERE cause IN('bp_level','bp_premium')")==2 && !gBPForm[0][bpTicket],
        "another open.mp process restores season progress/premium, receipt and debits, never an old dialog");
}
