"""Boot a private loopback server and verify its real SA-MP query response."""
from pathlib import Path
import argparse,subprocess,socket,struct,time,json,os,importlib.util

def verify(runtime:Path):
    server=next(runtime.rglob('omp-server.exe')) if os.name=='nt' else next(runtime.rglob('omp-server'))
    root=server.parent
    config=json.loads((root/'config.json').read_text());assert config['network']['bind']=='127.0.0.1'
    port=config['network']['port'];header=b'SAMP\x7f\0\0\1'+struct.pack('<H',port)+b'i'
    kwargs={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}
    process=subprocess.Popen([str(server.resolve())],cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,**kwargs)
    packet=None
    try:
        for attempt in range(30):
            if process.poll() is not None:raise RuntimeError('Server stopped: '+process.stdout.read().decode(errors='replace'))
            with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
                sock.settimeout(0.3);sock.sendto(header,('127.0.0.1',port))
                try:packet,_=sock.recvfrom(8192);break
                except OSError:time.sleep(0.2)
        assert packet and packet[:11]==header,'No valid server response'
        spec=importlib.util.spec_from_file_location('queries',Path(__file__).resolve().parents[1]/'probe_servers.py');queries=importlib.util.module_from_spec(spec);spec.loader.exec_module(queries)
        info=queries.parse_info(packet,header)
        assert 'Barvikha' in info['hostname'] and info['gamemode']=='Barvikha Foundation 0.3',info
        log=(root/'log.txt').read_text(errors='replace');assert 'Foundation ready:' in log
        assert 'Run time error' not in log and 'Failed to load script' not in log
        result={'runtimeStarted':True,'queryVerified':True,'gamemodeInitialized':True,'gamemode':info['gamemode'],'maxPlayers':info['max_players'],'clientLoginTested':False}
        print(json.dumps(result,indent=2));return result
    finally:
        process.terminate()
        try:process.wait(timeout=5)
        except subprocess.TimeoutExpired:process.kill();process.wait()

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--runtime',type=Path,required=True);p.add_argument('--report',type=Path)
    a=p.parse_args();result=verify(a.runtime)
    if a.report:a.report.write_text(json.dumps(result,indent=2),encoding='utf-8')
