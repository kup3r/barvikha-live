stock QSpawnPreference() {
    new account=gA[0][aID],site,dialog,prior;
    new Float:x=gA[0][aX],Float:y=gA[0][aY],Float:z=gA[0][aZ];
    new Float:liveX=qPos[0][0],Float:liveY=qPos[0][1],Float:liveZ=qPos[0][2];
    BV2_Command(0,"/spawn");dialog=qDialog[0];
    Check(BV2_SpawnPreference(account,site) && !site && strfind(qDialogBody[0],"По умолчанию")>=0,"spawn menu shows real default without committing it");
    BV2_Dialog(0,dialog,0,1,"");BV2_Dialog(0,dialog,1,1,"");
    Check(BV2_SpawnPreference(account,site) && !site,"closing and replay cannot change spawn");
    BV2_Command(0,"/spawn");dialog=qDialog[0];BV2_Dialog(0,dialog,1,2,"");
    Check(strfind(qDialogBody[0],"последнее сохранённое место")>=0 && BV2_SpawnPreference(account,site) && !site,"help distinguishes relog and respawn and changes no preference");
    BV2_Dialog(0,qDialog[0],1,-1,"");dialog=qDialog[0];gA[0][aSession]++;
    BV2_Dialog(0,dialog,1,1,"");gA[0][aSession]--;
    Check(BV2_SpawnPreference(account,site) && !site,"old auth session cannot update the saved spawn");
    BV2_Command(0,"/spawn");gSpawnPref[0][spIssued]=gettime()-61;BV2_Dialog(0,qDialog[0],1,1,"");
    BV2_Command(0,"/spawn");BV2_Dialog(0,qDialog[0],1,99,"");
    Check(BV2_SpawnPreference(account,site) && !site,"expired or not shown row cannot set a spawn");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_spawn_audit BEFORE INSERT ON audit WHEN NEW.kind='spawn_selected' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"spawn preference audit failure fixture installed");
    BV2_Command(0,"/spawn");BV2_Dialog(0,qDialog[0],1,1,"");BV_SQL("DROP TRIGGER qa_spawn_audit");
    Check(BV2_SpawnPreference(account,site) && !site,"audit failure rolls back the newly selected spawn");
    BV2_Command(0,"/spawn");BV2_Dialog(0,qDialog[0],1,0,"");
    Check(BV2_SpawnPreference(account,site) && site==4,"GPS4 preference selected");
    prior=qDialog[0];BV2_Dialog(0,prior,1,1,"");BV2_Dialog(0,prior,1,0,"");
    Check(BV2_SpawnPreference(account,site) && site==5 && strfind(qDialogBody[0],"Железнодорожный вокзал\tВыбрано")>=0 &&
        floatabs(qPos[0][0]-liveX)<0.001 && floatabs(qPos[0][1]-liveY)<0.001 && floatabs(qPos[0][2]-liveZ)<0.001,
        "GPS5 is highlighted and stale tap cannot change it or teleport");
    Check(BVAuth_Load(0) && floatabs(gA[0][aX]-x)<0.001 && floatabs(gA[0][aY]-y)<0.001 && floatabs(gA[0][aZ]-z)<0.001,
        "ordinary login still loads last saved coordinates");
    BV2_RespawnPoint(0);
    QJobPlace(0,5);
    Check(floatabs(gA[0][aX]-qPos[0][0])<0.001 && floatabs(gA[0][aY]-qPos[0][1])<0.001 && floatabs(gA[0][aZ]-qPos[0][2])<0.02,
        "death respawn resolver uses the saved station");
    QPos(0,liveX,liveY,liveZ);
    Check(BVAuth_Load(0),"restore ordinary fixture snapshot after resolver test");
}

stock QStage2Record(id,const text[]) {
    if(strfind(text,qSAdminPassword)>=0){qFailures++;print("STAGE_TEST_FAIL admin secret in message");}
    if(id==0 && strfind(text,"~BVU2~")==0){
        Check(strlen(text)<=144,"native message fits legacy message limit");
        new File:f=fopen("qa_ui_NONCE.txt",io_append);if(f){fwrite(f,text);fwrite(f,"\n");fclose(f);}
        qSMessages++;
    }
    return 1;
}
stock QStage2Start() {
    gSpawned[0]=false;gSpawnAllowed[0]=true;qSpectating[0]=false;qControllable[0]=false;
    Check(BVAuth_FinishSpawn(0)==2 && gSpawned[0] && !gSpawnAllowed[0] && qControllable[0],"first authorised spawn applies profile and explicitly enables input");
    new specBefore=qSpecChanges,controlBefore=qControlChanges,cashBefore=qCash[0];
    Check(BVAuth_FinishSpawn(0)==1 && !qSpectating[0] && qSpecChanges==specBefore,"duplicate spawn callback never re-enters spectator mode");
    Check(qControlChanges==controlBefore && qCash[0]==cashBefore,"duplicate spawn does not reapply profile, cash or controls");
    Check(BVAuth_FinishSpawn(2)==0 && qSpectating[2],"unauthenticated spawn is still rejected");
    gSpawned[0]=false;gSpawnAllowed[0]=false;
    Check(BVAuth_FinishSpawn(0)==0 && qSpectating[0],"dead or non-authorised spawn cannot bypass spawn permission");
    qSpectating[0]=false;gSpawnAllowed[0]=true;
    Check(BVAuth_FinishSpawn(0)==2 && !qSpectating[0] && qControllable[0],"next permitted respawn restores a playable player");
    QSpawnPreference();
    Check(!BVStaff_Allowed(0,BV_STAFF_INFO),"ordinary player has no staff rights");
    Check(!BVStaff_Grant(999999,4) && !BVStaff_Grant(gA[0][aID],7),"invalid console grants cannot create roles");
    Check(BVStaff_Grant(gA[0][aID],4) && !gStaffUnlocked[0],"console grant persists role without unlocking session");
    qConnected[1]=true;BVAuth_Begin(1);BVAuth_Dialog(1,BV_D_REGISTER,1,qPassword);BVAuth_Dialog(1,BV_D_CONFIRM,1,qPassword);
    qPhase=7;qSPhase=1;return 1;
}
stock QStage2Tick() {
    if(qSPhase>=6 && qSPhase<=9)return QStage4Tick();
    if(qSPhase==1 && gAuth[1]==AUTH_OK){
        Check(BVStaff_Grant(gA[1][aID],1),"support role granted to second real registered account");
        gAuthLastAttempt[0]=0;BVStaff_Login(0);Check(gStaffPhase[0]==1,"first staff login requires own password, no default");
        BV2_Dialog(0,BV_D_STAFF_NEW,1,0,qSAdminPassword);BV2_Dialog(0,BV_D_STAFF_CONFIRM,1,0,qSAdminPassword);
        Check(gStaffPhase[0]==3 && !gStaffUnlocked[0] && !gStaffPending[0][0],"staff hashing pending is not authenticated and wipes confirmation");qSPhase=2;
    }
    if(qSPhase==2 && gStaffUnlocked[0]){
        Check(BVStaff_Allowed(0,BV_STAFF_KICK) && BVStaff_Allowed(0,BV_STAFF_ORG),"real bcrypt staff setup unlocks only granted permissions");
        Check(!BVStaff_Allowed(1,BV_STAFF_REPORT),"role alone does not unlock second staff account");
        gAuthLastAttempt[1]=0;BVStaff_Login(1);BV2_Dialog(1,BV_D_STAFF_NEW,1,0,qSAdminPassword);BV2_Dialog(1,BV_D_STAFF_CONFIRM,1,0,qSAdminPassword);qSPhase=3;
    }
    if(qSPhase==3 && gStaffUnlocked[1]){
        Check(BVStaff_Allowed(1,BV_STAFF_REPORT) && !BVStaff_Allowed(1,BV_STAFF_KICK) && !BVStaff_Allowed(1,BV_STAFF_ORG),"support has reports and info, no kick/org management");
        Check(!BVStaff_KickAllowed(1,0) && !BVStaff_KickAllowed(0,0),"staff kick denies unprivileged sender and self");
        Check(BVStaff_Claim(0,1),"first staff claims open report");Check(!BVStaff_Claim(1,1),"other staff cannot steal claimed report");
        Check(!BVStaff_Reply(1,1,"Чужой ответ") && !BVStaff_Reply(0,1,"нет"),"wrong assignee and short reply denied");
        Check(!BVStaff_Reply(0,1,"test\nbad"),"staff reply rejects control characters");
        BV_SQL("CREATE TEMP TRIGGER qa_fail_reply BEFORE INSERT ON audit WHEN NEW.kind='report_answered' BEGIN SELECT RAISE(ABORT,'fixture'); END");
        Check(!BVStaff_Reply(0,1,"Проверка ответа игроку"),"reply audit failure rolls back entire operation");
        Check(Scalar("SELECT count(*) AS value FROM reports WHERE id=1 AND status='open'")==1 && Scalar("SELECT length(reply_hex) AS value FROM report_work WHERE report_id=1")==0,"rollback keeps report open without leaked partial reply");
        BV_SQL("DROP TRIGGER qa_fail_reply");Check(BVStaff_Reply(0,1,"Ответ сохранён для игрока"),"staff answer and closure saved atomically");Check(!BVStaff_Reply(0,1,"Повторный ответ"),"closed report cannot be answered twice");
        Check(BV2_Command(0,"/myreports") && gStageAction[0]==BV_STAGE_REPORT_LIST && gReportHistoryRows[0][0]==1,
              "own history opens newest stored ticket");
        new priorList=gStageDialog[0],otherDialog=qDialog[1];
        Check(!BV2_OpenMyReport(1,1) && qDialog[1]==otherDialog,"another account cannot read a known report ID");
        gReportLast[0]=gettime();BVStage_Command(0,"/report");
        Check(gStageDialog[0]==priorList && strfind(qSLast[0],"Новое обращение можно отправить через")==0,
              "closed ticket cooldown reports remaining time without opening a doomed form");
        gReportLast[0]=0;Check(BVStage_Report(0,"Новое обращение после закрытия"),"player can open a new report after closure");
        BVStage_Dialog(0,priorList,1,0,"");
        Check(gStageAction[0]==BV_STAGE_REPORT_DETAIL && strfind(qDialogBody[0],"Ответ сохранён для игрока")>=0,
              "row resolves to displayed older ID even when a newer ticket arrives");
        new details=gStageDialog[0];
        BVStage_Dialog(0,priorList,1,0,"");
        Check(gStageDialog[0]==details,"replayed report list reply cannot replace current detail");
        BVStage_Dialog(0,details,1,0,"");
        Check(gStageAction[0]==BV_STAGE_REPORT_LIST && gReportHistoryRows[0][0]==2 && gReportHistoryRows[0][1]==1,
              "Back refreshes own history in descending stable ID order");
        new latestList=gStageDialog[0];BVStage_Dialog(0,latestList,1,10,"");
        Check(gStageDialog[0]==0,"out-of-range history row cannot expose a report");
        Check(BV2_Command(0,"/myreport") && gStageAction[0]==BV_STAGE_REPORT_LIST,
              "legacy singular command remains an alias");
        new bool:reportSeed=BV_Begin();
        if(reportSeed){
            for(new i=0;i<10;i++)reportSeed=reportSeed && BV_SQL("INSERT INTO reports(account_id,body_hex,status,created_at) VALUES(1,'46697874757265','closed',0)");
            if(reportSeed){
                new lastReport;reportSeed=BV_Int("SELECT last_insert_rowid() AS value",lastReport);
                BV2_Command(0,"/myreports");
                Check(gReportHistoryRows[0][0]==lastReport && gReportHistoryRows[0][9]==lastReport-9 &&
                      strfind(qDialogBody[0],"#2\t")<0,"history shows at most the ten latest reports");
            }
            BV_Rollback();
        }
        Check(reportSeed && Scalar("SELECT count(*) AS value FROM reports")==2,"history limit fixture leaves existing reports unchanged");
        Check(BVStaff_Claim(1,2),"support claims second report");BVStaff_Close(1);
        Check(Scalar("SELECT COALESCE(assignee,0) AS value FROM report_work WHERE report_id=2")==0,"logout releases unfinished support claim");
        BV_SQL("CREATE TEMP TRIGGER qa_fail_staff BEFORE INSERT ON audit WHEN NEW.kind='staff_login' BEGIN SELECT RAISE(ABORT,'fixture'); END");
        Check(!BVStaff_Unlock(1) && !gStaffUnlocked[1],"failed administrative session transaction never enables functions");
        BV_SQL("DROP TRIGGER qa_fail_staff");
        qSStaffEpoch=gStaffEpoch[1];Check(BVStaff_Grant(gA[1][aID],0),"revoke role invalidates live staff state");
        gStaffPhase[1]=5;BVStaff_Verified(1,true,qSStaffEpoch,gA[1][aID]);Check(!gStaffUnlocked[1] && !BVStaff_Allowed(1,BV_STAFF_INFO),"late successful callback cannot restore revoked access");gStaffPhase[1]=0;
        BVStaff_Close(0);gAuthLastAttempt[0]=0;BVStaff_Login(0);Check(gStaffPhase[0]==4,"subsequent staff login requires password verification");BV2_Dialog(0,BV_D_STAFF_LOGIN,1,0,"Неверный_456");qSPhase=4;
    }
    if(qSPhase==4 && gStaffPhase[0]==0){
        Check(!gStaffUnlocked[0],"real bcrypt rejects wrong administrative password");gAuthLastAttempt[0]=0;BVStaff_Login(0);BV2_Dialog(0,BV_D_STAFF_LOGIN,1,0,qSAdminPassword);qSPhase=5;
    }
    if(qSPhase==5 && gStaffUnlocked[0]){
        Check(BVStaff_Allowed(0,BV_STAFF_INFO),"correct administrative password works after logout");
        Check(BVOrg_SetLeader(gA[0][aID],1),"owner console appoints organisation leader by account");
        Check(BVOrg_Apply(1,1) && !BVOrg_Apply(1,2),"one persistent organisation application per applicant");
        Check(!BVOrg_Accept(1,gA[1][aID],1),"ordinary applicant cannot accept self");
        Check(BVOrg_Accept(0,gA[1][aID],1) && !BVOrg_Accept(0,gA[1][aID],1),"leader admits once and consumes application");
        new org,rank;BVOrg_Get(gA[1][aID],org,rank);Check(org==1 && rank==1,"membership stored by stable account ID");
        BV2_Command(1,"/duty");Check(!gOrgDuty[1],"duty requires being inside own organisation");
        qPos[1][0]=-0.70;qPos[1][1]=499.30;qPos[1][2]=1001.05;qInterior[1]=5;qWorld[1]=101;
        BV2_Command(1,"/duty");Check(gOrgDuty[1] && gChatWork[1]==1,"member begins duty at correct interior and world");
        Check(BVOrg_Leave(1) && !gOrgDuty[1] && gChatWork[1]==0,"leaving organisation revokes duty and work chat");Check(!BVOrg_Leave(0),"leader cannot abandon organisation without handover");
        Check(!BVWorld_Move(0,0),"entrance denies remote teleport");
        qPos[0][0]=607.5;qPos[0][1]=2000.0;qPos[0][2]=14.2;qInterior[0]=0;qWorld[0]=0;
        Check(BVWorld_Move(0,0) && qInterior[0]==5 && qWorld[0]==101 && floatabs(qPos[0][2]-1001.05)<0.01,"nearby entrance moves into real configured interior");
        Check(!BVWorld_Move(0,1),"wrong organisation interior cannot teleport to another entrance");
        gWorldLast[0]=0;Check(BVWorld_Move(0,0) && qInterior[0]==0 && qWorld[0]==0,"matching exit restores own exterior");
        gNativeUI[0]=true;BV2_SendPlaces(0);BV2_Inventory(0);Check(qSMessages>10 && gInvToken[0]>0,"native catalogue and inventory emit complete bounded snapshots");
        qHealth[0]=90.0;new query[180];format(query,sizeof query,"UPDATE inventory SET qty=2 WHERE account_id=%d AND item_id=1",gA[0][aID]);BV_SQL(query);new token=gInvToken[0];
        Check(!BV2_UseItem(0,token,999) && BVStage_Qty(gA[0][aID],1)==2,"native use denies nonexistent item");
        Check(BV2_UseItem(0,token,1) && BVStage_Qty(gA[0][aID],1)==1,"native use applies server-owned item operation");
        Check(!BV2_UseItem(0,token,1) && BVStage_Qty(gA[0][aID],1)==1,"same inventory token cannot spend a second item");
        BV2_Command(0,"/useitem 0 1");Check(BVStage_Qty(gA[0][aID],1)==1,"invalid native use refreshes inventory without consuming items or reopening a closed window");
        BV2_GPS(0,1);Check(gGPSNext[0]==1,"GPS selection is server-owned");BV2_GPS(0,0);Check(gGPSNext[0]==0,"clearing GPS also cancels server arrival target");
        BV2_GPS(0,1);qPos[0][0]=607.5;qPos[0][1]=2000.0;qPos[0][2]=14.2;BV2_CheckGPS(0);Check(gGPSNext[0]==0,"server confirms GPS arrival without depending on unsupported client checkpoint RPC");
        Check(BVOrg_Apply(1,2),"former member can apply to another organisation");BV2_Command(1,"/orgcancel");Check(Scalar("SELECT count(*) AS value FROM organisation_applications")==0,"applicant can cancel own request");
        Check(BVStaff_Grant(gA[1][aID],1),"support can be rehired without automatic unlock");
        new reset[80];format(reset,sizeof reset,"staffreset %d",gA[1][aID]);BV2_Console(reset);
        Check(Scalar("SELECT length(password_hash) AS value FROM staff_credentials WHERE account_id=2")==0 && !gStaffUnlocked[1],"owner password reset clears only credential, never unlocks administrative functions");
        Check(!BVStaff_Teleport(1,4) && !BVStaff_Teleport(0,999),"staff teleport rejects unauthenticated sender and nonexistent site");
        Check(BVStaff_Teleport(0,8) && floatabs(qPos[0][0]+32.0)<0.01 && qCash[0]==BV_START_CASH+BV_PACK_PAY,"authenticated staff teleports only to configured sites without changing money");
        qPos[0][0]=9.5;qPos[0][1]=33.5;qPos[0][2]=8.5;qAngle[0]=67.0;qHealth[0]=80.0;qArmour[0]=20.0;qSkin[0]=7;BVAuth_Capture(0);BVAuth_Save(0);
        if(BVStage_ActiveRun(gA[0][aID])==0){BVStage_Start(0);gLastPacket[0]=gettime();BVStage_TickJob(0);}
        Check(Scalar("SELECT seconds AS value FROM job_runs WHERE account_id=1 AND active_key=1")==1,"unfinished work remains for real restart test");
        Check(Scalar("SELECT count(*) AS value FROM accounts")==2 && Scalar("SELECT count(*) AS value FROM staff_credentials WHERE role=4")==1,"stage two does not invent extra accounts or owners");
        Check(BVStaff_Permissions(5)!=0 && (BVStaff_Permissions(6)&BV_STAFF_MANAGE)!=0 && (BVStaff_Permissions(5)&BV_STAFF_MANAGE)==0,"six staff levels reserve staff assignment for owner6");
        new File:key=fopen(BV_OWNER_KEY_PATH,io_write);fwrite(key,"0123456789abcdef0123456789abcdef0123456789abcdef\n");fclose(key);BVStaff_LoadOwnerCode();
        Check(strlen(gOwnerCode)==48,"private per-installation bootstrap key loads only without existing owner");
        Check(!BVStaff_ClaimOwner(1,"ffffffffffffffffffffffffffffffffffffffffffffffff") && BVStaff_Role(gA[1][aID])==1,"wrong bootstrap secret cannot grant any staff rights");
        new failureQuery[320];format(failureQuery,sizeof failureQuery,"CREATE TEMP TRIGGER qa_owner_fail BEFORE INSERT ON server_security BEGIN SELECT RAISE(ABORT,'fixture'); END");BV_SQL(failureQuery);
        Check(!BVStaff_ClaimOwner(1,"0123456789abcdef0123456789abcdef0123456789abcdef") && BVStaff_Role(gA[1][aID])==1 && strlen(gOwnerCode)==48,"failed bootstrap transaction preserves previous role and reusable secret");
        BV_SQL("DROP TRIGGER qa_owner_fail");
        Check(BVStaff_ClaimOwner(1,"0123456789abcdef0123456789abcdef0123456789abcdef") && BVStaff_Role(gA[1][aID])==6 && !gStaffUnlocked[1],"correct private code grants owner6 without bypassing separate admin password");
        Check(!gOwnerCode[0] && !fexist(BV_OWNER_KEY_PATH) && Scalar("SELECT count(*) AS value FROM server_security WHERE name='owner_bootstrap'")==1,"successful owner claim consumes file and persists one-time marker");
        Check(!BVStaff_ClaimOwner(0,"0123456789abcdef0123456789abcdef0123456789abcdef") && BVStaff_Role(gA[0][aID])==4,"used bootstrap code cannot assign another account");
        BVStaff_LoadOwnerCode();Check(!gOwnerCode[0],"bootstrap remains closed while owner exists");
        Check(!BVStaff_Allowed(0,BV_STAFF_MANAGE) && !BVStaff_Allowed(1,BV_STAFF_MANAGE),"lower rank and locked owner cannot use staff-management commands");
        BV2_Command(1,"/setadmin 1 5");Check(BVStaff_Role(gA[0][aID])==4,"locked owner cannot assign staff through the actual chat command");
        Check(!BVStaff_Grant(gA[1][aID],0,gA[1][aID]) && BVStaff_Role(gA[1][aID])==6,"in-game staff assignment cannot remove the last owner");
        QQuest_Arrival();
        BV4_Command(1,"/mm");
        new cityInput[1];
        OnDialogResponse(1,qDialog[1],1,23,cityInput);
        Check(!strcmp(qDialogTitle[1],"Городская жизнь") && strfind(qDialogBody[1],"Альбом города")>=0 &&
              strfind(qDialogBody[1],"Городское такси")>=0,"original /mm reaches the new combined City hub");
        OnDialogResponse(1,qDialog[1],1,0,cityInput);
        Check(!strcmp(qDialogTitle[1],"Доска объявлений"),"City hub reaches the actual classifieds menu");
        QRoleplayScene();
        QStage3Jobs();
        QBPQuestChecks();
        QClassifieds();
        QLandmarks();
        QBPRewardChecks();
        QCommunityChecks();
        QCalendarChecks();
        QStage4Start();
    }
    return 1;
}
