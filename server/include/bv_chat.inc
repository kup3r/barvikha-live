// UTF-8 source. prepare.py compiles a Windows-1251 copy for Russian SA-MP.
#define BV_CHAT_NEAR (0)
#define BV_CHAT_NRP (1)
#define BV_CHAT_FAMILY (2)
#define BV_CHAT_VIP (3)
#define BV_CHAT_ADMIN (4)
#define BV_CHAT_WORK (5)
new gChatVIP[MAX_PLAYERS], gChatAdmin[MAX_PLAYERS];
new gChatFamily[MAX_PLAYERS], gChatWork[MAX_PLAYERS], gChatLast[MAX_PLAYERS];

stock BVChat_Reset(playerid)
{
    gChatVIP[playerid]=0; gChatAdmin[playerid]=0;
    gChatFamily[playerid]=0; gChatWork[playerid]=0; gChatLast[playerid]=0;
}
// Call from the future account/permissions module after authenticated login.
stock BVChat_SetVIP(playerid,value) {gChatVIP[playerid]=value>0;}
stock BVChat_SetAdminLevel(playerid,value) {gChatAdmin[playerid]=value>0 ? value:0;}
stock BVChat_SetFamily(playerid,value) {gChatFamily[playerid]=value>0 ? value:0;}
stock BVChat_SetWork(playerid,value) {gChatWork[playerid]=value>0 ? value:0;}

stock bool:BVChat_Authorized(channel,vip,admin,family,work)
{
    switch(channel)
    {
        case BV_CHAT_NEAR, BV_CHAT_NRP:return true;
        case BV_CHAT_FAMILY:return family>0;
        case BV_CHAT_VIP:return vip>0;
        case BV_CHAT_ADMIN:return admin>0;
        case BV_CHAT_WORK:return work>0;
    }
    return false;
}
stock bool:BVChat_Recipient(channel,svip,sadmin,sfamily,swork,rvip,radmin,rfamily,rwork)
{
    if(!BVChat_Authorized(channel,svip,sadmin,sfamily,swork))return false;
    switch(channel)
    {
        case BV_CHAT_NEAR, BV_CHAT_NRP:return true;
        case BV_CHAT_FAMILY:return sfamily==rfamily;
        case BV_CHAT_VIP:return rvip>0;
        case BV_CHAT_ADMIN:return radmin>0;
        case BV_CHAT_WORK:return swork==rwork;
    }
    return false;
}
stock BVChat_Send(playerid,channel,const input[])
{
    if(!gEntered[playerid])return 1;
    if(!BVChat_Authorized(channel,gChatVIP[playerid],gChatAdmin[playerid],gChatFamily[playerid],gChatWork[playerid]))
    {
        SendClientMessage(playerid,0xEBAC60FF,"Нет доступа к этому каналу. Права выдаются сервером.");return 1;
    }
    new text[101],length=strlen(input),start=0;
    while(start<length && input[start]==' ')start++;
    while(length>start && input[length-1]==' ')length--;
    if(length==start)return 1;
    if(length-start>100){SendClientMessage(playerid,0xEBAC60FF,"Максимум 100 символов в сообщении.");return 1;}
    for(new j=start;j<length;j++)
    {
        if(input[j]<32){SendClientMessage(playerid,0xEBAC60FF,"Служебные символы запрещены.");return 1;}
        // A player cannot inject SA-MP colour markup into another player's feed.
        text[j-start]=input[j]=='{' ? '(':input[j]=='}' ? ')':input[j];
    }
    new tick=GetTickCount();
    if(gChatLast[playerid]!=0 && tick-gChatLast[playerid]<1000)
    {SendClientMessage(playerid,0xEBAC60FF,"Подождите секунду перед следующим сообщением.");return 1;}
    gChatLast[playerid]=tick;
    new name[MAX_PLAYER_NAME+1],message[145],color=0xFFFFFFFF;
    BVName_GetDisplay(playerid,name,sizeof name);
    switch(channel)
    {
        case BV_CHAT_NEAR: {format(message,sizeof message,"%s[%d]: %s",name,playerid,text);}
        case BV_CHAT_NRP: {format(message,sizeof message,"(( %s[%d]: %s ))",name,playerid,text);color=0xC5C5C5FF;}
        case BV_CHAT_FAMILY: {format(message,sizeof message,"[Семья] %s[%d]: %s",name,playerid,text);color=0xB8DB88FF;}
        case BV_CHAT_VIP: {format(message,sizeof message,"[VIP] %s[%d]: %s",name,playerid,text);color=0xF2CC68FF;}
        case BV_CHAT_ADMIN: {format(message,sizeof message,"[Админ] %s[%d]: %s",name,playerid,text);color=0xED9696FF;}
        case BV_CHAT_WORK: {format(message,sizeof message,"[Работа] %s[%d]: %s",name,playerid,text);color=0x8ACCE8FF;}
    }
    new Float:x,Float:y,Float:z;GetPlayerPos(playerid,x,y,z);
    for(new target=0;target<MAX_PLAYERS;target++)
    {
        if(!IsPlayerConnected(target) || !gEntered[target])continue;
        if(!BVChat_Recipient(channel,gChatVIP[playerid],gChatAdmin[playerid],gChatFamily[playerid],gChatWork[playerid],
            gChatVIP[target],gChatAdmin[target],gChatFamily[target],gChatWork[target]))continue;
        if(channel==BV_CHAT_NEAR || channel==BV_CHAT_NRP)
        {
            if(GetPlayerInterior(target)!=GetPlayerInterior(playerid) || GetPlayerVirtualWorld(target)!=GetPlayerVirtualWorld(playerid))continue;
            if(!IsPlayerInRangeOfPoint(target,20.0,x,y,z))continue;
        }
        SendClientMessage(target,color,message);
    }
    return 1;
}
stock BVChat_Command(playerid,const cmdtext[])
{
    new end=0;while(cmdtext[end]!=0 && cmdtext[end]!=' ')end++;
    new command[16];if(end>=sizeof command)return 0;
    strmid(command,cmdtext,0,end,sizeof command);
    new channel=-1;
    if(!strcmp(command,"/b",true))channel=BV_CHAT_NRP;
    else if(!strcmp(command,"/fam",true))channel=BV_CHAT_FAMILY;
    else if(!strcmp(command,"/vip",true))channel=BV_CHAT_VIP;
    else if(!strcmp(command,"/a",true))channel=BV_CHAT_ADMIN;
    else if(!strcmp(command,"/work",true))channel=BV_CHAT_WORK;
    if(channel<0)return 0;
    if(cmdtext[end]==0){SendClientMessage(playerid,COLOR_INFO,"Укажите сообщение после команды канала.");return 1;}
    return BVChat_Send(playerid,channel,cmdtext[end+1]);
}
// Hosting console only. No in-game command grants roles; assignments last until
// disconnect/restart and will be replaced by the future authenticated accounts.
stock BVChat_Console(const cmd[])
{
    if(strcmp(cmd,"chatrole",true,8)!=0 || (cmd[8]!=0 && cmd[8]!=' '))return 0;
    new words[4][24],part=0,pos=0;
    for(new i=0;cmd[i]!=0;i++)
    {
        if(cmd[i]==' '){if(pos>0){words[part][pos]=0;part++;pos=0;if(part>3){print("Usage: chatrole ID vip|admin|work VALUE");return 1;}}}
        else {if(pos>=23)return 1;words[part][pos++]=cmd[i];}
    }
    if(part!=3 || pos==0){print("Usage: chatrole ID vip|admin|work VALUE");return 1;}
    for(new p=1;p<=3;p+=2)
    {
        if(strlen(words[p])>7){print("ID or VALUE is too large.");return 1;}
        for(new k=0;words[p][k]!=0;k++)if(words[p][k]<'0' || words[p][k]>'9'){print("ID and VALUE must be non-negative integers.");return 1;}
    }
    new id=strval(words[1]),value=strval(words[3]);
    if(id<0 || id>=MAX_PLAYERS || !IsPlayerConnected(id) || !gEntered[id]){print("Player is not in game.");return 1;}
    if(value<0 || value>1000000){print("VALUE out of range.");return 1;}
    if(!strcmp(words[2],"vip",true))BVChat_SetVIP(id,value);
    else if(!strcmp(words[2],"admin",true))BVChat_SetAdminLevel(id,value);
    else if(!strcmp(words[2],"family",true)){print("Family chat access follows persisted membership.");return 1;}
    else if(!strcmp(words[2],"work",true))BVChat_SetWork(id,value);
    else {print("Unknown role: vip|admin|work");return 1;}
    printf("[Barvikha chat] session role assigned: player=%d role=%s value=%d",id,words[2],value);
    SendClientMessage(id,COLOR_INFO,"Права чата обновлены сервером.");return 1;
}
