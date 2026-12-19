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
    new DBResult:r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema version advanced to thirteen");if(r)BVDB_Free(r);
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
    QMCheck(BV_SQL("DROP TABLE staff_credentials"),"private fixture can model old staff table constraint");
    QMCheck(BV_SQL("CREATE TABLE staff_credentials(account_id INTEGER PRIMARY KEY REFERENCES accounts(id),role INTEGER NOT NULL CHECK(role BETWEEN 0 AND 4),password_hash TEXT NOT NULL DEFAULT '',scheme TEXT NOT NULL DEFAULT 'bcrypt-cp1251hex-v1',granted_at INTEGER NOT NULL)"),"old version2 staff table created independently");
    QMCheck(BV_SQL("INSERT INTO staff_credentials VALUES(101,4,'staff-fixture-hash-unchanged','bcrypt-cp1251hex-v1',123)"),"old owner credential fixture inserted");
    BV_SQL("PRAGMA user_version=2");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"existing v2 staff credentials migrate in actual VM");
    QMCheck(BVStaff_Role(101)==6 && QMScalar("SELECT count(*) AS value FROM staff_credentials WHERE account_id=101 AND password_hash='staff-fixture-hash-unchanged'")==1,"old owner4 becomes owner6 without changing password hash");
    QMCheck(!gOwnerCode[0],"existing owner prevents bootstrap reopening during migration");
    QMCheck(BV_SQL("INSERT INTO owned_vehicles(account_id,catalog_row,source_model,runtime_model,price,created_at) VALUES(101,12,15145,411,200000000,123)"),"fixture owns a persisted vehicle before reopening");
    BV_SQL("PRAGMA user_version=3");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"existing version3 database upgrades without resetting progress");
    QMCheck(QMScalar("SELECT count(*) AS value FROM owned_vehicles WHERE account_id=101")==1 && BVStaff_Role(101)==6,"version3 upgrade retains vehicle ownership and owner credentials");
    // Independently strip stage5 tables to model the actual previous schema4.
    BV_SQL("DROP TABLE donate_orders");BV_SQL("DROP TABLE account_vip");BV_SQL("DROP TABLE vip_passes");
    BV_SQL("DROP TABLE staff_adjustments");BV_SQL("DROP TABLE account_coins");BV_SQL("DROP TABLE coin_ledger");
    BV_SQL("DROP TABLE gps_overrides");BV_SQL("DROP TABLE bank_orders");BV_SQL("DROP TABLE bank_ledger");BV_SQL("DROP TABLE driving_licenses");BV_SQL("DROP TABLE account_moderation");
    BV_SQL("PRAGMA user_version=4");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"actual schema4 without stage5 tables upgrades in real VM");
    QMCheck(BV5_Coins(101)==0 && BVVIP_ReserveCount(101)==0 && !BVLicense_Has(101) && BVMod_Active(101,2)==0,"migration creates empty privileges without automatic grants");
    BV_SQL("INSERT INTO account_coins VALUES(101,321)");
    BV_SQL("INSERT INTO vip_passes(account_id,tier,days,source_key,created_at) VALUES(101,2,30,'migration_fixture',1)");
    BV_SQL("INSERT INTO gps_overrides VALUES(1,605,2001,14.2,101,1)");
    BV_SQL("INSERT INTO driving_licenses VALUES(101,123,500)");
    BV_SQL("INSERT INTO account_moderation(account_id,kind,issuer,reason_hex,created_at,expires_at) VALUES(101,3,101,'74657374',1,0)");
    BV_SQL("INSERT INTO bank_orders(account_id,session,target,kind,amount,created_at) VALUES(101,999,101,1,10,1)");
    BV_SQL("PRAGMA user_version=4");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"existing schema4 opens and migrates to thirteen");
    QMCheck(BV5_Coins(101)==321 && BVVIP_ReserveCount(101)==1,"repeated migration preserves coins and reserved VIP");
    QMCheck(QMScalar("SELECT cash AS value FROM accounts WHERE id=101")==54321 && BVStaff_Role(101)==6,"schema4 migration retains cash and owner");
    QMCheck(QMScalar("SELECT CAST(x AS INTEGER) AS value FROM gps_overrides WHERE site_id=1")==605,"GPS overrides persist across reopening");
    QMCheck(QMScalar("SELECT count(*) AS value FROM owned_vehicles WHERE account_id=101")==1,"schema4 migration retains vehicle ownership");
    QMCheck(BVMod_Active(101,3)>0,"warning records survive repeated migration");
    QMCheck(BVLicense_Has(101),"issued driver document survives repeated migration");
    QMCheck(QMScalar("SELECT status AS value FROM bank_orders LIMIT 1")==2,"restart cancels unconfirmed banking order rather than executing it");
    QMCheck(BV_SQL("DROP TRIGGER family_opg_promote") && BV_SQL("DROP TABLE family_opg_coordinators") && BV_SQL("DROP TABLE family_opg_notices") &&
        BV_SQL("DROP TABLE family_opg") && BV_SQL("DROP TABLE family_members") && BV_SQL("DROP TABLE families"),"prepare v5 fixture without family tables");
    BV_SQL("PRAGMA user_version=5");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"existing schema5 opens and adds family storage");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema5 is advanced to thirteen");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT count(*) AS value FROM families")==0 && QMScalar("SELECT count(*) AS value FROM family_members")==0,"existing players receive no automatic family");
    QMCheck(QMScalar("SELECT cash AS value FROM accounts WHERE id=101")==54321 && BV5_Coins(101)==321 && BVStaff_Role(101)==6,"schema5 family migration preserves cash, coins and owner");
    QMCheck(BV_SQL("DROP TABLE dealer_showrooms") && BV_SQL("DROP VIEW map_marker_rows") && BV_SQL("DROP TABLE map_marker_arenas") && BV_SQL("DROP TABLE map_markers"),
        "prepare actual schema6 fixture without marker storage");
    BV_SQL("PRAGMA user_version=6");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"actual schema6 opens and adds map marker storage");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema6 upgrades to thirteen");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT count(*) AS value FROM map_markers")==0 && BVMarker_Count()==0,"version7 adds no synthetic locations");
    QMCheck(QMScalar("SELECT cash AS value FROM accounts WHERE id=101")==54321 && BV5_Coins(101)==321 && BVStaff_Role(101)==6,"map marker migration preserves progression and owner");
    QMCheck(BV_SQL("DROP TABLE housing_rentals") && BV_SQL("DROP TABLE housing_listings"),"prepare actual schema7 fixture without housing tables");
    QMCheck(BV_SQL("INSERT INTO map_markers(kind,status,name_hex,x,y,z,created_by,created_at,changed_by,changed_at) VALUES(1,2,'5465737420486f757365',100,50,8,101,100,101,100)"),"schema7 fixture already has a published house marker");
    BV_SQL("PRAGMA user_version=7");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"actual schema7 preserves markers and adds housing storage");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema7 upgrades to thirteen");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT count(*) AS value FROM housing_listings")==0 && QMScalar("SELECT count(*) AS value FROM housing_rentals")==0,"schema8 adds no starting prices or leases");
    QMCheck(BVMarker_Count()==1 && QMScalar("SELECT cash AS value FROM accounts WHERE id=101")==54321 && BV5_Coins(101)==321 && BVStaff_Role(101)==6,"schema7 migration preserves marker, progression and owner");
    QMCheck(BV_SQL("DROP TABLE fuel_receipts") && BV_SQL("DROP TABLE fuel_prices") && BV_SQL("DROP TABLE vehicle_fuel"),"schema8 had no persisted fuel");
    QMCheck(BV_SQL("DROP TABLE phone_sms") && BV_SQL("DROP TABLE phone_cash_ops") && BV_SQL("DROP TABLE phone_sims") &&
        BV_SQL("DROP TABLE starter_quest"),"schema8 had no phone or starter quest tables");
    QMCheck(BV_SQL("DROP TABLE clothing_wardrobe") && BV_SQL("DROP TABLE clothing_offers") && BV_SQL("DROP TABLE business_retail_receipts") && BV_SQL("DROP TABLE business_ownership") && BV_SQL("DROP TABLE business_listings"),"prepare actual schema8 fixture without business tables");
    BV_SQL("PRAGMA user_version=8");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"schema8 upgrades with additive business tables");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema8 upgrades to thirteen");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT count(*) AS value FROM business_listings")==0 && QMScalar("SELECT count(*) AS value FROM business_ownership")==0 &&
        QMScalar("SELECT count(*) AS value FROM business_retail_receipts")==0,"migration adds no business sales or retail orders");
    QMCheck(QMScalar("SELECT count(*) AS value FROM clothing_wardrobe")==0 && QMScalar("SELECT count(*) AS value FROM clothing_offers")==0,"migration adds no outfits or default prices");
    QMCheck(QMScalar("SELECT count(*) AS value FROM phone_sims")==0 && QMScalar("SELECT count(*) AS value FROM phone_sms")==0 &&
        QMScalar("SELECT count(*) AS value FROM phone_cash_ops")==0 && QMScalar("SELECT count(*) AS value FROM starter_quest")==0,
        "schema9 creates empty phone and starter quest storage");
    QMCheck(QMScalar("SELECT count(*) AS value FROM fuel_prices")==0 && QMScalar("SELECT count(*) AS value FROM fuel_receipts")==0 &&
        QMScalar("SELECT count(*) AS value FROM vehicle_fuel")==0,"schema9 does not seed fuel prices, fuel transactions or supplied cars");
    QMCheck(BV_SQL("DROP VIEW map_marker_rows") && BV_SQL("DROP TABLE map_marker_arenas") && BV_SQL("DROP TABLE family_war_results"),"schema9 had neither arenas nor round history");
    BV_SQL("PRAGMA user_version=9");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"actual schema9 reopens with additive arena tables");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema9 advances to thirteen");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT count(*) AS value FROM family_war_results")==0,"migration never invents prior rounds");
    QMCheck(QMScalar("SELECT count(*) AS value FROM map_marker_arenas")==0 &&
        QMScalar("SELECT kind AS value FROM map_marker_rows WHERE seq=1")==1,"prior house preserves exact marker ID and kind, no synthetic arena added");
    QMCheck(BV_SQL("DROP TABLE business_finance_withdrawals") && BV_SQL("DROP TABLE business_income_receipts") &&
        BV_SQL("DROP TABLE business_finance"),"schema10 had no business ownership treasury");
    QMCheck(BV_SQL("INSERT INTO map_markers(seq,kind,status,name_hex,x,y,z,created_by,created_at,changed_by,changed_at) VALUES(9,2,2,'4F6C642053686F70',100,100,3,101,1,101,1)") &&
        BV_SQL("INSERT INTO business_listings(marker_seq,category,sale_price,bread_price,revision,changed_by,changed_at) VALUES(9,1,50,20,1,101,1)") &&
        BV_SQL("INSERT INTO business_ownership(marker_seq,buyer,price_paid,purchased_at) VALUES(9,101,50,1)") &&
        BV_SQL("INSERT INTO business_retail_receipts(marker_seq,buyer,item_id,amount,purchased_at) VALUES(9,101,1,20,2)"),
        "actual schema10 example already owns a shop and has a historical sale");
    BV_SQL("PRAGMA user_version=10");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"schema10 upgrades with additive business finance");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema10 advances to thirteen");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT count(*) AS value FROM business_finance")==0 && QMScalar("SELECT count(*) AS value FROM business_income_receipts")==0 &&
        QMScalar("SELECT count(*) AS value FROM business_finance_withdrawals")==0,"new finance starts empty without retrospective credit");
    new savedBalance,savedLifetime;
    QMCheck(BVBusiness_FinanceRead(BV_MARKER_OFFSET+9,101,savedBalance,savedLifetime) && !savedBalance && !savedLifetime &&
        QMScalar("SELECT count(*) AS value FROM business_ownership WHERE marker_seq=9 AND buyer=101 AND price_paid=50")==1 &&
        QMScalar("SELECT count(*) AS value FROM business_retail_receipts WHERE marker_seq=9 AND amount=20")==1,"existing title and past receipts survive without backfilling finance");

    QMCheck(BV_SQL("DROP TRIGGER family_opg_promote") && BV_SQL("DROP TABLE family_opg_coordinators") && BV_SQL("DROP TABLE family_opg_notices") &&
        BV_SQL("DROP TABLE family_opg") && BV_SQL("DROP TABLE dealer_showrooms"),"schema11 had no OPG subtype or class venue settings");
    BV_SQL("PRAGMA user_version=11");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen(),"schema11 upgrades with additive OPG and dealer tables");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==13,"schema11 advances to thirteen");if(r)BVDB_Free(r);
    QMCheck(QMScalar("SELECT count(*) AS value FROM family_opg")==0 && QMScalar("SELECT count(*) AS value FROM dealer_showrooms")==0 &&
        QMScalar("SELECT count(*) AS value FROM business_ownership WHERE marker_seq=9 AND buyer=101")==1 &&
        QMScalar("SELECT count(*) AS value FROM owned_vehicles WHERE account_id=101")==1,
        "existing ownership is retained and new groups and dealer locations are not synthesized");
    QMCheck(BV_SQL("DROP TRIGGER family_opg_promote") && BV_SQL("DROP TABLE family_opg_coordinators") &&
        BV_SQL("DROP TABLE family_opg_notices") && BV_Begin() &&
        BV_SQL("INSERT INTO families(id,name_key,name_hex,leader_account_id,created_at) VALUES(91,'6f706761','4f504741',101,1)") &&
        BV_SQL("INSERT INTO family_members(account_id,family_id,joined_at) VALUES(101,91,1)") &&
        BV_SQL("INSERT INTO family_opg VALUES(91)") && BV_Commit(),"model a real pre-administration schema12 with an existing OPG");
    BV_SQL("PRAGMA user_version=12");BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen() && QMScalar("SELECT user_version AS value FROM pragma_user_version")==13,"schema12 advances to thirteen without changing its existing group");
    QMCheck(QMScalar("SELECT count(*) AS value FROM family_opg WHERE family_id=91")==1 &&
        QMScalar("SELECT count(*) AS value FROM family_members WHERE family_id=91 AND account_id=101")==1 &&
        QMScalar("SELECT count(*) AS value FROM family_opg_coordinators")==0 &&
        QMScalar("SELECT count(*) AS value FROM family_opg_notices")==0,"existing OPG membership stays intact and no notices or role grants are synthesized");
    QMCheck(BV_SQL("INSERT INTO family_opg_notices VALUES(91,'4d61696e7461696e6564',1)"),"v13 fixture can save a private board");
    BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(BV_StoreOpen() && QMScalar("SELECT count(*) AS value FROM family_opg_notices WHERE family_id=91 AND notice_hex='4d61696e7461696e6564'")==1,
        "a v13 reopening preserves the board");
    QMCheck(gCalReady && BV_SQL("DROP TABLE city_calendar_rsvps") && BV_SQL("DROP TABLE city_calendar_events") &&
        BV_SQL("CREATE TABLE city_calendar_rsvps(unrelated TEXT)") && BV_SQL("INSERT INTO city_calendar_rsvps VALUES('sentinel')"),
        "isolate incompatible second calendar table in disposable migration test");
    BVCal_Init();
    QMCheck(!gCalReady && !gInTransaction && QMScalar("SELECT count(*) AS value FROM sqlite_master WHERE name='city_calendar_events'")==0 &&
        QMScalar("SELECT count(*) AS value FROM city_calendar_rsvps WHERE unrelated='sentinel'")==1,
        "incompatible calendar leaves unknown data intact and rolls back first table creation");
    QMCheck(BV_SQL("DROP TABLE city_calendar_rsvps"),"remove only synthetic calendar fixture");
    QMCheck(gCFReady && BV_SQL("ALTER TABLE family_civic_runs RENAME TO qa_saved_civic") &&
            BV_SQL("CREATE TABLE family_civic_runs(unrelated TEXT)") && BV_SQL("INSERT INTO family_civic_runs VALUES('keep')"),
            "isolate an incompatible optional civic table in this disposable migration database");
    BVCF_Init();
    QMCheck(!gCFReady && QMScalar("SELECT COUNT(*) AS value FROM family_civic_runs WHERE unrelated='keep'")==1,
            "optional civic feature disables without repairing or replacing an unknown table");
    BV_SQL("DROP TABLE family_civic_runs");
    BV_SQL("PRAGMA user_version=99");BVCF_Init();
    BVCal_Init();
    QMCheck(!gCalReady && QMScalar("SELECT count(*) AS value FROM sqlite_master WHERE name IN ('city_calendar_events','city_calendar_rsvps')")==0,
            "optional calendar refuses unsupported schema and writes nothing");
    QMCheck(!gCFReady && QMScalar("SELECT COUNT(*) AS value FROM sqlite_master WHERE name='family_civic_runs'")==0,
            "optional civic init writes no schema on unsupported core version");
    BVDB_Close(gDatabase);gDatabase=DB:0;
    QMCheck(!BV_StoreOpen(),"unknown future schema is rejected");
    QMCheck(QMScalar("SELECT cash AS value FROM accounts WHERE id=101")==54321,"future-schema rejection preserves balances");
    r=BVDB_Query(gDatabase,"PRAGMA user_version");QMCheck(r!=DBResult:0 && BVDB_Int(r,"user_version")==99,"future version not overwritten");if(r)BVDB_Free(r);
    BVDB_Close(gDatabase);gDatabase=DB:0;
    printf("MIGRATION_TEST_RESULT_NONCE checks=%d failures=%d",qMChecks,qMFailures);return 1;
}
