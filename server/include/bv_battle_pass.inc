// Season 1 is finite. First installation opens it once; a restart never extends it.
#define BVBP_TIER_MAX (10)
#define BVBP_XP_STEP (100)
#define BVBP_MAX_XP (1000)
#define BVBP_SEASON_SECONDS (2592000)
#define BVBP_PREMIUM_COST (250)
#define BVBP_LEVEL_COST (30)
#define BVBP_FORM_MIN (900)
#define BVBP_FORM_END (1200)
enum E_BP_FORM {bpTicket,bpScreen,bpAccount,bpSession,bpEpoch,bpTime,bpSeason,bpTrack,bpTier,bpXP}
new gBPForm[MAX_PLAYERS][E_BP_FORM],gBPSerial[MAX_PLAYERS],gBPReuse[MAX_PLAYERS];
new bool:gBPReady,gBPStart,gBPEnd;
static const gBPSeasonDDL[]="CREATE TABLE bp_seasons(id INTEGER PRIMARY KEY CHECK(id=1),starts INTEGER NOT NULL CHECK(starts>0),ends INTEGER NOT NULL CHECK(ends-starts=2592000))";
static const gBPProgressDDL[]="CREATE TABLE bp_progress(account_id INTEGER NOT NULL REFERENCES accounts(id),season INTEGER NOT NULL REFERENCES bp_seasons(id),xp INTEGER NOT NULL DEFAULT 0 CHECK(xp BETWEEN 0 AND 1000),premium INTEGER NOT NULL DEFAULT 0 CHECK(premium IN(0,1)),PRIMARY KEY(account_id,season))";
static const gBPClaimDDL[]="CREATE TABLE bp_claims(account_id INTEGER NOT NULL,season INTEGER NOT NULL,tier INTEGER NOT NULL CHECK(tier BETWEEN 1 AND 10),track INTEGER NOT NULL CHECK(track IN(0,1)),at INTEGER NOT NULL,PRIMARY KEY(account_id,season,tier,track),FOREIGN KEY(account_id,season) REFERENCES bp_progress(account_id,season))";
stock BVBP_Init(){
    gBPReady=false;gBPRReady=false;gBPStart=0;gBPEnd=0;
    new q[180],now=gettime(),v,fk;
    if(now<=0 || now>2147483647-BVBP_SEASON_SECONDS || !BV_Int("SELECT user_version AS value FROM pragma_user_version",v) || v!=13 ||
       !BV_Int("SELECT foreign_keys AS value FROM pragma_foreign_keys",fk) || fk!=1 || !BV_Begin())return 0;
    format(q,sizeof q,"INSERT OR IGNORE INTO bp_seasons(id,starts,ends) VALUES(1,%d,%d)",now,now+BVBP_SEASON_SECONDS);
    if(!BVCal_Schema("bp_seasons",gBPSeasonDDL) || !BVCal_Schema("bp_progress",gBPProgressDDL) ||
       !BVCal_Schema("bp_claims",gBPClaimDDL) || !BVBP_RewardsInit() || !BVBP_QuestsInit() || !BV_SQL(q) ||
       !BV_Int("SELECT starts AS value FROM bp_seasons WHERE id=1",gBPStart) ||
       !BV_Int("SELECT ends AS value FROM bp_seasons WHERE id=1",gBPEnd) ||
       gBPStart<=0 || gBPEnd<=gBPStart || gBPEnd-gBPStart!=BVBP_SEASON_SECONDS || !BV_Commit()){
        BV_Rollback();gBPRReady=false;gBPStart=0;gBPEnd=0;print("[ReLive] Optional Battle Pass disabled: storage unavailable or incompatible.");return 0;
    }
    gBPReady=true;return 1;
}
stock BVBP_SeasonAt(now){return (gBPReady && now>=gBPStart && now<gBPEnd) ? 1:0;}
stock BVBP_SeasonStart(season){return (gBPReady && season==1) ? gBPStart:0;}
stock BVBP_SeasonEnd(season){return (gBPReady && season==1) ? gBPEnd:0;}
stock bool:BVBP_State(acc,season,&xp,&premium){
    xp=0;premium=0;new q[160];
    format(q,sizeof q,"SELECT xp,premium FROM bp_progress WHERE account_id=%d AND season=%d",acc,season);
    new DBResult:r=BVDB_Query(gDatabase,q);if(!r)return false;
    if(BVDB_Rows(r)){xp=BVDB_Int(r,"xp");premium=BVDB_Int(r,"premium");}
    BVDB_Free(r);return true;
}
stock bool:BVBP_Ensure(acc,season){
    if(!gInTransaction || acc<=0 || !season || season!=BVBP_SeasonAt(gettime()))return false;
    new q[142];format(q,sizeof q,"INSERT OR IGNORE INTO bp_progress(account_id,season) VALUES(%d,%d)",acc,season);return BV_SQL(q);
}
stock bool:BVBP_AddXPInTx(acc,season,amount){
    if(amount<1 || amount>BVBP_MAX_XP || !BVBP_Ensure(acc,season))return false;
    new q[190];format(q,sizeof q,"UPDATE bp_progress SET xp=min(%d,xp+%d) WHERE account_id=%d AND season=%d",BVBP_MAX_XP,amount,acc,season);
    return BVCal_Changed(q);
}
stock bool:BVBP_Player(p){
    return p>=0 && p<MAX_PLAYERS && IsPlayerConnected(p) && BVAuth_Logged(p) && gEntered[p] && gSpawned[p] &&
        gA[p][aID]>0 && gA[p][aSession]>0 && gA[p][aHealth]>0.0;
}
stock BVBP_Reset(p){gBPForm[p][bpTicket]=0;}
stock BVBP_Form(p,screen,track=0,tier=0,shownXP=0){
    BVBP_Reset(p);new now=gettime(),season=BVBP_SeasonAt(now);
    if(!season || !BVBP_Player(p))return -1;
    if(gBPSerial[p]>=BVBP_FORM_END-BVBP_FORM_MIN){
        if(now<gBPReuse[p]){SendClientMessage(p,COLOR_INFO,"Меню открывалось слишком часто. Попробуйте позже.");return -1;}
        gBPSerial[p]=0;
    }
    new id=BVBP_FORM_MIN+gBPSerial[p]++;
    if(gBPSerial[p]==BVBP_FORM_END-BVBP_FORM_MIN)gBPReuse[p]=now+95;
    gBPForm[p][bpTicket]=id;gBPForm[p][bpScreen]=screen;gBPForm[p][bpAccount]=gA[p][aID];
    gBPForm[p][bpEpoch]=gAuthEpoch[p];gBPForm[p][bpSession]=gA[p][aSession];gBPForm[p][bpTime]=now;
    gBPForm[p][bpSeason]=season;gBPForm[p][bpTrack]=track;gBPForm[p][bpTier]=tier;gBPForm[p][bpXP]=shownXP;return id;
}
stock bool:BVBP_Buy(p,season,kind,quotedXP){
    new now=gettime();
    if(!BVBP_Player(p) || !season || season!=BVBP_SeasonAt(now) || (kind!=3 && kind!=4) || !BV_Begin())return false;
    new acc=gA[p][aID],xp,premium,amount,q[190],key[72];
    if(!BVBP_Ensure(acc,season) || !BVBP_State(acc,season,xp,premium)){BV_Rollback();return false;}
    if(kind==3){
        if(premium){BV_Rollback();return false;}
        format(key,sizeof key,"bp:premium:%d:%d",season,acc);amount=BVBP_PREMIUM_COST;
        format(q,sizeof q,"UPDATE bp_progress SET premium=1 WHERE account_id=%d AND season=%d AND premium=0",acc,season);
    }else{
        if(xp!=quotedXP || xp>=BVBP_MAX_XP){BV_Rollback();return false;}
        format(key,sizeof key,"bp:level:%d:%d:%d",season,acc,xp/BVBP_XP_STEP+1);amount=BVBP_LEVEL_COST;
        format(q,sizeof q,"UPDATE bp_progress SET xp=min(%d,xp+%d) WHERE account_id=%d AND season=%d AND xp=%d",BVBP_MAX_XP,BVBP_XP_STEP,acc,season,xp);
    }
    if(!BV5_InTxCoins(acc,-amount,key,kind==3 ? "bp_premium":"bp_level") || !BVCal_Changed(q) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVBP_Claim(p,season,tier,track){
    new now=gettime();
    if(!BVBP_Player(p) || !season || season!=BVBP_SeasonAt(now) || tier<1 || tier>BVBP_TIER_MAX || track<0 || track>1 || !BV_Begin())return false;
    new acc=gA[p][aID],q[240];
    format(q,sizeof q,"INSERT OR IGNORE INTO bp_claims(account_id,season,tier,track,at) SELECT account_id,season,%d,%d,%d FROM bp_progress WHERE account_id=%d AND season=%d AND xp>=%d AND premium>=%d",tier,track,now,acc,season,tier*BVBP_XP_STEP,track);
    if(!BVCal_Changed(q) || !BVBP_GrantInTx(p,season,tier,track,now) || !BV_Commit()){BV_Rollback();return false;}
    BVBP_RewardsRefresh(p);return true;
}
stock BVBP_Menu(p){
    BVBP_Reset(p);
    if(!BVBP_Player(p))return SendClientMessage(p,COLOR_INFO,"Откройте /bp после появления в мире.");
    new now=gettime(),season=BVBP_SeasonAt(now),xp,premium,title[80],body[420],balance=BV5_Coins(gA[p][aID]);
    if(!season)return SendClientMessage(p,COLOR_INFO,"Сейчас нет активного сезона Battle Pass.");
    if(balance<0 || !BVBP_State(gA[p][aID],season,xp,premium))return SendClientMessage(p,COLOR_INFO,"Данные пропуска сейчас недоступны.");
    format(title,sizeof title,"Сезон 1: Городские истории | %d/%d ур.",xp/BVBP_XP_STEP,BVBP_TIER_MAX);
    format(body,sizeof body,"Задания (%d/%d опыта; осталось %d дн.)\nБесплатные награды\nПремиальные награды (%s)\nПремиум на сезон: %d монет\nКупить один уровень: %d монет (баланс: %d)\nМои временные образы (/bplook)",xp,BVBP_MAX_XP,(gBPEnd-now+86399)/86400,premium ? "открыты":"закрыты",BVBP_PREMIUM_COST,BVBP_LEVEL_COST,balance);
    new id=BVBP_Form(p,1);if(id<0)return 0;
    return ShowPlayerDialog(p,id,DIALOG_STYLE_LIST,title,body,"Выбрать","Закрыть");
}
stock BVBP_Track(p,track){
    new season=BVBP_SeasonAt(gettime()),xp,premium,q[170],claimed[11],label[90],line[155],body[1550]="Ур.\tНаграда\tСтатус\n",tier;
    if(track<0 || track>1 || !season || !BVBP_State(gA[p][aID],season,xp,premium))return 0;
    format(q,sizeof q,"SELECT tier FROM bp_claims WHERE account_id=%d AND season=%d AND track=%d",gA[p][aID],season,track);
    new DBResult:r=BVDB_Query(gDatabase,q);if(!r)return 0;
    for(new i=0,n=BVDB_Rows(r);i<n;i++){tier=BVDB_Int(r,"tier");if(tier>=1 && tier<=10)claimed[tier]=1;BVDB_Next(r);}
    BVDB_Free(r);
    for(tier=1;tier<=BVBP_TIER_MAX;tier++){
        BVBP_RewardLabel(tier,track,label,sizeof label);new statusLabel[22];
        if(claimed[tier])format(statusLabel,sizeof statusLabel,"Получено");
        else if(xp<tier*BVBP_XP_STEP)format(statusLabel,sizeof statusLabel,"%d опыта",tier*BVBP_XP_STEP);
        else if(track && !premium)format(statusLabel,sizeof statusLabel,"Нужен премиум");
        else format(statusLabel,sizeof statusLabel,"Забрать");
        format(line,sizeof line,"%d\t%s\t%s\n",tier,label,statusLabel);strcat(body,line,sizeof body);
    }
    new id=BVBP_Form(p,2,track);if(id<0)return 0;
    return ShowPlayerDialog(p,id,DIALOG_STYLE_TABLIST_HEADERS,track ? "Премиальные награды":"Бесплатные награды",body,"Выбрать","Назад");
}
stock BVBP_Quote(p,kind){
    new season=BVBP_SeasonAt(gettime()),xp,premium,body[380],id;
    if(!season || (kind!=3 && kind!=4) || !BVBP_State(gA[p][aID],season,xp,premium))return 0;
    if((kind==3 && premium) || (kind==4 && xp>=BVBP_MAX_XP))return SendClientMessage(p,COLOR_INFO,"Уже открыто. Монеты не списаны.");
    new after=xp+BVBP_XP_STEP;if(after>BVBP_MAX_XP)after=BVBP_MAX_XP;
    if(kind==3)format(body,sizeof body,"Списать %d игровых монет за премиум до конца сезона 1? Награды уже достигнутых уровней тоже можно будет забрать. Опыт не изменится.",BVBP_PREMIUM_COST);
    else format(body,sizeof body,"Списать %d игровых монет? Опыт сезона изменится с %d на %d, уровень с %d на %d. Премиум в эту покупку не входит.",BVBP_LEVEL_COST,xp,after,xp/BVBP_XP_STEP,after/BVBP_XP_STEP);
    id=BVBP_Form(p,kind,0,0,xp);if(id<0)return 0;
    return ShowPlayerDialog(p,id,DIALOG_STYLE_MSGBOX,"Подтвердить покупку",body,"Купить","Отмена");
}
stock BVBP_Reply(p,dialogid,response,row){
    if(dialogid<BVBP_FORM_MIN || dialogid>=BVBP_FORM_END){BVBP_Reset(p);return 0;}
    if(gBPForm[p][bpTicket]!=dialogid)return 1;
    new now=gettime(),screen=gBPForm[p][bpScreen],season=gBPForm[p][bpSeason],track=gBPForm[p][bpTrack],tier=gBPForm[p][bpTier],xp=gBPForm[p][bpXP];
    BVBP_Reset(p); // one response per ticket, including cancel and invalid input
    if(!BVBP_Player(p) || season!=BVBP_SeasonAt(now) || gBPForm[p][bpEpoch]!=gAuthEpoch[p] || gBPForm[p][bpSession]!=gA[p][aSession] ||
        gBPForm[p][bpAccount]!=gA[p][aID] || now<gBPForm[p][bpTime] || now-gBPForm[p][bpTime]>90)return 1;
    if(response!=0 && response!=1)return 1;
    if(!response){if(screen==6)BVBP_Track(p,track);else if(screen!=1)BVBP_Menu(p);return 1;}
    switch(screen){
        case 1:switch(row){case 0:BVBP_ShowQuests(p);case 1,2:BVBP_Track(p,row-1);case 3,4:BVBP_Quote(p,row);case 5:BVBP_LookCommand(p,"/bplook");}
        case 2:{
            if(row<0 || row>=BVBP_TIER_MAX)return 1;
            new label[90],body[200],id=BVBP_Form(p,6,track,row+1);if(id<0)return 1;
            BVBP_RewardLabel(row+1,track,label,sizeof label);format(body,sizeof body,"Уровень %d: %s. Забрать эту награду?",row+1,label);
            ShowPlayerDialog(p,id,DIALOG_STYLE_MSGBOX,"Награда сезона",body,"Забрать","Назад");
        }
        case 3,4:{
            if(BVBP_Buy(p,season,screen,xp))SendClientMessage(p,COLOR_INFO,"Покупка сохранена.");
            else SendClientMessage(p,COLOR_INFO,"Покупка не выполнена: проверьте баланс и уровень. Монеты не списаны.");
            BVBP_Menu(p);
        }
        case 5:BVBP_Menu(p);
        case 6:{
            if(BVBP_Claim(p,season,tier,track))SendClientMessage(p,COLOR_INFO,"Награда получена.");
            else SendClientMessage(p,COLOR_INFO,"Награда не выдана. Проверьте уровень и ветку. Для машины нужны место в гараже и совместимый пакет моделей.");
            BVBP_Track(p,track);
        }
    }return 1;
}
stock BVBP_Command(p,const cmd[]){
    if(!strcmp(cmd,"/bp",true)){BVBP_Menu(p);return 1;}
    if(!strcmp(cmd,"/bp quests",true)){
        if(BVBP_Player(p) && BVBP_SeasonAt(gettime()))BVBP_ShowQuests(p);else BVBP_Menu(p);return 1;
    }
    return 0;
}
