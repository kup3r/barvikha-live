// Stage 6 families: server-owned membership; no effect on money, jobs or organisations.
#define BV_FAMILY_INVITE_SECONDS (90)
#define BV_FAMILY_INVITE_COOLDOWN (5)
#define BV_FAMILY_ROSTER_ROWS (6)
#define BV_FAMILY_ROSTER_OPEN (14)
#define BV_FAMILY_ROSTER_PAGE (15)
#define BV_FAMILY_INVITE_CHOICE (16)
#define BV_FAMILY_LEADER_MENU (18)
#define BV_FAMILY_INVITE_INPUT (19)
#define BV_FAMILY_INVITE_INPUT_SECONDS (60)
new gFamilyRosterPage[MAX_PLAYERS],gFamilyRosterPages[MAX_PLAYERS];
enum BV_FAMILY_INVITE {
    fInviteID, fFamily, fAccount, fEpoch, fLeader, fLeaderSlot, fLeaderEpoch, fUntil
}
new gFamilyInvite[MAX_PLAYERS][BV_FAMILY_INVITE],gFamilyInviteSerial,gFamilyInviteNext[MAX_PLAYERS];
enum BV_FAMILY_SEND {fsUntil,fsAccount,fsSession,fsEpoch}
new gFamilySend[MAX_PLAYERS][BV_FAMILY_SEND];

stock BVFamily_Reset(playerid) {
    gFamilyInvite[playerid][fInviteID]=0;
    gFamilyInviteNext[playerid]=0;gFamilySend[playerid][fsUntil]=0;
    BVCF_Reset(playerid);BVChat_SetFamily(playerid,0);
}

stock bool:BVFamily_Name(const name[],key[],size) {
    new n=strlen(name),lower[25],bool:previousSeparator=true;
    if(n<3 || n>=sizeof lower)return false;
    for(new i=0;i<n;i++){
        new c=name[i];
        new bool:letterOrDigit=(c>='A' && c<='Z') || (c>='a' && c<='z') || (c>='0' && c<='9') || (c>=192 && c<=255) || c==168 || c==184;
        if(!letterOrDigit && (previousSeparator || (c!=' ' && c!='-')))return false;
        previousSeparator=!letterOrDigit;lower[i]=BVName_Lower(c);
    }
    lower[n]=0;
    return !previousSeparator && BV_Hex(lower,key,size);
}

// Success with family=0 means the account has no membership, distinct from a read error.
stock bool:BVFamily_Get(account,&family,&leader,name[],size) {
    family=0;leader=0;name[0]=0;
    new query[210],hex[49];
    format(query,sizeof query,"SELECT f.id,f.leader_account_id,f.name_hex FROM family_members m JOIN families f ON f.id=m.family_id WHERE m.account_id=%d",account);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)){
        family=BVDB_Int(r,"id");leader=BVDB_Int(r,"leader_account_id");
        BVDB_String(r,"name_hex",hex,sizeof hex);
        if(!BV_Unhex(hex,name,size)){BVDB_Free(r);return false;}
    }
    BVDB_Free(r);return true;
}

stock BVFamily_RestoreChat(playerid) {
    new family,leader,name[25];
    if(BVAuth_Logged(playerid) && BVFamily_Get(gA[playerid][aID],family,leader,name,sizeof name))
        BVChat_SetFamily(playerid,family);
    else BVChat_SetFamily(playerid,0);
}

stock bool:BVFamily_Changed(const query[]) {
    new rows;return BV_SQL(query) && BV_Int("SELECT changes() AS value",rows) && rows==1;
}

#include <bv_opg_admin>

public bool:BVFamily_Migrate() {
    // Deferred composite FK makes it impossible to commit a family whose leader
    // isn't one of its members, while allowing create/disband to update both tables.
    return BV_SQL("CREATE TABLE IF NOT EXISTS families(id INTEGER PRIMARY KEY AUTOINCREMENT,name_key TEXT NOT NULL UNIQUE,name_hex TEXT NOT NULL,leader_account_id INTEGER NOT NULL REFERENCES accounts(id),created_at INTEGER NOT NULL,FOREIGN KEY(id,leader_account_id) REFERENCES family_members(family_id,account_id) DEFERRABLE INITIALLY DEFERRED)") &&
           BV_SQL("CREATE TABLE IF NOT EXISTS family_members(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),family_id INTEGER NOT NULL REFERENCES families(id) ON DELETE CASCADE,joined_at INTEGER NOT NULL,UNIQUE(family_id,account_id))") &&
           BV_SQL("CREATE TABLE IF NOT EXISTS family_opg(family_id INTEGER PRIMARY KEY REFERENCES families(id) ON DELETE CASCADE)") && BVOPG_Migrate();
}

stock bool:BVFamily_Create(playerid,const name[],bool:opg=false) {
    new key[49],hex[49];
    if(!BVAuth_Logged(playerid) || !BVFamily_Name(name,key,sizeof key) || !BV_Hex(name,hex,sizeof hex) || !BV_Begin())return false;
    new account=gA[playerid][aID],query[390],family;
    format(query,sizeof query,"INSERT OR IGNORE INTO families(name_key,name_hex,leader_account_id,created_at) SELECT '%s','%s',%d,%d WHERE NOT EXISTS(SELECT 1 FROM family_members WHERE account_id=%d)",key,hex,account,gettime(),account);
    if(!BVFamily_Changed(query) || !BV_Int("SELECT last_insert_rowid() AS value",family)){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO family_members(account_id,family_id,joined_at) VALUES(%d,%d,%d)",account,family,gettime());
    if(!BVFamily_Changed(query)){BV_Rollback();return false;}
    if(opg){
        format(query,sizeof query,"INSERT INTO family_opg(family_id) VALUES(%d)",family);
        if(!BVFamily_Changed(query)){BV_Rollback();return false;}
    }
    if(!BV_Audit(account,opg ? "family_opg_created":"family_created",name) || !BV_Commit()){BV_Rollback();return false;}
    gFamilyInvite[playerid][fInviteID]=0;BVChat_SetFamily(playerid,family);return true;
}

stock bool:BVFamily_InviteLive(playerid) {
    if(!gFamilyInvite[playerid][fInviteID] || !BVAuth_Logged(playerid) || !gEntered[playerid] ||
       gFamilyInvite[playerid][fUntil]<=gettime() || gFamilyInvite[playerid][fAccount]!=gA[playerid][aID] ||
       gFamilyInvite[playerid][fEpoch]!=gAuthEpoch[playerid])return false;
    new issuer=gFamilyInvite[playerid][fLeaderSlot];
    return IsPlayerConnected(issuer) && BVAuth_Logged(issuer) && gEntered[issuer] &&
           gFamilyInvite[playerid][fLeader]==gA[issuer][aID] && gFamilyInvite[playerid][fLeaderEpoch]==gAuthEpoch[issuer];
}

stock bool:BVFamily_OpGMarked(family,&opg) {
    new query[145];
    format(query,sizeof query,"SELECT EXISTS(SELECT 1 FROM family_opg WHERE family_id=%d) AS value",family);
    return BV_Int(query,opg);
}

stock bool:BVFamily_Invite(playerid,target) {
    new now=gettime();
    if(!BVAuth_Logged(playerid) || !gEntered[playerid] || now<gFamilyInviteNext[playerid] || gFamilyInviteSerial>=2000000000 ||
       target<0 || target>=MAX_PLAYERS || target==playerid || !IsPlayerConnected(target) || !BVAuth_Logged(target) || !gEntered[target] ||
       BVFamily_InviteLive(target))return false;
    new family,leader,name[25],otherFamily,otherLeader,otherName[25],opg;
    if(!BVFamily_Get(gA[playerid][aID],family,leader,name,sizeof name) || family<1 || leader!=gA[playerid][aID] ||
       !BVFamily_Get(gA[target][aID],otherFamily,otherLeader,otherName,sizeof otherName) || otherFamily ||
       !BVFamily_OpGMarked(family,opg))return false;
    gFamilyInviteNext[playerid]=now+BV_FAMILY_INVITE_COOLDOWN;
    new ticket=++gFamilyInviteSerial,line[145];
    gFamilyInvite[target][fInviteID]=ticket;gFamilyInvite[target][fFamily]=family;
    gFamilyInvite[target][fAccount]=gA[target][aID];gFamilyInvite[target][fEpoch]=gAuthEpoch[target];
    gFamilyInvite[target][fLeader]=leader;gFamilyInvite[target][fLeaderSlot]=playerid;
    gFamilyInvite[target][fLeaderEpoch]=gAuthEpoch[playerid];gFamilyInvite[target][fUntil]=now+BV_FAMILY_INVITE_SECONDS;
    format(line,sizeof line,"%s «%s» приглашает (90 с). Меню /family. Команды: /family accept %d или /family decline %d.",
        opg ? "ОПГ":"Семья",name,ticket,ticket);
    SendClientMessage(target,COLOR_INFO,line);return true;
}

stock bool:BVFamily_Answer(playerid,ticket,bool:accept) {
    if(ticket<1 || gFamilyInvite[playerid][fInviteID]!=ticket)return false;
    new bool:live=BVFamily_InviteLive(playerid),family=gFamilyInvite[playerid][fFamily],leader=gFamilyInvite[playerid][fLeader];
    gFamilyInvite[playerid][fInviteID]=0;
    if(!live)return false;
    if(!accept)return true;
    new account=gA[playerid][aID],query[400];
    if(!BV_Begin())return false;
    format(query,sizeof query,"INSERT OR IGNORE INTO family_members(account_id,family_id,joined_at) SELECT %d,id,%d FROM families WHERE id=%d AND leader_account_id=%d",account,gettime(),family,leader);
    if(!BVFamily_Changed(query) || !BV_Audit(account,"family_joined") || !BV_Commit()){BV_Rollback();return false;}
    BVChat_SetFamily(playerid,family);
    return true;
}

stock bool:BVFamily_Leave(playerid) {
    if(!BVAuth_Logged(playerid) || !BV_Begin())return false;
    new query[280],account=gA[playerid][aID];
    format(query,sizeof query,"DELETE FROM family_members WHERE account_id=%d AND family_id IN(SELECT id FROM families WHERE leader_account_id<>%d)",account,account);
    if(!BVFamily_Changed(query) || !BV_Audit(account,"family_left") || !BV_Commit()){BV_Rollback();return false;}
    BVCF_Reset(playerid);BVChat_SetFamily(playerid,0);
    return true;
}

stock bool:BVFamily_Transfer(playerid,target) {
    if(!BVAuth_Logged(playerid) || target<0 || target>=MAX_PLAYERS || target==playerid ||
       !IsPlayerConnected(target) || !BVAuth_Logged(target) || !gEntered[target] || !BV_Begin())return false;
    new account=gA[playerid][aID],other=gA[target][aID],query[350];
    format(query,sizeof query,"UPDATE families SET leader_account_id=%d WHERE leader_account_id=%d AND id IN(SELECT family_id FROM family_members WHERE account_id=%d)",other,account,other);
    if(!BVFamily_Changed(query) || !BV_Audit(account,"family_leader_passed") || !BV_Audit(other,"family_leader_received") ||
       !BV_Commit()){BV_Rollback();return false;}
    // Previously issued tickets and open composer cannot revive if leadership later comes back.
    BVCF_Reset(playerid);BVCF_Reset(target);
    gFamilySend[playerid][fsUntil]=0;
    for(new id=0;id<MAX_PLAYERS;id++)if(gFamilyInvite[id][fInviteID] && gFamilyInvite[id][fLeader]==account)gFamilyInvite[id][fInviteID]=0;
    SendClientMessage(target,COLOR_INFO,"Вы теперь лидер семьи. /family");return true;
}

stock bool:BVFamily_Disband(playerid) {
    if(!BVAuth_Logged(playerid) || !BV_Begin())return false;
    new account=gA[playerid][aID],query[350];
    format(query,sizeof query,"DELETE FROM families WHERE leader_account_id=%d AND NOT EXISTS(SELECT 1 FROM family_members m WHERE m.family_id=families.id AND m.account_id<>%d)",account,account);
    if(!BVFamily_Changed(query) || !BV_Audit(account,"family_disbanded") || !BV_Commit()){BV_Rollback();return false;}
    BVCF_Reset(playerid);BVChat_SetFamily(playerid,0);gFamilySend[playerid][fsUntil]=0;
    for(new id=0;id<MAX_PLAYERS;id++)if(gFamilyInvite[id][fInviteID] && gFamilyInvite[id][fLeader]==account)gFamilyInvite[id][fInviteID]=0;
    return true;
}

// Resolve by the viewer's persisted membership, never by a user-supplied family ID.
// Returns zero for no access, negative for a storage error, or the visible row count.
stock BVFamily_RosterBody(playerid,expected,&page,&pages,&id,body[],size) {
    id=0;pages=0;body[0]=0;
    if(!BVAuth_Logged(playerid) || !gEntered[playerid])return 0;
    new account=gA[playerid][aID],leader,familyName[25],query[580],count;
    if(!BVFamily_Get(account,id,leader,familyName,sizeof familyName))return -1;
    if(id<1 || (expected>0 && id!=expected))return 0;
    format(query,sizeof query,"SELECT count(*) AS value FROM family_members WHERE family_id=%d",id);
    if(!BV_Int(query,count) || count<1)return -1;
    pages=1+(count-1)/BV_FAMILY_ROSTER_ROWS;
    if(page<1)page=1;
    if(page>pages)page=pages;
    format(query,sizeof query,"SELECT m.account_id,c.account_id AS coordinator,CASE WHEN a.rus_enabled=1 THEN a.rus_hex ELSE '' END AS public_name_hex FROM family_members m JOIN accounts a ON a.id=m.account_id JOIN family_members v ON v.account_id=%d AND v.family_id=m.family_id LEFT JOIN family_opg_coordinators c ON c.family_id=m.family_id AND c.account_id=m.account_id WHERE m.family_id=%d ORDER BY m.account_id LIMIT %d OFFSET %d",account,id,BV_FAMILY_ROSTER_ROWS,(page-1)*BV_FAMILY_ROSTER_ROWS);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return -1;
    new rows=BVDB_Rows(r);
    if(rows<1 || rows>BV_FAMILY_ROSTER_ROWS){BVDB_Free(r);return -1;}
    format(body,size,"%s · участников: %d\nСтраница %d/%d · лидер #%d\n\n",familyName,count,page,pages,leader);
    new name[25],hex[49],line[94];
    for(new i=0;i<rows;i++){
        new member=BVDB_Int(r,"account_id"),slot=BV2_Online(member);
        new bool:online=slot!=INVALID_PLAYER_ID && gEntered[slot];
        name[0]=0;
        if(online)BVName_GetDisplay(slot,name,sizeof name);
        else {
            BVDB_String(r,"public_name_hex",hex,sizeof hex);
            if(!BV_Unhex(hex,name,sizeof name))name[0]=0;
        }
        if(!BVName_Valid(name))format(name,sizeof name,"Игрок");
        format(line,sizeof line,"#%d · %s · %s%s\n",member,name,online ? "Онлайн":"Офлайн",member==leader ? " · лидер":BVDB_Int(r,"coordinator") ? " · координатор":"");
        strcat(body,line,size);
        BVDB_Next(r);
    }
    BVDB_Free(r);return rows;
}
stock bool:BVFamily_Roster(playerid,page=1,expected=0) {
    new id,pages,body[650];
    new rows=BVFamily_RosterBody(playerid,expected,page,pages,id,body,sizeof body);
    if(rows<1){
        SendClientMessage(playerid,COLOR_INFO,rows<0 ? "Состав семьи временно недоступен.":"Состав доступен только участникам этой семьи.");
        return false;
    }
    gFamilyRosterPage[playerid]=page;gFamilyRosterPages[playerid]=pages;
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV_FAMILY_ROSTER_PAGE,id),DIALOG_STYLE_MSGBOX,
        "Состав семьи",body,page<pages ? "Далее":"К семье",page>1 ? "Назад":pages>1 ? "К семье":"Закрыть");
    return true;
}
stock bool:BVFamily_Respond(playerid,ticket,bool:accept) {
    new bool:ok=BVFamily_Answer(playerid,ticket,accept);
    SendClientMessage(playerid,COLOR_INFO,ok ? (accept ? "Вы вступили в семью. /family":"Приглашение отклонено."):"Приглашение недействительно или истекло. /family");
    return ok;
}
stock bool:BVFamily_InviteMenu(playerid) {
    if(!BVFamily_InviteLive(playerid))return false;
    new ticket=gFamilyInvite[playerid][fInviteID],query[225],hex[49],name[25],key[49],title[65];
    format(query,sizeof query,"SELECT name_hex,EXISTS(SELECT 1 FROM family_opg WHERE family_id=f.id) AS opg FROM families f WHERE id=%d AND leader_account_id=%d",gFamilyInvite[playerid][fFamily],gFamilyInvite[playerid][fLeader]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)!=1){BVDB_Free(r);return false;}
    BVDB_String(r,"name_hex",hex,sizeof hex);new opg=BVDB_Int(r,"opg");BVDB_Free(r);
    if(!BV_Unhex(hex,name,sizeof name) || !BVFamily_Name(name,key,sizeof key))return false;
    format(title,sizeof title,opg ? "Приглашение в ОПГ · %s":"Приглашение · %s",name);
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV_FAMILY_INVITE_CHOICE,ticket),DIALOG_STYLE_LIST,title,
        "Принять приглашение\nОтклонить приглашение","Выбрать","Закрыть");
    return true;
}
stock bool:BVFamily_CurrentLeader(playerid,expected) {
    if(expected<1 || !IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || !gEntered[playerid] ||
        gA[playerid][aSession]<1)return false;
    new family,leader,name[25],account=gA[playerid][aID];
    return BVFamily_Get(account,family,leader,name,sizeof name) && family==expected && leader==account;
}
stock BVFamily_SendInvite(playerid,target) {
    SendClientMessage(playerid,COLOR_INFO,BVFamily_Invite(playerid,target) ? "Приглашение отправлено." :
        "Приглашение недоступно: проверьте лидерство, ID игрока и повторите через несколько секунд.");
}
stock BVFamily_InviteInput(playerid,family) {
    if(!BVFamily_CurrentLeader(playerid,family))return;
    gFamilySend[playerid][fsAccount]=gA[playerid][aID];gFamilySend[playerid][fsSession]=gA[playerid][aSession];
    gFamilySend[playerid][fsEpoch]=gAuthEpoch[playerid];gFamilySend[playerid][fsUntil]=gettime()+BV_FAMILY_INVITE_INPUT_SECONDS;
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV_FAMILY_INVITE_INPUT,family),DIALOG_STYLE_INPUT,
        "Пригласить в семью","Введите онлайн-ID игрока. Это номер в списке игроков, не ID аккаунта. Игрок должен быть онлайн и без семьи.",
        "Пригласить","Назад");
}
stock BVFamily_Dialog(playerid,action,target,response,listitem,const input[]) {
    if(action==BV_FAMILY_LEADER_MENU){
        if(!response)return 1;
        if(listitem==0)BVFamily_Roster(playerid,1,target);
        else if(listitem==1)BVFamily_InviteInput(playerid,target);
        else if(listitem==3 && BVFamily_CurrentLeader(playerid,target))BVCF_Menu(playerid);
        else if(listitem==2 && BVFamily_CurrentLeader(playerid,target)){
            ShowPlayerDialog(playerid,BV4_DialogID(playerid,0),DIALOG_STYLE_MSGBOX,"Команды семьи",
                "/family invite ID — пригласить\n/family transfer ID — передать лидерство участнику онлайн\n/family disband confirm — распустить, если вы остались один\n/fam Текст — семейный чат\n/fwar — семейные войны; /fwar history — результаты",
                "Закрыть","");
        }
        return 1;
    }
    if(action==BV_FAMILY_INVITE_INPUT){
        new bool:valid=gettime()<gFamilySend[playerid][fsUntil] && gFamilySend[playerid][fsAccount]==gA[playerid][aID] &&
            gFamilySend[playerid][fsSession]==gA[playerid][aSession] && gFamilySend[playerid][fsEpoch]==gAuthEpoch[playerid] &&
            BVFamily_CurrentLeader(playerid,target);
        gFamilySend[playerid][fsUntil]=0;
        if(!valid)return 1;
        if(!response){BVFamily_Menu(playerid);return 1;}
        new id;
        if(!BV2_Number(input,id) || id>=MAX_PLAYERS){
            SendClientMessage(playerid,COLOR_INFO,"Введите только онлайн-ID игрока из списка игроков.");
            BVFamily_InviteInput(playerid,target);
            return 1;
        }
        BVFamily_SendInvite(playerid,id);BVFamily_Menu(playerid);
        return 1;
    }
    if(action==BV_FAMILY_INVITE_CHOICE){
        // The menu stores the exact ticket displayed; an old dialog cannot consume a replacement.
        if(response && (listitem==0 || listitem==1)){
            if(BVFamily_Respond(playerid,target,listitem==0) && listitem==0)BVFamily_Menu(playerid);
        }
        return 1;
    }
    if(action==BV_FAMILY_ROSTER_OPEN){
        if(response)BVFamily_Roster(playerid,1,target);
        return 1;
    }
    if(action!=BV_FAMILY_ROSTER_PAGE)return 0;
    new page=gFamilyRosterPage[playerid],pages=gFamilyRosterPages[playerid];
    if(response && page<pages)BVFamily_Roster(playerid,page+1,target);
    else if(!response && page>1)BVFamily_Roster(playerid,page-1,target);
    else if((response || pages>1) && BVAuth_Logged(playerid) && gEntered[playerid])BVFamily_Menu(playerid);
    return 1;
}

stock BVFamily_Menu(playerid) {
    new id,leader,name[25],body[650],query[120],count,title[65];
    if(!BVFamily_Get(gA[playerid][aID],id,leader,name,sizeof name)){
        SendClientMessage(playerid,COLOR_INFO,"Данные семьи временно недоступны.");return;
    }
    if(id==0){
        if(BVFamily_InviteMenu(playerid))return;
        if(BVFamily_InviteLive(playerid)){
            new ticket=gFamilyInvite[playerid][fInviteID];
            format(body,sizeof body,"У вас есть приглашение.\n/family accept %d — вступить\n/family decline %d — отказаться\n\n/family create Название — создать семью",ticket,ticket);
        }
        else format(body,sizeof body,"Вы не состоите в семье.\n/family create Название — создать семью бесплатно.\nНазвание: 3–24 символа, русские или латинские буквы, цифры, одиночные пробелы или дефисы.");
    }
    else {
        format(query,sizeof query,"SELECT count(*) AS value FROM family_members WHERE family_id=%d",id);
        if(!BV_Int(query,count)){SendClientMessage(playerid,COLOR_INFO,"Данные семьи временно недоступны.");return;}
        if(leader==gA[playerid][aID]){
            format(title,sizeof title,"Семья · %s",name);
            format(body,sizeof body,"Лидер · участников: %d\nУчастники\nПригласить игрока\nКоманды семьи\nСемейная доставка",count);
            ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV_FAMILY_LEADER_MENU,id),DIALOG_STYLE_TABLIST_HEADERS,title,
                body,"Выбрать","Закрыть");
            return;
        }
        else format(body,sizeof body,"%s\nВы участник · участников: %d\n/family leave — выйти из семьи",name,count);
    }
    if(id>0)strcat(body,"\n\n/fam Текст — семейный чат\n/fwar — семейные войны\n/fcontract — совместная доставка",sizeof body);
    if(id>0)ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV_FAMILY_ROSTER_OPEN,id),DIALOG_STYLE_MSGBOX,"Семья",body,"Участники","Закрыть");
    else ShowPlayerDialog(playerid,BV4_DialogID(playerid,0),DIALOG_STYLE_MSGBOX,"Семья",body,"Закрыть","");
}

stock BVFamily_OpGMenu(playerid) {
    new id,leader,name[25],body[600],opg;
    if(!BVFamily_Get(gA[playerid][aID],id,leader,name,sizeof name)){
        SendClientMessage(playerid,COLOR_INFO,"Данные группы временно недоступны.");return;
    }
    if(id>0 && !BVFamily_OpGMarked(id,opg)){
        SendClientMessage(playerid,COLOR_INFO,"Данные группы временно недоступны.");return;
    }
    if(!opg){
        if(id>0)format(body,sizeof body,"У вас уже есть семья. Одновременно можно состоять только в одной семье или ролевой группе.\n/family — управление своей семьёй.");
        else format(body,sizeof body,"Вы не состоите в ОПГ.\n/opg create Название — создать вымышленную ролевую группу.\n/family — принять или отклонить приглашение.");
        ShowPlayerDialog(playerid,BV4_DialogID(playerid,0),DIALOG_STYLE_MSGBOX,"ОПГ · ролевая группа",body,"Закрыть","");
        return;
    }
    new role,notice[101];
    if(!BVOPG_Role(id,gA[playerid][aID],role) || role==BV_OPG_NONE || !BVOPG_GetNotice(playerid,id,notice,sizeof notice)){
        SendClientMessage(playerid,COLOR_INFO,"Данные группы временно недоступны.");return;
    }
    format(body,sizeof body,"%s\nВаша роль: %s\n\nДоска группы\n%s\n\n/family — приглашения и членство\n/fam Текст — приватный чат",
        name,role==BV_OPG_LEADER ? "лидер" : role==BV_OPG_COORDINATOR ? "координатор" : "участник",notice[0] ? notice : "Нет объявления.");
    if(role>=BV_OPG_COORDINATOR)strcat(body,"\n/opg notice Текст — обновить доску\n/opg notice clear — очистить",sizeof body);
    if(role==BV_OPG_LEADER)strcat(body,"\n/opg appoint ID — назначить координатора\n/opg revoke ID — снять роль",sizeof body);
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV_FAMILY_ROSTER_OPEN,id),DIALOG_STYLE_MSGBOX,
        "ОПГ · ролевая группа",body,"Участники","Закрыть");
}
stock BVFamily_Command(playerid,const cmd[]) {
    new pos,head[12],action[12],argument[15],number;
    if(!BV2_Word(cmd,pos,head,sizeof head))return 0;
    new bool:opg=!strcmp(head,"/opg",true);
    if(!opg && strcmp(head,"/family",true))return 0;
    if(!BVAuth_Logged(playerid) || !gEntered[playerid])return 1;
    if(opg){
        if(!cmd[pos])BVFamily_OpGMenu(playerid);
        else if(BV2_Word(cmd,pos,action,sizeof action)){
            if(!strcmp(action,"create",true)){
                if(BVFamily_Create(playerid,cmd[pos],true))BVFamily_OpGMenu(playerid);
                else SendClientMessage(playerid,COLOR_INFO,"Группа не создана. Проверьте название и своё членство. /opg");
            }else if(!BVOPG_AdminCommand(playerid,action,cmd,pos))BVFamily_OpGMenu(playerid);
        }
        return 1;
    }
    if(!cmd[pos]){BVFamily_Menu(playerid);return 1;}
    if(!BV2_Word(cmd,pos,action,sizeof action)){BVFamily_Menu(playerid);return 1;}
    if(!strcmp(action,"members",true)){
        number=1;
        if(cmd[pos] && (!BV2_Word(cmd,pos,argument,sizeof argument) || cmd[pos] || !BV2_Number(argument,number) || number<1))
            SendClientMessage(playerid,COLOR_INFO,"/family members [номер страницы от 1].");
        else BVFamily_Roster(playerid,number);
        return 1;
    }
    if(!strcmp(action,"create",true))
        SendClientMessage(playerid,COLOR_INFO,BVFamily_Create(playerid,cmd[pos]) ? "Семья создана. /family":"Не удалось создать семью: проверьте имя, доступность названия и своё членство. /family");
    else if(!strcmp(action,"invite",true) && BV2_Word(cmd,pos,argument,sizeof argument) && !cmd[pos] && BV2_Number(argument,number))
        BVFamily_SendInvite(playerid,number);
    else if((!strcmp(action,"accept",true) || !strcmp(action,"decline",true)) && BV2_Word(cmd,pos,argument,sizeof argument) && !cmd[pos] && BV2_Number(argument,number)){
        new bool:accepted=!strcmp(action,"accept",true);
        BVFamily_Respond(playerid,number,accepted);
    }
    else if(!strcmp(action,"leave",true) && !cmd[pos])
        SendClientMessage(playerid,COLOR_INFO,BVFamily_Leave(playerid) ? "Вы вышли из семьи.":"Лидер сначала передаёт лидерство либо распускает семью, если остался один. /family");
    else if(!strcmp(action,"transfer",true) && BV2_Word(cmd,pos,argument,sizeof argument) && !cmd[pos] && BV2_Number(argument,number))
        SendClientMessage(playerid,COLOR_INFO,BVFamily_Transfer(playerid,number) ? "Лидерство передано.":"Передать лидерство можно только участнику своей семьи онлайн.");
    else if(!strcmp(action,"disband",true) && !strcmp(cmd[pos],"confirm",true))
        SendClientMessage(playerid,COLOR_INFO,BVFamily_Disband(playerid) ? "Семья распущена.":"Распустить семью может только лидер, если он единственный участник.");
    else BVFamily_Menu(playerid);
    return 1;
}
