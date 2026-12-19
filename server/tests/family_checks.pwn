stock QFamilyRosterPages(family,first,second) {
    // Offline fixtures are inserted out of order and rolled back in this isolated DB.
    if(!BV_Begin()){Check(false,"open isolated roster fixture transaction");return;}
    new query[390],loginHex[49],publicHex[49],body[650],label[70],page,pages,seenFamily;
    BV_Hex("FixturePrivateLogin",loginHex,sizeof loginHex);BV_Hex("Северный_Участник",publicHex,sizeof publicHex);
    new bool:seeded=true;
    for(new slot=8;slot>0;slot--){
        new id=900000+slot;
        format(query,sizeof query,"INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,created_at,updated_at) VALUES(%d,'qa_roster_%d','%s','fixture_no_password','%s',%d,1,1)",id,id,loginHex,publicHex,slot==5 ? 1:0);
        if(!BV_SQL(query))seeded=false;
        format(query,sizeof query,"INSERT INTO family_members(account_id,family_id,joined_at) VALUES(%d,%d,1)",id,family);
        if(!BV_SQL(query))seeded=false;
    }
    Check(seeded,"seed offline family members with durable account IDs in reverse order");
    page=1;
    Check(BVFamily_RosterBody(0,0,page,pages,seenFamily,body,sizeof body)==6 && page==1 && pages==2 && seenFamily==family,"first page is bounded to six rows");
    new low=strfind(body,"#900001 ·"),high=strfind(body,"#900002 ·");
    Check(low>=0 && high>low && strfind(body,"#900005 ·")==-1,"first page is ordered by persisted account ID rather than insertion or online state");
    format(label,sizeof label,"#%d ·",first);low=strfind(body,label);
    format(label,sizeof label,"#%d ·",second);high=strfind(body,label);
    Check(low>=0 && high>low && strfind(body,"Онлайн")>=0 && strfind(body,"Офлайн")>=0,"first page shows real online and offline status with stable order");
    Check(strfind(body,"#900003 · Игрок · Офлайн")>=0 && strfind(body,"FixturePrivateLogin")==-1 && strfind(body,"fixture_no_password")==-1,"offline fallback exposes neither login nor private data");

    BVFamily_Command(0,"/family members");new roster=gMenuDialog[0];
    Check(gMenuAction[0]==BV_FAMILY_ROSTER_PAGE && gFamilyRosterPage[0]==1,"typing family members opens the first roster page");
    BV4_Dialog(0,roster,1,0,"");
    Check(gFamilyRosterPage[0]==2 && strfind(qDialogBody[0],"Страница 2/2")>=0 && !BV4_Dialog(0,roster,1,0,""),"Next opens page two and invalidates the previous dialog response");
    roster=gMenuDialog[0];BV4_Dialog(0,roster,0,0,"");
    Check(gFamilyRosterPage[0]==1 && strfind(qDialogBody[0],"Страница 1/2")>=0,"Back returns to page one");
    BVFamily_Command(0,"/family members 2000000000");
    Check(gFamilyRosterPage[0]==2 && strfind(qDialogBody[0],"Страница 2/2")>=0,"oversized page is clamped before computing SQL offset");
    roster=gMenuDialog[0];BVFamily_Command(0,"/family members 0");
    Check(gMenuDialog[0]==roster && strfind(qSLast[0],"номер страницы от 1")>=0,"zero page is rejected without opening a new dialog");
    page=2;
    Check(BVFamily_RosterBody(0,0,page,pages,seenFamily,body,sizeof body)==4 && strfind(body,"#900005 · Северный_Участник · Офлайн")>=0 && strfind(body,"#900004 ·")==-1 && strfind(body,"#900008 ·")>=0,"last page is partial, disjoint, and exposes only an enabled public offline nickname");
    BV_Rollback();
    Check(Scalar("SELECT count(*) AS value FROM family_members")==2,"extra pagination fixtures leave no persistent accounts in family");
}

stock QFamilyInviteMenu() {
    new dialog=gMenuDialog[1],ticket,firstTicket,cmd[72];
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    format(cmd,sizeof cmd,"/family accept %d",ticket);
    Check(ticket>0 && gMenuDialog[1]==dialog && strfind(qSLast[1],cmd)>=0 && strfind(qSLast[1],"ОПГ")==0,
          "OPG invite identifies the group type without opening unsolicited UI");
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];
    Check(gMenuAction[1]==BV_FAMILY_INVITE_CHOICE && gMenuTarget[1]==ticket && strfind(qDialogTitle[1],"Приглашение в ОПГ")==0 &&
          strfind(qDialogBody[1],"Принять приглашение")>=0 && strfind(qDialogBody[1],"Отклонить приглашение")>=0,
          "family status opens opt-in choices bound to the displayed ticket");
    BV4_Dialog(1,dialog,0,0,"");
    Check(gFamilyInvite[1][fInviteID]==ticket && BVFamily_InviteLive(1),"closing the dialog does not decline or consume the invite");

    BV4_Command(1,"/mm");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,17,"");
    Check(gMenuAction[1]==BV_FAMILY_INVITE_CHOICE && gMenuTarget[1]==ticket,"player menu also opens the family invitation choices");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,2,"");
    Check(gFamilyInvite[1][fInviteID]==ticket && BVFamily_InviteLive(1),"out-of-range invitation choice does not consume the ticket");
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,1,"");
    Check(!gFamilyInvite[1][fInviteID] && !BV4_Dialog(1,dialog,1,0,"") && Scalar("SELECT count(*) AS value FROM family_members")==1,
          "explicit decline consumes only that ticket and old dialog response is one-shot");

    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];gFamilyInvite[1][fUntil]=gettime();
    BV4_Dialog(1,dialog,1,0,"");
    Check(!gFamilyInvite[1][fInviteID] && Scalar("SELECT count(*) AS value FROM family_members")==1,
          "invite expiring after opening the menu cannot join");

    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];gAuthEpoch[1]++;
    BV4_Dialog(1,dialog,1,0,"");
    Check(!gFamilyInvite[1][fInviteID] && Scalar("SELECT count(*) AS value FROM family_members")==1,
          "invite menu cannot join after the recipient session changes");

    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];
    new recipient=gA[1][aID];gA[1][aID]=999999;BV4_Dialog(1,dialog,1,0,"");gA[1][aID]=recipient;
    Check(!gFamilyInvite[1][fInviteID] && Scalar("SELECT count(*) AS value FROM family_members")==1,
          "a replacement account using the same slot cannot accept the old displayed invite");

    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");firstTicket=gFamilyInvite[1][fInviteID];
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];
    format(cmd,sizeof cmd,"/family decline %d",firstTicket);BVFamily_Command(1,cmd);
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    BV4_Dialog(1,dialog,1,0,"");
    Check(ticket>firstTicket && gFamilyInvite[1][fInviteID]==ticket && BVFamily_InviteLive(1) &&
          Scalar("SELECT count(*) AS value FROM family_members")==1,
          "old dialog cannot use or consume a replacement invitation");
    BVFamily_Answer(1,ticket,false);
}

stock QFamilyOpenSend(playerid) {
    BVFamily_Command(playerid,"/family");
    BV4_Dialog(playerid,gMenuDialog[playerid],1,1,"");
    return gMenuDialog[playerid];
}

stock QFamilyLeaderInvite(memberAccount) {
    BV4_Command(0,"/mm");new menu=gMenuDialog[0];BV4_Dialog(0,menu,1,17,"");
    menu=gMenuDialog[0];
    Check(gMenuAction[0]==BV_FAMILY_LEADER_MENU && qDialogStyle[0]==_:DIALOG_STYLE_TABLIST_HEADERS &&
          strfind(qDialogBody[0],"\nУчастники\nПригласить игрока")>=0 &&
          !strcmp(qDialogCancel[0],"Закрыть"),"leader menu exposes separate roster and invite actions through /mm");
    BV4_Dialog(0,menu,1,0,"");
    Check(gMenuAction[0]==BV_FAMILY_ROSTER_PAGE && strfind(qDialogBody[0],"Страница 1/1")>=0,"leader still opens the actual private roster from the first row");
    BVFamily_Command(0,"/family");menu=gMenuDialog[0];BV4_Dialog(0,menu,1,9,"");
    Check(!gFamilySend[0][fsUntil] && !gFamilyInvite[1][fInviteID],"unshown leader row cannot create a draft or invite");
    new dialog=QFamilyOpenSend(0),recipientDialog=gMenuDialog[1],serial=gFamilyInviteSerial;
    Check(gMenuAction[0]==BV_FAMILY_INVITE_INPUT && qDialogStyle[0]==_:DIALOG_STYLE_INPUT &&
          strfind(qDialogBody[0],"онлайн-ID")>=0 && !gFamilyInvite[1][fInviteID],"leader second row opens a typed ID input without sending an invitation");
    BV4_Dialog(0,dialog,0,0,"1");
    Check(gMenuAction[0]==BV_FAMILY_LEADER_MENU && gFamilyInviteSerial==serial &&
          !BV4_Dialog(0,dialog,1,0,"1"),"Back returns to leader menu with no invite and old reply consumed");

    dialog=QFamilyOpenSend(0);BV4_Dialog(0,dialog,1,0,"1 tail");
    Check(gMenuAction[0]==BV_FAMILY_INVITE_INPUT && gMenuDialog[0]!=dialog &&
        gFamilyInviteSerial==serial && strfind(qSLast[0],"Введите только онлайн-ID")==0,
        "malformed ID is rejected and retries with a fresh input dialog");
    dialog=gMenuDialog[0];BV4_Dialog(0,dialog,1,0,"2000000000");
    Check(gMenuAction[0]==BV_FAMILY_INVITE_INPUT && gMenuDialog[0]!=dialog &&
        gFamilyInviteSerial==serial,"out-of-range player ID neither looks up nor sends");
    dialog=QFamilyOpenSend(0);gFamilySend[0][fsUntil]=gettime();BV4_Dialog(0,dialog,1,0,"1");
    Check(gFamilyInviteSerial==serial,"expired leader input cannot send");
    dialog=QFamilyOpenSend(0);gAuthEpoch[0]++;BV4_Dialog(0,dialog,1,0,"1");gAuthEpoch[0]--;
    Check(!gFamilySend[0][fsUntil] && gFamilyInviteSerial==serial,"old connection epoch cannot submit invite form");
    dialog=QFamilyOpenSend(0);gA[0][aSession]++;BV4_Dialog(0,dialog,1,0,"1");gA[0][aSession]--;
    Check(!gFamilySend[0][fsUntil] && gFamilyInviteSerial==serial,"replaced login session cannot submit invite form");
    dialog=QFamilyOpenSend(0);new actor=gA[0][aID];gA[0][aID]=memberAccount;
    BV4_Dialog(0,dialog,1,0,"1");gA[0][aID]=actor;
    Check(gFamilyInviteSerial==serial,"another account in leader's slot cannot use existing composer");
    dialog=QFamilyOpenSend(0);qConnected[1]=false;BV4_Dialog(0,dialog,1,0,"1");qConnected[1]=true;
    Check(gFamilyInviteSerial==serial && strfind(qSLast[0],"Приглашение недоступно")==0,"composer routes through original offline check");
    dialog=QFamilyOpenSend(0);BV4_Dialog(0,dialog,1,0,"0");
    Check(gFamilyInviteSerial==serial,"leader cannot invite themselves via input");

    dialog=QFamilyOpenSend(0);gFamilyInviteNext[0]=0;BV4_Dialog(0,dialog,1,0,"1");
    new ticket=gFamilyInvite[1][fInviteID];
    Check(ticket==serial+1 && BVFamily_InviteLive(1) && gFamilyInvite[1][fAccount]==memberAccount &&
        gMenuDialog[1]==recipientDialog && Scalar("SELECT count(*) AS value FROM family_members")==1 &&
        strfind(qSLast[0],"Приглашение отправлено")==0,"valid typed ID creates exactly the existing opt-in invite without a recipient popup or forced membership");
    Check(!BV4_Dialog(0,dialog,1,0,"1") && gFamilyInvite[1][fInviteID]==ticket,
        "replay of confirmed input does not reissue or replace the live invite");
    BVFamily_Command(1,"/family");
    Check(gMenuAction[1]==BV_FAMILY_INVITE_CHOICE && gMenuTarget[1]==ticket,"recipient sees normal accept/decline choices for GUI-issued ticket");
    BV4_Dialog(1,gMenuDialog[1],1,1,"");
    Check(!gFamilyInvite[1][fInviteID] && Scalar("SELECT count(*) AS value FROM family_members")==1,
        "recipient can decline the GUI-issued ticket normally");
    gFamilyInviteNext[0]=0;
}

stock QFamilyOpG(first,second) {
    new id,leader,name[25],dialog;
    BVFamily_Command(0,"/opg create Неверное_Имя");
    Check(Scalar("SELECT count(*) AS value FROM families")==0,"OPG uses the existing strict fictional family name rules");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_family_opg_fail BEFORE INSERT ON family_opg BEGIN SELECT RAISE(ABORT,'fixture'); END"),
          "seed failure in subtype write after family and membership were inserted");
    BVFamily_Command(0,"/opg create Тихий Берег");
    Check(Scalar("SELECT count(*) AS value FROM families")==0 && Scalar("SELECT count(*) AS value FROM family_members")==0 &&
          Scalar("SELECT count(*) AS value FROM family_opg")==0,"OPG classification failure rolls back the family and sole membership together");
    BV_SQL("DROP TRIGGER qa_family_opg_fail");
    BVFamily_Command(0,"/opg create Тихий Берег");
    Check(BVFamily_Get(first,id,leader,name,sizeof name) && leader==first && !strcmp(name,"Тихий Берег") &&
          gMenuAction[0]==BV_FAMILY_ROSTER_OPEN && strfind(qDialogBody[0],"лидер")>=0 &&
          Scalar("SELECT count(*) AS value FROM family_opg")==1,"explicit command creates the group, founder and private roster entry");
    BVFamily_Command(1,"/opg");
    Check(gMenuAction[1]==0 && strfind(qDialogBody[1],"Тихий Берег")<0 && strfind(qDialogBody[1],"Вы не состоите")>=0,
          "non-member does not learn the name or role of another group");
    dialog=gMenuDialog[1];gEntered[1]=false;BVFamily_Command(1,"/opg");gEntered[1]=true;
    Check(gMenuDialog[1]==dialog,"an unauthenticated world entry never opens an OPG menu");
    BVFamily_Command(1,"/family create ТИХИЙ БЕРЕГ");
    Check(Scalar("SELECT count(*) AS value FROM families")==1,"ordinary families and OPG share the case-insensitive name namespace");
    BVFamily_Command(1,"/family create Речной Клуб");
    BVFamily_Command(1,"/opg create Новая Группа");
    BVFamily_Command(1,"/opg");
    Check(BVFamily_Get(second,id,leader,name,sizeof name) && !strcmp(name,"Речной Клуб") && gMenuAction[1]==0 &&
          strfind(qDialogBody[1],"Тихий Берег")<0 && Scalar("SELECT count(*) AS value FROM family_members")==2 &&
          Scalar("SELECT count(*) AS value FROM family_opg")==1,"ordinary membership prevents creating a second group and cannot show somebody else's roster");
    BVFamily_Command(0,"/family disband confirm");BVFamily_Command(1,"/family disband confirm");
    Check(Scalar("SELECT count(*) AS value FROM family_opg")==0 && Scalar("SELECT count(*) AS value FROM family_members")==0 &&
          Scalar("SELECT count(*) AS value FROM families")==0 && !gChatFamily[0] && !gChatFamily[1],
          "normal sole-member disband also cascades the OPG subtype and removes chat access");
}
stock QFamilyOpGAdmin(first,second) {
    new family,leader,name[25],role,query[220],cmd[100],notice[101],hidden[101],page=1,pages,rosterFamily,roster[650];
    BVFamily_Command(0,"/opg create Маяк Севера");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && family>0 && leader==first &&
          BVOPG_Role(family,first,role) && role==BV_OPG_LEADER,"only an explicit group founder receives leader authority");
    BVFamily_Command(1,"/family create Городской Клуб");
    Check(!BVOPG_SetNotice(1,"Моя семья",false) && !BVOPG_SetCoordinator(1,first,true) &&
          !BVOPG_GetNotice(1,family,hidden,sizeof hidden) && !hidden[0],"ordinary family leaders cannot mutate or read OPG administration");
    format(cmd,sizeof cmd,"/opg appoint %d",second);BVFamily_Command(0,cmd);
    Check(Scalar("SELECT count(*) AS value FROM family_opg_coordinators")==0,"a different group's member is not an eligible coordinator");
    BVFamily_Command(1,"/family disband confirm");
    new beforeAudit=Scalar("SELECT count(*) AS value FROM audit WHERE kind='opg_notice_written'");
    BVFamily_Command(0,"/opg notice Сбор в 18:00 {FF00FF}'");
    Check(BVOPG_GetNotice(0,family,notice,sizeof notice) && !strcmp(notice,"Сбор в 18:00 (FF00FF)'") &&
          Scalar("SELECT count(*) AS value FROM audit WHERE kind='opg_notice_written'")==beforeAudit+1,"leader writes plain Cyrillic notice; markup cannot impersonate system text");
    Check(BVOPG_GetNotice(1,family,hidden,sizeof hidden)==false && !hidden[0],"outsiders cannot retrieve even a known group's notice");
    BVFamily_Command(1,"/opg");Check(strfind(qDialogBody[1],"Сбор в 18:00")==-1 && strfind(qDialogBody[1],"Маяк Севера")==-1,"outsider menu never publishes the private board");
    Check(Scalar("SELECT count(*) AS value FROM audit WHERE kind='opg_notice_written' AND length(detail_hex)>40")==0,"audit stores only group metadata, never board text");
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");
    Check(BVFamily_Answer(1,gFamilyInvite[1][fInviteID],true),"existing opted-in family invitation still joins the OPG");
    BVFamily_Command(1,"/opg");
    Check(strfind(qDialogBody[1],"Сбор в 18:00")>=0 && strfind(qDialogBody[1],"/opg notice")==-1 &&
          !BVOPG_SetNotice(1,"Не разрешено",false),"group members read the board but cannot change it");
    BVFamily_Command(0,cmd);BVFamily_Command(0,cmd);
    Check(BVOPG_Role(family,second,role) && role==BV_OPG_COORDINATOR &&
          Scalar("SELECT count(*) AS value FROM audit WHERE kind='opg_coordinator_appointed'")==1,"leader grants the role by stable account ID exactly once");
    Check(BVFamily_RosterBody(0,0,page,pages,rosterFamily,roster,sizeof roster)==2 && strfind(roster,"координатор")>=0,
          "authorized roster exposes coordinator role with the stable account row");
    BVFamily_Command(1,"/opg");
    Check(strfind(qDialogBody[1],"координатор")>=0 && strfind(qDialogBody[1],"/opg notice")>=0 && strfind(qDialogBody[1],"/opg appoint")==-1,
          "coordinator menu has only board editing permissions");
    Check(!BVOPG_SetCoordinator(1,first,true) && !BVFamily_Transfer(1,0) && !BVFamily_Disband(1),
          "coordinator cannot assign roles, transfer leadership or disband");
    BVFamily_Command(1,"/opg notice Отметка координатора");
    new bool:written=BVOPG_GetNotice(0,family,notice,sizeof notice) && !strcmp(notice,"Отметка координатора");
    Check(written && !BVOPG_SetNotice(1,"Отметка координатора",false) && !BVOPG_SetNotice(1,"   ",false) &&
          !BVOPG_SetNotice(1,"Плохая\nстрока",false),"coordinator edits successfully; duplicate, blank, and multiline writes leave no changes");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_opg_notice_fail BEFORE INSERT ON audit WHEN NEW.kind='opg_notice_written' BEGIN SELECT RAISE(ABORT,'fixture'); END"),
          "inject failure after a valid new notice would be written");
    Check(!BVOPG_SetNotice(1,"Не сохранено",false) && BVOPG_GetNotice(0,family,notice,sizeof notice) &&
          !strcmp(notice,"Отметка координатора"),"failed audit rolls back the notice change atomically");
    BV_SQL("DROP TRIGGER qa_opg_notice_fail");
    format(cmd,sizeof cmd,"/opg revoke %d",second);BVFamily_Command(0,cmd);
    Check(!BVOPG_SetNotice(1,"Отозванные права",false) && BVOPG_Role(family,second,role) &&
          role==BV_OPG_MEMBER,"revocation takes effect immediately without reconnect");
    format(cmd,sizeof cmd,"/opg appoint %d",second);BVFamily_Command(0,cmd);
    BVFamily_Command(1,"/opg notice clear");
    Check(BVOPG_GetNotice(0,family,notice,sizeof notice) && !notice[0] && !BVOPG_SetNotice(1,"",true),"authorized clear is idempotent and local to the group");
    Check(BVFamily_Transfer(0,1) && Scalar("SELECT count(*) AS value FROM family_opg_coordinators")==0 &&
          BVOPG_Role(family,second,role) && role==BV_OPG_LEADER,"promotion consumes the coordinator role as part of transfer");
    Check(BVFamily_Transfer(1,0) && BVOPG_Role(family,second,role) && role==BV_OPG_MEMBER,"a former leader does not inherit a discarded coordinator role");
    Check(BVOPG_SetCoordinator(0,second,true) && BVFamily_Leave(1) && Scalar("SELECT count(*) AS value FROM family_opg_coordinators")==0,
          "leaving cascades coordinator permissions from persistent storage");
    format(query,sizeof query,"INSERT INTO family_opg_coordinators VALUES(%d,%d)",family,second);
    Check(!BV_SQL(query) && !BVOPG_GetNotice(1,family,hidden,sizeof hidden),"storage rejects a role for a non-member and old access remains closed");
    Check(BVOPG_SetNotice(0,"Доска перед роспуском",false) && BVFamily_Disband(0) &&
          Scalar("SELECT count(*) AS value FROM family_opg_notices")==0 && Scalar("SELECT count(*) AS value FROM family_members")==0,
          "confirmed sole-member disband deletes the private board and releases membership");
    gFamilyInviteNext[0]=0;
}
stock QFamily() {
    new first=gA[0][aID],second=gA[1][aID],family,leader,name[25],ticket,cmd[72],query[240],cash0=qCash[0],cash1=qCash[1];
    BV4_Command(0,"/mm");new dialog=gMenuDialog[0];BV4_Dialog(0,dialog,1,17,"");
    Check(gMenuDialog[0]>0 && gMenuDialog[0]!=dialog,"player menu opens the family information dialog");
    QFamilyOpG(first,second);
    QFamilyOpGAdmin(first,second);
    BVFamily_Command(0,"/family create Bad'Name");
    Check(Scalar("SELECT count(*) AS value FROM families")==0,"invalid names cannot create a family");
    BV_SQL("CREATE TEMP TRIGGER qa_family_create_fail BEFORE INSERT ON audit WHEN NEW.kind='family_created' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BVFamily_Command(0,"/family create Пробная семья");
    Check(Scalar("SELECT count(*) AS value FROM families")==0 && Scalar("SELECT count(*) AS value FROM family_members")==0,"failed create audit rolls back both family and membership");
    BV_SQL("DROP TRIGGER qa_family_create_fail");
    BVFamily_Command(0,"/family create Пробная семья");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && family>0 && leader==first && !strcmp(name,"Пробная семья"),"family is created with founder membership and exact Russian name");
    BVFamily_Command(1,"/family create ПРОБНАЯ СЕМЬЯ");
    Check(Scalar("SELECT count(*) AS value FROM families")==1,"family names are unique ignoring Cyrillic case");
    BVFamily_Command(0,"/family leave");Check(Scalar("SELECT count(*) AS value FROM families")==1,"sole leader does not disband accidentally by leaving");
    BVFamily_Command(0,"/family disband");Check(Scalar("SELECT count(*) AS value FROM families")==1,"disband requires explicit confirmation");
    BVFamily_Command(0,"/family disband confirm");Check(Scalar("SELECT count(*) AS value FROM families")==0 && Scalar("SELECT count(*) AS value FROM family_members")==0,"confirmed sole leader disband removes family and membership");
    BVFamily_Command(0,"/opg create Северная Звезда");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && family>0 && leader==first &&
          Scalar("SELECT count(*) AS value FROM family_opg")==1,"founder starts a persistent OPG with the real family lifecycle");
    new seen=qSCount[1];gChatLast[0]=0;BVChat_Command(0,"/fam Проверка семьи");
    Check(gChatFamily[0]==family && qSCount[1]==seen,"founder chat enabled, non-member receives nothing");
    seen=qSCount[0];BVChat_Command(1,"/fam Чужое сообщение");
    Check(qSCount[0]==seen && strfind(qSLast[1],"Нет доступа")==0,"non-member cannot send to the family");
    BVChat_Console("chatrole 1 family 100");Check(gChatFamily[1]==0,"legacy console cannot grant family access without membership");
    BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    Check(ticket>0 && gFamilyInvite[1][fAccount]==second && BVFamily_InviteLive(1),"command invites the selected signed-in account");
    Check(!BVFamily_Answer(0,ticket,true) && !BVFamily_Answer(1,ticket+1,true) && gFamilyInvite[1][fInviteID]==ticket,"wrong recipient and wrong ticket do not consume valid invitation");
    format(cmd,sizeof cmd,"/family decline %d",ticket);BVFamily_Command(1,cmd);
    Check(!gFamilyInvite[1][fInviteID] && !BVFamily_Answer(1,ticket,true) && Scalar("SELECT count(*) AS value FROM family_members")==1,"decline consumes ticket without membership changes");
    QFamilyInviteMenu();
    QFamilyLeaderInvite(second);
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    gFamilyInvite[1][fUntil]=gettime();Check(!BVFamily_Answer(1,ticket,true),"expired ticket cannot join");
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    gA[1][aID]=999999;Check(!BVFamily_Answer(1,ticket,true),"recipient slot reuse by another account cannot join");gA[1][aID]=second;
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    gAuthEpoch[0]++;Check(!BVFamily_Answer(1,ticket,true),"issuer reconnect invalidates pending invitation even for the same account");
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    gAuthEpoch[1]++;Check(!BVFamily_Answer(1,ticket,true),"recipient reconnect invalidates the previous session ticket");
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    BV_SQL("CREATE TEMP TRIGGER qa_family_join_fail BEFORE INSERT ON audit WHEN NEW.kind='family_joined' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVFamily_Answer(1,ticket,true) && Scalar("SELECT count(*) AS value FROM family_members")==1,"failed join audit rolls back membership");
    BV_SQL("DROP TRIGGER qa_family_join_fail");
    gFamilyInviteNext[0]=0;BVFamily_Command(0,"/family invite 1");ticket=gFamilyInvite[1][fInviteID];
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,0,"");
    Check(BVFamily_Get(second,family,leader,name,sizeof name) && leader==first && Scalar("SELECT count(*) AS value FROM family_members")==2 &&
          gMenuAction[1]==BV_FAMILY_ROSTER_OPEN && !BV4_Dialog(1,dialog,1,0,"") && !BVFamily_Answer(1,ticket,true),
          "matching invite menu confirms once and shows the joined family menu");
    BVFamily_Command(1,"/opg");
    Check(gMenuAction[1]==BV_FAMILY_ROSTER_OPEN && strfind(qDialogBody[1],"Северная Звезда")>=0 &&
          strfind(qDialogBody[1],"участник")>=0,"user consent via existing invite enables own OPG menu and roster");
    BV4_Command(1,"/mm");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,17,"");
    Check(gMenuAction[1]==BV_FAMILY_ROSTER_OPEN && strfind(qDialogBody[1],"Пригласить игрока")<0,"ordinary member keeps roster-only family status without an invite action");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,0,"");
    Check(gMenuAction[1]==BV_FAMILY_ROSTER_PAGE && strfind(qDialogBody[1],"Страница 1/1")>=0,"member can open private roster via family menu");
    QFamilyRosterPages(family,first,second);
    seen=qSCount[1];gChatLast[0]=0;BVChat_Command(0,"/fam Своим участникам");
    Check(gChatFamily[1]==family && qSCount[1]==seen+1 && strfind(qSLast[1],"[Семья]")==0,"accepted invite routes native family chat to fellow member");
    BVFamily_Command(1,"/family create Другая семья");BVFamily_Command(0,"/family disband confirm");
    Check(Scalar("SELECT count(*) AS value FROM families")==1 && Scalar("SELECT count(*) AS value FROM family_members")==2,"member cannot found another family and leader cannot disband with another member");
    BVFamily_Command(1,"/family transfer 0");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && leader==first,"ordinary member cannot transfer leadership");
    new pendingInvite=QFamilyOpenSend(0),priorSerial=gFamilyInviteSerial;
    BVFamily_Command(0,"/family transfer 1");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && leader==second,"leader can explicitly transfer to an existing online family member");
    Check(!gFamilySend[0][fsUntil],"transfer immediately clears the former leader's compose intent");
    BV4_Dialog(0,pendingInvite,1,0,"1");
    Check(gFamilyInviteSerial==priorSerial,"the old leader's pending form cannot send after transfer");
    new currentRoster[650],rosterPage=1,rosterPages,rosterFamily,leaderLabel[35],firstLabel[32],secondLabel[32];
    format(leaderLabel,sizeof leaderLabel,"лидер #%d",second);
    format(firstLabel,sizeof firstLabel,"#%d ·",first);format(secondLabel,sizeof secondLabel,"#%d ·",second);
    Check(BVFamily_RosterBody(0,0,rosterPage,rosterPages,rosterFamily,currentRoster,sizeof currentRoster)==2 &&
          strfind(currentRoster,leaderLabel)>=0 && strfind(currentRoster,firstLabel)<strfind(currentRoster,secondLabel),
          "transfer changes the leader marker without reordering account IDs");
    BVFamily_Command(0,"/family leave");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && family==0 && Scalar("SELECT count(*) AS value FROM family_members")==1,"former leader may leave after transfer");
    rosterPage=1;
    Check(BVFamily_RosterBody(1,0,rosterPage,rosterPages,rosterFamily,currentRoster,sizeof currentRoster)==1 &&
          strfind(currentRoster,firstLabel)==-1 && strfind(currentRoster,secondLabel)>=0,"remaining leader no longer sees former member after leave");
    dialog=gMenuDialog[0];BVFamily_Command(0,"/family members");
    Check(gMenuDialog[0]==dialog && strfind(qSLast[0],"только участникам")>=0,"a former member cannot reopen the roster");
    Check(!BVFamily_Roster(0,1,rosterFamily),"former member cannot request a page from a prior family identity");
    seen=qSCount[1];BVChat_Command(0,"/fam После выхода");
    Check(!gChatFamily[0] && qSCount[1]==seen && strfind(qSLast[0],"Нет доступа")==0,"leaving immediately removes sending access");
    BVFamily_Command(0,"/family create Другая семья");
    rosterPage=1;
    Check(!BVFamily_Roster(0,1,rosterFamily) &&
          BVFamily_RosterBody(0,0,rosterPage,rosterPages,rosterFamily,currentRoster,sizeof currentRoster)==1 &&
          strfind(currentRoster,firstLabel)>=0 && strfind(currentRoster,secondLabel)==-1,"a member of a different family sees only their own members");
    seen=qSCount[0];gChatLast[1]=0;BVChat_Command(1,"/fam Не другой семье");
    Check(gChatFamily[0]>0 && gChatFamily[0]!=gChatFamily[1] && qSCount[0]==seen,"another family cannot read the sender's channel");
    BVFamily_Command(0,"/family disband confirm");Check(!gChatFamily[0],"disband immediately removes access");
    BVFamily_Command(1,"/family invite 0");ticket=gFamilyInvite[0][fInviteID];format(cmd,sizeof cmd,"/family accept %d",ticket);BVFamily_Command(0,cmd);
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && leader==second && Scalar("SELECT count(*) AS value FROM family_members")==2,"old leader may rejoin as an ordinary member through a fresh invitation");
    format(query,sizeof query,"SELECT count(*) AS value FROM family_opg o JOIN families f ON f.id=o.family_id WHERE f.id=%d AND f.leader_account_id=%d",family,second);
    Check(Scalar(query)==1,"OPG type remains on the same family after transfer and consensual rejoin");
    format(query,sizeof query,"SELECT count(*) AS value FROM wallet_ledger WHERE cause LIKE 'family_%%'");
    Check(qCash[0]==cash0 && qCash[1]==cash1 && Scalar(query)==0,"family actions do not affect money or ledger");
    QCFCheck(family);
    return 1;
}
