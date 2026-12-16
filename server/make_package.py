"""Create an upload package with the compiled mode; never include runtime secrets."""
from pathlib import Path
import argparse,zipfile,hashlib,json,struct
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--amx',type=Path,required=True);p.add_argument('--output',type=Path,required=True)
a=p.parse_args();source=Path(__file__).resolve().parent;data=a.amx.read_bytes()
assert struct.unpack_from('<H',data,4)[0]==0xF1E0,'Invalid AMX magic'
a.output.parent.mkdir(parents=True,exist_ok=True)
with zipfile.ZipFile(a.output,'w',compression=zipfile.ZIP_DEFLATED) as z:
 z.writestr('gamemodes/barvikha.amx',data)
 bridge=a.amx.resolve().parents[1]/'filterscripts/bv_console.amx'
 assert struct.unpack_from('<H',bridge.read_bytes(),4)[0]==0xF1E0
 z.write(bridge,'filterscripts/bv_console.amx')
 z.write(source/'filterscripts/bv_console.pwn','filterscripts/bv_console.pwn')
 for name in ['README.txt','config.openmp.example.json','server.cfg.example','gamemodes/barvikha.pwn']:
  z.write(source/name,name)
 for inc in (source/'include').glob('*.inc'):z.write(inc,'include/'+inc.name)
 z.writestr('scriptfiles/bv_names/README.txt','Display name preferences live here. Keep this directory when updating the mode.\n')
 z.writestr('build.json',json.dumps({'gamemode':'Barvikha Foundation 0.3','runtime':'open.mp v1.6.7.3218','amxSHA256':hashlib.sha256(data).hexdigest(),'persistentAccounts':False,'persistentDisplayNames':True,'chatChannels':['ordinary','nrp','family','vip','admin','work'],'sourceEncoding':'UTF-8; compile as Windows-1251 using prepare.py'},indent=2))
with zipfile.ZipFile(a.output) as z:assert z.testzip() is None
print(a.output,hashlib.sha256(a.output.read_bytes()).hexdigest())
