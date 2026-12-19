// Existing price bands, authored locations. No vehicle assets or model mappings are created here.
public bool:BVDealer_MigrateShowrooms() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS dealer_showrooms(tier INTEGER PRIMARY KEY CHECK(tier BETWEEN 0 AND 2),marker_seq INTEGER NOT NULL UNIQUE REFERENCES business_listings(marker_seq),revision INTEGER NOT NULL CHECK(revision BETWEEN 1 AND 2000000000),changed_by INTEGER NOT NULL REFERENCES accounts(id),changed_at INTEGER NOT NULL)");
}
stock bool:BVDealer_ShowroomMarker(marker,data[BV_MARKER_ROW]) {
    new category,price,bread,revision,buyer;
    return BVBusiness_Listing(marker,data,category,price,bread,revision,buyer) && category==BV_BUSINESS_GENERAL;
}
public bool:BVDealer_ResolveShowroom(tier,&marker,&revision,name[],size,&Float:x,&Float:y,&Float:z) {
    marker=0;revision=0;name[0]=0;
    if(tier<0 || tier>=sizeof gDealerTierTitle)return false;
    new query[155];format(query,sizeof query,"SELECT marker_seq,revision FROM dealer_showrooms WHERE tier=%d",tier);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)==0){
        BVDB_Free(r);marker=8;
        BVDealer_LegacyShowroom(name,size,x,y,z);return true;
    }
    new seq=BVDB_Int(r,"marker_seq");revision=BVDB_Int(r,"revision");BVDB_Free(r);
    if(seq<1 || seq>BV_MARKER_LAST-BV_MARKER_OFFSET || revision<1)return false;
    new data[BV_MARKER_ROW];marker=seq+BV_MARKER_OFFSET;
    if(!BVDealer_ShowroomMarker(marker,data))return false;
    x=data[mkX];y=data[mkY];z=data[mkZ];format(name,size,"%s",data[mkName]);return true;
}
stock bool:BVDealer_SetShowroom(playerid,tier,marker,const input[]) {
    new data[BV_MARKER_ROW],reason[101],query[510],detail[145];
    if(!BVBusiness_Player(playerid) || !BVStaff_Level(playerid,6) || tier<0 || tier>=sizeof gDealerTierTitle ||
       !BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 || !BV_Begin())return false;
    if(!BVDealer_ShowroomMarker(marker,data)){BV_Rollback();return false;}
    new actor=gA[playerid][aID];
    format(query,sizeof query,"INSERT INTO dealer_showrooms(tier,marker_seq,revision,changed_by,changed_at) VALUES(%d,%d,1,%d,%d) ON CONFLICT(tier) DO UPDATE SET marker_seq=excluded.marker_seq,revision=revision+1,changed_by=excluded.changed_by,changed_at=excluded.changed_at WHERE revision<2000000000",
        tier,marker-BV_MARKER_OFFSET,actor,gettime());
    format(detail,sizeof detail,"tier:%d marker:%d reason:%s",tier+1,marker,reason);
    if(!BVBusiness_Changed(query) || !BV_Audit(actor,"dealer_showroom_set",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    return true;
}
public BVDealer_ShowroomCommand(playerid,const command[]) {
    new cursor,head[15],action[13],word[13],tier,marker,revision,name[29],Float:x,Float:y,Float:z;
    if(!BV2_Word(command,cursor,head,sizeof head) || (strcmp(head,"/dealer",true) && strcmp(head,"/autoshop",true)))return 0;
    if(!BVBusiness_Player(playerid))return 1;
    if(!command[cursor]){BVDealer_Menu(playerid);return 1;}
    if(BV2_Word(command,cursor,action,sizeof action) && BV2_Word(command,cursor,word,sizeof word) &&
       BV2_Number(word,tier) && tier>=1 && tier<=3){
        if(!strcmp(action,"gps",true) && !command[cursor]){
            if(BVDealer_ResolveShowroom(tier-1,marker,revision,name,sizeof name,x,y,z))BV2_GPS(playerid,marker);
            else SendClientMessage(playerid,COLOR_INFO,"Точка этого класса сейчас недоступна.");
            return 1;
        }
        if(!strcmp(action,"set",true)){
            new bool:ok=BV2_Word(command,cursor,word,sizeof word) && BV2_Number(word,marker) &&
                BVDealer_SetShowroom(playerid,tier-1,marker,command[cursor]);
            SendClientMessage(playerid,COLOR_INFO,ok ? "Точка автосалона настроена.":
                "Нужны /alogin, роль 6, отдельный опубликованный бизнес типа general и причина.");
            return 1;
        }
    }
    SendClientMessage(playerid,COLOR_INFO,"/dealer | /dealer gps 1|2|3 (бюджет, средний, премиум)");
    if(BVStaff_Level(playerid,6))SendClientMessage(playerid,COLOR_INFO,"/dealer set 1|2|3 ID_МЕТКИ причина");
    return 1;
}
