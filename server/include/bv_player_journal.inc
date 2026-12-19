// Read-only journal of the authenticated player's active work, quest, and canonical GPS.
#define BV_JOURNAL_DIALOG_BASE (8000)
#define BV_JOURNAL_DIALOG_COUNT (1000)
enum BV_JOURNAL_WORK {jwKind,jwRun,jwStep}
enum BV_JOURNAL_INTENT {
    jiDialog,jiAccount,jiSession,jiEpoch,jiIssued,jiWorkKind,jiWorkRun,jiWorkStep,jiQuest,jiGps
}
new gJournal[MAX_PLAYERS][BV_JOURNAL_INTENT],gJournalSerial[MAX_PLAYERS];

stock BVJournal_Reset(playerid) {gJournal[playerid][jiDialog]=0;}
stock bool:BVJournal_Player(playerid) {
    return BVAuth_Logged(playerid) && gEntered[playerid] && gSpawned[playerid] &&
        gA[playerid][aID]>0 && gA[playerid][aSession]>0;
}
stock bool:BVJournal_Work(account,work[BV_JOURNAL_WORK],dest[],size) {
    work[jwKind]=0;work[jwRun]=0;work[jwStep]=0;
    new run=BVJobs_Active(account);
    if(run<0)return false;
    if(run>0){
        new data[BV_ROUTE_DATA],site,label[48];
        if(!BVJobs_Read(account,run,data))return false;
        site=BVJobs_Site(data[jrKind],data[jrStep]);
        if(!BVJobs_SiteLabel(site,label,sizeof label))return false;
        work[jwKind]=data[jrKind];work[jwRun]=run;work[jwStep]=data[jrStep];
        format(dest,size,"%s · этап %d/3 · %d/%d с · GPS %d: %s",
            data[jrKind]==1 ? "Курьер":"Подсобный рабочий",data[jrStep]+1,data[jrSeconds],data[jrRequired],site,label);
        return true;
    }
    run=BVStage_ActiveRun(account);
    if(run<0)return false;
    if(!run){format(dest,size,"Активного заказа нет");return true;}
    new query[205],seconds,required,status;
    format(query,sizeof query,"SELECT status,seconds,required_seconds FROM job_runs WHERE id=%d AND account_id=%d AND active_key=1",run,account);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)!=1){BVDB_Free(r);return false;}
    status=BVDB_Int(r,"status");seconds=BVDB_Int(r,"seconds");required=BVDB_Int(r,"required_seconds");BVDB_Free(r);
    if((status!=1 && status!=2) || seconds<0 || required<1)return false;
    work[jwKind]=3;work[jwRun]=run;work[jwStep]=status;
    format(dest,size,"Упаковщик · %d/%d с · %s",seconds,required,status==2 ? "можно сдать":"в работе");
    return true;
}
stock BVJournal_Quest(account,dest[],size) {
    new stage=BVQuest_Stage(account);
    switch(stage){
        case 0:format(dest,size,"Первые шаги ещё не начаты");
        case 1:format(dest,size,"0/3 · добраться до вокзала (GPS 5)");
        case 2:format(dest,size,"1/3 · завершить один маршрутный заказ");
        case 3:format(dest,size,"2/3 · внести деньги на свой счёт");
        case 4:format(dest,size,"3/3 · награду можно забрать в квестах");
        case 5:format(dest,size,"3/3 · награда получена");
        default:format(dest,size,"Прогресс временно недоступен");
    }
    return stage;
}
stock BVJournal_Gps(playerid,dest[],size) {
    new id=gGPSNext[playerid],label[48],Float:x,Float:y,Float:z;
    if(id<1){format(dest,size,"Метка не выбрана");return 0;}
    if(BVJobs_SiteLabel(id,label,sizeof label) ||
       BVMarker_Destination(id,label,sizeof label,x,y,z)){
        format(dest,size,"#%d · %s",id,label);return id;
    }
    format(dest,size,"Метка больше недоступна");return -1;
}
stock BVJournal_Show(playerid) {
    BVJournal_Reset(playerid);
    if(!BVJournal_Player(playerid))return;
    new body[540],workText[135],questText[100],gpsText[90],work[BV_JOURNAL_WORK],account=gA[playerid][aID];
    if(!BVJournal_Work(account,work,workText,sizeof workText)){
        work[jwKind]=-1;format(workText,sizeof workText,"Данные работы временно недоступны");
    }
    new quest=BVJournal_Quest(account,questText,sizeof questText),gps=BVJournal_Gps(playerid,gpsText,sizeof gpsText);
    format(body,sizeof body,"Раздел\tСостояние\nРабота\t%s\nПервые шаги\t%s\nНавигатор GPS\t%s",workText,questText,gpsText);
    gJournalSerial[playerid]=(gJournalSerial[playerid]+1)%BV_JOURNAL_DIALOG_COUNT;
    new dialog=BV_JOURNAL_DIALOG_BASE+gJournalSerial[playerid];
    gJournal[playerid][jiDialog]=dialog;gJournal[playerid][jiAccount]=account;
    gJournal[playerid][jiSession]=gA[playerid][aSession];gJournal[playerid][jiEpoch]=gAuthEpoch[playerid];
    gJournal[playerid][jiIssued]=gettime();gJournal[playerid][jiWorkKind]=work[jwKind];
    gJournal[playerid][jiWorkRun]=work[jwRun];gJournal[playerid][jiWorkStep]=work[jwStep];
    gJournal[playerid][jiQuest]=quest;gJournal[playerid][jiGps]=gps;
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_TABLIST_HEADERS,"Журнал дел",body,"Открыть","Закрыть");
}
stock BVJournal_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<BV_JOURNAL_DIALOG_BASE || dialogid>=BV_JOURNAL_DIALOG_BASE+BV_JOURNAL_DIALOG_COUNT)return 0;
    if(dialogid!=gJournal[playerid][jiDialog])return 1;
    BVJournal_Reset(playerid);
    if(!response || listitem<0 || listitem>2 || !BVJournal_Player(playerid))return 1;
    new age=gettime()-gJournal[playerid][jiIssued],account=gA[playerid][aID];
    if(age<0 || age>=60 || account!=gJournal[playerid][jiAccount] ||
       gA[playerid][aSession]!=gJournal[playerid][jiSession] || gAuthEpoch[playerid]!=gJournal[playerid][jiEpoch])return 1;
    new bool:opened;
    switch(listitem){
        case 0:{
            new current[BV_JOURNAL_WORK],scratch[135];
            if(gJournal[playerid][jiWorkKind]>=0 && BVJournal_Work(account,current,scratch,sizeof scratch) &&
               current[jwKind]==gJournal[playerid][jiWorkKind] && current[jwRun]==gJournal[playerid][jiWorkRun] &&
               current[jwStep]==gJournal[playerid][jiWorkStep]){BVJobs_Menu(playerid);opened=true;}
        }
        case 1:if(gJournal[playerid][jiQuest]>=0 && BVQuest_Stage(account)==gJournal[playerid][jiQuest]){BVQuest_Show(playerid);opened=true;}
        case 2:{
            new scratch[90];
            if(gJournal[playerid][jiGps]>=0 && BVJournal_Gps(playerid,scratch,sizeof scratch)==gJournal[playerid][jiGps])
                {BV2_Command(playerid,"/gps");opened=true;}
        }
    }
    if(!opened)SendClientMessage(playerid,COLOR_INFO,"Данные изменились или временно недоступны. Откройте /journal ещё раз.");
    return 1;
}
