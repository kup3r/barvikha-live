// Synthetic-only MySQL account verification; does not use BVAuth_Success,
// gameplay connection state, sessions, SQLite writes, player spawning or fallback.
#include <open.mp>
#include <omp-mysql>
#include <samp_bcrypt>
#include "runtime_probe_fixture.inc"
#include "auth_probe_contract.inc"

#define QA_SLOT (0)
#define QA_SLOT_LIMIT (2)
#define QA_REQUEST_LIMIT (16)
#define QA_PASSWORD_INPUT "synthetic-auth-password.bin"
#define QA_BAD_PASSWORD "wrong_only_for_synthetic_auth_9"
#define QA_LOOKUP (1)
#define QA_VERIFY (2)
#define QA_FINISHED (3)
#define QA_STALE (-1)
#define QA_DENIED (0)
#define QA_ACCEPTED (1)

enum E_AUTH_REQUEST {
    qaSlot,qaEpoch,qaAccount,qaScenario,qaPhase,bool:qaReturned,
    PreparedStatement:qaStatement,qaKey[49],qaPassword[65]
}
new MySQL:gDb;
new gRequest[QA_REQUEST_LIMIT][E_AUTH_REQUEST],gSerial;
new bool:gConnected[QA_SLOT_LIMIT],gEpoch[QA_SLOT_LIMIT],gActive[QA_SLOT_LIMIT];
new gAccepted[QA_SLOT_LIMIT],gAcceptedCount;
new gCorrect[33],gLoginKey[49];
new gChecks,gFailures,bool:gFinished,gStep;
new bool:gSupersededSeen,bool:gReplacementSeen;

forward QA_Next();
forward QA_SQL(slot,epoch,ticket,expectedAccount);
forward QA_Bcrypt(slot,bool:verified,epoch,ticket,account);
forward QA_Timeout(slot,epoch,ticket,account);

stock bool:QA_Check(bool:ok,const label[]) {
    gChecks++;
    if(!ok)gFailures++;
    printf("RELIVE_MYSQL_CHECK %s %s",ok ? "PASS":"FAIL",label);
    return ok;
}
stock QA_Wipe(dest[],size) {for(new i=0;i<size;i++)dest[i]=0;}
stock bool:QA_IsWiped(const dest[],size) {
    for(new i=0;i<size;i++)if(dest[i]!=0)return false;
    return true;
}
stock QA_Finish() {
    if(gFinished)return;
    gFinished=true;QA_Wipe(gCorrect,sizeof gCorrect);
    for(new ticket=1;ticket<=gSerial;ticket++)QA_Wipe(gRequest[ticket][qaPassword],65);
    // No manual closing of a worker-owned prepared handle on cancellation. The
    // disposable process exits after the runner observes this terminal marker.
    printf("RELIVE_MYSQL_RESULT checks=%d failures=%d",gChecks,gFailures);
}
stock QA_Abandon(slot) {
    new ticket=gActive[slot];
    if(ticket>0){
        QA_Wipe(gRequest[ticket][qaPassword],65);
        gRequest[ticket][qaPhase]=QA_FINISHED;
    }
    gActive[slot]=0;
}
stock QA_Connection(slot,bool:connected) {
    QA_Abandon(slot);
    gEpoch[slot]++;gConnected[slot]=connected;gAccepted[slot]=0;
}
stock bool:QA_Identity(slot,epoch,ticket,account) {
    return slot>=0 && slot<QA_SLOT_LIMIT && ticket>0 && ticket<=gSerial && account>0 &&
           gRequest[ticket][qaSlot]==slot && gRequest[ticket][qaEpoch]==epoch &&
           gRequest[ticket][qaAccount]==account;
}
stock bool:QA_Current(slot,epoch,ticket,account,phase) {
    return !gFinished && QA_Identity(slot,epoch,ticket,account) && gConnected[slot] &&
           gEpoch[slot]==epoch && gActive[slot]==ticket && gRequest[ticket][qaPhase]==phase;
}
stock QA_EndAttempt(slot,ticket) {
    QA_Wipe(gRequest[ticket][qaPassword],65);
    gRequest[ticket][qaPhase]=QA_FINISHED;
    if(gActive[slot]==ticket)gActive[slot]=0;
}
stock QA_ConsumeVerify(slot,bool:success,epoch,ticket,account) {
    if(!QA_Current(slot,epoch,ticket,account,QA_VERIFY))return QA_STALE;
    QA_EndAttempt(slot,ticket);
    if(!success)return QA_DENIED;
    gAccepted[slot]=account;gAcceptedCount++;return QA_ACCEPTED;
}
stock bool:QA_LoginKey(const name[],hex[],size) {
    new lower[25],len=strlen(name);
    if(len<1 || len>=sizeof lower)return false;
    for(new i=0;i<len;i++){
        new c=name[i];
        if(c>='A' && c<='Z')c+=32;
        lower[i]=c;
    }
    lower[len]=0;return BV_Hex(lower,hex,size);
}
stock bool:QA_ReadInput() {
    new File:file=fopen(QA_PASSWORD_INPUT,io_read);
    if(!file)return false;
    new n=0,c;
    for(;(c=fgetchar(file,false))!=EOF && n<sizeof gCorrect-1;n++)gCorrect[n]=c;
    fclose(file);fremove(QA_PASSWORD_INPUT);
    return c==EOF && n>=BV_PASSWORD_MIN && n<=BV_PASSWORD_MAX;
}
stock QA_Start(slot,const key[],expectedAccount,const password[],scenario) {
    if(gFinished || !gConnected[slot] || gSerial>=QA_REQUEST_LIMIT-1 || expectedAccount<1)return 0;
    QA_Abandon(slot);
    new ticket=++gSerial,epoch=gEpoch[slot];
    if(!BVAuth_Password(password,gRequest[ticket][qaPassword],65)){
        QA_Wipe(gRequest[ticket][qaPassword],65);return 0;
    }
    gRequest[ticket][qaSlot]=slot;gRequest[ticket][qaEpoch]=epoch;
    gRequest[ticket][qaAccount]=expectedAccount;gRequest[ticket][qaScenario]=scenario;
    gRequest[ticket][qaPhase]=QA_LOOKUP;gActive[slot]=ticket;
    format(gRequest[ticket][qaKey],49,"%s",key);
    new PreparedStatement:statement=mysql_prepare(gDb,"SELECT id,login_key,password_scheme,password_hash FROM accounts WHERE login_key=?");
    gRequest[ticket][qaStatement]=statement;
    if(statement==MYSQL_INVALID_STMT || !mysql_stmt_set_string(statement,1,key) ||
       !mysql_stmt_execute(statement,"QA_SQL","dddd",slot,epoch,ticket,expectedAccount)){
        if(statement!=MYSQL_INVALID_STMT)mysql_stmt_close(statement);
        gRequest[ticket][qaStatement]=MYSQL_INVALID_STMT;QA_EndAttempt(slot,ticket);return 0;
    }
    SetTimerEx("QA_Timeout",15000,false,"dddd",slot,epoch,ticket,expectedAccount);
    return ticket;
}
public QA_Timeout(slot,epoch,ticket,account) {
    if(QA_Current(slot,epoch,ticket,account,QA_LOOKUP) || QA_Current(slot,epoch,ticket,account,QA_VERIFY)){
        QA_EndAttempt(slot,ticket);QA_Check(false,"callback_timeout");QA_Finish();
    }
    return 1;
}
stock QA_ScenarioReady() {if(!gFinished)SetTimer("QA_Next",10,false);}
stock QA_SQLOutcome(scenario,ticket,status) {
    switch(scenario){
        case 2: {
            QA_Check(status==QA_DENIED && !gAccepted[QA_SLOT] && QA_IsWiped(gRequest[ticket][qaPassword],65),"missing_login_denied");QA_ScenarioReady();
        }
        case 3: {
            new bool:discarded=status==QA_STALE && !gConnected[QA_SLOT] && !gAccepted[QA_SLOT];
            QA_Check(discarded && QA_IsWiped(gRequest[ticket][qaPassword],65),"stale_sql_after_disconnect");
            QA_ScenarioReady();
        }
        case 4: {
            QA_Check(status==QA_STALE && !gAccepted[QA_SLOT] && QA_IsWiped(gRequest[ticket][qaPassword],65),
                "stale_sql_after_supersession");
            gSupersededSeen=true;if(gReplacementSeen)QA_ScenarioReady();
        }
        default: {QA_Check(false,"unexpected_lookup_denial");QA_Finish();}
    }
}
public QA_SQL(slot,epoch,ticket,expectedAccount) {
    // Own exactly one worker-held statement per ticket; never close on a cancel,
    // timeout or slot reuse while the driver might still execute it.
    if(!QA_Identity(slot,epoch,ticket,expectedAccount) || gRequest[ticket][qaReturned])return 1;
    gRequest[ticket][qaReturned]=true;
    new scenario=gRequest[ticket][qaScenario];
    if(!QA_Current(slot,epoch,ticket,expectedAccount,QA_LOOKUP)){
        mysql_stmt_close(gRequest[ticket][qaStatement]);gRequest[ticket][qaStatement]=MYSQL_INVALID_STMT;
        if(!gFinished)QA_SQLOutcome(scenario,ticket,QA_STALE);
        return 1;
    }

    new found,key[49],scheme[32],hash[61],rows=mysql_rs_num_rows();
    new bool:valid=rows==1 && mysql_rs_get_int_by(0,"id",found) && found==expectedAccount &&
        mysql_rs_get_string_by(0,"login_key",key,sizeof key) && !strcmp(key,gRequest[ticket][qaKey]) &&
        mysql_rs_get_string_by(0,"password_scheme",scheme,sizeof scheme) && !strcmp(scheme,"bcrypt-cp1251hex-v1") &&
        mysql_rs_get_string_by(0,"password_hash",hash,sizeof hash) && BVAuth_ValidHash(hash);
    mysql_stmt_close(gRequest[ticket][qaStatement]);gRequest[ticket][qaStatement]=MYSQL_INVALID_STMT;
    if(!valid){
        QA_Wipe(hash,sizeof hash);QA_EndAttempt(slot,ticket);
        QA_SQLOutcome(scenario,ticket,rows==0 ? QA_DENIED:QA_STALE);return 1;
    }
    gRequest[ticket][qaPhase]=QA_VERIFY;
    if(scenario==7)QA_Check(!QA_Current(slot,epoch,ticket,expectedAccount+1,QA_VERIFY),"wrong_account_callback_rejected");
    new bool:queued=bcrypt_verify(slot,"QA_Bcrypt",gRequest[ticket][qaPassword],hash,"ddd",epoch,ticket,found)!=0;
    QA_Wipe(hash,sizeof hash);QA_Wipe(gRequest[ticket][qaPassword],65);
    if(!queued){QA_EndAttempt(slot,ticket);QA_Check(false,"bcrypt_queue_failed");QA_Finish();return 1;}
    if(scenario==6){QA_Connection(slot,false);QA_Connection(slot,true);}
    return 1;
}
public QA_Bcrypt(slot,bool:verified,epoch,ticket,account) {
    if(!QA_Identity(slot,epoch,ticket,account) || gFinished)return 1;
    new result=QA_ConsumeVerify(slot,verified,epoch,ticket,account);
    new bool:wiped=QA_IsWiped(gRequest[ticket][qaPassword],65);
    switch(gRequest[ticket][qaScenario]){
        case 1: {
            QA_Check(result==QA_DENIED && !verified && !gAccepted[slot] && wiped,"wrong_password_denied");
            QA_ScenarioReady();
        }
        case 5: {
            QA_Check(result==QA_DENIED && !verified && !gAccepted[slot] && wiped,"newer_attempt_owns_slot");
            gReplacementSeen=true;if(gSupersededSeen)QA_ScenarioReady();
        }
        case 6: {
            QA_Check(result==QA_STALE && verified && gConnected[slot] && !gAccepted[slot] &&
                gEpoch[slot]!=epoch && wiped,"stale_bcrypt_after_slot_reuse");
            QA_ScenarioReady();
        }
        case 7: {
            QA_Check(result==QA_ACCEPTED && verified && gAccepted[slot]==account && gAcceptedCount==1 && wiped,
                "correct_cyrillic_password_verified");
            QA_Check(QA_ConsumeVerify(slot,true,epoch,ticket,account)==QA_STALE && gAcceptedCount==1,
                "duplicate_bcrypt_completion_ignored");
            QA_SQL(slot,epoch,ticket,account);
            QA_Check(gRequest[ticket][qaReturned] && gAcceptedCount==1 && gActive[slot]==0,
                "duplicate_sql_completion_ignored");
            QA_Finish();
        }
        default: {QA_Check(false,"unexpected_bcrypt_callback");QA_Finish();}
    }
    return 1;
}
public QA_Next() {
    new ticket;
    switch(++gStep){
        case 1:ticket=QA_Start(QA_SLOT,gLoginKey,PROBE_ACCOUNT,QA_BAD_PASSWORD,1);
        case 2:ticket=QA_Start(QA_SLOT,PROBE_ABSENT_KEY,PROBE_ACCOUNT,gCorrect,2);
        case 3:{
            ticket=QA_Start(QA_SLOT,gLoginKey,PROBE_ACCOUNT,gCorrect,3);
            QA_Connection(QA_SLOT,false);
        }
        case 4:{
            QA_Connection(QA_SLOT,true);
            new old=QA_Start(QA_SLOT,gLoginKey,PROBE_ACCOUNT,gCorrect,4);
            if(old)ticket=QA_Start(QA_SLOT,gLoginKey,PROBE_ACCOUNT,QA_BAD_PASSWORD,5);
        }
        case 5:ticket=QA_Start(QA_SLOT,gLoginKey,PROBE_ACCOUNT,gCorrect,6);
        case 6:{
            ticket=QA_Start(QA_SLOT,gLoginKey,PROBE_ACCOUNT,gCorrect,7);
            QA_Wipe(gCorrect,sizeof gCorrect);
        }
    }
    if(!ticket){QA_Check(false,"async_probe_request_failed");QA_Finish();}
    return 1;
}
main() {}
public OnGameModeInit() {
    mysql_debug(false);bcrypt_set_thread_limit(2);
    gDb=mysql_connect_config("mysql-runtime-probe.ini");
    new cipher[90];
    if(gDb!=MYSQL_INVALID_HANDLE)mysql_get_tls_cipher(cipher,sizeof cipher,gDb);
    if(!QA_Check(gDb!=MYSQL_INVALID_HANDLE && mysql_is_tls_enabled(gDb) && cipher[0]!=EOS,"verified_tls_connection") ||
       !QA_Check(QA_ReadInput(),"private_fixture_password_loaded") ||
       !QA_Check(QA_LoginKey(PROBE_RAW_LOGIN,gLoginKey,sizeof gLoginKey) && !strcmp(gLoginKey,PROBE_LOGIN_KEY),"login_key_matches_production_contract")){
        QA_Finish();return 1;
    }
    QA_Connection(QA_SLOT,true);
    QA_ScenarioReady();return 1;
}
public OnGameModeExit() {QA_Finish();return 1;}
public OnPlayerConnect(playerid) {Kick(playerid);return 1;}
