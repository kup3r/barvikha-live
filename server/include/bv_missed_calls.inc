// Account-private game call history; never reads device contacts or creates an external call.
#define BV_MISSED_CAP (10)
new bool:gMissedReady;
new gMissedRows[MAX_PLAYERS][BV_MISSED_CAP];

stock BVMissed_Init() {
    gMissedReady=BV_SQL("CREATE TABLE IF NOT EXISTS rp_missed_calls(id INTEGER PRIMARY KEY AUTOINCREMENT,recipient INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,caller INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,number TEXT NOT NULL CHECK(typeof(number)='text' AND length(number) BETWEEN 5 AND 6 AND number NOT GLOB '*[^0-9]*'),at INTEGER NOT NULL,CHECK(recipient<>caller))") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS rp_missed_owner ON rp_missed_calls(recipient,id)") &&
        BV_SQL("CREATE TRIGGER IF NOT EXISTS rp_missed_trim AFTER INSERT ON rp_missed_calls BEGIN DELETE FROM rp_missed_calls WHERE recipient=NEW.recipient AND id NOT IN(SELECT id FROM rp_missed_calls WHERE recipient=NEW.recipient ORDER BY id DESC LIMIT 10); END");
    if(!gMissedReady)print("[Barviha] Optional missed-call history unavailable. Calls continue normally.");
}
stock BVMissed_Expire(playerid,now) {
    new other=gPhoneCall[playerid][pcPeer];
    new receiver=gPhoneCall[playerid][pcPhase]==BV_PHONE_RINGING ? playerid:other;
    new caller=receiver==playerid ? other:playerid;
    if(!gMissedReady || !BVPhone_Linked(playerid) || gPhoneCall[receiver][pcPhase]!=BV_PHONE_RINGING ||
        gPhoneCall[caller][pcPhase]!=BV_PHONE_DIALING || !BVPhone_Number(gPhoneCall[receiver][pcCallerNumber]))return;
    new query[195];format(query,sizeof query,"INSERT INTO rp_missed_calls(recipient,caller,number,at) VALUES(%d,%d,'%s',%d)",
        gPhoneCall[receiver][pcAccount],gPhoneCall[caller][pcAccount],gPhoneCall[receiver][pcCallerNumber],now);
    if(BVPhone_Changed(query))
        SendClientMessage(receiver,COLOR_INFO,"Пропущенный вызов сохранён. Открыть: /phone missed.");
}
stock BVMissed_Reset(playerid) {
    if(gPhoneIntent[playerid][piDialog]>=BV_MISSED_BASE && gPhoneIntent[playerid][piDialog]<BV_MISSED_BASE+BV_PHONE_DIALOG_COUNT)
        gPhoneIntent[playerid][piDialog]=0;
}
stock bool:BVMissed_Active(playerid) {
    new number[7],balance;
    return gMissedReady && BVPhone_Active(playerid,number,sizeof number,balance);
}
stock bool:BVMissed_Read(owner,id,number[],size,&caller) {
    if(!gMissedReady || owner<=0 || id<=0)return false;
    new query[145];format(query,sizeof query,"SELECT caller,number FROM rp_missed_calls WHERE recipient=%d AND id=%d",owner,id);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    new bool:found=BVDB_Rows(r)==1;
    if(found){caller=BVDB_Int(r,"caller");BVDB_String(r,"number",number,size);}
    BVDB_Free(r);return found && caller>0 && caller!=owner && BVPhone_Number(number);
}
stock BVMissed_List(playerid) {
    BVMissed_Reset(playerid);
    if(!BVMissed_Active(playerid)){SendClientMessage(playerid,COLOR_INFO,"Журнал недоступен. Нужны телефон и вставленная SIM.");return;}
    new query[230],body[385],line[40],number[7],date[20],rows;
    format(query,sizeof query,"SELECT id,number,strftime('%%d.%%m %%H:%%M',at,'unixepoch') AS stamp FROM rp_missed_calls WHERE recipient=%d ORDER BY id DESC LIMIT %d",gA[playerid][aID],BV_MISSED_CAP);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r){SendClientMessage(playerid,COLOR_INFO,"Не удалось прочитать журнал вызовов.");return;}
    new count=min(BVDB_Rows(r),BV_MISSED_CAP);
    for(new i=0;i<count;i++){
        BVDB_String(r,"number",number,sizeof number);BVDB_String(r,"stamp",date,sizeof date);
        if(BVPhone_Number(number)){
            gMissedRows[playerid][rows++]=BVDB_Int(r,"id");
            format(line,sizeof line,"%s%s · %s",rows>1 ? "\n":"",number,date);strcat(body,line,sizeof body);
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);
    new dialog=BVPhone_NewDialog(playerid,pMissedList,rows);
    if(rows)ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_LIST,"Пропущенные звонки · UTC",body,"Выбрать","К телефону");
    else ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_MSGBOX,"Пропущенные звонки","Пропущенных звонков пока нет.","К телефону","");
}
stock BVMissed_Select(playerid,rows,row) {
    if(!BVMissed_Active(playerid))return;
    if(rows==0){BVPhone_Info(playerid);return;}
    if(row<0 || row>=rows || row>=BV_MISSED_CAP)return;
    new id=gMissedRows[playerid][row],number[7],caller;
    if(!BVMissed_Read(gA[playerid][aID],id,number,sizeof number,caller)){BVMissed_List(playerid);return;}
    new body[180];format(body,sizeof body,"Перезвонить на игровой номер %s?\nПри ответе спишется %d руб. с вашей SIM. Без ответа бесплатно.",number,BV_CALL_FEE);
    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pMissedConfirm,caller,number,id),DIALOG_STYLE_MSGBOX,"Обратный вызов",body,"Позвонить","Назад");
}
stock BVMissed_Dial(playerid,id,expected,const oldNumber[]) {
    new number[7],caller;
    if(BVMissed_Active(playerid) && BVMissed_Read(gA[playerid][aID],id,number,sizeof number,caller) &&
        caller==expected && !strcmp(number,oldNumber) && BVPhone_Find(number)==caller)BVPhone_RunCall(playerid,number);
    else SendClientMessage(playerid,COLOR_INFO,"Вызов недоступен. Откройте журнал заново.");
}
