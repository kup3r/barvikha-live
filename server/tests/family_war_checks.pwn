stock QFamilyWar() {
    new row[BV_MARKER_ROW],now=gettime(),command[80],ticket,cash1=qCash[1],cash2=qCash[2];
    new Float:x1=qPos[1][0],Float:y1=qPos[1][1],Float:z1=qPos[1][2];
    new Float:x2=qPos[2][0],Float:y2=qPos[2][1],Float:z2=qPos[2][2];
    Check(!BVWar_Arena(1002,row),"ordinary published business cannot be used as an arena");
    Check(BV_SQL("INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,created_at,updated_at) VALUES(900050,'war-fixture','776172','fixture-only','',0,1,1)") &&
          BV_SQL("INSERT INTO sessions(account_id,started_at) VALUES(900050,1)"),"seed a separate authenticated synthetic opponent");
    qConnected[2]=true;gAuth[2]=AUTH_OK;gEntered[2]=true;gSpawned[2]=true;
    gA[2][aID]=900050;gA[2][aHealth]=100.0;gA[2][aSession]=Scalar("SELECT id AS value FROM sessions WHERE account_id=900050");
    Check(BVFamily_Create(2,"Вторая семья"),"opponent leads a separate test family");
    BVWar_Command(1,"/fwar invite 2");
    Check(!gWar[wFirst],"no arena or auth cannot issue a war challenge");
    Check(BVStaff_Unlock(1),"founder activates a real staff session in the fixture");
    BVWar_Command(1,"/fwar setarena 1002");
    Check(!gWarArena,"founder cannot repurpose a published business");
    QPos(1,480.0,520.0,10.0);gLastPacket[1]=gettime();
    BVMarker_Command(0,"/gpsmarker draft arena Не основатель");
    Check(Scalar("SELECT count(*) AS value FROM map_marker_arenas")==0,"only founder may draft a new arena");
    BVMarker_Command(1,"/gpsmarker draft arena Тестовая площадка");
    new arena=BV_MARKER_OFFSET+Scalar("SELECT marker_seq AS value FROM map_marker_arenas"),markerLabel[40];
    new Float:mx,Float:my,Float:mz;
    if(!BVMarker_FindRow(arena,row)){Check(false,"arena draft stored with dedicated role");return;}
    Check(row[mkKind]==BV_MARKER_ARENA && row[mkStatus]==BV_MARKER_DRAFT && !BVWar_Arena(arena,row),"draft role saved but invisible to public rounds");
    format(command,sizeof command,"/fwar setarena %d",arena);
    BVWar_Command(1,command);Check(!gWarArena,"draft cannot become an active arena");
    Check(BVMarker_Review(1,arena) && BVMarker_Change(1,arena,true,"Проверили свободную площадку"),"reviewed dedicated arena publishes");
    Check(BVMarker_Destination(arena,markerLabel,sizeof markerLabel,mx,my,mz) && strfind(markerLabel,"Арена: ")==0 &&
        !BVBusiness_SetListing(1,arena,BV_BUSINESS_247,100,10,"Это не магазин") &&
        !BVHousing_SetRate(1,arena,100,"Это не жильё"),"published arena is visible in GPS and excluded from commerce");
    BVWar_Command(0,command);Check(!gWarArena,"non-founder cannot choose even a valid arena");
    BVWar_Command(1,command);
    Check(gWarArena==arena && BVWar_Arena(arena,row),"founder chooses a published arena through the command");
    BVWar_Command(0,"/fwar invite 2");
    Check(!gWar[wFirst],"ordinary member cannot challenge for a family");
    BVWar_Command(1,"/fwar invite 2");new offerTicket=gWar[wTicket];
    BVWar_Command(2,"/fwar");new offer=qDialog[2];
    Check(qDialogStyle[2]==_:DIALOG_STYLE_LIST && strfind(qDialogBody[2],"Принять вызов")>=0,"leader sees selectable accept and decline rows");
    BVWar_MenuReply(1,offer,1,0);
    Check(!gWar[wEnd] && gWar[wTicket]==offerTicket,"another player cannot reply to the leader dialog");
    BVWar_MenuReply(2,offer,0,1);BVWar_MenuReply(2,offer,1,0);
    Check(!gWar[wEnd] && gWar[wTicket]==offerTicket,"closing offer neither declines nor allows old dialog replay");
    BVWar_Command(2,"/fwar");offer=qDialog[2];gA[2][aSession]++;
    BVWar_MenuReply(2,offer,1,0);gA[2][aSession]--;
    Check(!gWar[wEnd] && gWar[wTicket]==offerTicket,"dialog from a stale session cannot accept");
    BVWar_Command(2,"/fwar");offer=qDialog[2];gWarMenu[2][wmDeadline]=gettime();
    BVWar_MenuReply(2,offer,1,0);
    Check(!gWar[wEnd] && gWar[wTicket]==offerTicket,"expired dialog cannot accept");
    BVWar_Command(2,"/fwar");offer=qDialog[2];BVWar_MenuReply(2,offer,1,1);
    Check(!gWar[wFirst],"decline explicitly clears the live invitation");
    gWarNextOffer[1]=0;
    BVWar_Command(1,"/fwar invite 2");ticket=gWar[wTicket];
    Check(ticket>0 && !gWar[wEnd],"leader challenge is not a forced round");
    format(command,sizeof command,"/fwar accept %d",ticket);
    BVWar_Command(0,command);Check(!gWar[wEnd],"third player cannot accept for the other leader");
    BVWar_MenuReply(2,offer,1,0);Check(!gWar[wEnd] && gWar[wTicket]==ticket,"old offer cannot accept newer ticket");
    BVWar_Command(2,"/fwar");offer=qDialog[2];BVWar_MenuReply(2,offer,1,0);
    Check(gWar[wEnd]>now && !BVWar_Side(2),"accept via current dialog starts round without enrolling anyone");
    BVWar_Command(2,command);Check(gWar[wTicket]==ticket && gWar[wEnd]>now,"replayed command cannot restart round");
    BVWar_Command(1,"/fwar");new active=qDialog[1];
    BVWar_MenuReply(1,active,1,9);Check(!BVWar_Side(1),"unshown row cannot join");
    BVWar_Command(1,"/fwar");BVWar_MenuReply(1,qDialog[1],1,0);active=qDialog[1];
    BVWar_MenuReply(1,active,0,2);Check(BVWar_Side(1)==1,"closing participant menu does not leave round");
    BVWar_Command(1,"/fwar");BVWar_MenuReply(1,qDialog[1],1,2);
    Check(!BVWar_Side(1),"explicit leave row unenrolls only requester");
    BVWar_MenuReply(1,qDialog[1],1,0);BVWar_MenuReply(1,qDialog[1],1,0);
    Check(gGPSNext[1]==arena && BVWar_Side(1)==1 && !BVWar_Side(2),"own opted-in account can navigate; others do not join implicitly");
    QPos(1,row[mkX],row[mkY],row[mkZ]);gLastPacket[1]=gettime();
    BVWar_Command(1,"/fwar capture");Check(!gWar[wHolder],"capture requires another opted-in side");
    BVWar_Command(2,"/fwar join");QPos(2,row[mkX],row[mkY],row[mkZ]);gLastPacket[2]=gettime();
    BVWar_Command(1,"/fwar capture");Check(!gWar[wHolder],"opponent on point prevents capture");
    QPos(2,row[mkX]+50.0,row[mkY],row[mkZ]);
    BVWar_Command(1,"/fwar");BVWar_MenuReply(1,qDialog[1],1,1);now=gWar[wLastTick];
    Check(gWar[wHolder]==2 && !gWar[wFirstScore],"starting capture does not award points immediately");
    BVWar_Pulse(now+5);Check(!gWar[wHolder] && !gWar[wFirstScore],"missing fresh position/timer samples resets capture");
    gLastPacket[1]=gettime();BVWar_Command(1,"/fwar capture");now=gWar[wLastTick];
    for(new i=1;i<=BV_WAR_HOLD_SECONDS;i++){gLastPacket[1]=now+i;BVWar_Pulse(now+i);}
    Check(gWar[wFirstScore]==1 && !gWar[wHolder],"exact completed hold scores once");
    gLastPacket[1]=now+16;BVWar_Pulse(now+16);Check(gWar[wFirstScore]==1,"pulse replay cannot score again");
    gAuthEpoch[2]++;Check(!BVWar_Side(2),"same slot after reauthentication loses old enrollment");gAuthEpoch[2]--;
    new firstFamily=gWar[wFirst],secondFamily=gWar[wSecond],finished=gWar[wEnd],query[360],expected[95];
    BVWar_Pulse(finished);
    Check(!gWar[wFirst] && strfind(gWarStatus,"Победа семьи")>=0 && qCash[1]==cash1 && qCash[2]==cash2,"expiry resolves current winner without changing balances");
    new result=Scalar("SELECT id AS value FROM family_war_results");
    format(query,sizeof query,"SELECT count(*) AS value FROM family_war_results WHERE id=%d AND first_family=%d AND second_family=%d AND first_score=1 AND second_score=0 AND finished_at=%d",
        result,firstFamily,secondFamily,finished);
    Check(result>0 && Scalar(query)==1,"completed live round persists stable aggregate score and UTC timestamp exactly");
    BVWar_Pulse(finished);BVWar_Finish("Дубликат завершения",true,finished);
    Check(Scalar("SELECT count(*) AS value FROM family_war_results")==1,"completion replay cannot store a duplicate aggregate result");

    BVWar_Command(0,"/fwar history");
    format(expected,sizeof expected,"семья #%d · 1:0",secondFamily);
    Check(strfind(qDialogBody[0],expected)>=0 && strfind(qDialogBody[0]," (UTC)")>=0 &&
        strfind(qDialogBody[0]," · 20")>=0,"ordinary family member sees ID, date and result without joining");
    BVWar_Command(2,"/fwar history");
    format(expected,sizeof expected,"семья #%d · 0:1",firstFamily);
    Check(strfind(qDialogBody[2],expected)>=0,"opponent's history list orients the score to their own family");
    new historyDialog=qDialog[2];BVWar_MenuReply(2,historyDialog,1,0);
    Check(!gWar[wFirst] && !gWarSide[2],"closing history cannot issue round commands");

    // A cancelled active round and an insert failure both leave history unchanged.
    gWarNextOffer[1]=0;
    Check(BVWar_Challenge(1,2,now) && BVWar_Answer(2,gWar[wTicket],true,now),"fixture starts a second consenting round");
    gWar[wMarker]=0;BVWar_Pulse(now+1);
    Check(!gWar[wFirst] && Scalar("SELECT count(*) AS value FROM family_war_results")==1,"arena cancellation is not recorded as a match result");
    gWarNextOffer[1]=0;
    Check(BVWar_Challenge(1,2,now) && BVWar_Answer(2,gWar[wTicket],true,now),"fixture starts a consenting round to test storage errors");
    BVWar_Command(1,"/fwar join");
    BV_SQL("CREATE TEMP TRIGGER qa_war_result_fail BEFORE INSERT ON family_war_results BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BVWar_Pulse(gWar[wEnd]);BV_SQL("DROP TRIGGER qa_war_result_fail");
    Check(!gWar[wFirst] && Scalar("SELECT count(*) AS value FROM family_war_results")==1 &&
        strfind(qSLast[1],"История недоступна")==0,"storage failure reports unsaved result without a partial row or stuck game");

    // Verify both sides of the query, the UTC tie-breaker, and no unrelated rows.
    for(new i=1;i<=6;i++){
        format(query,sizeof query,"INSERT INTO family_war_results(first_family,second_family,first_score,second_score,finished_at) VALUES(%d,%d,1,2,%d)",
            i%2 ? firstFamily : 400+i,i%2 ? 400+i : firstFamily,finished+1);
        BV_SQL(query);
    }
    format(query,sizeof query,"INSERT INTO family_war_results(first_family,second_family,first_score,second_score,finished_at) VALUES(499,500,3,2,%d)",finished+2);BV_SQL(query);
    BVWar_Command(0,"/fwar history");
    Check(strfind(qDialogBody[0],"семья #406 · 2:1")>=0 && strfind(qDialogBody[0],"семья #402 · 2:1")>=0 &&
        strfind(qDialogBody[0],"семья #401")<0 && strfind(qDialogBody[0],"семья #499")<0,
        "newest five own-family results merge both sides, exclude other families and use ID to break tied dates");
    format(query,sizeof query,"DELETE FROM family_war_results WHERE id<>%d",result);BV_SQL(query);

    gWarNextOffer[1]=0;
    BVWar_Command(1,"/fwar invite 2");
    Check(gWar[wFirst]>0 && !gWar[wEnd],"another offer can use the selected arena");
    format(command,sizeof command,"/fwar accept %d",gWar[wTicket]);BVWar_Command(2,command);
    Check(gWar[wEnd]>gettime(),"separate test round starts on the same dedicated arena");
    QPos(1,row[mkX],row[mkY],row[mkZ]);gLastPacket[1]=gettime();
    Check(BVMarker_Review(1,arena) && BVMarker_Change(1,arena,false,"Площадка снята с карты"),"founder archives the selected arena");
    BVWar_Pulse(gettime());
    Check(!gWar[wFirst] && !BVWar_Arena(arena,row) && !BVMarker_Destination(arena,markerLabel,sizeof markerLabel,mx,my,mz),
        "archiving removes the public location and cancels an active round on next pulse");
    Check(Scalar("SELECT count(*) AS value FROM family_war_results")==1 && qCash[1]==cash1 && qCash[2]==cash2,
        "archived active round neither changes money nor adds match history");
    BV2_GPS(1,0);BVStaff_Close(1);gWarArena=0;
    Check(BVFamily_Disband(2),"test opponent leaves no second family after the fixture");
    BVWar_Command(2,"/fwar history");
    Check(strfind(qSLast[2],"История раундов доступна участникам семьи")==0,"former family member loses access immediately");
    Check(BVFamily_Create(2,"Третья семья"),"separate later family is created for privacy test");
    BVWar_Command(2,"/fwar history");
    Check(strfind(qDialogBody[2],"нет завершённых раундов")>=0 && Scalar("SELECT count(*) AS value FROM family_war_results")==1,
        "unrelated current family sees no results; disbanding does not delete history");
    BVWar_Command(2,"/fwar");
    Check(strfind(qDialogBody[2],"Победа семьи")<0 && strfind(qDialogBody[2],"Ничья")<0,
        "generic war menu no longer discloses previous score to spectators");
    gWarStatus[0]=0;
    Check(BVFamily_Disband(2),"privacy fixture removes its later synthetic family");
    Check(BV_SQL("DELETE FROM audit WHERE account_id=900050") && BV_SQL("DELETE FROM sessions WHERE account_id=900050") &&
          BV_SQL("DELETE FROM accounts WHERE id=900050"),"transient synthetic combatant leaves no account row");
    qConnected[2]=false;gAuth[2]=AUTH_NONE;gEntered[2]=false;gSpawned[2]=false;gA[2][aID]=0;gA[2][aSession]=0;
    QPos(1,x1,y1,z1);QPos(2,x2,y2,z2);
}
