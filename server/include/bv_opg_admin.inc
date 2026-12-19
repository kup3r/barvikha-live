// Administration for fictional roleplay groups. No combat, economy, or game-wide privileges.
enum {BV_OPG_NONE,BV_OPG_MEMBER,BV_OPG_COORDINATOR,BV_OPG_LEADER}

stock bool:BVOPG_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS family_opg_coordinators(family_id INTEGER NOT NULL REFERENCES family_opg(family_id) ON DELETE CASCADE,account_id INTEGER NOT NULL,PRIMARY KEY(family_id,account_id),FOREIGN KEY(family_id,account_id) REFERENCES family_members(family_id,account_id) ON DELETE CASCADE)") &&
           BV_SQL("CREATE TABLE IF NOT EXISTS family_opg_notices(family_id INTEGER PRIMARY KEY REFERENCES family_opg(family_id) ON DELETE CASCADE,notice_hex TEXT NOT NULL CHECK(length(notice_hex) BETWEEN 2 AND 200),updated_at INTEGER NOT NULL)") &&
           BV_SQL("CREATE TRIGGER IF NOT EXISTS family_opg_promote AFTER UPDATE OF leader_account_id ON families BEGIN DELETE FROM family_opg_coordinators WHERE family_id=NEW.id AND account_id=NEW.leader_account_id; END");
}
stock bool:BVOPG_Role(family,account,&role) {
    role=BV_OPG_NONE;
    new query[640];
    format(query,sizeof query,"SELECT COALESCE((SELECT CASE WHEN f.leader_account_id=m.account_id THEN %d WHEN c.account_id IS NOT NULL THEN %d ELSE %d END FROM family_opg o JOIN families f ON f.id=o.family_id JOIN family_members m ON m.family_id=o.family_id LEFT JOIN family_opg_coordinators c ON c.family_id=m.family_id AND c.account_id=m.account_id WHERE o.family_id=%d AND m.account_id=%d),0) AS value",BV_OPG_LEADER,BV_OPG_COORDINATOR,BV_OPG_MEMBER,family,account);
    return BV_Int(query,role);
}
stock bool:BVOPG_MemberContext(playerid,&family,&role) {
    new leader,name[25];
    return IsPlayerConnected(playerid) && BVAuth_Logged(playerid) && gEntered[playerid] &&
           BVFamily_Get(gA[playerid][aID],family,leader,name,sizeof name) && family>0 &&
           BVOPG_Role(family,gA[playerid][aID],role) && role>BV_OPG_NONE;
}
stock bool:BVOPG_SetCoordinator(playerid,member,bool:appoint) {
    if(!IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || !gEntered[playerid] || member<1 || member==gA[playerid][aID] || !BV_Begin())return false;
    new family,role,query[360],detail[56];
    if(!BVOPG_MemberContext(playerid,family,role) || role!=BV_OPG_LEADER){BV_Rollback();return false;}
    if(appoint)format(query,sizeof query,"INSERT OR IGNORE INTO family_opg_coordinators(family_id,account_id) SELECT family_id,account_id FROM family_members WHERE family_id=%d AND account_id=%d",family,member);
    else format(query,sizeof query,"DELETE FROM family_opg_coordinators WHERE family_id=%d AND account_id=%d",family,member);
    format(detail,sizeof detail,"group:%d member:%d",family,member);
    if(!BVFamily_Changed(query) || !BV_Audit(gA[playerid][aID],appoint ? "opg_coordinator_appointed":"opg_coordinator_revoked",detail) ||
       !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVOPG_NoticeHex(const text[],hex[],size) {
    new length=strlen(text),line[101],bool:nonblank;
    if(length<1 || length>=sizeof line)return false;
    for(new i=0;i<length;i++){
        new c=text[i];
        if(c<32 || c==127 || c==152 || c>255)return false;
        if(c!=' ' && c!=160)nonblank=true;
        line[i]=c=='{' ? '(' : c=='}' ? ')' : c=='~' ? '-' : c;
    }
    return nonblank && BV_Hex(line,hex,size);
}
stock bool:BVOPG_SetNotice(playerid,const text[],bool:clear) {
    new hex[201];
    if(!IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || !gEntered[playerid])return false;
    if((!clear && !BVOPG_NoticeHex(text,hex,sizeof hex)) || !BV_Begin())return false;
    new family,role,query[480],detail[40];
    if(!BVOPG_MemberContext(playerid,family,role) || role<BV_OPG_COORDINATOR){BV_Rollback();return false;}
    if(clear)format(query,sizeof query,"DELETE FROM family_opg_notices WHERE family_id=%d",family);
    else format(query,sizeof query,"INSERT INTO family_opg_notices(family_id,notice_hex,updated_at) VALUES(%d,'%s',%d) ON CONFLICT(family_id) DO UPDATE SET notice_hex=excluded.notice_hex,updated_at=excluded.updated_at WHERE notice_hex<>excluded.notice_hex",family,hex,gettime());
    format(detail,sizeof detail,"group:%d",family);
    if(!BVFamily_Changed(query) || !BV_Audit(gA[playerid][aID],clear ? "opg_notice_cleared":"opg_notice_written",detail) ||
       !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVOPG_GetNotice(playerid,expected,text[],size) {
    text[0]=0;
    new family,role,query[145],hex[201];
    if(!BVOPG_MemberContext(playerid,family,role) || family!=expected)return false;
    format(query,sizeof query,"SELECT notice_hex FROM family_opg_notices WHERE family_id=%d",family);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    new bool:found=BVDB_Rows(r)>0;
    if(found)BVDB_String(r,"notice_hex",hex,sizeof hex);
    BVDB_Free(r);return !found || BV_Unhex(hex,text,size);
}
stock BVOPG_AdminCommand(playerid,const action[],const cmd[],pos) {
    if(!strcmp(action,"notice",true) && cmd[pos]){
        new bool:clear=!strcmp(cmd[pos],"clear",true);
        SendClientMessage(playerid,COLOR_INFO,BVOPG_SetNotice(playerid,cmd[pos],clear) ?
            "Доска группы обновлена. /opg":"Доска не изменена: нужны права лидера или координатора, новый текст до 100 символов либо /opg notice clear.");
        return 1;
    }
    new appoint=!strcmp(action,"appoint",true);
    if(appoint || !strcmp(action,"revoke",true)){
        new word[15],member;
        new bool:ok=BV2_Word(cmd,pos,word,sizeof word) && !cmd[pos] && BV2_Number(word,member) && member>0 &&
            BVOPG_SetCoordinator(playerid,member,bool:appoint);
        SendClientMessage(playerid,COLOR_INFO,ok ? "Роль участника изменена. /opg":"Роль не изменена: нужно лидерство ОПГ и ID аккаунта другого участника по списку /opg.");
        return 1;
    }
    return 0;
}
