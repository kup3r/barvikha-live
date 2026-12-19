new qSPhase,qSMessages,qSStaffEpoch;
new const qSAdminPassword[]=BV_QA_STAFF_INPUT;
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

new qSLast[3][145],qSColor[3],qSCount[3],bool:qVehicleAlive[16],qVehiclesCreated,qVehicleModel;
stock QCreateVehicle(model,Float:x,Float:y,Float:z,Float:angle,c1,c2,respawn) {
 #pragma unused x,y,z,angle,c1,c2,respawn
 qVehicleModel=model;qVehiclesCreated++;if(qVehiclesCreated>=16)return 65535;qVehicleAlive[qVehiclesCreated]=true;return qVehiclesCreated;
}
stock QDestroyVehicle(vehicle){if(vehicle>0 && vehicle<16)qVehicleAlive[vehicle]=false;return 1;}
stock bool:QIsVehicle(vehicle){return vehicle>0 && vehicle<16 && qVehicleAlive[vehicle];}
stock QPutVehicle(id,vehicle,seat){
 #pragma unused id,vehicle,seat
 return 1;
}
#define CreateVehicle QCreateVehicle
#define DestroyVehicle QDestroyVehicle
#define IsValidVehicle QIsVehicle
#define PutPlayerInVehicle QPutVehicle
new qGameWeaponGrants,qGameWeaponTarget,qGameWeaponID,qGameWeaponAmmo,qMPAmmo[3];
stock bool:QGiveGameWeapon(id,WEAPON:weapon,ammo) {
    qGameWeaponGrants++;qGameWeaponTarget=id;qGameWeaponID=_:weapon;qGameWeaponAmmo=ammo;
    if(id>=0 && id<3 && weapon==WEAPON:22 && ammo>0)qMPAmmo[id]+=ammo;return true;
}
#define GivePlayerWeapon QGiveGameWeapon

new qFuelDriver[3],qFuelEject[3],qFuelVirtualWorld[16],qFuelInterior[16];
new Float:qFuelPos[16][3],Float:qFuelVelocity[16][3];
stock QFuelPlayerVehicle(id) {return qFuelDriver[id];}
stock QFuelVehicleInterior(id) {return qFuelInterior[id];}
stock QFuelVehicleWorld(id) {return qFuelVirtualWorld[id];}
stock bool:QFuelVehiclePos(id,&Float:x,&Float:y,&Float:z) {
    if(!QIsVehicle(id))return false;
    x=qFuelPos[id][0];y=qFuelPos[id][1];z=qFuelPos[id][2];return true;
}
stock bool:QFuelVehicleVelocity(id,&Float:x,&Float:y,&Float:z) {
    if(!QIsVehicle(id))return false;
    x=qFuelVelocity[id][0];y=qFuelVelocity[id][1];z=qFuelVelocity[id][2];return true;
}
stock bool:QFuelRemove(id,bool:force=false) {
    #pragma unused force
    qFuelEject[id]++;qFuelDriver[id]=0;return true;
}
#define GetPlayerVehicleID QFuelPlayerVehicle
#define GetVehicleInterior QFuelVehicleInterior
#define GetVehicleVirtualWorld QFuelVehicleWorld
#define GetVehiclePos QFuelVehiclePos
#define GetVehicleVelocity QFuelVehicleVelocity
#define RemovePlayerFromVehicle QFuelRemove

stock bool:QMPWeaponData(id,WEAPON_SLOT:slot,&WEAPON:item,&ammo){
    if(id<0 || id>=3 || slot!=WEAPON_SLOT:2)return false;
    item=WEAPON:(qMPAmmo[id]>0 ? 22:0);ammo=qMPAmmo[id];return true;
}
stock bool:QMPRemoveWeapon(id,WEAPON:item) {
    if(id<0 || id>=3 || item!=WEAPON:22)return false;
    qMPAmmo[id]=0;return true;
}
#define GetPlayerWeaponData QMPWeaponData
#define RemovePlayerWeapon QMPRemoveWeapon
