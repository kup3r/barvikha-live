// Published locations use the existing independent QJobPlace fixture; car natives are deterministic.
// No remote connections or real balances: stage2 runs two private open.mp processes with SQLite.
stock QShuttlePlace(id,v,site) {
    QJobPlace(id,site);
    qFuelPos[v][0]=qPos[id][0];qFuelPos[v][1]=qPos[id][1];qFuelPos[v][2]=qPos[id][2];
}
stock QShuttleDwell(id,&clock) {
    for(new i=0;i<=BV_SHUTTLE_DWELL;i++){BVShuttle_Pulse(id,clock);clock++;}
}
stock QShuttleTest() {
    new now=gettime(),clock=now,account=gA[1][aID],cash=qCash[1],riderCash=qCash[0],ledger=Scalar("SELECT count(*) AS value FROM wallet_ledger");
    new owned=Scalar("SELECT id AS value FROM owned_vehicles WHERE account_id=2"),v;
    for(new i=1;i<sizeof qVehicleAlive;i++)if(!qVehicleAlive[i]){v=i;break;}
    Check(account>0 && owned>0 && v>0,"shuttle fixture binds a synthetic free world slot to a real garage row");
    if(!v || owned<1)return;
    qVehicleAlive[v]=true;gOwnedWorld[1]=v;BVFuel_Bind(1,owned,v,25);
    qFuelDriver[1]=v;qTestVehicleState[1]=PLAYER_STATE_DRIVER;qInterior[1]=0;qWorld[1]=0;
    qFuelInterior[v]=0;qFuelVirtualWorld[v]=0;qFuelVelocity[v][0]=0.0;qFuelVelocity[v][1]=0.0;qFuelVelocity[v][2]=0.0;
    QShuttlePlace(1,v,4);gStaffFrozen[1]=false;gSpawned[1]=true;gA[1][aHealth]=100.0;
    Check(BVShuttle_Command(1,"/shuttle") && !BVShuttle_Command(1,"/shuttlex") && qDialog[1]==BV_SHUTTLE_INFO &&
        strfind(qDialogBody[1],"рейсов нет")>=0 && strfind(qDialogBody[1],"Автосалон")>=0,"entry shows empty public board and published route; no prefix collision");
    qTestVehicleState[1]=PLAYER_STATE_ONFOOT;BVShuttle_Command(1,"/shuttle start");
    Check(!BVShuttle_OnDuty(1),"on-foot avatar cannot dispatch someone else's car");
    qTestVehicleState[1]=PLAYER_STATE_DRIVER;QShuttlePlace(1,v,5);BVShuttle_Command(1,"/shuttle start");
    Check(!BVShuttle_OnDuty(1),"rail station is distinct from boarding stop 4");
    QShuttlePlace(1,v,4);qFuelPos[v][1]+=40.0;BVShuttle_Command(1,"/shuttle start");
    Check(!BVShuttle_OnDuty(1),"both car and driver must be at the actual starting stop");
    QShuttlePlace(1,v,4);qFuelVelocity[v][0]=0.2;BVShuttle_Command(1,"/shuttle start");
    Check(!BVShuttle_OnDuty(1),"drive-through cannot start run");qFuelVelocity[v][0]=0.0;
    gTaxiAssigned[1]=1;BVShuttle_Command(1,"/shuttle start");gTaxiAssigned[1]=0;
    Check(!BVShuttle_OnDuty(1),"taxi assignment and scheduled route cannot start together");
    BVShuttle_Command(1,"/shuttle start");BVShuttle_Command(0,"/shuttle");
    Check(BVShuttle_OnDuty(1) && gShuttle[1][srAt]==0 && strfind(qDialogBody[0],"ID 1:")>=0,"successful dispatch is discoverable by a second player");
    // A live request otherwise acceptable to the driver cannot steal a scheduled vehicle.
    qTestVehicleState[0]=PLAYER_STATE_ONFOOT;QJobPlace(0,4);gTaxiLastCall[0]=0;BVTaxi_Command(0,"/taxi call 4 8");
    Check(gTaxi[0][txPhase]==TAXI_OPEN && !BVTaxi_Accept(1,gTaxi[0][txID]),"driver already running line cannot accept taxi work");
    BVTaxi_Clear(0,false);
    BVShuttle_Command(1,"/shuttle gps");Check(gGPSNext[1]==4,"driver chooses start waypoint explicitly");
    BVShuttle_Command(0,"/shuttle gps 8");BVShuttle_Command(0,"/shuttle gps 7");
    Check(gGPSNext[0]==8,"passenger can mark a served stop but cannot navigate unserved stops through the line");
    BVShuttle_Pulse(1,clock);BVShuttle_Pulse(1,clock);clock+=9;
    BVShuttle_Pulse(1,clock);clock++;
    Check(!gShuttle[1][srAt] && gShuttle[1][srFirstSample]==clock-1,"duplicate samples and paused timers do not advance a stop");
    qFuelVelocity[v][0]=0.3;BVShuttle_Pulse(1,clock);clock++;qFuelVelocity[v][0]=0.0;
    Check(!gShuttle[1][srFirstSample] && !gShuttle[1][srAt],"moving off cancels incomplete dwell");
    QShuttleDwell(1,clock);
    Check(gShuttle[1][srAt]==1 && gGPSNext[1]==4,"five full seconds advance only one leg; no unsolicited GPS overwrite");
    BVShuttle_Command(1,"/shuttle gps");Check(gGPSNext[1]==8,"next target matches the actual leg");
    qFuelDriver[0]=v;qTestVehicleState[0]=PLAYER_STATE_ONFOOT;BVShuttle_Command(0,"/shuttle bell");
    Check(!gShuttle[1][srBell],"on-foot observer cannot ring");
    qTestVehicleState[0]=PLAYER_STATE_PASSENGER;qFuelDriver[0]=0;BVShuttle_Command(0,"/shuttle bell");
    Check(!gShuttle[1][srBell],"passenger in a different vehicle cannot ring");
    qFuelDriver[0]=v;BVShuttle_Command(0,"/shuttle bell");new notices=qSCount[1];
    BVShuttle_Command(0,"/shuttle bell");
    Check(gShuttle[1][srBell] && notices==qSCount[1] && strfind(qSLast[1],"Автосалон")>=0,"actual passenger rings once per leg and driver sees the correct stop");
    QShuttlePlace(1,v,1);QShuttleDwell(1,clock);
    Check(gShuttle[1][srAt]==1,"jumping over the dealer cannot complete government stop");
    QShuttlePlace(1,v,8);QShuttleDwell(1,clock);
    Check(gShuttle[1][srAt]==2 && !gShuttle[1][srBell],"correct dealer dwell advances and re-arms passenger bell");
    QShuttlePlace(1,v,1);QShuttleDwell(1,clock);QShuttlePlace(1,v,5);QShuttleDwell(1,clock);
    Check(gShuttle[1][srAt]==4 && BVShuttle_OnDuty(1),"serving the station still requires returning to the first stop");
    QShuttlePlace(1,v,4);QShuttleDwell(1,clock);BVShuttle_Command(0,"/shuttle");
    Check(!BVShuttle_OnDuty(1) && strfind(qDialogBody[0],"рейсов нет")>=0 && gGPSNext[1]==8,"completed circle leaves the board and does not redirect navigation");
    BVShuttle_Command(1,"/shuttle start");new epoch=gFuelCarEpoch[1];gFuelCarEpoch[1]++;BVShuttle_Pulse(1,clock);gFuelCarEpoch[1]=epoch;
    Check(!BVShuttle_OnDuty(1),"respawned vehicle identity invalidates the line");
    BVShuttle_Command(1,"/shuttle start");gA[1][aSession]++;BVShuttle_Pulse(1,clock);gA[1][aSession]--;
    Check(!BVShuttle_OnDuty(1),"stale account session cannot continue line");
    BVShuttle_Command(1,"/shuttle start");qWorld[1]=7;BVShuttle_Pulse(1,clock);qWorld[1]=0;
    Check(!BVShuttle_OnDuty(1),"private world closes the public line");
    BVShuttle_Command(1,"/shuttle start");BVShuttle_Pulse(1,gShuttle[1][srExpires]);
    Check(!BVShuttle_OnDuty(1),"expired run cannot remain in service");
    BVShuttle_Command(1,"/shuttle start");BVShuttle_Command(1,"/shuttle stop");BVShuttle_Command(1,"/shuttle stop");
    Check(!BVShuttle_OnDuty(1) && qCash[1]==cash && qCash[0]==riderCash && Scalar("SELECT count(*) AS value FROM wallet_ledger")==ledger,
        "closing twice, riding and completion never move cash or create ledger entries");
    BVShuttle_Reset(1);qFuelDriver[1]=0;qTestVehicleState[1]=PLAYER_STATE_ONFOOT;qFuelDriver[0]=0;qTestVehicleState[0]=PLAYER_STATE_ONFOOT;
    BVFuel_Clear(1);gOwnedWorld[1]=INVALID_VEHICLE_ID;qVehicleAlive[v]=false;
    BV2_GPS(0,0);BV2_GPS(1,0);QPos(0,9.5,33.5,8.5);
}
