// Optional guide, unlocked by real gameplay events in a fixed order.
#define BV_QUEST_DIALOG_BASE (6400)
#define BV_QUEST_DIALOG_COUNT (200)
#define BV_QUEST_STATION (5)
#define BV_QUEST_REWARD (200)
#define BV_QUEST_INTENT_SECONDS (60)

new gQuestDialog[MAX_PLAYERS],gQuestSerial[MAX_PLAYERS],gQuestIntent[MAX_PLAYERS][5];

public bool:BVQuest_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS starter_quest(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),stage INTEGER NOT NULL CHECK(stage BETWEEN 1 AND 5),started_at INTEGER NOT NULL,updated_at INTEGER NOT NULL,claimed_at INTEGER,CHECK((stage=5 AND claimed_at IS NOT NULL) OR (stage<5 AND claimed_at IS NULL)))");
}
stock BVQuest_Reset(playerid) {gQuestDialog[playerid]=0;}
stock bool:BVQuest_Player(playerid) {
    return BVAuth_Logged(playerid) && gEntered[playerid] && gSpawned[playerid] && gA[playerid][aHealth]>0.0 &&
        gA[playerid][aID]>0 && gA[playerid][aSession]>0;
}
stock BVQuest_Stage(account) {
    new query[240],stage;
    format(query,sizeof query,"SELECT COALESCE(max(stage),0) AS value FROM starter_quest WHERE account_id=%d",account);
    return BV_Int(query,stage) ? stage:-1;
}
// Stage 2 to 3 and 3 to 4 join the existing paid job/bank transaction. If the quest
// is absent or at another stage this is an ordinary successful no-op.
stock bool:BVQuest_InTxAdvance(account,expected,&advanced) {
    advanced=0;
    if(!gInTransaction || expected<1 || expected>3)return false;
    new query[250];
    format(query,sizeof query,"UPDATE starter_quest SET stage=stage+1,updated_at=%d WHERE account_id=%d AND stage=%d",gettime(),account,expected);
    return BV_SQL(query) && BV_Int("SELECT changes() AS value",advanced);
}
stock BVQuest_Arrived(playerid,site) {
    if(site!=BV_QUEST_STATION || !BVQuest_Player(playerid) || gStaffFrozen[playerid] ||
       GetPlayerInterior(playerid)!=0 || GetPlayerVirtualWorld(playerid)!=0 || gGPSNext[playerid]!=site)return;
    new age=gettime()-gLastPacket[playerid];
    if(age<0 || age>3 || BVQuest_Stage(gA[playerid][aID])!=1 || !BV_Begin())return;
    // Called only by the real GPS arrival path, which rechecks server position.
    new advanced;
    if(!BVQuest_InTxAdvance(gA[playerid][aID],1,advanced) || !BV_Commit()){BV_Rollback();return;}
    if(advanced)SendClientMessage(playerid,COLOR_INFO,"Первые шаги: вокзал найден. Теперь завершите заказ через /jobs. Подробности: /quests.");
}
stock bool:BVQuest_Start(playerid) {
    if(!BVQuest_Player(playerid) || !BV_Begin())return false;
    new account=gA[playerid][aID],now=gettime(),query[290],changes;
    format(query,sizeof query,"INSERT OR IGNORE INTO starter_quest(account_id,stage,started_at,updated_at) VALUES(%d,1,%d,%d)",account,now,now);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 ||
       !BV_Audit(account,"starter_quest_started") || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVQuest_Claim(playerid) {
    if(!BVQuest_Player(playerid) || !BV_Begin())return false;
    new account=gA[playerid][aID],now=gettime(),query[320],key[64],changes,cash;
    format(query,sizeof query,"SELECT cash AS value FROM accounts WHERE id=%d",account);
    if(!BV_Int(query,cash) || cash<0 || cash>BV_MONEY_LIMIT-BV_QUEST_REWARD){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE starter_quest SET stage=5,updated_at=%d,claimed_at=%d WHERE account_id=%d AND stage=4 AND claimed_at IS NULL",now,now,account);
    format(key,sizeof key,"starter_quest:%d:1",account);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 ||
       !BVWallet_InTxCredit(account,BV_QUEST_REWARD,key,"starter_quest") || !BV_Audit(account,"starter_quest_claimed",key) || !BV_Commit()){BV_Rollback();return false;}
    gA[playerid][aCash]=cash+BV_QUEST_REWARD;ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);
    return true;
}
stock BVQuest_Show(playerid) {
    if(!BVQuest_Player(playerid))return SendClientMessage(playerid,COLOR_INFO,"Первые шаги откроются после входа в игру.");
    new stage=BVQuest_Stage(gA[playerid][aID]),body[490],button[12];
    if(stage<0)return SendClientMessage(playerid,COLOR_INFO,"Не удалось открыть задания. Повторите позже.");
    switch(stage){
        case 0:{
            format(body,sizeof body,"Три первых задания: добраться до вокзала, выполнить заказ и пополнить свой банковский счёт. Награда: %d игровых руб. за все три. Задания необязательны.",BV_QUEST_REWARD);
            format(button,sizeof button,"Начать");
        }
        case 1:{
            format(body,sizeof body,"1/3 · Знакомство с городом\n\nПоставьте GPS до железнодорожного вокзала и доберитесь до метки в основном мире. Открытие карты само по себе не засчитывается.");
            format(button,sizeof button,"Маршрут");
        }
        case 2:{
            format(body,sizeof body,"2/3 · Первый заказ\n\nУ остановки (/gps 4) откройте /jobs и выберите курьера или подсобного рабочего. У каждой задачи дождитесь готовности и сдайте этап через /work. Нужен один полный заказ из трёх этапов и свободная ячейка для рабочего предмета.");
            format(button,sizeof button,"Работы");
        }
        case 3:{
            format(body,sizeof body,"3/3 · Свой банковский счёт\n\nВнесите любую допустимую сумму от 1 руб. через /deposit или в меню банка, затем подтвердите. Это ваши деньги: их можно снять позже.");
            format(button,sizeof button,"Банк");
        }
        case 4:{
            format(body,sizeof body,"Все три задания выполнены. Заберите %d игровых руб. Награда выдаётся только один раз на аккаунт.",BV_QUEST_REWARD);
            format(button,sizeof button,"Забрать");
        }
        default:{
            format(body,sizeof body,"Все три задания выполнены, награда уже получена. Дальше: /mm, /jobs, /gps, /family.");
            format(button,sizeof button,"Закрыть");
        }
    }
    gQuestSerial[playerid]=(gQuestSerial[playerid]+1)%BV_QUEST_DIALOG_COUNT;
    gQuestDialog[playerid]=BV_QUEST_DIALOG_BASE+gQuestSerial[playerid];
    gQuestIntent[playerid][0]=gA[playerid][aID];gQuestIntent[playerid][1]=gA[playerid][aSession];
    gQuestIntent[playerid][2]=gAuthEpoch[playerid];gQuestIntent[playerid][3]=gettime();gQuestIntent[playerid][4]=stage;
    ShowPlayerDialog(playerid,gQuestDialog[playerid],DIALOG_STYLE_MSGBOX,"Первые шаги",body,button,stage<5 ? "Отмена":"");
    return 1;
}
stock BVQuest_Reply(playerid,dialogid,response) {
    if(dialogid<BV_QUEST_DIALOG_BASE || dialogid>=BV_QUEST_DIALOG_BASE+BV_QUEST_DIALOG_COUNT || dialogid!=gQuestDialog[playerid])return 0;
    BVQuest_Reset(playerid);
    new age=gettime()-gQuestIntent[playerid][3];
    if(!response || !BVQuest_Player(playerid) || age<0 || age>=BV_QUEST_INTENT_SECONDS ||
       gQuestIntent[playerid][0]!=gA[playerid][aID] || gQuestIntent[playerid][1]!=gA[playerid][aSession] || gQuestIntent[playerid][2]!=gAuthEpoch[playerid])return 1;
    new stage=BVQuest_Stage(gA[playerid][aID]);
    if(stage!=gQuestIntent[playerid][4])return BVQuest_Show(playerid);
    switch(stage){
        case 0:{
            if(BVQuest_Start(playerid))return BVQuest_Show(playerid);
            SendClientMessage(playerid,COLOR_INFO,"Не удалось начать задания. Повторите /quests.");
        }
        case 1:BV2_GPS(playerid,BV_QUEST_STATION);
        case 2:BVJobs_Menu(playerid);
        case 3:BVBank_Menu(playerid);
        case 4:{
            if(!BVQuest_Claim(playerid))SendClientMessage(playerid,COLOR_INFO,"Награда не выдана. Проверьте лимит наличных и повторите /quests.");
            else{
                new line[120];format(line,sizeof line,"Первые шаги завершены. Получено %d игровых руб.",BV_QUEST_REWARD);
                SendClientMessage(playerid,COLOR_INFO,line);return BVQuest_Show(playerid);
            }
        }
    }
    return 1;
}
stock BVQuest_Command(playerid,const cmd[]) {
    if(strcmp(cmd,"/quests",true) && strcmp(cmd,"/quest",true))return 0;
    BVQuest_Show(playerid);return 1;
}
