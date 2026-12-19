stock QStage4PromoAdmin() {
    new cash=qCash[1],shown=qDialog[0];
    BV5_Command(0,"/promoinfo QA_CODE");
    Check(qDialog[0]==shown && strfind(qSLast[0],"Основатель6")>=0,"rank4 cannot view exact promo details");
    BV5_Command(0,"/revokepromo QA_CODE");
    Check(qDialog[0]==shown && Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==1,"rank4 cannot prepare a promo revocation");
    BV5_Command(1,"/promoinfo QA_CODE");
    Check(qDialog[1]==gDonateDialog[1] && gDonateAction[1]==0,"the authenticated owner can inspect exact promo details");
    BV5_Command(1,"/revokepromo QA_CODE");
    new pending=gDonateDialog[1];
    Check(gDonateAction[1]==BV_PROMO_REVOKE_ACTION && gPromoRevokeUntil[1]>gettime() && Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==1,"request alone never closes redemption");
    BV5_Dialog(1,pending,0,-1,"");
    Check(gPromoRevokeUntil[1]==0 && !BV5_Dialog(1,pending,1,-1,""),"cancelled promo confirmation cannot be reused");

    BV5_Command(1,"/revokepromo QA_CODE");pending=gDonateDialog[1];gPromoRevokeUntil[1]=gettime();
    BV5_Dialog(1,pending,1,-1,"");
    Check(Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==1,"expired promo confirmation cannot modify quota");

    BV5_Command(1,"/revokepromo QA_CODE");pending=gDonateDialog[1];BVStaff_Close(1);
    Check(BVStaff_Unlock(1),"owner reopens a distinct authenticated session");
    BV5_Dialog(1,pending,1,-1,"");
    Check(Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==1,"old confirmation cannot modify quota after a new staff session");

    BV_SQL("CREATE TEMP TRIGGER qa_revoke_fail BEFORE INSERT ON audit WHEN NEW.kind='promo_revoked' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BV5_Command(1,"/revokepromo QA_CODE");pending=gDonateDialog[1];BV5_Dialog(1,pending,1,-1,"");
    Check(Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==1,"failed audit atomically restores promo quota");
    BV_SQL("DROP TRIGGER qa_revoke_fail");

    BV5_Command(1,"/revokepromo QA_CODE");pending=gDonateDialog[1];BV5_Dialog(1,pending,1,-1,"");
    Check(Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==0 && !BV4_Redeem(0,"QA_CODE"),"confirmed revocation rejects future claims by another account");
    Check(Scalar("SELECT count(*) AS value FROM promo_claims")==1 && qCash[1]==cash,"revocation preserves the existing reward and claim");
    Check(!BV5_Dialog(1,pending,1,-1,"") && Scalar("SELECT count(*) AS value FROM audit WHERE kind='promo_revoked'")==1,"confirmation replay cannot create another revocation audit");
    Check(!BV4_CreatePromo(1,"QA_CODE",500,2),"revoked name cannot be reissued");
}

stock QAdminWorld() {
    new Float:x0,Float:y0,Float:z0,Float:x1,Float:y1,Float:z1,xWorld=qWorld[0],yWorld=qWorld[1],
        xInterior=qInterior[0],yInterior=qInterior[1],vehicles=qVehiclesCreated,dialog,session,
        bool:expanded=gExpandedProfile[1];
    // Preserve player 0's legacy unfinished packing fixture: these unrelated travel checks
    // require a free actor; the previous route test still proves real work cancellation.
    new packing=BVStage_ActiveRun(gA[0][aID]),packingQuery[180];
    if(packing>0){
        format(packingQuery,sizeof packingQuery,"UPDATE job_runs SET active_key=NULL WHERE id=%d AND active_key=1",packing);
        Check(BV_SQL(packingQuery) && BVStage_ActiveRun(gA[0][aID])==0,"isolate control fixture without cancelling pre-existing packing");
    }
    QGetPos(0,x0,y0,z0);QGetPos(1,x1,y1,z1);QPos(0,118.0,140.0,11.0);QPos(1,123.0,140.0,11.0);
    qWorld[0]=0;qWorld[1]=0;qInterior[0]=0;qInterior[1]=0;gLastPacket[0]=gettime();gLastPacket[1]=gettime();

    gExpandedProfile[1]=false;gAdminCarLast[1]=0;
    BV4_Command(1,"/car");dialog=qDialog[1];
    Check(gAdminWorldCar[1][awRows]==2 && gAdminWorldModelRows[1][0]==411 && gAdminWorldModelRows[1][1]==420 &&
          strfind(qDialogBody[1],"405")<0 && qVehiclesCreated==vehicles,"bare /car displays only legacy-admitted vehicles without spawning");
    BVAdminWorld_Dialog(1,dialog,1,2);
    Check(qVehiclesCreated==vehicles,"out-of-range car selection has no world effect");
    BV4_Command(1,"/car 405");
    Check(qVehiclesCreated==vehicles,"typed route shares the same client-model filter");
    gExpandedProfile[1]=true;BV4_Command(1,"/car");dialog=qDialog[1];
    Check(gAdminWorldCar[1][awRows]==7,"expanded profile exposes exactly the verified temporary list");
    gExpandedProfile[1]=false;BVAdminWorld_Dialog(1,dialog,1,2);
    Check(qVehiclesCreated==vehicles,"changing client admission before accepting revalidates the selected model");
    BV4_Command(1,"/car");dialog=qDialog[1];session=gStaffSession[1];gStaffSession[1]++;
    BVAdminWorld_Dialog(1,dialog,1,0);gStaffSession[1]=session;
    Check(qVehiclesCreated==vehicles,"a different administrative session cannot reuse an old car dialog");
    BV4_Command(1,"/car");dialog=qDialog[1];qWorld[1]=10;
    BVAdminWorld_Dialog(1,dialog,1,0);qWorld[1]=0;
    Check(qVehiclesCreated==vehicles,"confirmation rechecks ordinary exterior world");
    BV4_Command(1,"/car");dialog=qDialog[1];BVAdminWorld_Dialog(1,dialog,1,0);BVAdminWorld_Dialog(1,dialog,1,0);
    Check(qVehiclesCreated==vehicles+1 && qVehicleModel==411,"a supported selected temporary model is created once despite replay");
    gAdminCarLast[1]=0;BV4_Command(1,"/car 420");
    Check(qVehiclesCreated==vehicles+2 && qVehicleModel==420,"existing typed legacy model continues to work");
    BV4_ResetTemporary(1);gExpandedProfile[1]=expanded;gAdminCarLast[1]=0;

    BV5_Command(0,"/goto 1 Проверка ранга");
    qWorld[0]=11;BV5_Command(1,"/goto 0 Проверка мира");qWorld[0]=0;
    qInterior[0]=1;BV5_Command(1,"/gethere 0 Проверка интерьера");qInterior[0]=0;
    Check(QRange(0,0.01,118.0,140.0,11.0) && QRange(1,0.01,123.0,140.0,11.0),
          "typed teleports refuse higher staff or different virtual worlds and interiors");
    BV5_Command(1,"/goto 0 Проверка перехода");
    Check(QRange(1,0.01,118.0,140.0,11.0),"typed goto reaches the live same-world target");
    QPos(1,123.0,140.0,11.0);BV5_Command(1,"/gethere 0 Проверка вызова");
    Check(QRange(0,0.01,123.0,140.0,11.0),"typed gethere moves only the lower-rank player to the administrator");

    BVAdminWorld_Command(0,"/givegun 1 22 30");BVAdminWorld_Command(1,"/givegun 0 35 30");
    BVAdminWorld_Command(1,"/givegun 0 22 251");BVAdminWorld_Command(1,"/givegun 0 22 30 trailing");
    qWorld[0]=11;BVAdminWorld_Command(1,"/givegun 0 22 30");qWorld[0]=0;
    QPos(0,180.0,140.0,11.0);BVAdminWorld_Command(1,"/givegun 0 22 30");QPos(0,123.0,140.0,11.0);
    Check(!qGameWeaponGrants,"temporary game item rejects bad role, unsupported ID, excessive quantity, extra tokens, wrong world and distance");
    BV_SQL("CREATE TEMP TRIGGER qa_game_grant_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_game_weapon_grant' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    BVAdminWorld_Command(1,"/givegun 0 22 30");
    Check(!qGameWeaponGrants,"failed audit prevents giving anything");
    BV_SQL("DROP TRIGGER qa_game_grant_fail");
    BVAdminWorld_Command(1,"/givegun 0 22 30");BVAdminWorld_Command(1,"/givegun 0 22 30");
    Check(qGameWeaponGrants==1 && qGameWeaponTarget==0 && qGameWeaponID==22 && qGameWeaponAmmo==30 &&
          Scalar("SELECT count(*) AS value FROM audit WHERE kind='staff_game_weapon_grant'")==1,
          "temporary item command reaches exactly the lower-rank actor with a single audited, rate-limited grant");

    BVAdminWorld_Command(0,"/adminzone");BVAdminWorld_Command(0,"/adminzone set Проверка ранга");
    qWorld[1]=11;BVAdminWorld_Command(1,"/adminzone set Проверка мира");qWorld[1]=0;
    Check(Scalar("SELECT count(*) AS value FROM server_security WHERE name LIKE 'admin_zone_%'")==0,
          "there is no invented zone and configuration is founder-only in the normal exterior world");
    QPos(1,140.0,143.0,12.0);BVAdminWorld_Command(1,"/adminzone set Проверенная точка");
    Check(Scalar("SELECT count(*) AS value FROM server_security WHERE name LIKE 'admin_zone_%'")==3,"founder records one complete current-position configuration");
    qWorld[0]=11;BVAdminWorld_Command(0,"/adminzone");qWorld[0]=0;
    Check(QRange(0,0.01,123.0,140.0,11.0),"zone never moves someone out of another world");
    BVAdminWorld_Command(0,"/adminzone");
    Check(QRange(0,0.01,140.0,143.0,12.0),"role-checked visit reaches the verified configured exterior");
    BV_SQL("CREATE TEMP TRIGGER qa_admin_zone_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_admin_zone_config' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    QPos(1,141.0,144.0,13.0);BVAdminWorld_Command(1,"/adminzone set Ошибка записи");
    BV_SQL("DROP TRIGGER qa_admin_zone_fail");
    Check(Scalar("SELECT value FROM server_security WHERE name='admin_zone_x'")==140000,"failed configuration audit preserves old point");
    BVAdminWorld_Command(1,"/adminzone reset Проверка сброса");
    Check(Scalar("SELECT count(*) AS value FROM server_security WHERE name LIKE 'admin_zone_%'")==0,"founder can reset the zone and disable future visits");

    if(packing>0){
        format(packingQuery,sizeof packingQuery,"UPDATE job_runs SET active_key=1 WHERE id=%d AND active_key IS NULL",packing);
        Check(BV_SQL(packingQuery) && BVStage_ActiveRun(gA[0][aID])==packing,"restore exactly the unfinished packing row for the real restart fixture");
    }
    QPos(0,x0,y0,z0);QPos(1,x1,y1,z1);qWorld[0]=xWorld;qWorld[1]=yWorld;qInterior[0]=xInterior;qInterior[1]=yInterior;
    BVAuth_Capture(0);BVAuth_Save(0);BVAuth_Capture(1);BVAuth_Save(1);
}
stock QStage4Start() {
    new rank[40],query[400],org,orgRank;
    for(new role=1;role<=6;role++){
        BVStaff_Rank(role,rank,sizeof rank);Check(rank[0]!=0,"each of six staff ranks has a visible name");
        for(new previous=1;previous<role;previous++)Check(BVStaff_Color(role)!=BVStaff_Color(previous),"staff colours are distinct per rank");
    }
    Check(!BVStaff_Announce(1,"Locked owner") && !BVStaff_Leader(0,gA[1][aID],2),"locked owner and lower administrator cannot announce or appoint leaders");
    Check(!BVStaff_TempSkin(1,1,7) && !BVStaff_Car(1,411),"temporary world tools require separate administrative login");
    Check(BVStaff_Unlock(1),"fixture opens a fresh owner session through production transaction");
    Check(strfind(qSLast[0],"авторизовался как Основатель")>=0 && qSColor[0]==BVStaff_Color(6),"admin login announces real display name and rank only to authorised staff");
    Check(BVStaff_Leader(1,gA[1][aID],2),"authenticated senior administrator appoints leader by stable account ID");
    BVOrg_Get(gA[1][aID],org,orgRank);Check(org==2 && orgRank==6 && !gOrgDuty[1],"leader assignment changes organisation and clears duty");
    Check(!BVStaff_Leader(1,999999,1) && !BVStaff_Leader(1,gA[1][aID],4),"invalid leader target and organisation leave memberships untouched");
    gChatLast[0]=0;BVChat_Send(0,BV_CHAT_ADMIN,"Привет всем");
    Check(strfind(qSLast[1],"[A] [Администратор]")==0 && strfind(qSLast[1],"Привет всем")>0,"admin channel includes prefix, rank, display name and message");
    gChatLast[0]=0;Check(BVStaff_Announce(0,"Всем {FF0000} привет"),"rank4 can use global announcement after login");
    Check(strfind(qSLast[1],"[Администратор]")==0 && strfind(qSLast[1],"{FF0000}")==-1,"global announcement strips injected colour markup");
    Check(!BVStaff_Announce(0,"Flood"),"global announcement shares chat flood protection");
    BV_SQL("CREATE TEMP TRIGGER qa_announce_fail BEFORE INSERT ON audit WHEN NEW.kind='staff_announce' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    gChatLast[0]=0;new sent=qSCount[1];Check(!BVStaff_Announce(0,"Store failed") && qSCount[1]==sent,"failed announcement audit never broadcasts");BV_SQL("DROP TRIGGER qa_announce_fail");
    Check(BVStaff_Grant(gA[0][aID],2) && BVStaff_Unlock(0),"rank2 test uses production role and authentication state");
    gChatLast[0]=0;Check(!BVStaff_Announce(0,"rank2 denied"),"global administrative channel is unavailable below level3");
    Check(BVStaff_Grant(gA[0][aID],3) && BVStaff_Unlock(0),"rank3 unlocks through production role state");
    gChatLast[0]=0;Check(BVStaff_Announce(0,"rank3 allowed") && strfind(qSLast[1],"[Ст.Модератор]")==0,"rank3 uses its configured short name in global chat");
    Check(BVStaff_Grant(gA[0][aID],4) && BVStaff_Unlock(0),"fixture restores original persisted administrator rank");
    BV_SQL("CREATE TEMP TRIGGER qa_leader_fail BEFORE INSERT ON audit WHEN NEW.kind='org_leader_admin' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVStaff_Leader(1,gA[1][aID],3),"leader appointment rejects real audit write failure");BV_SQL("DROP TRIGGER qa_leader_fail");
    BVOrg_Get(gA[1][aID],org,orgRank);Check(org==2 && orgRank==6,"failed leader handover restores all membership changes");
    new baseSkin=gA[1][aSkin];
    Check(!BVStaff_TempSkin(1,1,10),"base clients never receive a skin missing from their admitted profile");
    BV4_Command(1,"/bvprofile 4");Check(gExpandedProfile[1] && BVStaff_TempSkin(1,1,10),"expanded profile permits a CPU-admitted Barvikha skin");
    Check(!BVStaff_TempSkin(1,1,221) && !BVStaff_TempSkin(1,1,0),"rejected Chucky and missing composite player stay unavailable");

    Check(BVStaff_TempSkin(1,1,7) && qSkin[1]==7,"temporary skin changes the live actor");
    BVAuth_Capture(1);BVAuth_Save(1);format(query,sizeof query,"SELECT skin AS value FROM accounts WHERE id=%d",gA[1][aID]);
    Check(gA[1][aSkin]==baseSkin && Scalar(query)==baseSkin,"autosave never persists an administrator's temporary skin");
    Check(!BVStaff_TempSkin(0,1,8) && !BVStaff_TempSkin(1,1,500),"lower rank cannot change owner and unadmitted skins are rejected");
    QJobPlace(1,4);Check(BVStaff_Car(1,411) && qVehiclesCreated==1,"authenticated staff can create admitted temporary transport");
    Check(!BVStaff_Car(1,411) && !BVStaff_Car(1,600),"vehicle flood and unsupported models cannot create world objects");
    Check(BVStaff_TempSkin(1,0,8),"senior staff can temporarily change a lower ranked player");
    BVStaff_Close(1);Check(qSkin[0]==gA[0][aSkin] && !gTempSkin[0],"issuer logout restores temporary skins of other players too");Check(qSkin[1]==baseSkin && !gTempSkin[1] && !qVehicleAlive[1],"staff logout restores canonical skin and destroys temporary transport");
    Check(BVStaff_Unlock(1),"staff can reopen session for catalog administration");
    Check(!BV4_CreatePromo(0,"QA_CODE",100,2) && !BV4_CreatePromo(1,"BAD'CODE",100,2),"promo creation requires owner role and bounded identifier");
    Check(BV4_CreatePromo(1,"QA_CODE",500,2) && !BV4_CreatePromo(1,"QA_CODE",999,9),"promo configuration persists once with immutable unique code");
    BV_SQL("CREATE TEMP TRIGGER qa_promo_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='promo_pay' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    new before=qCash[1];Check(!BV4_Redeem(1,"QA_CODE") && qCash[1]==before && Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==2,"failed promo reward restores code quota and money");
    BV_SQL("DROP TRIGGER qa_promo_fail");
    Check(BV4_Redeem(1,"QA_CODE") && qCash[1]==before+500 && !BV4_Redeem(1,"QA_CODE"),"promo rewards exactly once per account");
    Check(Scalar("SELECT uses_left AS value FROM promo_codes WHERE code='QA_CODE'")==1 && Scalar("SELECT count(*) AS value FROM promo_claims")==1,"replayed redemption never consumes another activation");
    QStage4PromoAdmin();
    gExpandedProfile[1]=false;Check(!BVDealer_Ready(1,4) && BVDealer_Ready(1,12),"old clients retain Divo support but cannot buy an unavailable expanded car");
    gExpandedProfile[1]=true;Check(BVDealer_Ready(1,4) && !BVDealer_Ready(1,9),"expanded profile exposes verified Oka and keeps ambiguous Camry generation closed");
    Check(!BVDealer_Buy(1,0) && !BVDealer_Buy(1,-1) && !BVDealer_Buy(1,13),"catalogued price alone cannot sell an unadmitted or invalid model");
    QJobPlace(1,7);Check(!BVDealer_Buy(1,12),"vehicle purchase requires presence at showroom");QJobPlace(1,8);
    Check(!BVDealer_Buy(1,12),"insufficient funds cannot create ownership");
    new balance=qCash[1];format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",balance+200000000,gA[1][aID]);BV_SQL(query);gA[1][aCash]=balance+200000000;qCash[1]=gA[1][aCash];
    BV_SQL("CREATE TEMP TRIGGER qa_dealer_fail BEFORE INSERT ON wallet_ledger WHEN NEW.cause='vehicle_buy' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVDealer_Buy(1,12) && qCash[1]==balance+200000000 && Scalar("SELECT count(*) AS value FROM owned_vehicles")==0,"real purchase write failure restores money and removes uncommitted ownership");BV_SQL("DROP TRIGGER qa_dealer_fail");
    Check(BVDealer_Row(0,3)==4 && BVDealer_Row(1,1)==8 && BVDealer_Row(2,2)==12,"filtered dealership rows retain original catalog identities");
    Check(BVDealer_Row(-1,0)==-1 && BVDealer_Row(3,0)==-1 && BVDealer_Row(2,-1)==-1 && BVDealer_Row(2,3)==-1,"invalid class and visible row never map to a vehicle");
    BV4_Command(1,"/dealer");new dialog=gMenuDialog[1];Check(gMenuAction[1]==13,"dealer command opens the three classes");
    BV4_Dialog(1,dialog,1,3,"");Check(gMenuAction[1]==0,"invalid class does not open a catalog or purchase");
    BV4_Command(1,"/autoshop");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,1,"");
    Check(gMenuAction[1]==10 && gMenuTarget[1]==1,"the alias opens the same chooser and middle class");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,2,"");Check(gMenuAction[1]==10 && gMenuTarget[1]==1,"unmapped model stays in the class catalog without purchase confirmation");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,0,-1,"");Check(gMenuAction[1]==13,"catalog Back returns to class chooser");
    BV4_Command(1,"/mm");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,8,"");Check(gMenuAction[1]==13,"player menu opens the same dealership class chooser");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,2,"");Check(gMenuAction[1]==10 && gMenuTarget[1]==2,"premium class opens its own catalog");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,2,"");Check(gMenuAction[1]==11 && gMenuTarget[1]==12,"premium display row two confirms Divo at persistent row twelve");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,0,-1,"");Check(gMenuAction[1]==10 && gMenuTarget[1]==2 && Scalar("SELECT count(*) AS value FROM owned_vehicles")==0 && qCash[1]==balance+200000000,"confirmation Back restores the same catalog without debiting cash");
    Check(!BV4_Dialog(1,dialog,1,0,""),"dismissed confirmation cannot purchase a model");
    dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,2,"");dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,0,"");
    Check(qCash[1]==balance && Scalar("SELECT count(*) AS value FROM owned_vehicles")==1,"confirmed dealership purchase commits exact historic base price and ownership");
    Check(!BV4_Dialog(1,dialog,1,0,"") && Scalar("SELECT count(*) AS value FROM owned_vehicles")==1,"same purchase dialog response cannot buy a second vehicle");
    new owned=Scalar("SELECT id AS value FROM owned_vehicles LIMIT 1");
    Check(!BVDealer_Call(0,owned) && BVDealer_Call(1,owned),"garage call verifies account ownership");gGarageLast[1]=0;
    Check(!BVDealer_Call(1,owned),"existing world vehicle cannot be cloned by repeated garage calls");
    BV4_Cleanup(1);BVDealer_Garage(1);Check(gGarageRows[1][0]==owned,"cleanup removes world instance while persistent garage ownership remains");
    new currentGarage=gMenuDialog[1],baseSpawns=qVehiclesCreated, bool:garageSeed=BV_Begin();
    if(garageSeed){
        format(query,sizeof query,"UPDATE owned_vehicles SET id=%d WHERE id=%d",owned+100,owned);
        garageSeed=BV_SQL(query);
        format(query,sizeof query,"INSERT INTO owned_vehicles(id,account_id,catalog_row,source_model,runtime_model,price,created_at) VALUES(%d,%d,999,0,405,1,0)",owned,gA[1][aID]);
        garageSeed=garageSeed && BV_SQL(query);
        if(garageSeed){
            BV4_Command(1,"/mycars");
            new legacyText=strfind(qDialogBody[1],"Модель #405"),divoText=strfind(qDialogBody[1],"Bugatti Divo");
            Check(gGarageRows[1][0]==owned && gGarageRows[1][1]==owned+100 && legacyText>=0 && divoText>legacyText,
                  "garage renders one line per owned ID including an old catalog row");
            Check(strfind(qDialogBody[1],"Нужен пакет")>=0 && !BVDealer_ClientModel(1,405) && BVDealer_ClientModel(1,411),
                  "garage model availability uses the same gate as summon");
            new garageDialog=gMenuDialog[1];BV4_Dialog(1,currentGarage,1,0,"");
            Check(gMenuDialog[1]==garageDialog && qVehiclesCreated==baseSpawns,"a stale garage reply cannot summon any vehicle");
            BV4_Dialog(1,garageDialog,1,0,"");
            Check(qVehiclesCreated==baseSpawns,"visible unsupported legacy row cannot summon another car");
            BV4_Command(1,"/mycars");BV4_Dialog(1,gMenuDialog[1],1,1,"");
            Check(qVehiclesCreated==baseSpawns+1,"second visible garage row summons the selected Divo");
            BV4_Cleanup(1);
        }
        BV_Rollback();
    }
    Check(garageSeed && Scalar("SELECT count(*) AS value FROM owned_vehicles")==1,
          "legacy garage fixture leaves real owned rows and economics unchanged");
    BV4_Menu(1);dialog=gMenuDialog[1];BV4_Dialog(1,dialog,1,0,"");Check(gMenuAction[1]==2,"player menu opens statistics through existing server dialogs");
    Check(!BV4_Dialog(1,dialog,1,0,""),"expired menu response cannot run another action");
    gAuthLastAttempt[1]=0;BV4_PasswordStart(1);gAuthLastAttempt[1]=0;BV4_Dialog(1,BV_D_PASS_OLD,1,0,BV_QA_INCORRECT_INPUT);qSPhase=6;
    return 1;
}
new qPassVerified;
forward QNewPassword(playerid,bool:success);
public QNewPassword(playerid,bool:success){
    #pragma unused playerid
    qPassVerified=success ? 1:-1;return 1;
}
stock QQuickHelp() {
    new base=qCash[0],original=BVQuest_Stage(gA[0][aID]),menu;
    BV4_Command(0,"/help");menu=gMenuDialog[0];
    Check(menu>0 && gMenuAction[0]==BV4_HELP_ACTION && !strcmp(qDialogTitle[0],"Куда дальше?") &&
          strfind(qDialogBody[0],"/quests")>=0,"help command opens actual quick navigation list");
    BV4_Dialog(0,menu,0,0,"");
    Check(!BV4_Dialog(0,menu,1,0,"") && BVQuest_Stage(gA[0][aID])==original,"closing help does not start a quest and stale responses do nothing");
    BV4_Command(0,"/mm");BV4_Dialog(0,gMenuDialog[0],1,21,"");
    Check(gMenuAction[0]==BV4_HELP_ACTION,"main menu opens the same quick help list");
    BV4_Dialog(0,gMenuDialog[0],1,999,"");
    Check(!gMenuDialog[0] && qCash[0]==base,"out-of-range help selection cannot dispatch an action");
    BV4_Command(0,"/help");BV4_Dialog(0,gMenuDialog[0],1,0,"");
    Check(strfind(qDialogTitle[0],"Первые шаги")==0 && BVQuest_Stage(gA[0][aID])==original,"quick help opens the genuine starter quest dialog without starting it");
    BV4_Command(0,"/help");menu=gMenuDialog[0];gEntered[0]=false;
    BV4_Dialog(0,menu,1,0,"");gEntered[0]=true;
    Check(qDialog[0]==menu && qCash[0]==base,"quick help does not route any menu after the player leaves play");
}
stock QStage4Tick() {
    if(qSPhase==6 && gPassPhase[1]==0){
        Check(!gPassPending[1][0],"wrong current password ends change flow without retaining password input");
        gAuthLastAttempt[1]=0;BV4_PasswordStart(1);gAuthLastAttempt[1]=0;BV4_Dialog(1,BV_D_PASS_OLD,1,0,qPassword);qSPhase=7;
    }
    if(qSPhase==7 && gPassPhase[1]==3){
        BV4_Dialog(1,BV_D_PASS_NEW,1,0,BV_QA_REPLACEMENT_INPUT);BV4_Dialog(1,BV_D_PASS_CONFIRM,1,0,BV_QA_REPLACEMENT_INPUT);qSPhase=8;
    }
    if(qSPhase==8 && gPassPhase[1]==0){
        Check(!gPassPending[1][0] && !gPassOldHash[1][0] && !gStaffUnlocked[1],"password change wipes buffers and ends administrative session");
        new hex[65],hash[61],DBResult:r=BVDB_Query(gDatabase,"SELECT password_hash FROM accounts WHERE id=2");BVDB_String(r,"password_hash",hash,sizeof hash);BVDB_Free(r);BVAuth_Password(BV_QA_REPLACEMENT_INPUT,hex,sizeof hex);
        bcrypt_verify(1,"QNewPassword",hex,hash);qSPhase=9;
    }
    if(qSPhase==9 && qPassVerified!=0){
        Check(qPassVerified==1,"new account password is verified by real bcrypt against persisted hash");
        new epoch=gPassEpoch[1];BV4_PasswordVerified(1,true,epoch-1,gAuthEpoch[1],gA[1][aID]);
        Check(gPassPhase[1]==0,"stale password callback cannot reopen credentials flow");
        BV4_Cleanup(1);QStage5();QStage5Bank();QStage5Moderation();QFamily();QMapMarkers();QHousing();QFamilyWar();QQuest_Reward();QBusiness();QClothes();QFuelTest();QStage5WeeklyShop();QPhone();QQuickHelp();QBusinessFinance();QDealerShowrooms();QMPEvents();QTaxiTest();QShuttleTest();QUsedCars();QBPCoreChecks();printf("STAGE_TEST_RESULT_NONCE checks=%d failures=%d",qChecks,qFailures);qPhase=99;qSPhase=99;
    }
    return 1;
}

stock QDealerShowroomMark(Float:x,Float:y,const name[]) {
    QPos(1,x,y,10.0);gLastPacket[1]=gettime();
    new marker=BVMarker_Draft(1,BV_MARKER_BUSINESS,name);
    if(marker<=0 || !BVMarker_Review(1,marker) || !BVMarker_Change(1,marker,true,"Проверка автосалона") ||
       !BVBusiness_SetListing(1,marker,BV_BUSINESS_GENERAL,0,0,"Тестовая точка салона"))return 0;
    return marker;
}
stock bool:QDealerReadVenue(tier,&marker,&revision){
    new name[29],Float:x,Float:y,Float:z;
    return BVDealer_ResolveShowroom(tier,marker,revision,name,sizeof name,x,y,z);
}
stock QDealerDialog(tier,visible) {
    BV4_Command(1,"/dealer");BV4_Dialog(1,gMenuDialog[1],1,tier,"");
    BV4_Dialog(1,gMenuDialog[1],1,visible,"");return gMenuDialog[1];
}
stock QDealerShowrooms(){
    new venue,revision,dialog,rows=Scalar("SELECT count(*) AS value FROM owned_vehicles"),cash=qCash[1],query[245],cmd[100];
    new Float:oldX,Float:oldY,Float:oldZ;GetPlayerPos(1,oldX,oldY,oldZ);
    Check(QDealerReadVenue(0,venue,revision) && venue==8 && !revision,"unconfigured class retains legacy GPS8");
    Check(BVStaff_Unlock(1),"founder has an authenticated showroom configuration session");
    new budget=QDealerShowroomMark(145.0,360.0,"Бюджетный салон"),
        middle=QDealerShowroomMark(220.0,365.0,"Средний салон"),
        premium=QDealerShowroomMark(330.0,390.0,"Премиум салон");
    Check(budget>0 && middle>budget && premium>middle,"three separate verified general venue fixtures");
    format(cmd,sizeof cmd,"/dealer set 1 %d Тест автосалона",budget);BV4_Command(0,cmd);
    Check(!Scalar("SELECT count(*) AS value FROM dealer_showrooms"),"ordinary player cannot configure venue");
    BV4_Command(1,cmd);
    Check(QDealerReadVenue(0,venue,revision) && venue==budget && revision==1,"founder command configures first class");
    new arenaID=BV_MARKER_OFFSET+Scalar("SELECT COALESCE(max(marker_seq),0) AS value FROM map_marker_arenas");
    Check(!BVDealer_SetShowroom(1,1,budget,"Дублировать точку") && !BVDealer_SetShowroom(1,1,arenaID,"Арена не салон"),
        "classes cannot share the same marker and arena is not a venue");
    Check(BVDealer_SetShowroom(1,1,middle,"Настройка среднего") && BVDealer_SetShowroom(1,2,premium,"Настройка премиума"),
        "each other class has its own point");
    BV4_Command(1,"/dealer gps 2");Check(gGPSNext[1]==middle,"direct route targets the matching class only");
    gExpandedProfile[1]=true;gLastPacket[1]=gettime();
    dialog=QDealerDialog(0,3);BV4_Dialog(1,dialog,1,0,"");
    Check(qCash[1]==cash && Scalar("SELECT count(*) AS value FROM owned_vehicles")==rows,"another class venue cannot purchase budget row");
    QPos(1,145.0,360.0,10.0);gLastPacket[1]=gettime();
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",cash+50000,gA[1][aID]);
    Check(BV_SQL(query),"seed exact test purchase amount");BV5_SyncCash(gA[1][aID]);
    dialog=QDealerDialog(0,3);
    Check(gMenuAction[1]==11 && gMenuTarget[1]==4 && gDealerQuote[1][dqVenue]==budget,"catalog preserves Oka row and showroom binding");
    Check(BVDealer_SetShowroom(1,0,budget,"Повторная проверка точки"),"settings advance existing class revision");
    BV4_Dialog(1,dialog,1,0,"");
    Check(qCash[1]==cash+50000 && Scalar("SELECT count(*) AS value FROM owned_vehicles")==rows,"old confirmation does not buy after venue revision");
    dialog=QDealerDialog(0,3);BV4_Dialog(1,dialog,1,0,"");BV4_Dialog(1,dialog,1,0,"");
    Check(qCash[1]==cash && Scalar("SELECT count(*) AS value FROM owned_vehicles")==rows+1 &&
        Scalar("SELECT count(*) AS value FROM owned_vehicles WHERE catalog_row=4 AND price=50000")==1,
        "correct venue buys exact persistent Oka row once");
    QPos(1,330.0,390.0,10.0);gLastPacket[1]=gettime();
    Check(BVMarker_Review(1,premium) && BVMarker_Change(1,premium,false,"Закрыли премиум салон"),"archive a real configured venue");
    QJobPlace(1,8);
    Check(!QDealerReadVenue(2,venue,revision) && !BVDealer_Buy(1,12) && QDealerReadVenue(1,venue,revision) && venue==middle,
        "archived class has no silent GPS8 fallback and other classes stay available");
    // Restore the earlier unique Divo restart fixture without altering the showroom data.
    format(query,sizeof query,"DELETE FROM owned_vehicles WHERE account_id=%d AND catalog_row=4 AND price=50000",gA[1][aID]);
    Check(BV_SQL(query) && Scalar("SELECT count(*) AS value FROM owned_vehicles")==rows,"remove only synthetic showroom purchase after its checks");
    BV2_GPS(1,0);QPos(1,oldX,oldY,oldZ);BVStaff_Close(1);
}
