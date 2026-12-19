// Scoped fictional game events: no effects outside the joined, session-bound group.
#define BV_MP_HEALTH (1)
#define BV_MP_ARMOUR (2)
#define BV_MP_FREEZE (4)
#define BV_MP_GEAR (8)
#define BV_MP_HOST_RANK (4)
#define BV_MP_PRIZE_RANK (5)
#define BV_MP_PRIZE_CAP (100000)
#define BV_MP_ITEM (WEAPON:22)
#define BV_MP_SLOT (WEAPON_SLOT:2)
enum BV_MP_EVENT {mpID,mpPhase,mpUntil,mpPublic,mpHost,mpHostAccount,mpStaff,mpHostEpoch,mpWorld,mpInterior,mpRadius,Float:mpX,Float:mpY,Float:mpZ}
enum BV_MP_MEMBER {mmEvent,mmAccount,mmSession,mmEpoch,mmJoined,mmFlags}
enum BV_MP_PRIZE {mpqTicket,mpqEvent,mpqWinner,mpqAccount,mpqAmount,mpqUntil}
new gMP[BV_MP_EVENT],gMPMember[MAX_PLAYERS][BV_MP_MEMBER],gMPPrize[BV_MP_PRIZE],gMPTicket;
new Float:gMPHealth[MAX_PLAYERS],Float:gMPArmour[MAX_PLAYERS],gMPReason[101];

stock bool:BVMP_Player(id) {
    return id>=0 && id<MAX_PLAYERS && IsPlayerConnected(id) && BVAuth_Logged(id) && gEntered[id] &&
        gA[id][aID]>0 && gA[id][aSession]>0;
}
stock bool:BVMP_Host(id,rank=BV_MP_HOST_RANK) {
    return gMP[mpID]>0 && gMP[mpHost]==id && BVMP_Player(id) && gA[id][aID]==gMP[mpHostAccount] &&
        gStaffSession[id]>0 && gStaffSession[id]==gMP[mpStaff] && gAuthEpoch[id]==gMP[mpHostEpoch] && BVStaff_Level(id,rank);
}
stock bool:BVMP_Identity(id) {
    return id>=0 && id<MAX_PLAYERS && gMP[mpID]>0 && gMPMember[id][mmEvent]==gMP[mpID] && gMPMember[id][mmAccount]==gA[id][aID] &&
        gMPMember[id][mmSession]==gA[id][aSession] && gMPMember[id][mmEpoch]==gAuthEpoch[id];
}
stock bool:BVMP_HasEffects(id,flags) {
    return BVMP_Identity(id) && gMPMember[id][mmJoined]>0 && (gMPMember[id][mmFlags]&flags)!=0;
}
stock bool:BVMP_Bound(id) {
    return BVMP_Player(id) && BVMP_Identity(id);
}
stock bool:BVMP_Ready(id,now) {
    if(!BVMP_Player(id))return false;
    new age=now-gLastPacket[id];
    return gSpawned[id] && gA[id][aHealth]>0.0 && !gStaffFrozen[id] && age>=0 && age<=3 && GetPlayerState(id)==PLAYER_STATE_ONFOOT;
}
stock bool:BVMP_Near(id,now) {
    return BVMP_Ready(id,now) && GetPlayerVirtualWorld(id)==gMP[mpWorld] && GetPlayerInterior(id)==gMP[mpInterior] &&
        IsPlayerInRangeOfPoint(id,float(gMP[mpRadius]),gMP[mpX],gMP[mpY],gMP[mpZ]);
}
stock bool:BVMP_Admitted(id,now) {
    return BVMP_Bound(id) && gMPMember[id][mmJoined]>0 && BVMP_Near(id,now);
}
// Saving remains safe even when the disconnect native no longer reports connected.
stock BVMP_Vitals(id,&Float:health,&Float:armour) {
    if(!BVMP_Identity(id) || !gMPMember[id][mmJoined])return;
    if(gMPMember[id][mmFlags]&BV_MP_HEALTH)health=gMPHealth[id];
    if(gMPMember[id][mmFlags]&BV_MP_ARMOUR)armour=gMPArmour[id];
}
// restore: 0 = death, 1 = live exit, 2 = disconnected memory snapshot only.
stock BVMP_Remove(id,restore=1) {
    if(!gMPMember[id][mmEvent])return;
    if(BVMP_Identity(id) && gMPMember[id][mmJoined]){
        new flags=gMPMember[id][mmFlags];
        if(restore){
            if(flags&BV_MP_HEALTH)gA[id][aHealth]=gMPHealth[id];
            if(flags&BV_MP_ARMOUR)gA[id][aArmour]=gMPArmour[id];
        }
        if(IsPlayerConnected(id) && restore!=2){
            if(flags&BV_MP_GEAR)RemovePlayerWeapon(id,BV_MP_ITEM);
            if(restore==1 && gSpawned[id] && gA[id][aHealth]>0.0){
                if(flags&BV_MP_HEALTH)SetPlayerHealth(id,gMPHealth[id]);
                if(flags&BV_MP_ARMOUR)SetPlayerArmour(id,gMPArmour[id]);
                if((flags&BV_MP_FREEZE) && !gStaffFrozen[id])TogglePlayerControllable(id,true);
            }
        }
    }
    for(new k=0;k<_:BV_MP_MEMBER;k++)gMPMember[id][BV_MP_MEMBER:k]=0;
}
stock BVMP_Clear() {
    for(new id=0;id<MAX_PLAYERS;id++)if(gMPMember[id][mmEvent]){
        if(BVMP_Bound(id) && gMPMember[id][mmJoined])SendClientMessage(id,COLOR_INFO,"Мероприятие завершено. Временные эффекты сняты.");
        BVMP_Remove(id,IsPlayerConnected(id) ? 1:2);
    }
    for(new k=0;k<_:BV_MP_EVENT;k++)gMP[BV_MP_EVENT:k]=0;
    gMPPrize[mpqTicket]=0;gMPReason[0]=0;
}
stock BVMP_Pulse(now) {
    if(!gMP[mpID])return;
    if(now>=gMP[mpUntil] || !BVMP_Host(gMP[mpHost])){BVMP_Clear();return;}
    for(new id=0;id<MAX_PLAYERS;id++)if(gMPMember[id][mmJoined] && !BVMP_Admitted(id,now)){
        if(BVMP_Bound(id))SendClientMessage(id,COLOR_INFO,"Вы вышли из зоны или потеряли синхронизацию. Мероприятие для вас завершено.");
        BVMP_Remove(id,IsPlayerConnected(id) ? 1:2);
    }
}
stock BVMP_Depart(id,restore) {
    BVMP_Remove(id,restore);
    if(gMP[mpID] && id==gMP[mpHost])BVMP_Clear();
}

stock bool:BVMP_Create(id,radius,minutes,now) {
    if(gMP[mpID] || radius<15 || radius>80 || minutes<1 || minutes>30 || !BVMP_Ready(id,now) ||
       !BVStaff_Level(id,BV_MP_HOST_RANK) || gStaffSession[id]<1)return false;
    new Float:x,Float:y,Float:z,detail[120],event;
    if(!GetPlayerPos(id,x,y,z) || !BV_Begin())return false;
    format(detail,sizeof detail,"radius:%d minutes:%d world:%d interior:%d",radius,minutes,GetPlayerVirtualWorld(id),GetPlayerInterior(id));
    if(!BV_Audit(gA[id][aID],"mp_created",detail) || !BV_Int("SELECT last_insert_rowid() AS value",event) || event<=0 ||
       !BV_Commit()){BV_Rollback();return false;}
    gMP[mpID]=event;gMP[mpPhase]=1;gMP[mpUntil]=now+minutes*60;gMP[mpHost]=id;gMP[mpHostAccount]=gA[id][aID];
    gMP[mpStaff]=gStaffSession[id];gMP[mpHostEpoch]=gAuthEpoch[id];gMP[mpWorld]=GetPlayerVirtualWorld(id);
    gMP[mpInterior]=GetPlayerInterior(id);gMP[mpRadius]=radius;gMP[mpX]=x;gMP[mpY]=y;gMP[mpZ]=z;
    return true;
}
stock BVMP_Bind(id) {
    gMPMember[id][mmEvent]=gMP[mpID];gMPMember[id][mmAccount]=gA[id][aID];
    gMPMember[id][mmSession]=gA[id][aSession];gMPMember[id][mmEpoch]=gAuthEpoch[id];
    gMPMember[id][mmJoined]=0;gMPMember[id][mmFlags]=0;
}
stock bool:BVMP_Invite(id,target,now) {
    if(!BVMP_Host(id) || gMP[mpPhase]!=1 || target==id || !BVMP_Near(id,now) || !BVMP_Near(target,now) ||
       (BVMP_Bound(target) && gMPMember[target][mmJoined]))return false;
    BVMP_Bind(target);
    new line[125];format(line,sizeof line,"Вас пригласили в мероприятие #%d. Принять: /mp join %d. Игровые эффекты временные.",gMP[mpID],gMP[mpID]);
    SendClientMessage(target,COLOR_INFO,line);return true;
}
stock bool:BVMP_Join(id,event,now) {
    if(event<1 || gMP[mpID]!=event || gMP[mpPhase]!=1 || id==gMP[mpHost] || !BVMP_Near(id,now))return false;
    if(!BVMP_Bound(id)){
        if(!gMP[mpPublic])return false;
        BVMP_Bind(id);
    }
    if(gMPMember[id][mmJoined])return false;
    gMPMember[id][mmJoined]=1;return true;
}
stock bool:BVMP_Start(id,now) {
    if(!BVMP_Host(id) || gMP[mpPhase]!=1 || !BVMP_Near(id,now))return false;
    new count;
    for(new target=0;target<MAX_PLAYERS;target++)if(BVMP_Admitted(target,now))count++;
    if(!count)return false;
    gMP[mpPhase]=2;
    for(new target=0;target<MAX_PLAYERS;target++)if(BVMP_Admitted(target,now))SendClientMessage(target,COLOR_INFO,"Мероприятие началось. Добровольный выход: /mp leave.");
    return true;
}
stock bool:BVMP_ApplyEffect(target,kind,value) {
    new flags=gMPMember[target][mmFlags],Float:before,WEAPON:item,ammo;
    switch(kind){
        case BV_MP_HEALTH:{
            if(!GetPlayerHealth(target,before) || before<=0.0 || before>100.0 || !SetPlayerHealth(target,float(value)))return false;
            if(!(flags&kind))gMPHealth[target]=before;
            gA[target][aHealth]=float(value);gMPMember[target][mmFlags]|=kind;
        }
        case BV_MP_ARMOUR:{
            if(!GetPlayerArmour(target,before) || before<0.0 || before>100.0 || !SetPlayerArmour(target,float(value)))return false;
            if(!(flags&kind))gMPArmour[target]=before;
            gA[target][aArmour]=float(value);gMPMember[target][mmFlags]|=kind;
        }
        case BV_MP_FREEZE:{
            if(!value && !(flags&kind))return false;
            if(!TogglePlayerControllable(target,value==0))return false;
            if(value)gMPMember[target][mmFlags]|=kind;else gMPMember[target][mmFlags]&=~kind;
        }
        case BV_MP_GEAR:{
            // Never overwrite an existing ordinary weapon, or stack event gear.
            if((flags&kind) || !GetPlayerWeaponData(target,BV_MP_SLOT,item,ammo) || item!=WEAPON:0 || ammo>0 ||
               !GivePlayerWeapon(target,BV_MP_ITEM,value))return false;
            gMPMember[target][mmFlags]|=kind;
        }
        default:return false;
    }
    return true;
}
stock bool:BVMP_Effect(id,kind,value,now) {
    if(!BVMP_Host(id) || gMP[mpPhase]!=2 || !BVMP_Near(id,now))return false;
    switch(kind){
        case BV_MP_HEALTH:if(value<1 || value>100)return false;
        case BV_MP_ARMOUR:if(value<0 || value>100)return false;
        case BV_MP_FREEZE:if(value<0 || value>1)return false;
        case BV_MP_GEAR:if(value<1 || value>120)return false;
        default:return false;
    }
    new detail[100],line[110],changed;
    format(detail,sizeof detail,"event:%d effect:%d value:%d",gMP[mpID],kind,value);
    if(!BV_Audit(gA[id][aID],"mp_effect_requested",detail))return false;
    for(new target=0;target<MAX_PLAYERS;target++)if(BVMP_Admitted(target,now) && BVMP_ApplyEffect(target,kind,value))changed++;
    format(line,sizeof line,"Мероприятие #%d: эффект применён к %d участникам.",gMP[mpID],changed);
    SendClientMessage(id,COLOR_INFO,line);return changed>0;
}
stock bool:BVMP_Propose(id,target,amount,const input[],now) {
    new clean[101],line[145];
    if(!BVMP_Host(id,BV_MP_PRIZE_RANK) || gMP[mpPhase]!=2 || !BVMP_Near(id,now) || !BVMP_Admitted(target,now) ||
       target==id || amount<1 || amount>BV_MP_PRIZE_CAP || !BV5_TargetAllowed(id,gA[target][aID]) ||
       gMPTicket>=2000000000 || !BV4_Clean(input,clean,sizeof clean) || strlen(clean)<5)return false;
    gMPPrize[mpqTicket]=++gMPTicket;gMPPrize[mpqEvent]=gMP[mpID];gMPPrize[mpqWinner]=target;
    gMPPrize[mpqAccount]=gA[target][aID];gMPPrize[mpqAmount]=amount;gMPPrize[mpqUntil]=now+30;
    format(gMPReason,sizeof gMPReason,"%s",clean);
    format(line,sizeof line,"Приз: %d руб. аккаунту #%d. Подтвердите: /mp confirm %d (30 сек.).",amount,gMPPrize[mpqAccount],gMPTicket);
    SendClientMessage(id,COLOR_INFO,line);return true;
}
stock bool:BVMP_Pay(id,ticket,now) {
    if(ticket<1 || ticket!=gMPPrize[mpqTicket] || !BVMP_Host(id,BV_MP_PRIZE_RANK) || now>=gMPPrize[mpqUntil] ||
       gMP[mpPhase]!=2 || gMPPrize[mpqEvent]!=gMP[mpID] || !BVMP_Near(id,now))return false;
    gMPPrize[mpqTicket]=0;
    new target=gMPPrize[mpqWinner],account=gMPPrize[mpqAccount],amount=gMPPrize[mpqAmount];
    if(!BVMP_Admitted(target,now) || gA[target][aID]!=account || amount<1 || amount>BV_MP_PRIZE_CAP ||
       !BV5_TargetAllowed(id,account) || !BV_Begin())return false;
    new query[250],key[64],detail[180],changed;
    format(query,sizeof query,"UPDATE accounts SET cash=cash+%d WHERE id=%d AND cash<=%d",amount,account,BV_MONEY_LIMIT-amount);
    format(key,sizeof key,"mp:prize:%d",gMP[mpID]);
    format(detail,sizeof detail,"event:%d winner:%d amount:%d reason:%s",gMP[mpID],account,amount,gMPReason);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 ||
       !BVBank_InTxLedger(account,amount,key,"mp_prize",true) || !BV_Audit(gA[id][aID],"mp_prize",detail) || !BV_Commit()){
        BV_Rollback();return false;
    }
    BV5_SyncCash(account);
    new line[125];format(line,sizeof line,"Мероприятие #%d: приз победителю — %d игровых руб.",gMP[mpID],amount);
    SendClientMessage(target,COLOR_INFO,line);SendClientMessage(id,COLOR_INFO,line);
    BVMP_Clear();return true;
}

stock BVMP_Info(id) {
    new body[570];
    if(gMP[mpID]){
        format(body,sizeof body,"Мероприятие #%d · %s · %d с\nВаша роль: %s\n\nВход рядом с ведущим: /mp join НОМЕР\nВыход: /mp leave. Точка не телепортирует.",gMP[mpID],gMP[mpPhase]==1 ? (gMP[mpPublic] ? "открытый набор":"по приглашению"):"в игре",
            max(0,gMP[mpUntil]-gettime()),BVMP_Bound(id) ? (gMPMember[id][mmJoined] ? "участник":"приглашены"):"не участвуете");
    }else format(body,sizeof body,"Активных мероприятий нет. Ведущий приглашает игроков лично; участие добровольное.");
    if(BVStaff_Level(id,BV_MP_HOST_RANK))strcat(body,"\n\nВедущий: /mp create РАДИУС МИНУТЫ, /mp invite ID, /mp open|lock, /mp start, /mp close.\nПосле старта: /mp hp ЧИСЛО, /mp armour ЧИСЛО, /mp freeze 0|1, /mp gear БОЕПРИПАСЫ.\nПриз (админ 5+): /mp prize ID СУММА ПРИЧИНА, затем /mp confirm НОМЕР.",sizeof body);
    ShowPlayerDialog(id,BV5_NewDialog(id,0),DIALOG_STYLE_MSGBOX,"Мероприятия",body,"Закрыть","");
}
stock BVMP_Command(id,const cmd[]) {
    new cursor,head[8],sub[12],one[14],two[14],a,b,now=gettime(),bool:ok;
    if(!BV2_Word(cmd,cursor,head,sizeof head) || strcmp(head,"/mp",true))return 0;
    if(!BVMP_Player(id))return 1;
    BVMP_Pulse(now);
    if(!BV2_Word(cmd,cursor,sub,sizeof sub)){BVMP_Info(id);return 1;}
    if(!strcmp(sub,"join",true)){
        ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && !cmd[cursor] && BVMP_Join(id,a,now);
    }else if(!strcmp(sub,"leave",true)){
        if(!cmd[cursor] && BVMP_Bound(id) && gMPMember[id][mmJoined]){BVMP_Remove(id);ok=true;}
    }else if(!strcmp(sub,"create",true)){
        ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && BV2_Word(cmd,cursor,two,sizeof two) &&
            BV2_Number(two,b) && !cmd[cursor] && BVMP_Create(id,a,b,now);
    }else if(!strcmp(sub,"invite",true)){
        ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && !cmd[cursor] && BVMP_Invite(id,a,now);
    }else if(!strcmp(sub,"open",true) || !strcmp(sub,"lock",true)){
        if(!cmd[cursor] && gMP[mpPhase]==1 && BVMP_Host(id) && BVMP_Near(id,now)){
            gMP[mpPublic]=!strcmp(sub,"open",true);ok=true;
        }
    }else if(!strcmp(sub,"start",true)){
        ok=!cmd[cursor] && BVMP_Start(id,now);
    }else if(!strcmp(sub,"close",true)){
        if(!cmd[cursor] && BVMP_Host(id)){
            new detail[35];format(detail,sizeof detail,"event:%d",gMP[mpID]);BV_Audit(gA[id][aID],"mp_closed",detail);
            BVMP_Clear();ok=true;
        }
    }else if(!strcmp(sub,"prize",true)){
        if(BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && BV2_Word(cmd,cursor,two,sizeof two) && BV2_Number(two,b) &&
           BVMP_Propose(id,a,b,cmd[cursor],now))return 1;
    }else if(!strcmp(sub,"confirm",true)){
        ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && !cmd[cursor] && BVMP_Pay(id,a,now);
    }else{
        new kind;
        if(!strcmp(sub,"hp",true))kind=BV_MP_HEALTH;
        else if(!strcmp(sub,"armour",true))kind=BV_MP_ARMOUR;
        else if(!strcmp(sub,"freeze",true))kind=BV_MP_FREEZE;
        else if(!strcmp(sub,"gear",true))kind=BV_MP_GEAR;
        if(kind && BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && !cmd[cursor] && BVMP_Effect(id,kind,a,now))return 1;
    }
    SendClientMessage(id,COLOR_INFO,ok ? "Готово. /mp — состояние мероприятия." : "Недоступно: проверьте права, приглашение, радиус и стадию. /mp — помощь.");
    return 1;
}
