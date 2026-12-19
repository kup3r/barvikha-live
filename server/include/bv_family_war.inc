// Consensual in-game territory rounds. No cash, inventory, combat or world changes.
#define BV_WAR_OFFER_SECONDS (60)
#define BV_WAR_ROUND_SECONDS (300)
#define BV_WAR_HOLD_SECONDS (15)
#define BV_WAR_DIALOG (7000)
#define BV_WAR_DIALOG_COUNT (200)

enum BV_WAR_STATE {
    wFirst,wSecond,wFirstLeader,wSecondLeader,wMarker,wOfferUntil,wTicket,wEnd,
    wFirstScore,wSecondScore,wHolder,wHoldUntil,wLastTick
}
new gWar[BV_WAR_STATE],gWarSide[MAX_PLAYERS],gWarAccount[MAX_PLAYERS],gWarEpoch[MAX_PLAYERS];
new gWarArena,gWarStatus[220],gWarTicket,gWarNextOffer[MAX_PLAYERS];
enum BV_WAR_MENU {wmDialog,wmTicket,wmAccount,wmSession,wmEpoch,wmEnd,wmJoined,wmDeadline}
new gWarMenu[MAX_PLAYERS][BV_WAR_MENU],gWarMenuSerial[MAX_PLAYERS];

// Stable family IDs are snapshots. Do not block disbanding or depend on
// ephemeral tickets, account IDs, map markers or participant details.
public bool:BVWar_MigrateHistory() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS family_war_results(id INTEGER PRIMARY KEY AUTOINCREMENT,first_family INTEGER NOT NULL CHECK(first_family>0),second_family INTEGER NOT NULL CHECK(second_family>0),first_score INTEGER NOT NULL CHECK(first_score BETWEEN 0 AND 3),second_score INTEGER NOT NULL CHECK(second_score BETWEEN 0 AND 3),finished_at INTEGER NOT NULL CHECK(finished_at>0),CHECK(first_family<>second_family),CHECK(first_score<3 OR second_score<3))") &&
           BV_SQL("CREATE INDEX IF NOT EXISTS family_war_results_first ON family_war_results(first_family,finished_at DESC,id DESC)") &&
           BV_SQL("CREATE INDEX IF NOT EXISTS family_war_results_second ON family_war_results(second_family,finished_at DESC,id DESC)");
}
stock bool:BVWar_RecordResult(now) {
    if(!gWar[wEnd] || now<=0 || !BV_Begin())return false;
    new query[310],changed;
    format(query,sizeof query,"INSERT INTO family_war_results(first_family,second_family,first_score,second_score,finished_at) VALUES(%d,%d,%d,%d,%d)",
        gWar[wFirst],gWar[wSecond],gWar[wFirstScore],gWar[wSecondScore],now);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Commit()){
        BV_Rollback();return false;
    }
    return true;
}

stock BVWar_ResetPlayer(playerid) {
    gWarMenu[playerid][wmDialog]=0;
    gWarSide[playerid]=0;gWarAccount[playerid]=0;gWarEpoch[playerid]=0;
    if(gWar[wHolder]==playerid+1){gWar[wHolder]=0;gWar[wHoldUntil]=0;}
}
stock BVWar_Clear() {
    for(new i=0;i<sizeof gWar;i++)gWar[BV_WAR_STATE:i]=0;
    for(new i=0;i<MAX_PLAYERS;i++)BVWar_ResetPlayer(i);
}
stock bool:BVWar_Player(playerid) {
    return playerid>=0 && playerid<MAX_PLAYERS && IsPlayerConnected(playerid) &&
        BVAuth_Logged(playerid) && gEntered[playerid] && gA[playerid][aSession]>0;
}
stock bool:BVWar_Arena(id,row[BV_MARKER_ROW]) {
    return id>=BV_MARKER_FIRST && BVMarker_FindRow(id,row) && row[mkKind]==BV_MARKER_ARENA && row[mkStatus]==BV_MARKER_PUBLISHED;
}
stock BVWar_Family(playerid,&leader) {
    new id,name[25];leader=0;
    if(BVWar_Player(playerid) && BVFamily_Get(gA[playerid][aID],id,leader,name,sizeof name))return id;
    return 0;
}
stock BVWar_Side(playerid) {
    if(playerid<0 || playerid>=MAX_PLAYERS || !gWar[wEnd] || !BVWar_Player(playerid) || !gWarSide[playerid] ||
       gWarAccount[playerid]!=gA[playerid][aID] || gWarEpoch[playerid]!=gAuthEpoch[playerid])return 0;
    new side=gWarSide[playerid],leader,id=BVWar_Family(playerid,leader);
    if(id!=(side==1 ? gWar[wFirst] : gWar[wSecond])){BVWar_ResetPlayer(playerid);return 0;}
    return side;
}
stock bool:BVWar_Near(playerid,const row[BV_MARKER_ROW],now) {
    new age=now-gLastPacket[playerid];
    return gSpawned[playerid] && gA[playerid][aHealth]>0.0 && !gStaffFrozen[playerid] &&
        age>=0 && age<=3 && GetPlayerState(playerid)==PLAYER_STATE_ONFOOT &&
        GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0 &&
        IsPlayerInRangeOfPoint(playerid,18.0,row[mkX],row[mkY],row[mkZ]);
}
stock BVWar_Tell(const line[]) {
    for(new i=0;i<MAX_PLAYERS;i++)if(BVWar_Side(i))SendClientMessage(i,COLOR_INFO,line);
}
stock BVWar_Finish(const reason[],bool:completed,now) {
    if(!gWar[wEnd])return;
    new detail[45];
    if(!completed)format(detail,sizeof detail,"Без результата");
    else if(gWar[wFirstScore]==gWar[wSecondScore])format(detail,sizeof detail,"Ничья");
    else format(detail,sizeof detail,"Победа семьи #%d",gWar[wFirstScore]>gWar[wSecondScore] ? gWar[wFirst] : gWar[wSecond]);
    format(gWarStatus,sizeof gWarStatus,"%s · #%d %d:%d #%d · %s",reason,gWar[wFirst],gWar[wFirstScore],gWar[wSecondScore],gWar[wSecond],detail);
    new bool:saved=!completed || BVWar_RecordResult(now);
    BVWar_Tell(gWarStatus);
    if(!saved){
        BVWar_Tell("История недоступна: результат этого раунда не сохранён.");
        print("[Barviha] A completed family round could not be written to history.");
    }
    BVWar_Clear();
}
public BVWar_Pulse(now) {
    if(!gWar[wFirst])return;
    if(!gWar[wEnd]){
        new pending[BV_MARKER_ROW];
        if(now>=gWar[wOfferUntil] || !BVWar_Arena(gWar[wMarker],pending))BVWar_Clear();
        return;
    }
    new row[BV_MARKER_ROW];
    if(!BVWar_Arena(gWar[wMarker],row)){BVWar_Finish("Раунд отменён: точка снята с карты",false,now);return;}
    if(now>=gWar[wEnd] || gWar[wFirstScore]>=3 || gWar[wSecondScore]>=3){BVWar_Finish("Раунд завершён",true,now);return;}
    if(!gWar[wHolder])return;
    new playerid=gWar[wHolder]-1,side=BVWar_Side(playerid);
    if(!side || !BVWar_Near(playerid,row,now) || now<gWar[wLastTick] || now-gWar[wLastTick]>2){
        gWar[wHolder]=0;gWar[wHoldUntil]=0;return;
    }
    new bool:opponent;
    for(new i=0;i<MAX_PLAYERS;i++)if(gWarSide[i] && BVWar_Side(i)==3-side){
        opponent=true;
        if(BVWar_Near(i,row,now)){BVWar_Tell("Захват сорван соперником на точке.");gWar[wHolder]=0;gWar[wHoldUntil]=0;return;}
    }
    if(!opponent){gWar[wHolder]=0;gWar[wHoldUntil]=0;return;}
    gWar[wLastTick]=now;
    if(now>=gWar[wHoldUntil]){
        if(side==1)gWar[wFirstScore]++;else gWar[wSecondScore]++;
        gWar[wHolder]=0;gWar[wHoldUntil]=0;
        new line[100];format(line,sizeof line,"Точка захвачена. Счёт %d:%d.",gWar[wFirstScore],gWar[wSecondScore]);BVWar_Tell(line);
        if(gWar[wFirstScore]>=3 || gWar[wSecondScore]>=3)BVWar_Finish("Раунд завершён",true,now);
    }
}
stock bool:BVWar_Challenge(playerid,target,now) {
    new leader,otherLeader,id=BVWar_Family(playerid,leader),other=BVWar_Family(target,otherLeader),row[BV_MARKER_ROW];
    if(gWar[wFirst] || now<gWarNextOffer[playerid] || gWarTicket>=2000000000 || !id || !other || id==other || leader!=gA[playerid][aID] || otherLeader!=gA[target][aID] ||
       !BVWar_Arena(gWarArena,row))return false;
    gWar[wFirst]=id;gWar[wSecond]=other;gWar[wFirstLeader]=leader;gWar[wSecondLeader]=otherLeader;
    gWar[wMarker]=gWarArena;gWar[wOfferUntil]=now+BV_WAR_OFFER_SECONDS;
    gWar[wTicket]=++gWarTicket;gWarNextOffer[playerid]=now+20;
    new line[140];format(line,sizeof line,"Семья #%d зовёт на захват точки. /fwar — открыть вызов. /fwar accept %d (60 сек.)",id,gWar[wTicket]);
    SendClientMessage(target,COLOR_INFO,line);return true;
}
stock bool:BVWar_Answer(playerid,expected,bool:accept,now) {
    new leader,id=BVWar_Family(playerid,leader),row[BV_MARKER_ROW],firstLeaderNow;
    if(!gWar[wFirst] || gWar[wTicket]!=expected || gWar[wEnd] || now>=gWar[wOfferUntil] ||
       id!=gWar[wSecond] || leader!=gA[playerid][aID] || leader!=gWar[wSecondLeader])return false;
    if(!accept){BVWar_Clear();return true;}
    new query[128];format(query,sizeof query,"SELECT leader_account_id AS value FROM families WHERE id=%d",gWar[wFirst]);
    if(!BV_Int(query,firstLeaderNow) || firstLeaderNow!=gWar[wFirstLeader] || !BVWar_Arena(gWar[wMarker],row)){BVWar_Clear();return false;}
    gWar[wEnd]=now+BV_WAR_ROUND_SECONDS;
    for(new i=0;i<MAX_PLAYERS;i++)if(BVWar_Player(i)){
        new currentLeader,current=BVWar_Family(i,currentLeader);
        if(current==gWar[wFirst] || current==gWar[wSecond])SendClientMessage(i,COLOR_INFO,"Семейный раунд начался. Участвовать: /fwar join; маршрут: /fwar gps.");
    }
    return true;
}
stock BVWar_History(playerid) {
    gWarMenu[playerid][wmDialog]=0;
    new leader,family=BVWar_Family(playerid,leader);
    if(!family){
        SendClientMessage(playerid,COLOR_INFO,"История раундов доступна участникам семьи.");
        return;
    }
    new query[690],body[440],line[82],date[20];
    format(query,sizeof query,"SELECT id,first_family,second_family,first_score,second_score,strftime('%%Y-%%m-%%d %%H:%%M',finished_at,'unixepoch') AS finished_utc FROM (SELECT * FROM (SELECT * FROM family_war_results WHERE first_family=%d ORDER BY finished_at DESC,id DESC LIMIT 5) UNION ALL SELECT * FROM (SELECT * FROM family_war_results WHERE second_family=%d ORDER BY finished_at DESC,id DESC LIMIT 5)) ORDER BY finished_at DESC,id DESC LIMIT 5",family,family);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"История раундов сейчас недоступна.");return;}
    new count=BVDB_Rows(r),bool:first,opponent,ownScore,otherScore;
    if(count)strcat(body,"Последние завершённые раунды (UTC):\n",sizeof body);
    else strcat(body,"У вашей семьи пока нет завершённых раундов в истории.",sizeof body);
    for(new i=0;i<count;i++){
        first=BVDB_Int(r,"first_family")==family;
        opponent=BVDB_Int(r,first ? "second_family" : "first_family");
        ownScore=BVDB_Int(r,first ? "first_score" : "second_score");
        otherScore=BVDB_Int(r,first ? "second_score" : "first_score");
        BVDB_String(r,"finished_utc",date,sizeof date);
        format(line,sizeof line,"#%d · %s · семья #%d · %d:%d\n",BVDB_Int(r,"id"),date,opponent,ownScore,otherScore);
        strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    gWarMenuSerial[playerid]=(gWarMenuSerial[playerid]+1)%BV_WAR_DIALOG_COUNT;
    ShowPlayerDialog(playerid,BV_WAR_DIALOG+gWarMenuSerial[playerid],DIALOG_STYLE_MSGBOX,"История раундов семьи",body,"Закрыть","");
}
stock BVWar_Menu(playerid) {
    gWarMenu[playerid][wmDialog]=0;
    if(!BVWar_Player(playerid))return;
    new now=gettime(),body[440],title[65],leader,family=BVWar_Family(playerid,leader),side,
        bool:live=gWar[wEnd]>now && (family==gWar[wFirst] || family==gWar[wSecond]),
        bool:offer=!gWar[wEnd] && gWar[wFirst]>0 && gWar[wOfferUntil]>now && family==gWar[wSecond] &&
            leader==gA[playerid][aID] && leader==gWar[wSecondLeader];
    gWarMenuSerial[playerid]=(gWarMenuSerial[playerid]+1)%BV_WAR_DIALOG_COUNT;
    new dialog=BV_WAR_DIALOG+gWarMenuSerial[playerid];
    if(!live && !offer){
        format(body,sizeof body,"Захват точки: лидеры обеих семей дают согласие.\n/fwar invite ID — бросить вызов лидеру онлайн.\n/fwar history — последние раунды вашей семьи.");
        ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_MSGBOX,"Семейные войны",body,"Закрыть","");return;
    }
    if(live){
        side=BVWar_Side(playerid);
        format(title,sizeof title,"Семейные войны · %d:%d · %d с",gWar[wFirstScore],gWar[wSecondScore],gWar[wEnd]-now);
        format(body,sizeof body,"%s",side ? "Маршрут к точке\nУдерживать точку 15 секунд\nВыйти из раунда":"Участвовать в раунде");
    }else{
        format(title,sizeof title,"Семейные войны · вызов от #%d",gWar[wFirst]);
        format(body,sizeof body,"Принять вызов\nОтклонить вызов");
    }
    gWarMenu[playerid][wmDialog]=dialog;gWarMenu[playerid][wmTicket]=gWar[wTicket];
    gWarMenu[playerid][wmAccount]=gA[playerid][aID];gWarMenu[playerid][wmSession]=gA[playerid][aSession];
    gWarMenu[playerid][wmEpoch]=gAuthEpoch[playerid];gWarMenu[playerid][wmEnd]=gWar[wEnd];
    gWarMenu[playerid][wmJoined]=side;gWarMenu[playerid][wmDeadline]=live ? gWar[wEnd]:gWar[wOfferUntil];
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_LIST,title,body,"Выбрать","Закрыть");
}
stock BVWar_Command(playerid,const cmd[]) {
    new cursor,head[8],action[12],word[16],value,leader,id,now=gettime(),row[BV_MARKER_ROW],bool:ok;
    if(!BV2_Word(cmd,cursor,head,sizeof head) || strcmp(head,"/fwar",true))return 0;
    if(!BVWar_Player(playerid))return 1;
    new bool:hasAction=BV2_Word(cmd,cursor,action,sizeof action);
    if(hasAction && !strcmp(action,"history",true) && !cmd[cursor]){BVWar_History(playerid);return 1;}
    BVWar_Pulse(now);
    if(!hasAction){BVWar_Menu(playerid);return 1;}
    id=BVWar_Family(playerid,leader);
    if(!strcmp(action,"setarena",true) && BV2_Word(cmd,cursor,word,sizeof word) && !cmd[cursor] && BV2_Number(word,value)){
        if(!gWar[wFirst] && BVStaff_Level(playerid,6) && BVWar_Arena(value,row) &&
           BV_Audit(gA[playerid][aID],"family_war_arena",word)){gWarArena=value;ok=true;}
    }else if(!strcmp(action,"invite",true) && BV2_Word(cmd,cursor,word,sizeof word) && !cmd[cursor] && BV2_Number(word,value)){
        ok=BVWar_Challenge(playerid,value,now);
    }else if((!strcmp(action,"accept",true) || !strcmp(action,"decline",true)) && BV2_Word(cmd,cursor,word,sizeof word) && !cmd[cursor] && BV2_Number(word,value)){
        ok=BVWar_Answer(playerid,value,!strcmp(action,"accept",true),now);
    }else if(!strcmp(action,"cancel",true) && !cmd[cursor] && gWar[wFirst] && !gWar[wEnd] && id==gWar[wFirst] && leader==gA[playerid][aID]){
        BVWar_Clear();ok=true;
    }else if(!strcmp(action,"join",true) && !cmd[cursor] && gWar[wEnd] && (id==gWar[wFirst] || id==gWar[wSecond])){
        BVWar_ResetPlayer(playerid);gWarSide[playerid]=(id==gWar[wFirst] ? 1 : 2);
        gWarAccount[playerid]=gA[playerid][aID];gWarEpoch[playerid]=gAuthEpoch[playerid];ok=true;
    }else if(!strcmp(action,"leave",true) && !cmd[cursor]){
        ok=BVWar_Side(playerid)!=0;BVWar_ResetPlayer(playerid);
    }else if(!strcmp(action,"gps",true) && !cmd[cursor] && BVWar_Side(playerid)){
        BV2_GPS(playerid,gWar[wMarker]);ok=true;
    }else if(!strcmp(action,"capture",true) && !cmd[cursor] && BVWar_Side(playerid) && !gWar[wHolder] &&
            BVWar_Arena(gWar[wMarker],row) && BVWar_Near(playerid,row,now)){
        gWar[wHolder]=playerid+1;gWar[wHoldUntil]=now+BV_WAR_HOLD_SECONDS;gWar[wLastTick]=now;
        BVWar_Pulse(now);ok=gWar[wHolder]==playerid+1;
        if(ok)SendClientMessage(playerid,COLOR_INFO,"Удерживайте точку 15 секунд.");
    }else{BVWar_Menu(playerid);return 1;}
    SendClientMessage(playerid,COLOR_INFO,ok ? "Готово. /fwar":"Действие недоступно. Проверьте права, приглашение и точку. /fwar");return 1;
}

stock BVWar_MenuReply(playerid,dialogid,response,listitem) {
    if(dialogid<BV_WAR_DIALOG || dialogid>=BV_WAR_DIALOG+BV_WAR_DIALOG_COUNT)return 0;
    if(dialogid!=gWarMenu[playerid][wmDialog])return 1;
    gWarMenu[playerid][wmDialog]=0;
    if(!response || !BVWar_Player(playerid))return 1;
    new now=gettime(),ticket=gWarMenu[playerid][wmTicket],side=gWarMenu[playerid][wmJoined],cmd[64];
    if(ticket<1 || ticket!=gWar[wTicket] || gWarMenu[playerid][wmEnd]!=gWar[wEnd] ||
        now>=gWarMenu[playerid][wmDeadline] || gWarMenu[playerid][wmAccount]!=gA[playerid][aID] ||
        gWarMenu[playerid][wmSession]!=gA[playerid][aSession] || gWarMenu[playerid][wmEpoch]!=gAuthEpoch[playerid])return 1;
    if(!gWar[wEnd]){
        if(listitem==0 || listitem==1){
            format(cmd,sizeof cmd,"/fwar %s %d",listitem==0 ? "accept":"decline",ticket);
            BVWar_Command(playerid,cmd);BVWar_Menu(playerid);
        }
    }else if(BVWar_Side(playerid)==side){
        if(!side){
            if(listitem==0){BVWar_Command(playerid,"/fwar join");BVWar_Menu(playerid);}
        }else{
            switch(listitem){
                case 0:BVWar_Command(playerid,"/fwar gps");
                case 1:BVWar_Command(playerid,"/fwar capture");
                case 2:{BVWar_Command(playerid,"/fwar leave");BVWar_Menu(playerid);}
            }
        }
    }
    return 1;
}
