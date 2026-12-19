// Barviha Stage 1. All game logic is in this file; external SDK/bcrypt only.
// Source UTF-8; prepare.py compiles a Windows-1251 copy. No password logging.
#include <open.mp>
#include <samp_bcrypt>
#pragma dynamic 65536

// === 01. OWN STAGE CONFIGURATION (not recovered original Barvikha balance) ===
#define BV_CONFIG_VERSION (5)
#if !defined BV_ACCOUNT_DATABASE
    #define BV_ACCOUNT_DATABASE "barviha_accounts.sqlite3"
#endif
#define BV_START_CASH (1000)
#define BV_START_LEVEL (1)
#define BV_START_SKIN (8)
#define BV_START_X (212.27)
#define BV_START_Y (2854.0)
#define BV_START_Z (4.198)
#define BV_START_ANGLE (90.0)
#define BV_AUTOSAVE_SECONDS (30)
#define BV_AUTH_SECONDS (120)
#define BV_BCRYPT_COST (12)
#define BV_PASSWORD_MIN (8)
#define BV_PASSWORD_MAX (32)
#define BV_INVENTORY_SLOTS (48)
#define BV_START_BREAD (0)
#define BV_BREAD_HEAL (10.0)
#if !defined BV_PACK_SECONDS
    #define BV_PACK_SECONDS (30)
#endif
#define BV_PACK_PAY (100)
#define BV_PACK_XP (1)
#define BV_XP_PER_LEVEL (100)
#define BV_MONEY_LIMIT (2000000000)
#define BV_REPORT_COOLDOWN (60)
#define COLOR_INFO 0xF2CC68FF
#define DIALOG_STATS (1301)
#define BV_D_LOGIN (1500)
#define BV_D_REGISTER (1501)
#define BV_D_CONFIRM (1502)
#define BV_D_STAGE_MIN (2000)
#define BV_D_STAGE_MAX (2399)
#define BV_ITEM_BREAD (1)
#define BV_ITEM_MATERIAL (2)
#define BV_ITEM_PARCEL (3)
#define BV_ITEM_COURIER (4)
#define BV_ITEM_TOOLS (5)
#define BV_ITEM_STAFF_CAP (8)
#define BV_ITEM_SIM (6)
#define BV_ITEM_PHONE (7)
#define BV_FUEL_CAPACITY (100)
#define BV4_HELP_ACTION (17)
#define BV4_CITY_ACTION (20)
#define BV_COURIER_SECONDS (20)
#define BV_MAINTENANCE_SECONDS (25)
#define BV_COURIER_PAY (180)
#define BV_MAINTENANCE_PAY (220)

forward bool:BVStaff_Level(playerid,minimum);
forward bool:BVBP_RewardsInit();
forward bool:BVBP_HasSkinOverlay(playerid);
forward bool:BVBP_StowSkinInTx(account);
forward bool:BVDealer_Model(model);
forward bool:BVDealer_MigrateShowrooms();
forward bool:BVDealer_ResolveShowroom(tier,&marker,&revision,name[],size,&Float:x,&Float:y,&Float:z);
forward BVDealer_ShowroomCommand(playerid,const command[]);

forward bool:BV5_Migrate();
forward bool:BVBank_Migrate();
forward bool:BVMod_Migrate();
forward bool:BVMod_Muted(playerid);
forward bool:BVMod_Admit(playerid);
forward bool:BVMod_Apply(playerid);

// === 02. SESSION STATE AND LEGACY SQLITE NATIVES ===
// Deliberately import legacy native names: compatible with SA-MP 0.3.7 too.
// open.mp's modern include aliases db_open -> DB_Open, which older servers lack.
native DB:BVDB_Open(const name[]) = db_open;
native BVDB_Close(DB:db) = db_close;
native DBResult:BVDB_Query(DB:db,const query[]) = db_query;
native BVDB_Free(DBResult:result) = db_free_result;
native BVDB_Rows(DBResult:result) = db_num_rows;
native BVDB_Next(DBResult:result) = db_next_row;
native BVDB_String(DBResult:result,const field[],dest[],size) = db_get_field_assoc;
native BVDB_Int(DBResult:result,const field[]) = db_get_field_assoc_int;
native Float:BVDB_Float(DBResult:result,const field[]) = db_get_field_assoc_float;

enum BV_AUTH_STATE { AUTH_NONE,AUTH_REGISTER,AUTH_CONFIRM,AUTH_HASHING,AUTH_LOGIN,AUTH_VERIFYING,AUTH_OK,AUTH_CLOSING }
enum BV_ACCOUNT_DATA {
    aID,aSession,aCash,aBank,aLevel,aXP,aSkin,Float:aHealth,Float:aArmour,
    Float:aX,Float:aY,Float:aZ,Float:aAngle,aInterior,aWorld,aPlaySeconds
}
new gA[MAX_PLAYERS][BV_ACCOUNT_DATA],BV_AUTH_STATE:gAuth[MAX_PLAYERS],gAuthEpoch[MAX_PLAYERS];
new gAuthHash[MAX_PLAYERS][61],gPendingHex[MAX_PLAYERS][65],gAuthStart[MAX_PLAYERS],gAuthTries[MAX_PLAYERS];
#define BV_MANUAL_SAVE_SECONDS (10)
#define BV_MANUAL_SAVE_SAMPLE_AGE (3)
new gManualSaveLast[MAX_PLAYERS],gManualSavePacketSession[MAX_PLAYERS];
new gAuthLastAttempt[MAX_PLAYERS],gLastSave[MAX_PLAYERS],gLastPulse[MAX_PLAYERS],gLastPacket[MAX_PLAYERS];
new bool:gEntered[MAX_PLAYERS],bool:gSpawned[MAX_PLAYERS],bool:gSpawnAllowed[MAX_PLAYERS];
new gJobsDialog[MAX_PLAYERS],gJobsSerial[MAX_PLAYERS],gJobsAction[MAX_PLAYERS],gJobsRun[MAX_PLAYERS],gJobsStep[MAX_PLAYERS];
#define BV_D_PASS_OLD (1605)
#define BV_D_PASS_NEW (1606)
#define BV_D_PASS_CONFIRM (1607)
new bool:gExpandedProfile[MAX_PLAYERS];
new bool:gTempSkin[MAX_PLAYERS],gTempSkinIssuer[MAX_PLAYERS],gAdminCarLast[MAX_PLAYERS];
new gMenuSerial[MAX_PLAYERS],gMenuDialog[MAX_PLAYERS],gMenuAction[MAX_PLAYERS],gMenuTarget[MAX_PLAYERS];
new gPassEpoch[MAX_PLAYERS],gPassPhase[MAX_PLAYERS],gPassStarted[MAX_PLAYERS],gPassPending[MAX_PLAYERS][65],gPassOldHash[MAX_PLAYERS][61];
new Float:gSiteOriginal[8][3],bool:gSiteDefaultsSaved=false,bool:gWorldPickupsReady=false;
new gDonateDialog[MAX_PLAYERS],gDonateSerial[MAX_PLAYERS],gDonateAction[MAX_PLAYERS],gDonateTarget[MAX_PLAYERS];
enum BV_CASH_TARGET {ctSlot,ctSession,ctEpoch,ctUntil}
new gCashTarget[MAX_PLAYERS][BV_CASH_TARGET];
enum BV_STAFF_EDIT {seField,seValue,seBefore,seTarget,seAccount,seSession,seEpoch,seActor,seStaffSession,seUntil,seReason[101]}
new gStaffEdit[MAX_PLAYERS][BV_STAFF_EDIT];
new gStaffOperation[MAX_PLAYERS],gDonateOrder[MAX_PLAYERS],gVIPRows[MAX_PLAYERS][20];
new bool:gStaffFrozen[MAX_PLAYERS],gFreezeIssuer[MAX_PLAYERS];
new gModTarget[MAX_PLAYERS],gModKind[MAX_PLAYERS],gModDuration[MAX_PLAYERS],gModUntil[MAX_PLAYERS],gModSession[MAX_PLAYERS],gModReason[MAX_PLAYERS][101];
new gBankOrder[MAX_PLAYERS],gLicenseStep[MAX_PLAYERS],gLicenseUntil[MAX_PLAYERS],gLicenseRetry[MAX_PLAYERS];
new gMapTeleportUntil[MAX_PLAYERS],gMapTeleportSession[MAX_PLAYERS],gMapTeleportSite[MAX_PLAYERS];
#define BV_PROMO_REVOKE_ACTION (31)
#define BV_STAFF_EDIT_ACTION (32)
#define BV_STAFF_ACTION_SECONDS (60)
new gPromoRevokeUntil[MAX_PLAYERS],gPromoRevokeSession[MAX_PLAYERS];
new Float:gMapTeleportPosition[MAX_PLAYERS][3];
new gGarageRows[MAX_PLAYERS][6],gOwnedWorld[MAX_PLAYERS],gGarageLast[MAX_PLAYERS];
enum BV_GARAGE_PARK {gpRow,gpAccount,gpSession,gpAuthEpoch,gpOwned,gpWorld,gpCarEpoch}
new gGaragePark[MAX_PLAYERS][BV_GARAGE_PARK];
new gVehicle[MAX_PLAYERS],gStageDialog[MAX_PLAYERS],gStageAction[MAX_PLAYERS],gStageRun[MAX_PLAYERS],gStageSerial[MAX_PLAYERS];
new gReportLast[MAX_PLAYERS],DB:gDatabase=DB:0,bool:gInTransaction=false,gPulseTimer;
new gIP[64][16],gIPStart[64],gIPCount[64];
#define BV_STAFF_REPORT (1)
#define BV_STAFF_INFO (2)
#define BV_STAFF_KICK (4)
#define BV_STAFF_ORG (8)
#define BV_STAFF_TELEPORT (16)
#define BV_STAFF_CHAT (32)
#define BV_STAFF_MANAGE (64)
#define BV_D_OWNER_CODE (1604)
#if !defined BV_OWNER_KEY_PATH
    #define BV_OWNER_KEY_PATH "owner-bootstrap.key"
#endif
new gOwnerCode[49],bool:gOwnerPrompt[MAX_PLAYERS],gOwnerAccount[MAX_PLAYERS],gOwnerEpoch[MAX_PLAYERS];
#define BV_D_STAFF_LOGIN (1600)
#define BV_D_STAFF_NEW (1601)
#define BV_D_STAFF_CONFIRM (1602)
#define BV_D_STAFF_REPLY (1603)
#define BV_D_WORLD (1700)
#define BV_D_ORG (1701)
#define BV_D_GPS (1702)
#define BV_SPAWN_DIALOG_BASE (7400)
#define BV_SPAWN_DIALOG_COUNT (200)
enum BV_SPAWN_INTENT {spDialog,spAccount,spSession,spEpoch,spIssued,spHelp}
new gSpawnPref[MAX_PLAYERS][BV_SPAWN_INTENT],gSpawnPrefSerial[MAX_PLAYERS];
new bool:gNativeUI[MAX_PLAYERS],gInvToken[MAX_PLAYERS],gInvIssued[MAX_PLAYERS],gNativeRequest[MAX_PLAYERS];
new bool:gStaffUnlocked[MAX_PLAYERS],gStaffEpoch[MAX_PLAYERS],gStaffPhase[MAX_PLAYERS],gStaffFailures[MAX_PLAYERS],gStaffLock[MAX_PLAYERS],gStaffSession[MAX_PLAYERS];
new gStaffPending[MAX_PLAYERS][65],gStaffHash[MAX_PLAYERS][61],gStaffDialog[MAX_PLAYERS],gStaffSerial[MAX_PLAYERS],gStaffAction[MAX_PLAYERS],gStaffTarget[MAX_PLAYERS],gStaffRows[MAX_PLAYERS][20],gStaffReply[MAX_PLAYERS];
new gStaffStarted[MAX_PLAYERS],gStaffExpires[MAX_PLAYERS];
new bool:gOrgDuty[MAX_PLAYERS],gWorldSelection[MAX_PLAYERS],gWorldLast[MAX_PLAYERS],gGPSNext[MAX_PLAYERS];
new gGPSJobRun[MAX_PLAYERS],bool:gGPSManual[MAX_PLAYERS];
forward bool:BVStaff_Allowed(playerid,permission);
forward bool:BVAdminWorld_Exterior(playerid);
forward bool:BVAdminWorld_SameWorld(first,second);
forward bool:BVAdminWorld_Position(playerid,&Float:x,&Float:y,&Float:z);
forward bool:BVAdminWorld_CarModel(playerid,model);
forward bool:BVAdminWorld_CarMenu(playerid);
forward bool:BVAdminWorld_Move(playerid,Float:x,Float:y,Float:z);
forward bool:BVJobs_Stop(playerid);
forward BVTaxi_Depart(playerid);
forward BVTaxi_Pulse(rider,now);
forward BVTaxi_Show(playerid);
forward bool:BVShuttle_OnDuty(playerid);
forward BVShuttle_Show(playerid);
forward BVShuttle_Reset(playerid);
forward BVShuttle_Pulse(id,now);

forward bool:BV2_Migrate(version);
forward bool:BVFamily_Migrate();
forward bool:BVMarker_Migrate();
forward bool:BVHousing_Migrate();
forward bool:BVQuest_Migrate();
forward bool:BVQuest_InTxAdvance(account,expected,&advanced);
forward bool:BVBusiness_Migrate();
forward bool:BVBusiness_MigrateFinance();
forward bool:BVPhone_Migrate();
forward bool:BVClothes_Migrate();
forward BVClothes_Shop(playerid,markerID);
forward bool:BVFuel_Migrate();
forward bool:BVUsed_Migrate();
forward bool:BVWar_MigrateHistory();
forward bool:BVFuel_Read(account,owned,&units);
forward bool:BVHousing_ExpireDue(now);
forward BVWar_Pulse(now);
forward bool:BVMarker_LoadPublished();
forward bool:BVMarker_Destination(id,label[],size,&Float:x,&Float:y,&Float:z);
forward BV_OnAccountReady(playerid);
forward bool:BVAuth_SaveName(playerid);

stock bool:BV_SQL(const query[]) {
    if(!gDatabase)return false;
    new DBResult:result=BVDB_Query(gDatabase,query);
    if(!result){print("[Barviha] Database operation failed (query/credentials omitted).");return false;}
    BVDB_Free(result);return true;
}
stock bool:BV_Int(const query[],&value) {
    new DBResult:result=BVDB_Query(gDatabase,query);
    if(!result)return false;
    if(BVDB_Rows(result)<1){BVDB_Free(result);return false;}
    value=BVDB_Int(result,"value");BVDB_Free(result);return true;
}
stock bool:BV_Begin() {
    if(gInTransaction || !BV_SQL("BEGIN IMMEDIATE"))return false;
    gInTransaction=true;return true;
}
stock BV_Rollback() {if(gInTransaction)BV_SQL("ROLLBACK");gInTransaction=false;}
stock bool:BV_Commit() {
    if(!gInTransaction)return false;
    if(!BV_SQL("COMMIT")){BV_Rollback();return false;}
    gInTransaction=false;return true;
}
stock bool:BV_Hex(const text[],dest[],size) {
    new n=strlen(text);if(n*2+1>size)return false;
    static const digits[]="0123456789abcdef";
    for(new i=0;i<n;i++){if(text[i]<0 || text[i]>255)return false;dest[2*i]=digits[text[i]>>4];dest[2*i+1]=digits[text[i]&15];}
    dest[2*n]=0;return true;
}
stock BV_Nibble(c) {
    if(c>='0' && c<='9')return c-'0';
    if(c>='a' && c<='f')return c-'a'+10;return -1;
}
stock bool:BV_Unhex(const text[],dest[],size) {
    new n=strlen(text);if(n%2!=0 || n/2+1>size)return false;
    for(new i=0;i<n;i+=2){new a=BV_Nibble(text[i]),b=BV_Nibble(text[i+1]);if(a<0 || b<0 || (a==0 && b==0))return false;dest[i/2]=(a<<4)|b;}
    dest[n/2]=0;return true;
}
stock BV_LoginKey(playerid,key[],size) {
    new latin[25];GetPlayerName(playerid,latin,sizeof latin);
    for(new i=0;latin[i]!=0;i++)if(latin[i]>='A' && latin[i]<='Z')latin[i]+=32;
    return BV_Hex(latin,key,size);
}
stock bool:BV_Audit(accountid,const kind[],const detail[]="") {
    new hex[513],query[900];if(!BV_Hex(detail,hex,sizeof hex))return false;
    // kind is a fixed server literal; detail is encoded, never a password.
    format(query,sizeof query,"INSERT INTO audit(account_id,kind,detail_hex,at,config_version) VALUES(%d,'%s','%s',%d,%d)",accountid,kind,hex,gettime(),BV_CONFIG_VERSION);
    return BV_SQL(query);
}
stock bool:BV_StoreOpen() {
    gDatabase=BVDB_Open(BV_ACCOUNT_DATABASE);if(!gDatabase)return false;
    if(!BV_SQL("PRAGMA foreign_keys=ON") || !BV_SQL("PRAGMA synchronous=FULL"))return false;
    new DBResult:schemaVersion=BVDB_Query(gDatabase,"PRAGMA user_version");
    if(!schemaVersion)return false;
    new version=BVDB_Int(schemaVersion,"user_version");BVDB_Free(schemaVersion);
    if(version>13){print("[Barviha] Unsupported database schema; refusing to overwrite progress.");return false;}
    if(!BV_Begin())return false;
    static const schema[][]={
        "CREATE TABLE IF NOT EXISTS accounts(id INTEGER PRIMARY KEY AUTOINCREMENT,login_key TEXT NOT NULL UNIQUE,login_hex TEXT NOT NULL,password_hash TEXT NOT NULL,password_scheme TEXT NOT NULL DEFAULT 'bcrypt-cp1251hex-v1',rus_hex TEXT NOT NULL,rus_enabled INTEGER NOT NULL CHECK(rus_enabled IN(0,1)),cash INTEGER NOT NULL DEFAULT 0 CHECK(cash>=0 AND cash<=2000000000),bank INTEGER NOT NULL DEFAULT 0 CHECK(bank>=0 AND bank<=2000000000),level INTEGER NOT NULL DEFAULT 1 CHECK(level>=1),xp INTEGER NOT NULL DEFAULT 0 CHECK(xp>=0),skin INTEGER NOT NULL DEFAULT 8,health REAL NOT NULL DEFAULT 100,armour REAL NOT NULL DEFAULT 0,x REAL NOT NULL DEFAULT 7,y REAL NOT NULL DEFAULT 20,z REAL NOT NULL DEFAULT 8,angle REAL NOT NULL DEFAULT 90,interior INTEGER NOT NULL DEFAULT 0,world INTEGER NOT NULL DEFAULT 0,play_seconds INTEGER NOT NULL DEFAULT 0,created_at INTEGER NOT NULL,last_login INTEGER NOT NULL DEFAULT 0,updated_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS sessions(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),started_at INTEGER NOT NULL,ended_at INTEGER,reason TEXT)",
        "CREATE TABLE IF NOT EXISTS inventory(account_id INTEGER NOT NULL REFERENCES accounts(id),item_id INTEGER NOT NULL,qty INTEGER NOT NULL CHECK(qty>=1 AND qty<=100),PRIMARY KEY(account_id,item_id))",
        "CREATE TABLE IF NOT EXISTS wallet_ledger(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),operation_key TEXT NOT NULL UNIQUE,amount INTEGER NOT NULL,cause TEXT NOT NULL,at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS job_runs(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),status INTEGER NOT NULL CHECK(status BETWEEN 1 AND 4),active_key INTEGER,seconds INTEGER NOT NULL DEFAULT 0,required_seconds INTEGER NOT NULL,pay INTEGER NOT NULL,xp INTEGER NOT NULL,config_version INTEGER NOT NULL,x REAL NOT NULL,y REAL NOT NULL,z REAL NOT NULL,interior INTEGER NOT NULL,world INTEGER NOT NULL,created_at INTEGER NOT NULL,finished_at INTEGER,UNIQUE(account_id,active_key))",
        "CREATE TABLE IF NOT EXISTS reports(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),body_hex TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'open',created_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS audit(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER,kind TEXT NOT NULL,detail_hex TEXT NOT NULL,at INTEGER NOT NULL,config_version INTEGER NOT NULL)",
        "CREATE INDEX IF NOT EXISTS audit_account ON audit(account_id,id)",
        "CREATE INDEX IF NOT EXISTS reports_account ON reports(account_id,id)",
        "UPDATE sessions SET ended_at=strftime('%s','now'),reason='server_restart' WHERE ended_at IS NULL",
        "PRAGMA user_version=1"
    };
    for(new i=0;i<sizeof schema;i++)if(!BV_SQL(schema[i])){BV_Rollback();return false;}
    if(!BV2_Migrate(version)){BV_Rollback();return false;}
    if(!BV_Commit())return false;
    BVCal_Init();BVBP_Init();
    BVAds_Init();BVLand_Init();BVContacts_Init();BVMissed_Init();BVCF_Init();
    BVStaff_LoadOwnerCode();BV5_LoadGPS();
    if(!BVMarker_LoadPublished())print("[Barviha] Public GPS markers unavailable. Built-in GPS retained.");
    return true;
}

// === 03. CHARACTER DISPLAY NAMES (the 0.3 implementation, persisted by account) ===
// UTF-8 source, compiled as Windows-1251. Stable SA-MP login + RP display name.
#define BV_NAME_MENU (1400)
#define BV_NAME_EDIT (1401)
#define BV_NAME_TAB (1402)
new gNameLatin[MAX_PLAYERS][25],gNameRussian[MAX_PLAYERS][25];
new bool:gNameEnabled[MAX_PLAYERS],bool:gNameReady[MAX_PLAYERS],gNameTabNext[MAX_PLAYERS];

stock BVName_Lower(value)
{
    if(value>='A' && value<='Z' || value>=192 && value<=223)return value+32;
    if(value==168)return 184;return value;
}
stock BVName_Upper(value)
{
    if(value>=224 && value<=255)return value-32;
    if(value==184)return 168;return value;
}
stock bool:BVName_Equal(const a[],const b[])
{
    if(strlen(a)!=strlen(b))return false;
    for(new i=0;a[i]!=0;i++)if(BVName_Lower(a[i])!=BVName_Lower(b[i]))return false;
    return true;
}
stock bool:BVName_Symbol(c)
{
    return c=='_' || c=='[' || c==']' || c=='(' || c==')' || c=='$' || c=='@' || c=='.' || c=='=';
}
stock bool:BVName_Valid(const name[])
{
    new n=strlen(name);if(n<3 || n>24)return false;
    for(new i=0;i<n;i++)
    {
        new c=name[i];
        if(c>='A' && c<='Z' || c>='a' && c<='z' || c>='0' && c<='9' || c>=192 && c<=255 || c==168 || c==184)continue;
        if(!BVName_Symbol(c))return false;
    }
    return true;
}
stock BVName_GetDisplay(playerid,dest[],size)
{
    if(!gNameReady[playerid])return GetPlayerName(playerid,dest,size);
    format(dest,size,"%s",gNameEnabled[playerid] ? gNameRussian[playerid]:gNameLatin[playerid]);return strlen(dest);
}
stock bool:BVName_Available(playerid,const candidate[])
{
    new current[25];
    for(new id=0;id<MAX_PLAYERS;id++)
    {
        if(id==playerid || !IsPlayerConnected(id) || !gNameReady[id])continue;
        BVName_GetDisplay(id,current,sizeof current);
        if(BVName_Equal(current,candidate) || BVName_Equal(gNameLatin[id],candidate))return false;
    }
    return true;
}
stock bool:BVName_Auto(const latin[],dest[],size)
{
    static const single[][]={"а","б","к","д","е","ф","г","х","и","ж","к","л","м","н","о","п","к","р","с","т","у","в","в","кс","й","з"};
    static const pairs[][]={"shch","sch","yo","yu","ya","zh","kh","ch","sh","ts","ye"};
    static const mapped[][]={"щ","щ","ё","ю","я","ж","х","ч","ш","ц","е"};
    // Common alternate Latin spellings cannot be recovered from letters alone.
    static const common[][]={"anatoly","anatolii","dmitry","dmitri","alexey","aleksei","sergey","sergei","sergej","andrei","ilya","ilyia"};
    static const known[][]={"Анатолий","Анатолий","Дмитрий","Дмитрий","Алексей","Алексей","Сергей","Сергей","Сергей","Андрей","Илья","Илья"};
    dest[0]=0;new i=0;
    while(latin[i]!=0)
    {
        new end=i;while(latin[end]!=0 && latin[end]!='_')end++;
        new token[25],bool:found=false;strmid(token,latin,i,end,sizeof token);
        for(new k=0;k<sizeof common;k++)if((i==0 || latin[i-1]=='_') && !strcmp(token,common[k],true))
        {
            if(strlen(dest)+strlen(known[k])>=size)return false;
            strcat(dest,known[k],size);i=end;found=true;break;
        }
        if(found)
        {
            if(latin[i]=='_')
            {
                if(strlen(dest)+1>=size)return false;
                strcat(dest,"_",size);i++;
            }
            continue;
        }
        new out[5],take=1;out[0]=0;
        for(new k=0;k<sizeof pairs;k++)if(!strcmp(latin[i],pairs[k],true,strlen(pairs[k])))
        {format(out,sizeof out,"%s",mapped[k]);take=strlen(pairs[k]);break;}
        if(out[0]==0)
        {
            new lower=BVName_Lower(latin[i]);
            if(lower>='a' && lower<='z')format(out,sizeof out,"%s",single[lower-'a']);
            else {out[0]=latin[i];out[1]=0;}
        }
        if(latin[i]>='A' && latin[i]<='Z')out[0]=BVName_Upper(out[0]);
        if(strlen(dest)+strlen(out)>=size)return false;strcat(dest,out,size);i+=take;
    }
    return BVName_Valid(dest);
}
stock BVName_Path(playerid,path[],size)
{
    format(path,size,"bv_names/");new hex[3];
    for(new i=0;gNameLatin[playerid][i]!=0;i++)
    {format(hex,sizeof hex,"%02x",BVName_Lower(gNameLatin[playerid][i]));strcat(path,hex,size);}
    strcat(path,".ini",size);
}
stock bool:BVName_Save(playerid) {return BVAuth_SaveName(playerid);}
stock BVName_TrimLine(line[])
{
    new n=strlen(line);while(n>0 && (line[n-1]=='\n' || line[n-1]=='\r'))line[--n]=0;
}
stock BVName_Init(playerid)
{
    gNameReady[playerid]=false;gNameTabNext[playerid]=0;GetPlayerName(playerid,gNameLatin[playerid],25);
    gNameEnabled[playerid]=BVName_Auto(gNameLatin[playerid],gNameRussian[playerid],25);
    if(!gNameEnabled[playerid])gNameRussian[playerid][0]=0;
    new path[80],line[80],candidate[80],mode[8];BVName_Path(playerid,path,sizeof path);
    if(fexist(path))
    {
        new File:file=fopen(path,io_read);
        if(file)
        {
            fread(file,line,sizeof line);fread(file,mode,sizeof mode);fread(file,candidate,sizeof candidate);fclose(file);
            BVName_TrimLine(line);BVName_TrimLine(mode);BVName_TrimLine(candidate);
            if(!strcmp(line,"BVNAME1") && (!strcmp(mode,"0") || !strcmp(mode,"1")) && BVName_Valid(candidate))
            {format(gNameRussian[playerid],25,"%s",candidate);gNameEnabled[playerid]=mode[0]=='1';}
        }
    }
    if(gNameEnabled[playerid] && !BVName_Available(playerid,gNameRussian[playerid]))gNameEnabled[playerid]=false;
    gNameReady[playerid]=true;
}
stock BVName_SendTo(playerid,target)
{
    new line[100];format(line,sizeof line,"~BVN1~N|%d|%d|%s|%s",playerid,gNameEnabled[playerid] ? 1:0,gNameLatin[playerid],gNameRussian[playerid]);
    SendClientMessage(target,0x000000FF,line);
}
stock BVName_Publish(playerid)
{
    for(new target=0;target<MAX_PLAYERS;target++)if(IsPlayerConnected(target) && gEntered[target])BVName_SendTo(playerid,target);
}
stock BVName_SyncFor(playerid)
{
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && gNameReady[id])BVName_SendTo(id,playerid);
    BVName_Publish(playerid);
}
stock BVName_Disconnect(playerid)
{
    new line[32];format(line,sizeof line,"~BVN1~D|%d",playerid);gNameReady[playerid]=false;
    for(new target=0;target<MAX_PLAYERS;target++)if(target!=playerid && IsPlayerConnected(target) && gEntered[target])SendClientMessage(target,0x000000FF,line);
    gNameLatin[playerid][0]=0;gNameRussian[playerid][0]=0;gNameEnabled[playerid]=false;
}
stock bool:BVName_Set(playerid,const russian[],bool:enabled)
{
    if(!BVName_Valid(russian)){SendClientMessage(playerid,COLOR_INFO,"Имя: 3–24 буквы/цифры, разделитель _. Без пробелов и цветовых кодов.");return false;}
    if(!BVName_Available(playerid,russian)){SendClientMessage(playerid,COLOR_INFO,"Это имя уже используется другим игроком.");return false;}
    new copy[25],previous[25],bool:oldMode=gNameEnabled[playerid];
    format(copy,sizeof copy,"%s",russian);format(previous,sizeof previous,"%s",gNameRussian[playerid]);
    format(gNameRussian[playerid],25,"%s",copy);gNameEnabled[playerid]=enabled;
    if(!BVName_Save(playerid)) {
        format(gNameRussian[playerid],25,"%s",previous);gNameEnabled[playerid]=oldMode;
        SendClientMessage(playerid,COLOR_INFO,"Имя не сохранено. Повторите позже.");return false;
    }
    BVName_Publish(playerid);return true;
}
stock BVName_Menu(playerid)
{
    new body[180];format(body,sizeof body,"Русский ник: %s\nИзменить русский вариант\nВосстановить автотранслит",gNameEnabled[playerid] ? "включён":"выключен");
    ShowPlayerDialog(playerid,BV_NAME_MENU,DIALOG_STYLE_LIST,"Имя персонажа",body,"Выбрать","Закрыть");
}
// The one resolver for future RP commands: exact ID, login or active display
// name. Ambiguous/partial matches never silently choose a player.
stock BVName_FindPlayer(const text[])
{
    if(text[0]==0)return INVALID_PLAYER_ID;
    new bool:numeric=true;
    for(new i=0;text[i]!=0;i++)if(text[i]<'0' || text[i]>'9'){numeric=false;break;}
    if(numeric)
    {
        if(strlen(text)>4)return INVALID_PLAYER_ID;new id=strval(text);
        return id>=0 && id<MAX_PLAYERS && IsPlayerConnected(id) && gEntered[id] ? id:INVALID_PLAYER_ID;
    }
    new found=INVALID_PLAYER_ID,name[25];
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && gEntered[id] && gNameReady[id])
    {
        BVName_GetDisplay(id,name,sizeof name);
        if(BVName_Equal(text,gNameLatin[id]) || BVName_Equal(text,name))
        {if(found!=INVALID_PLAYER_ID)return INVALID_PLAYER_ID;found=id;}
    }
    return found;
}
stock BVName_Tab(playerid,start=0)
{
    new body[1800]="ID\tИмя\tУровень\tПинг\n",row[80],name[25],shown=0,id=start;
    for(;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && gEntered[id])
    {
        if(shown==20)break;BVName_GetDisplay(id,name,sizeof name);
        format(row,sizeof row,"%d\t%s\t%d\t%d\n",id,name,GetPlayerScore(id),GetPlayerPing(id));strcat(body,row,sizeof body);shown++;
    }
    gNameTabNext[playerid]=id<MAX_PLAYERS ? id:0;
    ShowPlayerDialog(playerid,BV_NAME_TAB,DIALOG_STYLE_TABLIST_HEADERS,"Игроки на сервере",body,gNameTabNext[playerid]>0 ? "Далее":"Обновить","Закрыть");
}
stock BVName_Dialog(playerid,dialogid,response,listitem,const inputtext[])
{
    if(dialogid==BV_NAME_TAB){if(response)BVName_Tab(playerid,gNameTabNext[playerid]);return 1;}
    if(dialogid==BV_NAME_EDIT){if(response)BVName_Set(playerid,inputtext,gNameEnabled[playerid]);BVName_Menu(playerid);return 1;}
    if(dialogid!=BV_NAME_MENU)return 0;if(!response)return 1;
    if(listitem==0)
    {
        if(!gNameRussian[playerid][0])SendClientMessage(playerid,COLOR_INFO,"Сначала задайте корректный русский вариант имени.");
        else BVName_Set(playerid,gNameRussian[playerid],!gNameEnabled[playerid]);BVName_Menu(playerid);
    }
    else if(listitem==1)
    {
        new body[180];format(body,sizeof body,"Логин: %s\nРусский вариант: %s\nВведите исправленное имя (3–24 символа):",gNameLatin[playerid],gNameRussian[playerid]);
        ShowPlayerDialog(playerid,BV_NAME_EDIT,DIALOG_STYLE_INPUT,"Изменить имя персонажа",body,"Сохранить","Назад");
    }
    else if(listitem==2)
    {
        new automatic[25];if(BVName_Auto(gNameLatin[playerid],automatic,sizeof automatic))BVName_Set(playerid,automatic,gNameEnabled[playerid]);
        else SendClientMessage(playerid,COLOR_INFO,"Автотранслит не помещается в 24 символа. Задайте имя вручную.");BVName_Menu(playerid);
    }
    return 1;
}
stock BVName_Command(playerid,const cmd[])
{
    if(!strcmp(cmd,"/nick",true) || !strcmp(cmd,"/name",true)){BVName_Menu(playerid);return 1;}
    if(!strcmp(cmd,"/tab",true)){BVName_Tab(playerid);return 1;}
    if(!strcmp(cmd,"/id ",true,4))
    {
        new id=BVName_FindPlayer(cmd[4]),line[100],name[25];
        if(id==INVALID_PLAYER_ID)SendClientMessage(playerid,COLOR_INFO,"Игрок не найден. Укажите точный ник или ID.");
        else
        {
            BVName_GetDisplay(id,name,sizeof name);
            format(line,sizeof line,"%s — ID %d (логин %s)",name,id,gNameLatin[id]);
            SendClientMessage(playerid,COLOR_INFO,line);
        }
        return 1;
    }
    return 0;
}

// === 04. EXISTING CHAT CHANNELS (rights unchanged) ===
// UTF-8 source. prepare.py compiles a Windows-1251 copy for Russian SA-MP.
#define BV_CHAT_NEAR (0)
#define BV_CHAT_NRP (1)
#define BV_CHAT_FAMILY (2)
#define BV_CHAT_VIP (3)
#define BV_CHAT_ADMIN (4)
#define BV_CHAT_WORK (5)
new gChatVIP[MAX_PLAYERS], gChatAdmin[MAX_PLAYERS];
new gChatFamily[MAX_PLAYERS], gChatWork[MAX_PLAYERS], gChatLast[MAX_PLAYERS];

stock BVChat_Reset(playerid)
{
    gChatVIP[playerid]=0; gChatAdmin[playerid]=0;
    gChatFamily[playerid]=0; gChatWork[playerid]=0; gChatLast[playerid]=0;
}
// Call from the future account/permissions module after authenticated login.
stock BVChat_SetVIP(playerid,value) {gChatVIP[playerid]=value>0;}
stock BVChat_SetAdminLevel(playerid,value) {gChatAdmin[playerid]=value>0 ? value:0;}
stock BVChat_SetFamily(playerid,value) {gChatFamily[playerid]=value>0 ? value:0;}
stock BVChat_SetWork(playerid,value) {gChatWork[playerid]=value>0 ? value:0;}

stock bool:BVChat_Authorized(channel,vip,admin,family,work)
{
    switch(channel)
    {
        case BV_CHAT_NEAR, BV_CHAT_NRP:return true;
        case BV_CHAT_FAMILY:return family>0;
        case BV_CHAT_VIP:return vip>0;
        case BV_CHAT_ADMIN:return admin>0;
        case BV_CHAT_WORK:return work>0;
    }
    return false;
}
stock bool:BVChat_Recipient(channel,svip,sadmin,sfamily,swork,rvip,radmin,rfamily,rwork)
{
    if(!BVChat_Authorized(channel,svip,sadmin,sfamily,swork))return false;
    switch(channel)
    {
        case BV_CHAT_NEAR, BV_CHAT_NRP:return true;
        case BV_CHAT_FAMILY:return sfamily==rfamily;
        case BV_CHAT_VIP:return rvip>0;
        case BV_CHAT_ADMIN:return radmin>0;
        case BV_CHAT_WORK:return swork==rwork;
    }
    return false;
}
stock BVChat_Send(playerid,channel,const input[])
{
    if(!gEntered[playerid])return 1;
    if(channel==BV_CHAT_FAMILY && (gAuth[playerid]!=AUTH_OK || gA[playerid][aID]<1))return 1;
    if(BVMod_Muted(playerid))return 1;
    if(channel==BV_CHAT_VIP)BVVIP_Refresh(playerid);
    if(channel==BV_CHAT_ADMIN && !BVStaff_Allowed(playerid,BV_STAFF_CHAT)){SendClientMessage(playerid,COLOR_INFO,"Нужна административная авторизация /alogin.");return 1;}
    if(!BVChat_Authorized(channel,gChatVIP[playerid],gChatAdmin[playerid],gChatFamily[playerid],gChatWork[playerid]))
    {
        SendClientMessage(playerid,0xEBAC60FF,"Нет доступа к этому каналу. Права выдаются сервером.");return 1;
    }
    new text[101],length=strlen(input),start=0;
    while(start<length && input[start]==' ')start++;
    while(length>start && input[length-1]==' ')length--;
    if(length==start)return 1;
    if(length-start>100){SendClientMessage(playerid,0xEBAC60FF,"Максимум 100 символов в сообщении.");return 1;}
    for(new j=start;j<length;j++)
    {
        if(input[j]<32){SendClientMessage(playerid,0xEBAC60FF,"Служебные символы запрещены.");return 1;}
        // A player cannot inject SA-MP colour markup into another player's feed.
        text[j-start]=input[j]=='{' ? '(':input[j]=='}' ? ')':input[j];
    }
    new tick=GetTickCount();
    if(gChatLast[playerid]!=0 && tick-gChatLast[playerid]<1000)
    {SendClientMessage(playerid,0xEBAC60FF,"Подождите секунду перед следующим сообщением.");return 1;}
    gChatLast[playerid]=tick;
    new name[MAX_PLAYER_NAME+1],message[145],color=0xFFFFFFFF;
    BVName_GetDisplay(playerid,name,sizeof name);
    switch(channel)
    {
        case BV_CHAT_NEAR: {format(message,sizeof message,"%s[%d]: %s",name,playerid,text);}
        case BV_CHAT_NRP: {format(message,sizeof message,"(( %s[%d]: %s ))",name,playerid,text);color=0xC5C5C5FF;}
        case BV_CHAT_FAMILY: {format(message,sizeof message,"[Семья] %s[%d]: %s",name,playerid,text);color=0xB8DB88FF;}
        case BV_CHAT_VIP: {format(message,sizeof message,"[VIP] %s[%d]: %s",name,playerid,text);color=0xF2CC68FF;}
        case BV_CHAT_ADMIN: {
            new rank[32];BVStaff_Rank(BVStaff_Role(gA[playerid][aID]),rank,sizeof rank,true);
            new prefix[100];format(prefix,sizeof prefix,"[A] [%s] %s[%d]: ",rank,name,playerid);
            if(strlen(prefix)+strlen(text)>144){SendClientMessage(playerid,COLOR_INFO,"Сообщение слишком длинное для административного чата. Сократите текст.");return 1;}
            format(message,sizeof message,"%s%s",prefix,text);color=BVStaff_Color(BVStaff_Role(gA[playerid][aID]));
        }
        case BV_CHAT_WORK: {format(message,sizeof message,"[Работа] %s[%d]: %s",name,playerid,text);color=0x8ACCE8FF;}
    }
    new Float:x,Float:y,Float:z;GetPlayerPos(playerid,x,y,z);
    for(new target=0;target<MAX_PLAYERS;target++)
    {
        if(!IsPlayerConnected(target) || !gEntered[target])continue;
        if(channel==BV_CHAT_FAMILY && (gAuth[target]!=AUTH_OK || gA[target][aID]<1))continue;
        if(channel==BV_CHAT_VIP)BVVIP_Refresh(target);
        if(channel==BV_CHAT_ADMIN && !BVStaff_Allowed(target,BV_STAFF_CHAT))continue;
        if(!BVChat_Recipient(channel,gChatVIP[playerid],gChatAdmin[playerid],gChatFamily[playerid],gChatWork[playerid],
            gChatVIP[target],gChatAdmin[target],gChatFamily[target],gChatWork[target]))continue;
        if(channel==BV_CHAT_NEAR || channel==BV_CHAT_NRP)
        {
            if(GetPlayerInterior(target)!=GetPlayerInterior(playerid) || GetPlayerVirtualWorld(target)!=GetPlayerVirtualWorld(playerid))continue;
            if(!IsPlayerInRangeOfPoint(target,20.0,x,y,z))continue;
        }
        SendClientMessage(target,color,message);
    }
    return 1;
}
stock BVChat_Command(playerid,const cmdtext[])
{
    new end=0;while(cmdtext[end]!=0 && cmdtext[end]!=' ')end++;
    new command[16];if(end>=sizeof command)return 0;
    strmid(command,cmdtext,0,end,sizeof command);
    new channel=-1;
    if(!strcmp(command,"/b",true))channel=BV_CHAT_NRP;
    else if(!strcmp(command,"/fam",true))channel=BV_CHAT_FAMILY;
    else if(!strcmp(command,"/vip",true))channel=BV_CHAT_VIP;
    else if(!strcmp(command,"/a",true))channel=BV_CHAT_ADMIN;
    else if(!strcmp(command,"/work",true))channel=BV_CHAT_WORK;
    if(channel<0)return 0;
    if(cmdtext[end]==0){SendClientMessage(playerid,COLOR_INFO,"Укажите сообщение после команды канала.");return 1;}
    return BVChat_Send(playerid,channel,cmdtext[end+1]);
}
// Hosting console only. No in-game command grants roles; assignments last until
// disconnect/restart and will be replaced by the future authenticated accounts.
stock BVChat_Console(const cmd[])
{
    if(strcmp(cmd,"chatrole",true,8)!=0 || (cmd[8]!=0 && cmd[8]!=' '))return 0;
    new words[4][24],part=0,pos=0;
    for(new i=0;cmd[i]!=0;i++)
    {
        if(cmd[i]==' '){if(pos>0){words[part][pos]=0;part++;pos=0;if(part>3){print("Usage: chatrole ID vip|admin|work VALUE");return 1;}}}
        else {if(pos>=23)return 1;words[part][pos++]=cmd[i];}
    }
    if(part!=3 || pos==0){print("Usage: chatrole ID vip|admin|work VALUE");return 1;}
    for(new p=1;p<=3;p+=2)
    {
        if(strlen(words[p])>7){print("ID or VALUE is too large.");return 1;}
        for(new k=0;words[p][k]!=0;k++)if(words[p][k]<'0' || words[p][k]>'9'){print("ID and VALUE must be non-negative integers.");return 1;}
    }
    new id=strval(words[1]),value=strval(words[3]);
    if(id<0 || id>=MAX_PLAYERS || !IsPlayerConnected(id) || !gEntered[id]){print("Player is not in game.");return 1;}
    if(value<0 || value>1000000){print("VALUE out of range.");return 1;}
    if(!strcmp(words[2],"vip",true))BVChat_SetVIP(id,value);
    else if(!strcmp(words[2],"admin",true))BVChat_SetAdminLevel(id,value);
    else if(!strcmp(words[2],"family",true)){print("Family chat access follows persisted membership.");return 1;}
    else if(!strcmp(words[2],"work",true))BVChat_SetWork(id,value);
    else {print("Unknown role: vip|admin|work");return 1;}
    printf("[Barvikha chat] session role assigned: player=%d role=%s value=%d",id,words[2],value);
    SendClientMessage(id,COLOR_INFO,"Права чата обновлены сервером.");return 1;
}

// === 05. ACCOUNTS, BCRYPT AND PROGRESS ===
stock BVAuth_Wipe(playerid) {
    for(new i=0;i<65;i++)gPendingHex[playerid][i]=0;
}
stock bool:BVAuth_Logged(playerid) {return gAuth[playerid]==AUTH_OK && gA[playerid][aID]>0;}
stock bool:BVAuth_ValidHash(const hash[]) {
    if(strlen(hash)!=60 || strfind(hash,"$2b$12$")!=0)return false;
    for(new i=7;i<60;i++) {
        new c=hash[i];
        if(!(c>='a' && c<='z' || c>='A' && c<='Z' || c>='0' && c<='9' || c=='.' || c=='/'))return false;
    }
    return true;
}
stock bool:BVAuth_Password(const input[],hex[],size) {
    new n=strlen(input);if(n<BV_PASSWORD_MIN || n>BV_PASSWORD_MAX)return false;
    for(new i=0;i<n;i++)if(input[i]<32 || input[i]>255 || input[i]==127 || input[i]==152)return false;
    // Lossless ASCII avoids Rust's UTF-8 replacement of raw CP1251 passwords.
    // At most 64 input bytes to bcrypt, below its 72-byte limit.
    return BV_Hex(input,hex,size);
}
stock bool:BVAuth_Rate(playerid) {
    new now=gettime();if(gAuthLastAttempt[playerid]!=0 && now-gAuthLastAttempt[playerid]<1)return false;
    new ip[16];GetPlayerIp(playerid,ip,sizeof ip);new slot=-1,oldest=0;
    for(new i=0;i<64;i++) {
        if(!strcmp(ip,gIP[i])){slot=i;break;}
        if(gIPStart[i]<gIPStart[oldest])oldest=i;
    }
    if(slot<0){slot=oldest;format(gIP[slot],16,"%s",ip);gIPStart[slot]=0;gIPCount[slot]=0;}
    if(now-gIPStart[slot]>=60){gIPStart[slot]=now;gIPCount[slot]=0;}
    if(gIPCount[slot]>=20)return false;
    gIPCount[slot]++;gAuthLastAttempt[playerid]=now;return true;
}
forward BVAuth_Kick(playerid,epoch);
public BVAuth_Kick(playerid,epoch) {
    if(IsPlayerConnected(playerid) && gAuthEpoch[playerid]==epoch && gAuth[playerid]==AUTH_CLOSING)Kick(playerid);
    return 1;
}
stock BVAuth_Close(playerid,const message[]) {
    BVAuth_Wipe(playerid);gAuthEpoch[playerid]++;gAuth[playerid]=AUTH_CLOSING;
    SendClientMessage(playerid,COLOR_INFO,message);
    SetTimerEx("BVAuth_Kick",500,false,"dd",playerid,gAuthEpoch[playerid]);
}
stock BVAuth_Form(playerid,const error[]="") {
    new body[400],login[25];GetPlayerName(playerid,login,sizeof login);
    if(gAuth[playerid]==AUTH_LOGIN) {
        format(body,sizeof body,"%s\nАккаунт: %s\nВведите пароль для входа.",error,login);
        ShowPlayerDialog(playerid,BV_D_LOGIN,DIALOG_STYLE_PASSWORD,"Вход в аккаунт",body,"Войти","Выход");
    } else if(gAuth[playerid]==AUTH_REGISTER) {
        format(body,sizeof body,"%s\nНовый аккаунт: %s\nПридумайте пароль: %d–%d символа.\nДопускаются русские и латинские буквы, цифры и знаки.",error,login,BV_PASSWORD_MIN,BV_PASSWORD_MAX);
        ShowPlayerDialog(playerid,BV_D_REGISTER,DIALOG_STYLE_PASSWORD,"Регистрация",body,"Продолжить","Выход");
    } else if(gAuth[playerid]==AUTH_CONFIRM) {
        ShowPlayerDialog(playerid,BV_D_CONFIRM,DIALOG_STYLE_PASSWORD,"Подтверждение пароля","Повторите пароль. Аккаунт будет создан после совпадения паролей.","Создать","Отмена");
    }
}
stock BVAuth_Begin(playerid) {
    BV4_Cleanup(playerid);BV5_Reset(playerid);BVFamily_Reset(playerid);BVMarker_Reset(playerid);BVHousing_Reset(playerid);BVQuest_Reset(playerid);BVBusiness_Reset(playerid);BVPhone_Reset(playerid);BVClothes_Reset(playerid);
    BVBP_ResetLooks(playerid);BVStaff_Close(playerid);gNativeUI[playerid]=false;gOrgDuty[playerid]=false;gStaffFailures[playerid]=0;gStaffLock[playerid]=0;gWorldSelection[playerid]=0;gGPSNext[playerid]=0;gGPSJobRun[playerid]=0;gGPSManual[playerid]=false;
    gAuthEpoch[playerid]++;BVAuth_Wipe(playerid);gAuthHash[playerid][0]=0;
    for(new i=0;i<_:BV_ACCOUNT_DATA;i++)gA[playerid][BV_ACCOUNT_DATA:i]=0;
    gAuth[playerid]=AUTH_NONE;gEntered[playerid]=false;gSpawned[playerid]=false;gSpawnAllowed[playerid]=false;gOwnerPrompt[playerid]=false;gJobsDialog[playerid]=0;
    gAuthStart[playerid]=gettime();gAuthTries[playerid]=0;gAuthLastAttempt[playerid]=0;
    gStageDialog[playerid]=0;gReportLast[playerid]=0;gNameReady[playerid]=false;
    gManualSaveLast[playerid]=0;gManualSavePacketSession[playerid]=0;
    GetPlayerName(playerid,gNameLatin[playerid],25);
    if(!gDatabase){BVAuth_Close(playerid,"Сохранения временно недоступны. Вход остановлен.");return;}
    new key[49],query[200];BV_LoginKey(playerid,key,sizeof key);
    format(query,sizeof query,"SELECT id,password_hash,password_scheme FROM accounts WHERE login_key='%s'",key);
    new DBResult:result=BVDB_Query(gDatabase,query);
    if(!result){BVAuth_Close(playerid,"Не удалось открыть аккаунт. Повторите позже.");return;}
    if(BVDB_Rows(result)==0)gAuth[playerid]=AUTH_REGISTER;
    else {
        gA[playerid][aID]=BVDB_Int(result,"id");BVDB_String(result,"password_hash",gAuthHash[playerid],61);
        new scheme[32];BVDB_String(result,"password_scheme",scheme,sizeof scheme);
        if(!BVAuth_ValidHash(gAuthHash[playerid]) || strcmp(scheme,"bcrypt-cp1251hex-v1")) {
            BVDB_Free(result);BVAuth_Close(playerid,"Не удалось проверить данные аккаунта. Прогресс не изменён.");return;
        }
        gAuth[playerid]=AUTH_LOGIN;
    }
    BVDB_Free(result);BVAuth_Form(playerid);
}
stock bool:BVWallet_InTxCredit(accountid,amount,const key[],const cause[]) {
    if(!gInTransaction || amount<=0 || amount>BV_MONEY_LIMIT)return false;
    // Keys and causes are fixed server identifiers, not client strings.
    for(new i=0;key[i]!=0;i++)if(!(key[i]>='0' && key[i]<='9' || key[i]>='a' && key[i]<='z' || key[i]==':' || key[i]=='_'))return false;
    if(strcmp(cause,"starter") && strcmp(cause,"packing_pay") && strcmp(cause,"route_pay") && strcmp(cause,"promo_pay") && strcmp(cause,"vip_bonus") && strcmp(cause,"starter_quest") && strcmp(cause,"business_withdraw") && strcmp(cause,"battle_pass"))return false;
    new query[400],changes;
    format(query,sizeof query,"INSERT INTO wallet_ledger(account_id,operation_key,amount,cause,at) VALUES(%d,'%s',%d,'%s',%d)",accountid,key,amount,cause,gettime());
    if(!BV_SQL(query))return false;
    format(query,sizeof query,"UPDATE accounts SET cash=cash+%d WHERE id=%d AND cash<=%d",amount,accountid,BV_MONEY_LIMIT-amount);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1)return false;
    return true;
}
stock bool:BVAuth_Load(playerid) {
    new query[160],rushex[49];format(query,sizeof query,"SELECT * FROM accounts WHERE id=%d",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    if(BVDB_Rows(r)!=1){BVDB_Free(r);return false;}
    gA[playerid][aCash]=BVDB_Int(r,"cash");gA[playerid][aBank]=BVDB_Int(r,"bank");
    gA[playerid][aLevel]=BVDB_Int(r,"level");gA[playerid][aXP]=BVDB_Int(r,"xp");gA[playerid][aSkin]=BVDB_Int(r,"skin");
    gA[playerid][aHealth]=BVDB_Float(r,"health");gA[playerid][aArmour]=BVDB_Float(r,"armour");
    gA[playerid][aX]=BVDB_Float(r,"x");gA[playerid][aY]=BVDB_Float(r,"y");gA[playerid][aZ]=BVDB_Float(r,"z");gA[playerid][aAngle]=BVDB_Float(r,"angle");
    gA[playerid][aInterior]=BVDB_Int(r,"interior");gA[playerid][aWorld]=BVDB_Int(r,"world");gA[playerid][aPlaySeconds]=BVDB_Int(r,"play_seconds");
    BVDB_String(r,"rus_hex",rushex,sizeof rushex);gNameEnabled[playerid]=BVDB_Int(r,"rus_enabled")!=0;
    BVDB_Free(r);
    if(!BV_Unhex(rushex,gNameRussian[playerid],25))return false;
    if(gNameRussian[playerid][0] && !BVName_Valid(gNameRussian[playerid]))return false;
    if(gNameEnabled[playerid] && (!gNameRussian[playerid][0] || !BVName_Available(playerid,gNameRussian[playerid])))gNameEnabled[playerid]=false;
    if(gA[playerid][aCash]<0 || gA[playerid][aCash]>BV_MONEY_LIMIT || gA[playerid][aBank]<0 || gA[playerid][aBank]>BV_MONEY_LIMIT || gA[playerid][aLevel]<1 || gA[playerid][aLevel]>1000 || gA[playerid][aXP]<0)return false;
    if(gA[playerid][aSkin]<0 || gA[playerid][aSkin]>311 || gA[playerid][aInterior]<0 || gA[playerid][aInterior]>255 || gA[playerid][aWorld]<0)return false;
    if(!(floatabs(gA[playerid][aX])<1000000.0) || !(floatabs(gA[playerid][aY])<1000000.0) || !(floatabs(gA[playerid][aZ])<1000000.0))return false;
    if(!(gA[playerid][aHealth]>=0.0 && gA[playerid][aHealth]<=100.0) || !(gA[playerid][aArmour]>=0.0 && gA[playerid][aArmour]<=100.0))return false;
    if(gA[playerid][aHealth]<=0.0) {
        gA[playerid][aHealth]=100.0;gA[playerid][aArmour]=0.0;
        gA[playerid][aX]=BV_START_X;gA[playerid][aY]=BV_START_Y;gA[playerid][aZ]=BV_START_Z;gA[playerid][aAngle]=BV_START_ANGLE;
        gA[playerid][aInterior]=0;gA[playerid][aWorld]=0;
    }
    return true;
}
stock BVAuth_Success(playerid) {
    if(!BVMod_Admit(playerid))return;
    for(new id=0;id<MAX_PLAYERS;id++)if(id!=playerid && IsPlayerConnected(id) && BVAuth_Logged(id) && gA[id][aID]==gA[playerid][aID]) {
        BVAuth_Close(playerid,"Этот аккаунт уже находится в игре.");return;
    }
    if(!BVAuth_Load(playerid)){BVAuth_Close(playerid,"Данные прогресса не загружены. Они не будут перезаписаны.");return;}
    if(!BV_Begin()){BVAuth_Close(playerid,"Не удалось открыть сеанс. Повторите позже.");return;}
    new query[300],session;
    format(query,sizeof query,"INSERT INTO sessions(account_id,started_at) VALUES(%d,%d)",gA[playerid][aID],gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",session)){BV_Rollback();BVAuth_Close(playerid,"Ошибка сохранения сеанса.");return;}
    format(query,sizeof query,"UPDATE accounts SET last_login=%d WHERE id=%d",gettime(),gA[playerid][aID]);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"login") || !BV_Commit()){BV_Rollback();BVAuth_Close(playerid,"Ошибка сохранения сеанса.");return;}
    gA[playerid][aSession]=session;gAuth[playerid]=AUTH_OK;gNameReady[playerid]=true;
    gLastSave[playerid]=gettime();gLastPulse[playerid]=gettime();gLastPacket[playerid]=gettime();
    gAuthHash[playerid][0]=0;BVAuth_Wipe(playerid);
    BVFamily_RestoreChat(playerid);
    BV_OnAccountReady(playerid);
}
forward BVAuth_Hashed(playerid,epoch);
public BVAuth_Hashed(playerid,epoch) {
    if(!IsPlayerConnected(playerid) || gAuthEpoch[playerid]!=epoch || gAuth[playerid]!=AUTH_HASHING)return 1;
    new hash[61];bcrypt_get_hash(hash);if(!BVAuth_ValidHash(hash)){BVAuth_Close(playerid,"Не удалось создать защищённый пароль.");return 1;}
    BVName_Init(playerid);new key[49],latinhex[49],rushex[49],query[1600],id;
    BV_LoginKey(playerid,key,sizeof key);BV_Hex(gNameLatin[playerid],latinhex,sizeof latinhex);BV_Hex(gNameRussian[playerid],rushex,sizeof rushex);
    if(!BV_Begin()){BVAuth_Close(playerid,"Не удалось сохранить регистрацию.");return 1;}
    format(query,sizeof query,"INSERT INTO accounts(login_key,login_hex,password_hash,rus_hex,rus_enabled,level,skin,x,y,z,angle,created_at,updated_at) VALUES('%s','%s','%s','%s',%d,%d,%d,%.3f,%.3f,%.3f,%.3f,%d,%d)",key,latinhex,hash,rushex,gNameEnabled[playerid] ? 1:0,BV_START_LEVEL,BV_START_SKIN,BV_START_X,BV_START_Y,BV_START_Z,BV_START_ANGLE,gettime(),gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",id)){BV_Rollback();gNameReady[playerid]=false;BVAuth_Close(playerid,"Аккаунт не создан: имя уже зарегистрировано или запись недоступна.");return 1;}
    new operation[40];format(operation,sizeof operation,"reg:%d",id);
    #if BV_START_BREAD > 0
        format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,%d)",id,BV_ITEM_BREAD,BV_START_BREAD);
        if(!BV_SQL(query)){BV_Rollback();gNameReady[playerid]=false;BVAuth_Close(playerid,"Не удалось сохранить регистрацию.");return 1;}
    #endif
    if(!BVWallet_InTxCredit(id,BV_START_CASH,operation,"starter") || !BV_Audit(id,"register") || !BV_Commit()) {
        BV_Rollback();gNameReady[playerid]=false;BVAuth_Close(playerid,"Не удалось завершить регистрацию. Повторите позже.");return 1;
    }
    gA[playerid][aID]=id;BVAuth_Success(playerid);return 1;
}
forward BVAuth_Verified(playerid,bool:success,epoch);
public BVAuth_Verified(playerid,bool:success,epoch) {
    if(!IsPlayerConnected(playerid) || gAuthEpoch[playerid]!=epoch || gAuth[playerid]!=AUTH_VERIFYING)return 1;
    if(success)BVAuth_Success(playerid);
    else {
        gAuthTries[playerid]++;BV_Audit(gA[playerid][aID],"login_failed");
        if(gAuthTries[playerid]>=3)BVAuth_Close(playerid,"Три неверных пароля. Подключитесь позже.");
        else {gAuth[playerid]=AUTH_LOGIN;BVAuth_Form(playerid,"Неверный пароль.");}
    }
    return 1;
}
stock BVAuth_Dialog(playerid,dialogid,response,const input[]) {
    if(dialogid<BV_D_LOGIN || dialogid>BV_D_CONFIRM)return 0;
    if(gAuth[playerid]==AUTH_OK || gAuth[playerid]==AUTH_CLOSING)return 1;
    if(!response){BVAuth_Close(playerid,"Вход отменён.");return 1;}
    new encoded[65];
    if(dialogid==BV_D_REGISTER && gAuth[playerid]==AUTH_REGISTER) {
        if(!BVAuth_Password(input,encoded,sizeof encoded)){BVAuth_Form(playerid,"Пароль должен содержать 8–32 символа без служебных знаков.");return 1;}
        format(gPendingHex[playerid],65,"%s",encoded);gAuth[playerid]=AUTH_CONFIRM;BVAuth_Form(playerid);
    } else if(dialogid==BV_D_CONFIRM && gAuth[playerid]==AUTH_CONFIRM) {
        if(!BVAuth_Password(input,encoded,sizeof encoded) || strcmp(encoded,gPendingHex[playerid])) {
            BVAuth_Wipe(playerid);gAuth[playerid]=AUTH_REGISTER;BVAuth_Form(playerid,"Пароли не совпали.");return 1;
        }
        BVAuth_Wipe(playerid);
        if(!BVAuth_Rate(playerid)){gAuth[playerid]=AUTH_REGISTER;BVAuth_Form(playerid,"Слишком частые попытки. Подождите.");return 1;}
        gAuth[playerid]=AUTH_HASHING;
        if(!bcrypt_hash(playerid,"BVAuth_Hashed",encoded,BV_BCRYPT_COST,"d",gAuthEpoch[playerid]))BVAuth_Close(playerid,"Обработка регистрации недоступна.");
    } else if(dialogid==BV_D_LOGIN && gAuth[playerid]==AUTH_LOGIN) {
        if(!BVAuth_Password(input,encoded,sizeof encoded)){BVAuth_Form(playerid,"Неверная длина или кодировка пароля.");return 1;}
        if(!BVAuth_Rate(playerid)){BVAuth_Form(playerid,"Слишком частые попытки. Подождите.");return 1;}
        gAuth[playerid]=AUTH_VERIFYING;
        if(!bcrypt_verify(playerid,"BVAuth_Verified",encoded,gAuthHash[playerid],"d",gAuthEpoch[playerid]))BVAuth_Close(playerid,"Проверка пароля недоступна.");
    }
    for(new i=0;i<65;i++)encoded[i]=0;return 1;
}
public bool:BVAuth_SaveName(playerid) {
    if(!BVAuth_Logged(playerid) || !BV_Begin())return false;
    new hex[49],query[240];BV_Hex(gNameRussian[playerid],hex,sizeof hex);
    format(query,sizeof query,"UPDATE accounts SET rus_hex='%s',rus_enabled=%d,updated_at=%d WHERE id=%d",hex,gNameEnabled[playerid] ? 1:0,gettime(),gA[playerid][aID]);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"display_name_changed") || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BVAuth_Capture(playerid,bool:strict=false) {
    if(!BVAuth_Logged(playerid) || !gSpawned[playerid])return false;
    new PLAYER_STATE:playerState=GetPlayerState(playerid);
    if(playerState!=PLAYER_STATE_ONFOOT && playerState!=PLAYER_STATE_DRIVER && playerState!=PLAYER_STATE_PASSENGER)return false;
    new Float:x,Float:y,Float:z,Float:angle,Float:health,Float:armour;
    new bool:hasPos=GetPlayerPos(playerid,x,y,z),bool:hasAngle=GetPlayerFacingAngle(playerid,angle),
        bool:hasHealth=GetPlayerHealth(playerid,health),bool:hasArmour=GetPlayerArmour(playerid,armour);
    new bool:positionValid=floatabs(x)<1000000.0 && floatabs(y)<1000000.0 && floatabs(z)<1000000.0;
    new interior=GetPlayerInterior(playerid),world=GetPlayerVirtualWorld(playerid),skin=GetPlayerSkin(playerid);
    if(strict && (!hasPos || !hasAngle || !hasHealth || !hasArmour || !positionValid ||
        !(angle>=-360.0 && angle<=360.0) || !(health>0.0 && health<=100.0) || !(armour>=0.0 && armour<=100.0) ||
        interior<0 || interior>255 || world<0 || (!gTempSkin[playerid] && (skin<0 || skin>311))))return false;
    if(positionValid) {
        gA[playerid][aX]=x;gA[playerid][aY]=y;gA[playerid][aZ]=z;gA[playerid][aAngle]=angle;
        gA[playerid][aInterior]=interior;gA[playerid][aWorld]=world;
    }
    if(health>=0.0 && health<=100.0)gA[playerid][aHealth]=health;
    if(armour>=0.0 && armour<=100.0)gA[playerid][aArmour]=armour;
    if(!gTempSkin[playerid] && !BVBP_HasSkinOverlay(playerid) && skin>=0 && skin<=311)gA[playerid][aSkin]=skin;
    // Only background capture reconciles the native wallet. /save changes no money or HUD balance.
    if(!strict && GetPlayerMoney(playerid)!=gA[playerid][aCash]){ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);}
    return true;
}
stock bool:BVAuth_Save(playerid,session=0) {
    if(!BVAuth_Logged(playerid) || (session && (session!=gA[playerid][aSession] || !gInTransaction)))return false;
    new query[900],guard[140],changed;
    new Float:health=gA[playerid][aHealth],Float:armour=gA[playerid][aArmour];BVMP_Vitals(playerid,health,armour);
    format(query,sizeof query,"UPDATE accounts SET skin=%d,health=%.3f,armour=%.3f,x=%.3f,y=%.3f,z=%.3f,angle=%.3f,interior=%d,world=%d,play_seconds=%d,updated_at=%d WHERE id=%d",gA[playerid][aSkin],health,armour,gA[playerid][aX],gA[playerid][aY],gA[playerid][aZ],gA[playerid][aAngle],gA[playerid][aInterior],gA[playerid][aWorld],gA[playerid][aPlaySeconds],gettime(),gA[playerid][aID]);
    if(session){
        format(guard,sizeof guard," AND EXISTS(SELECT 1 FROM sessions WHERE id=%d AND account_id=accounts.id AND ended_at IS NULL)",session);
        strcat(query,guard,sizeof query);
    }
    if(!BV_SQL(query) || (session && (!BV_Int("SELECT changes() AS value",changed) || changed!=1)))return false;
    gLastSave[playerid]=gettime();return true;
}
stock BVAuth_RecordPacket(playerid) {
    if(!BVAuth_Logged(playerid) || !gEntered[playerid])return 0;
    gLastPacket[playerid]=gettime();
    if(gSpawned[playerid])gManualSavePacketSession[playerid]=gA[playerid][aSession];
    return 1;
}
stock BVAuth_ManualSave(playerid) {
    new now=gettime(),session=gA[playerid][aSession],age=now-gLastPacket[playerid];
    if(!IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || !gEntered[playerid] || !gSpawned[playerid] ||
        gStaffFrozen[playerid] || gA[playerid][aHealth]<=0.0 || session<1){
        SendClientMessage(playerid,COLOR_INFO,"Сохранение доступно живому персонажу после входа в игру и без заморозки.");return;
    }
    if(gManualSavePacketSession[playerid]!=session || age<0 || age>BV_MANUAL_SAVE_SAMPLE_AGE){
        SendClientMessage(playerid,COLOR_INFO,"Нет свежих данных персонажа. Подождите немного и повторите /save.");return;
    }
    if(gManualSaveLast[playerid] && now-gManualSaveLast[playerid]<BV_MANUAL_SAVE_SECONDS){
        SendClientMessage(playerid,COLOR_INFO,"Ручное сохранение доступно раз в 10 секунд.");return;
    }
    new prior[BV_ACCOUNT_DATA],lastAutoSave=gLastSave[playerid],bool:saved;
    for(new i=0;i<_:BV_ACCOUNT_DATA;i++)prior[BV_ACCOUNT_DATA:i]=gA[playerid][BV_ACCOUNT_DATA:i];
    if(!BVAuth_Capture(playerid,true)){
        SendClientMessage(playerid,COLOR_INFO,"Текущее состояние персонажа нельзя сохранить. Повторите /save после синхронизации.");return;
    }
    gManualSaveLast[playerid]=now;
    if(BV_Begin()){
        saved=BVAuth_Save(playerid,session) && BV_Commit();
        if(!saved)BV_Rollback();
    }
    if(!saved){
        for(new i=0;i<_:BV_ACCOUNT_DATA;i++)gA[playerid][BV_ACCOUNT_DATA:i]=prior[BV_ACCOUNT_DATA:i];
        gLastSave[playerid]=lastAutoSave;
        SendClientMessage(playerid,COLOR_INFO,"Не удалось сохранить персонажа. Предыдущее сохранение не изменено.");return;
    }
    SendClientMessage(playerid,COLOR_INFO,"Состояние персонажа сохранено.");
}
stock BVAuth_Disconnect(playerid) {
    BVMP_Depart(playerid,2);
    BV4_Cleanup(playerid);BV5_Reset(playerid);BVFamily_Reset(playerid);BVMarker_Reset(playerid);BVHousing_Reset(playerid);BVQuest_Reset(playerid);BVBusiness_Reset(playerid);BVPhone_Reset(playerid);BVClothes_Reset(playerid);
    BVStaff_Close(playerid);gOrgDuty[playerid]=false;gNativeUI[playerid]=false;
    // Use the last live snapshot; disconnected-player getters may return zero.
    if(BVAuth_Logged(playerid))BVAuth_Save(playerid);
    if(gA[playerid][aSession]>0) {
        new query[200];format(query,sizeof query,"UPDATE sessions SET ended_at=%d,reason='disconnect' WHERE id=%d AND ended_at IS NULL",gettime(),gA[playerid][aSession]);BV_SQL(query);
        BV_Audit(gA[playerid][aID],"logout");
    }
    gAuthEpoch[playerid]++;BVAuth_Wipe(playerid);gAuthHash[playerid][0]=0;
    gAuth[playerid]=AUTH_NONE;gEntered[playerid]=false;gSpawned[playerid]=false;gSpawnAllowed[playerid]=false;gOwnerPrompt[playerid]=false;gJobsDialog[playerid]=0;gStageDialog[playerid]=0;
}
stock BVAuth_Apply(playerid) {
    gStaffFrozen[playerid]=false;gFreezeIssuer[playerid]=0;BVVIP_Refresh(playerid);
    gTempSkin[playerid]=false;gTempSkinIssuer[playerid]=0;
    SetPlayerInterior(playerid,gA[playerid][aInterior]);SetPlayerVirtualWorld(playerid,gA[playerid][aWorld]);
    SetPlayerPos(playerid,gA[playerid][aX],gA[playerid][aY],gA[playerid][aZ]);SetPlayerFacingAngle(playerid,gA[playerid][aAngle]);
    SetPlayerHealth(playerid,gA[playerid][aHealth]);SetPlayerArmour(playerid,gA[playerid][aArmour]);SetPlayerSkin(playerid,gA[playerid][aSkin]);
    SetPlayerScore(playerid,gA[playerid][aLevel]);ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);SetCameraBehindPlayer(playerid);
}

// === 06. STAGE-ONE WALLET, INVENTORY, OWN PACKING ORDER AND PLAYER REPORT ===
new gStageItems[MAX_PLAYERS][BV_INVENTORY_SLOTS],gStageItem[MAX_PLAYERS];
#define BV_REPORT_HISTORY_LIMIT (10)
#define BV_STAGE_REPORT_LIST (5)
#define BV_STAGE_REPORT_DETAIL (6)
#define BV_STAGE_REPORT_COMPOSE (7)
#define BV_JOB_CANCEL_MIN (16000)
#define BV_JOB_CANCEL_MAX (32767)
#define BV_JOB_CANCEL_PACK (1)
#define BV_JOB_CANCEL_ROUTE (2)
#define BV_JOB_CANCEL_SECONDS (45)
enum BV_JOB_CANCEL {
    jcDialog,jcAccount,jcSession,jcEpoch,jcRun,jcPhase,jcIssued,jcKind
};
new gJobCancel[MAX_PLAYERS][BV_JOB_CANCEL],gJobCancelSerial[MAX_PLAYERS];

stock BVJobCancel_Reset(playerid) {gJobCancel[playerid][jcDialog]=0;}
stock BVJobCancel_Bind(playerid,kind,run,phase) {
    BVJobCancel_Reset(playerid);
    if(!BVAuth_Logged(playerid) || !gEntered[playerid] || !gSpawned[playerid] ||
       gA[playerid][aID]<=0 || gA[playerid][aSession]<=0 || run<=0)return 0;
    // Do not wrap confirmation IDs into new orders, even on a reused player slot.
    new dialogid=BV_JOB_CANCEL_MIN+gJobCancelSerial[playerid];
    if(dialogid>BV_JOB_CANCEL_MAX){
        SendClientMessage(playerid,COLOR_INFO,"Подтверждение отмены временно недоступно.");return 0;
    }
    gJobCancelSerial[playerid]++;
    gJobCancel[playerid][jcDialog]=dialogid;gJobCancel[playerid][jcAccount]=gA[playerid][aID];
    gJobCancel[playerid][jcSession]=gA[playerid][aSession];gJobCancel[playerid][jcEpoch]=gAuthEpoch[playerid];
    gJobCancel[playerid][jcRun]=run;gJobCancel[playerid][jcPhase]=phase;gJobCancel[playerid][jcIssued]=gettime();
    gJobCancel[playerid][jcKind]=kind;
    return dialogid;
}
new gReportHistoryRows[MAX_PLAYERS][BV_REPORT_HISTORY_LIMIT];
stock BVStage_NewDialog(playerid,action,run=0) {
    BVJobCancel_Reset(playerid);
    gStageSerial[playerid]=(gStageSerial[playerid]+1)%(BV_D_STAGE_MAX-BV_D_STAGE_MIN+1);
    gStageDialog[playerid]=BV_D_STAGE_MIN+gStageSerial[playerid];gStageAction[playerid]=action;gStageRun[playerid]=run;
    return gStageDialog[playerid];
}
stock BVStage_CountItems(accountid) {
    new query[130],count;format(query,sizeof query,"SELECT count(*) AS value FROM inventory WHERE account_id=%d",accountid);
    return BV_Int(query,count) ? count:-1;
}
stock BVStage_Qty(accountid,item) {
    new query[180],qty;format(query,sizeof query,"SELECT COALESCE(sum(qty),0) AS value FROM inventory WHERE account_id=%d AND item_id=%d",accountid,item);
    return BV_Int(query,qty) ? qty:-1;
}
stock BVStage_ItemName(item,dest[],size) {
    switch(item) {
        case BV_ITEM_BREAD:format(dest,size,"Хлеб");
        case BV_ITEM_MATERIAL:format(dest,size,"Материал заказа (привязан)");
        case BV_ITEM_PARCEL:format(dest,size,"Упакованный заказ (привязан)");
        case BV_ITEM_COURIER:format(dest,size,"Документы курьера (привязаны)");
        case BV_ITEM_TOOLS:format(dest,size,"Рабочий инструмент (привязан)");
        case BV_ITEM_STAFF_CAP:format(dest,size,"Кепка администратора (без экипировки)");
        case BV_ITEM_SIM:format(dest,size,"SIM-карта");
        case BV_ITEM_PHONE:format(dest,size,"Телефон");
        default:format(dest,size,"Предмет %d",item);
    }
}
stock bool:BVStage_RefreshWallet(playerid) {
    new query[160];format(query,sizeof query,"SELECT cash,bank,level,xp FROM accounts WHERE id=%d",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    if(BVDB_Rows(r)!=1){BVDB_Free(r);return false;}
    gA[playerid][aCash]=BVDB_Int(r,"cash");gA[playerid][aBank]=BVDB_Int(r,"bank");gA[playerid][aLevel]=BVDB_Int(r,"level");gA[playerid][aXP]=BVDB_Int(r,"xp");BVDB_Free(r);
    ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);SetPlayerScore(playerid,gA[playerid][aLevel]);return true;
}
stock BVStage_Wallet(playerid) {
    new query[100],body[220];format(query,sizeof query,"SELECT cash,bank FROM accounts WHERE id=%d",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Кошелёк недоступен. Попробуйте позже.");return;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);SendClientMessage(playerid,COLOR_INFO,"Кошелёк недоступен. Попробуйте позже.");return;}
    new cash=BVDB_Int(r,"cash"),bank=BVDB_Int(r,"bank");BVDB_Free(r);
    format(body,sizeof body,"Наличные: %d руб.\nБанк: %d руб.\n\n/bank — внести, снять или перевести деньги.\n/bankhistory — посмотреть операции.",cash,bank);
    ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Кошелёк",body,"Закрыть","");
}
stock BVStage_Inventory(playerid) {
    for(new i=0;i<BV_INVENTORY_SLOTS;i++)gStageItems[playerid][i]=0;
    new query[180],body[1000]="Предмет\tКоличество\n",row[100],name[64],count=0;
    format(query,sizeof query,"SELECT item_id,qty FROM inventory WHERE account_id=%d ORDER BY item_id",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Инвентарь недоступен. Предметы не изменены.");return;}
    new rows=BVDB_Rows(r);
    for(new i=0;i<rows && i<BV_INVENTORY_SLOTS;i++) {
        new item=BVDB_Int(r,"item_id"),qty=BVDB_Int(r,"qty");gStageItems[playerid][count++]=item;BVStage_ItemName(item,name,sizeof name);
        format(row,sizeof row,"%s\t%d\n",name,qty);strcat(body,row,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    if(count==0)ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Инвентарь","Инвентарь пуст.","Закрыть","");
    else ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,1),DIALOG_STYLE_TABLIST_HEADERS,"Инвентарь",body,"Выбрать","Закрыть");
}
stock bool:BVStage_UseBread(playerid) {
    if(!BVAuth_Logged(playerid))return false;
    BVAuth_Capture(playerid);
    if(gA[playerid][aHealth]<=0.0 || gA[playerid][aHealth]>=100.0){SendClientMessage(playerid,COLOR_INFO,"Хлеб сейчас не нужен. Предмет сохранён.");return false;}
    if(!BV_Begin())return false;
    new query[300],changed;new Float:health=gA[playerid][aHealth]+BV_BREAD_HEAL;if(health>100.0)health=100.0;
    format(query,sizeof query,"UPDATE inventory SET qty=qty-1 WHERE account_id=%d AND item_id=%d AND qty>1",gA[playerid][aID],BV_ITEM_BREAD);
    // Delete a singleton instead of violating qty>=1 inside a transaction.
    new qty=BVStage_Qty(gA[playerid][aID],BV_ITEM_BREAD);
    if(qty<1){BV_Rollback();return false;}
    if(qty==1)format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d AND qty=1",gA[playerid][aID],BV_ITEM_BREAD);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE accounts SET health=%.3f,updated_at=%d WHERE id=%d",health,gettime(),gA[playerid][aID]);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"item_used","bread:1") || !BV_Commit()){BV_Rollback();return false;}
    gA[playerid][aHealth]=health;SetPlayerHealth(playerid,health);SendClientMessage(playerid,COLOR_INFO,"Хлеб использован. Изменение сохранено.");return true;
}
stock BVStage_ActiveRun(accountid) {
    new query[160],id;format(query,sizeof query,"SELECT COALESCE(max(id),0) AS value FROM job_runs WHERE account_id=%d AND active_key=1",accountid);
    return BV_Int(query,id) ? id:-1;
}
stock bool:BVStage_Start(playerid) {
    if(!BVAuth_Logged(playerid) || !gSpawned[playerid] || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT)return false;
    if(!BV_Begin())return false;
    new account=gA[playerid][aID],count=BVStage_CountItems(account);
    if(count<0 || count>=BV_INVENTORY_SLOTS || BVStage_ActiveRun(account)!=0 || BVJobs_Active(account)!=0 || BVStage_Qty(account,BV_ITEM_MATERIAL)!=0 || BVStage_Qty(account,BV_ITEM_PARCEL)!=0) {
        BV_Rollback();SendClientMessage(playerid,COLOR_INFO,"Заказ не начат: уже есть заказ, инвентарь полон или недоступен.");return false;
    }
    new Float:x,Float:y,Float:z;GetPlayerPos(playerid,x,y,z);new query[700];
    format(query,sizeof query,"INSERT INTO job_runs(account_id,status,active_key,required_seconds,pay,xp,config_version,x,y,z,interior,world,created_at) VALUES(%d,1,1,%d,%d,%d,%d,%.3f,%.3f,%.3f,%d,%d,%d)",account,BV_PACK_SECONDS,BV_PACK_PAY,BV_PACK_XP,BV_CONFIG_VERSION,x,y,z,GetPlayerInterior(playerid),GetPlayerVirtualWorld(playerid),gettime());
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1)",account,BV_ITEM_MATERIAL);
    if(!BV_SQL(query) || !BV_Audit(account,"job_started","own_packing_test") || !BV_Commit()){BV_Rollback();return false;}
    SendClientMessage(playerid,COLOR_INFO,"Заказ начат. Оставайтесь пешком в пределах 3 м от точки начала. /job — прогресс.");return true;
}
stock BVStage_TickJob(playerid) {
    if(!BVAuth_Logged(playerid) || !gSpawned[playerid] || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT || gettime()-gLastPacket[playerid]>3 || gA[playerid][aHealth]<=0.0)return;
    new query[250];format(query,sizeof query,"SELECT * FROM job_runs WHERE account_id=%d AND active_key=1 AND status=1",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return;
    if(BVDB_Rows(r)==0){BVDB_Free(r);return;}
    new run=BVDB_Int(r,"id"),seconds=BVDB_Int(r,"seconds"),required=BVDB_Int(r,"required_seconds"),interior=BVDB_Int(r,"interior"),world=BVDB_Int(r,"world");
    new Float:x=BVDB_Float(r,"x"),Float:y=BVDB_Float(r,"y"),Float:z=BVDB_Float(r,"z");BVDB_Free(r);
    if(GetPlayerInterior(playerid)!=interior || GetPlayerVirtualWorld(playerid)!=world || !IsPlayerInRangeOfPoint(playerid,3.0,x,y,z))return;
    if(required<1 || seconds<0 || !BV_Begin())return;
    seconds++;new ready=seconds>=required;
    format(query,sizeof query,"UPDATE job_runs SET seconds=%d,status=%d WHERE id=%d AND status=1 AND active_key=1",seconds,ready ? 2:1,run);
    new changed;
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return;}
    if(ready) {
        if(BVStage_Qty(gA[playerid][aID],BV_ITEM_MATERIAL)!=1 || BVStage_Qty(gA[playerid][aID],BV_ITEM_PARCEL)!=0){BV_Rollback();return;}
        // Changing the bound item in-place preserves its reserved slot, even full.
        format(query,sizeof query,"UPDATE inventory SET item_id=%d WHERE account_id=%d AND item_id=%d AND qty=1",BV_ITEM_PARCEL,gA[playerid][aID],BV_ITEM_MATERIAL);
        if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"job_ready")){BV_Rollback();return;}
    }
    if(!BV_Commit())return;
    if(ready)SendClientMessage(playerid,COLOR_INFO,"Заказ упакован и сохранён. Откройте /job, чтобы сдать его.");
}
stock bool:BVStage_Pay(playerid,run) {
    if(!BVAuth_Logged(playerid) || run<=0 || !BV_Begin())return false;
    new account=gA[playerid][aID],query[400];
    format(query,sizeof query,"SELECT pay,xp FROM job_runs WHERE id=%d AND account_id=%d AND status=2 AND active_key=1",run,account);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    new pay=BVDB_Int(r,"pay"),xp=BVDB_Int(r,"xp");BVDB_Free(r);
    if(pay<=0 || pay>1000000 || xp<0 || xp>1000 || BVStage_Qty(account,BV_ITEM_PARCEL)!=1){BV_Rollback();return false;}
    // Read authoritative balances inside this transaction, before mutation.
    // A failed post-commit refresh must not leave stale money/XP in memory.
    format(query,sizeof query,"SELECT cash,bank,level,xp FROM accounts WHERE id=%d",account);
    r=BVDB_Query(gDatabase,query);
    if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    new cash=BVDB_Int(r,"cash"),bank=BVDB_Int(r,"bank"),level=BVDB_Int(r,"level"),experience=BVDB_Int(r,"xp");BVDB_Free(r);
    if(level<1 || level>1000 || experience<0 || experience>2147482647){BV_Rollback();return false;}
    new changed,bpAt=gettime();
    format(query,sizeof query,"UPDATE job_runs SET status=3,active_key=NULL,finished_at=%d WHERE id=%d AND account_id=%d AND status=2 AND active_key=1",bpAt,run,account);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d AND qty=1",account,BV_ITEM_PARCEL);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    new operation[50];format(operation,sizeof operation,"job:%d:pay",run);
    if(!BVWallet_InTxCredit(account,pay,operation,"packing_pay")){BV_Rollback();return false;}
    experience+=xp;
    while(experience>=BV_XP_PER_LEVEL && level<1000){experience-=BV_XP_PER_LEVEL;level++;}
    format(query,sizeof query,"UPDATE accounts SET level=%d,xp=%d,updated_at=%d WHERE id=%d",level,experience,gettime(),account);
    if(!BV_SQL(query) || !BV_Audit(account,"job_paid",operation) || !BVBPQ_PackInTx(account,run,bpAt) || !BV_Commit()){BV_Rollback();return false;}
    gA[playerid][aCash]=cash+pay;gA[playerid][aBank]=bank;gA[playerid][aLevel]=level;gA[playerid][aXP]=experience;
    ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);SetPlayerScore(playerid,level);
    new line[130];format(line,sizeof line,"Заказ #%d сдан. Получено %d руб. и %d опыта. Выплата сохранена.",run,pay,xp);SendClientMessage(playerid,COLOR_INFO,line);return true;
}
stock bool:BVStage_Cancel(playerid,run) {
    if(!BVAuth_Logged(playerid) || run<=0 || !BV_Begin())return false;
    new query[300],changed;format(query,sizeof query,"UPDATE job_runs SET status=4,active_key=NULL,finished_at=%d WHERE id=%d AND account_id=%d AND active_key=1",gettime(),run,gA[playerid][aID]);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id IN(%d,%d)",gA[playerid][aID],BV_ITEM_MATERIAL,BV_ITEM_PARCEL);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"job_cancelled") || !BV_Commit()){BV_Rollback();return false;}
    SendClientMessage(playerid,COLOR_INFO,"Заказ отменён, привязанный материал возвращён работодателю. Выплаты нет.");return true;
}
stock BVStage_CancelPhase(playerid,run) {
    if(run<=0)return 0;
    new query[155],phase;
    format(query,sizeof query,"SELECT status AS value FROM job_runs WHERE id=%d AND account_id=%d AND active_key=1",run,gA[playerid][aID]);
    if(!BV_Int(query,phase) || (phase!=1 && phase!=2))return 0;
    return phase;
}
stock BVStage_ConfirmCancel(playerid,run) {
    new phase=BVStage_CancelPhase(playerid,run);
    if(!phase){SendClientMessage(playerid,COLOR_INFO,"Заказ уже изменился. Откройте /jobs.");return;}
    new dialogid=BVJobCancel_Bind(playerid,BV_JOB_CANCEL_PACK,run,phase),body[280];
    if(!dialogid)return;
    format(body,sizeof body,"Заказ #%d · %s\n\n%s вернётся работодателю. Выплаты за этот заказ не будет.",run,
        phase==2 ? "готов к сдаче":"в работе",phase==2 ? "Готовая посылка":"Материал");
    ShowPlayerDialog(playerid,dialogid,DIALOG_STYLE_MSGBOX,"Отменить заказ?",body,"Отменить","Оставить");
}
stock BVStage_JobMenu(playerid) {
    new run=BVStage_ActiveRun(gA[playerid][aID]);
    if(run<0){SendClientMessage(playerid,COLOR_INFO,"Заказы недоступны. Повторите позже.");return;}
    if(run==0) {
        ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,3),DIALOG_STYLE_LIST,"Тестовая работа: упаковщик","Начать заказ\nПравила и параметры","Выбрать","Закрыть");return;
    }
    new query[180],body[280];format(query,sizeof query,"SELECT status,seconds,required_seconds,pay FROM job_runs WHERE id=%d",run);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return;
    new status=BVDB_Int(r,"status"),seconds=BVDB_Int(r,"seconds"),required=BVDB_Int(r,"required_seconds"),pay=BVDB_Int(r,"pay");BVDB_Free(r);
    format(body,sizeof body,"Сдать заказ #%d (%s, %d/%d с, %d руб.)\nОтменить заказ",run,status==2 ? "готов":"в работе",seconds,required,pay);
    ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,4,run),DIALOG_STYLE_LIST,"Текущий заказ",body,"Выбрать","Закрыть");
}
stock bool:BVStage_Report(playerid,const input[]) {
    if(!BVAuth_Logged(playerid))return false;
    new n=strlen(input);if(n<5 || n>200){SendClientMessage(playerid,COLOR_INFO,"Обращение: 5–200 символов.");return false;}
    for(new i=0;i<n;i++)if(input[i]<32 || input[i]>255)return false;
    if(gReportLast[playerid]>0 && gettime()-gReportLast[playerid]<BV_REPORT_COOLDOWN)return false;
    new query[800],count,hex[401];
    if(!BV_Hex(input,hex,sizeof hex) || !BV_Begin())return false;
    format(query,sizeof query,"SELECT count(*) AS value FROM reports WHERE account_id=%d AND status='open'",gA[playerid][aID]);
    if(!BV_Int(query,count)){
        BV_Rollback();SendClientMessage(playerid,COLOR_INFO,"Обращения временно недоступны.");return false;
    }
    if(count>0){
        BV_Rollback();SendClientMessage(playerid,COLOR_INFO,"У вас уже есть открытое обращение. /myreports");return false;
    }
    format(query,sizeof query,"INSERT INTO reports(account_id,body_hex,created_at) VALUES(%d,'%s',%d)",gA[playerid][aID],hex,gettime());
    new ticket;
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",ticket) || !BV_Audit(gA[playerid][aID],"report_created") || !BV_Commit()){BV_Rollback();return false;}
    gReportLast[playerid]=gettime();format(query,sizeof query,"Обращение #%d сохранено. Ответ можно посмотреть через /myreport.",ticket);SendClientMessage(playerid,COLOR_INFO,query);return true;
}
stock BV2_MyReport(playerid) {
    if(!BVAuth_Logged(playerid))return;
    new account=gA[playerid][aID],query[160],body[450]="Номер\tСтатус\n",line[40],status[16];
    for(new row=0;row<BV_REPORT_HISTORY_LIMIT;row++)gReportHistoryRows[playerid][row]=0;
    format(query,sizeof query,"SELECT id,status FROM reports WHERE account_id=%d ORDER BY id DESC LIMIT %d",account,BV_REPORT_HISTORY_LIMIT);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"История обращений временно недоступна.");return;}
    new rows=BVDB_Rows(r);
    if(!rows){BVDB_Free(r);SendClientMessage(playerid,COLOR_INFO,"Вы ещё не отправляли обращения. /report");return;}
    for(new row=0;row<rows && row<BV_REPORT_HISTORY_LIMIT;row++){
        new id=BVDB_Int(r,"id");gReportHistoryRows[playerid][row]=id;
        BVDB_String(r,"status",status,sizeof status);
        format(line,sizeof line,"#%d\t%s\n",id,!strcmp(status,"closed") ? "Закрыто":"Открыто");
        strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,BV_STAGE_REPORT_LIST,account),DIALOG_STYLE_TABLIST_HEADERS,"Мои обращения · последние 10",body,"Открыть","Закрыть");
}
stock bool:BV2_OpenMyReport(playerid,id) {
    if(!BVAuth_Logged(playerid) || id<1)return false;
    new account=gA[playerid][aID],query[300],bodyhex[401],replyhex[401],text[201],reply[201],body[700],status[16];
    format(query,sizeof query,"SELECT r.status,r.body_hex,COALESCE(w.reply_hex,'') AS reply_hex FROM reports r LEFT JOIN report_work w ON w.report_id=r.id WHERE r.id=%d AND r.account_id=%d",id,account);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return false;
    if(BVDB_Rows(r)!=1){BVDB_Free(r);return false;}
    BVDB_String(r,"status",status,sizeof status);
    BVDB_String(r,"body_hex",bodyhex,sizeof bodyhex);
    BVDB_String(r,"reply_hex",replyhex,sizeof replyhex);
    BVDB_Free(r);
    if(!BV_Unhex(bodyhex,text,sizeof text) || !BV_Unhex(replyhex,reply,sizeof reply))return false;
    format(body,sizeof body,"Обращение #%d · %s\n%s\n\nОтвет: %s",id,!strcmp(status,"closed") ? "Закрыто":"Открыто",text,reply[0] ? reply:"Пока нет");
    ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,BV_STAGE_REPORT_DETAIL,account),DIALOG_STYLE_MSGBOX,"Ваше обращение",body,"Назад","Закрыть");
    return true;
}
stock BVStage_ReportEntry(playerid) {
    if(!BVAuth_Logged(playerid))return;
    if(gStageAction[playerid]==BV_STAGE_REPORT_COMPOSE)gStageDialog[playerid]=0;
    new query[190],id,account=gA[playerid][aID];
    format(query,sizeof query,"SELECT COALESCE((SELECT id FROM reports WHERE account_id=%d AND status='open' ORDER BY id DESC LIMIT 1),0) AS value",account);
    if(!BV_Int(query,id)){
        SendClientMessage(playerid,COLOR_INFO,"Обращения временно недоступны. Попробуйте позже.");return;
    }
    if(id>0){
        if(!BV2_OpenMyReport(playerid,id))SendClientMessage(playerid,COLOR_INFO,"Не удалось открыть обращение. /myreports");
        return;
    }
    new left=BV_REPORT_COOLDOWN-(gettime()-gReportLast[playerid]);
    if(gReportLast[playerid]>0 && left>0){
        new line[100];format(line,sizeof line,"Новое обращение можно отправить через %d с. История: /myreports.",min(left,BV_REPORT_COOLDOWN));
        SendClientMessage(playerid,COLOR_INFO,line);return;
    }
    ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,BV_STAGE_REPORT_COMPOSE,account),DIALOG_STYLE_INPUT,"Обращение игрока",
        "Опишите вопрос (5–200 символов). Ответ можно посмотреть через /myreports.","Отправить","Отмена");
}
stock BVStage_Dialog(playerid,dialogid,response,listitem,const input[]) {
    if(dialogid<BV_D_STAGE_MIN || dialogid>BV_D_STAGE_MAX)return 0;
    if(!BVAuth_Logged(playerid) || dialogid!=gStageDialog[playerid])return 1;
    new action=gStageAction[playerid],run=gStageRun[playerid];gStageDialog[playerid]=0;
    if(!response)return 1;
    if(action==1) {
        if(listitem<0 || listitem>=BV_INVENTORY_SLOTS)return 1;
        new item=gStageItems[playerid][listitem];
        if(item==BV_ITEM_BREAD) {
            gStageItem[playerid]=item;
            ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,2),DIALOG_STYLE_MSGBOX,"Использовать хлеб","Будет использован 1 хлеб, здоровье повысится на 10 (до 100).","Использовать","Отмена");
        } else if(item==BV_ITEM_SIM || item==BV_ITEM_PHONE)BVPhone_Use(playerid,item);
        else SendClientMessage(playerid,COLOR_INFO,"Это привязанный предмет заказа. Операции доступны через /job.");
    } else if(action==2) {if(gStageItem[playerid]==BV_ITEM_BREAD)BVStage_UseBread(playerid);gStageItem[playerid]=0;}
    else if(action==3) {
        if(listitem==0)BVStage_Start(playerid);
        else if(listitem==1) {
            new body[300];format(body,sizeof body,"Наш тестовый цикл без маршрута по карте.\n%d с упаковки пешком в 3 м от точки начала.\nМатериал зарезервирован в инвентаре.\nВыплата: %d руб. и %d опыта, один раз за заказ.\nОтключение приостанавливает работу, отмена не оплачивается.",BV_PACK_SECONDS,BV_PACK_PAY,BV_PACK_XP);
            ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Условия тестовой работы",body,"Закрыть","");
        }
    } else if(action==4) {
        if(listitem==0 && !BVStage_Pay(playerid,run))SendClientMessage(playerid,COLOR_INFO,"Заказ не готов, уже закрыт или выплата недоступна. Предмет и деньги не изменены.");
        else if(listitem==1)BVStage_ConfirmCancel(playerid,run);
    } else if(action==BV_STAGE_REPORT_LIST && run==gA[playerid][aID]) {
        if(listitem>=0 && listitem<BV_REPORT_HISTORY_LIMIT && gReportHistoryRows[playerid][listitem]>0){
            if(!BV2_OpenMyReport(playerid,gReportHistoryRows[playerid][listitem]))SendClientMessage(playerid,COLOR_INFO,"Не удалось открыть обращение. /myreports");
        }
    } else if(action==BV_STAGE_REPORT_DETAIL && run==gA[playerid][aID])BV2_MyReport(playerid);
    else if(action==BV_STAGE_REPORT_COMPOSE && run==gA[playerid][aID])BVStage_Report(playerid,input);
    return 1;
}
stock BVStage_Command(playerid,const cmd[]) {
    if(!strcmp(cmd,"/wallet",true)){BVStage_Wallet(playerid);return 1;}
    if(!strcmp(cmd,"/inv",true) || !strcmp(cmd,"/inventory",true)){if(gNativeUI[playerid])BV2_Inventory(playerid);else BVStage_Inventory(playerid);return 1;}
    if(!strcmp(cmd,"/job",true)){BVStage_JobMenu(playerid);return 1;}
    if(!strcmp(cmd,"/save",true)){BVAuth_ManualSave(playerid);return 1;}
    if(!strcmp(cmd,"/report",true)){BVStage_ReportEntry(playerid);return 1;}
    return 0;
}
forward BV_Pulse();
public BV_Pulse() {
    new now=gettime();BVHousing_Pulse(now);BVWar_Pulse(now);BVMP_Pulse(now);
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id)) {
        if(gAuth[id]!=AUTH_OK && gAuth[id]!=AUTH_NONE && gAuth[id]!=AUTH_CLOSING && now-gAuthStart[id]>BV_AUTH_SECONDS){BVAuth_Close(id,"Время входа истекло.");continue;}
        BVPhone_Pulse(id,now);
        if(!BVAuth_Logged(id))continue;
        if(gPassPhase[id]!=0 && now-gPassStarted[id]>120)BV4_ClearSecurity(id);
        if((gStaffPhase[id]!=0 && now-gStaffStarted[id]>120) || (gStaffUnlocked[id] && now>=gStaffExpires[id])){BVStaff_Close(id);SendClientMessage(id,COLOR_INFO,"Административная сессия завершена. /alogin");}
        BVBP_ApplyLooks(id,now);BV2_CheckGPS(id);BVVIP_Refresh(id);BVFuel_Pulse(id,now);BVTaxi_Pulse(id,now);BVShuttle_Pulse(id,now);
        if(now>gLastPulse[id]) {
            new elapsed=now-gLastPulse[id];gLastPulse[id]=now;
            if(gSpawned[id]){gA[id][aPlaySeconds]+=min(elapsed,2);BVAuth_Capture(id);if(!gStaffFrozen[id]){BVStage_TickJob(id);BVJobs_Tick(id);}}
        }
        if(now-gLastSave[id]>=BV_AUTOSAVE_SECONDS) {
            if(!BVAuth_Save(id)){gLastSave[id]=now-25;SendClientMessage(id,COLOR_INFO,"Автосохранение временно недоступно. Подтверждённые операции остаются в базе.");}
        }
    }
    return 1;
}

// === 07. STAGE TWO: NATIVE UI, STAFF AUTH, REPORTS, ORGANISATIONS AND GPS ===
public bool:BV2_Migrate(version) {
    static const queries[][]={
        "CREATE TABLE IF NOT EXISTS staff_credentials(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),role INTEGER NOT NULL CHECK(role BETWEEN 0 AND 6),password_hash TEXT NOT NULL DEFAULT '',scheme TEXT NOT NULL DEFAULT 'bcrypt-cp1251hex-v1',granted_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS staff_sessions(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),role INTEGER NOT NULL,started_at INTEGER NOT NULL,ended_at INTEGER)",
        "CREATE TABLE IF NOT EXISTS report_work(report_id INTEGER PRIMARY KEY REFERENCES reports(id),assignee INTEGER REFERENCES accounts(id),reply_hex TEXT NOT NULL DEFAULT '',replied_at INTEGER,closed_at INTEGER)",
        "CREATE TABLE IF NOT EXISTS organisation_members(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),org_id INTEGER NOT NULL CHECK(org_id BETWEEN 1 AND 3),rank INTEGER NOT NULL CHECK(rank BETWEEN 1 AND 6),joined_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS organisation_applications(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),org_id INTEGER NOT NULL CHECK(org_id BETWEEN 1 AND 3),created_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS account_spawn(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),site_id INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS route_runs(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 2),status INTEGER NOT NULL CHECK(status BETWEEN 1 AND 3),active_key INTEGER,step INTEGER NOT NULL DEFAULT 0 CHECK(step BETWEEN 0 AND 3),seconds INTEGER NOT NULL DEFAULT 0,required_seconds INTEGER NOT NULL,pay INTEGER NOT NULL,xp INTEGER NOT NULL,config_version INTEGER NOT NULL,created_at INTEGER NOT NULL,finished_at INTEGER,UNIQUE(account_id,active_key))",
        "CREATE TABLE IF NOT EXISTS job_skills(account_id INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 2),completed INTEGER NOT NULL DEFAULT 0 CHECK(completed>=0 AND completed<=1000000000),xp INTEGER NOT NULL DEFAULT 0 CHECK(xp>=0 AND xp<=2000000000),PRIMARY KEY(account_id,kind))",
        "UPDATE report_work SET assignee=NULL WHERE closed_at IS NULL",
        "UPDATE staff_sessions SET ended_at=strftime('%s','now') WHERE ended_at IS NULL",
        "CREATE TABLE IF NOT EXISTS server_security(name TEXT PRIMARY KEY,value INTEGER NOT NULL,at INTEGER NOT NULL)"
    }
    ;
    for(new i=0;i<sizeof queries;i++)if(!BV_SQL(queries[i]))return false;
    if(version<3){
        if(!BV_SQL("ALTER TABLE staff_credentials RENAME TO staff_credentials_v2") ||
           !BV_SQL("CREATE TABLE staff_credentials(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),role INTEGER NOT NULL CHECK(role BETWEEN 0 AND 6),password_hash TEXT NOT NULL DEFAULT '',scheme TEXT NOT NULL DEFAULT 'bcrypt-cp1251hex-v1',granted_at INTEGER NOT NULL)") ||
           !BV_SQL("INSERT INTO staff_credentials SELECT account_id,CASE WHEN role=4 THEN 6 ELSE role END,password_hash,scheme,granted_at FROM staff_credentials_v2") ||
           !BV_SQL("DROP TABLE staff_credentials_v2"))return false;
    }
    static const nextSchema[][]={
        "CREATE TABLE IF NOT EXISTS promo_codes(id INTEGER PRIMARY KEY AUTOINCREMENT,code TEXT NOT NULL UNIQUE,reward INTEGER NOT NULL CHECK(reward BETWEEN 1 AND 1000000),uses_left INTEGER NOT NULL CHECK(uses_left>=0),created_by INTEGER NOT NULL REFERENCES accounts(id),created_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS promo_claims(account_id INTEGER NOT NULL REFERENCES accounts(id),promo_id INTEGER NOT NULL REFERENCES promo_codes(id),at INTEGER NOT NULL,PRIMARY KEY(account_id,promo_id))",
        "CREATE TABLE IF NOT EXISTS owned_vehicles(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),catalog_row INTEGER NOT NULL,source_model INTEGER NOT NULL,runtime_model INTEGER NOT NULL,price INTEGER NOT NULL CHECK(price>0),created_at INTEGER NOT NULL)",
        "CREATE INDEX IF NOT EXISTS owned_vehicles_owner ON owned_vehicles(account_id,id)"
    };
    for(new k=0;k<sizeof nextSchema;k++)if(!BV_SQL(nextSchema[k]))return false;
    return BV5_Migrate() && BVBank_Migrate() && BVMod_Migrate() && BVFamily_Migrate() && BVMarker_Migrate() && BVHousing_Migrate() && BVQuest_Migrate() && BVBusiness_Migrate() && BVPhone_Migrate() && BVClothes_Migrate() && BVFuel_Migrate() && BVWar_MigrateHistory() && BVBusiness_MigrateFinance() && BVDealer_MigrateShowrooms() && BVUsed_Migrate() && BV_SQL("PRAGMA user_version=13");
}
stock bool:BV2_Word(const text[],&cursor,dest[],size) {
    while(text[cursor]==' ')cursor++;
    new n=0;
    while(text[cursor]!=0 && text[cursor]!=' ') {
        if(n+1>=size){
            dest[0]=0;
            return false;
        }
        dest[n++]=text[cursor++];
    }
    dest[n]=0;
    while(text[cursor]==' ')cursor++;
    return n>0;
}
stock bool:BV2_Number(const text[],&value) {
    if(!text[0])return false;
    value=0;
    for(new i=0;text[i];i++){
        if(text[i]<'0' || text[i]>'9' || value>200000000 || (value==200000000 && text[i]>'0'))return false;
        value=value*10+text[i]-'0';
    }
    return true;
}
stock BV2_Online(accountid) {
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && BVAuth_Logged(id) && gA[id][aID]==accountid)return id;
    return INVALID_PLAYER_ID;
}
stock BVStaff_Role(accountid) {
    new query[160],role;
    format(query,sizeof query,"SELECT COALESCE(max(role),0) AS value FROM staff_credentials WHERE account_id=%d",accountid);
    return BV_Int(query,role) ? role:0;
}
stock BVStaff_Permissions(role) {
    switch(role){
        case 1:return BV_STAFF_REPORT|BV_STAFF_INFO|BV_STAFF_CHAT;
        case 2:return BV_STAFF_REPORT|BV_STAFF_INFO|BV_STAFF_CHAT|BV_STAFF_KICK;
        case 3,4,5:return BV_STAFF_REPORT|BV_STAFF_INFO|BV_STAFF_CHAT|BV_STAFF_KICK|BV_STAFF_ORG|BV_STAFF_TELEPORT;
        case 6:return BV_STAFF_REPORT|BV_STAFF_INFO|BV_STAFF_CHAT|BV_STAFF_KICK|BV_STAFF_ORG|BV_STAFF_TELEPORT|BV_STAFF_MANAGE;
    }
    return 0;
}
public bool:BVStaff_Allowed(playerid,permission) {
    if(!BVAuth_Logged(playerid) || !gStaffUnlocked[playerid] || gettime()>=gStaffExpires[playerid])return false;
    return (BVStaff_Permissions(BVStaff_Role(gA[playerid][aID]))&permission)==permission;
}
stock BVStaff_Wipe(playerid){
    for(new i=0;i<65;i++)gStaffPending[playerid][i]=0;
    gStaffHash[playerid][0]=0;
}
stock BVStaff_Close(playerid) {
    BV4_ResetTemporary(playerid);BV5_CloseStaff(playerid);
    if(gStaffSession[playerid]>0){
        new query[180];
        format(query,sizeof query,"UPDATE staff_sessions SET ended_at=%d WHERE id=%d AND ended_at IS NULL",gettime(),gStaffSession[playerid]);
        BV_SQL(query);
    }
    if(gA[playerid][aID]>0){new release[220];format(release,sizeof release,"UPDATE report_work SET assignee=NULL WHERE assignee=%d AND closed_at IS NULL",gA[playerid][aID]);BV_SQL(release);}
    gStaffStarted[playerid]=0;gStaffExpires[playerid]=0;
    gStaffSession[playerid]=0;
    gStaffUnlocked[playerid]=false;
    gStaffEpoch[playerid]++;
    gStaffPhase[playerid]=0;
    gStaffDialog[playerid]=0;
    gStaffReply[playerid]=0;
    BVStaff_Wipe(playerid);
    BVChat_SetAdminLevel(playerid,0);
}
stock bool:BVStaff_Unlock(playerid) {
    new role=BVStaff_Role(gA[playerid][aID]);
    if(role<1 || !BVAuth_Logged(playerid) || !BV_Begin())return false;
    new query[240],session;
    format(query,sizeof query,"INSERT INTO staff_sessions(account_id,role,started_at) VALUES(%d,%d,%d)",gA[playerid][aID],role,gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",session) || !BV_Audit(gA[playerid][aID],"staff_login") || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    gStaffSession[playerid]=session;
    gStaffUnlocked[playerid]=true;gStaffExpires[playerid]=gettime()+3600;
    gStaffPhase[playerid]=0;
    gStaffFailures[playerid]=0;
    BVStaff_Wipe(playerid);
    BVChat_SetAdminLevel(playerid,role);BVStaff_Notice(playerid);
    return true;
}
stock BVStaff_Login(playerid) {
    if(BVStaff_Allowed(playerid,BV_STAFF_INFO)){BVStaff_Menu(playerid);return;}
    if(gStaffPhase[playerid]==3 || gStaffPhase[playerid]==5)return;
    if(gStaffPhase[playerid]!=0 || gStaffUnlocked[playerid])BVStaff_Close(playerid);
    if(!BVAuth_Logged(playerid) || BVStaff_Role(gA[playerid][aID])<1){
        SendClientMessage(playerid,COLOR_INFO,"Административные права не назначены. Обратитесь к владельцу сервера.");
        return;
    }
    if(gStaffLock[playerid]>gettime() || !BVAuth_Rate(playerid)){
        SendClientMessage(playerid,COLOR_INFO,"Подождите перед повторной авторизацией.");
        return;
    }
    if(gStaffPhase[playerid]!=0)return;
    new query[180];
    format(query,sizeof query,"SELECT password_hash,scheme FROM staff_credentials WHERE account_id=%d AND role>0",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return;
    if(BVDB_Rows(r)!=1){
        BVDB_Free(r);
        return;
    }
    new scheme[32];BVDB_String(r,"scheme",scheme,sizeof scheme);
    BVDB_String(r,"password_hash",gStaffHash[playerid],61);
    BVDB_Free(r);
    if(strcmp(scheme,"bcrypt-cp1251hex-v1") || (gStaffHash[playerid][0] && !BVAuth_ValidHash(gStaffHash[playerid]))){BVStaff_Wipe(playerid);SendClientMessage(playerid,COLOR_INFO,"Данные административного доступа требуют проверки владельцем.");return;}
    gStaffEpoch[playerid]++;gStaffStarted[playerid]=gettime();
    if(!gStaffHash[playerid][0]) {
        gStaffPhase[playerid]=1;
        ShowPlayerDialog(playerid,BV_D_STAFF_NEW,DIALOG_STYLE_PASSWORD,"Защита администратора","Вам назначена роль. Придумайте отдельный пароль администратора (8–32 символа). Общего пароля по умолчанию нет.","Продолжить","Отмена");
    }
    else {
        gStaffPhase[playerid]=4;
        ShowPlayerDialog(playerid,BV_D_STAFF_LOGIN,DIALOG_STYLE_PASSWORD,"Авторизация администратора","Введите отдельный административный пароль. Права активируются только после проверки сервером.","Войти","Отмена");
    }
}
forward BVStaff_Hashed(playerid,epoch,accountid);
public BVStaff_Hashed(playerid,epoch,accountid) {
    if(!IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || gA[playerid][aID]!=accountid || gStaffEpoch[playerid]!=epoch || gStaffPhase[playerid]!=3 || BVStaff_Role(accountid)<1)return 1;
    new hash[61];
    bcrypt_get_hash(hash);
    if(!BVAuth_ValidHash(hash)){
        BVStaff_Close(playerid);
        return 1;
    }
    if(!BV_Begin()){
        BVStaff_Close(playerid);
        return 1;
    }
    new query[300],changed;
    format(query,sizeof query,"UPDATE staff_credentials SET password_hash='%s' WHERE account_id=%d AND role>0 AND password_hash=''",hash,accountid);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(accountid,"staff_password_set") || !BV_Commit()){
        BV_Rollback();
        BVStaff_Close(playerid);
        return 1;
    }
    if(BVStaff_Unlock(playerid))BVStaff_Menu(playerid);
    else{BVStaff_Close(playerid);SendClientMessage(playerid,COLOR_INFO,"Не удалось открыть административную сессию. Повторите /alogin позже.");}
    return 1;
}
forward BVStaff_Verified(playerid,bool:success,epoch,accountid);
public BVStaff_Verified(playerid,bool:success,epoch,accountid) {
    if(!IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || gA[playerid][aID]!=accountid || gStaffEpoch[playerid]!=epoch || gStaffPhase[playerid]!=5)return 1;
    gStaffPhase[playerid]=0;
    BVStaff_Wipe(playerid);
    if(success){
        if(BVStaff_Unlock(playerid))BVStaff_Menu(playerid);
        else{BVStaff_Close(playerid);SendClientMessage(playerid,COLOR_INFO,"Не удалось открыть административную сессию. Повторите /alogin позже.");}
    }
    else{
        gStaffFailures[playerid]++;
        BV_Audit(accountid,"staff_login_failed");
        if(gStaffFailures[playerid]>=3){
            gStaffLock[playerid]=gettime()+60;
            gStaffFailures[playerid]=0;
        }
        SendClientMessage(playerid,COLOR_INFO,"Неверный административный пароль. Права не активированы.");
    }
    return 1;
}
stock BVStaff_NewDialog(playerid,action,target=0) {
    gStaffSerial[playerid]=(gStaffSerial[playerid]+1)%400;
    gStaffDialog[playerid]=3400+gStaffSerial[playerid];
    gStaffAction[playerid]=action;
    gStaffTarget[playerid]=target;
    return gStaffDialog[playerid];
}
stock BVStaff_Menu(playerid) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_INFO))return;
    ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,1),DIALOG_STYLE_LIST,"Администрирование","Обращения игроков\nИгроки онлайн\nОрганизации и заявки\nВыйти из админ-сессии\nСправка по правам","Выбрать","Закрыть");
}
stock BVStaff_Queue(playerid) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_REPORT))return;
    new body[1400]="Номер\tАккаунт\tСтатус\n",row[100],n=0;
    for(new i=0;i<20;i++)gStaffRows[playerid][i]=0;
    new DBResult:r=BVDB_Query(gDatabase,"SELECT r.id,r.account_id,COALESCE(w.assignee,0) AS assignee FROM reports r LEFT JOIN report_work w ON w.report_id=r.id WHERE r.status='open' ORDER BY r.id LIMIT 20");
    if(!r)return;
    new rows=BVDB_Rows(r);
    for(new i=0;i<rows;i++){
        gStaffRows[playerid][n++]=BVDB_Int(r,"id");
        new assignee=BVDB_Int(r,"assignee");
        format(row,sizeof row,"#%d\t#%d\t%s\n",BVDB_Int(r,"id"),BVDB_Int(r,"account_id"),assignee==0 ? "Свободно":assignee==gA[playerid][aID] ? "Ваше":"Занято");
        strcat(body,row,sizeof body);
        BVDB_Next(r);
    }
    BVDB_Free(r);
    if(!n){
        SendClientMessage(playerid,COLOR_INFO,"Открытых обращений нет.");
        return;
    }
    ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,2),DIALOG_STYLE_TABLIST_HEADERS,"Обращения · первые 20",body,"Взять","Назад");
}
stock bool:BVStaff_Claim(playerid,reportid) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_REPORT) || reportid<1 || !BV_Begin())return false;
    new query[400],changed;
    format(query,sizeof query,"INSERT OR IGNORE INTO report_work(report_id) SELECT id FROM reports WHERE id=%d AND status='open'",reportid);
    if(!BV_SQL(query)){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"UPDATE report_work SET assignee=%d WHERE report_id=%d AND (assignee IS NULL OR assignee=%d) AND EXISTS(SELECT 1 FROM reports WHERE id=%d AND status='open')",gA[playerid][aID],reportid,gA[playerid][aID],reportid);
    new detail[40];
    format(detail,sizeof detail,"report:%d",reportid);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(gA[playerid][aID],"report_claimed",detail) || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    return true;
}
stock BVStaff_OpenReport(playerid,reportid) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_REPORT))return;
    new query[240],hex[401],text[201],body[700];
    format(query,sizeof query,"SELECT r.body_hex,r.account_id FROM reports r JOIN report_work w ON w.report_id=r.id WHERE r.id=%d AND r.status='open' AND w.assignee=%d",reportid,gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return;
    if(BVDB_Rows(r)!=1){
        BVDB_Free(r);
        return;
    }
    BVDB_String(r,"body_hex",hex,sizeof hex);
    new owner=BVDB_Int(r,"account_id");
    BVDB_Free(r);
    if(!BV_Unhex(hex,text,sizeof text))return;
    format(body,sizeof body,"Обращение #%d от аккаунта #%d\n\n%s\n\nОтвет сохраняется вместе с закрытием обращения.",reportid,owner,text);
    ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,3,reportid),DIALOG_STYLE_MSGBOX,"Обращение игрока",body,"Ответить","Назад");
}
stock bool:BVStaff_Reply(playerid,reportid,const text[]) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_REPORT) || strlen(text)<5 || strlen(text)>200)return false;
    for(new i=0;text[i];i++)if(text[i]<32 || text[i]>255)return false;
    new hex[401],query[800],changed,owner;
    if(!BV_Hex(text,hex,sizeof hex) || !BV_Begin())return false;
    format(query,sizeof query,"SELECT account_id AS value FROM reports WHERE id=%d AND status='open'",reportid);
    if(!BV_Int(query,owner)){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"UPDATE report_work SET reply_hex='%s',replied_at=%d,closed_at=%d WHERE report_id=%d AND assignee=%d AND closed_at IS NULL",hex,gettime(),gettime(),reportid,gA[playerid][aID]);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"UPDATE reports SET status='closed' WHERE id=%d AND status='open'",reportid);
    new detail[40];
    format(detail,sizeof detail,"report:%d",reportid);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(gA[playerid][aID],"report_answered",detail) || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    new target=BV2_Online(owner);
    if(target!=INVALID_PLAYER_ID){
        format(query,sizeof query,"По обращению #%d получен ответ. Откройте /myreport, чтобы прочитать его полностью.",reportid);
        SendClientMessage(target,COLOR_INFO,query);
    }
    return true;
}
stock BVStaff_Players(playerid) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_INFO))return;
    new body[1500]="Онлайн ID\tИмя\tАккаунт\n",row[100],name[25],n=0;
    for(new i=0;i<20;i++)gStaffRows[playerid][i]=0;
    for(new id=0;id<MAX_PLAYERS && n<20;id++)if(IsPlayerConnected(id) && BVAuth_Logged(id)){
        gStaffRows[playerid][n++]=gA[id][aID];
        BVName_GetDisplay(id,name,sizeof name);
        format(row,sizeof row,"%d\t%s\t#%d\n",id,name,gA[id][aID]);
        strcat(body,row,sizeof body);
    }
    ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,4),DIALOG_STYLE_TABLIST_HEADERS,"Игроки · первые 20",body,"Информация","Назад");
}
stock bool:BVStaff_KickAllowed(playerid,target) {
    return target!=playerid && target>=0 && target<MAX_PLAYERS && IsPlayerConnected(target) && BVAuth_Logged(target) && BVStaff_Allowed(playerid,BV_STAFF_KICK) && BVStaff_Role(gA[target][aID])<BVStaff_Role(gA[playerid][aID]);
}
stock BVStaff_OrgSummary(playerid) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_ORG)){SendClientMessage(playerid,COLOR_INFO,"Нужно право управления организациями.");return;}
    new body[700],query[200],line[140],members,leader,applications;
    for(new org=1;org<=3;org++){
        format(query,sizeof query,"SELECT count(*) AS value FROM organisation_members WHERE org_id=%d",org);if(!BV_Int(query,members))return;
        format(query,sizeof query,"SELECT COALESCE(max(account_id),0) AS value FROM organisation_members WHERE org_id=%d AND rank=6",org);if(!BV_Int(query,leader))return;
        format(query,sizeof query,"SELECT count(*) AS value FROM organisation_applications WHERE org_id=%d",org);if(!BV_Int(query,applications))return;
        format(line,sizeof line,"Организация #%d · сотрудников %d · лидер аккаунт #%d · заявок %d\n",org,members,leader,applications);strcat(body,line,sizeof body);
    }
    strcat(body,"\n1 — Правительство, 2 — Полиция, 3 — Больница.\nЛидер назначается владельцем через консоль: orgleader ACCOUNT_ID ORG_ID.",sizeof body);
    ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Организации",body,"Закрыть","");
}
stock bool:BVStaff_Grant(accountid,role,issuer=0) {
    if(accountid<1 || role<0 || role>6 || !BV_Begin())return false;
    new query[400],exists;
    format(query,sizeof query,"SELECT count(*) AS value FROM accounts WHERE id=%d",accountid);
    if(!BV_Int(query,exists) || exists!=1){
        BV_Rollback();
        return false;
    }
    if(issuer>0){
        if(BVStaff_Role(issuer)!=6){BV_Rollback();return false;}
        if(role<6 && BVStaff_Role(accountid)==6){
            new owners;
            if(!BV_Int("SELECT count(*) AS value FROM staff_credentials WHERE role=6",owners) || owners<=1){BV_Rollback();return false;}
        }
    }
    format(query,sizeof query,"INSERT OR IGNORE INTO staff_credentials(account_id,role,granted_at) VALUES(%d,%d,%d)",accountid,role,gettime());
    if(!BV_SQL(query)){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"UPDATE staff_credentials SET role=%d,granted_at=%d WHERE account_id=%d",role,gettime(),accountid);
    new detail[80];
    format(detail,sizeof detail,"issuer:%d target:%d role:%d",issuer,accountid,role);
    if(!BV_SQL(query) || !BV_Audit(accountid,issuer>0 ? "staff_grant_owner":"staff_grant_console",detail) || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    new online=BV2_Online(accountid);
    if(online!=INVALID_PLAYER_ID)BVStaff_Close(online);
    return true;
}
// First owner is assigned only with an installation-specific secret file.
// The private code is never included in Git or public CI artifacts.
stock BVStaff_LoadOwnerCode() {
    for(new i=0;i<49;i++)gOwnerCode[i]=0;
    new owners=0,used=0;
    if(!BV_Int("SELECT count(*) AS value FROM staff_credentials WHERE role=6",owners) || owners>0 ||
       !BV_Int("SELECT count(*) AS value FROM server_security WHERE name='owner_bootstrap'",used) || used>0)return;
    new File:f=fopen(BV_OWNER_KEY_PATH,io_read);if(!f)return;
    new line[130];fread(f,line,sizeof line);fclose(f);
    new n=strlen(line);while(n>0 && (line[n-1]=='\r' || line[n-1]=='\n'))line[--n]=0;
    if(n!=48)return;
    for(new i=0;i<n;i++)if(BV_Nibble(line[i])<0)return;
    format(gOwnerCode,sizeof gOwnerCode,"%s",line);
    for(new i=0;i<sizeof line;i++)line[i]=0;
}
stock bool:BVStaff_ClaimOwner(playerid,const code[]) {
    if(!BVAuth_Logged(playerid) || strlen(code)!=48 || !gOwnerCode[0])return false;
    new difference=0;for(new i=0;i<48;i++)difference|=code[i]^gOwnerCode[i];if(difference!=0 || !BV_Begin())return false;
    new owners,used,query[400],account=gA[playerid][aID];
    if(!BV_Int("SELECT count(*) AS value FROM staff_credentials WHERE role=6",owners) || owners>0 ||
       !BV_Int("SELECT count(*) AS value FROM server_security WHERE name='owner_bootstrap'",used) || used>0){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT OR IGNORE INTO staff_credentials(account_id,role,granted_at) VALUES(%d,6,%d)",account,gettime());
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE staff_credentials SET role=6,granted_at=%d WHERE account_id=%d",gettime(),account);
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO server_security(name,value,at) VALUES('owner_bootstrap',%d,%d)",account,gettime());
    if(!BV_SQL(query) || !BV_Audit(account,"owner_bootstrap_claimed") || !BV_Commit()){BV_Rollback();return false;}
    for(new i=0;i<49;i++)gOwnerCode[i]=0;
    fremove(BV_OWNER_KEY_PATH);BVStaff_Close(playerid);return true;
}
stock BVStaff_OwnerPrompt(playerid) {
    if(!BVAuth_Logged(playerid) || !gOwnerCode[0]){SendClientMessage(playerid,COLOR_INFO,"Первичное назначение владельца недоступно.");return;}
    gOwnerPrompt[playerid]=true;gOwnerAccount[playerid]=gA[playerid][aID];gOwnerEpoch[playerid]=gAuthEpoch[playerid];
    ShowPlayerDialog(playerid,BV_D_OWNER_CODE,DIALOG_STYLE_PASSWORD,"Владелец сервера","Введите одноразовый код из owner-bootstrap.key, установленный владельцем в scriptfiles. После назначения задайте отдельный админ-пароль через /alogin.","Подтвердить","Отмена");
}
// Current active gta.dat placements and actual building geometry, not retired empire IPLs.
// See research/stage5-gps-validation.json; chosen exterior approaches, not recovered server doors.
enum BV_SITE {
    sName[48],sCategory,sOrg,Float:sX,Float:sY,Float:sZ,Float:sIX,Float:sIY,Float:sIZ,sInterior
}
static gSites[][BV_SITE]={
    {
        "Госдума · Правительство",0,1,607.5,2000.0,14.2,-0.70,499.30,1001.05,5
    }
    ,
    {
        "МВД · Полиция",1,2,-710.0,2224.0,29.05,247.30,-0.70,1001.027,6
    }
    ,
    {
        "Медцентр · Больница",1,3,380.0,1515.0,4.079,-0.70,249.30,1501.05,6
    }
    ,
    {
        "Остановка у вокзала",2,0,212.27,2854.0,4.198,0.0,0.0,0.0,0
    }
    ,
    {
        "Железнодорожный вокзал",2,0,242.0,2897.0,4.05,0.0,0.0,0.0,0
    }
    ,
    {
        "Упаковщик · у вокзала",3,0,215.0,2854.0,4.198,0.0,0.0,0.0,0
    }
    ,
    {
        "ГИБДД",4,0,-335.0,1842.0,4.05,0.0,0.0,0.0,0
    }
    ,
    {
        "Автосалон",4,0,-32.0,2717.0,4.05,0.0,0.0,0.0,0
    }
}
;
new gSitePickups[3][2];
stock BV2_SendPlaces(playerid,bool:open=false) {
    if(!gNativeUI[playerid])return;
    new line[145],hex[97],token=++gNativeRequest[playerid];
    format(line,sizeof line,"~BVU2~NB|%d|%d",token,sizeof gSites+BVMarker_Count());
    SendClientMessage(playerid,0xFFFFFFFF,line);
    for(new i=0;i<sizeof gSites;i++){
        BV_Hex(gSites[i][sName],hex,sizeof hex);
        format(line,sizeof line,"~BVU2~N|%d|%d|%d|%.3f|%.3f|%.3f|%s",token,i+1,gSites[i][sCategory],gSites[i][sX],gSites[i][sY],gSites[i][sZ],hex);
        SendClientMessage(playerid,0xFFFFFFFF,line);
    }
    BVMarker_SendPlaces(playerid,token);
    format(line,sizeof line,"~BVU2~NE|%d|%d",token,open ? 1:0);
    SendClientMessage(playerid,0xFFFFFFFF,line);
}
stock BV2_Inventory(playerid) {BV2_InventorySnapshot(playerid,true);return 1;}
stock BV2_InventorySnapshot(playerid,bool:open) {
    if(!BVAuth_Logged(playerid) || !gNativeUI[playerid])return;
    new query[180];
    format(query,sizeof query,"SELECT item_id,qty FROM inventory WHERE account_id=%d ORDER BY item_id",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return;
    new count=BVDB_Rows(r);
    if(count>BV_INVENTORY_SLOTS){
        BVDB_Free(r);
        SendClientMessage(playerid,COLOR_INFO,"Инвентарь не может быть отображён: требуется проверка данных.");
        return;
    }
    gInvToken[playerid]++;
    if(gInvToken[playerid]<=0)gInvToken[playerid]=1;
    gInvIssued[playerid]=gettime();
    new token=gInvToken[playerid],line[145],name[48],hex[97];
    format(line,sizeof line,"~BVU2~B|%d|%d|%d|%d",token,BV_INVENTORY_SLOTS,count,open ? 1:0);
    SendClientMessage(playerid,0xFFFFFFFF,line);
    for(new i=0;i<count;i++){
        new item=BVDB_Int(r,"item_id"),qty=BVDB_Int(r,"qty");
        BVStage_ItemName(item,name,sizeof name);
        BV_Hex(name,hex,sizeof hex);
        format(line,sizeof line,"~BVU2~I|%d|%d|%d|%d|%s",token,i,item,qty,hex);
        SendClientMessage(playerid,0xFFFFFFFF,line);
        BVDB_Next(r);
    }
    BVDB_Free(r);
    format(line,sizeof line,"~BVU2~E|%d",token);
    SendClientMessage(playerid,0xFFFFFFFF,line);
}
stock bool:BV2_UseItem(playerid,token,item) {
    new age=gettime()-gInvIssued[playerid];
    if(!BVAuth_Logged(playerid) || !gNativeUI[playerid] || token!=gInvToken[playerid] || token<1 || age<0 || age>120 ||
       (item!=BV_ITEM_BREAD && item!=BV_ITEM_SIM && item!=BV_ITEM_PHONE) || !gSpawned[playerid])return false;
    gInvToken[playerid]++;
    if(item==BV_ITEM_BREAD)return BVStage_UseBread(playerid);
    return BVPhone_Use(playerid,item)!=0;
}
stock bool:BVStaff_Teleport(playerid,id) {
    if(!BVStaff_Allowed(playerid,BV_STAFF_TELEPORT) || id<1 || id>sizeof gSites || !gSpawned[playerid] || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT || gA[playerid][aHealth]<=0.0)return false;
    new run=BVStage_ActiveRun(gA[playerid][aID]);if(run>0 && !BVStage_Cancel(playerid,run))return false;
    if(!BVJobs_Stop(playerid))return false;
    new detail[40];format(detail,sizeof detail,"site:%d",id);if(!BV_Audit(gA[playerid][aID],"staff_teleport",detail))return false;
    new site=id-1;gOrgDuty[playerid]=false;BVChat_SetWork(playerid,0);
    SetPlayerInterior(playerid,0);SetPlayerVirtualWorld(playerid,0);SetPlayerPos(playerid,gSites[site][sX],gSites[site][sY],gSites[site][sZ]);SetCameraBehindPlayer(playerid);
    BVAuth_Capture(playerid);BVAuth_Save(playerid);return true;
}
stock BVWorld_Init(){
    for(new i=0;i<3;i++){
        gSitePickups[i][0]=CreatePickup(1318,1,gSites[i][sX],gSites[i][sY],gSites[i][sZ],0);
        gSitePickups[i][1]=CreatePickup(1318,1,gSites[i][sIX],gSites[i][sIY],gSites[i][sIZ],101+i);
    }
    gWorldPickupsReady=true;return 1;
}
stock bool:BVWorld_Near(playerid,site,bool:inside=false) {
    if(site<0 || site>=3 || !BVAuth_Logged(playerid) || !gSpawned[playerid] || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT)return false;
    if(inside)return GetPlayerInterior(playerid)==gSites[site][sInterior] && GetPlayerVirtualWorld(playerid)==101+site && IsPlayerInRangeOfPoint(playerid,3.5,gSites[site][sIX],gSites[site][sIY],gSites[site][sIZ]);
    return GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0 && IsPlayerInRangeOfPoint(playerid,3.5,gSites[site][sX],gSites[site][sY],gSites[site][sZ]);
}
stock BVWorld_Entrance(playerid,site) {
    new bool:inside=BVWorld_Near(playerid,site,true);
    if(!inside && !BVWorld_Near(playerid,site))return;
    gWorldSelection[playerid]=site+1;
    ShowPlayerDialog(playerid,BV_D_WORLD,DIALOG_STYLE_LIST,gSites[site][sName],inside ? "Выйти на улицу\nОрганизация":"Войти в приёмную\nОрганизация","Выбрать","Закрыть");
}
stock bool:BVWorld_Move(playerid,site) {
    if(gettime()-gWorldLast[playerid]<2)return false;
    new bool:inside=BVWorld_Near(playerid,site,true);
    if(!inside && !BVWorld_Near(playerid,site))return false;
    new detail[40];
    format(detail,sizeof detail,"site:%d inside:%d",site+1,inside ? 0:1);
    if(!BV_Audit(gA[playerid][aID],"entrance_used",detail))return false;
    gWorldLast[playerid]=gettime();
    new run=BVStage_ActiveRun(gA[playerid][aID]);
    if(run>0 && !BVStage_Cancel(playerid,run))return false;
    if(!BVJobs_Stop(playerid))return false;
    SetPlayerInterior(playerid,inside ? 0:gSites[site][sInterior]);
    SetPlayerVirtualWorld(playerid,inside ? 0:101+site);
    SetPlayerPos(playerid,inside ? gSites[site][sX]:gSites[site][sIX],inside ? gSites[site][sY]:gSites[site][sIY],inside ? gSites[site][sZ]:gSites[site][sIZ]);
    SetCameraBehindPlayer(playerid);
    BVAuth_Capture(playerid);
    BVAuth_Save(playerid);
    return true;
}
stock BVOrg_Get(accountid,&org,&rank) {
    org=0;
    rank=0;
    new query[160];
    format(query,sizeof query,"SELECT org_id,rank FROM organisation_members WHERE account_id=%d",accountid);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return 0;
    if(BVDB_Rows(r)==1){
        org=BVDB_Int(r,"org_id");
        rank=BVDB_Int(r,"rank");
    }
    BVDB_Free(r);
    return org;
}
stock BVOrg_Menu(playerid) {
    new org,rank;
    BVOrg_Get(gA[playerid][aID],org,rank);
    new body[500];
    if(org>0){
        format(body,sizeof body,"%s · ранг %d\nСлужба: %s\n\n/duty — начать или завершить службу\n/r текст — радио организации\n/orgapps — заявки (для лидера)\n/orgleave — выход с подтверждением",gSites[org-1][sName],rank,gOrgDuty[playerid] ? "Начата":"Не начата");
        ShowPlayerDialog(playerid,BVStage_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Организация",body,"Закрыть","");
    }
    else{
        ShowPlayerDialog(playerid,BV_D_ORG,DIALOG_STYLE_LIST,"Заявка в организацию","Правительство\nПолиция\nБольница","Подать заявку","Закрыть");
    }
}
stock bool:BVOrg_Apply(playerid,org) {
    new current,rank;
    BVOrg_Get(gA[playerid][aID],current,rank);
    if(org<1 || org>3 || current>0 || !BV_Begin())return false;
    new query[250];
    format(query,sizeof query,"INSERT OR IGNORE INTO organisation_applications(account_id,org_id,created_at) VALUES(%d,%d,%d)",gA[playerid][aID],org,gettime());
    new changes;
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 || !BV_Audit(gA[playerid][aID],"org_application") || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    SendClientMessage(playerid,COLOR_INFO,"Заявка сохранена. Приём выполняет лидер организации, автоматической выдачи прав нет.");
    return true;
}
stock bool:BVOrg_SetLeader(accountid,org,issuer=0) {
    if(issuer>0){new staff=BV2_Online(issuer);if(staff==INVALID_PLAYER_ID || !BVStaff_Level(staff,5))return false;}
    if(org<1 || org>3 || !BV_Begin())return false;
    new query[300],exists;
    format(query,sizeof query,"SELECT count(*) AS value FROM accounts WHERE id=%d",accountid);
    if(!BV_Int(query,exists) || exists!=1){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"UPDATE organisation_members SET rank=5 WHERE org_id=%d AND rank=6",org);
    if(!BV_SQL(query)){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"INSERT OR IGNORE INTO organisation_members(account_id,org_id,rank,joined_at) VALUES(%d,%d,6,%d)",accountid,org,gettime());
    if(!BV_SQL(query)){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"UPDATE organisation_members SET org_id=%d,rank=6 WHERE account_id=%d",org,accountid);
    new detail[100];format(detail,sizeof detail,"issuer:%d target:%d organisation:%d",issuer,accountid,org);
    if(!BV_SQL(query) || !BV_Audit(accountid,issuer>0 ? "org_leader_admin":"org_leader_console",detail) || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    new id=BV2_Online(accountid);
    if(id!=INVALID_PLAYER_ID){gOrgDuty[id]=false;BVChat_SetWork(id,0);SendClientMessage(id,COLOR_INFO,"Вы назначены лидером организации. /org — управление организацией.");}
    for(new target=0;target<MAX_PLAYERS;target++)if(IsPlayerConnected(target) && BVAuth_Logged(target)){
        new other,rank;BVOrg_Get(gA[target][aID],other,rank);
        if(other==org){gOrgDuty[target]=false;BVChat_SetWork(target,0);}
    }
    return true;
}
stock BVOrg_Applications(playerid) {
    new org,rank;
    BVOrg_Get(gA[playerid][aID],org,rank);
    if(org<1 || rank!=6){
        SendClientMessage(playerid,COLOR_INFO,"Список заявок доступен лидеру своей организации.");
        return;
    }
    new query[250],body[1200]="Аккаунт\tЗаявка\n",row[80],n=0;
    for(new i=0;i<20;i++)gStaffRows[playerid][i]=0;
    format(query,sizeof query,"SELECT account_id FROM organisation_applications WHERE org_id=%d ORDER BY created_at LIMIT 20",org);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r)return;
    new rows=BVDB_Rows(r);
    for(new i=0;i<rows;i++){
        new id=BVDB_Int(r,"account_id");
        gStaffRows[playerid][n++]=id;
        format(row,sizeof row,"#%d\tПринять в организацию\n",id);
        strcat(body,row,sizeof body);
        BVDB_Next(r);
    }
    BVDB_Free(r);
    if(!n){
        SendClientMessage(playerid,COLOR_INFO,"Заявок нет.");
        return;
    }
    ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,7,org),DIALOG_STYLE_TABLIST_HEADERS,"Заявки в вашу организацию",body,"Принять","Закрыть");
}
stock bool:BVOrg_Accept(playerid,accountid,org) {
    new own,rank;
    BVOrg_Get(gA[playerid][aID],own,rank);
    if(org!=own || rank!=6 || !BVAuth_Logged(playerid) || !BV_Begin())return false;
    new query[350],changed;
    format(query,sizeof query,"INSERT OR IGNORE INTO organisation_members(account_id,org_id,rank,joined_at) SELECT account_id,org_id,1,%d FROM organisation_applications WHERE account_id=%d AND org_id=%d",gettime(),accountid,org);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){
        BV_Rollback();
        return false;
    }
    format(query,sizeof query,"DELETE FROM organisation_applications WHERE account_id=%d AND org_id=%d",accountid,org);
    new detail[80];
    format(detail,sizeof detail,"target:%d org:%d",accountid,org);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"org_accepted",detail) || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    return true;
}
stock bool:BVOrg_Leave(playerid) {
    new org,rank;
    BVOrg_Get(gA[playerid][aID],org,rank);
    if(!org || rank==6){
        SendClientMessage(playerid,COLOR_INFO,"Лидер передаёт полномочия через владельца сервера перед выходом.");
        return false;
    }
    if(!BV_Begin())return false;
    new query[200];
    format(query,sizeof query,"DELETE FROM organisation_members WHERE account_id=%d AND rank<6",gA[playerid][aID]);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"org_left") || !BV_Commit()){
        BV_Rollback();
        return false;
    }
    gOrgDuty[playerid]=false;
    BVChat_SetWork(playerid,0);
    return true;
}
forward bool:BV2_ApplyGPS(playerid,id);
stock BV2_CheckGPS(playerid) {
    new id=gGPSNext[playerid];
    if(id<=0 || GetPlayerInterior(playerid)!=0 || GetPlayerVirtualWorld(playerid)!=0)return 1;
    new Float:x,Float:y,Float:z,label[48];
    if(id<=sizeof gSites){x=gSites[id-1][sX];y=gSites[id-1][sY];z=gSites[id-1][sZ];}
    else if(!BVMarker_Destination(id,label,sizeof label,x,y,z)){
        BV2_GPS(playerid,0);return 1;
    }
    if(IsPlayerInRangeOfPoint(playerid,6.0,x,y,z)){
        BVQuest_Arrived(playerid,id);
        BV2_ApplyGPS(playerid,0);SendClientMessage(playerid,COLOR_INFO,"Вы прибыли к цели GPS.");
    }
    return 1;
}
stock bool:BV2_ApplyGPS(playerid,id) {
    if(id<0)return false;
    if(id==0){
        gGPSNext[playerid]=0;DisablePlayerCheckpoint(playerid);
        if(gNativeUI[playerid])SendClientMessage(playerid,0xFFFFFFFF,"~BVU2~W|0");
        return true;
    }
    if(GetPlayerInterior(playerid)!=0 || GetPlayerVirtualWorld(playerid)!=0){
        SendClientMessage(playerid,COLOR_INFO,"Для навигации выйдите на улицу.");
        return false;
    }
    new Float:x,Float:y,Float:z,label[48];
    if(id<=sizeof gSites){
        new site=id-1;x=gSites[site][sX];y=gSites[site][sY];z=gSites[site][sZ];
        format(label,sizeof label,"%s",gSites[site][sName]);
    }else if(!BVMarker_Destination(id,label,sizeof label,x,y,z)){
        SendClientMessage(playerid,COLOR_INFO,"Эта метка GPS не опубликована или не существует.");return false;
    }
    SetPlayerCheckpoint(playerid,x,y,z,4.0);gGPSNext[playerid]=id;
    new line[145];
    format(line,sizeof line,"GPS: %s. Метка установлена; это навигация к точке, не автоматический маршрут по дорогам.",label);
    SendClientMessage(playerid,COLOR_INFO,line);
    if(gNativeUI[playerid]){
        // A typed dynamic ID may be used before the client has received the place.
        if(id>sizeof gSites)BV2_SendPlaces(playerid);
        format(line,sizeof line,"~BVU2~W|%d",id);SendClientMessage(playerid,0xFFFFFFFF,line);
    }
    return true;
}
stock BV2_GPS(playerid,id) {
    if(BV2_ApplyGPS(playerid,id)){
        gGPSJobRun[playerid]=0;gGPSManual[playerid]=true;
    }
}
stock BV2_ExtraChat(playerid,mode,const input[]) {
    if(BVMod_Muted(playerid))return;
    if(!BVAuth_Logged(playerid) || !gEntered[playerid])return;
    new n=strlen(input);
    if(n<1 || n>100)return;
    new text[101];
    for(new i=0;i<n;i++){
        if(input[i]<32)return;
        text[i]=input[i]=='{' ? '(':input[i]=='}' ? ')':input[i];
    }
    new tick=GetTickCount();
    if(gChatLast[playerid] && tick-gChatLast[playerid]<1000)return;
    gChatLast[playerid]=tick;
    new name[25],line[145],org,rank;
    BVName_GetDisplay(playerid,name,sizeof name);
    if(mode==3){
        BVOrg_Get(gA[playerid][aID],org,rank);
        if(!org || !gOrgDuty[playerid]){
            SendClientMessage(playerid,COLOR_INFO,"Радио доступно сотрудникам своей организации на службе.");
            return;
        }
    }
    if(mode==0)format(line,sizeof line,"%s[%d] кричит: %s",name,playerid,text);
    else if(mode==1)format(line,sizeof line,"* %s %s",name,text);
    else if(mode==2)format(line,sizeof line,"* %s (( %s[%d] ))",text,name,playerid);
    else format(line,sizeof line,"[Рация] %s[%d]: %s",name,playerid,text);
    new Float:x,Float:y,Float:z;
    GetPlayerPos(playerid,x,y,z);
    for(new target=0;target<MAX_PLAYERS;target++)if(IsPlayerConnected(target) && BVAuth_Logged(target)){
        if(mode==3){
            new other,otherRank;
            BVOrg_Get(gA[target][aID],other,otherRank);
            if(other!=org || !gOrgDuty[target])continue;
        }
        else if(GetPlayerInterior(target)!=GetPlayerInterior(playerid) || GetPlayerVirtualWorld(target)!=GetPlayerVirtualWorld(playerid) || !IsPlayerInRangeOfPoint(target,mode==0 ? 40.0:20.0,x,y,z))continue;
        SendClientMessage(target,mode==1 || mode==2 ? 0xD9B3FFFF:0xFFFFFFFF,line);
    }
}
stock bool:BV2_SpawnPreference(account,&site) {
    new query[235];
    format(query,sizeof query,"SELECT COALESCE((SELECT site_id FROM account_spawn WHERE account_id=%d),0) AS value",account);
    if(!BV_Int(query,site))return false;
    if(site!=4 && site!=5)site=0;
    return true;
}
stock BV2_SpawnMenu(playerid,bool:help=false) {
    gSpawnPref[playerid][spDialog]=0;
    if(!BVAuth_Logged(playerid) || !gEntered[playerid] || gA[playerid][aID]<=0 || gA[playerid][aSession]<=0)return;
    new site,body[300];
    if(!help && !BV2_SpawnPreference(gA[playerid][aID],site)){
        SendClientMessage(playerid,COLOR_INFO,"Не удалось прочитать точку возрождения. Попробуйте позже.");
        return;
    }
    gSpawnPrefSerial[playerid]=(gSpawnPrefSerial[playerid]+1)%BV_SPAWN_DIALOG_COUNT;
    new dialog=BV_SPAWN_DIALOG_BASE+gSpawnPrefSerial[playerid];
    gSpawnPref[playerid][spDialog]=dialog;gSpawnPref[playerid][spAccount]=gA[playerid][aID];
    gSpawnPref[playerid][spSession]=gA[playerid][aSession];gSpawnPref[playerid][spEpoch]=gAuthEpoch[playerid];
    gSpawnPref[playerid][spIssued]=gettime();gSpawnPref[playerid][spHelp]=_:help;
    if(help){
        ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_MSGBOX,"Возрождение и вход",
            "Точка используется только при следующем возрождении после смерти.\nПри обычном входе восстанавливается последнее сохранённое место.\nВыбор не перемещает персонажа сейчас.","Назад","Закрыть");
        return;
    }
    new status[33];
    format(status,sizeof status,"%s",site==4 ? "Выбрано":site==0 ? "По умолчанию":"Доступно");
    format(body,sizeof body,"Точка\tСтатус\n%s\t%s\n%s\t%s\nКак работает выбор\tСправка",gSites[3][sName],status,gSites[4][sName],site==5 ? "Выбрано":"Доступно");
    ShowPlayerDialog(playerid,dialog,DIALOG_STYLE_TABLIST_HEADERS,"Возрождение после смерти",body,"Выбрать","Закрыть");
}
stock bool:BV2_SpawnSave(playerid,site) {
    if(!BVAuth_Logged(playerid) || !gEntered[playerid] || (site!=4 && site!=5) || !BV_Begin())return false;
    new account=gA[playerid][aID],current,query[240],detail[30];
    if(!BV2_SpawnPreference(account,current)){BV_Rollback();return false;}
    if(current==site){BV_Rollback();return true;}
    format(query,sizeof query,"INSERT INTO account_spawn(account_id,site_id) VALUES(%d,%d) ON CONFLICT(account_id) DO UPDATE SET site_id=excluded.site_id",account,site);
    format(detail,sizeof detail,"site:%d",site);
    if(!BV_SQL(query) || !BV_Audit(account,"spawn_selected",detail) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock BV2_SpawnReply(playerid,dialogid,response,listitem) {
    if(dialogid<BV_SPAWN_DIALOG_BASE || dialogid>=BV_SPAWN_DIALOG_BASE+BV_SPAWN_DIALOG_COUNT)return 0;
    if(dialogid!=gSpawnPref[playerid][spDialog])return 1;
    gSpawnPref[playerid][spDialog]=0;
    new age=gettime()-gSpawnPref[playerid][spIssued];
    if(!response || !BVAuth_Logged(playerid) || !gEntered[playerid] || age<0 || age>=60 ||
       gSpawnPref[playerid][spAccount]!=gA[playerid][aID] || gSpawnPref[playerid][spSession]!=gA[playerid][aSession] ||
       gSpawnPref[playerid][spEpoch]!=gAuthEpoch[playerid])return 1;
    if(gSpawnPref[playerid][spHelp])BV2_SpawnMenu(playerid);
    else if(listitem==2)BV2_SpawnMenu(playerid,true);
    else if(listitem==0 || listitem==1){
        if(BV2_SpawnSave(playerid,listitem+4)){
            SendClientMessage(playerid,COLOR_INFO,"Точка сохранена для возрождения. Текущее место не изменилось.");BV2_SpawnMenu(playerid);
        }else SendClientMessage(playerid,COLOR_INFO,"Не удалось сохранить точку. Выбор не изменился.");
    }
    return 1;
}

stock BV2_Dialog(playerid,dialogid,response,listitem,const input[]) {
    if(dialogid==BV_D_OWNER_CODE){
        new allowed=gOwnerPrompt[playerid] && gOwnerAccount[playerid]==gA[playerid][aID] && gOwnerEpoch[playerid]==gAuthEpoch[playerid];
        gOwnerPrompt[playerid]=false;if(!allowed || !response || !BVAuth_Logged(playerid))return 1;
        if(!BVAuth_Rate(playerid)){SendClientMessage(playerid,COLOR_INFO,"Подождите перед повторной попыткой.");return 1;}
        if(BVStaff_ClaimOwner(playerid,input))SendClientMessage(playerid,COLOR_INFO,"Назначен уровень администратора6. Через несколько секунд введите /alogin и задайте отдельный пароль.");
        else SendClientMessage(playerid,COLOR_INFO,"Код не принят или первичное назначение уже выполнено.");
        return 1;
    }
    if(dialogid>=BV_D_STAFF_LOGIN && dialogid<=BV_D_STAFF_CONFIRM){
        if(!BVAuth_Logged(playerid) || !gStaffPhase[playerid])return 1;
        if(!response){
            BVStaff_Close(playerid);
            return 1;
        }
        if(BVStaff_Role(gA[playerid][aID])<1){
            BVStaff_Close(playerid);
            return 1;
        }
        new encoded[65];
        if(!BVAuth_Password(input,encoded,sizeof encoded)){
            SendClientMessage(playerid,COLOR_INFO,"Админ-пароль: 8–32 символа. Откройте /alogin ещё раз.");
            BVStaff_Close(playerid);
            return 1;
        }
        if(dialogid==BV_D_STAFF_NEW && gStaffPhase[playerid]==1){
            format(gStaffPending[playerid],65,"%s",encoded);
            gStaffPhase[playerid]=2;
            ShowPlayerDialog(playerid,BV_D_STAFF_CONFIRM,DIALOG_STYLE_PASSWORD,"Подтверждение админ-пароля","Повторите отдельный административный пароль.","Сохранить","Отмена");
        }
        else if(dialogid==BV_D_STAFF_CONFIRM && gStaffPhase[playerid]==2){
            if(strcmp(encoded,gStaffPending[playerid])){
                BVStaff_Close(playerid);
                SendClientMessage(playerid,COLOR_INFO,"Пароли не совпали. Повторите /alogin.");
                return 1;
            }
            BVStaff_Wipe(playerid);
            gStaffPhase[playerid]=3;
            if(!bcrypt_hash(playerid,"BVStaff_Hashed",encoded,BV_BCRYPT_COST,"dd",gStaffEpoch[playerid],gA[playerid][aID]))BVStaff_Close(playerid);
        }
        else if(dialogid==BV_D_STAFF_LOGIN && gStaffPhase[playerid]==4){
            gStaffPhase[playerid]=5;
            if(!bcrypt_verify(playerid,"BVStaff_Verified",encoded,gStaffHash[playerid],"dd",gStaffEpoch[playerid],gA[playerid][aID]))BVStaff_Close(playerid);
        }
        for(new i=0;i<65;i++)encoded[i]=0;
        return 1;
    }
    if(!BVAuth_Logged(playerid))return 0;
    if(dialogid==BV_D_STAFF_REPLY){
        new reportid=gStaffReply[playerid];
        gStaffReply[playerid]=0;
        if(response && reportid>0){
            SendClientMessage(playerid,COLOR_INFO,BVStaff_Reply(playerid,reportid,input) ? "Ответ сохранён, обращение закрыто.":"Ответ не отправлен: проверьте права, назначение и длину (5–200).");
        }
        return 1;
    }
    if(dialogid==BV_D_WORLD){
        new site=gWorldSelection[playerid]-1;
        gWorldSelection[playerid]=0;
        if(response && site>=0 && site<3 && (BVWorld_Near(playerid,site) || BVWorld_Near(playerid,site,true))){
            if(listitem==0)BVWorld_Move(playerid,site);
            else if(listitem==1)BVOrg_Menu(playerid);
        }
        return 1;
    }
    if(dialogid==BV_D_ORG){
        if(response && listitem>=0 && listitem<3)SendClientMessage(playerid,COLOR_INFO,BVOrg_Apply(playerid,listitem+1) ? "Заявка отправлена.":"Не удалось отправить: вы уже состоите в организации или у вас есть заявка.");
        return 1;
    }
    if(dialogid==BV_D_GPS){
        if(response && listitem>=0 && listitem<sizeof gSites)BV2_GPS(playerid,listitem+1);
        else if(response && listitem==sizeof gSites)BVMarker_Menu(playerid);
        return 1;
    }
    if(BV2_SpawnReply(playerid,dialogid,response,listitem))return 1;
    if(dialogid<3400 || dialogid>=3800)return 0;
    if(dialogid!=gStaffDialog[playerid])return 1;
    new action=gStaffAction[playerid],target=gStaffTarget[playerid];
    gStaffDialog[playerid]=0;
    if(!response)return 1;
    if(action==7){
        if(listitem>=0 && listitem<20 && gStaffRows[playerid][listitem]>0)SendClientMessage(playerid,COLOR_INFO,BVOrg_Accept(playerid,gStaffRows[playerid][listitem],target) ? "Игрок принят в организацию.":"Приём отклонён: права или состояние заявки изменились.");
        return 1;
    }
    if(action==8){
        BVOrg_Leave(playerid);
        return 1;
    }
    if(!BVStaff_Allowed(playerid,BV_STAFF_INFO))return 1;
    if(action==1){
        if(listitem==0)BVStaff_Queue(playerid);
        else if(listitem==1)BVStaff_Players(playerid);
        else if(listitem==2)BVStaff_OrgSummary(playerid);
        else if(listitem==3)BVStaff_Close(playerid);
        else if(listitem==4)ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Административные команды","/alogin — пароль и активация прав\n/alogout — завершить админ-сессию\n/akick ID причина — модератор и выше\n/agps 1..8 — с уровня3, к месту GPS\n/a текст — административный чат\n/ao текст — общий чат администрации, с уровня3\n/car или /car MODEL — временная машина, с уровня3\n/skin 7|8|reset — временный скин, с уровня3\n/setskin ID 7|8|reset — временный скин игроку\n/makeleader ID 1..3 — лидер, с уровня5\n/setleader ACCOUNT_ID 1..3 — офлайн-лидер, с уровня5\n/setadmin ACCOUNT_ID 0..6 — только Основатель6\n\n1 Правительство · 2 Полиция · 3 Больница\n4 Остановка · 5 Ж/д вокзал · 6 Упаковщик\n7 ГИБДД · 8 Автосалон\n\nПрава проверяет сервер при каждом действии. Сессия действует до часа.","Закрыть","");
    }
    else if(action==2){
        if(listitem>=0 && listitem<20 && gStaffRows[playerid][listitem]>0){
            new id=gStaffRows[playerid][listitem];
            if(BVStaff_Claim(playerid,id))BVStaff_OpenReport(playerid,id);
            else SendClientMessage(playerid,COLOR_INFO,"Обращение занято другим сотрудником или уже закрыто.");
        }
    }
    else if(action==3){
        if(BVStaff_Allowed(playerid,BV_STAFF_REPORT)){
            gStaffReply[playerid]=target;
            ShowPlayerDialog(playerid,BV_D_STAFF_REPLY,DIALOG_STYLE_INPUT,"Ответ игроку","Введите ответ (5–200 символов). После отправки обращение закроется.","Ответить","Отмена");
        }
    }
    else if(action==4){
        if(listitem>=0 && listitem<20){
            new id=BV2_Online(gStaffRows[playerid][listitem]);
            if(id!=INVALID_PLAYER_ID){
                new body[400],name[25];
                BVName_GetDisplay(id,name,sizeof name);
                format(body,sizeof body,"%s · онлайн ID %d\nАккаунт #%d\nУровень %d, опыт %d\nНаличные %d, банк %d\nСкин %d\nПароли и хеши в панели не показываются.",name,id,gA[id][aID],gA[id][aLevel],gA[id][aXP],gA[id][aCash],gA[id][aBank],gA[id][aSkin]);
                ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Карточка игрока",body,"Закрыть","");
            }
        }
    }
    return 1;
}
stock BV2_Command(playerid,const cmd[]) {
    new cursor=0,head[32],first[25],second[25],a,b;
    if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/bvui2",true)){
        gNativeUI[playerid]=true;
        SendClientMessage(playerid,0xFFFFFFFF,"~BVU2~P|1");
        BVBP_ApplyLooks(playerid,gettime(),true);
        BV2_SendPlaces(playerid);
        ResetPlayerMoney(playerid);
        GivePlayerMoney(playerid,gA[playerid][aCash]);
        if(gGPSNext[playerid]>0)BV2_ApplyGPS(playerid,gGPSNext[playerid]);
        else if(!gGPSManual[playerid] && !gGPSJobRun[playerid])BVJobs_Mark(playerid);
        else BV2_ApplyGPS(playerid,0);
        return 1;
    }
    if(!strcmp(head,"/useitem",true)){
        if(BV2_Word(cmd,cursor,first,sizeof first) && BV2_Word(cmd,cursor,second,sizeof second) && !cmd[cursor] && BV2_Number(first,a) && BV2_Number(second,b))BV2_UseItem(playerid,a,b);
        BV2_InventorySnapshot(playerid,false);
        return 1;
    }
    if(!strcmp(head,"/makeadmin",true) || !strcmp(head,"/makeowner",true)){BVStaff_OwnerPrompt(playerid);return 1;}
    if(!strcmp(head,"/setadmin",true)){
        if(!BVStaff_Allowed(playerid,BV_STAFF_MANAGE)){SendClientMessage(playerid,COLOR_INFO,"Назначать уровни может только авторизованный владелец6.");return 1;}
        if(!BV2_Word(cmd,cursor,first,sizeof first) || !BV2_Word(cmd,cursor,second,sizeof second) || cmd[cursor] || !BV2_Number(first,a) || !BV2_Number(second,b) || b>6){SendClientMessage(playerid,COLOR_INFO,"/setadmin ID_АККАУНТА УРОВЕНЬ(0..6)");return 1;}
        SendClientMessage(playerid,COLOR_INFO,BVStaff_Grant(a,b,gA[playerid][aID]) ? "Уровень сохранён. Сотрудник активирует функции через /alogin.":"Уровень не изменён: проверьте ID и сохраните хотя бы одного владельца6.");return 1;
    }
    if(!strcmp(head,"/alogin",true)){
        BVStaff_Login(playerid);
        return 1;
    }
    if(!strcmp(head,"/admin",true)){
        if(BVStaff_Allowed(playerid,BV_STAFF_INFO))BVStaff_Menu(playerid);
        else BVStaff_Login(playerid);
        return 1;
    }
    if(!strcmp(head,"/alogout",true)){
        BVStaff_Close(playerid);
        SendClientMessage(playerid,COLOR_INFO,"Административная сессия завершена.");
        return 1;
    }
    if((!strcmp(head,"/myreport",true) || !strcmp(head,"/myreports",true)) && !cmd[cursor]){
        BV2_MyReport(playerid);
        return 1;
    }
    if(!strcmp(head,"/org",true)){
        BVOrg_Menu(playerid);
        return 1;
    }
    if(!strcmp(head,"/orgcancel",true)){
        if(!BV_Begin())return 1;
        new query[180],changed;format(query,sizeof query,"DELETE FROM organisation_applications WHERE account_id=%d",gA[playerid][aID]);
        if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(gA[playerid][aID],"org_application_cancelled") || !BV_Commit()){BV_Rollback();SendClientMessage(playerid,COLOR_INFO,"Активной заявки нет или отмена временно недоступна.");return 1;}
        SendClientMessage(playerid,COLOR_INFO,"Ваша заявка отменена.");return 1;
    }
    if(!strcmp(head,"/orgapps",true)){
        BVOrg_Applications(playerid);
        return 1;
    }
    if(!strcmp(head,"/orgleave",true)){
        ShowPlayerDialog(playerid,BVStaff_NewDialog(playerid,8),DIALOG_STYLE_MSGBOX,"Выход из организации","Подтвердите выход. Ранг и доступ к радио будут сняты.","Выйти","Отмена");
        return 1;
    }
    if(!strcmp(head,"/duty",true)){
        new org,rank;
        BVOrg_Get(gA[playerid][aID],org,rank);
        if(!org){
            SendClientMessage(playerid,COLOR_INFO,"Вы не состоите в организации.");
            return 1;
        }
        if(!BVWorld_Near(playerid,org-1,true)){
            SendClientMessage(playerid,COLOR_INFO,"Служба включается/выключается в приёмной своей организации.");
            return 1;
        }
        if(BV_Audit(gA[playerid][aID],"org_duty")){
            gOrgDuty[playerid]=!gOrgDuty[playerid];
            BVChat_SetWork(playerid,gOrgDuty[playerid] ? org:0);
            SendClientMessage(playerid,COLOR_INFO,gOrgDuty[playerid] ? "Служба начата. /r — радио организации.":"Служба завершена.");
        }
        return 1;
    }
    if(!strcmp(head,"/gps",true)){
        if(cmd[cursor]){
            if(BV2_Word(cmd,cursor,first,sizeof first) && !cmd[cursor]){
                if(!strcmp(first,"markers",true)){BVMarker_Menu(playerid);return 1;}
                if(BV2_Number(first,a)){BV2_GPS(playerid,a);return 1;}
            }
            SendClientMessage(playerid,COLOR_INFO,"Используйте /gps, /gps ID, /gps markers или /gps 0.");
        }
        else if(gNativeUI[playerid])BV2_SendPlaces(playerid,true);
        else{
            new body[700],line[64];
            for(new i=0;i<sizeof gSites;i++){
                format(line,sizeof line,"%s\n",gSites[i][sName]);
                strcat(body,line,sizeof body);
            }
            if(BVMarker_Count()>0)strcat(body,"Дома и бизнесы",sizeof body);
            ShowPlayerDialog(playerid,BV_D_GPS,DIALOG_STYLE_LIST,"GPS · места города",body,"Выбрать","Закрыть");
        }
        return 1;
    }
    if(!strcmp(head,"/enter",true)){
        for(new i=0;i<3;i++)if(BVWorld_Near(playerid,i) || BVWorld_Near(playerid,i,true)){
            BVWorld_Entrance(playerid,i);
            return 1;
        }
        SendClientMessage(playerid,COLOR_INFO,"Подойдите к пикапу входа в организацию.");
        return 1;
    }
    if(!strcmp(head,"/spawn",true)){
        if(!cmd[cursor])BV2_SpawnMenu(playerid);
        return 1;
    }
    if(!strcmp(head,"/s",true) || !strcmp(head,"/me",true) || !strcmp(head,"/do",true) || !strcmp(head,"/r",true)){
        BV2_ExtraChat(playerid,!strcmp(head,"/s",true) ? 0:!strcmp(head,"/me",true) ? 1:!strcmp(head,"/do",true) ? 2:3,cmd[cursor]);
        return 1;
    }
    if(!strcmp(head,"/agps",true)){
        if(!BV2_Word(cmd,cursor,first,sizeof first) || cmd[cursor] || !BV2_Number(first,a) || !BVStaff_Teleport(playerid,a))SendClientMessage(playerid,COLOR_INFO,"/agps номер_места (1–8). Нужны права администратора, /alogin и положение пешком.");
        return 1;
    }
    if(!strcmp(head,"/akick",true)){
        if(BV2_Word(cmd,cursor,first,sizeof first) && BV2_Number(first,a) && strlen(cmd[cursor])>=5 && strlen(cmd[cursor])<=100 && BVStaff_KickAllowed(playerid,a)){
            new detail[260];
            format(detail,sizeof detail,"target:%d reason:%s",gA[a][aID],cmd[cursor]);
            if(BV_Audit(gA[playerid][aID],"staff_kick",detail)){
                BVAuth_Capture(a);
                BVAuth_Save(a);
                BVAuth_Close(a,"Вы отключены администратором. Причина указана в журнале сервера.");
                SendClientMessage(playerid,COLOR_INFO,"Игрок отключён, действие записано.");
            }
        }
        else SendClientMessage(playerid,COLOR_INFO,"/akick ID причина (5–100 символов). Нужна авторизация модератора; равные/старшие защищены.");
        return 1;
    }
    return 0;
}
stock BV2_Console(const cmd[]) {
    new cursor=0,head[32],one[25],two[25],a,b;
    if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"staffreset",true)){
        if(!BV2_Word(cmd,cursor,one,sizeof one) || cmd[cursor] || !BV2_Number(one,a) || a<1){print("Usage: staffreset ACCOUNT_ID");return 1;}
        if(!BV_Begin())return 1;
        new query[260],changed;format(query,sizeof query,"UPDATE staff_credentials SET password_hash='',scheme='bcrypt-cp1251hex-v1' WHERE account_id=%d AND role>0",a);
        if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(a,"staff_password_reset_console") || !BV_Commit()){BV_Rollback();print("[Barviha] Staff password NOT reset.");return 1;}
        new online=BV2_Online(a);if(online!=INVALID_PLAYER_ID)BVStaff_Close(online);print("[Barviha] Staff password reset. Account owner must set a new one through /alogin.");return 1;
    }
    if(strcmp(head,"staffgrant",true) && strcmp(head,"orgleader",true))return 0;
    if(!BV2_Word(cmd,cursor,one,sizeof one) || !BV2_Word(cmd,cursor,two,sizeof two) || cmd[cursor] || !BV2_Number(one,a) || !BV2_Number(two,b)){
        print("Usage: staffgrant ACCOUNT_ID ROLE(0..6) / orgleader ACCOUNT_ID ORG(1..3)");
        return 1;
    }
    if(!strcmp(head,"staffgrant",true))print(BVStaff_Grant(a,b) ? "[Barviha] Staff role saved. Account owner uses /alogin, no default password.":"[Barviha] Staff role NOT saved; check account ID/role/store.");
    else print(BVOrg_SetLeader(a,b) ? "[Barviha] Organisation leader saved.":"[Barviha] Leader NOT saved; check account ID/org/store.");
    return 1;
}
stock BV2_RespawnPoint(playerid) {
    new site;
    if(BV2_SpawnPreference(gA[playerid][aID],site) && site>0){
        site--;
        gA[playerid][aX]=gSites[site][sX];
        gA[playerid][aY]=gSites[site][sY];
        gA[playerid][aZ]=gSites[site][sZ];
    }
}

// === 07C. OWN ROUTE JOBS: COURIER AND BUILDING MAINTENANCE ===
// Configured prototype routes use already collision-checked public sites.
// These payouts, levels and work cycles are our choices, not recovered balance.
enum BV_ROUTE_DATA {jrID,jrKind,jrStep,jrSeconds,jrRequired,jrPay,jrXP,jrItem}

stock BVJobs_Active(account) {
    new query[180],run;
    format(query,sizeof query,"SELECT COALESCE(max(id),0) AS value FROM route_runs WHERE account_id=%d AND status=1 AND active_key=1",account);
    return BV_Int(query,run) ? run:-1;
}
stock bool:BVPublicSitePosition(site,&Float:x,&Float:y,&Float:z) {
    if(site<1 || site>sizeof gSites)return false;
    x=gSites[site-1][sX];y=gSites[site-1][sY];z=gSites[site-1][sZ];return true;
}
stock BVJobs_SiteLabel(site,label[],size) {
    if(site<1 || site>sizeof gSites)return 0;
    format(label,size,"%s",gSites[site-1][sName]);return 1;
}
stock BVJobs_Site(kind,step) {
    if(step<0 || step>2)return 0;
    static const courier[]={7,8,1},maintenance[]={1,3,7};
    if(kind==1)return courier[step];
    if(kind==2)return maintenance[step];
    return 0;
}
stock BVJobs_Progress(account,kind) {
    new query[180],completed;
    format(query,sizeof query,"SELECT COALESCE(max(completed),0) AS value FROM job_skills WHERE account_id=%d AND kind=%d",account,kind);
    return BV_Int(query,completed) ? completed:-1;
}
stock bool:BVJobs_Read(account,run,data[BV_ROUTE_DATA]) {
    new query[250];
    if(run>0)format(query,sizeof query,"SELECT * FROM route_runs WHERE id=%d AND account_id=%d AND status=1 AND active_key=1",run,account);
    else format(query,sizeof query,"SELECT * FROM route_runs WHERE account_id=%d AND status=1 AND active_key=1",account);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return false;
    if(BVDB_Rows(r)!=1){BVDB_Free(r);return false;}
    data[jrID]=BVDB_Int(r,"id");data[jrKind]=BVDB_Int(r,"kind");data[jrStep]=BVDB_Int(r,"step");data[jrSeconds]=BVDB_Int(r,"seconds");
    data[jrRequired]=BVDB_Int(r,"required_seconds");data[jrPay]=BVDB_Int(r,"pay");data[jrXP]=BVDB_Int(r,"xp");BVDB_Free(r);
    data[jrItem]=data[jrKind]==1 ? BV_ITEM_COURIER:BV_ITEM_TOOLS;
    return BVJobs_Site(data[jrKind],data[jrStep])>0 && data[jrSeconds]>=0 && data[jrRequired]>0 && data[jrRequired]<=300 && data[jrPay]>0 && data[jrPay]<=1000000 && data[jrXP]>=0 && data[jrXP]<=1000;
}
stock bool:BVJobs_At(playerid,site) {
    return BVAuth_Logged(playerid) && gSpawned[playerid] && site>0 && site<=sizeof gSites &&
        GetPlayerState(playerid)==PLAYER_STATE_ONFOOT && gA[playerid][aHealth]>0.0 &&
        gettime()-gLastPacket[playerid]<=3 && GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0 &&
        IsPlayerInRangeOfPoint(playerid,3.5,gSites[site-1][sX],gSites[site-1][sY],gSites[site-1][sZ]);
}
stock bool:BVJobs_GPS(playerid,run,site) {
    if(run<1 || site<1 || !BV2_ApplyGPS(playerid,site))return false;
    gGPSJobRun[playerid]=run;gGPSManual[playerid]=false;return true;
}
stock BVJobs_Mark(playerid) {
    new data[BV_ROUTE_DATA];
    if(BVJobs_Read(gA[playerid][aID],0,data))BVJobs_GPS(playerid,data[jrID],BVJobs_Site(data[jrKind],data[jrStep]));
}
stock bool:BVJobs_Start(playerid,kind) {
    if(kind<1 || kind>2 || !BVJobs_At(playerid,4) || !BV_Begin())return false;
    new account=gA[playerid][aID],count=BVStage_CountItems(account),skill=BVJobs_Progress(account,kind);
    if(count<0 || count>=BV_INVENTORY_SLOTS || skill<0 || BVStage_ActiveRun(account)!=0 || BVJobs_Active(account)!=0 ||
       BVStage_Qty(account,BV_ITEM_COURIER)!=0 || BVStage_Qty(account,BV_ITEM_TOOLS)!=0){BV_Rollback();return false;}
    new required=kind==1 ? BV_COURIER_SECONDS:BV_MAINTENANCE_SECONDS,pay=(kind==1 ? BV_COURIER_PAY:BV_MAINTENANCE_PAY)+min(4,skill/10)*25;
    new xp=kind==1 ? 2:3,item=kind==1 ? BV_ITEM_COURIER:BV_ITEM_TOOLS,query[450],run;
    format(query,sizeof query,"INSERT INTO route_runs(account_id,kind,status,active_key,step,seconds,required_seconds,pay,xp,config_version,created_at) VALUES(%d,%d,1,1,0,0,%d,%d,%d,%d,%d)",account,kind,required,pay,xp,BV_CONFIG_VERSION,gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",run)){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1)",account,item);
    new detail[60];format(detail,sizeof detail,"run:%d kind:%d",run,kind);
    if(!BV_SQL(query) || !BV_Audit(account,"route_started",detail) || !BV_Commit()){BV_Rollback();return false;}
    BVJobs_Mark(playerid);BV2_InventorySnapshot(playerid,false);
    SendClientMessage(playerid,COLOR_INFO,"Работа начата. На карте отмечена первая точка. /jobs — задание, прогресс и отмена.");return true;
}
stock BVJobs_Tick(playerid) {
    new data[BV_ROUTE_DATA];
    if(!BVJobs_Read(gA[playerid][aID],0,data) || data[jrSeconds]>=data[jrRequired] || !BVJobs_At(playerid,BVJobs_Site(data[jrKind],data[jrStep])))return;
    new query[260];
    format(query,sizeof query,"UPDATE route_runs SET seconds=seconds+1 WHERE id=%d AND account_id=%d AND status=1 AND active_key=1 AND step=%d AND seconds=%d",data[jrID],gA[playerid][aID],data[jrStep],data[jrSeconds]);
    if(!BV_SQL(query))return;
    if(data[jrSeconds]+1>=data[jrRequired])SendClientMessage(playerid,COLOR_INFO,"Этап готов. /work — подтвердить выполнение и получить оплату.");
}
stock bool:BVJobs_Complete(playerid,run,step) {
    if(!BVAuth_Logged(playerid) || run<1 || step<0 || step>2 || !BV_Begin())return false;
    new account=gA[playerid][aID],data[BV_ROUTE_DATA];
    if(!BVJobs_Read(account,run,data) || data[jrStep]!=step || data[jrSeconds]<data[jrRequired] ||
       !BVJobs_At(playerid,BVJobs_Site(data[jrKind],step)) || BVStage_Qty(account,data[jrItem])!=1){BV_Rollback();return false;}
    new query[500];format(query,sizeof query,"SELECT cash,bank,level,xp FROM accounts WHERE id=%d",account);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    new cash=BVDB_Int(r,"cash"),bank=BVDB_Int(r,"bank"),level=BVDB_Int(r,"level"),xp=BVDB_Int(r,"xp");BVDB_Free(r);
    if(level<1 || level>1000 || xp<0 || xp>2147482647){BV_Rollback();return false;}
    new done=step==2,changed,bpAt=gettime();
    if(done)format(query,sizeof query,"UPDATE route_runs SET status=2,active_key=NULL,step=3,finished_at=%d WHERE id=%d AND account_id=%d AND status=1 AND active_key=1 AND step=%d",bpAt,run,account,step);
    else format(query,sizeof query,"UPDATE route_runs SET step=step+1,seconds=0 WHERE id=%d AND account_id=%d AND status=1 AND active_key=1 AND step=%d",run,account,step);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    if(done){
        format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d AND qty=1",account,data[jrItem]);
        if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    }
    new operation[60];format(operation,sizeof operation,"route:%d:%d",run,step);
    if(!BVWallet_InTxCredit(account,data[jrPay],operation,"route_pay")){BV_Rollback();return false;}
    xp+=data[jrXP];while(xp>=BV_XP_PER_LEVEL && level<1000){xp-=BV_XP_PER_LEVEL;level++;}
    format(query,sizeof query,"UPDATE accounts SET level=%d,xp=%d,updated_at=%d WHERE id=%d",level,xp,gettime(),account);
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT OR IGNORE INTO job_skills(account_id,kind,completed,xp) VALUES(%d,%d,0,0)",account,data[jrKind]);
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE job_skills SET completed=completed+1,xp=xp+%d WHERE account_id=%d AND kind=%d",data[jrXP],account,data[jrKind]);
    new questAdvanced;
    if(!BV_SQL(query) || (done && !BVQuest_InTxAdvance(account,2,questAdvanced)) || !BV_Audit(account,done ? "route_completed":"route_step_paid",operation) ||
        (done && !BVBPQ_RouteInTx(account,run,data[jrKind],bpAt)) || !BV_Commit()){BV_Rollback();return false;}
    gA[playerid][aCash]=cash+data[jrPay];gA[playerid][aBank]=bank;gA[playerid][aLevel]=level;gA[playerid][aXP]=xp;
    ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);SetPlayerScore(playerid,level);
    new bool:nextMarked=false;
    if(gGPSJobRun[playerid]==run){
        if(done){gGPSJobRun[playerid]=0;BV2_ApplyGPS(playerid,0);}
        else nextMarked=BVJobs_GPS(playerid,run,BVJobs_Site(data[jrKind],step+1));
    }
    new message[140];format(message,sizeof message,"Этап %d/3 сдан. +%d руб. и %d опыта. %s",step+1,data[jrPay],data[jrXP],done ? "Заказ завершён.":nextMarked ? "Следующая точка отмечена на карте.":"Следующая точка доступна в /jobs.");
    SendClientMessage(playerid,COLOR_INFO,message);BV2_InventorySnapshot(playerid,false);
    if(questAdvanced)BVQuest_Notify(playerid,3);
    return true;
}
stock bool:BVJobs_Cancel(playerid,run) {
    if(!BVAuth_Logged(playerid) || run<1 || !BV_Begin())return false;
    new data[BV_ROUTE_DATA],account=gA[playerid][aID],query[350],changed;
    if(!BVJobs_Read(account,run,data)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE route_runs SET status=3,active_key=NULL,finished_at=%d WHERE id=%d AND account_id=%d AND status=1 AND active_key=1",gettime(),run,account);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    format(query,sizeof query,"DELETE FROM inventory WHERE account_id=%d AND item_id=%d AND qty=1",account,data[jrItem]);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(account,"route_cancelled") || !BV_Commit()){BV_Rollback();return false;}
    if(gGPSJobRun[playerid]==run){gGPSJobRun[playerid]=0;BV2_ApplyGPS(playerid,0);}
    BV2_InventorySnapshot(playerid,false);
    SendClientMessage(playerid,COLOR_INFO,"Заказ отменён. Рабочий предмет возвращён, незавершённый этап не оплачен.");return true;
}
public bool:BVJobs_Stop(playerid) {
    new run=BVJobs_Active(gA[playerid][aID]);if(run==0)return true;
    return run>0 && BVJobs_Cancel(playerid,run);
}
stock BVJobs_NewDialog(playerid,action,run=0,step=0) {
    BVJobCancel_Reset(playerid);
    gJobsSerial[playerid]=(gJobsSerial[playerid]+1)%400;gJobsDialog[playerid]=2400+gJobsSerial[playerid];
    gJobsAction[playerid]=action;gJobsRun[playerid]=run;gJobsStep[playerid]=step;return gJobsDialog[playerid];
}
stock BVJobs_Stats(playerid) {
    if(!BVAuth_Logged(playerid) || !gEntered[playerid] || gA[playerid][aID]<=0 || gA[playerid][aSession]<=0)return;
    new account=gA[playerid][aID],query[520],body[560],line[150],label[48];
    format(query,sizeof query,"WITH jobs(kind) AS (SELECT 1 UNION ALL SELECT 2) SELECT jobs.kind,COALESCE(s.completed,0) AS steps,COALESCE(s.xp,0) AS xp,(SELECT count(*) FROM route_runs r WHERE r.account_id=%d AND r.kind=jobs.kind AND r.status=2 AND r.step=3) AS routes FROM jobs LEFT JOIN job_skills s ON s.account_id=%d AND s.kind=jobs.kind ORDER BY jobs.kind",account,account);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Статистика работ временно недоступна.");return;}
    if(BVDB_Rows(r)!=2){BVDB_Free(r);SendClientMessage(playerid,COLOR_INFO,"Статистика работ временно недоступна.");return;}
    for(new k=0;k<2;k++){
        new steps=BVDB_Int(r,"steps");
        format(line,sizeof line,"%s: %d зак. · %d эт. · %d XP (ур. %d)\n",BVDB_Int(r,"kind")==1 ? "Курьер":"Подсобный рабочий",
            BVDB_Int(r,"routes"),steps,BVDB_Int(r,"xp"),1+min(4,max(0,steps)/10));
        strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    new data[BV_ROUTE_DATA],run=BVJobs_Active(account),site;
    if(run>0 && BVJobs_Read(account,run,data))site=BVJobs_Site(data[jrKind],data[jrStep]);
    if(site>0 && BVJobs_SiteLabel(site,label,sizeof label)){
        format(line,sizeof line,"\nТекущий заказ: %s · этап %d/3 · %d/%d с\nGPS %d: %s",data[jrKind]==1 ? "курьер":"подсобный рабочий",
            data[jrStep]+1,data[jrSeconds],data[jrRequired],site,label);
        strcat(body,line,sizeof body);
    }else strcat(body,run==0 ? "\nМаршрутного заказа нет.":"\nТекущий заказ временно недоступен.",sizeof body);
    if(gStageAction[playerid]==3 || gStageAction[playerid]==4)gStageDialog[playerid]=0;
    ShowPlayerDialog(playerid,BVJobs_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Статистика работ",body,"Закрыть","");
}
stock BVJobs_Menu(playerid) {
    new data[BV_ROUTE_DATA];
    if(BVJobs_Read(gA[playerid][aID],0,data)){
        new body[650],site=BVJobs_Site(data[jrKind],data[jrStep]);
        format(body,sizeof body,"Задание\tПрогресс\n%s\tЭтап %d / 3\nПодтвердить выполнение\t%d / %d с\nПоставить метку\t%s\nОтменить заказ\tБез оплаты текущего этапа\nСтатистика работ\tСданные заказы и опыт",data[jrKind]==1 ? "Курьер":"Подсобный рабочий",data[jrStep]+1,data[jrSeconds],data[jrRequired],gSites[site-1][sName]);
        ShowPlayerDialog(playerid,BVJobs_NewDialog(playerid,2,data[jrID],data[jrStep]),DIALOG_STYLE_TABLIST_HEADERS,"Текущая работа",body,"Выбрать","Закрыть");return;
    }
    if(BVStage_ActiveRun(gA[playerid][aID])>0){BVStage_JobMenu(playerid);return;}
    ShowPlayerDialog(playerid,BVJobs_NewDialog(playerid,1),DIALOG_STYLE_LIST,"Работы","Упаковщик\nКурьер · доставка документов\nПодсобный рабочий · обслуживание зданий\nУсловия и профессиональный опыт\nСтатистика работ\nГородское такси\nГородская линия Л1","Выбрать","Закрыть");
}
stock BVJobs_ConfirmCancel(playerid,run,step) {
    new data[BV_ROUTE_DATA];
    if(run<=0 || !BVJobs_Read(gA[playerid][aID],run,data) || data[jrStep]!=step){
        SendClientMessage(playerid,COLOR_INFO,"Заказ уже изменился. Откройте /jobs.");return;
    }
    new dialogid=BVJobCancel_Bind(playerid,BV_JOB_CANCEL_ROUTE,run,step),body[300];
    if(!dialogid)return;
    format(body,sizeof body,"Заказ #%d · %s · этап %d/3\n\nВыданный предмет вернётся работодателю. Этот этап не оплатится, уже полученные деньги и опыт останутся.",run,
        data[jrKind]==1 ? "курьер":"подсобный рабочий",step+1);
    ShowPlayerDialog(playerid,dialogid,DIALOG_STYLE_MSGBOX,"Отменить заказ?",body,"Отменить","Оставить");
}
stock BVJobs_Dialog(playerid,dialogid,response,listitem) {
    if(dialogid<2400 || dialogid>2799)return 0;
    if(!BVAuth_Logged(playerid) || dialogid!=gJobsDialog[playerid])return 1;
    new action=gJobsAction[playerid],run=gJobsRun[playerid],step=gJobsStep[playerid];gJobsDialog[playerid]=0;
    if(!response)return 1;
    if(action==1){
        if(listitem==0)BVStage_JobMenu(playerid);
        else if(listitem==1 || listitem==2){
            if(!BVJobs_Start(playerid,listitem))SendClientMessage(playerid,COLOR_INFO,"Начало работы — у транспортного узла (/gps 4), пешком. Нужны свободная ячейка и отсутствие другого заказа.");
        }else if(listitem==3){
            new body[600],courier=BVJobs_Progress(gA[playerid][aID],1),maintenance=BVJobs_Progress(gA[playerid][aID],2);
            format(body,sizeof body,"Курьер: %d этапов, уровень %d.\nПодсобный рабочий: %d этапов, уровень %d.\n\nНачало — транспортный узел (/gps 4). Заказ состоит из трёх точек. У точки стойте пешком %d с (курьер) или %d с (рабочий), затем /work.\nОплата за этап: от %d / %d руб. + 25 за уровень профессии. Уровни1–5: каждые10 этапов.\nВыход сохраняет заказ. Отмена/смерть возвращают рабочий предмет без новой оплаты.",courier,1+min(4,max(0,courier)/10),maintenance,1+min(4,max(0,maintenance)/10),BV_COURIER_SECONDS,BV_MAINTENANCE_SECONDS,BV_COURIER_PAY,BV_MAINTENANCE_PAY);
            ShowPlayerDialog(playerid,BVJobs_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Условия работ",body,"Закрыть","");
        }else if(listitem==4)BVJobs_Stats(playerid);
        else if(listitem==5)BVTaxi_Show(playerid);
        else if(listitem==6)BVShuttle_Show(playerid);
    }else if(action==2){
        if(listitem==1 && !BVJobs_Complete(playerid,run,step))SendClientMessage(playerid,COLOR_INFO,"Этап ещё не готов, точка не достигнута или заказ уже изменился.");
        else if(listitem==2)BVJobs_Mark(playerid);
        else if(listitem==3)BVJobs_ConfirmCancel(playerid,run,step);
        else if(listitem==4)BVJobs_Stats(playerid);
    }
    return 1;
}
stock BVJobCancel_Reply(playerid,dialogid,response) {
    if(dialogid<BV_JOB_CANCEL_MIN || dialogid>BV_JOB_CANCEL_MAX)return 0;
    if(dialogid!=gJobCancel[playerid][jcDialog])return 1;
    new run=gJobCancel[playerid][jcRun],phase=gJobCancel[playerid][jcPhase],kind=gJobCancel[playerid][jcKind];
    new age=gettime()-gJobCancel[playerid][jcIssued];
    BVJobCancel_Reset(playerid);
    if(response!=1)return 1;
    if(!BVAuth_Logged(playerid) || !gEntered[playerid] || !gSpawned[playerid] ||
       age<0 || age>=BV_JOB_CANCEL_SECONDS || gA[playerid][aID]!=gJobCancel[playerid][jcAccount] ||
       gA[playerid][aSession]!=gJobCancel[playerid][jcSession] || gAuthEpoch[playerid]!=gJobCancel[playerid][jcEpoch]){
        SendClientMessage(playerid,COLOR_INFO,"Подтверждение уже недействительно. Откройте /jobs.");return 1;
    }
    if(kind==BV_JOB_CANCEL_PACK){
        if(BVStage_CancelPhase(playerid,run)==phase && BVStage_Cancel(playerid,run))return 1;
    }else if(kind==BV_JOB_CANCEL_ROUTE){
        new data[BV_ROUTE_DATA];
        if(BVJobs_Read(gA[playerid][aID],run,data) && data[jrStep]==phase && BVJobs_Cancel(playerid,run))return 1;
    }
    SendClientMessage(playerid,COLOR_INFO,"Заказ не изменён. Проверьте текущий этап через /jobs.");
    return 1;
}
stock BVJobs_Command(playerid,const cmd[]) {
    if(!strcmp(cmd,"/jobstats",true)){BVJobs_Stats(playerid);return 1;}
    if(!strcmp(cmd,"/jobs",true) || !strcmp(cmd,"/job",true)){BVJobs_Menu(playerid);return 1;}
    if(!strcmp(cmd,"/work",true)){
        new data[BV_ROUTE_DATA];
        if(!BVJobs_Read(gA[playerid][aID],0,data)){BVJobs_Menu(playerid);return 1;}
        if(!BVJobs_Complete(playerid,data[jrID],data[jrStep]))SendClientMessage(playerid,COLOR_INFO,"Для сдачи этапа дождитесь готовности пешком у нужной точки. /jobs — прогресс.");
        return 1;
    }
    return 0;
}


// One completion path shared by the real callback and regression fixtures.
// Disabling spectating already initiates the standard spawn transaction.
// A duplicate PlayerSpawn52 must never put an authenticated player back in spec.
stock BVAuth_FinishSpawn(playerid) {
    if(!BVAuth_Logged(playerid)){TogglePlayerSpectating(playerid,true);return 0;}
    if(!gSpawnAllowed[playerid]){
        if(gSpawned[playerid])return 1;
        TogglePlayerSpectating(playerid,true);return 0;
    }
    gSpawnAllowed[playerid]=false;gSpawned[playerid]=true;
    BVAuth_Apply(playerid);BVBP_ReloadLooks(playerid);TogglePlayerControllable(playerid,true);return 2;
}

// === 07D. PLAYER MENU, STAFF TOOLS AND FIRST DEALERSHIP ===
// Historical price sample R01, 2025-05-15. Only a verified runtime mapping is sold.
enum BV_DEALER_ROW {dName[32],dPrice,dSource,dRuntime}
new const gDealerTierTitle[][]={"Автосалон · бюджетный класс","Автосалон · средний класс","Автосалон · премиум-класс"};
new const gDealer[][BV_DEALER_ROW]={
    {"Вятка (мопед)",15000,0,0},{"Восход",100000,0,0},
    {"Kawasaki KX450F",280000,0,0},{"Yamaha R1",2000000,0,0},
    {"Ока",50000,15091,400},{"ВАЗ 2101",100000,15055,401},{"ВАЗ 2114",200000,0,0},
    {"ЛАДА 2170",350000,0,0},{"Nissan Leaf",700000,15110,402},
    {"Toyota Camry XV70",2500000,0,0},{"BMW M5 F90",8000000,15021,404},
    {"Lamborghini Urus",20000000,15115,405},{"Bugatti Divo 2020",200000000,15145,411}
};

stock BVStaff_Rank(role,dest[],size,bool:shortName=false) {
    switch(role){
        case 1:format(dest,size,"%s",shortName ? "Хелпер":"Хелпер");
        case 2:format(dest,size,"%s",shortName ? "Модератор":"Модератор");
        case 3:format(dest,size,"%s",shortName ? "Ст.Модератор":"Старший Модератор");
        case 4:format(dest,size,"%s",shortName ? "Администратор":"Администратор");
        case 5:format(dest,size,"%s",shortName ? "Гл.Администратор":"Главный Администратор");
        case 6:format(dest,size,"Основатель");
        default:format(dest,size,"Игрок");
    }
}
stock BVStaff_Color(role) {
    switch(role){
        case 1:return 0x77DD99FF;
        case 2:return 0x60C8FFFF;
        case 3:return 0xFFC35CFF;
        case 4:return 0xD89DFFFF;
        case 5:return 0xFF7A8FFF;
        case 6:return 0xFFDB55FF;
    }
    return 0xFFFFFFFF;
}
public bool:BVStaff_Level(playerid,minimum) {
    return BVStaff_Allowed(playerid,BV_STAFF_INFO) && BVStaff_Role(gA[playerid][aID])>=minimum;
}
stock BVStaff_Notice(playerid) {
    new name[25],rank[32],line[145],role=BVStaff_Role(gA[playerid][aID]);
    BVName_GetDisplay(playerid,name,sizeof name);BVStaff_Rank(role,rank,sizeof rank);
    format(line,sizeof line,"%s[%d] авторизовался как %s",name,playerid,rank);
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && BVStaff_Allowed(id,BV_STAFF_CHAT))SendClientMessage(id,BVStaff_Color(role),line);
}
stock bool:BV4_Clean(const input[],dest[],size) {
    new start=0,end=strlen(input);while(input[start]==' ')start++;
    while(end>start && input[end-1]==' ')end--;
    if(end<=start || end-start>=size)return false;
    for(new k=start;k<end;k++){
        if(input[k]<32 || input[k]>255)return false;
        dest[k-start]=input[k]=='{' ? '(':input[k]=='}' ? ')':input[k];
    }
    dest[end-start]=0;return true;
}
stock bool:BVStaff_Announce(playerid,const input[]) {
    if(!BVStaff_Level(playerid,3) || BVMod_Muted(playerid))return false;
    new name[25],rank[32],line[145],text[101],role=BVStaff_Role(gA[playerid][aID]);
    BVName_GetDisplay(playerid,name,sizeof name);BVStaff_Rank(role,rank,sizeof rank,true);
    format(line,sizeof line,"[%s] %s[%d]: ",rank,name,playerid);
    if(!BV4_Clean(input,text,min(sizeof text,145-strlen(line))) || (gChatLast[playerid]!=0 && GetTickCount()-gChatLast[playerid]<1000))return false;
    // Audit before broadcasting, so an unavailable store cannot lose the action.
    if(!BV_Audit(gA[playerid][aID],"staff_announce",text))return false;
    gChatLast[playerid]=GetTickCount();strcat(line,text,sizeof line);
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && BVAuth_Logged(id) && gEntered[id])SendClientMessage(id,BVStaff_Color(role),line);
    return true;
}
stock bool:BVStaff_Leader(playerid,account,org) {
    if(!BVStaff_Level(playerid,5))return false;
    return BVOrg_SetLeader(account,org,gA[playerid][aID]);
}
stock bool:BV4_ExpandedSkin(skin) {
    static const ids[]={1,2,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,61,62,63,64,66,67,68,69,70,71,72,73,75,76,77,78,79,80,81,82,83,84,85,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101,102,103,104,105,106,107,108,109,110,111,112,113,114,115,116,117,118,120,121,122,123,124,125,126,127,128,129,130,131,132,133,134,135,136,137,138,139,140,141,142,143,144,145,146,147,148,150,151,152,153,154,155,156,157,158,159,160,161,162,163,164,165,166,167,168,169,170,171,172,173,174,175,176,177,178,179,180,181,182,183,184,185,186,187,188,189,190,191,192,193,194,195,196,197,198,199,200,201,202,203,204,205,206,207,209,210,211,212,213,214,215,216,217,218,219,220,222,223,224,225,226,227,228,229,230,231,232,233,234,235,236,237,238,239,240,241,242,243,244,245,246,247,248,249,250,251,252,253,254,255,256,257,258,259,260,261,262,263,264,265,266,267,268,269,270,271,272,274,275,276,277,278,279,280,281,282,283,284,285,286,287,288,290,291,292,293,294,295,296,297,298,299,300,301,302,303,304,305,306,307,308,309,310,311};
    for(new k=0;k<sizeof ids;k++)if(ids[k]==skin)return true;return false;
}
stock bool:BVStaff_TempSkin(playerid,target,skin) {
    if(!BVStaff_Level(playerid,3) || target<0 || target>=MAX_PLAYERS || !IsPlayerConnected(target) || !BVAuth_Logged(target) || !gSpawned[target] || gA[target][aHealth]<=0.0)return false;
    if(target!=playerid && BVStaff_Role(gA[target][aID])>=BVStaff_Role(gA[playerid][aID]))return false;
    // Expanded IDs require the target's admitted model profile, never admin rights alone.
    if(skin!=7 && skin!=8 && skin!=-1 && (!gExpandedProfile[target] || !BV4_ExpandedSkin(skin)))return false;
    new detail[80];format(detail,sizeof detail,"target:%d skin:%d",gA[target][aID],skin);
    if(!BV_Audit(gA[playerid][aID],"staff_temp_skin",detail))return false;
    SetPlayerSkin(target,skin==-1 ? gA[target][aSkin]:skin);
    gTempSkin[target]=skin!=-1;gTempSkinIssuer[target]=skin==-1 ? 0:gA[playerid][aID];return true;
}
stock BV4_ResetTemporary(playerid) {
    new account=gA[playerid][aID];
    for(new id=0;id<MAX_PLAYERS;id++)if((id==playerid || (account>0 && gTempSkinIssuer[id]==account)) && gTempSkin[id]){
        if(IsPlayerConnected(id) && BVAuth_Logged(id))SetPlayerSkin(id,gA[id][aSkin]);
        gTempSkin[id]=false;gTempSkinIssuer[id]=0;
    }
    if(gVehicle[playerid]!=INVALID_VEHICLE_ID && gVehicle[playerid]!=0)DestroyVehicle(gVehicle[playerid]);
    gVehicle[playerid]=INVALID_VEHICLE_ID;
}
stock bool:BVStaff_Car(playerid,model) {
    if(!BVStaff_Level(playerid,3) || !BVAdminWorld_Exterior(playerid) || !BVAdminWorld_CarModel(playerid,model))return false;
    if(gAdminCarLast[playerid] && gettime()-gAdminCarLast[playerid]<5)return false;
    new Float:x,Float:y,Float:z;if(!BVAdminWorld_Position(playerid,x,y,z))return false;
    new detail[64];format(detail,sizeof detail,"model:%d",model);
    if(!BV_Audit(gA[playerid][aID],"staff_temp_vehicle",detail))return false;
    new vehicle=CreateVehicle(model,x+3.0,y,z+0.8,90.0,0,1,-1);
    if(vehicle==INVALID_VEHICLE_ID || vehicle==0)return false;
    if(gVehicle[playerid]!=INVALID_VEHICLE_ID && gVehicle[playerid]!=0)DestroyVehicle(gVehicle[playerid]);
    gVehicle[playerid]=vehicle;gAdminCarLast[playerid]=gettime();PutPlayerInVehicle(playerid,vehicle,0);return true;
}

stock BV4_ClearSecurity(playerid) {
    gPassEpoch[playerid]++;gPassPhase[playerid]=0;gPassStarted[playerid]=0;
    for(new k=0;k<65;k++)gPassPending[playerid][k]=0;
    for(new k=0;k<61;k++)gPassOldHash[playerid][k]=0;
}
stock BV4_PasswordStart(playerid) {
    if(!BVAuth_Logged(playerid) || !BVAuth_Rate(playerid))return;
    BV4_ClearSecurity(playerid);gPassPhase[playerid]=1;gPassStarted[playerid]=gettime();
    ShowPlayerDialog(playerid,BV_D_PASS_OLD,DIALOG_STYLE_PASSWORD,"Смена пароля","Введите текущий пароль аккаунта. Административный пароль задаётся отдельно через /alogin.","Проверить","Отмена");
}
forward BV4_PasswordVerified(playerid,bool:success,epoch,authEpoch,account);
public BV4_PasswordVerified(playerid,bool:success,epoch,authEpoch,account) {
    if(!IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || gA[playerid][aID]!=account || gAuthEpoch[playerid]!=authEpoch || gPassEpoch[playerid]!=epoch || gPassPhase[playerid]!=2)return 1;
    if(!success){BV4_ClearSecurity(playerid);BV_Audit(account,"password_change_denied");SendClientMessage(playerid,COLOR_INFO,"Текущий пароль неверный. Пароль не изменён.");return 1;}
    gPassPhase[playerid]=3;
    ShowPlayerDialog(playerid,BV_D_PASS_NEW,DIALOG_STYLE_PASSWORD,"Новый пароль","Придумайте новый пароль аккаунта (8–32 символа).","Продолжить","Отмена");return 1;
}
forward BV4_PasswordHashed(playerid,epoch,authEpoch,account);
public BV4_PasswordHashed(playerid,epoch,authEpoch,account) {
    if(!IsPlayerConnected(playerid) || !BVAuth_Logged(playerid) || gA[playerid][aID]!=account || gAuthEpoch[playerid]!=authEpoch || gPassEpoch[playerid]!=epoch || gPassPhase[playerid]!=5)return 1;
    new hash[61],query[400],changed; bcrypt_get_hash(hash);
    if(!BVAuth_ValidHash(hash) || !BV_Begin()){BV4_ClearSecurity(playerid);SendClientMessage(playerid,COLOR_INFO,"Пароль не изменён: хранилище недоступно.");return 1;}
    format(query,sizeof query,"UPDATE accounts SET password_hash='%s',updated_at=%d WHERE id=%d AND password_hash='%s'",hash,gettime(),account,gPassOldHash[playerid]);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(account,"password_changed") || !BV_Commit()){
        BV_Rollback();BV4_ClearSecurity(playerid);SendClientMessage(playerid,COLOR_INFO,"Не удалось сохранить пароль. Предыдущий пароль действует.");return 1;
    }
    format(gAuthHash[playerid],61,"%s",hash);BV4_ClearSecurity(playerid);BVStaff_Close(playerid);
    SendClientMessage(playerid,COLOR_INFO,"Пароль аккаунта изменён. Административная сессия завершена; при необходимости /alogin.");return 1;
}

stock BV4_DialogID(playerid,action,target=0) {
    gMenuSerial[playerid]=(gMenuSerial[playerid]+1)%400;gMenuDialog[playerid]=4200+gMenuSerial[playerid];
    gMenuAction[playerid]=action;gMenuTarget[playerid]=target;return gMenuDialog[playerid];
}
stock BV4_Menu(playerid) {
    BVJournal_Reset(playerid);
    BV4_ClearSecurity(playerid);
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,1),DIALOG_STYLE_LIST,"Меню игрока","Статистика\nБезопасность\nВвод промокода\nИнвентарь\nРаботы\nОрганизация\nНавигатор GPS\nЛичный транспорт\nАвтосалон\nРусский ник\nПомощь и репорт\nДонат-магазин\nVIP и резерв\nБанк\nДокументы\nВодительские права\nМои наказания\nСемья\nЖильё\nПервые шаги\nТелефон\nКуда дальше?\nЖурнал дел\nГородская жизнь\nСезонный пропуск","Выбрать","Закрыть");
}
stock BV4_City(playerid) {
    if(!BVAuth_Logged(playerid) || !gEntered[playerid] || !gSpawned[playerid])return;
    BVAds_Reset(playerid);BVCal_Reset(playerid);BVCommunity_Reset(playerid);BVJournal_Reset(playerid);BVJobCancel_Reset(playerid);
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV4_CITY_ACTION),DIALOG_STYLE_LIST,"Городская жизнь",
        "Доска объявлений\nГородские голосования\nСовместные RP-сцены\nГородское такси\nАльбом города\nГородская линия Л1\nКалендарь событий","Открыть","Назад");
}
stock BV4_Help(playerid) {
    if(!BVAuth_Logged(playerid) || !gEntered[playerid])return;
    BV4_ClearSecurity(playerid);
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,BV4_HELP_ACTION),DIALOG_STYLE_LIST,"Куда дальше?",
        "Первые шаги (/quests)\nЗаработать (/jobs)\nНайти место (/gps)\nОткрыть банк (/bank)\nСемья (/family)\nИгровой телефон (/phone)\nГородские услуги (/business services)\nЛичный транспорт и топливо (/mycars)\nПомощь администратора (/report)",
        "Открыть","Закрыть");
}
stock BV4_HelpOpen(playerid,item) {
    if(!gEntered[playerid])return;
    switch(item){
        case 0:BVQuest_Show(playerid);
        case 1:BVJobs_Menu(playerid);
        case 2:BV2_Command(playerid,"/gps");
        case 3:BVBank_Menu(playerid);
        case 4:BVFamily_Menu(playerid);
        case 5:BVPhone_Info(playerid);
        case 6:BVBusiness_Command(playerid,"/business services");
        case 7:BVDealer_Garage(playerid);
        case 8:BVStage_Command(playerid,"/report");
    }
}
stock BV4_Stats(playerid) {
    new name[25],body[500];BVName_GetDisplay(playerid,name,sizeof name);
    format(body,sizeof body,"%s\nАккаунт #%d · онлайн ID %d\nУровень: %d\nОпыт: %d / %d\nНаличные: %d руб.\nБанк: %d руб.\nВремя в игре: %d мин.\nПостоянный скин: %d",name,gA[playerid][aID],playerid,gA[playerid][aLevel],gA[playerid][aXP],BV_XP_PER_LEVEL,gA[playerid][aCash],gA[playerid][aBank],gA[playerid][aPlaySeconds]/60,gA[playerid][aSkin]);
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,2),DIALOG_STYLE_MSGBOX,"Статистика персонажа",body,"Назад","");
}
stock bool:BV4_PromoCode(const code[]) {
    new n=strlen(code);if(n<3 || n>24)return false;
    for(new k=0;k<n;k++)if(!(code[k]>='A' && code[k]<='Z' || code[k]>='0' && code[k]<='9' || code[k]=='_'))return false;
    return true;
}
stock bool:BV4_CreatePromo(playerid,const code[],reward,limit) {
    if(!BVStaff_Level(playerid,6) || !BV4_PromoCode(code) || reward<1 || reward>1000000 || limit<1 || limit>10000 || !BV_Begin())return false;
    new query[300];format(query,sizeof query,"INSERT INTO promo_codes(code,reward,uses_left,created_by,created_at) VALUES('%s',%d,%d,%d,%d)",code,reward,limit,gA[playerid][aID],gettime());
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"promo_created",code) || !BV_Commit()){BV_Rollback();return false;}
    return true;
}
stock bool:BV4_Redeem(playerid,const code[]) {
    if(!BVAuth_Logged(playerid) || !BV4_PromoCode(code) || !BV_Begin())return false;
    new query[350],promo,reward,changes,cash,account=gA[playerid][aID];
    format(query,sizeof query,"SELECT id,reward FROM promo_codes WHERE code='%s' AND uses_left>0",code);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    promo=BVDB_Int(r,"id");reward=BVDB_Int(r,"reward");BVDB_Free(r);
    format(query,sizeof query,"INSERT INTO promo_claims(account_id,promo_id,at) VALUES(%d,%d,%d)",account,promo,gettime());
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE promo_codes SET uses_left=uses_left-1 WHERE id=%d AND uses_left>0",promo);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1){BV_Rollback();return false;}
    new key[80];format(key,sizeof key,"promo:%d:%d",account,promo);
    format(query,sizeof query,"SELECT cash AS value FROM accounts WHERE id=%d",account);
    if(!BV_Int(query,cash) || !BVWallet_InTxCredit(account,reward,key,"promo_pay") || !BV_Audit(account,"promo_redeemed",code) || !BV_Commit()){BV_Rollback();return false;}
    gA[playerid][aCash]=cash+reward;ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);return true;
}

enum BV_DEALER_QUOTE {dqDialog,dqAccount,dqSession,dqEpoch,dqExpires,dqVenue,dqRevision}
new gDealerQuote[MAX_PLAYERS][BV_DEALER_QUOTE];
stock BVDealer_LegacyShowroom(name[],size,&Float:x,&Float:y,&Float:z) {
    x=gSites[7][sX];y=gSites[7][sY];z=gSites[7][sZ];format(name,size,"Общий автосалон");
}
public bool:BVDealer_Model(model) {return model==400 || model==401 || model==402 || model==404 || model==405 || model==411 || model==420;}
stock bool:BVDealer_Ready(playerid,row) {return gDealer[row][dRuntime]>0 && (gDealer[row][dRuntime]==411 || gExpandedProfile[playerid]);}
stock bool:BVDealer_Near(playerid,Float:x,Float:y,Float:z) {
    new age=gettime()-gLastPacket[playerid];
    return BVAuth_Logged(playerid) && gEntered[playerid] && gSpawned[playerid] && gA[playerid][aHealth]>0.0 &&
        !gStaffFrozen[playerid] && GetPlayerState(playerid)==PLAYER_STATE_ONFOOT && GetPlayerInterior(playerid)==0 &&
        GetPlayerVirtualWorld(playerid)==0 && age>=0 && age<=3 && IsPlayerInRangeOfPoint(playerid,15.0,x,y,z);
}
// Local price bands, not historical dealership locations. The original row index
// remains the database identity and the only target used by the purchase action.
stock BVDealer_Tier(row) {
    if(gDealer[row][dPrice]<500000)return 0;
    if(gDealer[row][dPrice]<5000000)return 1;
    return 2;
}
stock BVDealer_Row(tier,visible) {
    if(tier<0 || tier>=sizeof gDealerTierTitle || visible<0)return -1;
    for(new row=0;row<sizeof gDealer;row++){
        if(BVDealer_Tier(row)!=tier)continue;
        if(visible==0)return row;
        visible--;
    }
    return -1;
}
stock BVDealer_Menu(playerid) {
    static const labels[][]={"Бюджетный · меньше 500 000","Средний · 500 000–4 999 999","Премиум · от 5 000 000"};
    new body[380],line[106],marker,revision,name[29],Float:x,Float:y,Float:z;
    for(new tier=0;tier<sizeof gDealerTierTitle;tier++){
        if(BVDealer_ResolveShowroom(tier,marker,revision,name,sizeof name,x,y,z))
            format(line,sizeof line,"%s · GPS %d%s\n",labels[tier],marker,revision ? "":" (общая точка)");
        else format(line,sizeof line,"%s · точка закрыта\n",labels[tier]);
        strcat(body,line,sizeof body);
    }
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,13),DIALOG_STYLE_LIST,"Автосалоны · /dealer gps 1–3",body,"Открыть","Закрыть");
}
stock BVDealer_Catalog(playerid,tier) {
    if(tier<0 || tier>=sizeof gDealerTierTitle)return;
    new body[1800],line[150],title[100],marker,revision,name[29],Float:x,Float:y,Float:z;
    new bool:open=BVDealer_ResolveShowroom(tier,marker,revision,name,sizeof name,x,y,z);
    strcat(body,"Модель\tЦена, руб.\tДоступность\n",sizeof body);
    for(new visible=0,row;(row=BVDealer_Row(tier,visible))!=-1;visible++){
        format(line,sizeof line,"%s\t%d\t%s\n",gDealer[row][dName],gDealer[row][dPrice],
            !open ? "Автосалон закрыт" : BVDealer_Ready(playerid,row) ? "Купить" :
            gDealer[row][dRuntime]>0 ? "Нужен пакет моделей":"Модель ещё не перенесена");
        strcat(body,line,sizeof body);
    }
    if(open)format(title,sizeof title,"%s · GPS %d",gDealerTierTitle[tier],marker);
    else format(title,sizeof title,"%s · закрыт",gDealerTierTitle[tier]);
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,10,tier),DIALOG_STYLE_TABLIST_HEADERS,title,body,"Выбрать","Назад");
}
stock bool:BVDealer_Buy(playerid,row,expectedVenue=-1,expectedRevision=-1) {
    if(row<0 || row>=sizeof gDealer || !BVDealer_Ready(playerid,row) || !BVAuth_Logged(playerid) || !BV_Begin())return false;
    new marker,revision,name[29],Float:x,Float:y,Float:z;
    if(!BVDealer_ResolveShowroom(BVDealer_Tier(row),marker,revision,name,sizeof name,x,y,z) ||
       (expectedVenue>=0 && (marker!=expectedVenue || revision!=expectedRevision)) || !BVDealer_Near(playerid,x,y,z)){
        BV_Rollback();return false;
    }
    new account=gA[playerid][aID],query[450],cash,count,changes,vehicle;
    format(query,sizeof query,"SELECT count(*) AS value FROM owned_vehicles WHERE account_id=%d",account);
    if(!BV_Int(query,count) || count>=BVVIP_Slots(account)){BV_Rollback();return false;}
    format(query,sizeof query,"SELECT cash AS value FROM accounts WHERE id=%d",account);
    if(!BV_Int(query,cash) || cash<gDealer[row][dPrice]){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO owned_vehicles(account_id,catalog_row,source_model,runtime_model,price,created_at) VALUES(%d,%d,%d,%d,%d,%d)",account,row,gDealer[row][dSource],gDealer[row][dRuntime],gDealer[row][dPrice],gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",vehicle)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",gDealer[row][dPrice],account,gDealer[row][dPrice]);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT INTO wallet_ledger(account_id,operation_key,amount,cause,at) VALUES(%d,'vehicle:%d',%d,'vehicle_buy',%d)",account,vehicle,-gDealer[row][dPrice],gettime());
    if(!BV_SQL(query) || !BV_Audit(account,"vehicle_bought",gDealer[row][dName]) || !BV_Commit()){BV_Rollback();return false;}
    gA[playerid][aCash]=cash-gDealer[row][dPrice];ResetPlayerMoney(playerid);GivePlayerMoney(playerid,gA[playerid][aCash]);return true;
}
stock bool:BVDealer_ShowQuote(playerid,row) {
    new marker,revision,name[29],body[470],Float:x,Float:y,Float:z;
    if(row<0 || row>=sizeof gDealer || !BVAuth_Logged(playerid) || !gEntered[playerid] || gA[playerid][aSession]<1 ||
       !BVDealer_Ready(playerid,row) || !BVDealer_ResolveShowroom(BVDealer_Tier(row),marker,revision,name,sizeof name,x,y,z))return false;
    new dialogID=BV4_DialogID(playerid,11,row);
    gDealerQuote[playerid][dqDialog]=dialogID;gDealerQuote[playerid][dqAccount]=gA[playerid][aID];
    gDealerQuote[playerid][dqSession]=gA[playerid][aSession];gDealerQuote[playerid][dqEpoch]=gAuthEpoch[playerid];
    gDealerQuote[playerid][dqExpires]=gettime()+60;gDealerQuote[playerid][dqVenue]=marker;gDealerQuote[playerid][dqRevision]=revision;
    format(body,sizeof body,"%s\nЦена: %d руб.\nЦена из исторической выборки R01; скидки не применяются.\nМесто: %s (GPS %d). Подойдите пешком на 15 м.\nЛимит: 3 машины, с VIP 4/5/6.",gDealer[row][dName],gDealer[row][dPrice],name,marker);
    ShowPlayerDialog(playerid,dialogID,DIALOG_STYLE_MSGBOX,"Подтверждение покупки",body,"Купить","Назад");return true;
}
stock bool:BVDealer_Confirm(playerid,dialogID,row) {
    if(dialogID!=gDealerQuote[playerid][dqDialog])return false;
    gDealerQuote[playerid][dqDialog]=0;
    if(gDealerQuote[playerid][dqAccount]!=gA[playerid][aID] || gDealerQuote[playerid][dqSession]!=gA[playerid][aSession] ||
       gDealerQuote[playerid][dqEpoch]!=gAuthEpoch[playerid] || gettime()>=gDealerQuote[playerid][dqExpires])return false;
    return BVDealer_Buy(playerid,row,gDealerQuote[playerid][dqVenue],gDealerQuote[playerid][dqRevision]);
}
stock bool:BVDealer_ClientModel(playerid,model) {
    return BVDealer_Model(model) && (model==411 || gExpandedProfile[playerid]);
}
stock BVDealer_Garage(playerid) {
    gGaragePark[playerid][gpOwned]=0;
    if(!BVAuth_Logged(playerid))return;
    new world,epoch,active=BVFuel_GarageIdentity(playerid,world,epoch),bool:shown;
    new query[450],body[1100]="Машина\tМодели\tТопливо\n",line[145],name[36],tank[23];
    format(query,sizeof query,"SELECT o.id,o.catalog_row,o.runtime_model,EXISTS(SELECT 1 FROM used_car_lots l WHERE l.owned_id=o.id AND l.state=0) AS listed,COALESCE(f.units,%d) AS fuel FROM owned_vehicles o LEFT JOIN vehicle_fuel f ON f.owned_id=o.id WHERE o.account_id=%d AND o.id>0 ORDER BY o.id LIMIT 6",BV_FUEL_CAPACITY,gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return;
    for(new k=0;k<6;k++)gGarageRows[playerid][k]=0;
    new n=BVDB_Rows(r);if(n==0){BVDB_Free(r);ShowPlayerDialog(playerid,BV4_DialogID(playerid,2),DIALOG_STYLE_MSGBOX,"Личный транспорт","Пока нет машины. /dealer — автосалоны, /usedcars — машины с пробегом.","Назад","");return;}
    for(new k=0;k<n && k<6;k++){
        new row=BVDB_Int(r,"catalog_row"),model=BVDB_Int(r,"runtime_model");gGarageRows[playerid][k]=BVDB_Int(r,"id");
        if(row>=0 && row<sizeof gDealer && gDealer[row][dRuntime]==model)format(name,sizeof name,"%s",gDealer[row][dName]);
        else format(name,sizeof name,"Модель #%d",model);
        // Render one line for every stored ID, including an imported catalog mismatch.
        new units=BVDB_Int(r,"fuel");
        if(units>=0 && units<=BV_FUEL_CAPACITY)format(tank,sizeof tank,"%d / %d",units,BV_FUEL_CAPACITY);
        else format(tank,sizeof tank,"Нет данных");
        new bool:live=active>0 && gGarageRows[playerid][k]==active;
        if(live)shown=true;
        format(line,sizeof line,"#%d · %s%s\t%s\t%s\n",gGarageRows[playerid][k],name,live ? " · в мире":"",
            BVDB_Int(r,"listed") ? "На авторынке":BVDealer_ClientModel(playerid,model) ? "Поддерживается":BVDealer_Model(model) ? "Нужен пакет":"Не поддерживается",tank);
        strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    if(shown){
        gGaragePark[playerid][gpRow]=n;gGaragePark[playerid][gpOwned]=active;
        gGaragePark[playerid][gpWorld]=world;gGaragePark[playerid][gpCarEpoch]=epoch;
        gGaragePark[playerid][gpAccount]=gA[playerid][aID];gGaragePark[playerid][gpSession]=gA[playerid][aSession];
        gGaragePark[playerid][gpAuthEpoch]=gAuthEpoch[playerid];
        strcat(body,"Припарковать активную\tРядом с машиной\t—",sizeof body);
    }
    ShowPlayerDialog(playerid,BV4_DialogID(playerid,12),DIALOG_STYLE_TABLIST_HEADERS,"Личный транспорт · рынок /usedcars",body,shown ? "Выбрать":"Вызвать","Закрыть");
}
forward bool:BVFuel_ParkBound(playerid,owned,world,epoch);
stock bool:BVDealer_ParkDisplayed(playerid) {
    new owned=gGaragePark[playerid][gpOwned];gGaragePark[playerid][gpOwned]=0;
    return owned>0 &&
        gGaragePark[playerid][gpAccount]==gA[playerid][aID] && gGaragePark[playerid][gpSession]==gA[playerid][aSession] &&
        gGaragePark[playerid][gpAuthEpoch]==gAuthEpoch[playerid] &&
        BVFuel_ParkBound(playerid,owned,gGaragePark[playerid][gpWorld],gGaragePark[playerid][gpCarEpoch]);
}
stock bool:BVDealer_Call(playerid,owned) {
    if(owned<=0 || !BVAuth_Logged(playerid) || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0 || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT || GetPlayerInterior(playerid)!=0 || GetPlayerVirtualWorld(playerid)!=0 || gettime()-gLastPacket[playerid]>3)return false;
    if(gGarageLast[playerid] && gettime()-gGarageLast[playerid]<10)return false;
    new query[250],model;format(query,sizeof query,"SELECT runtime_model AS value FROM owned_vehicles WHERE account_id=%d AND id=%d AND NOT EXISTS(SELECT 1 FROM used_car_lots WHERE owned_id=owned_vehicles.id AND state=0)",gA[playerid][aID],owned);
    if(!BV_Int(query,model) || !BVDealer_ClientModel(playerid,model))return false;
    // Repeated calls never clone a car or delete an occupied world vehicle.
    if(gOwnedWorld[playerid]!=0 && gOwnedWorld[playerid]!=INVALID_VEHICLE_ID){
        if(IsValidVehicle(gOwnedWorld[playerid]))return false;
        gOwnedWorld[playerid]=INVALID_VEHICLE_ID;
    }
    new units;if(!BVFuel_Read(gA[playerid][aID],owned,units))return false;
    new Float:x,Float:y,Float:z;GetPlayerPos(playerid,x,y,z);
    new world=CreateVehicle(model,x+4.0,y,z+0.8,90.0,0,1,-1);
    if(world==0 || world==INVALID_VEHICLE_ID)return false;
    gOwnedWorld[playerid]=world;gGarageLast[playerid]=gettime();BVFuel_Bind(playerid,owned,world,units);return true;
}
stock BV4_Cleanup(playerid) {
    BVUsed_Reset(playerid);
    BVTaxi_Depart(playerid);BVShuttle_Reset(playerid);BVLand_Reset(playerid);
    BVCal_Reset(playerid);BVCommunity_Reset(playerid);BVAds_Reset(playerid);BVScene_Reset(playerid);
    BVJournal_Reset(playerid);BVJobCancel_Reset(playerid);gGaragePark[playerid][gpOwned]=0;
    gDealerQuote[playerid][dqDialog]=0;
    gExpandedProfile[playerid]=false;
    BV4_ClearSecurity(playerid);gMenuDialog[playerid]=0;gMenuAction[playerid]=0;
    BVFuel_Clear(playerid);
    if(gOwnedWorld[playerid]!=0 && gOwnedWorld[playerid]!=INVALID_VEHICLE_ID)DestroyVehicle(gOwnedWorld[playerid]);gOwnedWorld[playerid]=INVALID_VEHICLE_ID;
    gGarageLast[playerid]=0;gAdminCarLast[playerid]=0;
}

stock BV4_Dialog(playerid,dialogid,response,listitem,const input[]) {
    if(!BVAuth_Logged(playerid))return 0;
    if(BVJournal_Dialog(playerid,dialogid,response,listitem))return 1;
    if(dialogid==BV_D_PASS_OLD || dialogid==BV_D_PASS_NEW || dialogid==BV_D_PASS_CONFIRM){
        if(!response){BV4_ClearSecurity(playerid);return 1;}
        if(gPassPhase[playerid]==0 || gettime()-gPassStarted[playerid]>120){BV4_ClearSecurity(playerid);return 1;}
        new encoded[65];
        if(!BVAuth_Password(input,encoded,sizeof encoded)){BV4_ClearSecurity(playerid);SendClientMessage(playerid,COLOR_INFO,"Пароль должен содержать 8–32 символа. Повторите через /mm.");return 1;}
        if(dialogid==BV_D_PASS_OLD && gPassPhase[playerid]==1){
            if(!BVAuth_Rate(playerid)){BV4_ClearSecurity(playerid);return 1;}
            new query[170];format(query,sizeof query,"SELECT password_hash FROM accounts WHERE id=%d",gA[playerid][aID]);new DBResult:r=BVDB_Query(gDatabase,query);
            if(!r){BV4_ClearSecurity(playerid);return 1;}
            BVDB_String(r,"password_hash",gPassOldHash[playerid],61);BVDB_Free(r);
            gPassPhase[playerid]=2;
            if(!bcrypt_verify(playerid,"BV4_PasswordVerified",encoded,gPassOldHash[playerid],"ddd",gPassEpoch[playerid],gAuthEpoch[playerid],gA[playerid][aID]))BV4_ClearSecurity(playerid);
        }
        else if(dialogid==BV_D_PASS_NEW && gPassPhase[playerid]==3){
            format(gPassPending[playerid],65,"%s",encoded);gPassPhase[playerid]=4;
            ShowPlayerDialog(playerid,BV_D_PASS_CONFIRM,DIALOG_STYLE_PASSWORD,"Подтверждение пароля","Повторите новый пароль аккаунта.","Сохранить","Отмена");
        }
        else if(dialogid==BV_D_PASS_CONFIRM && gPassPhase[playerid]==4){
            if(strcmp(encoded,gPassPending[playerid])){BV4_ClearSecurity(playerid);SendClientMessage(playerid,COLOR_INFO,"Пароли не совпали. Предыдущий пароль действует.");}
            else {gPassPhase[playerid]=5;if(!bcrypt_hash(playerid,"BV4_PasswordHashed",encoded,BV_BCRYPT_COST,"ddd",gPassEpoch[playerid],gAuthEpoch[playerid],gA[playerid][aID]))BV4_ClearSecurity(playerid);}
        }
        for(new k=0;k<65;k++)encoded[k]=0;return 1;
    }
    if(dialogid!=gMenuDialog[playerid] || dialogid<4200 || dialogid>=4600)return 0;
    new action=gMenuAction[playerid],target=gMenuTarget[playerid];gMenuDialog[playerid]=0;gMenuAction[playerid]=0;
    if(BVFamily_Dialog(playerid,action,target,response,listitem,input))return 1;
    if(!response){
        if(action==BV4_CITY_ACTION)BV4_Menu(playerid);
        else if(action==10)BVDealer_Menu(playerid);
        else if(action==11 && target>=0 && target<sizeof gDealer){gDealerQuote[playerid][dqDialog]=0;BVDealer_Catalog(playerid,BVDealer_Tier(target));}
        return 1;
    }
    if(action==1){
        switch(listitem){
            case 0:BV4_Stats(playerid);
            case 1:ShowPlayerDialog(playerid,BV4_DialogID(playerid,3),DIALOG_STYLE_LIST,"Безопасность аккаунта","Изменить пароль аккаунта\nЗавершить административную сессию","Выбрать","Закрыть");
            case 2:ShowPlayerDialog(playerid,BV4_DialogID(playerid,4),DIALOG_STYLE_INPUT,"Промокод","Введите действующий код (A–Z, 0–9, _). Каждый код используется аккаунтом один раз.","Активировать","Отмена");
            case 3:BVStage_Command(playerid,"/inv");
            case 4:BVJobs_Menu(playerid);
            case 5:BVOrg_Menu(playerid);
            case 6:BV2_Command(playerid,"/gps");
            case 7:BVDealer_Garage(playerid);
            case 8:BVDealer_Menu(playerid);
            case 9:BVName_Command(playerid,"/nick");
            case 10:BVStage_Command(playerid,"/report");
            case 11:BV5_Shop(playerid);
            case 12:BVVIP_Menu(playerid);
            case 13:BVBank_Menu(playerid);
            case 14:BVDocs_Show(playerid,playerid);
            case 15:BVLicense_Menu(playerid);
            case 16:BVMod_History(playerid,gA[playerid][aID]);
            case 17:BVFamily_Menu(playerid);
            case 18:BVHousing_Browse(playerid);
            case 19:BVQuest_Show(playerid);
            case 20:BVPhone_Info(playerid);
            case 21:BV4_Help(playerid);
            case 22:BVJournal_Show(playerid);
            case 23:BV4_City(playerid);
            case 24:BVBP_Menu(playerid);
        }
    }
    else if(action==BV4_CITY_ACTION){
        switch(listitem){
            case 0:BVAds_Menu(playerid);
            case 1:BVCommunity_Show(playerid);
            case 2:BVScene_Command(playerid,"/scene");
            case 3:BVTaxi_Show(playerid);
            case 4:BVLand_Menu(playerid);
            case 5:BVShuttle_Show(playerid);
            case 6:BVCal_Menu(playerid);
        }
    }
    else if(action==BV4_HELP_ACTION)BV4_HelpOpen(playerid,listitem);
    else if(action==2)BV4_Menu(playerid);
    else if(action==3){if(listitem==0)BV4_PasswordStart(playerid);else if(listitem==1){BVStaff_Close(playerid);BV4_Menu(playerid);}}
    else if(action==4)SendClientMessage(playerid,COLOR_INFO,BV4_Redeem(playerid,input) ? "Промокод активирован. Деньги зачислены и сохранены.":"Код не найден, уже использован, исчерпан или выплата недоступна.");
    else if(action==13)BVDealer_Catalog(playerid,listitem);
    else if(action==10){
        new row=BVDealer_Row(target,listitem);
        if(row<0){BVDealer_Catalog(playerid,target);return 1;}
        if(!gDealer[row][dRuntime]){
            SendClientMessage(playerid,COLOR_INFO,"Цена перенесена в каталог. Продажа этой модели откроется после адаптации её геометрии и физики.");
            BVDealer_Catalog(playerid,target);
        }
        else if(!BVDealer_Ready(playerid,row)){
            SendClientMessage(playerid,COLOR_INFO,"Установите IPA0.21 с пакетом моделей. Текущий клиент не поддерживает эту машину.");
            BVDealer_Catalog(playerid,target);
        }
        else if(!BVDealer_ShowQuote(playerid,row))SendClientMessage(playerid,COLOR_INFO,"Точка этого класса сейчас закрыта.");
    }
    else if(action==11)SendClientMessage(playerid,COLOR_INFO,BVDealer_Confirm(playerid,dialogid,target) ?
        "Транспорт куплен. /mycars — вызвать личную машину.":"Покупка отклонена. Проверьте деньги, лимит и актуальную точку класса. /dealer");
    else if(action==12 && response==1){
        if(gGaragePark[playerid][gpOwned]>0 && listitem==gGaragePark[playerid][gpRow]){
            SendClientMessage(playerid,COLOR_INFO,BVDealer_ParkDisplayed(playerid) ? "Активная машина припаркована." :
                "Не удалось припарковать. Встаньте рядом с пустой неподвижной машиной и откройте /mycars заново.");
        }else if(listitem>=0 && listitem<6)SendClientMessage(playerid,COLOR_INFO,BVDealer_Call(playerid,gGarageRows[playerid][listitem]) ?
            "Ваш транспорт появился рядом.":"Вызов недоступен: проверьте состояние машины, пакет моделей и положение. Для машины на рынке: /usedcars mine.");
    }
    return 1;
}
stock BV4_Command(playerid,const cmd[]) {
    new cursor=0,head[32],one[32],two[32],three[32],a,b;
    if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/bvprofile",true)){gExpandedProfile[playerid]=!strcmp(cmd[cursor],"4");return 1;}
    if(!strcmp(head,"/mm",true)){if(!cmd[cursor])BV4_Menu(playerid);return 1;}
    if(!strcmp(head,"/city",true)){if(!cmd[cursor])BV4_City(playerid);return 1;}
    if(!strcmp(head,"/journal",true)){if(!cmd[cursor])BVJournal_Show(playerid);return 1;}
    if(!strcmp(head,"/stats",true)){BV4_Stats(playerid);return 1;}
    if(!strcmp(head,"/help",true)){if(!cmd[cursor])BV4_Help(playerid);return 1;}
    if(!strcmp(head,"/dealer",true) || !strcmp(head,"/autoshop",true))return BVDealer_ShowroomCommand(playerid,cmd);
    if(!strcmp(head,"/mycars",true)){BVDealer_Garage(playerid);return 1;}
    if(!strcmp(head,"/ao",true)){if(!BVStaff_Announce(playerid,cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,"/ao сообщение. Нужны /alogin, уровень 3+, до 80 символов и пауза между сообщениями.");return 1;}
    if(!strcmp(head,"/makeleader",true) || !strcmp(head,"/setleader",true)){
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Word(cmd,cursor,two,sizeof two) && !cmd[cursor] && BV2_Number(one,a) && BV2_Number(two,b);
        if(ok && !strcmp(head,"/makeleader",true)){
            if(a<0 || a>=MAX_PLAYERS || !IsPlayerConnected(a) || !BVAuth_Logged(a))ok=false;
            else a=gA[a][aID];
        }
        SendClientMessage(playerid,COLOR_INFO,ok && BVStaff_Leader(playerid,a,b) ? "Лидер назначен. Предыдущий лидер стал заместителем; действие записано.":"/makeleader ID_онлайн 1..3 или /setleader ID_аккаунта 1..3. Организации: 1 правительство, 2 полиция, 3 больница. Нужны /alogin и уровень 5+.");return 1;
    }
    if(!strcmp(head,"/car",true)){
        if(!cmd[cursor]){
            if(!BVAdminWorld_CarMenu(playerid))SendClientMessage(playerid,COLOR_INFO,"/car: нужны /alogin, уровень 3+ и улица пешком.");
            return 1;
        }
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && !cmd[cursor] && BV2_Number(one,a);
        SendClientMessage(playerid,COLOR_INFO,ok && BVStaff_Car(playerid,a) ? "Временный транспорт создан. Удаляется при завершении админ-сессии.":"/car 400|401|402|404|405|411|420. /alogin, уровень3+, пешком на улице, пауза5с. Новые модели требуют IPA0.21.");return 1;
    }
    if(!strcmp(head,"/skin",true) || !strcmp(head,"/setskin",true)){
        new target=playerid,bool:ok=BV2_Word(cmd,cursor,one,sizeof one);
        if(ok && !strcmp(head,"/setskin",true)){ok=BV2_Number(one,target) && BV2_Word(cmd,cursor,one,sizeof one);}
        ok=ok && !cmd[cursor];
        if(ok && !strcmp(one,"reset",true))a=-1;else ok=ok && BV2_Number(one,a);
        SendClientMessage(playerid,COLOR_INFO,ok && BVStaff_TempSkin(playerid,target,a) ? "Временный скин применён. Постоянный скин аккаунта не изменён.":"/skin ID|reset или /setskin игрок ID|reset. /alogin, уровень3+. Дополнительные скины требуют новый пакет моделей; 0 и 221 исключены.");return 1;
    }
    if(!strcmp(head,"/createpromo",true)){
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Word(cmd,cursor,two,sizeof two) && BV2_Word(cmd,cursor,three,sizeof three) && !cmd[cursor] && BV2_Number(two,a) && BV2_Number(three,b);
        SendClientMessage(playerid,COLOR_INFO,ok && BV4_CreatePromo(playerid,one,a,b) ? "Промокод создан.":"/createpromo CODE сумма_1..1000000 число_активаций_1..10000. Только авторизованный Основатель6, код A–Z/0–9/_ уникальный.");return 1;
    }
    return 0;
}


// === 07E. AUDITED STAFF ECONOMY, COINS AND OWN VIP OFFERS ===
// These prices, durations and benefits are our configuration, not original balance.
stock BV5_LoadGPS() {
    if(!gSiteDefaultsSaved){
        for(new k=0;k<sizeof gSites;k++){gSiteOriginal[k][0]=gSites[k][sX];gSiteOriginal[k][1]=gSites[k][sY];gSiteOriginal[k][2]=gSites[k][sZ];}
        gSiteDefaultsSaved=true;
    }
    for(new k=0;k<sizeof gSites;k++){gSites[k][sX]=gSiteOriginal[k][0];gSites[k][sY]=gSiteOriginal[k][1];gSites[k][sZ]=gSiteOriginal[k][2];}
    new DBResult:r=BVDB_Query(gDatabase,"SELECT site_id,x,y,z FROM gps_overrides");if(!r)return 0;
    new count=BVDB_Rows(r);
    for(new k=0;k<count;k++){
        new site=BVDB_Int(r,"site_id")-1;new Float:x=BVDB_Float(r,"x"),Float:y=BVDB_Float(r,"y"),Float:z=BVDB_Float(r,"z");
        if(site>=0 && site<sizeof gSites && x>=-3000.0 && x<=3000.0 && y>=-3000.0 && y<=3000.0 && z>=-50.0 && z<=1500.0){gSites[site][sX]=x;gSites[site][sY]=y;gSites[site][sZ]=z;}
        BVDB_Next(r);
    }
    BVDB_Free(r);return 1;
}
stock bool:BV5_SaveGPS(playerid,id,bool:reset,const input[]) {
    if(!BVStaff_Level(playerid,6) || id<1 || id>sizeof gSites)return false;
    new reason[101];if(!BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5)return false;
    new Float:x,Float:y,Float:z;
    if(!reset){
        if(!gSpawned[playerid] || gA[playerid][aHealth]<=0.0 || GetPlayerState(playerid)!=PLAYER_STATE_ONFOOT || GetPlayerInterior(playerid)!=0 || GetPlayerVirtualWorld(playerid)!=0 || gettime()-gLastPacket[playerid]>3)return false;
        GetPlayerPos(playerid,x,y,z);
        if(!(x>=-3000.0 && x<=3000.0 && y>=-3000.0 && y<=3000.0 && z>=-50.0 && z<=1500.0))return false;
    }
    if(!BV_Begin())return false;
    new query[350],detail[190];
    if(reset)format(query,sizeof query,"DELETE FROM gps_overrides WHERE site_id=%d",id);
    else format(query,sizeof query,"INSERT OR REPLACE INTO gps_overrides(site_id,x,y,z,updated_by,at) VALUES(%d,%.4f,%.4f,%.4f,%d,%d)",id,x,y,z,gA[playerid][aID],gettime());
    format(detail,sizeof detail,"site:%d reset:%d xyz:%.3f,%.3f,%.3f reason:%s",id,reset,x,y,z,reason);
    if(!BV_SQL(query) || !BV_Audit(gA[playerid][aID],"gps_config",detail) || !BV_Commit()){BV_Rollback();return false;}
    BV5_LoadGPS();
    if(gWorldPickupsReady){
        for(new k=0;k<3;k++){
            DestroyPickup(gSitePickups[k][0]);DestroyPickup(gSitePickups[k][1]);
        }
        BVWorld_Init();
    }
    for(new target=0;target<MAX_PLAYERS;target++)if(IsPlayerConnected(target) && BVAuth_Logged(target)){
        if(gNativeUI[target])BV2_SendPlaces(target);
        if(gGPSNext[target]==id)BV2_ApplyGPS(target,id);
    }
    return true;
}
enum BV_VIP_TIER {vName[16],vBonus}
new const gVIPOffers[][BV_VIP_TIER]={{"Silver",1000},{"Gold",2500},{"Platinum",5000}};
enum BV_VIP_OFFER {vSKU,vTier,vDays,vPrice}
new const gVIPShopOffers[][BV_VIP_OFFER]={
    {1,1,30,100},{2,2,30,250},{3,3,30,500},
    {101,1,7,24},{102,2,7,59},{103,3,7,117}
};

public bool:BV5_Migrate() {
    static const sql[][]={
        "CREATE TABLE IF NOT EXISTS account_coins(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),balance INTEGER NOT NULL DEFAULT 0 CHECK(balance BETWEEN 0 AND 1000000000))",
        "CREATE TABLE IF NOT EXISTS coin_ledger(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),operation_key TEXT NOT NULL UNIQUE,amount INTEGER NOT NULL,cause TEXT NOT NULL,at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS staff_adjustments(id INTEGER PRIMARY KEY AUTOINCREMENT,actor INTEGER NOT NULL REFERENCES accounts(id),session INTEGER NOT NULL,target INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 6),amount INTEGER NOT NULL,tier INTEGER NOT NULL,days INTEGER NOT NULL,reason_hex TEXT NOT NULL,status INTEGER NOT NULL DEFAULT 0 CHECK(status BETWEEN 0 AND 2),created_at INTEGER NOT NULL,applied_at INTEGER)",
        "CREATE TABLE IF NOT EXISTS vip_passes(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),tier INTEGER NOT NULL CHECK(tier BETWEEN 1 AND 3),days INTEGER NOT NULL CHECK(days BETWEEN 1 AND 365),used INTEGER NOT NULL DEFAULT 0 CHECK(used IN(0,1)),source_key TEXT NOT NULL UNIQUE,created_at INTEGER NOT NULL,activated_at INTEGER)",
        "CREATE INDEX IF NOT EXISTS vip_pass_owner ON vip_passes(account_id,used,id)",
        "CREATE TABLE IF NOT EXISTS account_vip(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),tier INTEGER NOT NULL CHECK(tier BETWEEN 1 AND 3),expires_at INTEGER NOT NULL,bonus_after INTEGER NOT NULL DEFAULT 0,pass_id INTEGER NOT NULL REFERENCES vip_passes(id))",
        "CREATE TABLE IF NOT EXISTS donate_orders(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),tier INTEGER NOT NULL CHECK(tier BETWEEN 1 AND 3),days INTEGER NOT NULL,cost INTEGER NOT NULL CHECK(cost>0),status INTEGER NOT NULL DEFAULT 0 CHECK(status BETWEEN 0 AND 2),created_at INTEGER NOT NULL,pass_id INTEGER REFERENCES vip_passes(id))",
        "UPDATE staff_adjustments SET status=2 WHERE status=0",
        "UPDATE donate_orders SET status=2 WHERE status=0",
        "CREATE TABLE IF NOT EXISTS gps_overrides(site_id INTEGER PRIMARY KEY CHECK(site_id BETWEEN 1 AND 8),x REAL NOT NULL,y REAL NOT NULL,z REAL NOT NULL,updated_by INTEGER NOT NULL REFERENCES accounts(id),at INTEGER NOT NULL)"
    };
    for(new k=0;k<sizeof sql;k++)if(!BV_SQL(sql[k]))return false;
    return true;
}
stock BV5_Coins(account) {
    new query[180],value;
    format(query,sizeof query,"SELECT COALESCE((SELECT balance FROM account_coins WHERE account_id=%d),0) AS value",account);
    return BV_Int(query,value) ? value:-1;
}
stock BVVIP_Get(account,&tier,&expires) {
    tier=0;expires=0;new query[200];format(query,sizeof query,"SELECT tier,expires_at FROM account_vip WHERE account_id=%d AND expires_at>%d",account,gettime());
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return 0;
    if(BVDB_Rows(r)==1){tier=BVDB_Int(r,"tier");expires=BVDB_Int(r,"expires_at");}
    BVDB_Free(r);return 1;
}
stock BVVIP_Refresh(playerid) {
    new tier,expires;if(BVAuth_Logged(playerid))BVVIP_Get(gA[playerid][aID],tier,expires);
    BVChat_SetVIP(playerid,tier);return tier;
}
stock BVVIP_Slots(account) {new tier,expires;BVVIP_Get(account,tier,expires);return 3+tier;}
stock BVVIP_ReserveCount(account) {
    new query[160],count;format(query,sizeof query,"SELECT count(*) AS value FROM vip_passes WHERE account_id=%d AND used=0",account);
    return BV_Int(query,count) ? count:20;
}
stock bool:BVVIP_InTxPass(account,tier,days,const key[]) {
    if(!gInTransaction || tier<1 || tier>3 || days<1 || days>365 || BVVIP_ReserveCount(account)>=20)return false;
    new query[300];format(query,sizeof query,"INSERT INTO vip_passes(account_id,tier,days,source_key,created_at) VALUES(%d,%d,%d,'%s',%d)",account,tier,days,key,gettime());
    return BV_SQL(query);
}
stock bool:BV5_InTxCoins(account,delta,const key[],const cause[]) {
    if(!gInTransaction || delta==0 || delta>1000000 || delta < -1000000)return false;
    new query[350],changed;
    format(query,sizeof query,"INSERT OR IGNORE INTO account_coins(account_id,balance) VALUES(%d,0)",account);
    if(!BV_SQL(query))return false;
    format(query,sizeof query,"UPDATE account_coins SET balance=balance+(%d) WHERE account_id=%d AND balance+(%d) BETWEEN 0 AND 1000000000",delta,account,delta);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1)return false;
    format(query,sizeof query,"INSERT INTO coin_ledger(account_id,operation_key,amount,cause,at) VALUES(%d,'%s',%d,'%s',%d)",account,key,delta,cause,gettime());return BV_SQL(query);
}
stock bool:BV5_InTxCash(account,delta,const key[]) {
    if(!gInTransaction || delta==0 || delta>100000000 || delta < -100000000)return false;
    new query[350],changed;
    format(query,sizeof query,"UPDATE accounts SET cash=cash+(%d) WHERE id=%d AND cash+(%d) BETWEEN 0 AND 2000000000",delta,account,delta);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1)return false;
    format(query,sizeof query,"INSERT INTO wallet_ledger(account_id,operation_key,amount,cause,at) VALUES(%d,'%s',%d,'staff_money',%d)",account,key,delta,gettime());return BV_SQL(query);
}
stock BV5_SyncCash(account) {
    new id=BV2_Online(account),query[150];
    if(id==INVALID_PLAYER_ID)return;
    format(query,sizeof query,"SELECT cash,bank FROM accounts WHERE id=%d",account);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return;
    if(BVDB_Rows(r)==1){gA[id][aCash]=BVDB_Int(r,"cash");gA[id][aBank]=BVDB_Int(r,"bank");ResetPlayerMoney(id);GivePlayerMoney(id,gA[id][aCash]);}
    BVDB_Free(r);
}
stock bool:BV5_StaffCan(playerid,kind) {
    if(kind<1 || kind>6)return false;
    return BVStaff_Level(playerid,kind==1 || kind==2 ? 5:6);
}
// Staff rank authorizes the actor only. A recipient does not need any
// staff rank or a minimum character level; the normal hierarchy still applies.
stock bool:BV5_TargetAllowed(playerid,account) {
    new actor=gA[playerid][aID],query[240],rolesAllowed;
    if(account<1 || actor<1)return false;
    if(account==actor)return true;
    format(query,sizeof query,"SELECT (SELECT role FROM staff_credentials WHERE account_id=%d)>COALESCE((SELECT role FROM staff_credentials WHERE account_id=%d),0) AS value",actor,account);
    return BV_Int(query,rolesAllowed) && rolesAllowed==1;
}
stock bool:BV5_TargetSession(slot,account,session,epoch) {
    return slot>=0 && slot<MAX_PLAYERS && account>0 && session>0 &&
        IsPlayerConnected(slot) && BVAuth_Logged(slot) && gEntered[slot] &&
        gA[slot][aID]==account && gA[slot][aSession]==session && gAuthEpoch[slot]==epoch;
}
stock BV5_ClearEdit(playerid) {
    gStaffEdit[playerid][seUntil]=0;gStaffEdit[playerid][seField]=0;
    gStaffEdit[playerid][seReason][0]=0;
}
stock BV5_CancelStaff(playerid) {
    if(gStaffOperation[playerid]>0){new query[240];format(query,sizeof query,"UPDATE staff_adjustments SET status=2 WHERE id=%d AND actor=%d AND status=0",gStaffOperation[playerid],gA[playerid][aID]);BV_SQL(query);}
    gStaffOperation[playerid]=0;gCashTarget[playerid][ctUntil]=0;
}
stock BV5_CancelOrder(playerid) {
    if(gDonateOrder[playerid]>0){new query[200];format(query,sizeof query,"UPDATE donate_orders SET status=2 WHERE id=%d AND account_id=%d AND status=0",gDonateOrder[playerid],gA[playerid][aID]);BV_SQL(query);}
    gDonateOrder[playerid]=0;
}
stock BV5_CloseStaff(playerid) {
    BVAdminWorld_Close(playerid);
    BV5_CancelStaff(playerid);BV5_ClearEdit(playerid);BVMarker_ClearReview(playerid);gModUntil[playerid]=0;gMapTeleportUntil[playerid]=0;gPromoRevokeUntil[playerid]=0;new actor=gA[playerid][aID];
    for(new id=0;id<MAX_PLAYERS;id++)if(gStaffFrozen[id] && (id==playerid || (actor>0 && gFreezeIssuer[id]==actor))){
        gStaffFrozen[id]=false;gFreezeIssuer[id]=0;if(IsPlayerConnected(id) && BVAuth_Logged(id) && gSpawned[id])TogglePlayerControllable(id,true);
    }
}
stock BV5_Reset(playerid) {BVBank_Cancel(playerid);gLicenseUntil[playerid]=0;BV5_CancelOrder(playerid);BV5_CloseStaff(playerid);gDonateDialog[playerid]=0;}
stock BV5_NewDialog(playerid,action,target=0) {
    gDonateSerial[playerid]=(gDonateSerial[playerid]+1)%400;gDonateDialog[playerid]=4600+gDonateSerial[playerid];
    gDonateAction[playerid]=action;gDonateTarget[playerid]=target;return gDonateDialog[playerid];
}
stock bool:BV5_Request(playerid,target,kind,amount,tier,days,const input[]) {
    if(!BV5_StaffCan(playerid,kind) || target<0 || target>=MAX_PLAYERS || !IsPlayerConnected(target) || !BVAuth_Logged(target))return false;
    if(!BV5_TargetAllowed(playerid,gA[target][aID]))return false;
    if(kind==1 && !BV5_TargetSession(target,gA[target][aID],gA[target][aSession],gAuthEpoch[target]))return false;
    new reason[101],hex[201];if(!BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5)return false;
    if(kind==1 || kind==2){if(amount<1 || amount>(BVStaff_Level(playerid,6) ? 100000000:1000000))return false;}
    if(kind==3 || kind==6){if(amount<1 || amount>1000000)return false;}
    if(kind==4 && (tier<1 || tier>3 || days<1 || days>365))return false;
    BV5_CancelStaff(playerid);BV_Hex(reason,hex,sizeof hex);if(!BV_Begin())return false;
    new query[600],operation;
    format(query,sizeof query,"INSERT INTO staff_adjustments(actor,session,target,kind,amount,tier,days,reason_hex,created_at) VALUES(%d,%d,%d,%d,%d,%d,%d,'%s',%d)",gA[playerid][aID],gStaffSession[playerid],gA[target][aID],kind,amount,tier,days,hex,gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",operation) || !BV_Commit()){BV_Rollback();return false;}
    gStaffOperation[playerid]=operation;
    if(kind==1){
        gCashTarget[playerid][ctSlot]=target;gCashTarget[playerid][ctSession]=gA[target][aSession];
        gCashTarget[playerid][ctEpoch]=gAuthEpoch[target];gCashTarget[playerid][ctUntil]=gettime()+BV_STAFF_ACTION_SECONDS;
    }
    new name[25],body[500];BVName_GetDisplay(target,name,sizeof name);
    format(body,sizeof body,"Игрок: %s[%d], аккаунт #%d\nОперация: %s\nСумма: %d\nVIP: категория %d, дней %d\nПричина: %s\n\nПодтвердите операцию. Она будет сохранена в журнале. Выдача VIP поступает в /back.",name,target,gA[target][aID],kind==1 ? "Выдать деньги":kind==2 ? "Изъять деньги":kind==3 ? "Выдать coins":kind==4 ? "Выдать VIP в резерв":kind==5 ? "Снять действующий VIP":"Изъять coins",amount,tier,days,reason);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,1,operation),DIALOG_STYLE_MSGBOX,"Подтверждение администратора",body,"Подтвердить","Отмена");return true;
}
stock bool:BV5_ApplyStaff(playerid,operation) {
    if(operation<1 || operation!=gStaffOperation[playerid] || !BV_Begin())return false;
    new query[350],kind,amount,tier,days,target,actor,session,status,changes;
    format(query,sizeof query,"SELECT * FROM staff_adjustments WHERE id=%d",operation);new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    kind=BVDB_Int(r,"kind");amount=BVDB_Int(r,"amount");tier=BVDB_Int(r,"tier");days=BVDB_Int(r,"days");target=BVDB_Int(r,"target");actor=BVDB_Int(r,"actor");session=BVDB_Int(r,"session");status=BVDB_Int(r,"status");BVDB_Free(r);
    if(status!=0 || actor!=gA[playerid][aID] || session!=gStaffSession[playerid] || !BV5_StaffCan(playerid,kind) || (kind<=2 && amount>(BVStaff_Level(playerid,6) ? 100000000:1000000)) || !BV5_TargetAllowed(playerid,target)){BV_Rollback();return false;}
    if(kind==1 && (gettime()>=gCashTarget[playerid][ctUntil] ||
        !BV5_TargetSession(gCashTarget[playerid][ctSlot],target,gCashTarget[playerid][ctSession],gCashTarget[playerid][ctEpoch]))){
        BV_Rollback();return false;
    }
    new key[64],bool:ok=false;format(key,sizeof key,"staff:%d",operation);
    switch(kind){
        case 1:ok=BV5_InTxCash(target,amount,key);
        case 2:ok=BV5_InTxCash(target,-amount,key);
        case 3:ok=BV5_InTxCoins(target,amount,key,"staff_credit");
        case 4:ok=BVVIP_InTxPass(target,tier,days,key);
        case 5:{format(query,sizeof query,"UPDATE account_vip SET expires_at=%d WHERE account_id=%d AND expires_at>%d",gettime(),target,gettime());ok=BV_SQL(query) && BV_Int("SELECT changes() AS value",changes) && changes==1;}
        case 6:ok=BV5_InTxCoins(target,-amount,key,"staff_debit");
    }
    format(query,sizeof query,"UPDATE staff_adjustments SET status=1,applied_at=%d WHERE id=%d AND status=0",gettime(),operation);
    new detail[100];format(detail,sizeof detail,"operation:%d target:%d kind:%d amount:%d",operation,target,kind,amount);
    if(!ok || !BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 || !BV_Audit(actor,"staff_economy",detail) || !BV_Commit()){BV_Rollback();return false;}
    gStaffOperation[playerid]=0;BV5_SyncCash(target);new id=BV2_Online(target);
    if(id!=INVALID_PLAYER_ID){BVVIP_Refresh(id);SendClientMessage(id,COLOR_INFO,kind==4 ? "VIP поступил в резерв. /back — активация.":"Администратор выполнил операцию по вашему аккаунту. Действие записано в журнале.");}
    return true;
}
// The field name used in SQL comes only from this allowlist, never the command.
stock bool:BV5_EditValue(field,value) {
    switch(field){
        case 1:return value>=1 && value<=1000;
        case 2:return value>=0 && value<BV_XP_PER_LEVEL;
        case 3:return value==1;
    }
    return false;
}
stock bool:BV5_EditRead(account,field,&value) {
    new query[180];
    if(field==3){value=BVStage_Qty(account,BV_ITEM_STAFF_CAP);return value>=0;}
    if(field!=1 && field!=2)return false;
    format(query,sizeof query,"SELECT %s AS value FROM accounts WHERE id=%d",field==1 ? "level" : "xp",account);
    return BV_Int(query,value);
}
stock bool:BV5_EditRequest(playerid,target,field,value,const input[]) {
    if(!BVStaff_Level(playerid,5) || target<0 || target>=MAX_PLAYERS ||
        !BV5_EditValue(field,value) || (field==3 && target!=playerid))return false;
    new account=gA[target][aID],reason[101],before;
    if(!BV5_TargetSession(target,account,gA[target][aSession],gAuthEpoch[target]) ||
        !BV5_TargetAllowed(playerid,account) || !BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 ||
        !BV5_EditRead(account,field,before) || before==value)return false;
    if(field==3){
        new count=BVStage_CountItems(account);
        if(before!=0 || count<0 || count>=BV_INVENTORY_SLOTS)return false;
    }
    BV5_ClearEdit(playerid);
    gStaffEdit[playerid][seField]=field;gStaffEdit[playerid][seValue]=value;gStaffEdit[playerid][seBefore]=before;
    gStaffEdit[playerid][seTarget]=target;gStaffEdit[playerid][seAccount]=account;gStaffEdit[playerid][seSession]=gA[target][aSession];
    gStaffEdit[playerid][seEpoch]=gAuthEpoch[target];gStaffEdit[playerid][seActor]=gA[playerid][aID];
    gStaffEdit[playerid][seStaffSession]=gStaffSession[playerid];gStaffEdit[playerid][seUntil]=gettime()+BV_STAFF_ACTION_SECONDS;
    format(gStaffEdit[playerid][seReason],101,"%s",reason);
    new body[380],name[25];BVName_GetDisplay(target,name,sizeof name);
    if(field==3)format(body,sizeof body,"Получатель: вы (аккаунт #%d)\nКепка администратора · 1 шт.\nПредмет появится в инвентаре. Экипировка и продажа не доступны.\nПричина: %s",account,reason);
    else format(body,sizeof body,"%s[%d] · аккаунт #%d\n%s: %d -> %d\nПричина: %s\n\nИзменение записывается в аудит.",name,target,account,field==1 ? "Уровень" : "Опыт",before,value,reason);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,BV_STAFF_EDIT_ACTION),DIALOG_STYLE_MSGBOX,
        field==3 ? "Выдать себе аксессуар" : "Изменить статистику",body,"Подтвердить","Отмена");
    return true;
}
stock bool:BV5_EditApply(playerid) {
    new field=gStaffEdit[playerid][seField],value=gStaffEdit[playerid][seValue],before=gStaffEdit[playerid][seBefore],
        slot=gStaffEdit[playerid][seTarget],account=gStaffEdit[playerid][seAccount],author=gStaffEdit[playerid][seActor],
        session=gStaffEdit[playerid][seSession],epoch=gStaffEdit[playerid][seEpoch],staffSession=gStaffEdit[playerid][seStaffSession],
        until=gStaffEdit[playerid][seUntil],reason[101];
    format(reason,sizeof reason,"%s",gStaffEdit[playerid][seReason]);BV5_ClearEdit(playerid);
    if(staffSession<1 || gettime()>=until || author!=gA[playerid][aID] || staffSession!=gStaffSession[playerid] ||
        !BV5_EditValue(field,value) || !BV_Begin())return false;
    new current,changes,query[250],detail[230];
    if(!BVStaff_Level(playerid,5) || !BV5_TargetSession(slot,account,session,epoch) ||
        !BV5_TargetAllowed(playerid,account) || !BV5_EditRead(account,field,current) || before!=current || current==value){
        BV_Rollback();return false;
    }
    if(field==3){
        new count=BVStage_CountItems(account);
        if(slot!=playerid || account!=author || current!=0 || count<0 || count>=BV_INVENTORY_SLOTS){BV_Rollback();return false;}
        format(query,sizeof query,"INSERT INTO inventory(account_id,item_id,qty) VALUES(%d,%d,1)",account,BV_ITEM_STAFF_CAP);
    }else{
        format(query,sizeof query,"UPDATE accounts SET %s=%d,updated_at=%d WHERE id=%d",field==1 ? "level" : "xp",value,gettime(),account);
    }
    format(detail,sizeof detail,"target:%d staff_session:%d field:%s old:%d new:%d reason:%s",
        account,staffSession,field==1 ? "level" : field==2 ? "xp" : "cap",before,value,reason);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 ||
        !BV_Audit(author,field==3 ? "staff_accessory" : "staff_stat",detail) || !BV_Commit()){BV_Rollback();return false;}
    if(field==3)BV2_InventorySnapshot(playerid,false);
    else{
        if(field==1){gA[slot][aLevel]=value;SetPlayerScore(slot,value);}
        else gA[slot][aXP]=value;
        if(slot!=playerid)SendClientMessage(slot,COLOR_INFO,"Администратор обновил вашу статистику. /stats");
    }
    return true;
}
stock BV5_Shop(playerid) {
    BV5_CancelOrder(playerid);
    new body[400],coins=BV5_Coins(gA[playerid][aID]);
    format(body,sizeof body,"На счёте: %d coins\nVIP: Silver, Gold и Platinum на 7 или 30 дней.\nCoins — отдельная игровая валюта. Онлайн-оплата не подключена.",coins);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,2),DIALOG_STYLE_MSGBOX,"Донат-магазин",body,"Каталог VIP","Закрыть");
}
stock BV5_ShopCatalogue(playerid) {
    new body[650]="VIP\tДней\tCoins\n",line[80];
    for(new row=0;row<sizeof gVIPShopOffers;row++){
        new tier=gVIPShopOffers[row][vTier];
        format(line,sizeof line,"%s\t%d\t%d\n",gVIPOffers[tier-1][vName],gVIPShopOffers[row][vDays],gVIPShopOffers[row][vPrice]);
        strcat(body,line,sizeof body);
    }
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,5),DIALOG_STYLE_TABLIST_HEADERS,"VIP за coins",body,"Выбрать","Закрыть");
}
stock BVVIP_Menu(playerid) {
    new tier,expires,body[450];BVVIP_Get(gA[playerid][aID],tier,expires);
    if(tier>0)format(body,sizeof body,"VIP %s, осталось %d мин.\nVIP-чат /vip текст\nЛимит личного транспорта: %d\nЕжедневный бонус: %d руб., /vipbonus\n\nРезерв /back: %d наград.\nКатегории и бонусы — настройки нашего сервера.",gVIPOffers[tier-1][vName],max(0,(expires-gettime())/60),3+tier,gVIPOffers[tier-1][vBonus],BVVIP_ReserveCount(gA[playerid][aID]));
    else format(body,sizeof body,"Действующего VIP нет.\nРезерв /back: %d наград.\nSilver/Gold/Platinum: VIP-чат, 4/5/6 мест транспорта, бонус раз в 24 часа.\n\n/donate — магазин за coins.",BVVIP_ReserveCount(gA[playerid][aID]));
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,3),DIALOG_STYLE_MSGBOX,"VIP-возможности",body,"Резерв VIP","Закрыть");
}
stock BVVIP_Reserve(playerid) {
    new query[240],body[2000],line[100];format(query,sizeof query,"SELECT id,tier,days FROM vip_passes WHERE account_id=%d AND used=0 ORDER BY id LIMIT 20",gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return;
    for(new k=0;k<20;k++)gVIPRows[playerid][k]=0;
    new count=BVDB_Rows(r);
    for(new k=0;k<count;k++){new tier=BVDB_Int(r,"tier");gVIPRows[playerid][k]=BVDB_Int(r,"id");format(line,sizeof line,"VIP %s · %d дней · награда #%d\n",gVIPOffers[tier-1][vName],BVDB_Int(r,"days"),gVIPRows[playerid][k]);strcat(body,line,sizeof body);BVDB_Next(r);}
    BVDB_Free(r);if(count==0){ShowPlayerDialog(playerid,BV5_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Резерв VIP","В резерве нет VIP-наград. /donate — каталог.","Закрыть","");return;}
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,4),DIALOG_STYLE_LIST,"Резерв VIP · выберите награду",body,"Выбрать","Закрыть");
}
stock bool:BVVIP_Activate(playerid,pass) {
    if(!BVAuth_Logged(playerid) || pass<1 || !BV_Begin())return false;
    new account=gA[playerid][aID],tier,expires,days,query[350],changes;
    if(!BVVIP_Get(account,tier,expires)){BV_Rollback();return false;}
    if(tier>0){BV_Rollback();return false;}
    format(query,sizeof query,"SELECT tier,days FROM vip_passes WHERE id=%d AND account_id=%d AND used=0",pass,account);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    tier=BVDB_Int(r,"tier");days=BVDB_Int(r,"days");BVDB_Free(r);
    format(query,sizeof query,"UPDATE vip_passes SET used=1,activated_at=%d WHERE id=%d AND account_id=%d AND used=0",gettime(),pass,account);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1){BV_Rollback();return false;}
    format(query,sizeof query,"INSERT OR IGNORE INTO account_vip(account_id,tier,expires_at,bonus_after,pass_id) VALUES(%d,%d,%d,0,%d)",account,tier,gettime()+days*86400,pass);
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE account_vip SET tier=%d,expires_at=%d,pass_id=%d WHERE account_id=%d",tier,gettime()+days*86400,pass,account);
    if(!BV_SQL(query) || !BV_Audit(account,"vip_activated") || !BV_Commit()){BV_Rollback();return false;}
    BVVIP_Refresh(playerid);return true;
}
stock bool:BVVIP_Bonus(playerid) {
    if(!BVAuth_Logged(playerid) || !BV_Begin())return false;
    new account=gA[playerid][aID],tier,expires,query[300],changed;
    if(!BVVIP_Get(account,tier,expires)){BV_Rollback();return false;}
    if(tier<1){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE account_vip SET bonus_after=%d WHERE account_id=%d AND expires_at>%d AND bonus_after<=%d",gettime()+86400,account,gettime(),gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1){BV_Rollback();return false;}
    new key[70];format(key,sizeof key,"vipbonus:%d:%d",account,gettime());
    if(!BVWallet_InTxCredit(account,gVIPOffers[tier-1][vBonus],key,"vip_bonus") || !BV_Audit(account,"vip_bonus") || !BV_Commit()){BV_Rollback();return false;}
    BV5_SyncCash(account);return true;
}
stock BV5_Order(playerid,sku) {
    if(!BVAuth_Logged(playerid))return 0;
    new row=-1;
    for(new k=0;k<sizeof gVIPShopOffers;k++)if(gVIPShopOffers[k][vSKU]==sku){row=k;break;}
    if(row<0)return 0;
    BV5_CancelOrder(playerid);
    new query[260],order,tier=gVIPShopOffers[row][vTier],days=gVIPShopOffers[row][vDays],price=gVIPShopOffers[row][vPrice];
    format(query,sizeof query,"INSERT INTO donate_orders(account_id,tier,days,cost,created_at) VALUES(%d,%d,%d,%d,%d)",gA[playerid][aID],tier,days,price,gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",order))return 0;gDonateOrder[playerid]=order;
    new body[420];format(body,sizeof body,"VIP %s · %d дней\nЦена: %d coins\n\nVIP-чат, лимит транспорта %d, бонус раз в 24 часа %d руб.\nПокупка поступит в /back. Активация — когда нет действующего VIP.\nДеньги в реальной валюте здесь не списываются.",gVIPOffers[tier-1][vName],days,price,3+tier,gVIPOffers[tier-1][vBonus]);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,6,order),DIALOG_STYLE_MSGBOX,"Подтверждение покупки VIP",body,"Купить","Отмена");return order;
}
stock bool:BV5_Buy(playerid,order) {
    if(!BVAuth_Logged(playerid) || order<1 || order!=gDonateOrder[playerid] || !BV_Begin())return false;
    new query[300],tier,days,cost,account=gA[playerid][aID],changed;
    format(query,sizeof query,"SELECT tier,days,cost FROM donate_orders WHERE id=%d AND account_id=%d AND status=0",order,account);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    tier=BVDB_Int(r,"tier");days=BVDB_Int(r,"days");cost=BVDB_Int(r,"cost");BVDB_Free(r);new key[64];format(key,sizeof key,"vipshop:%d",order);
    if(!BV5_InTxCoins(account,-cost,key,"vip_purchase") || !BVVIP_InTxPass(account,tier,days,key)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE donate_orders SET status=1,pass_id=last_insert_rowid() WHERE id=%d AND account_id=%d AND status=0",order,account);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(account,"vip_purchased") || !BV_Commit()){BV_Rollback();return false;}
    gDonateOrder[playerid]=0;return true;
}
stock bool:BV5_ControlAllowed(playerid,target,level) {
    return BVStaff_Level(playerid,level) && target>=0 && target<MAX_PLAYERS && IsPlayerConnected(target) && BVAuth_Logged(target) && gSpawned[target] && gA[target][aHealth]>0.0 && (target==playerid || BVStaff_Role(gA[target][aID])<BVStaff_Role(gA[playerid][aID]));
}
stock bool:BV5_Coordinate(const text[],&Float:value) {
    new digits=0,dots=0;
    for(new k=0;text[k];k++){
        if(k==0 && text[k]=='-')continue;
        if(text[k]=='.'){if(++dots>1)return false;continue;}
        if(text[k]<'0' || text[k]>'9' || ++digits>9)return false;
    }
    if(digits==0)return false;value=floatstr(text);return true;
}
stock bool:BV5_MapState(playerid) {
    return BVStaff_Level(playerid,3) && gSpawned[playerid] && !gStaffFrozen[playerid] && gA[playerid][aHealth]>0.0 && GetPlayerState(playerid)==PLAYER_STATE_ONFOOT && GetPlayerInterior(playerid)==0 && GetPlayerVirtualWorld(playerid)==0 && gettime()-gLastPacket[playerid]<=3;
}
stock bool:BV5_MapPrompt(playerid,site,Float:x=0.0,Float:y=0.0,Float:z=0.0) {
    gMapTeleportUntil[playerid]=0;
    if(!BV5_MapState(playerid) || site<0 || site>sizeof gSites)return false;
    if(site>0){if(gGPSNext[playerid]!=site)return false;x=gSites[site-1][sX];y=gSites[site-1][sY];z=gSites[site-1][sZ];}
    if(!(x>=-3000.0 && x<=3000.0 && y>=-3000.0 && y<=3000.0 && z>=-50.0 && z<=1500.0))return false;
    gMapTeleportPosition[playerid][0]=x;gMapTeleportPosition[playerid][1]=y;gMapTeleportPosition[playerid][2]=z;
    gMapTeleportSite[playerid]=site;gMapTeleportSession[playerid]=gStaffSession[playerid];gMapTeleportUntil[playerid]=gettime()+30;
    new body[240],label[48];
    if(site>0)format(label,sizeof label,"%s",gSites[site-1][sName]);else format(label,sizeof label,"свою метку");
    format(body,sizeof body,"Вы закрыли карту. Телепортироваться на %s?\n\n%.2f, %.2f, %.2f\nПредложение действует 30 секунд. Требуются права администратора3+ и /alogin.",label,x,y,z);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,8),DIALOG_STYLE_MSGBOX,"Телепорт на метку",body,"Телепорт","Отмена");return true;
}
stock bool:BV5_MapTeleport(playerid) {
    new until=gMapTeleportUntil[playerid];gMapTeleportUntil[playerid]=0;
    if(until==0 || gettime()>=until || gMapTeleportSession[playerid]!=gStaffSession[playerid] || !BV5_MapState(playerid))return false;
    new run=BVStage_ActiveRun(gA[playerid][aID]);if(run>0 && !BVStage_Cancel(playerid,run))return false;
    if(!BVJobs_Stop(playerid))return false;
    new detail[150];format(detail,sizeof detail,"site:%d xyz:%.3f,%.3f,%.3f",gMapTeleportSite[playerid],gMapTeleportPosition[playerid][0],gMapTeleportPosition[playerid][1],gMapTeleportPosition[playerid][2]);
    if(!BV_Audit(gA[playerid][aID],"staff_marker_teleport",detail))return false;
    gOrgDuty[playerid]=false;BVChat_SetWork(playerid,0);
    SetPlayerPos(playerid,gMapTeleportPosition[playerid][0],gMapTeleportPosition[playerid][1],gMapTeleportPosition[playerid][2]);SetCameraBehindPlayer(playerid);
    BVAuth_Capture(playerid);BVAuth_Save(playerid);return true;
}
stock bool:BV5_Control(playerid,target,kind,value,const input[]) {
    if(!BV5_ControlAllowed(playerid,target,kind<=2 ? 2:3))return false;
    new reason[101];if(!BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5)return false;
    if(kind==2 && (!gStaffFrozen[target] || (gFreezeIssuer[target]!=gA[playerid][aID] && !BVStaff_Level(playerid,6))))return false;
    if(kind==1 && (target==playerid || gStaffFrozen[target]))return false;
    if(kind==4 && (value<0 || value>100))return false;
    new Float:x,Float:y,Float:z;
    if(kind>=5 && (target==playerid || !BVAdminWorld_SameWorld(playerid,target) ||
       !BVAdminWorld_Position(kind==5 ? target:playerid,x,y,z)))return false;
    new detail[200];format(detail,sizeof detail,"target:%d tool:%d value:%d reason:%s",gA[target][aID],kind,value,reason);
    if(!BV_Audit(gA[playerid][aID],"staff_world_tool",detail))return false;
    switch(kind){
        case 1:{gStaffFrozen[target]=true;gFreezeIssuer[target]=gA[playerid][aID];TogglePlayerControllable(target,false);}
        case 2:{gStaffFrozen[target]=false;gFreezeIssuer[target]=0;TogglePlayerControllable(target,true);}
        case 3:{SetPlayerHealth(target,100.0);gA[target][aHealth]=100.0;}
        case 4:{SetPlayerArmour(target,float(value));gA[target][aArmour]=float(value);}
        case 5,6:return BVAdminWorld_Move(kind==5 ? playerid:target,x,y,z);
        default:return false;
    }
    return true;
}
stock BV5_PromoAdmin(playerid,const code[],bool:revoke) {
    if(!BVStaff_Level(playerid,6)){
        SendClientMessage(playerid,COLOR_INFO,"Управление промокодами: только Основатель6 после /alogin.");return;
    }
    if(!BV4_PromoCode(code)){
        SendClientMessage(playerid,COLOR_INFO,"Код: 3–24 символа A–Z, 0–9, _.");return;
    }
    new query[450],body[440];
    // A promo is looked up by the exact code; no list of live codes is exposed.
    format(query,sizeof query,"SELECT p.id,p.reward,p.uses_left,(SELECT count(*) FROM promo_claims c WHERE c.promo_id=p.id) AS claimed,EXISTS(SELECT 1 FROM audit a WHERE a.kind='promo_revoked' AND a.detail_hex=lower(hex(p.code))) AS revoked FROM promo_codes p WHERE p.code='%s'",code);
    new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){SendClientMessage(playerid,COLOR_INFO,"Хранилище промокодов недоступно.");return;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);SendClientMessage(playerid,COLOR_INFO,"Промокод не найден.");return;}
    new id=BVDB_Int(r,"id"),reward=BVDB_Int(r,"reward"),left=BVDB_Int(r,"uses_left");
    new claimed=BVDB_Int(r,"claimed"),revoked=BVDB_Int(r,"revoked");BVDB_Free(r);
    if(!revoke){
        format(body,sizeof body,"Код: %s\nСтатус: %s\nНаграда: %d руб.\nАктиваций: %d\nОсталось: %d",code,revoked ? "Отозван":left>0 ? "Действует":"Исчерпан",reward,claimed,left);
        ShowPlayerDialog(playerid,BV5_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Промокод",body,"Закрыть","");return;
    }
    if(left<=0){SendClientMessage(playerid,COLOR_INFO,"Промокод уже не действует.");return;}
    gPromoRevokeSession[playerid]=gStaffSession[playerid];gPromoRevokeUntil[playerid]=gettime()+60;
    format(body,sizeof body,"Отключить промокод %s?\nНаграда: %d руб. · активаций: %d · осталось: %d\n\nНовые активации будут запрещены. Выданные награды и история сохранятся. Подтверждение действует 60 секунд.",code,reward,claimed,left);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,BV_PROMO_REVOKE_ACTION,id),DIALOG_STYLE_MSGBOX,"Отзыв промокода",body,"Отозвать","Отмена");
}
stock bool:BV5_PromoRevoke(playerid,promo) {
    new until=gPromoRevokeUntil[playerid];gPromoRevokeUntil[playerid]=0;
    if(until<=gettime() || gPromoRevokeSession[playerid]!=gStaffSession[playerid] || !BVStaff_Level(playerid,6) || promo<1 || !BV_Begin())return false;
    new query[160],code[25],changed;
    format(query,sizeof query,"SELECT code FROM promo_codes WHERE id=%d AND uses_left>0",promo);new DBResult:r=BVDB_Query(gDatabase,query);
    if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    BVDB_String(r,"code",code,sizeof code);BVDB_Free(r);
    format(query,sizeof query,"UPDATE promo_codes SET uses_left=0 WHERE id=%d AND uses_left>0",promo);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changed) || changed!=1 || !BV_Audit(gA[playerid][aID],"promo_revoked",code) || !BV_Commit()){
        BV_Rollback();return false;
    }
    return true;
}
stock BV5_Dialog(playerid,dialogid,response,listitem,const input[]="") {
    if(dialogid!=gDonateDialog[playerid] || dialogid<4600 || dialogid>=5000)return 0;
    new action=gDonateAction[playerid],target=gDonateTarget[playerid];gDonateDialog[playerid]=0;
    if(!BVAuth_Logged(playerid))return 1;
    if(action==30){if(response)SendClientMessage(playerid,COLOR_INFO,BVMod_Apply(playerid) ? "Наказание применено и сохранено.":"Наказание не применено: срок, права или хранилище изменились.");else gModUntil[playerid]=0;return 1;}
    if(action==BV_PROMO_REVOKE_ACTION){
        if(response)SendClientMessage(playerid,COLOR_INFO,BV5_PromoRevoke(playerid,target) ? "Промокод отозван. Ранее выданные награды сохранены.":"Отзыв не выполнен: права, срок, состояние кода или хранилище изменились.");
        else gPromoRevokeUntil[playerid]=0;
        return 1;
    }
    if(action==BV_STAFF_EDIT_ACTION){
        if(response)SendClientMessage(playerid,COLOR_INFO,BV5_EditApply(playerid) ? "Изменение сохранено и записано." :
            "Изменение отклонено: права, данные или сессия изменились.");
        else BV5_ClearEdit(playerid);
        return 1;
    }
    if(action>=9 && action<=14)return BVBank_Dialog(playerid,action,target,response,listitem,input);
    if(action==20 || action==21)return BVLicense_Dialog(playerid,action,target,response,listitem);
    if(!response){if(action==1)BV5_CancelStaff(playerid);if(action==6)BV5_CancelOrder(playerid);if(action==8)gMapTeleportUntil[playerid]=0;return 1;}
    switch(action){
        case 1:{SendClientMessage(playerid,COLOR_INFO,BV5_ApplyStaff(playerid,target) ? "Операция выполнена и записана.":"Операция отклонена. Проверьте права, остаток и состояние получателя.");BV5_CancelStaff(playerid);}
        case 2:BV5_ShopCatalogue(playerid);
        case 3:BVVIP_Reserve(playerid);
        case 4:if(listitem>=0 && listitem<20 && gVIPRows[playerid][listitem]>0)ShowPlayerDialog(playerid,BV5_NewDialog(playerid,7,gVIPRows[playerid][listitem]),DIALOG_STYLE_MSGBOX,"Активация VIP","Активировать выбранную VIP-награду? Срок начнётся сейчас. Действующего VIP быть не должно.","Активировать","Отмена");
        case 5:if(listitem>=0 && listitem<sizeof gVIPShopOffers)BV5_Order(playerid,gVIPShopOffers[listitem][vSKU]);
        case 6:{SendClientMessage(playerid,COLOR_INFO,BV5_Buy(playerid,target) ? "VIP куплен и помещён в /back.":"Покупка не выполнена: проверьте coins и место в резерве. Средства не списаны.");BV5_CancelOrder(playerid);}
        case 7:SendClientMessage(playerid,COLOR_INFO,BVVIP_Activate(playerid,target) ? "VIP активирован. /vipmenu — возможности.":"Активация недоступна: уже есть VIP или награда использована.");
        case 8:SendClientMessage(playerid,COLOR_INFO,BV5_MapTeleport(playerid) ? "Вы телепортированы на метку.":"Телепорт отменён: истёк запрос или изменились права/состояние игрока.");
    }
    return 1;
}
stock BV5_Command(playerid,const cmd[]) {
    new cursor=0,head[32],one[32],two[32],three[32],a,b,c;
    if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/ahelp",true)){if(BVStaff_Level(playerid,1))ShowPlayerDialog(playerid,BV5_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Команды администрации","/alogin /alogout — отдельная сессия\n2+: /freeze /unfreeze ID причина; /mute ID минуты причина\n3+: /heal /goto /gethere ID причина; /warn ID причина\n3+: /armour ID 0..100 причина\n3+: /agps 1..8; метка на карте > закрыть > Телепорт\n3+: /car [MODEL], /skin MODEL, /setskin ID MODEL\n3+: /adminzone — назначенная точка\n5+: /givegun ID GAME_ID AMMO — игровой предмет\n6: /adminzone set|reset причина\n3+: /ao текст — всем; /a текст — админчат\n5+: /makeleader ID ORG, /setleader ACCOUNT ORG\n5+: /ban ID дни причина; /unban ACCOUNT причина\n/unmute ACCOUNT причина; /unwarn ACCOUNT WARNING причина\n/ahistory ACCOUNT; /warnings — свои наказания\n5+: /givemoney /takemoney ID сумма причина\n5+: /setstat ID level|xp число причина; /giveacc cap причина\n6: /givecoins /takedonate ID coins причина\n6: /givevip ID 1..3 дни причина, /takevip ID причина\n6: /savegps /resetgps 1..8 причина\n6: /gpsmarker — черновики меток\n6: /housing set ID тариф причина\n6: /setadmin ACCOUNT 0..6, /createpromo CODE MONEY LIMIT\n6: /promoinfo CODE, /revokepromo CODE\n4+: /mp — мероприятия; 5+: приз с подтверждением.\nВыдача экономики требует отдельного подтверждения.","Закрыть","");return 1;}
    if(!strcmp(head,"/setstat",true)){
        new field;
        if(BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && BV2_Word(cmd,cursor,two,sizeof two) &&
           BV2_Word(cmd,cursor,three,sizeof three) && BV2_Number(three,b))
            field=!strcmp(two,"level",true) ? 1 : !strcmp(two,"xp",true) ? 2 : 0;
        if(!field || !BV5_EditRequest(playerid,a,field,b,cmd[cursor]))
            SendClientMessage(playerid,COLOR_INFO,"/setstat ID level|xp число причина. /alogin, 5+; уровень 1–1000, опыт 0–99.");
        return 1;
    }
    if(!strcmp(head,"/giveacc",true)){
        if(!BV2_Word(cmd,cursor,one,sizeof one) || strcmp(one,"cap",true) ||
           !BV5_EditRequest(playerid,playerid,3,1,cmd[cursor]))
            SendClientMessage(playerid,COLOR_INFO,"/giveacc cap причина. /alogin, 5+; одна кепка, при свободном слоте.");
        return 1;
    }
    if(!strcmp(head,"/promoinfo",true) || !strcmp(head,"/revokepromo",true)){
        if(!BV2_Word(cmd,cursor,one,sizeof one) || cmd[cursor])SendClientMessage(playerid,COLOR_INFO,"Используйте /promoinfo CODE или /revokepromo CODE.");
        else BV5_PromoAdmin(playerid,one,!strcmp(head,"/revokepromo",true));
        return 1;
    }
    if(!strcmp(head,"/bvmapclosed",true)){
        if(!BV5_MapState(playerid))return 1;
        new Float:x,Float:y,Float:z,four[32];
        if(!BV2_Word(cmd,cursor,one,sizeof one) || !BV2_Number(one,a))return 1;
        if(a==0 && (!BV2_Word(cmd,cursor,two,sizeof two) || !BV5_Coordinate(two,x) || !BV2_Word(cmd,cursor,three,sizeof three) || !BV5_Coordinate(three,y) || !BV2_Word(cmd,cursor,four,sizeof four) || !BV5_Coordinate(four,z)))return 1;
        if(cmd[cursor])return 1;
        BV5_MapPrompt(playerid,a,x,y,z);return 1;
    }
    if(!strcmp(head,"/savegps",true) || !strcmp(head,"/resetgps",true)){
        if(!BV2_Word(cmd,cursor,one,sizeof one) || !BV2_Number(one,a) || !BV5_SaveGPS(playerid,a,!strcmp(head,"/resetgps",true),cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,"/savegps 1..8 причина — сохранить текущую точку; /resetgps 1..8 причина — вернуть исходную. Основатель6, /alogin.");
        else SendClientMessage(playerid,COLOR_INFO,"GPS, метки и входы обновлены. Настройка сохранена в базе.");return 1;
    }
    if(!strcmp(head,"/donate",true) || !strcmp(head,"/donat",true)){BV5_Shop(playerid);return 1;}
    if(!strcmp(head,"/vipmenu",true) || (!strcmp(head,"/vip",true) && !cmd[cursor])){BVVIP_Menu(playerid);return 1;}
    if(!strcmp(head,"/back",true)){BVVIP_Reserve(playerid);return 1;}
    if(!strcmp(head,"/vipbonus",true)){SendClientMessage(playerid,COLOR_INFO,BVVIP_Bonus(playerid) ? "VIP-бонус получен и сохранён.":"Нужен действующий VIP. Бонус доступен раз в 24 часа; при ошибке хранилища попробуйте позже.");return 1;}
    new kind=0;
    if(!strcmp(head,"/givemoney",true))kind=1;else if(!strcmp(head,"/takemoney",true))kind=2;
    else if(!strcmp(head,"/givedonate",true) || !strcmp(head,"/givecoins",true))kind=3;
    else if(!strcmp(head,"/givevip",true))kind=4;else if(!strcmp(head,"/takevip",true))kind=5;
    else if(!strcmp(head,"/takedonate",true))kind=6;
    if(kind>0){
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a);
        if(kind!=5)ok=ok && BV2_Word(cmd,cursor,two,sizeof two) && BV2_Number(two,b);
        if(kind==4)ok=ok && BV2_Word(cmd,cursor,three,sizeof three) && BV2_Number(three,c);
        if(!ok || !BV5_Request(playerid,a,kind,kind==4 || kind==5 ? 0:b,kind==4 ? b:0,kind==4 ? c:0,cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,"/givemoney|/takemoney ID сумма причина (5+); /givedonate ID coins причина; /givevip ID 1..3 дней причина; /takevip ID причина (6+). Нужен /alogin.");
        return 1;
    }
    kind=0;
    if(!strcmp(head,"/freeze",true))kind=1;else if(!strcmp(head,"/unfreeze",true))kind=2;else if(!strcmp(head,"/heal",true))kind=3;
    else if(!strcmp(head,"/armour",true))kind=4;else if(!strcmp(head,"/goto",true))kind=5;else if(!strcmp(head,"/gethere",true))kind=6;
    if(kind>0){
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a);
        if(kind==4)ok=ok && BV2_Word(cmd,cursor,two,sizeof two) && BV2_Number(two,b);
        if(!ok || !BV5_Control(playerid,a,kind,b,cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,"/freeze|/unfreeze ID причина (2+); /heal|/goto|/gethere ID причина; /armour ID 0..100 причина (3+). Для телепорта: тот же мир и интерьер, оба пешком. Равные/старшие защищены, нужен /alogin.");return 1;
    }
    return 0;
}

// === 07F. OWN BANK, CASH HANDOVER AND CHARACTER DOCUMENTS ===
// Remote banking is an explicit development rule; no unverified ATM is placed.
#define BV_BANK_LIMIT (1000000)
#define BV_PAY_LIMIT (100000)
#define BV_LICENSE_PRICE (500)
enum BV_DRIVING_RULE {lQuestion[160],lOptions[200],lAnswer}
new const gDrivingRules[][BV_DRIVING_RULE]={
    {"Можно ли специально таранить других игроков на нашем сервере?","Нет\nДа\nТолько на дорогой машине",0},
    {"Что сделать перед выходом из автомобиля?","Спрыгнуть на ходу\nОстановиться в безопасном месте\nНажать газ",1},
    {"Что делать при красном сигнале светофора?","Ускориться\nЕхать по встречной\nОстановиться",2},
    {"Как пользоваться телефоном или меню во время движения?","Сначала остановиться\nОтпустить руль\nНабирать текст на скорости",0},
    {"Как следует относиться к пешеходам?","Сигналить и давить\nУступать и избегать столкновений\nИгнорировать",1}
};
public bool:BVBank_Migrate() {
    static const sql[][]={
        "CREATE TABLE IF NOT EXISTS bank_orders(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),session INTEGER NOT NULL,target INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 4),amount INTEGER NOT NULL CHECK(amount BETWEEN 1 AND 1000000),status INTEGER NOT NULL DEFAULT 0 CHECK(status BETWEEN 0 AND 2),created_at INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS bank_ledger(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),operation_key TEXT NOT NULL,amount INTEGER NOT NULL,cause TEXT NOT NULL,at INTEGER NOT NULL,UNIQUE(account_id,operation_key))",
        "CREATE TABLE IF NOT EXISTS driving_licenses(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),issued_at INTEGER NOT NULL,price INTEGER NOT NULL)",
        "UPDATE bank_orders SET status=2 WHERE status=0"
    };
    for(new k=0;k<sizeof sql;k++)if(!BV_SQL(sql[k]))return false;return true;
}
stock BVBank_Cancel(playerid) {
    if(gBankOrder[playerid]>0){new query[210];format(query,sizeof query,"UPDATE bank_orders SET status=2 WHERE id=%d AND account_id=%d AND status=0",gBankOrder[playerid],gA[playerid][aID]);BV_SQL(query);}
    gBankOrder[playerid]=0;
}
stock bool:BVBank_Near(playerid,target) {
    if(!BVAuth_Logged(playerid) || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0 || target<0 || target>=MAX_PLAYERS || !IsPlayerConnected(target) || !BVAuth_Logged(target) || !gSpawned[target] || gA[target][aHealth]<=0.0)return false;
    if(GetPlayerInterior(playerid)!=GetPlayerInterior(target) || GetPlayerVirtualWorld(playerid)!=GetPlayerVirtualWorld(target) || gettime()-gLastPacket[playerid]>3 || gettime()-gLastPacket[target]>3)return false;
    new Float:x,Float:y,Float:z;GetPlayerPos(target,x,y,z);return IsPlayerInRangeOfPoint(playerid,5.0,x,y,z);
}
stock bool:BVBank_InTxLedger(account,amount,const key[],const cause[],bool:cash=false) {
    if(!gInTransaction || amount==0)return false;
    new query[300];format(query,sizeof query,"INSERT INTO %s(account_id,operation_key,amount,cause,at) VALUES(%d,'%s',%d,'%s',%d)",cash ? "wallet_ledger":"bank_ledger",account,key,amount,cause,gettime());return BV_SQL(query);
}
stock bool:BVBank_Request(playerid,kind,amount,target=INVALID_PLAYER_ID) {
    if(!BVAuth_Logged(playerid) || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0 || kind<1 || kind>4 || amount<1 || amount>(kind==4 ? BV_PAY_LIMIT:BV_BANK_LIMIT))return false;
    new account=gA[playerid][aID],recipient=account,name[25];
    if(kind>=3){
        if(target==playerid || target<0 || target>=MAX_PLAYERS || !IsPlayerConnected(target) || !BVAuth_Logged(target))return false;
        if(kind==4 && !BVBank_Near(playerid,target))return false;recipient=gA[target][aID];BVName_GetDisplay(target,name,sizeof name);
    }else format(name,sizeof name,"Ваш счёт");
    BVBank_Cancel(playerid);new query[350],order;
    format(query,sizeof query,"INSERT INTO bank_orders(account_id,session,target,kind,amount,created_at) VALUES(%d,%d,%d,%d,%d,%d)",account,gA[playerid][aSession],recipient,kind,amount,gettime());
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",order))return false;gBankOrder[playerid]=order;
    new body[350];format(body,sizeof body,"Операция: %s\nСумма: %d руб.\nПолучатель: %s, аккаунт #%d\nКомиссия: 0\n\nПодтверждение действует 60 секунд. Повторный ответ не повторяет платёж.",kind==1 ? "Внести наличные":kind==2 ? "Снять со счёта":kind==3 ? "Банковский перевод":"Передать наличные",amount,name,recipient);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,13,order),DIALOG_STYLE_MSGBOX,"Подтверждение операции",body,"Подтвердить","Отмена");return true;
}
stock bool:BVBank_Apply(playerid,order) {
    if(!BVAuth_Logged(playerid) || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0 || order<1 || order!=gBankOrder[playerid] || !BV_Begin())return false;
    new query[550],kind,amount,target,created,session,changes,account=gA[playerid][aID];
    format(query,sizeof query,"SELECT kind,amount,target,created_at,session FROM bank_orders WHERE id=%d AND account_id=%d AND status=0",order,account);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)!=1){BVDB_Free(r);BV_Rollback();return false;}
    kind=BVDB_Int(r,"kind");amount=BVDB_Int(r,"amount");target=BVDB_Int(r,"target");created=BVDB_Int(r,"created_at");session=BVDB_Int(r,"session");BVDB_Free(r);
    if(session!=gA[playerid][aSession] || gettime()-created>=60 || created>gettime() || (kind==4 && !BVBank_Near(playerid,BV2_Online(target)))){BV_Rollback();return false;}
    new key[70],otherKey[70];format(key,sizeof key,"bank:%d:debit",order);format(otherKey,sizeof otherKey,"bank:%d:credit",order);
    if(kind<=2){
        new delta=kind==1 ? amount:-amount;
        format(query,sizeof query,"UPDATE accounts SET bank=bank+(%d),cash=cash-(%d) WHERE id=%d AND bank+(%d) BETWEEN 0 AND 2000000000 AND cash-(%d) BETWEEN 0 AND 2000000000",delta,delta,account,delta,delta);
        if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 || !BVBank_InTxLedger(account,delta,key,"cash_exchange") || !BVBank_InTxLedger(account,-delta,key,"bank_exchange",true)){BV_Rollback();return false;}
    }else{
        if(target==account){BV_Rollback();return false;}
        new field[8];format(field,sizeof field,"%s",kind==3 ? "bank":"cash");
        format(query,sizeof query,"UPDATE accounts SET %s=%s-%d WHERE id=%d AND %s>=%d",field,field,amount,account,field,amount);
        if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1){BV_Rollback();return false;}
        format(query,sizeof query,"UPDATE accounts SET %s=%s+%d WHERE id=%d AND %s<=%d",field,field,amount,target,field,BV_MONEY_LIMIT-amount);
        if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 || !BVBank_InTxLedger(account,-amount,key,"player_transfer",kind==4) || !BVBank_InTxLedger(target,amount,otherKey,"player_transfer",kind==4)){BV_Rollback();return false;}
    }
    format(query,sizeof query,"UPDATE bank_orders SET status=1 WHERE id=%d AND account_id=%d AND status=0",order,account);
    new detail[120];format(detail,sizeof detail,"order:%d kind:%d amount:%d target:%d",order,kind,amount,target);
    new questAdvanced;
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 ||
       (kind==1 && !BVQuest_InTxAdvance(account,3,questAdvanced)) || !BV_Audit(account,"bank_operation",detail) || !BV_Commit()){BV_Rollback();return false;}
    gBankOrder[playerid]=0;BV5_SyncCash(account);BV5_SyncCash(target);
    if(questAdvanced)BVQuest_Notify(playerid,4);
    new online=BV2_Online(target);if(target!=account && online!=INVALID_PLAYER_ID){new line[145];format(line,sizeof line,"Получен %s: %d руб. от аккаунта #%d.",kind==3 ? "банковский перевод":"платёж наличными",amount,account);SendClientMessage(online,COLOR_INFO,line);}
    return true;
}
stock BVBank_Menu(playerid) {
    BV5_SyncCash(gA[playerid][aID]);new title[100];format(title,sizeof title,"Банк · %d руб. · наличные %d",gA[playerid][aBank],gA[playerid][aCash]);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,9),DIALOG_STYLE_LIST,title,"Внести наличные\nСнять со счёта\nПеревести игроку\nИстория операций","Выбрать","Закрыть");
}
stock BVBank_Cause(const cause[],dest[],size) {
    if(!strcmp(cause,"starter"))format(dest,size,"Начальный баланс");
    else if(!strcmp(cause,"starter_quest"))format(dest,size,"Первые шаги");
    else if(!strcmp(cause,"packing_pay"))format(dest,size,"Работа: упаковка");
    else if(!strcmp(cause,"route_pay"))format(dest,size,"Оплата работы");
    else if(!strcmp(cause,"taxi_fare"))format(dest,size,"Оплата такси");
    else if(!strcmp(cause,"taxi_pay"))format(dest,size,"Выручка такси");
    else if(!strcmp(cause,"promo_pay"))format(dest,size,"Промокод");
    else if(!strcmp(cause,"vehicle_buy"))format(dest,size,"Покупка транспорта");
    else if(!strcmp(cause,"housing_rent"))format(dest,size,"Аренда жилья");
    else if(!strcmp(cause,"phone_shop"))format(dest,size,"Телефон или SIM");
    else if(!strcmp(cause,"phone_topup"))format(dest,size,"Пополнение SIM");
    else if(!strcmp(cause,"used_car_buy"))format(dest,size,"Покупка машины с рук");
    else if(!strcmp(cause,"used_car_sell"))format(dest,size,"Продажа машины с рук");
    else if(!strcmp(cause,"fuel_refill"))format(dest,size,"Заправка автомобиля");
    else if(!strcmp(cause,"business_buy"))format(dest,size,"Покупка бизнеса у государства");
    else if(!strcmp(cause,"business_withdraw"))format(dest,size,"Вывод из кассы бизнеса");
    else if(!strcmp(cause,"business_bread"))format(dest,size,"Магазин 24/7");
    else if(!strcmp(cause,"clothes_buy"))format(dest,size,"Магазин одежды");
    else if(!strcmp(cause,"staff_money"))format(dest,size,"Операция администрации");
    else if(!strcmp(cause,"mp_prize"))format(dest,size,"Приз мероприятия");
    else if(!strcmp(cause,"vip_bonus"))format(dest,size,"Бонус VIP");
    else if(!strcmp(cause,"bank_exchange") || !strcmp(cause,"cash_exchange"))format(dest,size,"Обмен счёт / наличные");
    else if(!strcmp(cause,"player_transfer"))format(dest,size,"Перевод игроку / от игрока");
    else if(!strcmp(cause,"driving_license"))format(dest,size,"Водительские права");
    else format(dest,size,"Операция по счёту");
}
stock BVBank_History(playerid) {
    new query[650],body[1800],line[130];format(query,sizeof query,"SELECT amount,cause,at,kind FROM (SELECT amount,cause,at,'bank' AS kind,id FROM bank_ledger WHERE account_id=%d UNION ALL SELECT amount,cause,at,'cash' AS kind,id FROM wallet_ledger WHERE account_id=%d) ORDER BY at DESC,id DESC LIMIT 10",gA[playerid][aID],gA[playerid][aID]);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return;new count=BVDB_Rows(r);
    for(new k=0;k<count;k++){
        new kind[10],cause[32],label[48];BVDB_String(r,"kind",kind,sizeof kind);BVDB_String(r,"cause",cause,sizeof cause);BVBank_Cause(cause,label,sizeof label);
        format(line,sizeof line,"%s · %d руб. · %s · %d мин. назад\n",!strcmp(kind,"bank") ? "Банк":"Наличные",BVDB_Int(r,"amount"),label,max(0,(gettime()-BVDB_Int(r,"at"))/60));strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    if(!count)format(body,sizeof body,"Операций пока нет.");ShowPlayerDialog(playerid,BV5_NewDialog(playerid,14),DIALOG_STYLE_MSGBOX,"Последние 10 операций",body,"В банк","Закрыть");
}
stock BVBank_Amount(playerid,kind) {
    if(kind!=1 && kind!=2)return;
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,10,kind),DIALOG_STYLE_INPUT,"Сумма операции","Введите сумму в рублях, 1–1000000.","Далее","Отмена");
}
stock BVBank_Dialog(playerid,action,target,response,listitem,const input[]) {
    if(!response){if(action==13)BVBank_Cancel(playerid);return 1;}
    if(action==9){
        if(listitem>=0 && listitem<2)BVBank_Amount(playerid,listitem+1);
        else if(listitem==2)ShowPlayerDialog(playerid,BV5_NewDialog(playerid,11),DIALOG_STYLE_INPUT,"Банковский перевод","Введите онлайн ID получателя и сумму через пробел. Например: 5 1000. Комиссия 0.","Далее","Отмена");
        else if(listitem==3)BVBank_History(playerid);
    }else if(action==10){new amount;if(!BV2_Number(input,amount) || !BVBank_Request(playerid,target,amount))SendClientMessage(playerid,COLOR_INFO,"Недопустимая сумма или состояние игрока. /bank");}
    else if(action==11){new cursor=0,word[32],id,amount;new bool:ok=BV2_Word(input,cursor,word,sizeof word) && BV2_Number(word,id) && BV2_Word(input,cursor,word,sizeof word) && BV2_Number(word,amount);if(!ok || input[cursor] || !BVBank_Request(playerid,3,amount,id))SendClientMessage(playerid,COLOR_INFO,"Используйте ID и сумму. Получатель должен быть онлайн; перевод себе запрещён.");}
    else if(action==13){SendClientMessage(playerid,COLOR_INFO,BVBank_Apply(playerid,target) ? "Операция выполнена и сохранена.":"Операция отклонена. Проверьте остаток, лимит и срок подтверждения. Средства не списаны.");BVBank_Cancel(playerid);}
    else if(action==14)BVBank_Menu(playerid);return 1;
}
stock bool:BVLicense_Has(account) {
    new query[160],count;format(query,sizeof query,"SELECT count(*) AS value FROM driving_licenses WHERE account_id=%d",account);return BV_Int(query,count) && count==1;
}
stock BVDocs_Show(playerid,target) {
    if(!BVAuth_Logged(playerid) || !BVAuth_Logged(target))return 0;
    new body[420],name[25],org,rank;BVName_GetDisplay(playerid,name,sizeof name);BVOrg_Get(gA[playerid][aID],org,rank);
    format(body,sizeof body,"Паспорт гражданина\nИмя: %s\nНомер: %d\nУровень: %d\nОрганизация: %d · ранг %d\nВодительское удостоверение: %s\n\nЛичные деньги, пароли и административные права в паспорте не показываются.",name,gA[playerid][aID],gA[playerid][aLevel],org,rank,BVLicense_Has(gA[playerid][aID]) ? "Есть":"Нет");
    ShowPlayerDialog(target,BV5_NewDialog(target,0),DIALOG_STYLE_MSGBOX,"Документы персонажа",body,"Закрыть","");return 1;
}
stock BVLicense_Question(playerid) {
    new step=gLicenseStep[playerid];if(step<0 || step>=sizeof gDrivingRules)return;
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,21,step),DIALOG_STYLE_LIST,gDrivingRules[step][lQuestion],gDrivingRules[step][lOptions],"Ответить","Отмена");
}
stock bool:BVLicense_Issue(playerid) {
    if(!BVAuth_Logged(playerid) || gLicenseStep[playerid]!=sizeof gDrivingRules || gettime()>=gLicenseUntil[playerid] || !BV_Begin())return false;
    new account=gA[playerid][aID],query[260],changes;
    format(query,sizeof query,"INSERT INTO driving_licenses VALUES(%d,%d,%d)",account,gettime(),BV_LICENSE_PRICE);
    if(!BV_SQL(query)){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE accounts SET cash=cash-%d WHERE id=%d AND cash>=%d",BV_LICENSE_PRICE,account,BV_LICENSE_PRICE);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1){BV_Rollback();return false;}
    new key[70];format(key,sizeof key,"license:%d",account);
    if(!BVBank_InTxLedger(account,-BV_LICENSE_PRICE,key,"driving_license",true) || !BV_Audit(account,"license_issued") || !BV_Commit()){BV_Rollback();return false;}
    gLicenseUntil[playerid]=0;BV5_SyncCash(account);return true;
}
stock BVLicense_Menu(playerid) {
    new body[400];format(body,sizeof body,"Водительское удостоверение: %s\n\nНаш теоретический экзамен: 5 вопросов, 5 минут. Цена %d руб., списывается только при успешной выдаче. Это ещё не практический экзамен и не система штрафов.\n\nКомиссии и условия — настройки нашего сервера.",BVLicense_Has(gA[playerid][aID]) ? "Есть":"Нет",BV_LICENSE_PRICE);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,20),DIALOG_STYLE_MSGBOX,"Водительские права",body,"Начать тест","Закрыть");
}
stock BVLicense_Dialog(playerid,action,target,response,listitem) {
    if(!response){gLicenseUntil[playerid]=0;return 1;}
    if(action==20){
        if(BVLicense_Has(gA[playerid][aID]) || gettime()<gLicenseRetry[playerid] || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0){SendClientMessage(playerid,COLOR_INFO,"Экзамен сейчас недоступен: проверьте права, состояние и паузу после ошибки (60 секунд).");return 1;}
        gLicenseStep[playerid]=0;gLicenseUntil[playerid]=gettime()+300;BVLicense_Question(playerid);
    }else if(action==21){
        if(gettime()>=gLicenseUntil[playerid] || target!=gLicenseStep[playerid] || target<0 || target>=sizeof gDrivingRules || !gSpawned[playerid] || gA[playerid][aHealth]<=0.0){gLicenseUntil[playerid]=0;return 1;}
        if(listitem!=gDrivingRules[target][lAnswer]){gLicenseUntil[playerid]=0;gLicenseRetry[playerid]=gettime()+60;SendClientMessage(playerid,COLOR_INFO,"Неверный ответ. Деньги не списаны. Повторите через минуту.");return 1;}
        gLicenseStep[playerid]++;
        if(gLicenseStep[playerid]==sizeof gDrivingRules){SendClientMessage(playerid,COLOR_INFO,BVLicense_Issue(playerid) ? "Экзамен сдан. Водительские права сохранены. /docs":"Выдача не выполнена: проверьте 500 руб. наличными. Деньги не списаны.");gLicenseUntil[playerid]=0;}
        else BVLicense_Question(playerid);
    }
    return 1;
}
stock BVBank_Command(playerid,const cmd[]) {
    new cursor=0,head[32],one[32],two[32],a,b;if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/bank",true)){BVBank_Menu(playerid);return 1;}
    if(!strcmp(head,"/bankhistory",true)){BVBank_History(playerid);return 1;}
    if(!strcmp(head,"/docs",true) || !strcmp(head,"/passport",true)){BVDocs_Show(playerid,playerid);return 1;}
    if(!strcmp(head,"/licenses",true) || !strcmp(head,"/license",true)){BVLicense_Menu(playerid);return 1;}
    if(!strcmp(head,"/showpass",true)){
        if(!BV2_Word(cmd,cursor,one,sizeof one) || !BV2_Number(one,a) || cmd[cursor] || a==playerid || !BVBank_Near(playerid,a))SendClientMessage(playerid,COLOR_INFO,"/showpass ID — показать паспорт игроку в пределах 5 метров.");else BVDocs_Show(playerid,a);return 1;
    }
    new kind=0;if(!strcmp(head,"/deposit",true))kind=1;else if(!strcmp(head,"/withdraw",true))kind=2;else if(!strcmp(head,"/transfer",true))kind=3;else if(!strcmp(head,"/pay",true))kind=4;
    if(kind>0){
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a);if(kind>=3)ok=ok && BV2_Word(cmd,cursor,two,sizeof two) && BV2_Number(two,b);
        if(!ok || cmd[cursor] || !BVBank_Request(playerid,kind,kind>=3 ? b:a,kind>=3 ? a:INVALID_PLAYER_ID))SendClientMessage(playerid,COLOR_INFO,"/deposit сумма; /withdraw сумма; /transfer ID сумма; /pay ID сумма (рядом). Лимит банка 1 млн, наличными 100 тыс.");return 1;
    }
    return 0;
}

// === 07G. ACCOUNT MODERATION WITH EXPIRY AND REVOCATION ===
public bool:BVMod_Migrate() {
    return BV_SQL("CREATE TABLE IF NOT EXISTS account_moderation(id INTEGER PRIMARY KEY AUTOINCREMENT,account_id INTEGER NOT NULL REFERENCES accounts(id),kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 3),issuer INTEGER NOT NULL REFERENCES accounts(id),reason_hex TEXT NOT NULL,created_at INTEGER NOT NULL,expires_at INTEGER NOT NULL,revoked_at INTEGER,revoked_by INTEGER REFERENCES accounts(id))") &&
        BV_SQL("CREATE INDEX IF NOT EXISTS moderation_lookup ON account_moderation(account_id,kind,id)");
}
stock BVMod_Active(account,kind) {
    new query[300],record;format(query,sizeof query,"SELECT COALESCE(max(id),0) AS value FROM account_moderation WHERE account_id=%d AND kind=%d AND revoked_at IS NULL AND (expires_at=0 OR expires_at>%d)",account,kind,gettime());return BV_Int(query,record) ? record:-1;
}
public bool:BVMod_Muted(playerid) {
    if(!BVAuth_Logged(playerid))return true;
    new active=BVMod_Active(gA[playerid][aID],1);
    if(active!=0){SendClientMessage(playerid,COLOR_INFO,active>0 ? "Чат временно ограничен. /warnings — сведения, /report — обращение администрации.":"Проверка доступа к чату временно недоступна.");return true;}
    return false;
}
public bool:BVMod_Admit(playerid) {
    new active=BVMod_Active(gA[playerid][aID],2);
    if(active==0)return true;
    if(active<0){BVAuth_Close(playerid,"Проверка блокировки недоступна. Повторите вход позже.");return false;}
    new query[170],hex[201],reason[101],line[145],until;
    format(query,sizeof query,"SELECT expires_at,reason_hex FROM account_moderation WHERE id=%d",active);new DBResult:r=BVDB_Query(gDatabase,query);
    if(r){until=BVDB_Int(r,"expires_at");BVDB_String(r,"reason_hex",hex,sizeof hex);BVDB_Free(r);BV_Unhex(hex,reason,sizeof reason);}
    format(line,sizeof line,"Аккаунт заблокирован. Осталось %d мин. Причина: %s",max(0,(until-gettime())/60),reason);BVAuth_Close(playerid,line);return false;
}
stock bool:BVMod_AccountExists(account) {
    new query[150],count;format(query,sizeof query,"SELECT count(*) AS value FROM accounts WHERE id=%d",account);return account>0 && BV_Int(query,count) && count==1;
}
stock bool:BVMod_Permission(playerid,target,kind) {
    return kind>=1 && kind<=3 && BVStaff_Level(playerid,kind==1 ? 2:kind==2 ? 5:3) && target!=gA[playerid][aID] && BVMod_AccountExists(target) && BVStaff_Role(target)<BVStaff_Role(gA[playerid][aID]);
}
stock bool:BVMod_Request(playerid,target,kind,duration,const input[]) {
    gModUntil[playerid]=0;
    if(target<0 || target>=MAX_PLAYERS || !IsPlayerConnected(target) || !BVAuth_Logged(target) || !BVMod_Permission(playerid,gA[target][aID],kind))return false;
    if((kind==1 && (duration<1 || duration>1440)) || (kind==2 && (duration<1 || duration>365)))return false;
    new reason[101];if(!BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5)return false;
    gModTarget[playerid]=gA[target][aID];gModKind[playerid]=kind;gModDuration[playerid]=duration;gModSession[playerid]=gStaffSession[playerid];gModUntil[playerid]=gettime()+30;format(gModReason[playerid],101,"%s",reason);
    new name[25],body[340];BVName_GetDisplay(target,name,sizeof name);
    format(body,sizeof body,"Игрок: %s[%d], аккаунт #%d\nДействие: %s\nСрок: %d %s\nПричина: %s\n\nПодтвердить действие? Проверка прав повторяется перед выполнением.",name,target,gA[target][aID],kind==1 ? "Ограничение чата":kind==2 ? "Блокировка аккаунта":"Предупреждение",duration,kind==1 ? "мин.":kind==2 ? "дн.":"(до снятия)",reason);
    ShowPlayerDialog(playerid,BV5_NewDialog(playerid,30),DIALOG_STYLE_MSGBOX,"Подтверждение модерации",body,"Подтвердить","Отмена");return true;
}
public bool:BVMod_Apply(playerid) {
    new until=gModUntil[playerid];gModUntil[playerid]=0;
    new target=gModTarget[playerid],kind=gModKind[playerid],duration=gModDuration[playerid],actor=gA[playerid][aID];
    if(until<=gettime() || gModSession[playerid]!=gStaffSession[playerid] || !BVMod_Permission(playerid,target,kind) || !BV_Begin())return false;
    new query[600],hex[201],record,expires=kind==3 ? 0:gettime()+duration*(kind==1 ? 60:86400);BV_Hex(gModReason[playerid],hex,sizeof hex);
    if(kind!=3){format(query,sizeof query,"UPDATE account_moderation SET revoked_at=%d,revoked_by=%d WHERE account_id=%d AND kind=%d AND revoked_at IS NULL",gettime(),actor,target,kind);if(!BV_SQL(query)){BV_Rollback();return false;}}
    format(query,sizeof query,"INSERT INTO account_moderation(account_id,kind,issuer,reason_hex,created_at,expires_at) VALUES(%d,%d,%d,'%s',%d,%d)",target,kind,actor,hex,gettime(),expires);
    new detail[120];format(detail,sizeof detail,"target:%d kind:%d duration:%d",target,kind,duration);
    if(!BV_SQL(query) || !BV_Int("SELECT last_insert_rowid() AS value",record) || !BV_Audit(actor,"moderation_applied",detail) || !BV_Commit()){BV_Rollback();return false;}
    new online=BV2_Online(target);
    if(online!=INVALID_PLAYER_ID){
        new line[145];format(line,sizeof line,"Администрация: %s (#%d). Причина: %s",kind==1 ? "мут":kind==2 ? "блокировка":"предупреждение",record,gModReason[playerid]);
        if(kind==2){BVAuth_Capture(online);BVAuth_Save(online);BVStaff_Close(online);BVAuth_Close(online,line);}else SendClientMessage(online,COLOR_INFO,line);
    }
    return true;
}
stock bool:BVMod_Revoke(playerid,account,kind,record,const input[]) {
    if(!BVMod_Permission(playerid,account,kind))return false;
    new reason[101],query[400],issuer=0,id=record;new changes;
    if(!BV4_Clean(input,reason,sizeof reason) || strlen(reason)<5 || !BV_Begin())return false;
    if(kind!=3)id=BVMod_Active(account,kind);
    format(query,sizeof query,"SELECT issuer FROM account_moderation WHERE id=%d AND account_id=%d AND kind=%d AND revoked_at IS NULL AND (expires_at=0 OR expires_at>%d)",id,account,kind,gettime());
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r){BV_Rollback();return false;}
    if(BVDB_Rows(r)==1)issuer=BVDB_Int(r,"issuer");BVDB_Free(r);
    if(issuer<=0 || (issuer!=gA[playerid][aID] && BVStaff_Role(issuer)>=BVStaff_Role(gA[playerid][aID]) && !BVStaff_Level(playerid,6))){BV_Rollback();return false;}
    format(query,sizeof query,"UPDATE account_moderation SET revoked_at=%d,revoked_by=%d WHERE id=%d AND account_id=%d AND revoked_at IS NULL",gettime(),gA[playerid][aID],id,account);
    new detail[200];format(detail,sizeof detail,"record:%d target:%d reason:%s",id,account,reason);
    if(!BV_SQL(query) || !BV_Int("SELECT changes() AS value",changes) || changes!=1 || !BV_Audit(gA[playerid][aID],"moderation_revoked",detail) || !BV_Commit()){BV_Rollback();return false;}
    new online=BV2_Online(account);if(online!=INVALID_PLAYER_ID)SendClientMessage(online,COLOR_INFO,"Администрация сняла одно из ограничений. /warnings — состояние.");return true;
}
stock BVMod_History(playerid,account) {
    new query[260],body[2600],line[260];format(query,sizeof query,"SELECT * FROM account_moderation WHERE account_id=%d ORDER BY id DESC LIMIT 10",account);
    new DBResult:r=BVDB_Query(gDatabase,query);if(!r)return;new count=BVDB_Rows(r);
    for(new k=0;k<count;k++){
        new hex[201],reason[101],revoked[30],kind=BVDB_Int(r,"kind"),expires=BVDB_Int(r,"expires_at");BVDB_String(r,"reason_hex",hex,sizeof hex);BV_Unhex(hex,reason,sizeof reason);BVDB_String(r,"revoked_at",revoked,sizeof revoked);
        format(line,sizeof line,"#%d · %s · %s · автор #%d\n%s\n\n",BVDB_Int(r,"id"),kind==1 ? "Мут":kind==2 ? "Блокировка":"Предупреждение",revoked[0] ? "Снято":expires>0 && expires<=gettime() ? "Истекло":"Действует",BVDB_Int(r,"issuer"),reason);strcat(body,line,sizeof body);BVDB_Next(r);
    }
    BVDB_Free(r);
    if(count==0)format(body,sizeof body,"Наказаний нет.");ShowPlayerDialog(playerid,BV5_NewDialog(playerid,0),DIALOG_STYLE_MSGBOX,"Последние 10 наказаний",body,"Закрыть","");
}
stock BVMod_Command(playerid,const cmd[]) {
    new cursor=0,head[32],one[32],two[32],a,b;if(!BV2_Word(cmd,cursor,head,sizeof head))return 0;
    if(!strcmp(head,"/warnings",true)){BVMod_History(playerid,gA[playerid][aID]);return 1;}
    if(!strcmp(head,"/ahistory",true)){
        if(BVStaff_Level(playerid,3) && BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a) && !cmd[cursor] && BVMod_AccountExists(a))BVMod_History(playerid,a);
        else SendClientMessage(playerid,COLOR_INFO,"/ahistory ID_АККАУНТА. Нужны /alogin и уровень3+.");return 1;
    }
    new kind=0;if(!strcmp(head,"/mute",true))kind=1;else if(!strcmp(head,"/ban",true))kind=2;else if(!strcmp(head,"/warn",true))kind=3;
    if(kind>0){
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a);if(kind!=3)ok=ok && BV2_Word(cmd,cursor,two,sizeof two) && BV2_Number(two,b);
        if(!ok || !BVMod_Request(playerid,a,kind,b,cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,"/mute ID минуты причина (2+); /warn ID причина (3+); /ban ID дни причина (5+). Нужен /alogin.");return 1;
    }
    if(!strcmp(head,"/unmute",true))kind=1;else if(!strcmp(head,"/unban",true))kind=2;else if(!strcmp(head,"/unwarn",true))kind=3;
    if(kind>0){
        new bool:ok=BV2_Word(cmd,cursor,one,sizeof one) && BV2_Number(one,a);if(kind==3)ok=ok && BV2_Word(cmd,cursor,two,sizeof two) && BV2_Number(two,b);
        if(!ok || !BVMod_Revoke(playerid,a,kind,b,cmd[cursor]))SendClientMessage(playerid,COLOR_INFO,"/unmute|/unban ID_АККАУНТА причина; /unwarn ID_АККАУНТА НОМЕР_ПРЕДУПРЕЖДЕНИЯ причина. Проверьте права и автора наказания.");
        else SendClientMessage(playerid,COLOR_INFO,"Наказание снято. История и причина сохранены.");return 1;
    }
    return 0;
}

#include <bv_family>
#include <bv_family_contract>
#include <bv_map_markers>
#include <bv_housing>
#include <bv_family_war>
#include <bv_starter_quests>
#include <bv_business>
#include <bv_business_finance>
#include <bv_dealer_showrooms>
#include <bv_phone>
#include <bv_contacts>
#include <bv_missed_calls>
#include <bv_clothes>
#include <bv_fuel>
#include <bv_used_cars>
#include <bv_mp_events>
#include <bv_admin_world>
#include <bv_player_journal>
#include <bv_event_calendar>
#include <bv_community_poll>
#include <bv_classifieds>
#include <bv_roleplay_scene>
#include <bv_taxi>
#include <bv_shuttle>
#include <bv_landmarks>
#include <bv_bp_rewards>
#include <bv_battle_pass>
#include <bv_bp_quests>

// === 08. STANDARD SA-MP CALLBACKS AND EXISTING DEVELOPMENT COMMANDS ===
#if !defined BV_STAGE_TEST
main() {}
public OnGameModeInit() {
    SetGameModeText("Barviha Stage 5 / 0.8");ShowPlayerMarkers(PLAYER_MARKERS_MODE_GLOBAL);ShowNameTags(true);SetWorldTime(12);SetWeather(1);
    AddPlayerClass(BV_START_SKIN,BV_START_X,BV_START_Y,BV_START_Z,BV_START_ANGLE,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    if(!BV_StoreOpen()) {
        if(gDatabase)BVDB_Close(gDatabase);gDatabase=DB:0;
        print("[Barviha] Account store unavailable. Authentication is closed, no guest fallback.");return 1;
    }
    BVWorld_Init();bcrypt_set_thread_limit(2);gPulseTimer=SetTimer("BV_Pulse",1000,true);
    print("[Barviha] Stage 5 ready: active-map GPS, audited staff economy, coins and VIP reserve.");return 1;
}
public OnPlayerConnect(playerid) {
    gVehicle[playerid]=INVALID_VEHICLE_ID;BVChat_Reset(playerid);BVScene_Reset(playerid);
    TogglePlayerSpectating(playerid,true);SetPlayerCameraPos(playerid,BV_START_X+10.0,BV_START_Y-18.0,BV_START_Z+12.0);SetPlayerCameraLookAt(playerid,BV_START_X,BV_START_Y,BV_START_Z);
    BVAuth_Begin(playerid);return 1;
}
public BV_OnAccountReady(playerid) {
    gEntered[playerid]=true;gSpawnAllowed[playerid]=true;BVName_SyncFor(playerid);
    SetSpawnInfo(playerid,NO_TEAM,gA[playerid][aSkin],gA[playerid][aX],gA[playerid][aY],gA[playerid][aZ],gA[playerid][aAngle],WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);
    TogglePlayerSpectating(playerid,false);return 1;
}
#endif // BV_STAGE_TEST

public OnDialogResponse(playerid,dialogid,response,listitem,inputtext[]) {
    if(BVBP_Reply(playerid,dialogid,response,listitem))return 1;
    if(BVWar_MenuReply(playerid,dialogid,response,listitem))return 1;
    if(BVAuth_Dialog(playerid,dialogid,response,inputtext))return 1;
    if(BVJobCancel_Reply(playerid,dialogid,response))return 1;
    if(dialogid==BV_TAXI_INFO || dialogid==BV_SHUTTLE_INFO)return 1;
    if(BVCF_Reply(playerid,dialogid,response,listitem))return 1;
    if(BVLand_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVCal_Reply(playerid,dialogid,response,listitem))return 1;
    if(BVCommunity_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVAds_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVAdminWorld_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BV5_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    if(BV4_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    if(BVJobs_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVMarker_MenuReply(playerid,dialogid,response,listitem))return 1;
    if(BVHousing_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVQuest_Reply(playerid,dialogid,response,listitem))return 1;
    if(BVBusiness_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVContacts_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    if(BVPhone_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    if(BVClothes_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVUsed_Dialog(playerid,dialogid,response,listitem))return 1;
    if(BVFuel_Dialog(playerid,dialogid,response))return 1;
    if(BV2_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    if(!gEntered[playerid] || !BVAuth_Logged(playerid))return 0;
    if(BVName_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    if(BVStage_Dialog(playerid,dialogid,response,listitem,inputtext))return 1;
    return dialogid==DIALOG_STATS;
}
#if !defined BV_STAGE_TEST
public OnPlayerRequestClass(playerid,classid) {
    #pragma unused classid
    return BVAuth_Logged(playerid) && !gSpawned[playerid] && gSpawnAllowed[playerid];
}
public OnPlayerRequestSpawn(playerid) {return BVAuth_Logged(playerid) && gSpawnAllowed[playerid];}
public OnPlayerSpawn(playerid) {
    new completion=BVAuth_FinishSpawn(playerid);
    if(completion==2){
        gManualSavePacketSession[playerid]=0;
        SendClientMessage(playerid,COLOR_INFO,"Вход выполнен. /mm — меню игрока. /inv /jobs /gps /report /quests");
    }
    return 1;
}
public OnPlayerUpdate(playerid) {return BVAuth_RecordPacket(playerid);}
forward BV_Respawn(playerid,epoch);
public BV_Respawn(playerid,epoch) {
    if(!IsPlayerConnected(playerid) || gAuthEpoch[playerid]!=epoch || !BVAuth_Logged(playerid))return 1;
    gA[playerid][aHealth]=100.0;gA[playerid][aArmour]=0.0;gA[playerid][aX]=BV_START_X;gA[playerid][aY]=BV_START_Y;gA[playerid][aZ]=BV_START_Z;
    gA[playerid][aAngle]=BV_START_ANGLE;gA[playerid][aInterior]=0;gA[playerid][aWorld]=0;
    BV2_RespawnPoint(playerid);BVAuth_Save(playerid);gSpawnAllowed[playerid]=true;
    SetSpawnInfo(playerid,NO_TEAM,gA[playerid][aSkin],gA[playerid][aX],gA[playerid][aY],gA[playerid][aZ],BV_START_ANGLE,WEAPON_FIST,0,WEAPON_FIST,0,WEAPON_FIST,0);SpawnPlayer(playerid);return 1;
}
public OnPlayerStateChange(playerid,PLAYER_STATE:newstate,PLAYER_STATE:oldstate) {
    #pragma unused oldstate
    BVTaxi_StateChanged(playerid,newstate);
    if(newstate!=PLAYER_STATE_DRIVER)BVShuttle_Reset(playerid);
    if(newstate==PLAYER_STATE_DRIVER)BVFuel_DriverEnter(playerid);
    else gFuelSample[playerid]=0;
    return 1;
}
public OnVehicleDeath(vehicleid,killerid) {
    #pragma unused killerid
    BVFuel_Destroyed(vehicleid);return 1;
}
public OnPlayerDeath(playerid,killerid,WEAPON:reason) {
    #pragma unused killerid,reason
    if(!BVAuth_Logged(playerid))return 1;
    BVCF_Reset(playerid);BVUsed_Reset(playerid);
    BVMP_Depart(playerid,0);BVTaxi_Depart(playerid);BVShuttle_Reset(playerid);BVLand_Reset(playerid);
    gOrgDuty[playerid]=false;BVChat_SetWork(playerid,0);gLicenseUntil[playerid]=0;BVBank_Cancel(playerid);BVFuel_Cancel(playerid);gFuelSample[playerid]=0;
    BVMissed_Reset(playerid);
    BVBP_Reset(playerid);gA[playerid][aHealth]=0.0;gA[playerid][aArmour]=0.0;gSpawned[playerid]=false;gManualSavePacketSession[playerid]=0;BVPhone_End(playerid,true);BVContacts_Reset(playerid);BVJobCancel_Reset(playerid);BVScene_Reset(playerid);BVAds_Reset(playerid);BVCal_Reset(playerid);BVCommunity_Reset(playerid);
    new run=BVStage_ActiveRun(gA[playerid][aID]);if(run>0)BVStage_Cancel(playerid,run);
    BVJobs_Stop(playerid);
    BVAuth_Save(playerid);SetTimerEx("BV_Respawn",3000,false,"dd",playerid,gAuthEpoch[playerid]);return 1;
}
public OnPlayerCommandText(playerid,cmdtext[]) {
    if(!BVAuth_Logged(playerid) || !gEntered[playerid])return 1;
    BVJournal_Reset(playerid);BVJobCancel_Reset(playerid);
    BVCal_Reset(playerid);BVCommunity_Reset(playerid);BVAds_Reset(playerid);BVMissed_Reset(playerid);
    BVLand_Reset(playerid);BVContacts_Reset(playerid);BVCF_Reset(playerid);BVUsed_Reset(playerid);
    BVBP_Reset(playerid);if(BVBP_Command(playerid,cmdtext))return 1;
    if(!strcmp(cmdtext,"/contacts",true)){BVContacts_Menu(playerid);return 1;}
    if(BVCF_Command(playerid,cmdtext))return 1;
    if(BVUsed_Command(playerid,cmdtext))return 1;
    if(BVBP_LookCommand(playerid,cmdtext))return 1;
    if(BVLand_Command(playerid,cmdtext))return 1;
    if(BVAds_Command(playerid,cmdtext))return 1;
    if(BVScene_Command(playerid,cmdtext))return 1;
    if(BVCal_Command(playerid,cmdtext))return 1;
    if(BVCommunity_Command(playerid,cmdtext))return 1;
    if(BVMarker_Command(playerid,cmdtext))return 1;
    if(BVHousing_Command(playerid,cmdtext))return 1;
    if(BVWar_Command(playerid,cmdtext))return 1;
    if(BVQuest_Command(playerid,cmdtext))return 1;
    if(BVBusiness_Command(playerid,cmdtext))return 1;
    if(BVPhone_Command(playerid,cmdtext))return 1;
    if(BVClothes_Command(playerid,cmdtext))return 1;
    if(BVFuel_Command(playerid,cmdtext))return 1;
    if(BVMP_Command(playerid,cmdtext))return 1;
    if(BVFamily_Command(playerid,cmdtext))return 1;
    if(BVMod_Command(playerid,cmdtext))return 1;
    if(BVBank_Command(playerid,cmdtext))return 1;
    if(BVAdminWorld_Command(playerid,cmdtext))return 1;
    if(BV5_Command(playerid,cmdtext))return 1;
    if(BV4_Command(playerid,cmdtext))return 1;
    if(BVTaxi_Command(playerid,cmdtext))return 1;
    if(BVShuttle_Command(playerid,cmdtext))return 1;
    if(BVJobs_Command(playerid,cmdtext))return 1;
    if(BV2_Command(playerid,cmdtext))return 1;
    if(BVName_Command(playerid,cmdtext) || BVStage_Command(playerid,cmdtext) || BVChat_Command(playerid,cmdtext))return 1;
    if(!strcmp(cmdtext,"/pos",true)) {
        new Float:x,Float:y,Float:z,line[100];GetPlayerPos(playerid,x,y,z);format(line,sizeof line,"Position: %.2f %.2f %.2f",x,y,z);SendClientMessage(playerid,COLOR_INFO,line);return 1;
    }
    return 0;
}
public OnPlayerText(playerid,text[]) {if(BVAuth_Logged(playerid))BVChat_Send(playerid,BV_CHAT_NEAR,text);return 0;}
public OnRconCommand(cmd[]) {if(BV2_Console(cmd))return 1;return BVChat_Console(cmd);}
public OnPlayerPickUpPickup(playerid,pickupid) {
    if(!BVAuth_Logged(playerid))return 1;
    for(new i=0;i<3;i++){if(pickupid==gSitePickups[i][0] || pickupid==gSitePickups[i][1]){BVWorld_Entrance(playerid,i);return 1;}}
    return 1;
}
public OnPlayerEnterCheckpoint(playerid) {return BV2_CheckGPS(playerid);}
public OnPlayerDisconnect(playerid,reason) {
    #pragma unused reason
    BVBP_Reset(playerid);BVWar_ResetPlayer(playerid);
    BVAuth_Disconnect(playerid);BVName_Disconnect(playerid);BVChat_Reset(playerid);
    if(gVehicle[playerid]!=INVALID_VEHICLE_ID)DestroyVehicle(gVehicle[playerid]);gVehicle[playerid]=INVALID_VEHICLE_ID;return 1;
}
public OnGameModeExit() {
    if(gPulseTimer)KillTimer(gPulseTimer);
    for(new id=0;id<MAX_PLAYERS;id++)if(BVAuth_Logged(id)){if(IsPlayerConnected(id))BVAuth_Capture(id);BVAuth_Disconnect(id);}
    if(gDatabase)BVDB_Close(gDatabase);gDatabase=DB:0;return 1;
}


#endif // BV_STAGE_TEST
