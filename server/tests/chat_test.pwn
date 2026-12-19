// Actual bv_chat.inc executed in the Pawn VM. Only player/transport natives are
// replaced with deterministic fixtures; this is not a multi-device network test.
#include <open.mp>
#define COLOR_INFO 0xF2CC68FF
new bool:gEntered[MAX_PLAYERS];
new tInterior[6],tWorld[6],Float:tDistance[6],tMessages[6],tErrors,tChecks;
new tLast[145],tTick=2000;
new bool:tConsoleCalled;
stock TestMessage(id,color,const text[]) {
    #pragma unused color
    if(id>=0 && id<6)tMessages[id]++;
    format(tLast,sizeof tLast,"%s",text);return 1;
}
stock TestPlayerMessage(id,sender,const text[]) {
    #pragma unused sender
    return TestMessage(id,0,text);
}
stock TestConnected(id) {return id>=0 && id<6;}
stock TestInterior(id) {return tInterior[id];}
stock TestWorld(id) {return tWorld[id];}
stock TestName(id,name[],size) {
    #pragma unused id
    format(name,size,"Test_Player");return 1;
}
stock BVName_GetDisplay(id,name[],size) {return TestName(id,name,size);}
stock TestPosition(id,&Float:x,&Float:y,&Float:z) {
    #pragma unused id
    x=0.0;y=0.0;z=0.0;return 1;
}
stock bool:TestRange(id,Float:range,Float:x,Float:y,Float:z) {
    #pragma unused x,y,z
    return tDistance[id]<=range;
}
#define SendClientMessage TestMessage
#define SendPlayerMessageToPlayer TestPlayerMessage
#define IsPlayerConnected TestConnected
#define GetPlayerInterior TestInterior
#define GetPlayerVirtualWorld TestWorld
#define GetPlayerName TestName
#define GetPlayerPos TestPosition
#define IsPlayerInRangeOfPoint TestRange
#define GetTickCount() (tTick)
#include <bv_chat>
stock Check(bool:value,const label[]) {
    tChecks++;if(!value){tErrors++;printf("CHAT_TEST_FAIL: %s",label);}
}
stock ClearMessages() {for(new i=0;i<6;i++)tMessages[i]=0;tLast[0]=0;tTick+=2000;}
main() {}
public OnGameModeInit() {
    SetTimer("RunChatTests",250,false);return 1;
}
public OnRconCommand(cmd[]) {tConsoleCalled=true;return BVChat_Console(cmd);}
forward RunChatTests();
public RunChatTests() {
    for(new i=0;i<6;i++){gEntered[i]=true;BVChat_Reset(i);}
    Check(!BVChat_Authorized(BV_CHAT_ADMIN,0,0,0,0),"no default admin");
    Check(!BVChat_Authorized(BV_CHAT_VIP,0,0,0,0),"no default VIP");
    Check(!BVChat_Authorized(BV_CHAT_FAMILY,0,0,0,0),"no family zero");
    Check(!BVChat_Authorized(BV_CHAT_WORK,0,0,0,0),"no job zero");
    tDistance[1]=20.0;tDistance[2]=20.01;tWorld[3]=1;tInterior[4]=1;gEntered[5]=false;
    BVChat_Send(0,BV_CHAT_NEAR,"Привет");
    Check(tMessages[0]==1 && tMessages[1]==1,"near self and 20m");
    Check(tMessages[2]==0 && tMessages[3]==0 && tMessages[4]==0 && tMessages[5]==0,"near distance dimension and entrance");
    Check(!strcmp(tLast,"Test_Player[0]: Привет"),"Russian text and resolved name preserved");
    ClearMessages();BVChat_Command(0,"/b тест");
    Check(tMessages[1]==1 && tMessages[2]==0,"NRP near");
    Check(strfind(tLast,"(( Test_Player[0]: тест ))")==0,"NRP formatted");
    ClearMessages();BVChat_Command(0,"/a secret");
    Check(tMessages[0]==1 && tMessages[1]==0,"unauthorized admin gets error only");
    Check(strfind(tLast,"Нет доступа")==0,"deny message");
    BVChat_SetFamily(0,7);BVChat_SetFamily(1,8);BVChat_SetFamily(2,7);
    ClearMessages();BVChat_Command(0,"/fam family");
    Check(tMessages[0]==1 && tMessages[2]==1 && tMessages[1]==0,"same family only across map");
    BVChat_SetWork(0,3);BVChat_SetWork(3,3);BVChat_SetWork(1,4);
    ClearMessages();BVChat_Command(0,"/work work");
    Check(tMessages[0]==1 && tMessages[3]==1 && tMessages[1]==0,"same work only across worlds");
    BVChat_SetVIP(0,1);BVChat_SetVIP(4,1);
    ClearMessages();BVChat_Command(0,"/vip VIP");
    Check(tMessages[0]==1 && tMessages[4]==1 && tMessages[1]==0,"VIP only");
    BVChat_SetAdminLevel(0,1);BVChat_SetAdminLevel(3,5);
    ClearMessages();BVChat_Command(0,"/a admin");
    Check(tMessages[0]==1 && tMessages[3]==1 && tMessages[4]==0,"admins only");
    ClearMessages();BVChat_Send(0,BV_CHAT_NEAR,"{FF0000}injection");
    Check(!strcmp(tLast,"Test_Player[0]: (FF0000)injection"),"no player colour injection");
    BVChat_Send(0,BV_CHAT_NEAR,"spam");
    Check(tMessages[1]==1 && strfind(tLast,"Подождите")==0,"flood guard");
    ClearMessages();BVChat_Command(0,"/fam");Check(tMessages[1]==0,"empty group command not broadcast");
    ClearMessages();BVChat_Send(0,BV_CHAT_NEAR,"bad\nline");Check(tMessages[1]==0,"control characters rejected");
    Check(!BVChat_Command(0,"/families x"),"exact command boundary");
    Check(!BVChat_Command(0,"/chatrole 1 admin 10"),"no in-game role assignment");
    BVChat_Console("chatrole 1 family 7");Check(gChatFamily[1]==8,"console family override cannot change trusted family ID");
    BVChat_Console("chatrole 1 admin 2");Check(gChatAdmin[1]==2,"hosting console grants session role");
    BVChat_Console("chatrole 1 admin 0");Check(gChatAdmin[1]==0,"hosting console revokes role");
    BVChat_Console("chatrole 1 admin 999999999999999999999");Check(gChatAdmin[1]==0,"numeric overflow rejected");
    SendRconCommand("chatrole 1 admin 3");Check(tConsoleCalled && gChatAdmin[1]==3,"console callback reaches actual role handler");
    BVChat_Reset(0);Check(gChatAdmin[0]==0 && gChatVIP[0]==0 && gChatFamily[0]==0 && gChatWork[0]==0,"roles reset on disconnect");
    printf("CHAT_TEST_RESULT checks=%d failures=%d",tChecks,tErrors);
    return 1;
}
