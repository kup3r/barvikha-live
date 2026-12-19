// Private game address book only: no device permissions, external numbers, directory browsing or contact sync.
#define BV_CONTACT_BASE (13000)
#define BV_CONTACT_IDS (500)
#define BV_CONTACT_CAP (12)
#define BV_CONTACT_LABEL (23)
enum BV_CONTACT_STAGE {ctList,ctNumber,ctName,ctDetail,ctDelete}
enum BV_CONTACT_VIEW {ctDialog,BV_CONTACT_STAGE:ctStage,ctAccount,ctSession,ctEpoch,ctUntil,ctRowCount,ctID,ctPeer,ctTarget[7]}
new gContactUI[MAX_PLAYERS][BV_CONTACT_VIEW],gContactSerial[MAX_PLAYERS],gContactRows[MAX_PLAYERS][BV_CONTACT_CAP];
new bool:gContactsReady;

stock BVContacts_Init() {
    gContactsReady=BV_SQL("CREATE TABLE IF NOT EXISTS rp_phone_contacts(id INTEGER PRIMARY KEY AUTOINCREMENT,owner INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,peer INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,number TEXT NOT NULL CHECK(typeof(number)='text' AND length(number) BETWEEN 5 AND 6 AND number NOT GLOB '*[^0-9]*'),label_hex TEXT NOT NULL CHECK(length(label_hex) BETWEEN 2 AND 44 AND length(label_hex)%2=0 AND label_hex NOT GLOB '*[^0-9a-f]*'),UNIQUE(owner,number),CHECK(owner<>peer))");
    if(!gContactsReady)print("[Barviha] Optional phone contacts unavailable; existing phone functions are unchanged.");
}
stock BVContacts_Reset(playerid){gContactUI[playerid][ctDialog]=0;}
stock bool:BVContacts_Active(playerid){
    new n[7],balance;
    return gContactsReady && BVPhone_Active(playerid,n,sizeof n,balance);
}
stock bool:BVContacts_Label(const label[]) {
    new n=strlen(label),bool:word=false;
    if(n<1 || n>=BV_CONTACT_LABEL || label[0]==' ' || label[n-1]==' ')return false;
    for(new i=0;i<n;i++){
        new c=label[i];
        if((c>='0' && c<='9') || (c>='a' && c<='z') || (c>='A' && c<='Z') ||
            (c>=192 && c<=255) || c==168 || c==184 || c==170 || c==186 || c==175 || c==191 || c==178 || c==179 || c==165 || c==180)word=true;
        else if(c!=' ' && c!='-' && c!='_')return false;
    }
    return word;
}
stock bool:BVContacts_Add(playerid,peer,const number[],const label[]) {
    if(!BVContacts_Active(playerid) || !BVPhone_Number(number) || !BVContacts_Label(label) ||
       peer<=0 || peer==gA[playerid][aID] || BVPhone_Find(number)!=peer)return false;
    new owner=gA[playerid][aID],query[460],hex[BV_CONTACT_LABEL*2];
    if(!BV_Hex(label,hex,sizeof hex))return false;
    // The limit and uniqueness are enforced in the same SQLite statement, not from a UI snapshot.
    format(query,sizeof query,"INSERT OR IGNORE INTO rp_phone_contacts(owner,peer,number,label_hex) SELECT %d,%d,'%s','%s' WHERE (SELECT COUNT(*) FROM rp_phone_contacts WHERE owner=%d)<%d",
        owner,peer,number,hex,owner,BV_CONTACT_CAP);
    return BVPhone_Changed(query);
}
stock bool:BVContacts_Read(owner,id,&peer,number[],nsize,label[],lsize) {
    if(owner<=0 || id<=0)return false;
    new query[180],hex[BV_CONTACT_LABEL*2];
    format(query,sizeof query,"SELECT peer,number,label_hex FROM rp_phone_contacts WHERE owner=%d AND id=%d",owner,id);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    new bool:found=BVDB_Rows(r)==1;
    if(found){peer=BVDB_Int(r,"peer");BVDB_String(r,"number",number,nsize);BVDB_String(r,"label_hex",hex,sizeof hex);}
    BVDB_Free(r);
    return found && peer>0 && BVPhone_Number(number) && BV_Unhex(hex,label,lsize) && BVContacts_Label(label);
}
stock bool:BVContacts_Remove(playerid,id) {
    if(!BVContacts_Active(playerid) || id<=0)return false;
    new query[135];format(query,sizeof query,"DELETE FROM rp_phone_contacts WHERE owner=%d AND id=%d",gA[playerid][aID],id);
    return BVPhone_Changed(query);
}
stock BVContacts_ID(playerid,BV_CONTACT_STAGE:stage,id=0,peer=0,const number[]="") {
    gPhoneIntent[playerid][piDialog]=0;
    gContactSerial[playerid]=(gContactSerial[playerid]+1)%BV_CONTACT_IDS;
    gContactUI[playerid][ctDialog]=BV_CONTACT_BASE+gContactSerial[playerid];gContactUI[playerid][ctStage]=stage;
    gContactUI[playerid][ctAccount]=gA[playerid][aID];gContactUI[playerid][ctSession]=gA[playerid][aSession];
    gContactUI[playerid][ctEpoch]=gAuthEpoch[playerid];gContactUI[playerid][ctUntil]=gettime()+60;
    gContactUI[playerid][ctID]=id;gContactUI[playerid][ctPeer]=peer;format(gContactUI[playerid][ctTarget],7,"%s",number);
    return gContactUI[playerid][ctDialog];
}
stock BVContacts_Menu(playerid) {
    BVContacts_Reset(playerid);
    if(!BVContacts_Active(playerid)){SendClientMessage(playerid,COLOR_INFO,"Контакты недоступны. Нужны телефон и вставленная игровая SIM.");return;}
    new query[160],body[560]="Добавить контакт",line[48],label[BV_CONTACT_LABEL],hex[BV_CONTACT_LABEL*2],number[7],rows;
    format(query,sizeof query,"SELECT id,number,label_hex FROM rp_phone_contacts WHERE owner=%d ORDER BY id LIMIT %d",gA[playerid][aID],BV_CONTACT_CAP);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r){SendClientMessage(playerid,COLOR_INFO,"Не удалось открыть контакты.");return;}
    new count=min(BVDB_Rows(r),BV_CONTACT_CAP);
    for(new i=0;i<count;i++){
        BVDB_String(r,"number",number,sizeof number);BVDB_String(r,"label_hex",hex,sizeof hex);
        if(BVPhone_Number(number) && BV_Unhex(hex,label,sizeof label) && BVContacts_Label(label)){
            gContactRows[playerid][rows++]=BVDB_Int(r,"id");format(line,sizeof line,"\n%s · %s",label,number);strcat(body,line,sizeof body);
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);gContactUI[playerid][ctRowCount]=rows;
    new title[48];format(title,sizeof title,"Контакты · %d/%d",rows,BV_CONTACT_CAP);
    ShowPlayerDialog(playerid,BVContacts_ID(playerid,ctList),DIALOG_STYLE_LIST,title,body,"Выбрать","К телефону");
}
stock BVContacts_NumberPrompt(playerid){
    ShowPlayerDialog(playerid,BVContacts_ID(playerid,ctNumber),DIALOG_STYLE_INPUT,"Новый контакт","Введите уже известный вам игровой номер SIM: 5 или 6 цифр.","Далее","Назад");
}
stock BVContacts_NamePrompt(playerid,peer,const number[]){
    new body[175];format(body,sizeof body,"Номер: %s\nКак записать контакт? 1–22 знака: буквы, цифры, пробел, дефис или подчёркивание.",number);
    ShowPlayerDialog(playerid,BVContacts_ID(playerid,ctName,0,peer,number),DIALOG_STYLE_INPUT,"Имя контакта",body,"Сохранить","Назад");
}
stock BVContacts_Detail(playerid,id,bool:confirm=false) {
    new label[BV_CONTACT_LABEL],number[7],peer,title[64];
    if(!BVContacts_Read(gA[playerid][aID],id,peer,number,sizeof number,label,sizeof label)){BVContacts_Menu(playerid);return;}
    format(title,sizeof title,"%s · %s",label,number);
    if(confirm)ShowPlayerDialog(playerid,BVContacts_ID(playerid,ctDelete,id),DIALOG_STYLE_MSGBOX,title,"Удалить эту запись только из вашей книги?","Удалить","Назад");
    else {
        new body[120];format(body,sizeof body,"Позвонить · %d руб. при ответе\nУдалить из контактов",BV_CALL_FEE);
        ShowPlayerDialog(playerid,BVContacts_ID(playerid,ctDetail,id),DIALOG_STYLE_LIST,title,body,"Выбрать","Назад");
    }
}
stock BVContacts_Dialog(playerid,dialog,response,row,const input[]){
    if(dialog<BV_CONTACT_BASE || dialog>=BV_CONTACT_BASE+BV_CONTACT_IDS)return 0;
    if(dialog!=gContactUI[playerid][ctDialog])return 1;
    BVContacts_Reset(playerid);
    if((response!=0 && response!=1) || !BVContacts_Active(playerid) || gettime()>=gContactUI[playerid][ctUntil] ||
       gA[playerid][aID]!=gContactUI[playerid][ctAccount] || gA[playerid][aSession]!=gContactUI[playerid][ctSession] ||
       gAuthEpoch[playerid]!=gContactUI[playerid][ctEpoch])return 1;
    new BV_CONTACT_STAGE:stage=gContactUI[playerid][ctStage],id=gContactUI[playerid][ctID],peer=gContactUI[playerid][ctPeer],number[7];
    format(number,sizeof number,"%s",gContactUI[playerid][ctTarget]);
    if(!response){
        if(stage==ctList)BVPhone_Info(playerid);
        else if(stage==ctDelete)BVContacts_Detail(playerid,id);
        else BVContacts_Menu(playerid);
        return 1;
    }
    switch(stage){
        case ctList:{
            if(row==0)BVContacts_NumberPrompt(playerid);
            else if(row>0 && row<=gContactUI[playerid][ctRowCount])BVContacts_Detail(playerid,gContactRows[playerid][row-1]);
        }
        case ctNumber:{
            peer=BVPhone_Find(input);
            if(peer<=0 || peer==gA[playerid][aID]){SendClientMessage(playerid,COLOR_INFO,"Нужен игровой номер другой SIM.");BVContacts_NumberPrompt(playerid);}
            else BVContacts_NamePrompt(playerid,peer,input);
        }
        case ctName:{
            if(!BVContacts_Label(input)){
                SendClientMessage(playerid,COLOR_INFO,"Имя не подходит. Используйте от 1 до 22 разрешённых знаков.");BVContacts_NamePrompt(playerid,peer,number);
            }else{
                SendClientMessage(playerid,COLOR_INFO,BVContacts_Add(playerid,peer,number,input) ? "Контакт сохранён.":"Контакт не добавлен. Проверьте номер, дубликаты и свободное место.");
                BVContacts_Menu(playerid);
            }
        }
        case ctDetail:{
            if(row==1)BVContacts_Detail(playerid,id,true);
            else if(row==0){
                new label[BV_CONTACT_LABEL];
                if(BVContacts_Read(gA[playerid][aID],id,peer,number,sizeof number,label,sizeof label) && BVPhone_Find(number)==peer)
                    BVPhone_RunCall(playerid,number);
                else {SendClientMessage(playerid,COLOR_INFO,"Контакт больше недоступен.");BVContacts_Menu(playerid);}
            }
        }
        case ctDelete:{
            SendClientMessage(playerid,COLOR_INFO,BVContacts_Remove(playerid,id) ? "Контакт удалён.":"Запись уже недоступна.");
            BVContacts_Menu(playerid);
        }
    }
    return 1;
}
