"""Run actual chat routing/permissions in Pawn VM with player transport fixtures."""
from pathlib import Path
import argparse,json,os,re,secrets,subprocess,time

def run(runtime:Path,names=False):
    root=next(runtime.rglob('omp-server.exe' if os.name=='nt' else 'omp-server')).parent.resolve()
    compiler=next(root.rglob('pawncc.exe' if os.name=='nt' else 'pawncc'))
    source=Path(__file__).resolve().parent
    test='name_test' if names else 'chat_test'
    pawn=root/('gamemodes/'+test+'.pwn')
    token=secrets.token_hex(4);prefix='NAME_TEST_RESULT' if names else 'CHAT_TEST_RESULT'
    marker=prefix+'_'+token
    pawn.write_bytes((source/('tests/'+test+'.pwn')).read_text(encoding='utf-8').replace(prefix,marker).replace('BV_QA_NAME_FIXTURE','BV_QA_'+token).encode('cp1251'))
    subprocess.run([str(compiler),str(pawn),'-i'+str(compiler.parent/'include'),'-i'+str(root/'barvikha-includes'),'-o'+str(pawn.with_suffix('.amx')),'-d0'],cwd=compiler.parent,check=True)
    config_file=root/'config.json';original=config_file.read_bytes();config=json.loads(original)
    assert config['network']['bind']=='127.0.0.1'
    config['pawn']['main_scripts']=[test+' 1'];config_file.write_text(json.dumps(config),encoding='utf-8')
    backups={}
    if names:
        for login in ['Anatoliy_Barvin','Dmitriy_Ivanov','Ivan_Petrov','Mikhail_Sidorov','BV_QA_'+token,'Sergey_Volkov']:
            path=root/'scriptfiles/bv_names'/(login.lower().encode('ascii').hex()+'.ini')
            backups[path]=path.read_bytes() if path.exists() else None
            if path.exists():path.unlink()
    kwargs={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}
    process=None
    try:
        process=subprocess.Popen([str(root/('omp-server.exe' if os.name=='nt' else 'omp-server'))],cwd=root,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,**kwargs)
        deadline=time.monotonic()+15
        while time.monotonic()<deadline:
            time.sleep(.2)
            log=(root/'log.txt').read_text(encoding='cp1251',errors='replace') if (root/'log.txt').exists() else ''
            matches=re.findall(re.escape(marker)+r' checks=(\d+) failures=(\d+)',log)
            if matches:
                checks,failures=map(int,matches[-1]);assert checks>=24 and failures==0,log
                result=dict(scope='Real Pawn '+('names+chat' if names else 'chat')+' module in pinned open.mp VM; deterministic player/position/transport fixtures; '+('actual name preference file IO; ' if names else '')+'not a live multiplayer test',checks=checks,failures=failures)
                print(json.dumps(result,indent=2));return result
            if process.poll() is not None:raise RuntimeError(log)
        raise RuntimeError('Chat VM tests did not finish: '+log)
    finally:
        if process is not None:
            process.terminate()
            try:process.wait(timeout=5)
            except subprocess.TimeoutExpired:process.kill();process.wait()
        config_file.write_bytes(original)
        for path,data in backups.items():
            if data is None:path.unlink(missing_ok=True)
            else:path.write_bytes(data)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--runtime',type=Path,required=True);p.add_argument('--report',type=Path)
    p.add_argument('--names',action='store_true')
    a=p.parse_args();result=run(a.runtime,a.names)
    if a.report:a.report.write_text(json.dumps(result,indent=2),encoding='utf-8')
