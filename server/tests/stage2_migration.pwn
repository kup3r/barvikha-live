#define BV_STAGE_TEST
#define BV_ACCOUNT_DATABASE "qa_migration_NONCE.sqlite3"
#include "barviha.pwn"
#pragma unused gPulseTimer,gVehicle
new qMChecks,qMFailures;
stock QMCheck(bool:value,const text[]){qMChecks++;if(!value){qMFailures++;printf("MIGRATION_TEST_FAIL %s",text);}}
stock QMScalar(const query[]){new n=-1;if(!BV_Int(query,n))return -1;return n;}
public BV_OnAccountReady(playerid){
    #pragma unused playerid
    return 1;
}
main(){}
public OnGameModeInit(){
    QMCheck(BV_StoreOpen(),"existing v1 database migrates in actual VM");
    if(!gDatabase){print("MIGRATION_TEST_FATAL database");return 1;}
    new DBResult:r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==2,"schema version advanced to two");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT cash AS value FROM accounts WHERE id=101")==54321,"cash preserved");
    QMCheck(QMScalar("SELECT bank AS value FROM accounts WHERE id=101")==1234,"bank preserved");
    QMCheck(QMScalar("SELECT level AS value FROM accounts WHERE id=101")==9 && QMScalar("SELECT xp AS value FROM accounts WHERE id=101")==17,"progression preserved");
    QMCheck(QMScalar("SELECT count(*) AS value FROM accounts WHERE id=101 AND password_hash='migration-fixture-hash-unchanged'")==1,"password value not replaced during migration");
    QMCheck(QMScalar("SELECT CAST(x*100 AS INTEGER) AS value FROM accounts WHERE id=101")==950,"character snapshot preserved");
    QMCheck(QMScalar("SELECT qty AS value FROM inventory WHERE account_id=101 AND item_id=3")==1,"bound parcel preserved");
    QMCheck(QMScalar("SELECT count(*) AS value FROM job_runs WHERE id=77 AND status=2 AND active_key=1")==1,"ready order preserved");
    QMCheck(QMScalar("SELECT count(*) AS value FROM reports WHERE id=7 AND status='open'")==1,"open report preserved");
    QMCheck(QMScalar("SELECT count(*) AS value FROM staff_credentials")==0,"migration never auto-assigns administrators");
    QMCheck(QMScalar("SELECT count(*) AS value FROM report_work")==0,"staff workflow added without rewriting player report");
    BV_SQL("PRAGMA user_version=99");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(!BV_StoreOpen(),"unknown future schema is rejected");
    QMCheck(QMScalar("SELECT cash AS value FROM accounts WHERE id=101")==54321,"future-schema rejection preserves balances");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==99,"future version not overwritten");if(r)BVDB_Free(r);
    BVDB_Close(gDatabase);gDatabase=DB:0;
    printf("MIGRATION_TEST_RESULT_NONCE checks=%d failures=%d",qMChecks,qMFailures);return 1;
}
