// Quiet, persistent planning board. No join/teleport/prize/broadcast or /mp side effects.
#define BVCAL_BASE (15500)
#define BVCAL_END  (16000)
#define BVCAL_MAX  (8)
enum BVCAL_FORM {calDialog,calScreen,calEvent,calAccount,calSession,calEpoch,calAt,calRows,calGoing}
new gCalForm[MAX_PLAYERS][BVCAL_FORM],gCalIDs[MAX_PLAYERS][BVCAL_MAX],gCalSerial[MAX_PLAYERS],gCalReuse[MAX_PLAYERS];
new bool:gCalReady;
static const gCalNames[][]={"Городская викторина","Встреча автолюбителей","Прогулка для новичков"};
static const gCalEventDDL[]="CREATE TABLE city_calendar_events(id INTEGER PRIMARY KEY AUTOINCREMENT,author INTEGER NOT NULL REFERENCES accounts(id),topic INTEGER NOT NULL CHECK(topic BETWEEN 1 AND 3),site INTEGER NOT NULL CHECK(site IN(4,5,8)),created INTEGER NOT NULL,starts INTEGER NOT NULL CHECK(starts>created),cancelled INTEGER NOT NULL DEFAULT 0 CHECK(cancelled IN(0,1)))";
static const gCalSignupDDL[]="CREATE TABLE city_calendar_rsvps(event_id INTEGER NOT NULL REFERENCES city_calendar_events(id) ON DELETE CASCADE,account_id INTEGER NOT NULL REFERENCES accounts(id),PRIMARY KEY(event_id,account_id))";

stock bool:BVCal_Schema(const name[],const ddl[]) {
    new query[125],shape[440],n;
    format(query,sizeof query,"SELECT count(*) AS value FROM sqlite_master WHERE name='%s'",name);
    if(!BV_Int(query,n))return false;
    if(!n)return BV_SQL(ddl);
    format(query,sizeof query,"SELECT sql FROM sqlite_master WHERE type='table' AND name='%s'",name);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    new bool:ok=BVDB_Rows(r)==1;
    if(ok){BVDB_String(r,"sql",shape,sizeof shape);ok=!strcmp(shape,ddl);}
    BVDB_Free(r);return ok;
}
stock BVCal_Init(){
    gCalReady=false;
    new version,fk;
    if(!BV_Int("SELECT user_version AS value FROM pragma_user_version",version) || version!=13 ||
       !BV_Int("SELECT foreign_keys AS value FROM pragma_foreign_keys",fk) || fk!=1 || !BV_Begin())return;
    if(!BVCal_Schema("city_calendar_events",gCalEventDDL) || !BVCal_Schema("city_calendar_rsvps",gCalSignupDDL) || !BV_Commit()){
        BV_Rollback();print("[Barviha] Event calendar disabled: optional schema unavailable or incompatible.");return;
    }
    gCalReady=true;
}
stock BVCal_Reset(p){gCalForm[p][calDialog]=0;}
stock bool:BVCal_Player(p){
    return gCalReady && IsPlayerConnected(p) && BVAuth_Logged(p) && gEntered[p] && gSpawned[p] &&
        gA[p][aID]>0 && gA[p][aSession]>0 && gA[p][aHealth]>0.0;
}
stock bool:BVCal_Changed(const q[]){new n;return BV_SQL(q) && BV_Int("SELECT changes() AS value",n) && n==1;}
stock bool:BVCal_Site(site){return site==4 || site==5 || site==8;}
stock BVCal_Create(p,topic,site,minutes){
    new now=gettime();
    if(!BVCal_Player(p) || !BVStaff_Level(p,4) || topic<1 || topic>sizeof gCalNames || !BVCal_Site(site) ||
       minutes<10 || minutes>1440 || now>2147483647-minutes*60 || !BV_Begin())return 0;
    new q[350],n,id,acc=gA[p][aID],starts=now+minutes*60,detail[72];
    format(q,sizeof q,"SELECT count(*) AS value FROM city_calendar_events WHERE cancelled=0 AND starts>%d",now);
    if(!BV_Int(q,n) || n>=BVCAL_MAX){BV_Rollback();return 0;}
    // Cooldown also covers repeated taps or identical retry commands.
    format(q,sizeof q,"SELECT count(*) AS value FROM city_calendar_events WHERE (author=%d AND created>%d) OR (cancelled=0 AND site=%d AND abs(starts-%d)<=300)",acc,now-60,site,starts);
    if(!BV_Int(q,n) || n){BV_Rollback();return 0;}
    format(q,sizeof q,"DELETE FROM city_calendar_events WHERE starts<%d",now-604800);
    if(!BV_SQL(q)){BV_Rollback();return 0;}
    format(q,sizeof q,"INSERT INTO city_calendar_events(author,topic,site,created,starts) VALUES(%d,%d,%d,%d,%d)",acc,topic,site,now,starts);
    if(!BV_SQL(q) || !BV_Int("SELECT last_insert_rowid() AS value",id) || id<=0){BV_Rollback();return 0;}
    format(detail,sizeof detail,"event:%d topic:%d site:%d starts:%d",id,topic,site,starts);
    if(!BV_Audit(acc,"calendar_created",detail) || !BV_Commit()){BV_Rollback();return 0;}
    return id;
}
stock bool:BVCal_Cancel(p,id){
    if(!BVCal_Player(p) || !BVStaff_Level(p,4) || id<=0 || !BV_Begin())return false;
    new q[220],detail[35];
    format(q,sizeof q,"UPDATE city_calendar_events SET cancelled=1 WHERE id=%d AND cancelled=0 AND starts>%d AND (author=%d OR %d=1)",id,gettime(),gA[p][aID],_:BVStaff_Level(p,6));
    format(detail,sizeof detail,"event:%d",id);
    if(!BVCal_Changed(q) || !BV_Audit(gA[p][aID],"calendar_cancelled",detail) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
// Never "toggle": the displayed intention is insert-only or delete-only, so a replay cannot reverse itself.
stock bool:BVCal_Rsvp(p,id,bool:join){
    if(!BVCal_Player(p) || id<=0 || !BV_Begin())return false;
    new q[315],acc=gA[p][aID],now=gettime();
    if(join)format(q,sizeof q,"INSERT OR IGNORE INTO city_calendar_rsvps(event_id,account_id) SELECT id,%d FROM city_calendar_events WHERE id=%d AND cancelled=0 AND starts>%d AND (SELECT count(*) FROM city_calendar_rsvps WHERE event_id=%d)<50",acc,id,now,id);
    else format(q,sizeof q,"DELETE FROM city_calendar_rsvps WHERE event_id=%d AND account_id=%d AND EXISTS(SELECT 1 FROM city_calendar_events WHERE id=%d AND cancelled=0 AND starts>%d)",id,acc,id,now);
    if(!BVCal_Changed(q) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock BVCal_Ticket(p,screen,id=0){
    new now=gettime();
    if(gCalSerial[p]>=BVCAL_END-BVCAL_BASE){
        if(now<gCalReuse[p]){SendClientMessage(p,COLOR_INFO,"Слишком много открытий. Повторите через минуту.");return -1;}
        gCalSerial[p]=0;
    }
    new form=BVCAL_BASE+gCalSerial[p]++;
    if(gCalSerial[p]==BVCAL_END-BVCAL_BASE)gCalReuse[p]=now+60;
    gCalForm[p][calDialog]=form;gCalForm[p][calScreen]=screen;gCalForm[p][calEvent]=id;gCalForm[p][calAt]=now;
    gCalForm[p][calAccount]=gA[p][aID];gCalForm[p][calSession]=gA[p][aSession];gCalForm[p][calEpoch]=gAuthEpoch[p];return form;
}
stock BVCal_Menu(p){
    BVCal_Reset(p);
    if(!BVCal_Player(p))return SendClientMessage(p,COLOR_INFO,"Календарь недоступен. Откройте его после появления в мире.");
    new q[320],body[900]="Встреча\tЧерез\tЗаписано\n",line[95],count,now=gettime(),topic;
    format(q,sizeof q,"SELECT e.id,e.topic,e.starts,(SELECT count(*) FROM city_calendar_rsvps WHERE event_id=e.id) AS people FROM city_calendar_events e WHERE e.cancelled=0 AND e.starts>%d ORDER BY e.starts,e.id LIMIT %d",now,BVCAL_MAX);
    new DBResult:r=BVDB_Query(gDatabase,q);if(!r)return SendClientMessage(p,COLOR_INFO,"Не удалось открыть календарь.");
    new n=BVDB_Rows(r);
    for(new i=0;i<n;i++){
        topic=BVDB_Int(r,"topic");
        if(topic>=1 && topic<=sizeof gCalNames){
            gCalIDs[p][count]=BVDB_Int(r,"id");format(line,sizeof line,"#%d %s\t%d мин.\t%d/50\n",gCalIDs[p][count],gCalNames[topic-1],(BVDB_Int(r,"starts")-now+59)/60,BVDB_Int(r,"people"));strcat(body,line,sizeof body);count++;
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);
    new ticket=BVCal_Ticket(p,count?1:0);if(ticket<0)return 0;
    gCalForm[p][calRows]=count;
    if(!count)return ShowPlayerDialog(p,ticket,DIALOG_STYLE_MSGBOX,"Календарь города","Предстоящих встреч пока нет. Организаторам: /calendar help.","Закрыть","");
    return ShowPlayerDialog(p,ticket,DIALOG_STYLE_TABLIST_HEADERS,"Календарь города",body,"Подробнее","Закрыть");
}
stock BVCal_Detail(p,id){
    BVCal_Reset(p);if(!BVCal_Player(p))return 0;
    new now=gettime(),q[400],body[340],title[68],label[55];
    format(q,sizeof q,"SELECT topic,site,starts,(SELECT count(*) FROM city_calendar_rsvps WHERE event_id=e.id) AS qty,EXISTS(SELECT 1 FROM city_calendar_rsvps WHERE event_id=e.id AND account_id=%d) AS own FROM city_calendar_events e WHERE e.id=%d AND e.cancelled=0 AND starts>%d",gA[p][aID],id,now);
    new DBResult:r=BVDB_Query(gDatabase,q);
    if(!r)return SendClientMessage(p,COLOR_INFO,"Не удалось прочитать встречу.");
    if(BVDB_Rows(r)!=1){BVDB_Free(r);SendClientMessage(p,COLOR_INFO,"Запись закрыта: встреча началась или отменена.");return BVCal_Menu(p);}
    new topic=BVDB_Int(r,"topic"),site=BVDB_Int(r,"site"),starts=BVDB_Int(r,"starts"),qty=BVDB_Int(r,"qty"),own=BVDB_Int(r,"own");
    BVDB_Free(r);
    if(topic<1 || topic>sizeof gCalNames || !BVCal_Site(site) || !BVJobs_SiteLabel(site,label,sizeof label))return 0;
    new ticket=BVCal_Ticket(p,2,id);if(ticket<0)return 0;
    gCalForm[p][calGoing]=own;
    format(title,sizeof title,"#%d %s · через %d мин.",id,gCalNames[topic-1],(starts-now+59)/60);
    format(body,sizeof body,"Действие\t%s\n%s\t%d/50\nМетка GPS\t%s (GPS %d)",own?"Вы записаны":"Вы не записаны",own?"Отменить свою запись":(qty>=50?"Мест пока нет":"Записаться"),qty,label,site);
    return ShowPlayerDialog(p,ticket,DIALOG_STYLE_TABLIST_HEADERS,title,body,"Выбрать","Назад");
}
stock BVCal_Reply(p,dialog,response,row){
    if(dialog<BVCAL_BASE || dialog>=BVCAL_END)return 0;
    if(gCalForm[p][calDialog]!=dialog)return 1;
    new screen=gCalForm[p][calScreen],id=gCalForm[p][calEvent],age=gettime()-gCalForm[p][calAt];
    BVCal_Reset(p);
    if(!BVCal_Player(p) || age<0 || age>=60 || gCalForm[p][calAccount]!=gA[p][aID] ||
       gCalForm[p][calEpoch]!=gAuthEpoch[p] || gCalForm[p][calSession]!=gA[p][aSession])return 1;
    if(response!=1){if(screen==2)BVCal_Menu(p);return 1;}
    if(screen==1 && row>=0 && row<gCalForm[p][calRows])BVCal_Detail(p,gCalIDs[p][row]);
    else if(screen==2 && row==0){
        new bool:join=!gCalForm[p][calGoing];
        if(BVCal_Rsvp(p,id,join))SendClientMessage(p,COLOR_INFO,join?"Вы записаны на встречу.":"Ваша запись отменена.");
        else SendClientMessage(p,COLOR_INFO,"Запись не изменена. Проверьте время и наличие мест.");
        BVCal_Detail(p,id);
    }else if(screen==2 && row==1){
        new q[160],site;format(q,sizeof q,"SELECT site AS value FROM city_calendar_events WHERE id=%d AND cancelled=0 AND starts>%d",id,gettime());
        if(BV_Int(q,site) && BVCal_Site(site))BV2_GPS(p,site);
        else SendClientMessage(p,COLOR_INFO,"Встреча уже закрыта, GPS не изменён.");
    }
    return 1;
}
stock BVCal_Command(p,const cmd[]){
    new pos,head[16],sub[12],word[14],topic,site,minutes,id,line[96];
    if(!BV2_Word(cmd,pos,head,sizeof head) || strcmp(head,"/calendar",true))return 0;
    BVCal_Reset(p);
    if(!cmd[pos]){BVCal_Menu(p);return 1;}
    if(BV2_Word(cmd,pos,sub,sizeof sub)){
        if(!strcmp(sub,"create",true)){
            if(BV2_Word(cmd,pos,word,sizeof word) && BV2_Number(word,topic) && BV2_Word(cmd,pos,word,sizeof word) && BV2_Number(word,site) &&
               BV2_Word(cmd,pos,word,sizeof word) && BV2_Number(word,minutes) && !cmd[pos])id=BVCal_Create(p,topic,site,minutes);
            if(id){format(line,sizeof line,"Встреча #%d добавлена в календарь. Набор через /calendar.",id);SendClientMessage(p,COLOR_INFO,line);}
            else SendClientMessage(p,COLOR_INFO,"Не создано. Проверьте /calendar help, права, свободное время и лимит встреч.");
            return 1;
        }
        if(!strcmp(sub,"cancel",true)){
            new bool:ok=BV2_Word(cmd,pos,word,sizeof word) && BV2_Number(word,id) && !cmd[pos] && BVCal_Cancel(p,id);
            SendClientMessage(p,COLOR_INFO,ok?"Встреча отменена.":"Не отменено: только своя будущая встреча с /alogin 4+, либо основатель.");return 1;
        }
    }
    SendClientMessage(p,COLOR_INFO,"/calendar: выбрать встречу, записаться, отказаться или поставить GPS.");
    if(BVStaff_Level(p,4)){
        SendClientMessage(p,COLOR_INFO,"/calendar create ТЕМА GPS МИНУТЫ (10–1440); /calendar cancel ID. GPS: 4, 5, 8.");
        SendClientMessage(p,COLOR_INFO,"Темы: 1 викторина; 2 автолюбители; 3 прогулка. До 8 встреч, у места интервал более 5 минут.");
    }
    return 1;
}
