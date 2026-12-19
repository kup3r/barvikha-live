// Reviewed public GPS markers, not property ownership, interiors, sales or teleport.
#define BV_MARKER_FIRST (1001)
#define BV_MARKER_OFFSET (1000)
#define BV_MARKER_LAST (2000000000)
#define BV_MARKER_PUBLISHED_CAP (24)
#define BV_MARKER_DRAFT_CAP (64)
#define BV_MARKER_DIALOG_BASE (5400)
#define BV_MARKER_DIALOG_COUNT (200)
#define BV_MARKER_DRAFT (1)
#define BV_MARKER_PUBLISHED (2)
#define BV_MARKER_ARCHIVED (3)
#define BV_MARKER_HOUSE (1)
#define BV_MARKER_BUSINESS (2)
#define BV_MARKER_ARENA (3)

enum BV_MARKER_ROW {mkID,mkKind,mkStatus,mkName[29],Float:mkX,Float:mkY,Float:mkZ}
new gMarkerPublished[BV_MARKER_PUBLISHED_CAP][BV_MARKER_ROW],gMarkerPublishedCount;
new gMarkerReviewID[MAX_PLAYERS],gMarkerReviewStatus[MAX_PLAYERS],gMarkerReviewUntil[MAX_PLAYERS];
new gMarkerReviewSession[MAX_PLAYERS],gMarkerReviewEpoch[MAX_PLAYERS],gMarkerReviewAccount[MAX_PLAYERS];
new gMarkerMenu[MAX_PLAYERS],gMarkerMenuSerial[MAX_PLAYERS],gMarkerMenuEpoch[MAX_PLAYERS],gMarkerMenuCount[MAX_PLAYERS];
new gMarkerMenuRows[MAX_PLAYERS][BV_MARKER_PUBLISHED_CAP];

public bool:BVMarker_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS map_markers(seq INTEGER PRIMARY KEY AUTOINCREMENT CHECK(seq BETWEEN 1 AND 1999999000),kind INTEGER NOT NULL CHECK(kind IN(1,2)),status INTEGER NOT NULL CHECK(status IN(1,2,3)),name_hex TEXT NOT NULL CHECK(length(name_hex) BETWEEN 6 AND 56),x REAL NOT NULL CHECK(x BETWEEN -3000 AND 3000),y REAL NOT NULL CHECK(y BETWEEN -3000 AND 3000),z REAL NOT NULL CHECK(z BETWEEN -50 AND 1500),created_by INTEGER NOT NULL REFERENCES accounts(id),created_at INTEGER NOT NULL,changed_by INTEGER NOT NULL REFERENCES accounts(id),changed_at INTEGER NOT NULL)") &&
           BV_SQL("CREATE INDEX IF NOT EXISTS map_markers_status ON map_markers(status,seq)") &&
           BV_SQL("CREATE TABLE IF NOT EXISTS map_marker_arenas(marker_seq INTEGER PRIMARY KEY REFERENCES map_markers(seq))") &&
           BV_SQL("CREATE VIEW IF NOT EXISTS map_marker_rows AS SELECT m.seq,CASE WHEN a.marker_seq IS NULL THEN m.kind ELSE 3 END AS kind,m.status,m.name_hex,m.x,m.y,m.z FROM map_markers m LEFT JOIN map_marker_arenas a ON a.marker_seq=m.seq");
}

stock bool:BVMarker_ValidPosition(Float:x,Float:y,Float:z) {
    return x>=-3000.0 && x<=3000.0 && y>=-3000.0 && y<=3000.0 && z>=-50.0 && z<=1500.0;
}

stock bool:BVMarker_ReadRow(DBResult:result,data[BV_MARKER_ROW]) {
    new hex[57],seq=BVDB_Int(result,"seq");
    if(seq<1 || seq>BV_MARKER_LAST-BV_MARKER_OFFSET)return false;
    data[mkID]=seq+BV_MARKER_OFFSET;data[mkKind]=BVDB_Int(result,"kind");data[mkStatus]=BVDB_Int(result,"status");
    data[mkX]=BVDB_Float(result,"x");data[mkY]=BVDB_Float(result,"y");data[mkZ]=BVDB_Float(result,"z");
    BVDB_String(result,"name_hex",hex,sizeof hex);
    if(!BV_Unhex(hex,data[mkName],29) || strlen(data[mkName])<3)return false;
    for(new i=0;data[mkName][i];i++)if(data[mkName][i]<32 || data[mkName][i]==127 || data[mkName][i]==152)return false;
    return data[mkKind]>=BV_MARKER_HOUSE && data[mkKind]<=BV_MARKER_ARENA && data[mkStatus]>=1 && data[mkStatus]<=3 &&
           BVMarker_ValidPosition(data[mkX],data[mkY],data[mkZ]);
}

public bool:BVMarker_LoadPublished() {
    gMarkerPublishedCount=0;
    new query[190];
    format(query,sizeof query,"SELECT seq,kind,status,name_hex,x,y,z FROM map_marker_rows WHERE status=2 ORDER BY seq LIMIT %d",BV_MARKER_PUBLISHED_CAP+1);
    new DBResult:result=BVDB_Query(gDatabase,query);
    if(!result)return false;
    new count=BVDB_Rows(result);
    if(count>BV_MARKER_PUBLISHED_CAP){BVDB_Free(result);return false;}
    for(new i=0;i<count;i++){
        if(!BVMarker_ReadRow(result,gMarkerPublished[i])){BVDB_Free(result);return false;}
        BVDB_Next(result);
    }
    BVDB_Free(result);gMarkerPublishedCount=count;return true;
}

stock BVMarker_Count(){return gMarkerPublishedCount;}
stock BVMarker_Label(const data[BV_MARKER_ROW],label[],size) {
    new kind[14];
    switch(data[mkKind]){
        case BV_MARKER_HOUSE:format(kind,sizeof kind,"Дом");
        case BV_MARKER_ARENA:format(kind,sizeof kind,"Арена");
        default:format(kind,sizeof kind,"Бизнес");
    }
    format(label,size,"%s: %s",kind,data[mkName]);
}
public bool:BVMarker_Destination(id,label[],size,&Float:x,&Float:y,&Float:z) {
    for(new i=0;i<gMarkerPublishedCount;i++)if(gMarkerPublished[i][mkID]==id){
        x=gMarkerPublished[i][mkX];y=gMarkerPublished[i][mkY];z=gMarkerPublished[i][mkZ];
        BVMarker_Label(gMarkerPublished[i],label,size);return true;
    }
    return false;
}
stock BVMarker_SendPlaces(playerid,token) {
    new line[145],name[40],hex[81];
    for(new i=0;i<gMarkerPublishedCount;i++){
        BVMarker_Label(gMarkerPublished[i],name,sizeof name);
        BV_Hex(name,hex,sizeof hex);
        format(line,sizeof line,"~BVU2~N|%d|%d|4|%.3f|%.3f|%.3f|%s",token,gMarkerPublished[i][mkID],
            gMarkerPublished[i][mkX],gMarkerPublished[i][mkY],gMarkerPublished[i][mkZ],hex);
        SendClientMessage(playerid,0xFFFFFFFF,line);
    }
}

stock BVMarker_ClearReview(playerid) {
    gMarkerReviewID[playerid]=0;gMarkerReviewUntil[playerid]=0;
}
stock BVMarker_Reset(playerid) {
    BVMarker_ClearReview(playerid);gMarkerMenu[playerid]=0;gMarkerMenuCount[playerid]=0;
}
stock BVMarker_Menu(playerid) {
    new body[1500],line[62],label[40],count=gMarkerPublishedCount;
    if(!count){SendClientMessage(playerid,COLOR_INFO,"Пока нет опубликованных меток домов, бизнесов и арен.");return;}
    for(new i=0;i<count;i++){
        BVMarker_Label(gMarkerPublished[i],label,sizeof label);
        format(line,sizeof line,"%d · %s\n",gMarkerPublished[i][mkID],label);strcat(body,line,sizeof body);
        gMarkerMenuRows[playerid][i]=gMarkerPublished[i][mkID];
    }
    gMarkerMenu[playerid]=BV_MARKER_DIALOG_BASE+(gMarkerMenuSerial[playerid]++ % BV_MARKER_DIALOG_COUNT);
    gMarkerMenuEpoch[playerid]=gAuthEpoch[playerid];gMarkerMenuCount[playerid]=count;
    ShowPlayerDialog(playerid,gMarkerMenu[playerid],DIALOG_STYLE_LIST,"GPS · дома, бизнесы и арены",body,"Выбрать","Закрыть");
}
stock BVMarker_MenuReply(playerid,dialogid,response,listitem) {
    if(dialogid<BV_MARKER_DIALOG_BASE || dialogid>=BV_MARKER_DIALOG_BASE+BV_MARKER_DIALOG_COUNT)return 0;
    if(dialogid!=gMarkerMenu[playerid] || gMarkerMenuEpoch[playerid]!=gAuthEpoch[playerid] || !BVAuth_Logged(playerid))return 1;
    gMarkerMenu[playerid]=0;
    if(response && listitem>=0 && listitem<gMarkerMenuCount[playerid])BV2_GPS(playerid,gMarkerMenuRows[playerid][listitem]);
    return 1;
}

stock bool:BVMarker_Editor(playerid) {
    new age=gettime()-gLastPacket[playerid];
    return BVStaff_Level(playerid,6) && gEntered[playerid] && gSpawned[playerid] &&
           !gStaffFrozen[playerid] && gA[playerid][aHealth]>0.0 && GetPlayerState(playerid)==PLAYER_STATE_ONFOOT &&
           GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0 && age>=0 && age<=3;
}

stock BVMarker_Draft(playerid,kind,const input[]) {
    if(!BVMarker_Editor(playerid) || kind<BV_MARKER_HOUSE || kind>BV_MARKER_ARENA)return 0;
    new label[29],hex[57];
    if(!BV4_Clean(input,label,sizeof label) || strlen(label)<3)return 0;
    for(new i=0;label[i];i++)if(label[i]==127 || label[i]==152)return 0;
    if(!BV_Hex(label,hex,sizeof hex))return 0;
    new Float:x,Float:y,Float:z;GetPlayerPos(playerid,x,y,z);
    if(!BVMarker_ValidPosition(x,y,z) || !BV_Begin())return 0;
    new query[450],detail[180],account=gA[playerid][aID],now=gettime(),seq,changes;
    format(query,sizeof query,"INSERT INTO map_markers(kind,status,name_hex,x,y,z,created_by,created_at,changed_by,changed_at) SELECT %d,1,'%s',%.4f,%.4f,%.4f,%d,%d,%d,%d WHERE (SELECT count(*) FROM map_markers WHERE status=1)<%d",
        kind==BV_MARKER_ARENA ? BV_MARKER_BUSINESS:kind,hex,x,y,z,account,now,account,now,BV_MARKER_DRAFT_CAP);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 ||
       !BV_Int("SELECT last_insert_rowid() AS value",seq) || seq<1 || seq>BV_MARKER_LAST-BV_MARKER_OFFSET){
        BV_Rollback();return 0;
    }
    if(kind==BV_MARKER_ARENA){
        // Compatibility base row and explicit arena role are committed or rolled back together.
        format(query,sizeof query,"INSERT INTO map_marker_arenas(marker_seq) VALUES(%d)",seq);
        if(!BV_SQL(query)){BV_Rollback();return 0;}
    }
    new id=seq+BV_MARKER_OFFSET;
    format(detail,sizeof detail,"id:%d kind:%d xyz:%.3f,%.3f,%.3f name:%s",id,kind,x,y,z,label);
    if(!BV_Audit(account,"map_marker_drafted",detail) || !BV_Commit()){BV_Rollback();return 0;}
    return id;
}

stock bool:BVMarker_FindRow(id,data[BV_MARKER_ROW]) {
    if(id<BV_MARKER_FIRST || id>BV_MARKER_LAST)return false;
    new query[190];
    format(query,sizeof query,"SELECT seq,kind,status,name_hex,x,y,z FROM map_marker_rows WHERE seq=%d",id-BV_MARKER_OFFSET);
    new DBResult:result=BVDB_Query(gDatabase,query);
    if(!result)return false;
    new bool:read=BVDB_Rows(result)==1 && BVMarker_ReadRow(result,data);
    BVDB_Free(result);return read;
}
stock bool:BVMarker_Review(playerid,id) {
    BVMarker_ClearReview(playerid);
    new data[BV_MARKER_ROW],label[40],body[430];
    if(!BVMarker_Editor(playerid) || !BVMarker_FindRow(id,data))return false;
    if(data[mkStatus]==BV_MARKER_DRAFT &&
       !IsPlayerInRangeOfPoint(playerid,12.0,data[mkX],data[mkY],data[mkZ]))return false;
    BVMarker_Label(data,label,sizeof label);
    if(data[mkStatus]==BV_MARKER_ARCHIVED){
        format(body,sizeof body,"%d · %s\nАрхив: метка больше не публикуется.\nПозиция: %.2f, %.2f, %.2f",id,label,data[mkX],data[mkY],data[mkZ]);
    }else{
        gMarkerReviewID[playerid]=id;gMarkerReviewStatus[playerid]=data[mkStatus];
        gMarkerReviewUntil[playerid]=gettime()+60;gMarkerReviewSession[playerid]=gStaffSession[playerid];
        gMarkerReviewEpoch[playerid]=gAuthEpoch[playerid];gMarkerReviewAccount[playerid]=gA[playerid][aID];
        if(data[mkStatus]==BV_MARKER_DRAFT){
            format(body,sizeof body,"%d · %s\nЧерновик · %.2f, %.2f, %.2f\n\n/gpsmarker publish %d причина\n/gpsmarker deactivate %d причина\nПодтвердите командой в течение 60 секунд.",
                id,label,data[mkX],data[mkY],data[mkZ],id,id);
        }else{
            format(body,sizeof body,"%d · %s\nОпубликовано · %.2f, %.2f, %.2f\n\n/gpsmarker deactivate %d причина\nПодтвердите командой в течение 60 секунд.",
                id,label,data[mkX],data[mkY],data[mkZ],id);
        }
    }
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Проверка метки",body,"Закрыть","");return true;
}

stock bool:BVMarker_Change(playerid,id,bool:publish,const input[]) {
    if(!BVMarker_Editor(playerid) || id<BV_MARKER_FIRST || id>BV_MARKER_LAST || gMarkerReviewID[playerid]!=id ||
       gettime()>=gMarkerReviewUntil[playerid] || gMarkerReviewSession[playerid]!=gStaffSession[playerid] ||
       gMarkerReviewEpoch[playerid]!=gAuthEpoch[playerid] || gMarkerReviewAccount[playerid]!=gA[playerid][aID])return false;
    new prior=gMarkerReviewStatus[playerid],reason[101];
    if(!BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5)return false;
    BVMarker_ClearReview(playerid);
    if((publish && prior!=BV_MARKER_DRAFT) || (prior!=BV_MARKER_DRAFT && prior!=BV_MARKER_PUBLISHED) || !BV_Begin())return false;
    if(publish){
        new data[BV_MARKER_ROW];
        if(!BVMarker_FindRow(id,data) || data[mkStatus]!=prior ||
           !IsPlayerInRangeOfPoint(playerid,12.0,data[mkX],data[mkY],data[mkZ])){BV_Rollback();return false;}
    }
    new query[350],detail[145],changes,account=gA[playerid][aID],now=gettime();
    if(publish){
        format(query,sizeof query,"UPDATE map_markers SET status=2,changed_by=%d,changed_at=%d WHERE seq=%d AND status=%d AND (SELECT count(*) FROM map_markers WHERE status=2)<%d",
            account,now,id-BV_MARKER_OFFSET,prior,BV_MARKER_PUBLISHED_CAP);
    }else{
        format(query,sizeof query,"UPDATE map_markers SET status=3,changed_by=%d,changed_at=%d WHERE seq=%d AND status=%d",
            account,now,id-BV_MARKER_OFFSET,prior);
    }
    format(detail,sizeof detail,"id:%d from:%d reason:%s",id,prior,reason);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 ||
       !BV_Audit(account,publish ? "map_marker_published":"map_marker_archived",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    if(!BVMarker_LoadPublished())print("[Barviha] Published GPS markers temporarily unavailable. Built-in GPS retained.");
    if(publish || prior==BV_MARKER_PUBLISHED){
        for(new idUser=0;idUser<MAX_PLAYERS;idUser++)if(IsPlayerConnected(idUser) && BVAuth_Logged(idUser) && gEntered[idUser]){
            if(!publish && gGPSNext[idUser]==id){
                BV2_GPS(idUser,0);SendClientMessage(idUser,COLOR_INFO,"Цель GPS снята с публикации.");
            }
            if(gNativeUI[idUser])BV2_SendPlaces(idUser);
        }
    }
    return true;
}

stock BVMarker_AdminList(playerid) {
    new DBResult:result=BVDB_Query(gDatabase,"SELECT seq,kind,status,name_hex,x,y,z FROM map_marker_rows ORDER BY status,seq DESC LIMIT 20");
    if(!result){SendClientMessage(playerid,COLOR_INFO,"Хранилище меток временно недоступно.");return;}
    new count=BVDB_Rows(result),data[BV_MARKER_ROW],body[1700],line[78],label[40];
    for(new i=0;i<count;i++){
        if(BVMarker_ReadRow(result,data)){
            BVMarker_Label(data,label,sizeof label);
            format(line,sizeof line,"%d · %s · %s\n",data[mkID],label,
                data[mkStatus]==BV_MARKER_DRAFT ? "черновик":data[mkStatus]==BV_MARKER_PUBLISHED ? "опубликовано":"архив");
            strcat(body,line,sizeof body);
        }
        BVDB_Next(result);
    }
    BVDB_Free(result);
    if(!body[0])format(body,sizeof body,"Меток пока нет. Создайте черновик на месте.");
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Метки · первые 20 · /gpsmarker review ID",body,"Закрыть","");
}

stock BVMarker_Command(playerid,const cmd[]) {
    new cursor,head[18],action[16],one[18],id,line[145];
    if(!BV2_Word(cmd,cursor,head,sizeof head) || strcmp(head,"/gpsmarker",true))return 0;
    if(!BVStaff_Level(playerid,6)){SendClientMessage(playerid,COLOR_INFO,"Метки редактирует Основатель после /alogin.");return 1;}
    if(!cmd[cursor])SendClientMessage(playerid,COLOR_INFO,"/gpsmarker list | draft house|business|arena Название | review ID | publish/deactivate ID причина");
    else if(BV2_Word(cmd,cursor,action,sizeof action)){
        if(!strcmp(action,"list",true) && !cmd[cursor])BVMarker_AdminList(playerid);
        else if(!strcmp(action,"draft",true) && BV2_Word(cmd,cursor,one,sizeof one)){
            new kind;
            if(!strcmp(one,"house",true))kind=BV_MARKER_HOUSE;
            else if(!strcmp(one,"business",true))kind=BV_MARKER_BUSINESS;
            else if(!strcmp(one,"arena",true))kind=BV_MARKER_ARENA;
            id=BVMarker_Draft(playerid,kind,cmd[cursor]);
            if(id>0){format(line,sizeof line,"Черновик %d сохранён. /gpsmarker review %d",id,id);SendClientMessage(playerid,COLOR_INFO,line);}
            else SendClientMessage(playerid,COLOR_INFO,"Черновик не создан. Нужна свежая позиция пешком на улице, 3–28 символов в названии и место в списке.");
        }
        else if(!strcmp(action,"review",true) && BV2_Word(cmd,cursor,one,sizeof one) && !cmd[cursor] && BV2_Number(one,id)){
            if(!BVMarker_Review(playerid,id))SendClientMessage(playerid,COLOR_INFO,"Метка недоступна. Для черновика подойдите на 12 м и проверьте ID. Нужна свежая позиция пешком на улице.");
        }
        else if((!strcmp(action,"publish",true) || !strcmp(action,"deactivate",true)) && BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,id)){
            new bool:publish=!strcmp(action,"publish",true);
            if(BVMarker_Change(playerid,id,publish,cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,publish ? "Метка опубликована в GPS.":"Метка отправлена в архив.");
            else SendClientMessage(playerid,COLOR_INFO,"Метка не изменена. Проверьте права, повторите review для этого ID и укажите причину.");
        }
        else SendClientMessage(playerid,COLOR_INFO,"Синтаксис: /gpsmarker");
    }
    return 1;
}
