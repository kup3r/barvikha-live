// Includes the exact single-file mode. Only player/world/UI natives are fixtures.
// SQLite and bcrypt are the real loaded native implementations.
#include <open.mp>
#define BV_STAGE_TEST
#define BV_ACCOUNT_DATABASE "qa_stage_NONCE.sqlite3"
#define BV_PACK_SECONDS (2)
new qDialogBody[3][720],qDialogTitle[3][65],qDialogStyle[3],qDialogCancel[3][24];
new bool:qConnected[3],qCash[3],qScore[3],qSkin[3],qDialog[3],qReady[3],qPhase,qChecks,qFailures,qSince;
new qManualSaveReply[145];
new Float:qPos[3][3],Float:qAngle[3],Float:qHealth[3],Float:qArmour[3],qInterior[3],qWorld[3];
new PLAYER_STATE:qTestVehicleState[3];
new qLogin[3][25]={"StageQA_NONCE","StageQB_NONCE","StageQC_NONCE"};
new const qPassword[]="Пароль_123!";
stock QConnected(id) {return id>=0 && id<3 && qConnected[id];}
stock QGetName(id,name[],size) {format(name,size,"%s",qLogin[id]);return strlen(name);}
stock QGetIP(id,ip[],size) {format(ip,size,"127.0.0.%d",id+1);return 1;}
stock QMoney(id) {return qCash[id];}
stock QReset(id) {qCash[id]=0;return 1;}
stock QGive(id,amount) {qCash[id]+=amount;return 1;}
stock QScore(id,value) {qScore[id]=value;return 1;}
stock QGetScore(id) {return qScore[id];}
stock QSkin(id,value) {qSkin[id]=value;return 1;}
stock QGetSkin(id) {return qSkin[id];}
stock QPos(id,Float:x,Float:y,Float:z) {qPos[id][0]=x;qPos[id][1]=y;qPos[id][2]=z;return 1;}
stock bool:QGetPos(id,&Float:x,&Float:y,&Float:z) {x=qPos[id][0];y=qPos[id][1];z=qPos[id][2];return true;}
stock QAngle(id,Float:v) {qAngle[id]=v;return 1;}
stock bool:QGetAngle(id,&Float:v) {v=qAngle[id];return true;}
stock QHealth(id,Float:v) {qHealth[id]=v;return 1;}
stock bool:QGetHealth(id,&Float:v) {v=qHealth[id];return true;}
stock QArmour(id,Float:v) {qArmour[id]=v;return 1;}
stock bool:QGetArmour(id,&Float:v) {v=qArmour[id];return true;}
stock QInterior(id,value) {qInterior[id]=value;return 1;}
stock QGetInterior(id) {return qInterior[id];}
stock QWorld(id,value) {qWorld[id]=value;return 1;}
stock QGetWorld(id) {return qWorld[id];}
stock PLAYER_STATE:QState(id) {
    return qTestVehicleState[id] == PLAYER_STATE_NONE ? PLAYER_STATE_ONFOOT:qTestVehicleState[id];
}
stock QCamera(id) {
    #pragma unused id
    return 1;
}
stock QPing(id) {
    #pragma unused id
    return 25;
}
stock bool:QRange(id,Float:range,Float:x,Float:y,Float:z) {
    new Float:dx=qPos[id][0]-x,Float:dy=qPos[id][1]-y,Float:dz=qPos[id][2]-z;
    return dx*dx+dy*dy+dz*dz<=range*range;
}
stock QMessage(id,color,const text[]) {
    #pragma unused color
    if(id==0)format(qManualSaveReply,sizeof qManualSaveReply,"%s",text);
    if(strfind(text,qPassword)>=0){qFailures++;print("STAGE_TEST_FAIL secret in message");}
    return 1;
}
stock QDialog(id,dialog,style,const title[],const body[],const button1[],const button2[]) {
    #pragma unused button1
    qDialog[id]=dialog;qDialogStyle[id]=style;
    format(qDialogTitle[id],65,"%s",title);format(qDialogCancel[id],24,"%s",button2);
    format(qDialogBody[id],sizeof qDialogBody[],"%s",body);
    if(strfind(body,qPassword)>=0){qFailures++;print("STAGE_TEST_FAIL secret in dialog");}
    return 1;
}
stock QKick(id) {qConnected[id]=false;return 1;}
#define IsPlayerConnected QConnected
#define GetPlayerName QGetName
#define GetPlayerIp QGetIP
#define GetPlayerMoney QMoney
#define ResetPlayerMoney QReset
#define GivePlayerMoney QGive
#define SetPlayerScore QScore
#define GetPlayerScore QGetScore
#define SetPlayerSkin QSkin
#define GetPlayerSkin QGetSkin
#define SetPlayerPos QPos
#define GetPlayerPos QGetPos
#define SetPlayerFacingAngle QAngle
#define GetPlayerFacingAngle QGetAngle
#define SetPlayerHealth QHealth
#define GetPlayerHealth QGetHealth
#define SetPlayerArmour QArmour
#define GetPlayerArmour QGetArmour
#define SetPlayerInterior QInterior
#define GetPlayerInterior QGetInterior
#define SetPlayerVirtualWorld QWorld
#define GetPlayerVirtualWorld QGetWorld
#define GetPlayerState QState
#define SetCameraBehindPlayer QCamera
#define GetPlayerPing QPing
#define IsPlayerInRangeOfPoint QRange
#define SendClientMessage QMessage
#define ShowPlayerDialog QDialog
#define Kick QKick
#include "barviha.pwn"
#pragma unused gPulseTimer,gVehicle

stock Check(bool:value,const label[]) {
    qChecks++;if(!value){qFailures++;printf("STAGE_TEST_FAIL %s",label);}
}
stock Scalar(const query[]) {new value=-999;if(!BV_Int(query,value))return -999;return value;}
stock QManualSave() {
    new dbX=Scalar("SELECT CAST(x*10 AS INTEGER) AS value FROM accounts"),baseCash=qCash[0],
        ledger=Scalar("SELECT count(*) AS value FROM wallet_ledger"),query[200],
        oldAutosave=gLastSave[0],Float:priorX=gA[0][aX];
    Check(BVStage_Command(0,"/save") && strfind(qManualSaveReply,"Нет свежих данных")==0 && !gManualSaveLast[0],
        "manual save does not pretend a login timestamp is a fresh character packet");
    BVAuth_RecordPacket(0);gLastPacket[0]=gettime()-4;
    BVStage_Command(0,"/save");
    Check(strfind(qManualSaveReply,"Нет свежих данных")==0 && !gManualSaveLast[0],"manual save rejects stale packets");
    BVAuth_RecordPacket(0);gLastPacket[0]=gettime()+1;
    BVStage_Command(0,"/save");
    Check(strfind(qManualSaveReply,"Нет свежих данных")==0,"manual save rejects packet timestamps in the future");

    BVAuth_RecordPacket(0);gStaffFrozen[0]=true;BVStage_Command(0,"/save");gStaffFrozen[0]=false;
    Check(strfind(qManualSaveReply,"Сохранение доступно")==0 && !gManualSaveLast[0],"manual save refuses frozen character");
    gSpawned[0]=false;BVStage_Command(0,"/save");gSpawned[0]=true;
    Check(strfind(qManualSaveReply,"Сохранение доступно")==0 && !gManualSaveLast[0],"manual save refuses unspawned character");
    BVAuth_RecordPacket(0);qTestVehicleState[0]=PLAYER_STATE_SPECTATING;BVStage_Command(0,"/save");qTestVehicleState[0]=PLAYER_STATE_NONE;
    Check(strfind(qManualSaveReply,"Текущее состояние")==0 && !gManualSaveLast[0],"manual save refuses native spectator state even if spawned flag is stale");
    qHealth[0]=0.0;BVStage_Command(0,"/save");qHealth[0]=80.0;
    Check(strfind(qManualSaveReply,"Текущее состояние")==0 && !gManualSaveLast[0],"manual save rejects live native zero HP even when cached HP is positive");

    qPos[0][0]=1500000.0;BVStage_Command(0,"/save");qPos[0][0]=9.5;
    Check(strfind(qManualSaveReply,"Текущее состояние")==0 && gA[0][aX]==priorX && !gManualSaveLast[0],
        "manual save rejects unsafe position without replacing cached position");
    qAngle[0]=2000.0;BVStage_Command(0,"/save");qAngle[0]=67.0;
    Check(strfind(qManualSaveReply,"Текущее состояние")==0 && Scalar("SELECT CAST(x*10 AS INTEGER) AS value FROM accounts")==dbX,
        "unsafe facing angle rejects the whole snapshot without writing position");

    new session=gA[0][aSession];gA[0][aSession]++;BVStage_Command(0,"/save");gA[0][aSession]=session;
    Check(strfind(qManualSaveReply,"Нет свежих данных")==0 && !gManualSaveLast[0],"old sync sample cannot be used for a different account session");
    format(query,sizeof query,"UPDATE sessions SET ended_at=1 WHERE id=%d",session);BV_SQL(query);
    BVStage_Command(0,"/save");
    format(query,sizeof query,"UPDATE sessions SET ended_at=NULL WHERE id=%d",session);BV_SQL(query);
    Check(strfind(qManualSaveReply,"Не удалось сохранить")==0 && gA[0][aX]==priorX && gLastSave[0]==oldAutosave &&
        Scalar("SELECT CAST(x*10 AS INTEGER) AS value FROM accounts")==dbX,"closed session updates no row, rolls back cached state and never claims success");

    gManualSaveLast[0]=0;BVAuth_RecordPacket(0);
    BV_SQL("CREATE TEMP TRIGGER qa_manual_save_fail BEFORE UPDATE ON accounts BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BVStage_Command(0,"/save");BV_SQL("DROP TRIGGER qa_manual_save_fail");
    Check(strfind(qManualSaveReply,"Не удалось сохранить")==0 && gA[0][aX]==priorX && gLastSave[0]==oldAutosave &&
        Scalar("SELECT CAST(x*10 AS INTEGER) AS value FROM accounts")==dbX,"write failure preserves old database and last captured values");

    gManualSaveLast[0]=0;BVAuth_RecordPacket(0);
    BVStage_Command(0,"/save");
    Check(strfind(qManualSaveReply,"Состояние персонажа сохранено")==0 && gManualSaveLast[0]>0 &&
        Scalar("SELECT CAST(x*10 AS INTEGER) AS value FROM accounts")==95 && gA[0][aX]==9.5 &&
        qCash[0]==baseCash && Scalar("SELECT count(*) AS value FROM wallet_ledger")==ledger,
        "successful /save persists validated position, reports success and doesn't affect the wallet ledger");
    qPos[0][0]=76.0;BVStage_Command(0,"/save");qPos[0][0]=9.5;
    Check(strfind(qManualSaveReply,"Ручное сохранение доступно")==0 && gA[0][aX]==9.5 &&
        Scalar("SELECT CAST(x*10 AS INTEGER) AS value FROM accounts")==95,
        "manual cooldown prevents another immediate capture or write");
}

public BV_OnAccountReady(playerid) {
    qReady[playerid]++;gEntered[playerid]=true;gSpawned[playerid]=true;gSpawnAllowed[playerid]=false;
    BVAuth_Apply(playerid);return 1;
}
main() {}
public OnGameModeInit() {
    if(!BV_StoreOpen()){print("STAGE_TEST_FATAL store open");return 1;}
    bcrypt_set_thread_limit(2);
    qConnected[0]=true;qConnected[1]=true;
    #if defined BV_TEST_RESTART
        qPhase=100;BVAuth_Begin(0);BVAuth_Dialog(0,BV_D_LOGIN,1,qPassword);
    #endif
    qSince=gettime();SetTimer("QStep",100,true);return 1;
}
forward QStep();
public QStep() {
    if(gettime()-qSince>40){print("STAGE_TEST_FATAL timeout");return 1;}
    if(qPhase==100 && gAuth[0]==AUTH_OK) {
        Check(qCash[0]==BV_START_CASH+BV_PACK_PAY,"real process restart preserves money");
        Check(gA[0][aBank]==500 && gA[0][aLevel]==3 && gA[0][aXP]==42,"real restart preserves bank and progression");
        Check(floatabs(qPos[0][0]-9.5)<0.01 && qHealth[0]==80.0 && qSkin[0]==7,"real restart restores character snapshot");
        Check(!strcmp(gNameRussian[0],"Тестовый_Игрок") && !gNameEnabled[0],"real restart restores display-name mode");
        Check(BVStage_Qty(gA[0][aID],BV_ITEM_BREAD)==1,"real restart preserves consumed inventory");
        Check(!BVStage_Pay(0,1),"paid order cannot be claimed after real restart");
        Check(Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='packing_pay'")==1,"one payment survives restart");
        new run=BVStage_ActiveRun(gA[0][aID]);
        Check(run>1 && Scalar("SELECT seconds AS value FROM job_runs WHERE active_key=1")==1,"unfinished order preserves committed work after process restart");
        Check(BVStage_Qty(gA[0][aID],BV_ITEM_MATERIAL)==1 && !BVStage_Pay(0,run),"unfinished order keeps material and cannot pay early after restart");
        Check(BVStage_Cancel(0,run),"restored order can be cancelled normally");
        printf("STAGE_RESTART_RESULT_NONCE checks=%d failures=%d",qChecks,qFailures);qPhase=99;return 1;
    }
    if(qPhase==0) {
        Check(Scalar("SELECT count(*) AS value FROM accounts")==0,"clean private database");
        BVAuth_Begin(0);Check(gAuth[0]==AUTH_REGISTER && !gEntered[0] && qReady[0]==0,"guest cannot spawn before registration");
        BVAuth_Dialog(0,BV_D_REGISTER,1,"short");Check(gAuth[0]==AUTH_REGISTER,"short password rejected");
        BVAuth_Dialog(0,BV_D_REGISTER,1,qPassword);Check(gAuth[0]==AUTH_CONFIRM,"confirmation required");
        BVAuth_Dialog(0,BV_D_CONFIRM,1,"Mismatch123");Check(gAuth[0]==AUTH_REGISTER && gPendingHex[0][0]==0,"mismatch wipes pending secret");
        BVAuth_Dialog(0,BV_D_REGISTER,1,qPassword);BVAuth_Dialog(0,BV_D_CONFIRM,1,qPassword);
        Check(gAuth[0]==AUTH_HASHING && !gEntered[0] && gPendingHex[0][0]==0,"hash async with no premature entry");
        BVAuth_Dialog(0,BV_D_CONFIRM,1,qPassword);qPhase=1;return 1;
    }
    if(qPhase==1 && gAuth[0]==AUTH_OK) {
        Check(qReady[0]==1 && gA[0][aID]>0,"real bcrypt registration completed once");
        Check(Scalar("SELECT count(*) AS value FROM accounts")==1,"duplicate form did not create duplicate account");
        Check(qCash[0]==BV_START_CASH && qScore[0]==BV_START_LEVEL && qSkin[0]==BV_START_SKIN,"starter progress applied");
        BVAuth_Hashed(0,gAuthEpoch[0]);Check(Scalar("SELECT count(*) AS value FROM accounts")==1 && qReady[0]==1,"duplicate hash callback ignored");
        Check(BVStage_CountItems(gA[0][aID])==0,"new character backpack starts empty");
        // Explicit QA-only food grant to exercise use/rollback without starter items.
        new seedQuery[180];format(seedQuery,sizeof seedQuery,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,1,2)",gA[0][aID]);
        Check(BV_SQL(seedQuery),"test fixture creates owned food for item-operation checks");
        Check(!BVStage_UseBread(0) && BVStage_Qty(gA[0][aID],BV_ITEM_BREAD)==2,"full health cannot destroy food");
        qHealth[0]=90.0;BVStage_Inventory(0);new invDialog=gStageDialog[0];BVStage_Dialog(0,invDialog,1,0,"");new useDialog=gStageDialog[0];
        BVStage_Dialog(0,useDialog,1,0,"");BVStage_Dialog(0,useDialog,1,0,"");
        Check(qHealth[0]==100.0 && BVStage_Qty(gA[0][aID],BV_ITEM_BREAD)==1,"UI use confirmation is single-use");
        Check(BVName_Set(0,"Тестовый_Игрок",false),"name setting saved by account");
        BV_SQL("CREATE TEMP TRIGGER qa_fail_name BEFORE UPDATE OF rus_hex ON accounts BEGIN SELECT RAISE(ABORT,'fixture'); END");
        Check(!BVName_Set(0,"Другой_Игрок",true) && !strcmp(gNameRussian[0],"Тестовый_Игрок") && !gNameEnabled[0],"name write failure rolls UI state back");
        BV_SQL("DROP TRIGGER qa_fail_name");
        BVStage_Inventory(0);new stale=gStageDialog[0];BVStage_Wallet(0);BVStage_Dialog(0,stale,1,0,"");
        Check(gStageAction[0]==0 && BVStage_Qty(gA[0][aID],BV_ITEM_BREAD)==1,"stale inventory dialog cannot mutate current wallet UI");
        BVStage_Inventory(0);BVStage_Dialog(0,gStageDialog[0],1,999,"");
        Check(BVStage_Qty(gA[0][aID],BV_ITEM_BREAD)==1,"forged inventory index cannot consume an item");
        Check(!BVWallet_InTxCredit(gA[0][aID],-1,"qa:negative","starter"),"negative grant rejected before mutation");
        Check(!BVWallet_InTxCredit(gA[0][aID],2147483647,"qa:overflow","starter"),"oversized/out-of-transaction grant rejected");
        for(new item=100;item<100+BV_INVENTORY_SLOTS-1;item++) {
            new query[160];format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1)",gA[0][aID],item);BV_SQL(query);
        }
        Check(!BVStage_Start(0) && BVStage_ActiveRun(gA[0][aID])==0,"full inventory refuses job without lost reward");
        BV_SQL("DELETE FROM inventory WHERE item_id>=100");
        Check(BVStage_Start(0),"work order created with bound inventory item");
        Check(!BVStage_Start(0),"one active order per account");
        new run=BVStage_ActiveRun(gA[0][aID]);Check(!BVStage_Pay(0,run),"early payout denied");
        qPhase=2;return 1;
    }
    if(qPhase==2) {
        gLastPacket[0]=gettime();BV_Pulse();
        if(Scalar("SELECT count(*) AS value FROM job_runs WHERE status=2")==0)return 1;
        new run=BVStage_ActiveRun(gA[0][aID]);
        Check(BVStage_Qty(gA[0][aID],BV_ITEM_MATERIAL)==0 && BVStage_Qty(gA[0][aID],BV_ITEM_PARCEL)==1,"material atomically becomes bound parcel");
        Check(BV_SQL("CREATE TEMP TRIGGER qa_fail_pay BEFORE INSERT ON wallet_ledger WHEN NEW.cause='packing_pay' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"fault injector installed");
        Check(!BVStage_Pay(0,run),"failed financial write rolls transaction back");
        Check(BVStage_ActiveRun(gA[0][aID])==run && BVStage_Qty(gA[0][aID],BV_ITEM_PARCEL)==1 && qCash[0]==BV_START_CASH,"failure preserves order item and cash");
        BV_SQL("DROP TRIGGER qa_fail_pay");
        Check(BVStage_Pay(0,run),"actual payout committed");
        Check(!BVStage_Pay(0,run),"same completion cannot pay twice");
        Check(qCash[0]==BV_START_CASH+BV_PACK_PAY && gA[0][aXP]==BV_PACK_XP,"cash and XP issued once");
        Check(Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='packing_pay'")==1,"one ledger entry for one order");
        Check(Scalar("SELECT sum(amount) AS value FROM wallet_ledger")==qCash[0],"ledger reconciles with wallet");
        Check(BVStage_Command(0,"/report") && gStageAction[0]==BV_STAGE_REPORT_COMPOSE,"empty report queue opens an account-bound composer");
        new oldComposer=gStageDialog[0];BVStage_Dialog(0,oldComposer,0,0,"");
        Check(Scalar("SELECT count(*) AS value FROM reports")==0,"closing report does not submit");
        BVStage_Command(0,"/report");new reportComposer=gStageDialog[0];
        BVStage_Dialog(0,oldComposer,1,0,"Устаревшая форма обращения");
        Check(gStageDialog[0]==reportComposer && Scalar("SELECT count(*) AS value FROM reports")==0,
              "superseded composer cannot submit a report");
        BVStage_Dialog(0,reportComposer,1,0,"Проверка сохранения обращения");
        Check(Scalar("SELECT count(*) AS value FROM reports")==1,"player report persisted through the authenticated composer");
        BVStage_Dialog(0,reportComposer,1,0,"Повтор подтверждения обращения");
        Check(BVStage_Command(0,"/report") && gStageAction[0]==BV_STAGE_REPORT_DETAIL &&
              strfind(qDialogBody[0],"Проверка сохранения обращения")>=0 && Scalar("SELECT count(*) AS value FROM reports")==1,
              "repeat report shows the existing own ticket instead of opening a redundant form");
        gReportLast[0]=0;Check(!BVStage_Report(0,"Дубликат обращения"),"the transaction blocks another open report even without a cooldown");
        qPos[0][0]=9.5;qPos[0][1]=33.5;qPos[0][2]=8.5;qAngle[0]=67.0;qHealth[0]=80.0;qArmour[0]=20.0;qSkin[0]=7;
        QManualSave();
        BV_SQL("UPDATE accounts SET bank=500,level=3,xp=42");BVStage_RefreshWallet(0);
        // Callback has already lost access to real player getters at disconnect.
        qPos[0][0]=0.0;qPos[0][1]=0.0;qPos[0][2]=0.0;qHealth[0]=0.0;qCash[0]=0;qConnected[0]=false;
        BVAuth_Disconnect(0);BVName_Disconnect(0);
        Check(Scalar("SELECT CAST(x*10 AS INTEGER) AS value FROM accounts")==95,"disconnect uses last live snapshot, never zero getters");
        qConnected[0]=true;BVAuth_Begin(0);Check(gAuth[0]==AUTH_LOGIN && !gEntered[0],"existing account asks login");
        BVAuth_Dialog(0,BV_D_LOGIN,1,"Неверный_123");qPhase=3;return 1;
    }
    if(qPhase==3 && gAuth[0]==AUTH_LOGIN) {
        Check(!gEntered[0] && qReady[0]==1,"wrong password cannot spawn");
        gAuthLastAttempt[0]=0;BVAuth_Dialog(0,BV_D_LOGIN,1,qPassword);qPhase=4;return 1;
    }
    if(qPhase==4 && gAuth[0]==AUTH_OK) {
        Check(qReady[0]==2,"correct password re-enters");
        Check(!gManualSaveLast[0] && !gManualSavePacketSession[0],"new login starts with its own manual cooldown and must receive a fresh sample");
        Check(qCash[0]==BV_START_CASH+BV_PACK_PAY && gA[0][aBank]==500 && gA[0][aLevel]==3 && gA[0][aXP]==42,"wallet bank level XP restored, no new starter money");
        Check(floatabs(qPos[0][0]-9.5)<0.01 && floatabs(qPos[0][1]-33.5)<0.01 && qSkin[0]==7 && qHealth[0]==80.0 && qArmour[0]==20.0,"position skin health armour restored");
        Check(!strcmp(gNameRussian[0],"Тестовый_Игрок") && !gNameEnabled[0],"display name preferences restored by account");
        Check(BVStage_Qty(gA[0][aID],BV_ITEM_BREAD)==1,"inventory not reissued on login");
        format(qLogin[1],25,"%s",qLogin[0]);BVAuth_Begin(1);BVAuth_Dialog(1,BV_D_LOGIN,1,qPassword);qPhase=5;return 1;
    }
    if(qPhase==5 && gAuth[1]==AUTH_CLOSING) {
        Check(!gEntered[1] && qReady[1]==0 && gAuth[0]==AUTH_OK,"simultaneous session cannot replace active owner");
        new oldEpoch=gAuthEpoch[1];qConnected[1]=false;BVAuth_Disconnect(1);qConnected[1]=true;
        format(qLogin[1],25,"StageQB_NONCE");BVAuth_Begin(1);
        BVAuth_Verified(1,true,oldEpoch);
        Check(gAuth[1]==AUTH_REGISTER && !gEntered[1] && qReady[1]==0,"late callback cannot authenticate a reused player ID");
        Check(BVStage_Start(0),"next order starts normally");new run=BVStage_ActiveRun(gA[0][aID]);
        Check(BVStage_Cancel(0,run) && BVStage_Qty(gA[0][aID],BV_ITEM_MATERIAL)==0 && qCash[0]==BV_START_CASH+BV_PACK_PAY,"cancel removes bound item without pay");
        BVAuth_Capture(0);BVAuth_Save(0);BVAuth_Disconnect(0);BVDB_Close(gDatabase);gDatabase=DB:0;
        Check(BV_StoreOpen(),"close and reopen actual SQLite store");qConnected[0]=true;BVAuth_Begin(0);BVAuth_Dialog(0,BV_D_LOGIN,1,qPassword);qPhase=6;return 1;
    }
    if(qPhase==6 && gAuth[0]==AUTH_OK) {
        Check(qCash[0]==BV_START_CASH+BV_PACK_PAY && BVStage_Qty(gA[0][aID],BV_ITEM_BREAD)==1,"store reopen preserves wallet and inventory");
        Check(Scalar("SELECT count(*) AS value FROM accounts")==1 && Scalar("SELECT count(*) AS value FROM reports")==1,"no accidental duplicate account/report");
        Check(BVStage_Start(0),"unfinished order prepared for real process restart");
        gLastPacket[0]=gettime();BVStage_TickJob(0);
        Check(Scalar("SELECT seconds AS value FROM job_runs WHERE active_key=1")==1,"one second of unfinished work committed");
        printf("STAGE_TEST_RESULT_NONCE checks=%d failures=%d",qChecks,qFailures);qPhase=99;
    }
    return 1;
}
