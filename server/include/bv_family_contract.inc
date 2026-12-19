// Cooperative civic dispatch. Never touches inventory, wallet, XP or core schema version.
// Each successful dispatch is one durable row, not two loosely coupled awards.
#define BVCF_BASE (13500)
#define BVCF_COUNT (500)
enum BVCF_WINDOW {cfDialog,cfFamily,cfRun,cfPhase,cfAccount,cfSession,cfEpoch,cfIssued,cfScreen}
new gCFWindow[MAX_PLAYERS][BVCF_WINDOW],gCFSerial[MAX_PLAYERS],gCFReuseAfter[MAX_PLAYERS],bool:gCFReady;

stock BVCF_Init() {
    gCFReady=false;
    new v,fk,n;
    // Never infer compatibility from a failed metadata read; do not repair, drop or migrate a foreign table.
    if(gInTransaction || !BV_Int("SELECT user_version AS value FROM pragma_user_version",v) || v!=13 ||
       !BV_Int("SELECT foreign_keys AS value FROM pragma_foreign_keys",fk) || fk!=1 ||
       !BV_Int("SELECT count(*) AS value FROM sqlite_master WHERE name='family_civic_runs'",n))return;
    static const ddl[]="CREATE TABLE family_civic_runs(id INTEGER PRIMARY KEY AUTOINCREMENT,family_id INTEGER NOT NULL REFERENCES families(id) ON DELETE CASCADE,issuer INTEGER NOT NULL REFERENCES accounts(id),first_actor INTEGER REFERENCES accounts(id),second_actor INTEGER REFERENCES accounts(id),active INTEGER CHECK(active=1),opened INTEGER NOT NULL,finished INTEGER,UNIQUE(family_id,active),CHECK((active IS 1 AND second_actor IS NULL AND finished IS NULL) OR (active IS NULL AND first_actor IS NOT NULL AND second_actor IS NOT NULL AND first_actor<>second_actor AND finished IS NOT NULL)))";
    if(n==0)gCFReady=BV_SQL(ddl);
    else {
        new DBResult:r=BVDB_Query(gDatabase,"SELECT sql FROM sqlite_master WHERE type='table' AND name='family_civic_runs'");
        if(r){
            new shape[sizeof ddl+1];
            if(BVDB_Rows(r)==1){BVDB_String(r,"sql",shape,sizeof shape);gCFReady=!strcmp(shape,ddl);}
            BVDB_Free(r);
        }
    }
    if(!gCFReady)print("[Barviha] Family civic dispatch disabled: optional storage unavailable or incompatible.");
}
stock BVCF_Reset(p){gCFWindow[p][cfDialog]=0;}
stock bool:BVCF_Member(p,&family,&leader) {
    new name[25];
    return gCFReady && IsPlayerConnected(p) && BVAuth_Logged(p) && gEntered[p] && gSpawned[p] && gA[p][aSession]>0 &&
        gA[p][aID]>0 && gA[p][aHealth]>0.0 && BVFamily_Get(gA[p][aID],family,leader,name,sizeof name) && family>0;
}
stock bool:BVCF_State(family,&run,&phase,&first) {
    run=0;phase=0;first=0;
    new q[370];format(q,sizeof q,"SELECT id,CASE WHEN active IS NULL THEN 0 WHEN m.account_id IS NULL THEN 1 ELSE 2 END AS phase,COALESCE(m.account_id,0) AS actor FROM family_civic_runs r LEFT JOIN family_members m ON m.family_id=r.family_id AND m.account_id=r.first_actor WHERE r.family_id=%d ORDER BY r.id DESC LIMIT 1",family);
    new DBResult:r=BVDB_Query(gDatabase,q);if(!r)return false;
    if(BVDB_Rows(r)){run=BVDB_Int(r,"id");phase=BVDB_Int(r,"phase");first=BVDB_Int(r,"actor");}
    BVDB_Free(r);return true;
}
stock BVCF_Ticket(p,family,run,phase,screen) {
    // Do not recycle any numeric ID while a client could still replay its previous 60-second form.
    if(gCFSerial[p]>=BVCF_COUNT){
        if(gettime()<gCFReuseAfter[p]){SendClientMessage(p,COLOR_INFO,"Слишком много запросов. Повторите через минуту.");return -1;}
        gCFSerial[p]=0;
    }
    gCFWindow[p][cfDialog]=BVCF_BASE+gCFSerial[p]++;
    if(gCFSerial[p]==BVCF_COUNT)gCFReuseAfter[p]=gettime()+60;
    gCFWindow[p][cfFamily]=family;gCFWindow[p][cfRun]=run;
    gCFWindow[p][cfPhase]=phase;gCFWindow[p][cfScreen]=screen;gCFWindow[p][cfAccount]=gA[p][aID];
    gCFWindow[p][cfSession]=gA[p][aSession];gCFWindow[p][cfEpoch]=gAuthEpoch[p];gCFWindow[p][cfIssued]=gettime();
    return gCFWindow[p][cfDialog];
}
stock BVCF_Menu(p) {
    BVCF_Reset(p);
    new family,leader,run,phase,first;
    if(!gCFReady){SendClientMessage(p,COLOR_INFO,"Семейные контракты временно недоступны.");return;}
    if(!BVCF_Member(p,family,leader)){SendClientMessage(p,COLOR_INFO,"Контракты доступны участникам семьи после появления в мире.");return;}
    if(!BVCF_State(family,run,phase,first)){SendClientMessage(p,COLOR_INFO,"Не удалось прочитать диспетчерскую.");return;}
    new body[415],title[64]="Семейная доставка · медпочта";
    if(!phase)format(body,sizeof body,"Действие\tМедпочта: вокзал > медцентр\n%s\tНужны двое из семьи\nИстория доставок\tПоследние пять",leader==gA[p][aID] ? "Взять контракт":"Ожидать лидера");
    else {
        new label[48];if(!BVJobs_SiteLabel(phase==1 ? 5:3,label,sizeof label))return;
        format(title,sizeof title,"Медпочта #%d · этап %d/2",run,phase);
        format(body,sizeof body,"Действие\t%s\n%s\t%s\nПоказать на GPS\tЗаменит текущую метку\nИстория доставок\tПоследние пять",label,
            phase==1?"Принять отправление":"Подтвердить доставку",phase==1?"Лично на вокзале":"Другой участник у медцентра");
    }
    ShowPlayerDialog(p,BVCF_Ticket(p,family,run,phase,0),DIALOG_STYLE_TABLIST_HEADERS,title,body,"Выбрать","Закрыть");
}
stock BVCF_History(p,family,run,phase) {
    new f,l;if(!BVCF_Member(p,f,l) || f!=family)return;
    new sql[300],body[620]="Завершённые доставки (сначала последние):",line[96];
    format(sql,sizeof sql,"SELECT id,first_actor,second_actor FROM family_civic_runs WHERE active IS NULL AND family_id=%d AND EXISTS(SELECT 1 FROM family_members WHERE family_id=%d AND account_id=%d) ORDER BY id DESC LIMIT 5",family,family,gA[p][aID]);
    new DBResult:r=BVDB_Query(gDatabase,sql);if(!r)return;
    new count=BVDB_Rows(r);
    if(!count)strcat(body,"\nПока ни одной. Два разных участника должны посетить свои точки.",sizeof body);
    for(new i=0;i<count;i++){format(line,sizeof line,"\n#%d · вокзал: #%d, медцентр: #%d",BVDB_Int(r,"id"),BVDB_Int(r,"first_actor"),BVDB_Int(r,"second_actor"));strcat(body,line,sizeof body);BVDB_Next(r);}
    BVDB_Free(r);ShowPlayerDialog(p,BVCF_Ticket(p,family,run,phase,1),DIALOG_STYLE_MSGBOX,"Журнал медпочты",body,"Назад","");
}
stock bool:BVCF_At(p,site) {
    new Float:x,Float:y,Float:z,age=gettime()-gLastPacket[p];
    return age>=0 && age<=3 && !gStaffFrozen[p] && GetPlayerState(p)==PLAYER_STATE_ONFOOT && !GetPlayerVirtualWorld(p) &&
        !GetPlayerInterior(p) && BVPublicSitePosition(site,x,y,z) && IsPlayerInRangeOfPoint(p,10.0,x,y,z);
}
stock BVCF_Act(p,family,run,phase,leader,first) {
    new account=gA[p][aID],q[640],at=gettime();
    if(!phase){
        if(leader!=account){SendClientMessage(p,COLOR_INFO,"Только действующий лидер может взять доставку.");return;}
        format(q,sizeof q,"INSERT INTO family_civic_runs(family_id,issuer,active,opened) SELECT id,%d,1,%d FROM families WHERE id=%d AND leader_account_id=%d AND (SELECT COUNT(*) FROM family_members WHERE family_id=%d)>=2 AND (SELECT COALESCE(MAX(id),0) FROM family_civic_runs WHERE family_id=%d)=%d AND NOT EXISTS(SELECT 1 FROM family_civic_runs WHERE family_id=%d AND active=1)",account,gettime(),family,account,family,family,run,family);
    }else {
        if(phase==2 && first==account){SendClientMessage(p,COLOR_INFO,"Отправление приняли вы. Доставку у медцентра подтверждает другой участник семьи.");return;}
        if(!BVCF_At(p,phase==1?5:3)){SendClientMessage(p,COLOR_INFO,"Подойдите пешком к указанной точке на улице (не дальше 10 м).");return;}
        if(phase==1)format(q,sizeof q,"UPDATE family_civic_runs SET first_actor=%d WHERE id=%d AND active=1 AND NOT EXISTS(SELECT 1 FROM family_members m WHERE m.family_id=family_civic_runs.family_id AND m.account_id=family_civic_runs.first_actor) AND family_id=%d AND EXISTS(SELECT 1 FROM family_members WHERE family_id=%d AND account_id=%d)",account,run,family,family,account);
        else format(q,sizeof q,"UPDATE family_civic_runs SET second_actor=%d,finished=%d,active=NULL WHERE id=%d AND active=1 AND first_actor<>%d AND first_actor=%d AND EXISTS(SELECT 1 FROM family_members m WHERE m.family_id=family_civic_runs.family_id AND m.account_id=family_civic_runs.first_actor) AND family_id=%d AND EXISTS(SELECT 1 FROM family_members WHERE family_id=%d AND account_id=%d)",account,at,run,account,first,family,family,account);
    }
    if(phase==2){
        if(!BV_Begin()){SendClientMessage(p,COLOR_INFO,"Доставка не записана. Попробуйте ещё раз.");return;}
        if(!BVFamily_Changed(q) || !BVBPQ_PostInTx(first,account,run,at) || !BV_Commit()){
            BV_Rollback();SendClientMessage(p,COLOR_INFO,"Доставка не записана. Проверьте заказ и попробуйте ещё раз.");return;
        }
    }else if(!BVFamily_Changed(q)){SendClientMessage(p,COLOR_INFO,"Действие не записано. Проверьте состав семьи (минимум двое для старта) и состояние заказа.");return;}
    switch(phase){
        case 0:SendClientMessage(p,COLOR_INFO,"Контракт открыт! Один участник принимает медпочту на вокзале, второй доставляет в медцентр.");
        case 1:SendClientMessage(p,COLOR_INFO,"Отправление принято! Теперь другой участник подтверждает доставку у медцентра.");
        case 2:SendClientMessage(p,COLOR_INFO,"Доставка завершена! Оба участника записаны в семейном журнале.");
    }
}
stock BVCF_Reply(p,id,response,row) {
    if(id<BVCF_BASE || id>=BVCF_BASE+BVCF_COUNT)return 0;
    if(gCFWindow[p][cfDialog]!=id)return 1;
    BVCF_Reset(p);
    new f,l,r,ph,first,age=gettime()-gCFWindow[p][cfIssued];
    if(age<0 || age>=60 || !BVCF_Member(p,f,l) || f!=gCFWindow[p][cfFamily] || gA[p][aID]!=gCFWindow[p][cfAccount] ||
       gA[p][aSession]!=gCFWindow[p][cfSession] || gAuthEpoch[p]!=gCFWindow[p][cfEpoch])return 1;
    if(response!=1)return 1;
    if(!BVCF_State(f,r,ph,first))return 1;
    if(gCFWindow[p][cfScreen] || r!=gCFWindow[p][cfRun] || ph!=gCFWindow[p][cfPhase]){BVCF_Menu(p);return 1;}
    if(row==0){BVCF_Act(p,f,r,ph,l,first);BVCF_Menu(p);}
    else if(ph && row==1){BV2_GPS(p,ph==1?5:3);}
    else if(row==(ph?2:1))BVCF_History(p,f,r,ph);
    return 1;
}
stock BVCF_Command(p,const cmd[]) {
    if(strcmp(cmd,"/fcontract",true))return 0;
    BVCF_Menu(p);return 1;
}
