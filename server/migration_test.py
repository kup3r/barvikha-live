"""Migrate isolated version-one fixtures with the real production Pawn code."""
from pathlib import Path
from contextlib import closing
import argparse,hashlib,json,os,re,secrets,sqlite3,subprocess,time

def run(runtime:Path,report:Path):
    root=next(runtime.rglob('omp-server.exe' if os.name=='nt' else 'omp-server')).parent.resolve();source=Path(__file__).resolve().parent
    compiler=next(root.rglob('pawncc.exe' if os.name=='nt' else 'pawncc'));token=secrets.token_hex(4)
    db=root/'scriptfiles'/f'qa_migration_{token}.sqlite3';assert not db.exists()
    config_file=root/'config.json';original=config_file.read_bytes();config=json.loads(original);assert config['network']['bind']=='127.0.0.1'
    process=None
    try:
        with closing(sqlite3.connect(db)) as connection:
            connection.executescript((source/'tests/stage1-schema.sql').read_text(encoding='utf-8'))
            connection.execute("INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,cash,bank,level,xp,x,created_at,updated_at) VALUES(101,'fixture-key','fixture-login','migration-fixture-hash-unchanged','',0,54321,1234,9,17,9.5,1,1)")
            connection.execute('INSERT INTO inventory(account_id,item_id,qty) VALUES(101,3,1)')
            connection.execute('INSERT INTO job_runs(id,account_id,status,active_key,required_seconds,pay,xp,config_version,x,y,z,interior,world,created_at) VALUES(77,101,2,1,30,100,1,1,9.5,33.5,8.5,0,0,1)')
            connection.execute("INSERT INTO reports(id,account_id,body_hex,created_at) VALUES(7,101,'f2e5f1f2',1)")
            connection.commit();assert connection.execute('PRAGMA user_version').fetchone()[0]==1
        fixture=root/'gamemodes/stage2_migration.pwn';fixture.write_bytes((source/'tests/stage2_migration.pwn').read_text(encoding='utf-8').replace('NONCE',token).encode('cp1251'))
        subprocess.run([str(compiler),str(fixture),'-i'+str(compiler.parent/'include'),'-i'+str(root/'barvikha-includes'),'-o'+str(fixture.with_suffix('.amx')),'-d0'],cwd=compiler.parent,check=True)
        config['pawn']['main_scripts']=['stage2_migration 1'];config['pawn']['side_scripts']=[];config_file.write_text(json.dumps(config))
        kwargs={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}
        process=subprocess.Popen([str(root/('omp-server.exe' if os.name=='nt' else 'omp-server'))],cwd=root,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,**kwargs)
        deadline=time.monotonic()+15
        while time.monotonic()<deadline:
            time.sleep(.1);log=(root/'log.txt').read_text(errors='replace');matches=re.findall('MIGRATION_TEST_RESULT_'+token+r' checks=(\d+) failures=(\d+)',log)
            if matches:
                checks,failures=map(int,matches[-1]);assert checks>=21 and failures==0,log[-4000:];break
            if process.poll() is not None:raise RuntimeError(log[-4000:])
        else:raise RuntimeError('Migration fixture timeout: '+log[-4000:])
        process.terminate();process.wait(timeout=5);process=None
        with closing(sqlite3.connect(db)) as connection:
            assert connection.execute('PRAGMA user_version').fetchone()[0]==99
            assert connection.execute('PRAGMA integrity_check').fetchone()[0]=='ok'
        result=dict(status='PASS',checks=checks,failures=failures,scope='Actual production SQLite schema migration in real open.mp VM. Isolated synthetic v1/v2/v3/v4/v5/v6/v7/v8/v9/v10/v11/v12 accounts/items/orders/reports, owner4->owner6, coins/VIP/GPS/document and OPG membership/notice preservation; no user database touched.',futureSchemaRejectedWithoutOverwrite=True,sourceSHA256=hashlib.sha256((source/'gamemodes/barviha.pwn').read_bytes()).hexdigest())
        report.parent.mkdir(parents=True,exist_ok=True);report.write_text(json.dumps(result,indent=2));print(json.dumps(result,indent=2))
    finally:
        if process:
            process.terminate()
            try:process.wait(timeout=5)
            except subprocess.TimeoutExpired:process.kill();process.wait()
        config_file.write_bytes(original)
        for suffix in ['', '-wal','-shm','-journal']:
            file=Path(str(db)+suffix);assert file.resolve().is_relative_to((root/'scriptfiles').resolve());file.unlink(missing_ok=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--runtime',type=Path,required=True);p.add_argument('--report',type=Path,required=True);a=p.parse_args();run(a.runtime,a.report)
