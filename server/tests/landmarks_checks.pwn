// Entry fixture uses the actual player menu callback and two-process stage harness.
stock QLandCard(playerid,row) {
    BVLand_Command(playerid,"/landmarks");
    QJobSendDialog(playerid,qDialog[playerid],1,row);
    return qDialog[playerid];
}
stock QLandmarks() {
    new account=gA[1][aID],cash=qCash[1],xp=gA[1][aXP],quest=BVQuest_Stage(account);
    new ledger=Scalar("SELECT count(*) AS value FROM wallet_ledger"),gps=gGPSNext[1],mask;
    new bool:manual=gGPSManual[1],gpsOwner=gGPSJobRun[1];
    Check(BVLand_Command(1,"/landmarks")==1 && BVLand_Command(1,"/landmarksx")==0 &&
        strfind(qDialogTitle[1],"0/5")>=0 && strfind(qDialogBody[1],"Железнодорожный вокзал")>=0 &&
        BVLand_Mask(account,mask) && mask==0,"opening the passport is read-only and shows the admitted station");
    QJobPlace(1,4); // station exterior is GPS 5, not the nearby bus stop (4)
    new stale=QLandCard(1,0);
    Check(strfind(qDialogTitle[1],"Железнодорожный вокзал")>=0 && strfind(qDialogBody[1],"Поставить штамп")>=0,
        "the selected landmark opens its own card before any progress or GPS mutation");
    QJobSendDialog(1,stale,1,1);
    Check(BVLand_Mask(account,mask) && mask==0 && gGPSNext[1]==gps,"wrong position cannot collect a stamp or overwrite the current waypoint");
    QJobPlace(1,5);
    new oldSession=QLandCard(1,0);gA[1][aSession]++;
    QJobSendDialog(1,oldSession,1,1);gA[1][aSession]--;
    Check(BVLand_Mask(account,mask) && !mask,"an older account session cannot stamp");
    new previous=QLandCard(1,0),current=QLandCard(1,1);
    QJobSendDialog(1,previous,1,1);
    Check(BVLand_Mask(account,mask) && !mask && gLandWindow[1][lwID]==current,"previous card cannot act on the newly chosen place");
    QJobSendDialog(1,current,0,-1);
    oldSession=QLandCard(1,0);gLandWindow[1][lwIssued]-=60;
    QJobSendDialog(1,oldSession,1,1);Check(BVLand_Mask(account,mask) && !mask,"expired card cannot stamp");
    qWorld[1]=9;QJobSendDialog(1,QLandCard(1,0),1,1);qWorld[1]=0;
    qInterior[1]=2;QJobSendDialog(1,QLandCard(1,0),1,1);qInterior[1]=0;
    qTestVehicleState[1]=PLAYER_STATE_DRIVER;QJobSendDialog(1,QLandCard(1,0),1,1);qTestVehicleState[1]=PLAYER_STATE_NONE;
    gLastPacket[1]=gettime()-8;QJobSendDialog(1,QLandCard(1,0),1,1);
    Check(BVLand_Mask(account,mask) && !mask,"private world, interior, vehicle and stale movement cannot earn a stamp");
    QJobPlace(1,5);
    BV_SQL("CREATE TEMP TRIGGER qa_landmark_failure BEFORE INSERT ON city_passport_stamps BEGIN SELECT RAISE(ABORT,'fixture'); END");
    QJobSendDialog(1,QLandCard(1,0),1,1);
    BV_SQL("DROP TRIGGER qa_landmark_failure");
    Check(BVLand_Mask(account,mask) && !mask,"failed SQLite statement does not create a phantom stamp");
    // The first mark available here is moved by approved runtime GPS overrides.
    BV_SQL("INSERT INTO gps_overrides(site_id,x,y,z,updated_by,at) VALUES(5,310,2850,4,1,1)");BV5_LoadGPS();
    QJobSendDialog(1,QLandCard(1,0),1,1);
    Check(BVLand_Mask(account,mask) && !mask,"the old coordinates are not admitted after a GPS override");
    QPos(1,310.0,2850.0,4.0);gLastPacket[1]=gettime();
    new once=QLandCard(1,0);QJobSendDialog(1,once,1,1);QJobSendDialog(1,once,1,1);
    QJobSendDialog(1,QLandCard(1,0),1,1);
    Check(BVLand_Mask(account,mask) && mask==(1<<5) && BVLand_Count(mask)==1 && strfind(qDialogTitle[1],"1/5")>=0,
        "current overridden position earns exactly one station stamp even on repeat");
    BV_SQL("DELETE FROM gps_overrides WHERE site_id=5");BV5_LoadGPS();
    static const approved[]={5,1,3,7,8};
    for(new k=1;k<sizeof approved;k++){
        QJobPlace(1,approved[k]);QJobSendDialog(1,QLandCard(1,k),1,1);
    }
    Check(BVLand_Mask(account,mask) && BVLand_Count(mask)==5 && strfind(qDialogTitle[1],"собран 5/5")>=0 &&
        Scalar("SELECT count(*) AS value FROM city_passport_stamps")==5,"unlocked complete album lives only on the player's real account");
    Check(BVLand_Mask(gA[0][aID],mask) && !mask,"different player's album is empty");
    Check(qCash[1]==cash && gA[1][aXP]==xp && BVQuest_Stage(account)==quest &&
        Scalar("SELECT count(*) AS value FROM wallet_ledger")==ledger && gGPSNext[1]==gps && gGPSJobRun[1]==gpsOwner &&
        gGPSManual[1]==manual,"all stamps preserve money, progression, ledger and both kinds of waypoint intent");
    QJobSendDialog(1,QLandCard(1,2),1,0);
    Check(gGPSNext[1]==3 && gGPSManual[1] && !gGPSJobRun[1],"only an explicit GPS button requests the chosen admitted site");
    BV2_GPS(1,gps);gGPSManual[1]=manual;gGPSJobRun[1]=gpsOwner;
    BVLand_Reset(1);QJobPlace(1,4);
}
