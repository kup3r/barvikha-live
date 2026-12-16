new qSPhase,qSMessages,qSStaffEpoch;
new const qSAdminPassword[]="Админ_456!";
stock QCheckpoint(id,Float:x,Float:y,Float:z,Float:size){
    #pragma unused id,x,y,z,size
    return 1;
}
stock QDisableCheckpoint(id){
    #pragma unused id
    return 1;
}
#define SetPlayerCheckpoint QCheckpoint
#define DisablePlayerCheckpoint QDisableCheckpoint
