// City roleplay board. Posts contain only server-owned templates and public in-game places.
#define BV_ADS_DIALOG_BASE (9500)
#define BV_ADS_DIALOG_COUNT (500)
#define BV_ADS_PAGE (7)
#define BV_ADS_LIFETIME (3600)
#define BV_ADS_COOLDOWN (300)
#define BV_ADS_ACTIVE (3)
static const gAdsKinds[][]={"Ищу напарника","Набор в команду","Встреча игроков","Совместная поездка"};
static const gAdsSites[]={4,5,8};
enum BV_ADS_DIALOG { adDialog,adAction,adArg,adAccount,adSession,adEpoch,adAt,adRows,adOlder,adOwn }
new gAdsUI[MAX_PLAYERS][BV_ADS_DIALOG],gAdsSerial[MAX_PLAYERS],gAdsIDs[MAX_PLAYERS][BV_ADS_PAGE];
new bool:gAdsReady;

stock BVAds_Init() {
    gAdsReady=false;
    if(!BV_Begin())return;
    if(!BV_SQL("CREATE TABLE IF NOT EXISTS rp_classifieds(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 4),site INTEGER NOT NULL CHECK(site IN(4,5,8)),created INTEGER NOT NULL,expires INTEGER NOT NULL CHECK(expires>created),status INTEGER NOT NULL DEFAULT 0 CHECK(status BETWEEN 0 AND 2))") ||
       !BV_SQL("CREATE INDEX IF NOT EXISTS rp_classifieds_owner ON rp_classifieds(account_id,created)") ||
       !BV_SQL("CREATE INDEX IF NOT EXISTS rp_classifieds_feed ON rp_classifieds(status,id DESC)") || !BV_Commit()){
        BV_Rollback();print("[Barviha] City classifieds unavailable (account data unaffected).");return;
    }
    gAdsReady=true;
}
stock BVAds_Reset(playerid) {gAdsUI[playerid][adDialog]=0;}
stock bool:BVAds_Player(playerid) {
    return gAdsReady && BVAuth_Logged(playerid) && gEntered[playerid] && gSpawned[playerid] && gA[playerid][aSession]>0;
}
stock bool:BVAds_Post(playerid,kind,site) {
    if(!BVAds_Player(playerid) || BVMod_Muted(playerid) || kind<1 || kind>sizeof gAdsKinds ||
       (site!=4 && site!=5 && site!=8) || !BV_Begin())return false;
    new account=gA[playerid][aID],now=gettime(),query[350],count,id,detail[32];
    format(query,sizeof query,"SELECT count(*) AS value FROM rp_classifieds WHERE account_id=%d AND created>%d",account,now-BV_ADS_COOLDOWN);
    if(!BV_Int(query,count) || count){BV_Rollback();return false;}
    format(query,sizeof query,"SELECT count(*) AS value FROM rp_classifieds WHERE account_id=%d AND status=0 AND expires>%d",account,now);
    if(!BV_Int(query,count) || count>=BV_ADS_ACTIVE){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO rp_classifieds(account_id,kind,site,created,expires) VALUES(%d,%d,%d,%d,%d)",account,kind,site,now,now+BV_ADS_LIFETIME);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",count) || count!=1 || !BV_Int("SELECT last_insert_rowid() AS value",id) || id<=0){BV_Rollback();return false;}
    format(detail,sizeof detail,"ad:%d",id);
    if(!BV_Audit(account,"classified_post",detail) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVAds_Remove(playerid,id,bool:staff) {
    if(!BVAds_Player(playerid) || id<=0 || (staff && !BVStaff_Level(playerid,3)) || !BV_Begin())return false;
    new query[235],count,account=gA[playerid][aID],detail[32];
    if(staff)format(query,sizeof query,"UPDATE rp_classifieds SET status=2 WHERE id=%d AND status=0 AND expires>%d",id,gettime());
    else format(query,sizeof query,"UPDATE rp_classifieds SET status=1 WHERE id=%d AND account_id=%d AND status=0 AND expires>%d",id,account,gettime());
    format(detail,sizeof detail,"ad:%d",id);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",count) || count!=1 ||
       !BV_Audit(account,staff ? "classified_hide":"classified_withdraw",detail) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVAds_Read(id,&owner,&kind,&site,&expires) {
    new query[156];
    format(query,sizeof query,"SELECT account_id,kind,site,expires FROM rp_classifieds WHERE id=%d AND status=0 AND expires>%d",id,gettime());
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    if(BVDB_Rows(r)!=1){BVDB_Free(r);return false;}
    owner=BVDB_Int(r,"account_id");kind=BVDB_Int(r,"kind");site=BVDB_Int(r,"site");expires=BVDB_Int(r,"expires");BVDB_Free(r);
    return kind>=1 && kind<=sizeof gAdsKinds && (site==4 || site==5 || site==8);
}
stock BVAds_ID(playerid,action,arg=0) {
    new dialog=BV_ADS_DIALOG_BASE+(++gAdsSerial[playerid]%BV_ADS_DIALOG_COUNT);
    gAdsUI[playerid][adDialog]=dialog;gAdsUI[playerid][adAction]=action;gAdsUI[playerid][adArg]=arg;
    gAdsUI[playerid][adAccount]=gA[playerid][aID];gAdsUI[playerid][adSession]=gA[playerid][aSession];
    gAdsUI[playerid][adEpoch]=gAuthEpoch[playerid];gAdsUI[playerid][adAt]=gettime();
    return dialog;
}
stock BVAds_Menu(playerid) {
    BVAds_Reset(playerid);
    if(!BVAds_Player(playerid)){SendClientMessage(playerid,COLOR_INFO,"Городская доска временно недоступна.");return;}
    ShowPlayerDialog(playerid,BVAds_ID(playerid,1),DIALOG_STYLE_LIST,"Доска объявлений",
        "Свежие объявления\nМои объявления\nОпубликовать объявление","Выбрать","Закрыть");
}
stock BVAds_List(playerid,bool:own,before=0) {
    new query[260],body[850]="Запись\tМесто встречи\n",line[110],label[55],kind,site,id,count,older;
    new account=own ? gA[playerid][aID]:0;
    format(query,sizeof query,"SELECT id,kind,site FROM rp_classifieds WHERE status=0 AND expires>%d AND (%d=0 OR account_id=%d) AND (%d=0 OR id<%d) ORDER BY id DESC LIMIT %d",
        gettime(),account,account,before,before,BV_ADS_PAGE+1);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Лента временно недоступна.");return;}
    new n=BVDB_Rows(r);
    for(new k=0;k<n;k++){
        if(count==BV_ADS_PAGE){older=gAdsIDs[playerid][count-1];break;}
        id=BVDB_Int(r,"id");kind=BVDB_Int(r,"kind");site=BVDB_Int(r,"site");
        if(kind>=1 && kind<=sizeof gAdsKinds && BVJobs_SiteLabel(site,label,sizeof label)){
            gAdsIDs[playerid][count++]=id;
            format(line,sizeof line,"#%d %s\t%s\n",id,gAdsKinds[kind-1],label);strcat(body,line,sizeof body);
        }
        BVDB_Next(r);
    }
    BVDB_Free(r);
    if(!count){ShowPlayerDialog(playerid,BVAds_ID(playerid,0),DIALOG_STYLE_MSGBOX,"Доска объявлений","Здесь пока нет активных объявлений.","Назад","");return;}
    if(older)strcat(body,"Ещё объявления\tДалее",sizeof body);
    gAdsUI[playerid][adRows]=count;gAdsUI[playerid][adOlder]=older;gAdsUI[playerid][adOwn]=own;
    ShowPlayerDialog(playerid,BVAds_ID(playerid,2),DIALOG_STYLE_TABLIST_HEADERS,own ? "Мои объявления":"Городские объявления",body,"Открыть","Назад");
}
stock BVAds_Detail(playerid,id) {
    new owner,kind,site,expires,body[280],label[55];
    if(!BVAds_Read(id,owner,kind,site,expires) || !BVJobs_SiteLabel(site,label,sizeof label)){SendClientMessage(playerid,COLOR_INFO,"Объявление уже закрыто или истекло.");BVAds_Menu(playerid);return;}
    new bool:own=owner==gA[playerid][aID];
    format(body,sizeof body,"#%d · %s\nВстреча: %s (GPS %d)\nОсталось около %d мин.\n\n%s",id,gAdsKinds[kind-1],label,site,
        max(1,(expires-gettime()+59)/60),own ? "Снять объявление с городской доски?":"Если хотите присоединиться, поставьте метку и приходите в игре. Никаких платежей.");
    ShowPlayerDialog(playerid,BVAds_ID(playerid,own ? 5:6,id),DIALOG_STYLE_MSGBOX,"Объявление",body,own ? "Снять":"На карте","Назад");
}
stock BVAds_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<BV_ADS_DIALOG_BASE || dialogid>=BV_ADS_DIALOG_BASE+BV_ADS_DIALOG_COUNT)return 0;
    if(dialogid!=gAdsUI[playerid][adDialog])return 1;
    new action=gAdsUI[playerid][adAction],arg=gAdsUI[playerid][adArg],age=gettime()-gAdsUI[playerid][adAt];
    BVAds_Reset(playerid);
    if(!BVAds_Player(playerid) || age<0 || age>=60 || gA[playerid][aID]!=gAdsUI[playerid][adAccount] ||
       gA[playerid][aSession]!=gAdsUI[playerid][adSession] || gAuthEpoch[playerid]!=gAdsUI[playerid][adEpoch])return 1;
    if(!response){if(action>1)BVAds_Menu(playerid);return 1;}
    switch(action){
        case 0:BVAds_Menu(playerid);
        case 1:{
            if(listitem==0 || listitem==1)BVAds_List(playerid,listitem==1);
            else if(listitem==2){
                if(BVMod_Muted(playerid)){SendClientMessage(playerid,COLOR_INFO,"Публикация недоступна во время мута.");return 1;}
                ShowPlayerDialog(playerid,BVAds_ID(playerid,3),DIALOG_STYLE_LIST,"Категория объявления",
                    "Ищу напарника\nНабор в команду\nВстреча игроков\nСовместная поездка","Далее","Назад");
            }
        }
        case 2:{
            if(listitem>=0 && listitem<gAdsUI[playerid][adRows])BVAds_Detail(playerid,gAdsIDs[playerid][listitem]);
            else if(listitem==gAdsUI[playerid][adRows] && gAdsUI[playerid][adOlder]>0)
                BVAds_List(playerid,gAdsUI[playerid][adOwn]!=0,gAdsUI[playerid][adOlder]);
        }
        case 3:if(listitem>=0 && listitem<sizeof gAdsKinds){
            new body[210],line[75],label[55];
            for(new k;k<sizeof gAdsSites;k++){
                if(!BVJobs_SiteLabel(gAdsSites[k],label,sizeof label))return 1;
                format(line,sizeof line,"%s%s",k ? "\n":"",label);
                strcat(body,line,sizeof body);
            }
            ShowPlayerDialog(playerid,BVAds_ID(playerid,4,listitem+1),DIALOG_STYLE_LIST,"Где встречаемся? · на один час",body,"Разместить","Назад");
        }
        case 4:if(listitem>=0 && listitem<sizeof gAdsSites){
            if(BVAds_Post(playerid,arg,gAdsSites[listitem])){SendClientMessage(playerid,COLOR_INFO,"Объявление опубликовано на час.");BVAds_List(playerid,true);}
            else SendClientMessage(playerid,COLOR_INFO,"Не опубликовано. Не более 3 активных, пауза 5 минут; проверьте мут.");
        }
        case 5:{
            if(BVAds_Remove(playerid,arg,false))SendClientMessage(playerid,COLOR_INFO,"Объявление снято.");
            else SendClientMessage(playerid,COLOR_INFO,"Объявление уже недоступно.");
            BVAds_List(playerid,true);
        }
        case 6:{
            new owner,kind,site,expires;
            if(BVAds_Read(arg,owner,kind,site,expires))BV2_GPS(playerid,site);
            else SendClientMessage(playerid,COLOR_INFO,"Объявление уже недоступно. Метка не изменена.");
        }
    }
    return 1;
}
stock BVAds_Command(playerid,const cmd[]) {
    if(!strcmp(cmd,"/ads",true)){BVAds_Menu(playerid);return 1;}
    new cursor,head[20],word[16],id;
    if(!BV2_Word(cmd,cursor,head,sizeof head) || strcmp(head,"/adshide",true))return 0;
    new bool:ok=BV2_Word(cmd,cursor,word,sizeof word) && !cmd[cursor] && BV2_Number(word,id) && BVAds_Remove(playerid,id,true);
    SendClientMessage(playerid,COLOR_INFO,ok ? "Объявление скрыто. Действие записано.":"/adshide ID: нужны права администратора 3+ и /alogin. Запись должна быть активна.");
    return 1;
}
