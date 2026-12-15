"""Run actual chat routing/permissions in Pawn VM with player transport fixtures."""
from pathlib import Path
import argparse,json,os,re,secrets,subprocess,time

def run(runtime:Path):
    root=next(runtime.rglob('omp-server.exe' if os.name=='nt' else 'omp-server')).parent.resolve()
    compiler=next(root.rglob('pawncc.exe' if os.name=='nt' else 'pawncc'))
    source=Path(__file__).resolve().parent
    pawn=root/'gamemodes/chat_test.pwn'
    marker='CHAT_TEST_RESULT_'+secrets.token_hex(8)
    pawn.write_bytes((source/'tests/chat_test.pwn').read_text(encoding='utf-8').replace('CHAT_TEST_RESULT',marker).encode('cp1251'))
    subprocess.run([str(compiler),str(pawn),'-i'+str(compiler.parent/'include'),'-i'+str(root/'barvikha-includes'),'-o'+str(pawn.with_suffix('.amx')),'-d0'],cwd=compiler.parent,check=True)
    config_file=root/'config.json';original=config_file.read_bytes();config=json.loads(original)
    assert config['network']['bind']=='127.0.0.1'
    config['pawn']['main_scripts']=['chat_test 1'];config_file.write_text(json.dumps(config),encoding='utf-8')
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
                result=dict(scope='Real Pawn chat module in pinned open.mp VM; deterministic player/position/transport fixtures, not a live multiplayer test',checks=checks,failures=failures)
                print(json.dumps(result,indent=2));return result
            if process.poll() is not None:raise RuntimeError(log)
        raise RuntimeError('Chat VM tests did not finish: '+log)
    finally:
        if process is not None:
            process.terminate()
            try:process.wait(timeout=5)
            except subprocess.TimeoutExpired:process.kill();process.wait()
        config_file.write_bytes(original)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--runtime',type=Path,required=True);p.add_argument('--report',type=Path)
    a=p.parse_args();result=run(a.runtime)
    if a.report:a.report.write_text(json.dumps(result,indent=2),encoding='utf-8')
