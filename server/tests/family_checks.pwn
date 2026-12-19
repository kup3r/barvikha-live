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
    Check(ticket>0 && gMenuDialog[1]==dialog && strfind(qSLast[1],cmd)>=0,"invite reports its legacy ticket in chat and never opens an unsolicited dialog");
    BVFamily_Command(1,"/family");dialog=gMenuDialog[1];
    Check(gMenuAction[1]==BV_FAMILY_INVITE_CHOICE && gMenuTarget[1]==ticket &&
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

stock QFamily() {
    new first=gA[0][aID],second=gA[1][aID],family,leader,name[25],ticket,cmd[72],query[240],cash0=qCash[0],cash1=qCash[1];
    BV4_Command(0,"/mm");new dialog=gMenuDialog[0];BV4_Dialog(0,dialog,1,17,"");
    Check(gMenuDialog[0]>0 && gMenuDialog[0]!=dialog,"player menu opens the family information dialog");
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
    BVFamily_Command(0,"/family create Северная Звезда");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && family>0 && leader==first,"founder starts final persistent family");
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
    BV4_Command(1,"/mm");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,17,"");
    Check(gMenuAction[1]==BV_FAMILY_ROSTER_OPEN,"existing player menu exposes the roster from family status");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,0,"");
    Check(gMenuAction[1]==BV_FAMILY_ROSTER_PAGE && strfind(qDialogBody[1],"Страница 1/1")>=0,"member can open private roster via family menu");
    QFamilyRosterPages(family,first,second);
    seen=qSCount[1];gChatLast[0]=0;BVChat_Command(0,"/fam Своим участникам");
    Check(gChatFamily[1]==family && qSCount[1]==seen+1 && strfind(qSLast[1],"[Семья]")==0,"accepted invite routes native family chat to fellow member");
    BVFamily_Command(1,"/family create Другая семья");BVFamily_Command(0,"/family disband confirm");
    Check(Scalar("SELECT count(*) AS value FROM families")==1 && Scalar("SELECT count(*) AS value FROM family_members")==2,"member cannot found another family and leader cannot disband with another member");
    BVFamily_Command(1,"/family transfer 0");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && leader==first,"ordinary member cannot transfer leadership");
    BVFamily_Command(0,"/family transfer 1");
    Check(BVFamily_Get(first,family,leader,name,sizeof name) && leader==second,"leader can explicitly transfer to an existing online family member");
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
    format(query,sizeof query,"SELECT count(*) AS value FROM wallet_ledger WHERE cause LIKE 'family_%%'");
    Check(qCash[0]==cash0 && qCash[1]==cash1 && Scalar(query)==0,"family actions do not affect money or ledger");
    return 1;
}
