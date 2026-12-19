// Exercise real wallet, garage and lease code. Simulated clients, no real account/charge.
stock QBPRewardChecks(){
    new now=gettime(),account=gA[1][aID],previousSkin=gA[1][aSkin],cash=qCash[1],q[220],label[90];
    new bool:nativeUI=gNativeUI[1];gNativeUI[1]=true;
    BVBP_RewardLabel(10,1,label,sizeof label);
    Check(strfind(label,"ВАЗ 2101")>=0 && !BVBP_GrantInTx(1,1,10,1,now),"final preview names a catalog model; reward cannot run without the outer transaction");
    Check(BV_Begin() && BVBP_GrantInTx(1,123456,1,0,now) && !BVBP_GrantInTx(1,123456,1,0,now),
        "cash grant rejects duplicate wallet keys inside the true DB transaction");
    BV_Rollback();BVBP_RewardsRefresh(1);
    Check(qCash[1]==cash && Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE operation_key LIKE 'bp:%:123456:%'")==0,"rolled-back cash grant never reaches HUD or ledger");
    new bool:previousProfile=gExpandedProfile[1];gExpandedProfile[1]=false;
    Check(BV_Begin() && !BVBP_GrantInTx(1,123456,10,1,now),"budget prize requires the matching expanded model profile");
    BV_Rollback();gExpandedProfile[1]=true;
    Check(BV_Begin() && BVBP_GrantInTx(1,123456,10,1,now) &&
        Scalar("SELECT count(*) AS value FROM owned_vehicles WHERE account_id=2 AND runtime_model=401 AND source_model=15055")==1,
        "premium final prize enters real garage with the admitted source/runtime pair");
    for(new k=1;k<BVVIP_Slots(account);k++)Check(BVBP_CarInTx(1,account,now),"synthetic garage filled to account capacity");
    Check(!BVBP_GrantInTx(1,123456,10,1,now),"full garage declines reward without exceeding real VIP slot limit");
    BV_Rollback();
    gExpandedProfile[1]=previousProfile;
    Check(Scalar("SELECT count(*) AS value FROM owned_vehicles WHERE account_id=2")==0 && qCash[1]==cash,
        "rolling back removes all pending cars and never charges market valuation");
    gA[1][aSkin]=BV_START_SKIN;qSkin[1]=BV_START_SKIN;
    Check(BV_Begin() && BVBP_GrantInTx(1,123456,4,0,now) && BVBP_GrantInTx(1,123456,1,1,now) && BV_Commit(),
        "actual skin and phone charm lease commit together");
    BVBP_RewardsRefresh(1);
    Check(qSkin[1]==7 && gA[1][aSkin]==BV_START_SKIN && BVAuth_Capture(1,true) && gA[1][aSkin]==BV_START_SKIN &&
        !BVClothes_Owns(account) && !strcmp(qSLast[1],"~BVU2~CH|1"),
        "lease pushes phone charm and native skin while strict save preserves the base skin and no wardrobe ownership");
    Check(BVBP_SwitchLook(1,BV_BPR_CHARM,false) && !strcmp(qSLast[1],"~BVU2~CH|0"),"stowing the phone charm removes its visual now");
    Check(BV_Begin() && BVBP_GrantInTx(1,123456,2,0,now) && BV_Commit(),"second charm prize extends the term");
    BVBP_RewardsRefresh(1);
    format(q,sizeof q,"SELECT count(*) AS value FROM bp_reward_leases WHERE account_id=%d AND kind=2 AND worn=0 AND expires=%d",account,now+96*3600);
    Check(Scalar(q)==1 && !gBPRCharmShown[1],"extension preserves stowed state and never shortens or duplicates");
    Check(BVBP_SwitchLook(1,BV_BPR_CHARM,true),"valid active charm can be equipped again");
    BVBP_ApplyLooks(1,now+96*3600);
    Check(qSkin[1]==BV_START_SKIN && !BVBP_HasSkinOverlay(1) && !strcmp(qSLast[1],"~BVU2~CH|0"),
        "crossing the exact boundary restores the original skin and removes the real charm wire state");
    BVBP_ReloadLooks(1);
    gTempSkin[1]=true;qSkin[1]=9;BVBP_ApplyLooks(1,now);
    Check(qSkin[1]==9,"staff temporary look wins over season look");
    gTempSkin[1]=false;BVBP_ApplyLooks(1,now);
    Check(qSkin[1]==7 && BVBP_HasSkinOverlay(1),"lease resumes after staff removes their temporary look");
    QJobPlace(1,4);
    Check(BVClothes_Equip(1,BV_START_SKIN) && qSkin[1]==BV_START_SKIN && !BVBP_HasSkinOverlay(1),
        "normal wardrobe selection stows even if the same base skin was selected before renting");
    // Leave only a stowed but unexpired charm for the actual restart proof. No other feature state is retained.
    Check(BVBP_SwitchLook(1,BV_BPR_CHARM,false),"one private stowed charm remains for restart");
    format(q,sizeof q,"DELETE FROM bp_reward_leases WHERE account_id=%d AND kind=1",account);BV_SQL(q);
    BVBP_ReloadLooks(1);gNativeUI[1]=nativeUI;gA[1][aSkin]=previousSkin;qSkin[1]=previousSkin;
}
stock QBPRewardRestart(){
    Check(Scalar("SELECT count(*) AS value FROM bp_reward_leases WHERE account_id=2 AND kind=2 AND worn=0 AND expires>strftime('%s','now')+72*3600")==1 &&
        Scalar("SELECT count(*) AS value FROM bp_reward_leases WHERE account_id=1 AND kind=2")==0,
        "stowed accessory and extended absolute deadline survive a real process restart without crossing accounts");
}
