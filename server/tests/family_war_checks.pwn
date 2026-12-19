stock QFamilyWar() {
    new row[BV_MARKER_ROW],now=gettime(),command[80],ticket,cash1=qCash[1],cash2=qCash[2];
    new Float:x1=qPos[1][0],Float:y1=qPos[1][1],Float:z1=qPos[1][2];
    new Float:x2=qPos[2][0],Float:y2=qPos[2][1],Float:z2=qPos[2][2];
    Check(BVWar_Arena(1002,row),"family war uses a previously published synthetic marker");
    Check(BV_SQL("INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,created_at,updated_at) VALUES(900050,'war-fixture','776172','fixture-only','',0,1,1)") &&
          BV_SQL("INSERT INTO sessions(account_id,started_at) VALUES(900050,1)"),"seed a separate authenticated synthetic opponent");
    qConnected[2]=true;gAuth[2]=AUTH_OK;gEntered[2]=true;gSpawned[2]=true;
    gA[2][aID]=900050;gA[2][aHealth]=100.0;gA[2][aSession]=Scalar("SELECT id AS value FROM sessions WHERE account_id=900050");
    Check(BVFamily_Create(2,"Вторая семья"),"opponent leads a separate test family");
    BVWar_Command(1,"/fwar invite 2");
    Check(!gWar[wFirst],"no arena or auth cannot issue a war challenge");
    Check(BVStaff_Unlock(1),"founder activates a real staff session in the fixture");
    BVWar_Command(0,"/fwar setarena 1002");
    Check(!gWarArena,"non-founder cannot set the match location");
    BVWar_Command(1,"/fwar setarena 1002");
    Check(gWarArena==1002,"founder can configure the published arena through the command");
    BVWar_Command(0,"/fwar invite 2");
    Check(!gWar[wFirst],"ordinary member cannot challenge for a family");
    BVWar_Command(1,"/fwar invite 2");ticket=gWar[wTicket];
    Check(ticket>0 && !gWar[wEnd],"leader challenge is not a forced round");
    format(command,sizeof command,"/fwar accept %d",ticket);
    BVWar_Command(0,command);Check(!gWar[wEnd],"third player cannot accept for the other leader");
    BVWar_Command(2,command);Check(gWar[wEnd]>now,"other leader accepts a live challenge through command");
    BVWar_Command(2,command);Check(gWar[wTicket]==ticket && gWar[wEnd]>now,"replayed command cannot restart round");
    BVWar_Command(1,"/fwar join");BVWar_Command(1,"/fwar gps");
    Check(gGPSNext[1]==1002 && BVWar_Side(1)==1 && !BVWar_Side(2),"own opted-in account can navigate; others do not join implicitly");
    QPos(1,row[mkX],row[mkY],row[mkZ]);gLastPacket[1]=gettime();
    BVWar_Command(1,"/fwar capture");Check(!gWar[wHolder],"capture requires another opted-in side");
    BVWar_Command(2,"/fwar join");QPos(2,row[mkX],row[mkY],row[mkZ]);gLastPacket[2]=gettime();
    BVWar_Command(1,"/fwar capture");Check(!gWar[wHolder],"opponent on point prevents capture");
    QPos(2,row[mkX]+50.0,row[mkY],row[mkZ]);
    BVWar_Command(1,"/fwar capture");now=gWar[wLastTick];
    Check(gWar[wHolder]==2 && !gWar[wFirstScore],"starting capture does not award points immediately");
    BVWar_Pulse(now+5);Check(!gWar[wHolder] && !gWar[wFirstScore],"missing fresh position/timer samples resets capture");
    gLastPacket[1]=gettime();BVWar_Command(1,"/fwar capture");now=gWar[wLastTick];
    for(new i=1;i<=BV_WAR_HOLD_SECONDS;i++){gLastPacket[1]=now+i;BVWar_Pulse(now+i);}
    Check(gWar[wFirstScore]==1 && !gWar[wHolder],"exact completed hold scores once");
    gLastPacket[1]=now+16;BVWar_Pulse(now+16);Check(gWar[wFirstScore]==1,"pulse replay cannot score again");
    gAuthEpoch[2]++;Check(!BVWar_Side(2),"same slot after reauthentication loses old enrollment");gAuthEpoch[2]--;
    BVWar_Pulse(gWar[wEnd]);
    Check(!gWar[wFirst] && strfind(gWarStatus,"Победа семьи")>=0 && qCash[1]==cash1 && qCash[2]==cash2,"expiry resolves current winner without changing balances");
    BV2_GPS(1,0);BVStaff_Close(1);gWarArena=0;gWarStatus[0]=0;
    Check(BVFamily_Disband(2),"test opponent leaves no second family after the fixture");
    Check(BV_SQL("DELETE FROM audit WHERE account_id=900050") && BV_SQL("DELETE FROM sessions WHERE account_id=900050") &&
          BV_SQL("DELETE FROM accounts WHERE id=900050"),"transient synthetic combatant leaves no account row");
    qConnected[2]=false;gAuth[2]=AUTH_NONE;gEntered[2]=false;gSpawned[2]=false;gA[2][aID]=0;gA[2][aSession]=0;
    QPos(1,x1,y1,z1);QPos(2,x2,y2,z2);
}
