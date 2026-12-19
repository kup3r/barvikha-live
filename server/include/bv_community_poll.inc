// Session-local, staff-curated city polls; no player identity in the results.
#define BV_COMMUNITY_FIRST (10000)
#define BV_COMMUNITY_END (12000)
#define BV_COMMUNITY_VOTERS (256)
#define BV_COMMUNITY_TOPICS (3)

enum BV_COMMUNITY_INTENT {ciDialog,ciAccount,ciAuth,ciSession,ciPoll,ciIssued}
new gCommunityIntent[MAX_PLAYERS][BV_COMMUNITY_INTENT],gCommunitySerial[MAX_PLAYERS];
new gCommunityTopic,gCommunityPoll,gCommunityAuthor,gCommunityUntil,gCommunityPublished;
new gCommunityAccounts[BV_COMMUNITY_VOTERS],gCommunityCount,gCommunityTotals[3];

stock BVCommunity_Reset(playerid) {gCommunityIntent[playerid][ciDialog]=0;}

stock bool:BVCommunity_Ready(playerid) {
    return BVAuth_Logged(playerid) && gEntered[playerid] && gSpawned[playerid] && gA[playerid][aSession]>0;
}

stock bool:BVCommunity_Open(now) {return gCommunityTopic>0 && now>=gCommunityPublished && now<gCommunityUntil;}

stock BVCommunity_Text(topic,index,out[],size) {
    switch(topic){
        case 1:switch(index){
            case -1:format(out,size,"Какое городское мероприятие провести следующим?");
            case 0:format(out,size,"Автовыставка");
            case 1:format(out,size,"Городская викторина");
            case 2:format(out,size,"Тур по городу");
        }
        case 2:switch(index){
            case -1:format(out,size,"Когда обычно удобно участвовать в городских мероприятиях?");
            case 0:format(out,size,"Днём");
            case 1:format(out,size,"Ранним вечером");
            case 2:format(out,size,"Поздним вечером");
        }
        case 3:switch(index){
            case -1:format(out,size,"Какое направление RP развивать в городе?");
            case 0:format(out,size,"Работы и профессии");
            case 1:format(out,size,"Семьи и клубы");
            case 2:format(out,size,"Городские услуги");
        }
    }
}
stock bool:BVCommunity_Voted(account) {
    for(new i=0;i<gCommunityCount;i++)if(gCommunityAccounts[i]==account)return true;
    return false;
}
stock bool:BVCommunity_Start(playerid,topic,minutes) {
    new now=gettime();
    if(!BVCommunity_Ready(playerid) || !BVStaff_Level(playerid,4) || topic<1 || topic>BV_COMMUNITY_TOPICS ||
       minutes<5 || minutes>120 || BVCommunity_Open(now) || (gCommunityPublished && now-gCommunityPublished<120) ||
       gCommunityPoll>=2147483646)return false;
    new detail[64];format(detail,sizeof detail,"poll:%d topic:%d duration:%d",gCommunityPoll+1,topic,minutes);
    if(!BV_Audit(gA[playerid][aID],"community_poll_opened",detail))return false;
    gCommunityPoll++;gCommunityTopic=topic;gCommunityAuthor=gA[playerid][aID];gCommunityPublished=now;
    gCommunityUntil=now+minutes*60;gCommunityCount=0;
    for(new i=0;i<3;i++)gCommunityTotals[i]=0;
    return true;
}
stock bool:BVCommunity_Close(playerid) {
    new now=gettime();
    if(!BVCommunity_Ready(playerid) || !BVStaff_Level(playerid,4) || !BVCommunity_Open(now) ||
       (gA[playerid][aID]!=gCommunityAuthor && !BVStaff_Level(playerid,6)))return false;
    new detail[48];format(detail,sizeof detail,"poll:%d total:%d",gCommunityPoll,gCommunityCount);
    if(!BV_Audit(gA[playerid][aID],"community_poll_closed",detail))return false;
    gCommunityUntil=now;return true;
}
stock BVCommunity_Show(playerid) {
    BVCommunity_Reset(playerid);
    if(!BVCommunity_Ready(playerid))return;
    new now=gettime(),question[92],options[3][40],body[410],title[64];
    if(!gCommunityTopic){
        ShowPlayerDialog(playerid,BV_COMMUNITY_FIRST,DIALOG_STYLE_MSGBOX,"Городское голосование",
            "Опросов пока нет. Здесь можно голосовать за идеи города.", "Закрыть","");
        return;
    }
    BVCommunity_Text(gCommunityTopic,-1,question,sizeof question);
    for(new i=0;i<3;i++)BVCommunity_Text(gCommunityTopic,i,options[i],sizeof options[]);
    if(!BVCommunity_Open(now)){
        format(body,sizeof body,"%s\n\n%s: %d\n%s: %d\n%s: %d\n\nВсего голосов: %d",question,
            options[0],gCommunityTotals[0],options[1],gCommunityTotals[1],options[2],gCommunityTotals[2],gCommunityCount);
        ShowPlayerDialog(playerid,BV_COMMUNITY_FIRST,DIALOG_STYLE_MSGBOX,"Итоги городского опроса",body,"Закрыть","");
        return;
    }
    new account=gA[playerid][aID],seconds=gCommunityUntil-now;
    new bool:voted=BVCommunity_Voted(account);
    if(voted || gCommunityCount>=BV_COMMUNITY_VOTERS || gCommunitySerial[playerid]>=BV_COMMUNITY_END-BV_COMMUNITY_FIRST-1){
        format(body,sizeof body,"%s\n\n%s\nИтоги будут показаны после завершения. Осталось: %d с.",question,
            voted ? "Вы уже проголосовали.":"Новые голоса временно недоступны.",seconds);
        ShowPlayerDialog(playerid,BV_COMMUNITY_FIRST,DIALOG_STYLE_MSGBOX,"Городское голосование",body,"Закрыть","");
        return;
    }
    new dialog=BV_COMMUNITY_FIRST + ++gCommunitySerial[playerid];
    gCommunityIntent[playerid][ciDialog]=dialog;gCommunityIntent[playerid][ciAccount]=account;
    gCommunityIntent[playerid][ciAuth]=gAuthEpoch[playerid];gCommunityIntent[playerid][ciSession]=gA[playerid][aSession];
    gCommunityIntent[playerid][ciPoll]=gCommunityPoll;gCommunityIntent[playerid][ciIssued]=now;
    format(title,sizeof title,"Голосование #%d · %d с",gCommunityPoll,seconds);
    format(body,sizeof body,"%s\tОтвет\n1\t%s\n2\t%s\n3\t%s",question,options[0],options[1],options[2]);
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_TABLIST_HEADERS,title,body,"Голосовать","Закрыть");
}
stock BVCommunity_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<BV_COMMUNITY_FIRST || dialogid>=BV_COMMUNITY_END)return 0;
    if(dialogid!=gCommunityIntent[playerid][ciDialog])return 1;
    BVCommunity_Reset(playerid);
    if(response!=1 || listitem<0 || listitem>2 || !BVCommunity_Ready(playerid))return 1;
    new account=gA[playerid][aID],now=gettime(),age=now-gCommunityIntent[playerid][ciIssued];
    if(age<0 || age>=60 || !BVCommunity_Open(now) || gCommunityIntent[playerid][ciPoll]!=gCommunityPoll ||
       gCommunityIntent[playerid][ciAccount]!=account || gCommunityIntent[playerid][ciAuth]!=gAuthEpoch[playerid] ||
       gCommunityIntent[playerid][ciSession]!=gA[playerid][aSession] || BVCommunity_Voted(account) ||
       gCommunityCount>=BV_COMMUNITY_VOTERS){
        SendClientMessage(playerid,COLOR_INFO,"Голос не принят. Откройте /poll, чтобы увидеть текущее состояние.");
        return 1;
    }
    gCommunityAccounts[gCommunityCount++]=account;gCommunityTotals[listitem]++;
    SendClientMessage(playerid,COLOR_INFO,"Голос принят. Итоги можно посмотреть в /poll после завершения.");
    return 1;
}
stock BVCommunity_Command(playerid,const cmd[]) {
    new cursor,head[12],action[12],word[12],topic,minutes;
    if(!BV2_Word(cmd,cursor,head,sizeof head) || strcmp(head,"/poll",true))return 0;
    BVCommunity_Reset(playerid);
    if(!cmd[cursor]){BVCommunity_Show(playerid);return 1;}
    if(!BV2_Word(cmd,cursor,action,sizeof action))return 1;
    if(!strcmp(action,"topics",true) && !cmd[cursor]){
        SendClientMessage(playerid,COLOR_INFO,"Темы: 1 — следующее МП; 2 — удобное время; 3 — развитие RP.");
        return 1;
    }
    if(!strcmp(action,"start",true)){
        new bool:ok=BV2_Word(cmd,cursor,word,sizeof word) && BV2_Number(word,topic) &&
            BV2_Word(cmd,cursor,word,sizeof word) && BV2_Number(word,minutes) && !cmd[cursor] &&
            BVCommunity_Start(playerid,topic,minutes);
        SendClientMessage(playerid,COLOR_INFO,ok ? "Опрос открыт. Игроки могут голосовать через /poll." :
            "Не открыт. /poll start ТЕМА МИНУТЫ: /alogin и 4+, /poll topics, 5–120 мин.; один активный опрос.");
        return 1;
    }
    if(!strcmp(action,"close",true) && !cmd[cursor]){
        SendClientMessage(playerid,COLOR_INFO,BVCommunity_Close(playerid) ? "Опрос закрыт. Итоги доступны в /poll." :
            "Опрос не закрыт: требуется автор с /alogin и 4+ либо Основатель.");
        return 1;
    }
    SendClientMessage(playerid,COLOR_INFO,"/poll — текущий опрос или итоги; /poll topics — темы.");
    return 1;
}
