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
new bool:qSpectating[3],bool:qControllable[3],qSpecChanges,qControlChanges;
stock QSpectator(id,bool:enabled){qSpectating[id]=enabled;qSpecChanges++;return 1;}
stock QControllable(id,bool:enabled){qControllable[id]=enabled;qControlChanges++;return 1;}
#define TogglePlayerSpectating QSpectator
#define TogglePlayerControllable QControllable
#define BV_OWNER_KEY_PATH "qa_owner_NONCE.key"
