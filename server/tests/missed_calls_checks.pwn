// Executed inside the existing two real-process fixture on two synthetic game accounts.
stock QMissedCount(owner) {
    new query[100];format(query,sizeof query,"SELECT count(*) AS value FROM rp_missed_calls WHERE recipient=%d",owner);return Scalar(query);
}
stock QMissed_OpenCallback(playerid) {
    BVPhone_Command(playerid,"/phone missed");QContacts_Respond(playerid,0);return qDialog[playerid];
}
stock QMissedCalls(first,second) {
    new number[7],balance,caller,dialog,id,epoch,query[185],now=gettime();
    Check(gMissedReady && QMissedCount(second)==1 && QMissedCount(first)==0,"one real timeout recorded, previous accepted, cancelled and blocked calls were not");
    BVPhone_Pulse(0,now);BVPhone_Pulse(1,now);
    BVPhone_Command(0,"/phone missed");
    Check(QMissedCount(second)==1 && strfind(qDialogBody[0],"Пропущенных звонков пока нет")>=0,"both peer pulses cannot duplicate a call; sender sees no receiver history");
    BVPhone_Command(1,"/phone");QContacts_Respond(1,12);
    id=gMissedRows[1][0];
    Check(qDialog[1]>=BV_MISSED_BASE && qDialog[1]<BV_MISSED_BASE+BV_PHONE_DIALOG_COUNT &&
          gPhoneIntent[1][piAmount]==1 && strfind(qDialogBody[1],"00123")>=0 && strfind(qDialogTitle[1],"UTC")>=0 &&
          BVMissed_Read(second,id,number,sizeof number,caller) && caller==first && !strcmp(number,"00123") &&
          !BVMissed_Read(first,id,number,sizeof number,caller),"legacy menu shows only recipient's actual ring with leading zero, UTC and account-private row lookup");
    QContacts_Respond(1,0);dialog=qDialog[1];
    Check(gPhoneIntent[1][piAction]==pMissedConfirm && strfind(qDialogBody[1],"10 руб.")>=0 && !gPhoneCall[1][pcPhase],"opening a row shows the answer tariff, does not dial");
    QContacts_At(1,dialog,0,0);QContacts_At(1,dialog,1,0);
    Check(gPhoneIntent[1][piAction]==pMissedList && !gPhoneCall[0][pcPhase],"Back and replay do not place a call");
    dialog=QMissed_OpenCallback(1);QContacts_At(1,dialog,1,0);
    Check(!gPhoneCall[1][pcPhase] && BVPhone_Active(1,number,sizeof number,balance) && balance==0,"callback without credit does not ring and changes nothing");
    format(query,sizeof query,"UPDATE phone_sims SET balance=10 WHERE account_id=%d",second);
    Check(BV_SQL(query),"fund only the synthetic recipient SIM to test reverse calls");
    dialog=QMissed_OpenCallback(1);epoch=gAuthEpoch[1];gAuthEpoch[1]++;QContacts_At(1,dialog,1,0);gAuthEpoch[1]=epoch;
    Check(!gPhoneCall[1][pcPhase] && !gPhoneIntent[1][piDialog],"re-login blocks an old missed-call confirmation");
    dialog=QMissed_OpenCallback(1);BVPhone_Command(1,"/phone eject");BVPhone_Command(1,"/phone insert");QContacts_At(1,dialog,1,0);
    Check(!gPhoneCall[1][pcPhase] && !gPhoneIntent[1][piDialog],"eject and reinsert cannot revive old callback intent");
    gPhoneDnd[0]=true;dialog=QMissed_OpenCallback(1);QContacts_At(1,dialog,1,0);gPhoneDnd[0]=false;
    Check(QMissedCount(first)==0 && !gPhoneCall[1][pcPhase] && BVPhone_Active(1,number,sizeof number,balance) && balance==10,"standard DND prevents callback, activity leak and cost");
    gPhoneNextRing[1]=0;dialog=QMissed_OpenCallback(1);QContacts_At(1,dialog,1,0);
    Check(gPhoneCall[0][pcPhase]==BV_PHONE_RINGING && gPhoneCall[1][pcPhase]==BV_PHONE_DIALING &&
          BVPhone_Active(1,number,sizeof number,balance) && balance==10,"only confirmed callback starts normal ringing without a debit");
    BVPhone_Pulse(1,gPhoneCall[1][pcUntil]-1);
    Check(gPhoneCall[0][pcPhase]==BV_PHONE_RINGING && QMissedCount(first)==0,"active ring is not persisted before its deadline");
    BVPhone_Pulse(1,gPhoneCall[1][pcUntil]);BVPhone_Pulse(0,now+100);
    Check(QMissedCount(first)==1 && QMissedCount(second)==1 && !gPhoneCall[0][pcPhase],"caller-first pulse records receiver only and once; reverse miss survives restart");
    QContacts_At(1,dialog,1,0);
    Check(!gPhoneCall[0][pcPhase],"confirmed outgoing command cannot replay after timeout");
    gPhoneNextRing[1]=0;dialog=QMissed_OpenCallback(1);QContacts_At(1,dialog,1,0);BVPhone_Command(0,"/phone decline");
    BVPhone_Pulse(0,now+100);BVPhone_Pulse(1,now+100);
    Check(QMissedCount(first)==1 && BVPhone_Active(1,number,sizeof number,balance) && balance==10,"explicit decline is neither missed nor paid");
    gPhoneNextRing[1]=0;dialog=QMissed_OpenCallback(1);QContacts_At(1,dialog,1,0);
    qConnected[0]=false;BVPhone_Pulse(1,now+100);qConnected[0]=true;
    Check(!gPhoneCall[0][pcPhase] && QMissedCount(first)==1,"lost or reused counterpart is not logged by timeout");
    gPhoneNextRing[1]=0;dialog=QMissed_OpenCallback(1);QContacts_At(1,dialog,1,0);
    BVPhone_Command(0,"/phone answer");BVPhone_Command(0,"/phone answer");BVPhone_Pulse(1,now+100);
    Check(gPhoneCall[1][pcPhase]==BV_PHONE_CONNECTED && QMissedCount(first)==1 && BVPhone_Active(1,number,sizeof number,balance) && balance==0,
          "accepted return call uses ordinary single ten-ruble charge; connected call never times out as missed");
    BVPhone_Command(0,"/phone hangup");dialog=QMissed_OpenCallback(1);
    new bool:allRang=true;
    for(new i=0;i<BV_MISSED_CAP+2;i++){
        gPhoneNextRing[0]=0;if(!BVPhone_Call(0,"000456")){allRang=false;break;}
        BVPhone_Pulse(i%2,gPhoneCall[0][pcUntil]);
    }
    Check(allRang && QMissedCount(second)==BV_MISSED_CAP && QMissedCount(first)==1 && !BVMissed_Read(second,id,number,sizeof number,caller),
          "real extra rings cap only their recipient at ten and prune oldest exact row");
    QContacts_At(1,dialog,1,0);
    Check(!gPhoneCall[0][pcPhase] && strfind(qSLast[1],"Откройте журнал заново")>=0,"a pruned selected row cannot be silently replaced by a newer call");
    new bool:savedReady=gMissedReady;gMissedReady=false;gPhoneNextRing[0]=0;
    Check(BVPhone_Call(0,"000456"),"existing phone remains usable when optional history is unavailable");
    BVPhone_Pulse(0,gPhoneCall[0][pcUntil]);gMissedReady=savedReady;
    Check(!gPhoneCall[1][pcPhase] && QMissedCount(second)==BV_MISSED_CAP && BVPhone_Active(0,number,sizeof number,balance) && balance==85,
          "unavailable optional history cannot prevent timeout or charge the caller");
}
stock QMissedRestart(){
    BVPhone_Command(0,"/phone missed");
    Check(gMissedReady && gPhoneIntent[0][piAction]==pMissedList && gPhoneIntent[0][piAmount]==1 && strfind(qDialogBody[0],"000456")>=0 &&
          QMissedCount(2)==BV_MISSED_CAP && QMissedCount(1)==1,"actual server restart preserves both private journals, including the exact six-digit game number");
}
