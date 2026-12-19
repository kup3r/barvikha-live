// Season reward catalog. Positive entries are rubles; negative entries select looks or the garage.
// Exactly one row per (account,season,tier,track) in the parent claim transaction authorizes a grant.
#define BV_BPR_SKIN (1)
#define BV_BPR_CHARM (2)
#define BV_BPR_SKIN_MODEL (7)
#define BV_BPR_CAR_SOURCE (15055)
#define BV_BPR_CAR_RUNTIME (401)
#define BV_BPR_MAX_TIME (2147483647)

static const gBPRewardFree[]={500,-2,850,-1,1250,1600,-2,2300,-1,7000};
static const gBPRewardPremium[]={-2,-1,1900,2400,-2,3100,3600,-1,4800,-3};
// Duration (hours) from the later of claim time or current lease end, never from login.
static const gBPFreeHours[]={0,24,0,24,0,0,48,0,48,0};
static const gBPPremiumHours[]={72,72,0,0,168,0,0,168,0,0};

new gBPRSkinUntil[MAX_PLAYERS],gBPRCharmUntil[MAX_PLAYERS];
new bool:gBPRSkinApplied[MAX_PLAYERS],bool:gBPRCharmShown[MAX_PLAYERS],bool:gBPRReady;

public bool:BVBP_RewardsInit() {
    gBPRReady=BVCal_Schema("bp_reward_leases","CREATE TABLE bp_reward_leases(account_id INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind IN(1,2)),expires INTEGER NOT NULL CHECK(expires BETWEEN 1 AND 2147483647),worn INTEGER NOT NULL CHECK(worn IN(0,1)),PRIMARY KEY(account_id,kind))");
    return gBPRReady;
}
stock BVBP_RewardValue(tier,track,&hours) {
    hours=0;
    if(tier<1 || tier>sizeof gBPRewardFree || track<0 || track>1)return 0;
    hours=track ? gBPPremiumHours[tier-1]:gBPFreeHours[tier-1];
    return track ? gBPRewardPremium[tier-1]:gBPRewardFree[tier-1];
}
stock BVBP_RewardLabel(tier,track,out[],size) {
    new hours,value=BVBP_RewardValue(tier,track,hours);
    if(value>0)format(out,size,"%d руб.",value);
    else switch(value){
        case -1:format(out,size,"Скин #7 · %d ч",hours);
        case -2:format(out,size,"Брелок «Компас» · %d ч",hours);
        case -3:format(out,size,"ВАЗ 2101 · навсегда");
        default:format(out,size,"Недоступно");
    }
}
stock bool:BVBP_LeaseInTx(account,kind,seconds,now) {
    if(!gInTransaction || !gBPRReady || account<=0 || kind<BV_BPR_SKIN || kind>BV_BPR_CHARM ||
        now<=0 || seconds<=0 || seconds>BV_BPR_MAX_TIME-now)return false;
    new query[545];
    // Active leases extend; an owner's explicit "off" is kept. Expired grants start anew.
    format(query,sizeof query,"INSERT INTO bp_reward_leases(account_id,kind,expires,worn) VALUES(%d,%d,%d,1) ON CONFLICT(account_id,kind) DO UPDATE SET expires=MAX(bp_reward_leases.expires,%d)+%d,worn=CASE WHEN bp_reward_leases.expires>%d THEN bp_reward_leases.worn ELSE 1 END WHERE MAX(bp_reward_leases.expires,%d)<=2147483647-%d",
        account,kind,now+seconds,now,seconds,now,now,seconds);
    return BVBusiness_Changed(query);
}
stock bool:BVBP_CarInTx(playerid,account,now) {
    new query[360],count,row=-1;
    if(!gInTransaction || account<=0 || now<=0)return false;
    for(new k=0;k<sizeof gDealer;k++)if(gDealer[k][dSource]==BV_BPR_CAR_SOURCE && gDealer[k][dRuntime]==BV_BPR_CAR_RUNTIME){row=k;break;}
    if(row<0 || !BVDealer_Model(BV_BPR_CAR_RUNTIME) || !BVDealer_Ready(playerid,row))return false;
    format(query,sizeof query,"SELECT COUNT(*) AS value FROM owned_vehicles WHERE account_id=%d",account);
    if(!BV_Int(query,count) || count>=BVVIP_Slots(account))return false;
    // Existing garage stores the catalog valuation (required positive), not price paid.
    // No cash debit or fake paid invoice. Parent claim identifies this free grant.
    format(query,sizeof query,"INSERT INTO owned_vehicles(account_id,catalog_row,source_model,runtime_model,price,created_at) VALUES(%d,%d,%d,%d,%d,%d)",
        account,row,gDealer[row][dSource],gDealer[row][dRuntime],gDealer[row][dPrice],now);
    return BVBusiness_Changed(query);
}
stock bool:BVBP_GrantInTx(playerid,season,tier,track,now) {
    if(!gInTransaction || !gBPRReady || playerid<0 || playerid>=MAX_PLAYERS || !BVAuth_Logged(playerid) ||
        gA[playerid][aID]<=0 || season<=0 || now<=0)return false;
    new account=gA[playerid][aID],hours,value=BVBP_RewardValue(tier,track,hours),key[74];
    if(value>0){
        format(key,sizeof key,"bp:%d:%d:%d:%d",account,season,tier,track);
        return BVWallet_InTxCredit(account,value,key,"battle_pass");
    }
    if(value==-1 || value==-2)return BVBP_LeaseInTx(account,-value,hours*3600,now);
    return value==-3 && BVBP_CarInTx(playerid,account,now);
}
stock BVBP_ResetLooks(playerid) {
    gBPRSkinUntil[playerid]=0;gBPRCharmUntil[playerid]=0;gBPRSkinApplied[playerid]=false;gBPRCharmShown[playerid]=false;
}
public bool:BVBP_HasSkinOverlay(playerid) {return gBPRSkinApplied[playerid];}
stock BVBP_ApplyLooks(playerid,now,bool:forceWire=false) {
    if(!BVAuth_Logged(playerid) || !gSpawned[playerid])return;
    // Staff preview outranks a lease. Never capture either overlay as the account's permanent skin.
    if(gTempSkin[playerid])gBPRSkinApplied[playerid]=false;
    else if(gBPRSkinUntil[playerid]>now){
        if(!gBPRSkinApplied[playerid] || GetPlayerSkin(playerid)!=BV_BPR_SKIN_MODEL){
            if(SetPlayerSkin(playerid,BV_BPR_SKIN_MODEL))gBPRSkinApplied[playerid]=true;
        }
    }else if(gBPRSkinApplied[playerid] && SetPlayerSkin(playerid,gA[playerid][aSkin]))gBPRSkinApplied[playerid]=false;
    new bool:worn=gBPRCharmUntil[playerid]>now;
    if(gNativeUI[playerid] && (forceWire || worn!=gBPRCharmShown[playerid])){
        SendClientMessage(playerid,0xFFFFFFFF,worn ? "~BVU2~CH|1":"~BVU2~CH|0");
        gBPRCharmShown[playerid]=worn;
    }
}
stock BVBP_ReloadLooks(playerid,bool:forceWire=false) {
    if(!BVAuth_Logged(playerid))return;
    new now=gettime(),query[165];
    gBPRSkinUntil[playerid]=0;gBPRCharmUntil[playerid]=0;
    if(gBPRReady){
        format(query,sizeof query,"SELECT kind,expires FROM bp_reward_leases WHERE account_id=%d AND worn=1 AND expires>%d",gA[playerid][aID],now);
        new DBResult:r=BVDB_Query(gDatabase,query);
        if(r){
            new n=BVDB_Rows(r);
            for(new i=0;i<n;i++){
                if(BVDB_Int(r,"kind")==BV_BPR_SKIN)gBPRSkinUntil[playerid]=BVDB_Int(r,"expires");
                else gBPRCharmUntil[playerid]=BVDB_Int(r,"expires");
                if(i+1<n)BVDB_Next(r);
            }
            BVDB_Free(r);
        }
    }
    BVBP_ApplyLooks(playerid,now,forceWire);
}
stock BVBP_RewardsRefresh(playerid) {
    if(gInTransaction || !BVAuth_Logged(playerid))return;
    BV5_SyncCash(gA[playerid][aID]);BVBP_ReloadLooks(playerid);
}
public bool:BVBP_StowSkinInTx(account) {
    if(!gInTransaction || account<=0)return false;
    if(!gBPRReady)return true; // Wardrobe is independent if optional Battle Pass is offline.
    new q[140];format(q,sizeof q,"UPDATE bp_reward_leases SET worn=0 WHERE account_id=%d AND kind=1 AND worn=1",account);
    return BV_SQL(q);
}
stock bool:BVBP_SwitchLook(playerid,kind,bool:equip) {
    if(!gBPRReady || !BVAuth_Logged(playerid) || !gSpawned[playerid] ||
       kind<BV_BPR_SKIN || kind>BV_BPR_CHARM || !BV_Begin())return false;
    new q[165];format(q,sizeof q,"UPDATE bp_reward_leases SET worn=%d WHERE account_id=%d AND kind=%d AND expires>%d",
        equip?1:0,gA[playerid][aID],kind,gettime());
    if(!BVBusiness_Changed(q) || !BV_Commit()){BV_Rollback();return false;}
    BVBP_ReloadLooks(playerid);return true;
}
stock BVBP_LookCommand(playerid,const command[]) {
    new cur,head[12],part[12],choice[8];
    if(!BV2_Word(command,cur,head,sizeof head) || strcmp(head,"/bplook",true))return 0;
    if(BV2_Word(command,cur,part,sizeof part) && BV2_Word(command,cur,choice,sizeof choice) && !command[cur] &&
       (!strcmp(choice,"on",true) || !strcmp(choice,"off",true))){
        new kind=!strcmp(part,"skin",true)?1:!strcmp(part,"charm",true)?2:0;
        if(kind){
            SendClientMessage(playerid,COLOR_INFO,BVBP_SwitchLook(playerid,kind,!strcmp(choice,"on",true)) ?
                "Внешний вид обновлён. Срок награды не изменился.":"Нет действующей награды этого вида.");
            return 1;
        }
    }
    SendClientMessage(playerid,COLOR_INFO,"/bplook skin on|off · /bplook charm on|off. Брелок «Компас» виден на игровом телефоне.");
    if(!gBPRReady || !BVAuth_Logged(playerid))return 1;
    new q[170],now=gettime();format(q,sizeof q,"SELECT kind,expires,worn FROM bp_reward_leases WHERE account_id=%d AND expires>%d ORDER BY kind",gA[playerid][aID],now);
    new DBResult:r=BVDB_Query(gDatabase,q);
    if(r){
        new n=BVDB_Rows(r),line[110];
        if(!n)SendClientMessage(playerid,COLOR_INFO,"Временных наград пока нет.");
        for(new i=0;i<n;i++){
            new seconds=BVDB_Int(r,"expires")-now;
            format(line,sizeof line,"%s: %s, осталось %d ч %d мин.",BVDB_Int(r,"kind")==1 ? "Скин #7":"Брелок",
                BVDB_Int(r,"worn") ? "надет":"снят",seconds/3600,(seconds%3600)/60);
            SendClientMessage(playerid,COLOR_INFO,line);
            if(i+1<n)BVDB_Next(r);
        }
        BVDB_Free(r);
    }
    return 1;
}
