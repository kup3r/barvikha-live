// Server-owned ReLive phone/SIM. No external phone, SMS or voice service.
#define BV_PHONE_PRICE (500)
#define BV_SIM_PRICE (100)
#define BV_SMS_FEE (5)
#define BV_CALL_FEE (10)
#define BV_PHONE_MAX_BALANCE (1000000)
#define BV_PHONE_MAX_TOPUP (10000)
#define BV_PHONE_TEXT_SIZE (81)
#define BV_PHONE_DIALOG_BASE (6000)
#define BV_PHONE_DIALOG_COUNT (200)
#define BV_PHONE_RING_SECONDS (30)
#define BV_PHONE_INBOX_LIMIT (20)
#define BV_PHONE_INBOX_PAGE (5)
#define BV_MISSED_BASE (15000)
#define BV_PHONE_INBOX_NEWER (-1)
#define BV_PHONE_INBOX_OLDER (-2)

enum BV_PHONE_ACTION {pClosed,pMenu,pShop,pChooseNumber,pBuyPhone,pBuySim,pTopupInput,pTopupConfirm,pSmsNumber,pSmsBody,pDialNumber,pInboxList,pInboxRead,pInboxReply,pMissedList,pMissedConfirm}
enum BV_PHONE_INTENT {piDialog,BV_PHONE_ACTION:piAction,piAccount,piSession,piEpoch,piUntil,piAmount,piNumber[7],piMessage,piMarker,piShopRevision}
new gPhoneIntent[MAX_PLAYERS][BV_PHONE_INTENT],gPhoneSerial[MAX_PLAYERS];
new gPhoneInboxAnchor[MAX_PLAYERS],gPhoneInboxRows[MAX_PLAYERS][BV_PHONE_INBOX_PAGE+2];

#define BV_PHONE_DIALING (1)
#define BV_PHONE_RINGING (2)
#define BV_PHONE_CONNECTED (3)
enum BV_PHONE_CALL {pcPhase,pcPeer,pcAccount,pcSession,pcEpoch,pcUntil,pcCallerNumber[7]}
new gPhoneCall[MAX_PLAYERS][BV_PHONE_CALL],gPhoneNextRing[MAX_PLAYERS],gPhoneNextText[MAX_PLAYERS];
new bool:gPhoneDnd[MAX_PLAYERS];

public bool:BVPhone_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS phone_sims(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),number TEXT NOT NULL UNIQUE CHECK(typeof(number)='text' AND length(number) BETWEEN 5 AND 6 AND number NOT GLOB '*[^0-9]*'),balance INTEGER NOT NULL DEFAULT 0 CHECK(balance BETWEEN 0 AND 1000000),inserted INTEGER NOT NULL DEFAULT 0 CHECK(inserted IN(0,1)),created_at INTEGER NOT NULL)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS phone_cash_ops(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind IN(1,2,3)),amount INTEGER NOT NULL CHECK(amount BETWEEN 1 AND 10000),at INTEGER NOT NULL)") &&
        BV_SQL("CREATE TABLE IF NOT EXISTS phone_sms(id INTEGER PRIMARY KEY AUTOINCREMENT,sender INTEGER NOT NULL REFERENCES phone_sims(account_id),recipient INTEGER NOT NULL REFERENCES phone_sims(account_id),body_hex TEXT NOT NULL CHECK(length(body_hex) BETWEEN 2 AND 160),created_at INTEGER NOT NULL,CHECK(sender<>recipient))") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS phone_sms_inbox ON phone_sms(recipient,id)");
}
stock bool:BVPhone_Player(playerid) {
    return playerid>=0 && playerid<MAX_PLAYERS && IsPlayerConnected(playerid) && BVAuth_Logged(playerid) &&
        gEntered[playerid] && gSpawned[playerid] && gA[playerid][aHealth]>0.0 && gA[playerid][aSession]>0;
}
stock bool:BVPhone_Number(const number[]) {
    new n=strlen(number);
    if(n<5 || n>6)return false;
    for(new i=0;i<n;i++)if(number[i]<'0' || number[i]>'9')return false;
    return true;
}
stock bool:BVPhone_Text(const input[],body[],size) {
    if(!BV4_Clean(input,body,size))return false;
    for(new i=0;body[i];i++)if(body[i]==127 || body[i]==152)return false;
    return true;
}
stock bool:BVPhone_Changed(const query[]) {
    new edits;
    return BV_SQL(query) && BV_Int("SELECT changes() AS value",edits) && edits==1;
}
stock bool:BVPhone_Sim(account,number[],size,&balance,&inserted) {
    new query[260];
    format(query,sizeof query,"SELECT s.number,s.balance,s.inserted FROM phone_sims s JOIN inventory i ON i.account_id=s.account_id AND i.item_id=%d AND i.qty=1 WHERE s.account_id=%d",BV_ITEM_SIM,account);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    new bool:found=BVDB_Rows(r)==1;
    if(found){BVDB_String(r,"number",number,size);balance=BVDB_Int(r,"balance");inserted=BVDB_Int(r,"inserted");}
    BVDB_Free(r);
    return found && BVPhone_Number(number);
}
stock bool:BVPhone_Active(playerid,number[],size,&balance) {
    if(!BVPhone_Player(playerid))return false;
    new inserted,account=gA[playerid][aID];
    return BVStage_Qty(account,BV_ITEM_PHONE)==1 && BVPhone_Sim(account,number,size,balance,inserted) && inserted==1;
}
stock BVPhone_Find(const number[]) {
    if(!BVPhone_Number(number))return 0;
    new query[260],account;
    format(query,sizeof query,"SELECT s.account_id AS value FROM phone_sims s JOIN inventory i ON i.account_id=s.account_id AND i.item_id=%d AND i.qty=1 WHERE s.number='%s'",BV_ITEM_SIM,number);
    return BV_Int(query,account) ? account:0;
}

// This is only called within the owning transaction, with fixed server-generated kinds.
stock bool:BVPhone_CashDebit(account,kind,amount,&cash,&operation) {
    if(!gInTransaction || kind<1 || kind>3 || amount<1 || amount>BV_PHONE_MAX_TOPUP)return false;
    new query[300],now=gettime();
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",amount,account,amount);
    if(!BVPhone_Changed(query))return false;
    format(query,sizeof query,"INSERT INTO phone_cash_ops(account_id,kind,amount,at) VALUES(%d,%d,%d,%d)",account,kind,amount,now);
    if(!BVPhone_Changed(query) || !BV_Int("SELECT last_insert_rowid() AS value",operation) || operation<1)return false;
    format(query,sizeof query,"INSERT INTO wallet_ledger(account_id,operation_key,amount,cause,at) VALUES(%d,'phone:%d',%d,'%s',%d)",
        account,operation,-amount,kind==3 ? "phone_topup":"phone_shop",now);
    if(!BVPhone_Changed(query))return false;
    format(query,sizeof query,"SELECT cash AS value FROM accounts WHERE id=%d",account);
    return BV_Int(query,cash);
}
stock BVPhone_Wallet(playerid,cash) {
    gA[playerid][aCash]=cash;ResetPlayerMoney(playerid);GivePlayerMoney(playerid,cash);
}
stock bool:BVPhone_Store(playerid,markerID,data[BV_MARKER_ROW],&revision) {
    new category,price,bread,buyer;
    return markerID>BV_MARKER_OFFSET && BVBusiness_Listing(markerID,data,category,price,bread,revision,buyer) &&
        category==BV_BUSINESS_247 && BVBusiness_At(playerid,data);
}
stock BVPhone_NearestStore(playerid,&revision) {
    new Float:x,Float:y,Float:z;
    if(!BVPhone_Player(playerid) || !GetPlayerPos(playerid,x,y,z))return 0;
    new markerID,best,actual,data[BV_MARKER_ROW],Float:closest;
    for(new i=0;i<gMarkerPublishedCount;i++){
        if(gMarkerPublished[i][mkKind]!=2 || !BVBusiness_At(playerid,gMarkerPublished[i]))continue;
        markerID=gMarkerPublished[i][mkID];
        if(!BVPhone_Store(playerid,markerID,data,actual))continue;
        new Float:dx=x-data[mkX],Float:dy=y-data[mkY],Float:dz=z-data[mkZ];
        new Float:distance=dx*dx+dy*dy+dz*dz;
        if(!best || distance<closest || (distance==closest && markerID<best)){
            best=markerID;closest=distance;revision=actual;
        }
    }
    return best;
}
stock bool:BVPhone_Purchase(playerid,item,markerID,revision,const number[]="") {
    if(!BVPhone_Player(playerid) || (item!=BV_ITEM_PHONE && item!=BV_ITEM_SIM) ||
            (item==BV_ITEM_SIM && !BVPhone_Number(number)) || revision<1 || !BV_Begin())return false;
    new data[BV_MARKER_ROW],actual;
    if(!BVPhone_Store(playerid,markerID,data,actual) || actual!=revision){BV_Rollback();return false;}
    new account=gA[playerid][aID],count=BVStage_CountItems(account),cash,operation,query[280];
    new price=item==BV_ITEM_PHONE ? BV_PHONE_PRICE:BV_SIM_PRICE;
    if(count<0 || count>=BV_INVENTORY_SLOTS || BVStage_Qty(account,item)!=0){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1)",account,item);
    if(!BVPhone_Changed(query)){BV_Rollback();return false;}
    if(item==BV_ITEM_SIM){
        format(query,sizeof query,"INSERT INTO phone_sims(account_id,number,created_at) VALUES(%d,'%s',%d)",account,number,gettime());
        if(!BVPhone_Changed(query)){BV_Rollback();return false;}
    }
    if(!BVPhone_CashDebit(account,item==BV_ITEM_PHONE ? 1:2,price,cash,operation) ||
       !BVBusiness_FinanceCredit(markerID,account,price,item==BV_ITEM_PHONE ? 4:5,operation) ||
       !BV_Audit(account,item==BV_ITEM_PHONE ? "phone_device_bought":"phone_sim_bought") || !BV_Commit()){BV_Rollback();return false;}
    BVPhone_Wallet(playerid,cash);BV2_InventorySnapshot(playerid,false);return true;
}
stock bool:BVPhone_BalanceDebit(account,amount) {
    if(!gInTransaction || amount<1 || amount>BV_PHONE_MAX_BALANCE)return false;
    new query[210];
    format(query,sizeof query,"UPDATE phone_sims SET balance=balance-%d WHERE account_id=%d AND inserted=1 AND balance>=%d",amount,account,amount);
    return BVPhone_Changed(query);
}
stock bool:BVPhone_Topup(playerid,amount) {
    new number[7],balance;
    if(amount<1 || amount>BV_PHONE_MAX_TOPUP || !BVPhone_Active(playerid,number,sizeof number,balance) ||
        balance>BV_PHONE_MAX_BALANCE-amount || !BV_Begin())return false;
    new account=gA[playerid][aID],cash,operation,query[220];
    format(query,sizeof query,"UPDATE phone_sims SET balance=balance+%d WHERE account_id=%d AND inserted=1 AND balance<=%d",amount,account,BV_PHONE_MAX_BALANCE-amount);
    if(!BVPhone_Changed(query) || !BVPhone_CashDebit(account,3,amount,cash,operation) ||
       !BV_Audit(account,"phone_balance_topup") || !BV_Commit()){BV_Rollback();return false;}
    BVPhone_Wallet(playerid,cash);return true;
}

stock bool:BVPhone_Linked(playerid) {
    if(!BVPhone_Player(playerid) || !gPhoneCall[playerid][pcPhase] ||
        gPhoneCall[playerid][pcAccount]!=gA[playerid][aID] ||
        gPhoneCall[playerid][pcSession]!=gA[playerid][aSession] ||
        gPhoneCall[playerid][pcEpoch]!=gAuthEpoch[playerid])return false;
    new peer=gPhoneCall[playerid][pcPeer];
    return BVPhone_Player(peer) && gPhoneCall[peer][pcPhase] && gPhoneCall[peer][pcPeer]==playerid &&
           gPhoneCall[peer][pcAccount]==gA[peer][aID] && gPhoneCall[peer][pcSession]==gA[peer][aSession] &&
           gPhoneCall[peer][pcEpoch]==gAuthEpoch[peer];
}
stock BVPhone_End(playerid,bool:notify) {
    if(!gPhoneCall[playerid][pcPhase])return 0;
    new peer=gPhoneCall[playerid][pcPeer];gPhoneCall[playerid][pcPhase]=0;
    if(peer>=0 && peer<MAX_PLAYERS && gPhoneCall[peer][pcPhase] && gPhoneCall[peer][pcPeer]==playerid){
        new bool:same=BVPhone_Player(peer) && gPhoneCall[peer][pcAccount]==gA[peer][aID] &&
            gPhoneCall[peer][pcSession]==gA[peer][aSession] && gPhoneCall[peer][pcEpoch]==gAuthEpoch[peer];
        gPhoneCall[peer][pcPhase]=0;
        if(notify && same)SendClientMessage(peer,COLOR_INFO,"Вызов завершён.");
    }
    return 1;
}
stock BVPhone_Reset(playerid) {
    BVContacts_Reset(playerid);
    BVPhone_End(playerid,true);
    gPhoneIntent[playerid][piDialog]=0;gPhoneInboxAnchor[playerid]=0;
    gPhoneNextRing[playerid]=0;gPhoneNextText[playerid]=0;gPhoneDnd[playerid]=false;
}
stock BVPhone_Pulse(playerid,now) {
    if(!gPhoneCall[playerid][pcPhase])return;
    new bool:linked=BVPhone_Linked(playerid);
    if(linked && (gPhoneCall[playerid][pcPhase]==BV_PHONE_CONNECTED || now<gPhoneCall[playerid][pcUntil]))return;
    // Either member can tick first. Close both phases once before the next player's pulse.
    if(linked)BVMissed_Expire(playerid,now);
    BVPhone_End(playerid,true);
    if(BVPhone_Player(playerid))SendClientMessage(playerid,COLOR_INFO,"Вызов завершён.");
}
stock bool:BVPhone_Insert(playerid,bool:insert) {
    if(!BVPhone_Player(playerid))return false;
    new account=gA[playerid][aID],number[7],balance,prior,query[170];
    if(BVStage_Qty(account,BV_ITEM_PHONE)!=1 || !BVPhone_Sim(account,number,sizeof number,balance,prior) ||
        prior==_:insert || !BV_Begin())return false;
    format(query,sizeof query,"UPDATE phone_sims SET inserted=%d WHERE account_id=%d AND inserted=%d",_:insert,account,prior);
    if(!BVPhone_Changed(query) || !BV_Audit(account,insert ? "phone_sim_inserted":"phone_sim_ejected") || !BV_Commit()){BV_Rollback();return false;}
    if(!insert){BVMissed_Reset(playerid);BVPhone_End(playerid,true);}
    return true;
}
stock BVPhone_SetCall(playerid,peer,phase,until) {
    gPhoneCall[playerid][pcPhase]=phase;gPhoneCall[playerid][pcPeer]=peer;
    gPhoneCall[playerid][pcAccount]=gA[playerid][aID];gPhoneCall[playerid][pcSession]=gA[playerid][aSession];
    gPhoneCall[playerid][pcEpoch]=gAuthEpoch[playerid];gPhoneCall[playerid][pcUntil]=until;
}
stock bool:BVPhone_Call(playerid,const target[]) {
    new number[7],balance,now=gettime();
    if(now<gPhoneNextRing[playerid] || !BVPhone_Number(target) ||
       !BVPhone_Active(playerid,number,sizeof number,balance) || !strcmp(number,target) ||
       balance<BV_CALL_FEE || gPhoneCall[playerid][pcPhase] || BVMod_Muted(playerid))return false;
    gPhoneNextRing[playerid]=now+8;
    new account=BVPhone_Find(target),peer=account>0 ? BV2_Online(account):INVALID_PLAYER_ID,peerNumber[7],peerBalance;
    if(peer==INVALID_PLAYER_ID || peer==playerid || gPhoneDnd[peer] || gPhoneCall[peer][pcPhase] ||
       !BVPhone_Active(peer,peerNumber,sizeof peerNumber,peerBalance) || strcmp(peerNumber,target))return false;
    BVPhone_SetCall(playerid,peer,BV_PHONE_DIALING,now+BV_PHONE_RING_SECONDS);
    BVPhone_SetCall(peer,playerid,BV_PHONE_RINGING,now+BV_PHONE_RING_SECONDS);
    format(gPhoneCall[peer][pcCallerNumber],7,"%s",number);
    new line[145];format(line,sizeof line,"Входящий вызов: %s. /phone answer или /phone decline.",number);
    SendClientMessage(peer,COLOR_INFO,line);return true;
}
stock bool:BVPhone_Answer(playerid) {
    if(gPhoneCall[playerid][pcPhase]!=BV_PHONE_RINGING || gettime()>=gPhoneCall[playerid][pcUntil] ||
       !BVPhone_Linked(playerid))return false;
    new peer=gPhoneCall[playerid][pcPeer],first[7],second[7],cash,other;
    if(gPhoneCall[peer][pcPhase]!=BV_PHONE_DIALING || !BVPhone_Active(peer,first,sizeof first,cash) ||
       !BVPhone_Active(playerid,second,sizeof second,other) || BVMod_Muted(peer) || !BV_Begin())return false;
    if(!BVPhone_BalanceDebit(gA[peer][aID],BV_CALL_FEE) || !BV_Commit()){
        BV_Rollback();BVPhone_End(playerid,true);return false;
    }
    gPhoneCall[playerid][pcPhase]=BV_PHONE_CONNECTED;gPhoneCall[peer][pcPhase]=BV_PHONE_CONNECTED;
    SendClientMessage(peer,COLOR_INFO,"Вызов принят. /pchat Текст — разговор, /phone hangup — завершить.");
    SendClientMessage(playerid,COLOR_INFO,"Вызов принят. /pchat Текст — разговор, /phone hangup — завершить.");return true;
}
stock bool:BVPhone_Message(playerid,const target[],const input[],source=0) {
    new from[7],body[BV_PHONE_TEXT_SIZE],hex[BV_PHONE_TEXT_SIZE*2],cash,now=gettime();
    if(now<gPhoneNextText[playerid] || !BVPhone_Number(target) || !BVPhone_Active(playerid,from,sizeof from,cash) ||
       !strcmp(from,target) || cash<BV_SMS_FEE || BVMod_Muted(playerid) || !BVPhone_Text(input,body,sizeof body) ||
       !BV_Hex(body,hex,sizeof hex))return false;
    gPhoneNextText[playerid]=now+3;
    new recipient=BVPhone_Find(target),account=gA[playerid][aID],query[385];
    if(recipient<1 || recipient==account || !BV_Begin())return false;
    if(source>0){
        new found;
        format(query,sizeof query,"SELECT count(*) AS value FROM phone_sms WHERE id=%d AND recipient=%d AND sender=%d",
            source,account,recipient);
        if(!BV_Int(query,found) || found!=1){BV_Rollback();return false;}
    }
    format(query,sizeof query,"DELETE FROM phone_sms WHERE recipient=%d AND id NOT IN(SELECT id FROM phone_sms WHERE recipient=%d ORDER BY id DESC LIMIT %d)",
        recipient,recipient,BV_PHONE_INBOX_LIMIT-1);
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO phone_sms(sender,recipient,body_hex,created_at) VALUES(%d,%d,'%s',%d)",account,recipient,hex,now);
    if(!BVPhone_Changed(query) || !BVPhone_BalanceDebit(account,BV_SMS_FEE) || !BV_Commit()){BV_Rollback();return false;}
    new peer=BV2_Online(recipient);
    if(peer!=INVALID_PLAYER_ID && gEntered[peer])SendClientMessage(peer,COLOR_INFO,"Новое игровое SMS. /phone inbox.");
    return true;
}
stock bool:BVPhone_Talk(playerid,const input[]) {
    new body[BV_PHONE_TEXT_SIZE],line[145],now=gettime();
    if(gPhoneCall[playerid][pcPhase]!=BV_PHONE_CONNECTED || !BVPhone_Linked(playerid) ||
       now<gPhoneNextText[playerid] || BVMod_Muted(playerid) || !BVPhone_Text(input,body,sizeof body))return false;
    gPhoneNextText[playerid]=now+1;format(line,sizeof line,"[Звонок] %s",body);
    SendClientMessage(gPhoneCall[playerid][pcPeer],COLOR_INFO,line);
    SendClientMessage(playerid,COLOR_INFO,line);return true;
}

stock BVPhone_NewDialog(playerid,BV_PHONE_ACTION:action,amount=0,const number[]="",message=0,markerID=0,revision=0) {
    BVContacts_Reset(playerid);
    gPhoneSerial[playerid]=(gPhoneSerial[playerid]+1)%BV_PHONE_DIALOG_COUNT;
    gPhoneIntent[playerid][piDialog]=((action==pMissedList || action==pMissedConfirm) ? BV_MISSED_BASE:BV_PHONE_DIALOG_BASE)+gPhoneSerial[playerid];
    gPhoneIntent[playerid][piAction]=action;gPhoneIntent[playerid][piAccount]=gA[playerid][aID];
    gPhoneIntent[playerid][piSession]=gA[playerid][aSession];gPhoneIntent[playerid][piEpoch]=gAuthEpoch[playerid];
    gPhoneIntent[playerid][piUntil]=gettime()+60;gPhoneIntent[playerid][piAmount]=amount;
    format(gPhoneIntent[playerid][piNumber],7,"%s",number);gPhoneIntent[playerid][piMessage]=message;
    gPhoneIntent[playerid][piMarker]=markerID;gPhoneIntent[playerid][piShopRevision]=revision;
    return gPhoneIntent[playerid][piDialog];
}
stock BVPhone_Info(playerid) {
    if(!BVPhone_Player(playerid))return 0;
    new number[7],balance,title[70],base[270];
    format(base,sizeof base,"Вставить SIM\nИзвлечь SIM\nПополнить баланс\nВходящие SMS\nНаписать SMS\nПозвонить\nОтветить\nОтклонить\nЗавершить вызов\nМагазин 24/7\nНе беспокоить: %s\nКонтакты\nПропущенные звонки",
        gPhoneDnd[playerid] ? "вкл.":"выкл.");
    if(BVPhone_Active(playerid,number,sizeof number,balance))format(title,sizeof title,"Телефон · %s · %d руб.",number,balance);
    else format(title,sizeof title,"Телефон · %s",BVStage_Qty(gA[playerid][aID],BV_ITEM_PHONE)==1 ? "SIM не вставлена":"нет телефона");
    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pMenu),DIALOG_STYLE_LIST,title,base,"Выбрать","Закрыть");return 1;
}
stock BVPhone_OpenShop(playerid,markerID=0,expectedRevision=0) {
    if(!BVPhone_Player(playerid))return 0;
    new revision;
    if(!markerID)markerID=BVPhone_NearestStore(playerid,revision);
    else{
        new data[BV_MARKER_ROW];
        if(!BVPhone_Store(playerid,markerID,data,revision) || (expectedRevision && revision!=expectedRevision))markerID=0;
    }
    if(!markerID){
        SendClientMessage(playerid,COLOR_INFO,"Этот магазин 24/7 недоступен. Выберите действующую точку через /business.");
        return 0;
    }
    new title[52],body[170];format(title,sizeof title,"Магазин 24/7 №%d",markerID);
    format(body,sizeof body,"Телефон — %d руб.\nSIM с выбранным номером — %d руб.",BV_PHONE_PRICE,BV_SIM_PRICE);
    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pShop,0,"",0,markerID,revision),DIALOG_STYLE_LIST,title,body,"Выбрать","Закрыть");return 1;
}
stock BVPhone_BuyPrompt(playerid,item,markerID,expectedRevision,const number[]="") {
    new data[BV_MARKER_ROW],revision;
    if(!BVPhone_Player(playerid) || !BVPhone_Store(playerid,markerID,data,revision) || revision!=expectedRevision){
        SendClientMessage(playerid,COLOR_INFO,"Выбранный магазин 24/7 изменился или недоступен. Откройте магазин заново.");return 0;
    }
    new body[250];
    if(item==BV_ITEM_SIM){
        if(!BVPhone_Number(number)){SendClientMessage(playerid,COLOR_INFO,"Номер: ровно 5 или 6 цифр, например 00123.");return 0;}
        format(body,sizeof body,"24/7 №%d · номер SIM: %s\nЦена: %d руб. из наличных. SIM останется в вашем инвентаре.\nПодтвердите у этого магазина в течение 60 секунд.",markerID,number,BV_SIM_PRICE);
        ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pBuySim,0,number,0,markerID,revision),DIALOG_STYLE_MSGBOX,"Купить SIM",body,"Купить","Отмена");
    }else{
        format(body,sizeof body,"24/7 №%d · телефон за %d руб. из наличных.\nПодтвердите у этого магазина в течение 60 секунд.",markerID,BV_PHONE_PRICE);
        ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pBuyPhone,0,"",0,markerID,revision),DIALOG_STYLE_MSGBOX,"Купить телефон",body,"Купить","Отмена");
    }
    return 1;
}
stock BVPhone_TopupPrompt(playerid,amount) {
    new number[7],balance,body[240];
    if(amount<1 || amount>BV_PHONE_MAX_TOPUP || !BVPhone_Active(playerid,number,sizeof number,balance)){
        SendClientMessage(playerid,COLOR_INFO,"Нужен телефон со вставленной SIM. Пополнение: 1–10000 руб.");return 0;
    }
    format(body,sizeof body,"Номер: %s\nСписать %d руб. из наличных на баланс SIM? Текущий баланс: %d руб.",number,amount,balance);
    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pTopupConfirm,amount),DIALOG_STYLE_MSGBOX,"Пополнение SIM",body,"Пополнить","Отмена");
    return 1;
}
stock BVPhone_Inbox(playerid,page=0,anchor=0) {
    new number[7],balance,query[380],body[440],line[60],date[24],title[68],count;
    if(!BVPhone_Active(playerid,number,sizeof number,balance)){SendClientMessage(playerid,COLOR_INFO,"Вставьте свою SIM, чтобы открыть её входящие.");return;}
    new account=gA[playerid][aID];
    if(!anchor){
        format(query,sizeof query,"SELECT COALESCE(MAX(id),0) AS value FROM phone_sms WHERE recipient=%d",account);
        if(!BV_Int(query,anchor)){SendClientMessage(playerid,COLOR_INFO,"Входящие недоступны.");return;}
    }
    format(query,sizeof query,"SELECT count(*) AS value FROM phone_sms WHERE recipient=%d AND id<=%d",account,anchor);
    if(!BV_Int(query,count)){SendClientMessage(playerid,COLOR_INFO,"Входящие недоступны.");return;}
    if(!count){
        ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pClosed),DIALOG_STYLE_MSGBOX,"Входящие SMS","Входящих нет.","Закрыть","");return;
    }
    new last=(count-1)/BV_PHONE_INBOX_PAGE;
    if(page<0)page=0;
    if(page>last)page=last;
    format(query,sizeof query,"SELECT m.id,s.number,strftime('%%d.%%m.%%Y %%H:%%M',m.created_at,'unixepoch') AS sms_date FROM phone_sms m JOIN phone_sims s ON s.account_id=m.sender WHERE m.recipient=%d AND m.id<=%d ORDER BY m.id DESC LIMIT %d OFFSET %d",
        account,anchor,BV_PHONE_INBOX_PAGE,page*BV_PHONE_INBOX_PAGE);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Входящие недоступны.");return;}
    for(new i=0;i<sizeof gPhoneInboxRows[];i++)gPhoneInboxRows[playerid][i]=0;
    new rows=min(BVDB_Rows(r),BV_PHONE_INBOX_PAGE);
    for(new i=0;i<rows;i++){
        BVDB_String(r,"number",number,sizeof number);BVDB_String(r,"sms_date",date,sizeof date);
        gPhoneInboxRows[playerid][i]=BVDB_Int(r,"id");
        format(line,sizeof line,"От %s · %s\n",BVPhone_Number(number) ? number : "—",date[0] ? date : "—");
        strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    if(page>0){gPhoneInboxRows[playerid][rows++]=BV_PHONE_INBOX_NEWER;strcat(body,"< Новее\n",sizeof body);}
    if(page<last){gPhoneInboxRows[playerid][rows]=BV_PHONE_INBOX_OLDER;strcat(body,"Старее >\n",sizeof body);}
    new length=strlen(body);if(length)body[length-1]=0;
    gPhoneInboxAnchor[playerid]=anchor;
    format(title,sizeof title,"Входящие SMS · %d/%d · UTC",page+1,last+1);
    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pInboxList,page),DIALOG_STYLE_LIST,title,body,"Открыть","Закрыть");
}
stock BVPhone_InboxRead(playerid,page,id) {
    new number[7],balance,query[350],body[220],text[BV_PHONE_TEXT_SIZE],clean[BV_PHONE_TEXT_SIZE],hex[BV_PHONE_TEXT_SIZE*2],date[24];
    if(id<1 || !BVPhone_Active(playerid,number,sizeof number,balance))return;
    format(query,sizeof query,"SELECT s.number,m.body_hex,strftime('%%d.%%m.%%Y %%H:%%M',m.created_at,'unixepoch') AS sms_date FROM phone_sms m JOIN phone_sims s ON s.account_id=m.sender WHERE m.id=%d AND m.recipient=%d",
        id,gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Сообщение недоступно.");return;}
    new bool:found=BVDB_Rows(r)==1;
    if(found){
        BVDB_String(r,"number",number,sizeof number);BVDB_String(r,"body_hex",hex,sizeof hex);BVDB_String(r,"sms_date",date,sizeof date);
    }
    BVDB_Free(r);
    if(!found || !BVPhone_Number(number) || !BV_Unhex(hex,text,sizeof text) || !BVPhone_Text(text,clean,sizeof clean)){
        SendClientMessage(playerid,COLOR_INFO,"Сообщение недоступно.");BVPhone_Inbox(playerid,page,gPhoneInboxAnchor[playerid]);return;
    }
    format(body,sizeof body,"От %s · %s UTC\n\n%s",number,date[0] ? date : "—",clean);
    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pInboxRead,page,number,id),DIALOG_STYLE_MSGBOX,"Входящее SMS",body,"Ответить","К списку");
}
stock bool:BVPhone_ReplyPrompt(playerid,page,id,const expected[]) {
    new number[7],balance,query[280],body[185];
    if(id<1 || !BVPhone_Number(expected) || !BVPhone_Active(playerid,number,sizeof number,balance))return false;
    format(query,sizeof query,"SELECT s.number FROM phone_sms m JOIN phone_sims s ON s.account_id=m.sender WHERE m.id=%d AND m.recipient=%d",
        id,gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    new bool:found=BVDB_Rows(r)==1;
    if(found)BVDB_String(r,"number",number,sizeof number);
    BVDB_Free(r);
    if(!found || strcmp(number,expected))return false;
    format(body,sizeof body,"Кому: %s\nТекст: 1–80 знаков. Только отправка спишет %d руб. с баланса SIM.",number,BV_SMS_FEE);
    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pInboxReply,page,number,id),DIALOG_STYLE_INPUT,"Ответ на SMS",body,"Отправить","Отмена");
    return true;
}
stock BVPhone_ReportInsert(playerid,bool:insert) {
    new bool:ok=BVPhone_Insert(playerid,insert);
    SendClientMessage(playerid,COLOR_INFO,ok ? (insert ? "SIM вставлена. /phone":"SIM извлечена.") :
        "SIM не изменена. Проверьте, что ваш телефон и SIM в инвентаре.");
    return _:ok;
}
stock BVPhone_Use(playerid,item) {
    if(item==BV_ITEM_SIM)return BVPhone_ReportInsert(playerid,true);
    if(item==BV_ITEM_PHONE && BVPhone_Player(playerid) && BVStage_Qty(gA[playerid][aID],item)==1)return BVPhone_Info(playerid);
    return 0;
}
stock BVPhone_RunCall(playerid,const number[]) {
    SendClientMessage(playerid,COLOR_INFO,BVPhone_Call(playerid,number) ? "Идёт вызов. /phone hangup — отменить." :
        "Вызов недоступен. Проверьте номер, связь и баланс SIM.");
}
stock BVPhone_RunAnswer(playerid) {
    if(!BVPhone_Answer(playerid))SendClientMessage(playerid,COLOR_INFO,"Вызов больше недоступен.");
}
stock BVPhone_RunEnd(playerid,bool:decline) {
    if((decline && gPhoneCall[playerid][pcPhase]!=BV_PHONE_RINGING) || !BVPhone_End(playerid,true))
        SendClientMessage(playerid,COLOR_INFO,"Нет подходящего активного вызова.");
    else SendClientMessage(playerid,COLOR_INFO,decline ? "Вызов отклонён.":"Вызов завершён.");
}
stock BVPhone_RunSMS(playerid,const number[],const input[],source=0) {
    SendClientMessage(playerid,COLOR_INFO,BVPhone_Message(playerid,number,input,source) ? "Игровое SMS отправлено." :
        "SMS не отправлено. Проверьте номер, баланс, права чата и длину (1–80 знаков).");
}
stock BVPhone_Dnd(playerid,bool:enabled) {
    if(!BVPhone_Player(playerid))return;
    gPhoneDnd[playerid]=enabled;
    SendClientMessage(playerid,COLOR_INFO,enabled ?
        "Не беспокоить включён до выхода. Новые звонки отключены; SMS работают." :
        "Не беспокоить выключен. Новые звонки снова доступны.");
}
stock BVPhone_MainChoice(playerid,row) {
    switch(row){
        case 0:BVPhone_ReportInsert(playerid,true);
        case 1:BVPhone_ReportInsert(playerid,false);
        case 2:ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pTopupInput),DIALOG_STYLE_INPUT,"Пополнение SIM",
            "Введите 1–10000 руб. из игровых наличных.","Далее","Отмена");
        case 3:BVPhone_Inbox(playerid);
        case 4:ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pSmsNumber),DIALOG_STYLE_INPUT,"Кому отправить SMS?",
            "Введите игровой номер из 5 или 6 цифр.","Далее","Отмена");
        case 5:ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pDialNumber),DIALOG_STYLE_INPUT,"Кому позвонить?",
            "Введите игровой номер из 5 или 6 цифр.","Позвонить","Отмена");
        case 6:BVPhone_RunAnswer(playerid);
        case 7:BVPhone_RunEnd(playerid,true);
        case 8:BVPhone_RunEnd(playerid,false);
        case 9:BVPhone_OpenShop(playerid);
        case 11:BVContacts_Menu(playerid);
        case 12:BVMissed_List(playerid);
        case 10:{BVPhone_Dnd(playerid,!gPhoneDnd[playerid]);BVPhone_Info(playerid);}
    }
}
stock BVPhone_Dialog(playerid,dialog,response,listitem,const input[]) {
    if((dialog<BV_PHONE_DIALOG_BASE || dialog>=BV_PHONE_DIALOG_BASE+BV_PHONE_DIALOG_COUNT) &&
       (dialog<BV_MISSED_BASE || dialog>=BV_MISSED_BASE+BV_PHONE_DIALOG_COUNT))return 0;
    if(dialog!=gPhoneIntent[playerid][piDialog])return 1;
    gPhoneIntent[playerid][piDialog]=0;
    if((response!=0 && response!=1) || !BVPhone_Player(playerid) || gettime()>=gPhoneIntent[playerid][piUntil] ||
        gPhoneIntent[playerid][piAccount]!=gA[playerid][aID] || gPhoneIntent[playerid][piSession]!=gA[playerid][aSession] ||
        gPhoneIntent[playerid][piEpoch]!=gAuthEpoch[playerid])return 1;
    new BV_PHONE_ACTION:action=gPhoneIntent[playerid][piAction],amount=gPhoneIntent[playerid][piAmount],
        message=gPhoneIntent[playerid][piMessage],markerID=gPhoneIntent[playerid][piMarker],
        shopRevision=gPhoneIntent[playerid][piShopRevision],number[7];
    if(!response){
        if(action==pMissedList)BVPhone_Info(playerid);
        else if(action==pMissedConfirm)BVMissed_List(playerid);
        else if(action==pInboxRead)BVPhone_Inbox(playerid,amount,gPhoneInboxAnchor[playerid]);
        else if(action==pInboxReply)BVPhone_InboxRead(playerid,amount,message);
        return 1;
    }
    format(number,sizeof number,"%s",gPhoneIntent[playerid][piNumber]);
    switch(action){
        case pMissedList:BVMissed_Select(playerid,amount,listitem);
        case pMissedConfirm:BVMissed_Dial(playerid,message,amount,number);
        case pMenu:BVPhone_MainChoice(playerid,listitem);
        case pShop:{
            if(listitem==0)BVPhone_BuyPrompt(playerid,BV_ITEM_PHONE,markerID,shopRevision);
            else if(listitem==1){
                new data[BV_MARKER_ROW],revision;
                if(BVPhone_Store(playerid,markerID,data,revision) && revision==shopRevision)
                    ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pChooseNumber,0,"",0,markerID,shopRevision),DIALOG_STYLE_INPUT,"Выберите номер SIM",
                        "Ровно 5 или 6 цифр. Начальные нули сохраняются, например 00123.","Далее","Отмена");
                else SendClientMessage(playerid,COLOR_INFO,"Выбранный магазин 24/7 изменился или недоступен. Откройте магазин заново.");
            }
        }
        case pChooseNumber:BVPhone_BuyPrompt(playerid,BV_ITEM_SIM,markerID,shopRevision,input);
        case pBuyPhone,pBuySim:SendClientMessage(playerid,COLOR_INFO,
            BVPhone_Purchase(playerid,action==pBuyPhone ? BV_ITEM_PHONE:BV_ITEM_SIM,markerID,shopRevision,number) ?
            "Покупка сохранена в инвентаре. /phone" :
            "Покупка не выполнена. Проверьте номер, наличные, инвентарь и выбранную точку 24/7. Ничего не списано.");
        case pTopupInput:{
            if(BV2_Number(input,amount))BVPhone_TopupPrompt(playerid,amount);
            else SendClientMessage(playerid,COLOR_INFO,"Введите сумму от 1 до 10000 руб.");
        }
        case pTopupConfirm:SendClientMessage(playerid,COLOR_INFO,BVPhone_Topup(playerid,amount) ? "Баланс SIM пополнен." :
            "Пополнение не выполнено. Проверьте наличные, SIM и лимит баланса.");
        case pSmsNumber:{
            if(BVPhone_Number(input))
                ShowPlayerDialog(playerid,BVPhone_NewDialog(playerid,pSmsBody,0,input),DIALOG_STYLE_INPUT,"Игровое SMS",
                    "Текст: 1–80 знаков. Оплата списывается с баланса SIM при отправке.","Отправить","Отмена");
            else SendClientMessage(playerid,COLOR_INFO,"Номер должен содержать ровно 5 или 6 цифр.");
        }
        case pSmsBody:BVPhone_RunSMS(playerid,number,input);
        case pDialNumber:BVPhone_RunCall(playerid,input);
        case pInboxList:{
            if(listitem<0 || listitem>=sizeof gPhoneInboxRows[])return 1;
            new id=gPhoneInboxRows[playerid][listitem],anchor=gPhoneInboxAnchor[playerid];
            if(id==BV_PHONE_INBOX_NEWER)BVPhone_Inbox(playerid,amount-1,anchor);
            else if(id==BV_PHONE_INBOX_OLDER)BVPhone_Inbox(playerid,amount+1,anchor);
            else if(id>0)BVPhone_InboxRead(playerid,amount,id);
        }
        case pInboxRead:{
            if(!BVPhone_ReplyPrompt(playerid,amount,message,number)){
                SendClientMessage(playerid,COLOR_INFO,"Ответ недоступен. Проверьте SIM и входящие.");
                BVPhone_Inbox(playerid,amount,gPhoneInboxAnchor[playerid]);
            }
        }
        case pInboxReply:{
            if(message>0)BVPhone_RunSMS(playerid,number,input,message);
            BVPhone_InboxRead(playerid,amount,message);
        }
        default:{}
    }
    return 1;
}
stock BVPhone_Command(playerid,const cmd[]) {
    new cursor,head[12],action[12],value[16],amount;
    if(!BV2_Word(cmd,cursor,head,sizeof head) || (strcmp(head,"/phone",true) && strcmp(head,"/simshop",true) &&
        strcmp(head,"/sms",true) && strcmp(head,"/pchat",true)))return 0;
    if(!BVPhone_Player(playerid))return 1;
    if(!strcmp(head,"/simshop",true)){if(!cmd[cursor])BVPhone_OpenShop(playerid);return 1;}
    if(!strcmp(head,"/sms",true)){
        if(BV2_Word(cmd,cursor,value,sizeof value))BVPhone_RunSMS(playerid,value,cmd[cursor]);
        else SendClientMessage(playerid,COLOR_INFO,"/sms НОМЕР ТЕКСТ");
        return 1;
    }
    if(!strcmp(head,"/pchat",true)){
        if(!BVPhone_Talk(playerid,cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,"Нужен активный вызов и текст 1–80 знаков.");
        return 1;
    }
    if(!cmd[cursor]){BVPhone_Info(playerid);return 1;}
    if(!BV2_Word(cmd,cursor,action,sizeof action))return 1;
    if(!strcmp(action,"shop",true) && !cmd[cursor])BVPhone_OpenShop(playerid);
    else if(!strcmp(action,"insert",true) && !cmd[cursor])BVPhone_ReportInsert(playerid,true);
    else if(!strcmp(action,"eject",true) && !cmd[cursor])BVPhone_ReportInsert(playerid,false);
    else if(!strcmp(action,"inbox",true) && !cmd[cursor])BVPhone_Inbox(playerid);
    else if(!strcmp(action,"missed",true) && !cmd[cursor])BVMissed_List(playerid);
    else if(!strcmp(action,"contacts",true) && !cmd[cursor])BVContacts_Menu(playerid);
    else if(!strcmp(action,"dnd",true)){
        if(!cmd[cursor])BVPhone_Dnd(playerid,!gPhoneDnd[playerid]);
        else if(BV2_Word(cmd,cursor,value,sizeof value) && !cmd[cursor] && (!strcmp(value,"on",true) || !strcmp(value,"off",true)))
            BVPhone_Dnd(playerid,!strcmp(value,"on",true));
        else SendClientMessage(playerid,COLOR_INFO,"/phone dnd [on|off] — новые звонки на время этой сессии.");
    }
    else if(!strcmp(action,"answer",true) && !cmd[cursor])BVPhone_RunAnswer(playerid);
    else if(!strcmp(action,"decline",true) && !cmd[cursor])BVPhone_RunEnd(playerid,true);
    else if(!strcmp(action,"hangup",true) && !cmd[cursor])BVPhone_RunEnd(playerid,false);
    else if(!strcmp(action,"call",true) && BV2_Word(cmd,cursor,value,sizeof value) && !cmd[cursor])BVPhone_RunCall(playerid,value);
    else if(!strcmp(action,"topup",true) && BV2_Word(cmd,cursor,value,sizeof value) && !cmd[cursor] && BV2_Number(value,amount))BVPhone_TopupPrompt(playerid,amount);
    else SendClientMessage(playerid,COLOR_INFO,"/phone — меню. /phone call НОМЕР, /phone topup СУММА, /sms НОМЕР ТЕКСТ.");
    return 1;
}
