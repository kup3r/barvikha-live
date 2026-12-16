"""Boot a private loopback server and verify its real SA-MP query response."""
from pathlib import Path
import argparse,subprocess,socket,struct,time,json,os

def parse_info(packet,header):
    assert len(packet)>=16 and packet[:11]==header
    password,players,maximum=struct.unpack_from('<BHH',packet,11)
    cursor=16;fields={}
    for field in ['hostname','gamemode','language']:
        assert cursor+4<=len(packet)
        length=struct.unpack_from('<I',packet,cursor)[0];cursor+=4
        assert length<=4096 and cursor+length<=len(packet)
        fields[field]=packet[cursor:cursor+length].decode('cp1251');cursor+=length
    return dict(password=bool(password),players=players,max_players=maximum,**fields)

def verify(runtime:Path):
    server=next(runtime.rglob('omp-server.exe')) if os.name=='nt' else next(runtime.rglob('omp-server'))
    root=server.parent
    config=json.loads((root/'config.json').read_text());assert config['network']['bind']=='127.0.0.1'
    port=config['network']['port'];header=b'SAMP\x7f\0\0\1'+struct.pack('<H',port)+b'i'
    kwargs={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}
    process=subprocess.Popen([str(server.resolve())],cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,**kwargs)
    packet=None;log_file=root/'log.txt';log_offset=log_file.stat().st_size if log_file.exists() else 0
    try:
        for attempt in range(30):
            if process.poll() is not None:raise RuntimeError('Server stopped: '+process.stdout.read().decode(errors='replace'))
            with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
                sock.settimeout(0.3);sock.sendto(header,('127.0.0.1',port))
                try:packet,_=sock.recvfrom(8192);break
                except OSError:time.sleep(0.2)
        assert packet and packet[:11]==header,'No valid server response'
        info=parse_info(packet,header)
        assert 'Barvikha' in info['hostname'] and info['gamemode']=='Barviha Stage 2 / 0.5',info
        log=log_file.read_bytes()[log_offset:].decode(errors='replace');assert 'Stage 2 ready:' in log
        assert all(error not in log for error in ['Run time error','Failed to load script','Could not find:','Account store unavailable'])
        result={'runtimeStarted':True,'queryVerified':True,'gamemodeInitialized':True,'bcryptLoaded':'[SampBcrypt]' in log,'gamemode':info['gamemode'],'maxPlayers':info['max_players'],'clientLoginTested':False,'scope':'Unmodified production AMX on loopback Windows open.mp; no live Maze Host or iPhone test'}
        print(json.dumps(result,indent=2));return result
    finally:
        process.terminate()
        try:process.wait(timeout=5)
        except subprocess.TimeoutExpired:process.kill();process.wait()

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--runtime',type=Path,required=True);p.add_argument('--report',type=Path)
    a=p.parse_args();result=verify(a.runtime)
    if a.report:a.report.write_text(json.dumps(result,indent=2),encoding='utf-8')
