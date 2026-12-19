// Each mark is a real completed server job, never a chat/UI/transfer event.
// Only store slots that count: <=4 daily and <=3 weekly per account.
// The source ID on every mark comes from job_runs, route_runs, or family_civic_runs.
// Source completion, all participants' marks, and BP XP commit or roll back together.
#define BVBPQ_PACK    (1)
#define BVBPQ_ROUTE   (2)
#define BVBPQ_TRADES  (3)
#define BVBPQ_POST    (4)

stock BVBP_QuestsInit() {
    static const ddl[]="CREATE TABLE bp_quest_marks(account_id INTEGER NOT NULL REFERENCES accounts(id),season INTEGER NOT NULL CHECK(season>0),quest INTEGER NOT NULL CHECK(quest BETWEEN 1 AND 4),period INTEGER NOT NULL CHECK(period>=0),run_id INTEGER NOT NULL CHECK(run_id>0),slot INTEGER NOT NULL CHECK(slot BETWEEN 1 AND 3),PRIMARY KEY(account_id,quest,run_id),UNIQUE(account_id,season,quest,period,slot))";
    return gInTransaction && BVCal_Schema("bp_quest_marks",ddl);
}
stock BVBPQ_Period(quest,at) {
    // Epoch day zero is Thursday. Week boundary is Monday 00:00 UTC; divide first to avoid overflow.
    return quest==BVBPQ_PACK || quest==BVBPQ_ROUTE ? at/86400 : (at/86400+3)/7;
}
stock BVBPQ_Goal(quest) {
    switch(quest){case BVBPQ_PACK:return 3;case BVBPQ_ROUTE,BVBPQ_POST:return 1;case BVBPQ_TRADES:return 2;}
    return 0;
}
stock BVBPQ_XP(quest) {
    switch(quest){case BVBPQ_PACK:return 30;case BVBPQ_ROUTE:return 50;case BVBPQ_TRADES,BVBPQ_POST:return 100;}
    return 0;
}
stock bool:BVBPQ_Bits(account,season,quest,period,&bits) {
    new sql[195];
    format(sql,sizeof sql,"SELECT COALESCE(sum(1 << (slot-1)),0) AS value FROM bp_quest_marks WHERE account_id=%d AND season=%d AND quest=%d AND period=%d",account,season,quest,period);
    return BV_Int(sql,bits);
}
stock BVBPQ_Count(bits) {return (bits&1)+((bits>>1)&1)+((bits>>2)&1);}
stock bool:BVBPQ_Mark(account,season,quest,run,period,kind=0) {
    new goal=BVBPQ_Goal(quest),bits;
    if(!gInTransaction || account<1 || season<1 || !goal || run<1 || period<0 ||
        !BVBPQ_Bits(account,season,quest,period,bits))return false;
    new count=BVBPQ_Count(bits),slot=count+1;
    if(count>=goal)return true;
    if(quest==BVBPQ_TRADES){
        if(kind<1 || kind>2)return false;
        slot=kind;
        if(bits & (1<<(slot-1)))return true;
    }
    new sql[255],changed;
    format(sql,sizeof sql,"INSERT INTO bp_quest_marks(account_id,season,quest,period,run_id,slot) VALUES(%d,%d,%d,%d,%d,%d) ON CONFLICT(account_id,quest,run_id) DO NOTHING",account,season,quest,period,run,slot);
    if(!BV_SQL(sql) || !BV_Int("SELECT changes() AS value",changed))return false;
    return !changed || count+1<goal || BVBP_AddXPInTx(account,season,BVBPQ_XP(quest));
}
stock BVBPQ_PackInTx(account,run,at) {
    new season=BVBP_SeasonAt(at);
    return !season || BVBPQ_Mark(account,season,BVBPQ_PACK,run,BVBPQ_Period(BVBPQ_PACK,at));
}
stock BVBPQ_RouteInTx(account,run,kind,at) {
    new season=BVBP_SeasonAt(at);
    if(!season)return true;
    return BVBPQ_Mark(account,season,BVBPQ_ROUTE,run,BVBPQ_Period(BVBPQ_ROUTE,at)) &&
        BVBPQ_Mark(account,season,BVBPQ_TRADES,run,BVBPQ_Period(BVBPQ_TRADES,at),kind);
}
stock BVBPQ_PostInTx(first,second,run,at) {
    new season=BVBP_SeasonAt(at);
    if(!season)return true;
    new week=BVBPQ_Period(BVBPQ_POST,at);
    return first!=second && BVBPQ_Mark(first,season,BVBPQ_POST,run,week) && BVBPQ_Mark(second,season,BVBPQ_POST,run,week);
}
stock BVBP_ShowQuests(p) {
    if(!BVAuth_Logged(p) || !gEntered[p])return 0;
    new at=gettime(),season=BVBP_SeasonAt(at),bits[5],account=gA[p][aID];
    if(!season){SendClientMessage(p,COLOR_INFO,"Сейчас нет активного сезона.");return 0;}
    for(new q=1;q<=4;q++)if(!BVBPQ_Bits(account,season,q,BVBPQ_Period(q,at),bits[q])){
        SendClientMessage(p,COLOR_INFO,"Задания сейчас недоступны.");return 0;
    }
    new form=BVBP_Form(p,5);
    if(form<0)return 0;
    new body[870],line[180];
    format(body,sizeof body,"Сегодня · обновление в 00:00 UTC\nУпаковщик: сдать три заказа (/job) · %d/3 · +30 XP\nЗавершить маршрут курьера или техника (/jobs) · %d/1 · +50 XP\n",
        BVBPQ_Count(bits[BVBPQ_PACK]),BVBPQ_Count(bits[BVBPQ_ROUTE]));
    strcat(body,"\nНа неделю · обновление в понедельник, 00:00 UTC\n",sizeof body);
    format(line,sizeof line,"Две профессии (/jobs) · %d/2 · +100 XP\n  Курьер: %s, техник: %s. Нужны полные маршруты.\n",
        BVBPQ_Count(bits[BVBPQ_TRADES]),(bits[BVBPQ_TRADES]&1) ? "готово":"нет",(bits[BVBPQ_TRADES]&2) ? "готово":"нет");
    strcat(body,line,sizeof body);
    format(line,sizeof line,"Семейная медпочта (/fcontract) · %d/1 · +100 XP каждому из двух исполнителей.\n",BVBPQ_Count(bits[BVBPQ_POST]));
    strcat(body,line,sizeof body);
    strcat(body,"\nОпыт пропуска начисляется автоматически за выполненное задание до максимума сезона. Премиум не нужен.",sizeof body);
    ShowPlayerDialog(p,form,DIALOG_STYLE_MSGBOX,"Сезон · задания",body,"Назад","");
    return 1;
}
