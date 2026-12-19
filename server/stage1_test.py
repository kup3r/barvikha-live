"""Real bcrypt + SQLite in the real server VM, with fake player/world/UI natives.

Runs twice against one isolated database to exercise a real process restart.
No connection is made to Maze Host, and no deployment/GitHub write occurs.
"""
from pathlib import Path
import argparse,hashlib,json,os,re,secrets,sqlite3,struct,subprocess,time
from contextlib import closing

def native_imports(path):
    data=path.read_bytes();size=struct.unpack_from('<H',data,10)[0]
    start,end=struct.unpack_from('<II',data,36);result=[]
    for offset in range(start,end,size):
        name=struct.unpack_from('<I',data,offset+4)[0]
        result.append(data[name:data.index(0,name)].decode('ascii'))
    return result

def run(runtime:Path,report:Path,stage2=False):
    root=next(runtime.rglob('omp-server.exe' if os.name=='nt' else 'omp-server')).parent.resolve()
    compiler=next(root.rglob('pawncc.exe' if os.name=='nt' else 'pawncc'))
    source=Path(__file__).resolve().parent;token=secrets.token_hex(4)
    # Generate disposable auth fixtures in this run only; never bake them into source.
    staff_input='Админ_'+secrets.token_hex(8)+'!'
    replacement_input='Новый_'+secrets.token_hex(8)+'!'
    incorrect_input='Неверный_'+secrets.token_hex(8)+'!'
    fixture=root/'gamemodes/stage1_test.pwn';database=root/'scriptfiles'/('qa_stage_'+token+'.sqlite3')
    assert not database.exists()
    mode=root/'gamemodes/barviha.pwn'
    assert mode.read_text(encoding='cp1251')==(source/'gamemodes/barviha.pwn').read_text(encoding='utf-8')
    config_file=root/'config.json';original=config_file.read_bytes();config=json.loads(original)
    assert config['network']['bind']=='127.0.0.1' and 'samp_bcrypt' in config['pawn']['legacy_plugins']
    config['pawn']['main_scripts']=['stage1_test 1']
    config['pawn']['side_scripts']=[]
    kwargs={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}
    results=[];process=None
    try:
        for restart in [False,True]:
            text=(source/'tests/stage1_test.pwn').read_text(encoding='utf-8').replace('NONCE',token)
            if stage2:
                prefix=(source/'tests/stage2_prefix.pwn').read_text(encoding='utf-8').replace('NONCE',token)
                text=text.replace('#include <open.mp>','#include <open.mp>\n'+prefix,1)
                text=text.replace('    if(strfind(text,qPassword)>=0)', '    if(id>=0 && id<3){format(qSLast[id],145,"%s",text);qSColor[id]=color;qSCount[id]++;}\n    QStage2Record(id,text);\n    if(strfind(text,qPassword)>=0)')
                text=text.replace('    if(qPhase==0) {','    if(qPhase==7){QStage2Tick();return 1;}\n    if(qPhase==0) {')
                text=text.replace(f'        printf("STAGE_TEST_RESULT_{token} checks=%d failures=%d",qChecks,qFailures);qPhase=99;', '        QStage2Start();')
                base_cash='Check(qCash[0]==BV_START_CASH+BV_PACK_PAY,"real process restart preserves money");'
                assert text.count(base_cash)==1
                text=text.replace(base_cash,'''Check(qCash[0]==BV_START_CASH+BV_PACK_PAY-BV_TAXI_FARE,"real process restart preserves money after the taxi fare");
        Check(Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause IN('taxi_fare','taxi_pay')")==2 &&
              Scalar("SELECT sum(amount) AS value FROM wallet_ledger WHERE cause IN('taxi_fare','taxi_pay')")==0 &&
              gTaxi[0][txPhase]==TAXI_NONE && !gTaxiAssigned[1],"taxi fare persists as one balanced pair but transient orders never restart");''',1)
                # Observe the reopened journal before the legacy fixture cancels its resumed packing job.
                cancel='        Check(BVStage_Cancel(0,run),"restored order can be cancelled normally");'
                assert text.count(cancel)==1
                text=text.replace(cancel,'''        BV4_Command(0,"/journal");
        Check(!strcmp(qDialogTitle[0],"Журнал дел") && strfind(qDialogBody[0],"Упаковщик · 1/2 с")>=0 &&
            strfind(qDialogBody[0],"Первые шаги ещё не начаты")>=0 && strfind(qDialogBody[0],"Метка не выбрана")>=0 &&
            gGPSNext[0]==0,"actual post-restart journal reads resumed packing and no invented waypoint");
'''+cancel,1)
                text=text.replace(f'        printf("STAGE_RESTART_RESULT_{token}', '''        Check(BVStaff_Role(gA[0][aID])==4 && !gStaffUnlocked[0],"role persists but staff login is required after real restart");
        new org,rank;BVOrg_Get(gA[0][aID],org,rank);Check(org==1 && rank==6 && !gOrgDuty[0],"membership persists but duty does not survive reconnect/restart");
        Check(Scalar("SELECT role AS value FROM staff_credentials WHERE account_id=2")==6 && !gStaffUnlocked[1],"owner6 persists but never stays authenticated after restart");
        Check(Scalar("SELECT seconds AS value FROM route_runs WHERE account_id=2 AND active_key=1")==1 && Scalar("SELECT step AS value FROM route_runs WHERE account_id=2 AND active_key=1")==0,"real restart preserves incomplete route exactly once");
        Check(Scalar("SELECT completed AS value FROM job_skills WHERE account_id=2 AND kind=1")==3 && Scalar("SELECT completed AS value FROM job_skills WHERE account_id=2 AND kind=2")==1,"real restart preserves both job progression records");
        Check(Scalar("SELECT count(*) AS value FROM server_security WHERE name='owner_bootstrap'")==1 && !gOwnerCode[0],"consumed owner bootstrap stays closed after process restart");
        QBPCoreRestart();
        Check(BV5_Coins(2)==650 && BVVIP_Slots(2)==5,"coins and active Gold persist across real process restart");
        Check(Scalar("SELECT count(*) AS value FROM donate_orders WHERE status=1")==3,"confirmed shop orders survive restart without replay");
        Check(BV5_Coins(1)==0 && BVVIP_Slots(1)==4 && Scalar("SELECT count(*) AS value FROM vip_passes WHERE account_id=1 AND tier=1 AND days=7 AND used=1")==1,
              "seven-day entitlement survives restart without renewing or charging again");
        Check(BVLicense_Has(2) && Scalar("SELECT count(*) AS value FROM bank_orders WHERE status=1")==4,"driver document and confirmed bank operations survive actual restart");
        Check(BVMod_Active(1,1)==0 && BVMod_Active(1,2)==0 && Scalar("SELECT count(*) AS value FROM account_moderation")>=4,"moderation expiry/revocations and history survive process restart");
        Check(gCFReady && Scalar("SELECT count(*) AS value FROM family_civic_runs WHERE active IS NULL AND first_actor=2 AND second_actor=1")==1 &&
              Scalar("SELECT count(*) AS value FROM family_civic_runs WHERE active=1 AND first_actor=2")==1,
              "closed two-person delivery and next mid-route order survive actual process restart without replay");
        Check(Scalar("SELECT count(*) AS value FROM family_members")==2 && Scalar("SELECT leader_account_id AS value FROM families")==2,"both memberships and transferred leadership persist across real restart");
        Check(gChatFamily[0]>0 && gChatFamily[0]==Scalar("SELECT id AS value FROM families"),"real login after restart reloads family chat rights from persisted membership");
        Check(Scalar("SELECT count(*) AS value FROM family_war_results WHERE first_score=1 AND second_score=0")==1,
            "completed family round persists once after process restart and opponent disbanding");
        BVWar_Command(0,"/fwar history");
        Check(strfind(qDialogBody[0]," · 1:0")>=0,"family round history remains visible to a current family member on re-login");
        Check(BVMarker_Count()>=1 && Scalar("SELECT count(*) AS value FROM map_markers WHERE seq=1 AND status=3")==1 && Scalar("SELECT count(*) AS value FROM map_markers WHERE seq=2 AND status=2")==1,"published cache and archived marker persist across real restart");
        Check(BVStage_Qty(2,BV_ITEM_STAFF_CAP)==1 && Scalar("SELECT count(*) AS value FROM audit WHERE kind='staff_accessory'")==1,
            "confirmed self-grant stays once in real restart inventory");
        new oldHome,oldMarker;
        Check(BVHome_Reclaimable(2,gettime(),oldHome,oldMarker) && oldHome>0 && oldMarker>BV_MARKER_OFFSET && BVHome_Bread(2,oldHome)==1 && BVHome_Bread(1,oldHome)==0,"real restart retains former renter bread and private reclaim access");
        Check(Scalar("SELECT count(*) AS value FROM housing_rentals WHERE status=1 AND account_id=2")==1 &&
              Scalar("SELECT count(*) AS value FROM housing_rentals WHERE status=3")==2,"paid rental persists but offline-expired rental closes at real restart");
        Check(Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='housing_rent'")==3,"real restart does not replay rent payments");
        Check(BVQuest_Stage(2)==5 && BVQuest_Stage(1)==0 &&
              Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='starter_quest'")==1,"real restart retains the completed quest and its single reward");
        Check(Scalar("SELECT count(*) AS value FROM business_ownership WHERE buyer=2 AND price_paid=65")==1 &&
            Scalar("SELECT count(*) AS value FROM business_retail_receipts WHERE buyer=2 AND amount=10")==1,
            "business title and retail receipt survive an actual process restart");
        Check(Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause IN('business_buy','business_bread')")==5,
            "business purchases do not replay when restarted");
        Check(Scalar("SELECT count(*) AS value FROM phone_sims WHERE (number='00123' AND balance=85 AND inserted=1) OR (number='000456' AND inserted=0)")==2 &&
              Scalar("SELECT count(*) AS value FROM phone_sms")==1,"real restart preserves inserted and uninserted SIM state, balance and private SMS");
        QBPRewardRestart();
        Check(Scalar("SELECT count(*) AS value FROM bp_quest_marks WHERE quest=4")==2 &&
              Scalar("SELECT count(*) AS value FROM bp_quest_marks WHERE account_id=2 AND quest IN (2,3)")==2,
              "BP quests: both family marks and completed route receipts survive a real process restart");
        QMissedRestart();
        BVPhone_Command(0,"/phone contacts");
        Check(gContactUI[0][ctRowCount]==1 && strfind(qDialogBody[0],"Ёж-2 · 000456")>=0,"after process restart the reconnected player opens the same private address book");
        Check(!gPhoneCall[0][pcPhase] && !gPhoneCall[1][pcPhase],"calls are never persisted across restart");
        Check(Scalar("SELECT count(*) AS value FROM clothing_wardrobe WHERE account_id=2 AND skin=7 AND paid=17")==1 &&
            Scalar("SELECT count(*) AS value FROM accounts WHERE id=2 AND skin=7")==1 &&
            Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='clothes_buy'")==1,
            "outfit ownership and equipped snapshot survive a process restart without replay");
        Check(Scalar("SELECT units AS value FROM vehicle_fuel")==25 && Scalar("SELECT count(*) AS value FROM fuel_receipts WHERE units=25 AND unit_price=3")==1 &&
            Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='fuel_refill' AND amount=-75")==1,"vehicle fuel and single refill persist after actual restart");
        Check(Scalar("SELECT count(*) AS value FROM business_finance f JOIN business_ownership o ON o.marker_seq=f.marker_seq WHERE o.price_paid=45 AND f.balance=3 AND f.lifetime=6")==1 &&
              Scalar("SELECT count(*) AS value FROM business_finance_withdrawals")==2,
              "archived cashdesk balance and confirmed withdrawal receipts survive real process restart");
        Check(Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind=2 AND gross=75 AND credit=7")==1 &&
              Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind=3 AND gross=17 AND credit=1")==1 &&
              Scalar("SELECT count(*) AS value FROM business_income_receipts WHERE kind IN(4,5)")==2,
              "fuel, clothes, phone and SIM owner shares survive reboot without duplicates");
        Check(Scalar("SELECT site_id AS value FROM account_spawn WHERE account_id=1")==5,"the chosen death respawn preference survives restart");
        Check(Scalar("SELECT count(*) AS value FROM family_opg o JOIN families f ON f.id=o.family_id WHERE f.leader_account_id=2")==1,
              "consenting OPG membership and transferred leader survive restart");
        QCalendarRestart();
        QUsedRestart();
        Check(Scalar("SELECT count(*) AS value FROM dealer_showrooms")==3,"three class showroom assignments persist through restart");
        Check(Scalar("SELECT count(*) AS value FROM rp_classifieds WHERE kind=3 AND site=8 AND status=0")==1 &&
              Scalar("SELECT count(*) AS value FROM rp_classifieds WHERE status=1")==1,"city classifieds survive an actual process restart");
        Check(Scalar("SELECT count(*) AS value FROM city_passport_stamps WHERE account_id=2")==5 &&
              Scalar("SELECT count(*) AS value FROM city_passport_stamps WHERE account_id=1")==0,
              "five city stamps live on only the original account after an actual restart");
        printf("STAGE_RESTART_RESULT_'''+token)
                text+='\n'+(source/'tests/stage2_checks.pwn').read_text(encoding='utf-8').replace('NONCE',token)
                text+='\n'+(source/'tests/stage3_jobs.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/battle_pass_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/player_journal_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/stage4_checks.pwn').read_text(encoding='utf-8').replace('NONCE',token)
                text+='\n'+(source/'tests/mp_event_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/stage5_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/stage5_bank.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/stage5_moderation.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/family_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/bp_quest_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/family_contract_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/map_marker_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/home_storage_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/housing_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/family_war_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/starter_quest_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/business_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/business_finance_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/phone_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/contacts_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/missed_calls_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/community_poll_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/event_calendar_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/classifieds_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/roleplay_scene_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/clothes_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/fuel_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/used_car_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/taxi_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/shuttle_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/landmarks_checks.pwn').read_text(encoding='utf-8')
                text+='\n'+(source/'tests/bp_rewards_checks.pwn').read_text(encoding='utf-8')
            if stage2:
                inputs={'BV_QA_STAFF_INPUT':staff_input,'BV_QA_REPLACEMENT_INPUT':replacement_input,
                        'BV_QA_INCORRECT_INPUT':incorrect_input}
                text=''.join(f'#define {name} "{value}"\n' for name,value in inputs.items())+text
            if restart:text='#define BV_TEST_RESTART\n'+text
            fixture.write_bytes(text.encode('cp1251'))
            subprocess.run([str(compiler),str(fixture),'-i'+str(compiler.parent/'include'),'-i'+str(root/'barvikha-includes'),'-o'+str(fixture.with_suffix('.amx')),'-d0'],cwd=compiler.parent,check=True)
            imports=native_imports(fixture.with_suffix('.amx'))
            assert 'bcrypt_verify' in imports and (restart or 'bcrypt_hash' in imports)
            assert 'db_open' in imports and not any(name.startswith('DB_') for name in imports),imports
            config_file.write_text(json.dumps(config),encoding='utf-8')
            process=subprocess.Popen([str(root/('omp-server.exe' if os.name=='nt' else 'omp-server'))],cwd=root,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,**kwargs)
            marker=('STAGE_RESTART_RESULT_' if restart else 'STAGE_TEST_RESULT_')+token
            deadline=time.monotonic()+45
            while time.monotonic()<deadline:
                time.sleep(.1)
                log=(root/'log.txt').read_text(encoding='cp1251',errors='replace')
                matches=re.findall(re.escape(marker)+r' checks=(\d+) failures=(\d+)',log)
                if matches:
                    checks,failures=map(int,matches[-1]);assert failures==0,log[-6000:]
                    results.append(dict(process='restart' if restart else 'initial',checks=checks,failures=failures));break
                if process.poll() is not None or 'STAGE_TEST_FATAL' in log[-6000:]:raise RuntimeError(log[-6000:])
            else:raise RuntimeError('Fixture timed out: '+log[-6000:])
            process.terminate();process.wait(timeout=5);process=None
        with closing(sqlite3.connect(database)) as connection:
            connection.row_factory=sqlite3.Row
            account=dict(connection.execute('SELECT * FROM accounts').fetchone())
            assert account['cash']==(950 if stage2 else 1100) and account['bank']==500 and account['level']==3 and account['xp']==42
            assert account['password_scheme']=='bcrypt-cp1251hex-v1'
            assert account['password_hash'].startswith('$2b$12$') and len(account['password_hash'])==60
            assert connection.execute('SELECT count(*) FROM accounts').fetchone()[0]==(2 if stage2 else 1)
            assert connection.execute("SELECT count(*) FROM wallet_ledger WHERE cause='packing_pay'").fetchone()[0]==1
            assert connection.execute("SELECT count(*) FROM sessions WHERE reason='server_restart'").fetchone()[0]>=1
            assert connection.execute('PRAGMA integrity_check').fetchone()[0]=='ok'
        basic=(source/'tests/stage1_test.pwn').read_text(encoding='utf-8')
        match=re.search(r'^new const qPassword\[\]="([^"]+)";$',basic,re.MULTILINE)
        assert match is not None
        raw=database.read_bytes();password=match[1].encode('cp1251')
        assert password not in raw and password.hex().encode('ascii') not in raw
        if stage2:
            admin_password=staff_input.encode('cp1251')
            assert admin_password not in raw and admin_password.hex().encode('ascii') not in raw
            assert b'0123456789abcdef0123456789abcdef0123456789abcdef' not in raw
            replacement_bytes=replacement_input.encode('cp1251')
            assert replacement_bytes not in raw and replacement_bytes.hex().encode('ascii') not in raw
            with closing(sqlite3.connect(database)) as db:
                assert db.execute('SELECT count(*) FROM owned_vehicles WHERE account_id=2').fetchone()[0]==1
                assert db.execute('SELECT count(*) FROM promo_claims WHERE account_id=2').fetchone()[0]==1
            lines=(root/'scriptfiles'/('qa_ui_'+token+'.txt')).read_text().splitlines()
            assert any(line.startswith('~BVU2~B|') for line in lines) and any(line.startswith('~BVU2~NE|') for line in lines)
            assert all(len(line.encode('ascii'))<=144 for line in lines)
        assert all(value['checks']>0 for value in results)
        result=dict(status='PASS',stage=2 if stage2 else 1,scope='Exact barviha.pwn logic in real open.mp VM, real bcrypt cost12 and SQLite, two actual loopback-server processes. Player/world/UI natives are deterministic fixtures; no real iPhone, Maze Host or live player test.',results=results,checks=sum(row['checks'] for row in results),restartTested=True,sqliteIntegrity='ok',plainPasswordAbsent=True,passwordScheme='bcrypt-cp1251hex-v1',legacySQLiteNativeImports=True,sourceSHA256=hashlib.sha256((source/'gamemodes/barviha.pwn').read_bytes()).hexdigest())
        if stage2:result['nativeUIFrames']=lines
        report.parent.mkdir(parents=True,exist_ok=True);report.write_text(json.dumps(result,indent=2),encoding='utf-8')
        print(json.dumps(result,indent=2));return result
    finally:
        if process:
            process.terminate()
            try:process.wait(timeout=5)
            except subprocess.TimeoutExpired:process.kill();process.wait()
        config_file.write_bytes(original)
        ui_fixture=root/'scriptfiles'/('qa_ui_'+token+'.txt')
        assert ui_fixture.resolve().is_relative_to((root/'scriptfiles').resolve())
        ui_fixture.unlink(missing_ok=True)
        (root/'scriptfiles'/('qa_owner_'+token+'.key')).unlink(missing_ok=True)
        for suffix in ['', '-wal','-shm','-journal']:
            path=Path(str(database)+suffix)
            assert path.resolve().is_relative_to((root/'scriptfiles').resolve())
            path.unlink(missing_ok=True)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--runtime',type=Path,required=True);p.add_argument('--report',type=Path,required=True)
    p.add_argument('--stage2',action='store_true')
    a=p.parse_args();run(a.runtime,a.report,a.stage2)
