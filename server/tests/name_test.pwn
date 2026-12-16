#include <open.mp>
#define COLOR_INFO 0xF2CC68FF
new bool:gEntered[MAX_PLAYERS];
new tLogin[6][25]={"Anatoliy_Barvin","Dmitriy_Ivanov","Ivan_Petrov","Mikhail_Sidorov","BV_QA_NAME_FIXTURE","Sergey_Volkov"};
new tChecks,tErrors,tTick=2000,tLast[145],tBody[1800],tDialog,tDelivery[6];
stock TestConnected(id) {return id>=0 && id<6;}
stock TestName(id,name[],size) {format(name,size,"%s",tLogin[id]);return strlen(name);}
stock TestMessage(id,color,const text[]) {
    #pragma unused color
    if(id>=0 && id<6)tDelivery[id]++;format(tLast,sizeof tLast,"%s",text);return 1;
}
stock TestDialog(id,dialog,style,const title[],const body[],const button1[],const button2[]) {
    #pragma unused id,style,title,button1,button2
    tDialog=dialog;format(tBody,sizeof tBody,"%s",body);return 1;
}
stock TestZero(id) {
    #pragma unused id
    return 0;
}
stock TestPosition(id,&Float:x,&Float:y,&Float:z) {
    #pragma unused id
    x=0.0;y=0.0;z=0.0;return 1;
}
stock bool:TestRange(id,Float:range,Float:x,Float:y,Float:z) {
    #pragma unused id,range,x,y,z
    return true;
}
#define GetPlayerName TestName
#define IsPlayerConnected TestConnected
#define SendClientMessage TestMessage
#define ShowPlayerDialog TestDialog
#define GetPlayerScore TestZero
#define GetPlayerPing TestZero
#define GetPlayerInterior TestZero
#define GetPlayerVirtualWorld TestZero
#define GetPlayerPos TestPosition
#define IsPlayerInRangeOfPoint TestRange
#define GetTickCount() (tTick)
#include <bv_names>
#include <bv_chat>
stock Check(bool:value,const label[]) {tChecks++;if(!value){tErrors++;printf("NAME_TEST_FAIL: %s",label);}}
main() {}
public OnGameModeInit() {
    new automatic[25],name[25],path[80];
    Check(BVName_Auto("Anatoliy_Barvin",automatic,sizeof automatic) && !strcmp(automatic,"Анатолий_Барвин"),"requested automatic example");
    Check(BVName_Auto("Dmitriy_Ivanov",automatic,sizeof automatic) && !strcmp(automatic,"Дмитрий_Иванов"),"Dmitriy");
    Check(BVName_Auto("Mikhail_Sidorov",automatic,sizeof automatic) && !strcmp(automatic,"Михаил_Сидоров"),"digraph kh");
    Check(BVName_Auto("Anatoly_Barvin",automatic,sizeof automatic) && !strcmp(automatic,"Анатолий_Барвин"),"alternate spelling");
    Check(BVName_Auto("Yuriy_Shchukin",automatic,sizeof automatic) && !strcmp(automatic,"Юрий_Щукин"),"yu shch");
    Check(!BVName_Auto("xxxxxxxxxxxxxxxxxxxxxxxx",automatic,sizeof automatic),"expansion is not silently truncated");
    Check(BVName_Valid("Анатолий_Барвин"),"Cyrillic validation");
    Check(!BVName_Valid("Анатолий Барвин") && !BVName_Valid("Имя|Тест") && !BVName_Valid("{FF0000}Имя"),"no spaces wire delimiters colours");
    Check(!BVName_Valid("Я") && !BVName_Valid("Яяяяяяяяяяяяяяяяяяяяяяяяя"),"length limits");
    Check(BVName_Equal("АНАТОЛИЙ_ЁЖОВ","анатолий_ёжов"),"CP1251 case folding including yo");
    for(new id=0;id<6;id++){gEntered[id]=true;BVName_Init(id);BVChat_Reset(id);}
    BVName_GetDisplay(0,name,sizeof name);Check(!strcmp(name,"Анатолий_Барвин") && gNameEnabled[0],"Russian enabled by default");
    TestName(0,name,sizeof name);Check(!strcmp(name,"Anatoliy_Barvin"),"SA-MP login unchanged");
    Check(BVName_FindPlayer("анатолий_барвин")==0 && BVName_FindPlayer("ANATOLIY_BARVIN")==0,"commands resolve both names case insensitively");
    Check(BVName_FindPlayer("0")==0 && BVName_FindPlayer("999999999999999")==INVALID_PLAYER_ID,"numeric ID bounds");
    Check(BVName_FindPlayer("Анатолий")==INVALID_PLAYER_ID,"no arbitrary partial match");
    Check(!BVName_Set(1,"анатолий_барвин",true),"duplicate Russian name rejected");
    Check(!BVName_Set(1,"IVAN_PETROV",true),"cannot impersonate another login");
    Check(BVName_Dialog(0,BV_NAME_MENU,1,0,"")!=0,"toggle callback handled");
    BVName_GetDisplay(0,name,sizeof name);Check(!strcmp(name,"Anatoliy_Barvin") && !gNameEnabled[0],"toggle off globally");
    Check(BVName_FindPlayer("Анатолий_Барвин")==INVALID_PLAYER_ID && BVName_FindPlayer("Anatoliy_Barvin")==0,"resolver uses active display");
    BVName_Dialog(0,BV_NAME_EDIT,1,0,"Анатолий_Барвинов");
    Check(!strcmp(gNameRussian[0],"Анатолий_Барвинов") && !gNameEnabled[0],"edit preserves disabled mode");
    BVName_Dialog(0,BV_NAME_MENU,1,0,"");
    BVName_GetDisplay(0,name,sizeof name);Check(!strcmp(name,"Анатолий_Барвинов") && gNameEnabled[0],"edited name enabled");
    BVChat_SetVIP(0,1);BVChat_SetAdminLevel(0,1);BVChat_SetFamily(0,7);BVChat_SetWork(0,3);
    for(new channel=0;channel<6;channel++)
    {
        tTick+=2000;BVChat_Send(0,channel,"Проверка");
        Check(strfind(tLast,"Анатолий_Барвинов[0]: Проверка")>=0,"all six chat channels use canonical display name");
    }
    BVName_Tab(0);Check(tDialog==BV_NAME_TAB && strfind(tBody,"Анатолий_Барвинов")>=0,"TAB uses display names");
    Check(BVName_Command(0,"/id Анатолий_Барвинов")!=0 && strfind(tLast,"ID 0")>=0,"real name command handler");
    BVName_Menu(0);Check(tDialog==BV_NAME_MENU && strfind(tBody,"включён")>=0,"name menu reports mode");
    Check(BVName_Set(4,"Тестовый_Игрок",false),"save preference");
    BVName_Path(4,path,sizeof path);Check(fexist(path)!=0,"actual preference file written");
    gNameReady[4]=false;gNameRussian[4][0]=0;BVName_Init(4);
    Check(!strcmp(gNameRussian[4],"Тестовый_Игрок") && !gNameEnabled[4],"reconnect loads edited name and mode from disk");
    BVName_SyncFor(0);Check(strfind(tLast,"~BVN1~N|0|1|Anatoliy_Barvin|Анатолий_Барвинов")==0,"server authoritative name snapshot");
    BVName_Disconnect(0);Check(!gNameReady[0] && !strcmp(tLast,"~BVN1~D|0"),"disconnect clears ID mapping");
    printf("NAME_TEST_RESULT checks=%d failures=%d",tChecks,tErrors);return 1;
}
