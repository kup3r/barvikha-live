stock QJournal() {
    new account=gA[1][aID],cash=qCash[1],work=BVJobs_Active(account),quest=BVQuest_Stage(account),gps=gGPSNext[1];
    new ledger=Scalar("SELECT count(*) AS value FROM wallet_ledger"),audits=Scalar("SELECT count(*) AS value FROM audit"),dialog,prior,query[170];
    new bool:native0=gNativeUI[0],bool:native1=gNativeUI[1];gNativeUI[0]=false;gNativeUI[1]=false;

    BV4_Command(1,"/mm");prior=gMenuDialog[1];
    Check(strfind(qDialogBody[1],"Помощь")>=0 && strfind(qDialogBody[1],"Журнал дел")>=0,"journal is appended to the existing player menu");
    BV4_Dialog(1,prior,1,22,"");dialog=qDialog[1];
    Check(!strcmp(qDialogTitle[1],"Журнал дел") && strfind(qDialogBody[1],"Курьер · этап 1/3 · 1/20 с")>=0 &&
        strfind(qDialogBody[1],"2/3 · внести деньги")>=0 && strfind(qDialogBody[1],"#7 · ГИБДД")>=0,
        "actual player journal shows own active work, next starter objective and confirmed GPS");
    Check(strfind(qDialogBody[1],"Подсобный рабочий")==-1 && work>0 && quest==3 && gps==7,"journal reads real current snapshots only");
    BV4_Dialog(1,dialog,0,0,"");BV4_Dialog(1,dialog,1,0,"");
    Check(qDialog[1]==dialog && BVJobs_Active(account)==work,"closing journal and replay do not navigate or cancel work");

    prior=qDialog[0];BV4_Command(0,"/journal 2");Check(qDialog[0]==prior,"journal rejects a target-account argument");
    BV4_Command(0,"/journal");
    Check(strfind(qDialogBody[0],"Курьер")==-1 && strfind(qDialogBody[0],"Первые шаги ещё не начаты")>=0,
        "another authenticated account cannot read work or quest from the first journal");
    gEntered[1]=false;prior=qDialog[1];BV4_Command(1,"/journal");gEntered[1]=true;
    Check(qDialog[1]==prior,"not-yet-entered account cannot open journal");

    BV4_Command(1,"/journal");dialog=qDialog[1];
    BV4_Command(1,"/mm");prior=qDialog[1];BV4_Dialog(1,dialog,1,0,"");
    Check(qDialog[1]==prior && !strcmp(qDialogTitle[1],"Меню игрока"),"a new player menu invalidates earlier journal navigation");

    BV4_Command(1,"/journal");dialog=qDialog[1];gA[1][aSession]++;
    BV4_Dialog(1,dialog,1,1,"");gA[1][aSession]--;
    Check(qDialog[1]==dialog,"different auth session rejects a replayed journal response");
    BV4_Command(1,"/journal");dialog=qDialog[1];gJournal[1][jiIssued]=gettime()-61;
    BV4_Dialog(1,dialog,1,1,"");
    Check(qDialog[1]==dialog,"expired journal cannot navigate");
    BV4_Command(1,"/journal");dialog=qDialog[1];BV4_Dialog(1,dialog,1,99,"");
    Check(qDialog[1]==dialog,"forged journal row does nothing");

    BV4_Command(1,"/journal");dialog=qDialog[1];
    if(BV_Begin()){
        format(query,sizeof query,"UPDATE route_runs SET step=1 WHERE id=%d",work);
        Check(BV_SQL(query),"fixture advances route under isolated transaction");
        BV4_Dialog(1,dialog,1,0,"");BV_Rollback();
        Check(qDialog[1]==dialog,"old work row cannot open a newly changed route stage");
    }else Check(false,"fixture could not open route test transaction");
    BV4_Command(1,"/journal");dialog=qDialog[1];BV4_Dialog(1,dialog,1,0,"");
    Check(qDialog[1]==gJobsDialog[1] && !strcmp(qDialogTitle[1],"Текущая работа"),"work row opens genuine current job view");

    BV4_Command(1,"/journal");dialog=qDialog[1];BV4_Dialog(1,dialog,1,1,"");
    Check(qDialog[1]==gQuestDialog[1] && strfind(qDialogTitle[1],"Первые шаги")==0 && BVQuest_Stage(account)==quest,
        "quest row opens genuine menu without changing progress");
    BV4_Command(1,"/journal");dialog=qDialog[1];BV2_Command(1,"/gps 8");BV4_Dialog(1,dialog,1,2,"");
    Check(qDialog[1]==dialog && gGPSNext[1]==8,"stale journal GPS row cannot act on a changed waypoint");
    BV2_Command(1,"/gps 7");BV4_Command(1,"/journal");BV4_Dialog(1,qDialog[1],1,2,"");
    Check(qDialog[1]==BV_D_GPS && gGPSNext[1]==gps,"navigation row opens genuine GPS chooser without changing the target");
    gNativeUI[1]=true;
    new gpsEpoch=gNativeRequest[1],frame[32];BV4_Command(1,"/journal");BV4_Dialog(1,qDialog[1],1,2,"");
    format(frame,sizeof frame,"~BVU2~NE|%d|1",gpsEpoch+1);
    Check(gNativeRequest[1]==gpsEpoch+1 && !strcmp(qSLast[1],frame) && gGPSNext[1]==gps,
          "native journal navigator opens BVU2 catalogue without sending or changing a waypoint");
    gNativeUI[1]=false;
    Check(qCash[1]==cash && BVJobs_Active(account)==work && BVQuest_Stage(account)==quest &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger")==ledger && Scalar("SELECT count(*) AS value FROM audit")==audits,
        "journal opening/navigation writes no progression, money, wallet entries or audit records");
    gNativeUI[0]=native0;gNativeUI[1]=native1;
}
