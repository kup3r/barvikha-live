// Production callbacks for prior stage jobs have already run against real SQLite.
// Boundary probes below use a rolled-back synthetic transaction, never a real player/account.
stock QBPQuestChecks() {
    new now=gettime(),season=BVBP_SeasonAt(now),acc=gA[1][aID],other=gA[0][aID],day=BVBPQ_Period(BVBPQ_PACK,now),week=BVBPQ_Period(BVBPQ_TRADES,now),bits;
    Check(season>0 && BVBPQ_Bits(acc,season,BVBPQ_ROUTE,day,bits) && bits==1 &&
        BVBPQ_Bits(acc,season,BVBPQ_TRADES,week,bits) && bits==1,"BP quests: completed three-stop courier order counts but cancelled/partial maintenance and repeated handovers do not");
    Check(BVBPQ_Bits(other,season,BVBPQ_PACK,day,bits) && bits==1 &&
        BVBPQ_Bits(other,season,BVBPQ_ROUTE,day,bits) && !bits,"BP quests: only the paid packing job counts for its own account");
    new base,premium,xp;
    Check(BVBP_State(acc,season,base,premium) && base==50 && !premium,"BP quests: actual completed courier earned exactly the daily 50 BP XP on free track");
    BVBP_ShowQuests(1);
    Check(strfind(qDialogBody[1],"Курьер: готово, техник: нет")>=0 && strfind(qDialogBody[1],"00:00 UTC")>=0 &&
        strfind(qDialogBody[1],"/fcontract")>=0 && BVBP_State(acc,season,xp,premium) && xp==base,
        "BP quests: status screen reports each profession and UTC resets without minting XP");
    // 1970-01-05 and 1970-01-12 were Mondays; 1970-01-06 was Tuesday.
    Check(BVBPQ_Period(1,431999)+1==BVBPQ_Period(1,432000) && BVBPQ_Period(3,431999)==BVBPQ_Period(3,432000) &&
        BVBPQ_Period(3,950399)+1==BVBPQ_Period(3,950400),"BP quests: exact UTC midnight resets daily; Sunday to Monday resets week");
    new before=BVBP_SeasonStart(season)-1,after=BVBP_SeasonEnd(season);
    Check(BVBP_SeasonAt(before)==0 && BVBP_SeasonAt(after)==0 &&
        BVBPQ_PackInTx(acc,910001,before) && BVBPQ_RouteInTx(acc,910002,2,after) && BVBPQ_PostInTx(acc,other,910003,after),
        "BP quests: outside the exact season interval ordinary job callbacks are successful no-ops");
    if(!BV_Begin()){Check(false,"BP quests: start disposable transaction");return;}
    new altDay=day+9,altWeek=week+9;
    Check(BVBPQ_Mark(acc,season,BVBPQ_PACK,900001,altDay) && BVBPQ_Mark(acc,season,BVBPQ_PACK,900001,altDay) &&
        BVBPQ_Mark(acc,season,BVBPQ_PACK,900002,altDay) && BVBP_State(acc,season,xp,premium) && xp==base &&
        BVBPQ_Bits(acc,season,BVBPQ_PACK,altDay,bits) && bits==3,"BP quests: packed jobs are distinct, partial goal pays no XP");
    Check(BVBPQ_Mark(acc,season,BVBPQ_PACK,900003,altDay) && BVBPQ_Mark(acc,season,BVBPQ_PACK,900004,altDay) &&
        BVBPQ_Mark(acc,season,BVBPQ_PACK,900003,altDay+1) && BVBPQ_Bits(acc,season,BVBPQ_PACK,altDay+1,bits) && !bits &&
        BVBP_State(acc,season,xp,premium) && xp==base+30,"BP quests: third packing job pays once; fourth cannot farm XP, same saved receipt cannot replay into next day");
    Check(BVBPQ_Mark(acc,season,BVBPQ_TRADES,910001,altWeek,2) && BVBPQ_Mark(acc,season,BVBPQ_TRADES,910002,altWeek,2) &&
        BVBPQ_Bits(acc,season,BVBPQ_TRADES,altWeek,bits) && bits==2 && BVBPQ_Mark(acc,season,BVBPQ_TRADES,910003,altWeek,1) &&
        BVBP_State(acc,season,xp,premium) && xp==base+130,"BP quests: two runs of one profession count once, second profession completes the weekly");
    Check(BVBPQ_Mark(acc,season,BVBPQ_PACK,900010,altDay+1) && BVBPQ_Bits(acc,season,BVBPQ_PACK,altDay+1,bits) && bits==1 &&
        BVBP_State(acc,season,xp,premium) && xp==base+130,"BP quests: fresh period starts independent progress and keeps earned season XP");
    Check(BV_SQL("ALTER TABLE bp_quest_marks RENAME TO qa_bp_saved_marks") && BV_SQL("CREATE TABLE bp_quest_marks(foreign_shape TEXT)") &&
        !BVBP_QuestsInit() && Scalar("SELECT count(*) AS value FROM pragma_table_info('bp_quest_marks') WHERE name='foreign_shape'")==1,
        "BP quests: reject incompatible optional storage without overwriting it");
    BV_Rollback();
    Check(BVBP_State(acc,season,xp,premium) && xp==base &&
        BVBPQ_Bits(acc,season,BVBPQ_TRADES,altWeek,bits) && !bits,"BP quests: XP and progress cannot partially survive transaction rollback");
}
