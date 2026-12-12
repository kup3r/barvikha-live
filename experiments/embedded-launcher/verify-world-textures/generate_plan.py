from pathlib import Path
import json,re,struct,hashlib,sys,collections
import argparse
p=argparse.ArgumentParser();p.add_argument('--cache',type=Path,required=True);p.add_argument('--models',type=Path,required=True);a=p.parse_args()
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'ios-engine-probe'))
from texture_container import readable_descriptor
from cryptography.hazmat.primitives.ciphers import Cipher,algorithms,modes
cache=a.cache
models=a.models
ns={};all_records={};banks={}
for name,folder,variant in [(n,'texdb/'+n,'pvr'if n=='player'else'dxt')for n in ['gta3','gta_int','samp','txd','mobile','player']]+[('stock_interiors','Textures/gta_int','dxt')]:
    prefix=cache/folder/('gta_int'if name=='stock_interiors'else name)
    txt=readable_descriptor(prefix.with_suffix('.txt').read_bytes(),'gta_int'if name=='stock_interiors'else name)
    toc=prefix.with_suffix('.'+variant+'.toc').read_bytes();entries=[s for s in txt.decode().splitlines()if s.startswith('"')]
    assert len(toc)==4*(len(entries)+1)
    bank=[]
    with prefix.with_suffix('.'+variant+'.dat').open('rb')as f:
        for i,line in enumerate(entries):
            tex=re.match(r'"([^"]+)"',line)[1];offset=struct.unpack_from('<I',toc,(i+1)*4)[0]
            if offset==0xffffffff: bank.append((tex,line,None));continue
            f.seek(offset);head=f.read(16);_,codec,w,h,size,compression=struct.unpack('<HHHHII',head)
            assert codec in [0x83f0,0x83f1,0x83f2,0x83f3,0x1401,0x8363,0x8033,0x8034]
            bank.append((tex,line,{'source':prefix.relative_to(cache).as_posix().replace('Textures/','textures/')+'.'+variant+'.dat','offset':offset,'bytes':12+size,'header':head.hex()}))
    byname={t:(line,record)for t,line,record in bank}
    defaults=dict(re.findall(r'(\w+)=([^\s\"]+)',txt.decode().splitlines()[0]))
    def attributes(tex,seen=None):
        seen=set()if seen is None else seen
        if tex in seen:raise ValueError('affiliate cycle')
        seen.add(tex);line,record=byname[tex]
        own=dict(re.findall(r'(\w+)=([^\s\"]+)',line))
        target=own.pop('affiliate',None)
        attrs=attributes(target,seen) if target else {'format':defaults.get('defaultformat','4'),'stream':defaults.get('defaultstream','1')}
        attrs.update(own)
        for key in ['width','height']:attrs.pop(key,None)
        return attrs
    def resolve(key,seen=None):
        seen=set()if seen is None else seen
        if key in seen:raise ValueError('affiliate cycle')
        seen.add(key);line,record=byname[key]
        if record is not None:return record
        target=re.search(r'affiliate=([^"\s]+)',line)[1];return resolve(target,seen)
    banks[name]={t.lower():dict(resolve(t),name=t,attributes=' '.join(k+'='+v for k,v in sorted(attributes(t).items())))for t,_,_ in bank}
    all_records.update(banks[name])
def texrefs(data):
    for m in re.finditer(b'\x06\0\0\0',data):
        at=m.start()
        if at+40>len(data):continue
        _,size,ver=struct.unpack_from('<III',data,at)
        if not 28<=size<=500 or at+12+size>len(data):continue
        k,n,_=struct.unpack_from('<III',data,at+12);pos=at+24+n
        if k!=1 or n!=4 or pos+12>len(data):continue
        k,n,_=struct.unpack_from('<III',data,pos)
        if k!=2 or not 1<=n<=128 or pos+12+n>len(data):continue
        name=data[pos+12:pos+12+n].split(b'\0')[0]
        if name and all(32<=c<127 for c in name):yield name.decode().lower()
archives={};handles=[]
for img,bank in [('gta3.img','gta3'),('samp.img','samp'),('gta_int.img','gta_int')]:
    f=(models/img).open('rb');handles.append(f);assert f.read(4)==b'VER2';n=struct.unpack('<I',f.read(4))[0];toc=f.read(n*32)
    for i in range(n):
        off,size=struct.unpack_from('<I H',toc,i*32);name=toc[i*32+8:i*32+32].split(b'\0')[0].decode().lower()
        if name.endswith('.dff'):archives[name[:-4]]=(f,off*2048,size*2048,bank)
configs=['data/default.dat','SAMP/gta.dat'];paths={p.relative_to(cache).as_posix().lower():p for p in cache.rglob('*')if p.is_file()}
ides=[]
for config in configs:
    for line in (cache/config).read_text().splitlines():
        if line.strip().upper().startswith('IDE '):ides.append(paths[line.split()[-1].replace('\\','/').lower()])
ides.append(cache/'SAMP/vehicles.ide')
ides.append(cache/'SAMP/peds.ide')
dictionaries={};missing=collections.defaultdict(set);definitions=0
for ide in ides:
    for line in ide.read_text(encoding='utf-8',errors='replace').splitlines():
        line=line.split('#')[0].strip()
        parts=[p.strip()for p in line.split(',')]
        if len(parts)<3 or not parts[0].isdigit():continue
        if ide==cache/'SAMP/peds.ide' and parts[0]!='8':continue
        model,txd=parts[1].lower(),parts[2].lower()
        if model not in archives or not re.fullmatch(r'[a-z0-9_\-]{1,31}',txd):continue
        definitions+=1;f,offset,size,bank=archives[model];f.seek(offset);refs=set(texrefs(f.read(size)))
        target=dictionaries.setdefault(txd,{})
        for name in refs:
            record=next((b[name]for b in [banks[bank],banks['txd'],banks['gta_int'],banks['samp'],banks['gta3'],banks['stock_interiors'],banks['mobile']]if name in b),None)
            if record is None:missing[txd].add(name)
            elif name not in target:target[name]=dict(record,name=name)
reserved={'game','interiors','multiplayer','mobile','menu','player','txd'}
plan={'version':1,'dictionaries':{k:[v[n]for n in sorted(v)]for k,v in sorted(dictionaries.items())if v and k not in reserved},'missing':{k:sorted(v)for k,v in sorted(missing.items())},'sourceManifestVersion':16}
out=Path(__file__).resolve().parents[1]/'Resources/world-textures.json';out.parent.mkdir(parents=True,exist_ok=True);out.write_text(json.dumps(plan,separators=(',',':')))
report={'definitions':definitions,'dictionaries':len(plan['dictionaries']),'textureRecords':sum(map(len,plan['dictionaries'].values())),'payloadBytes':sum(r['bytes']for v in plan['dictionaries'].values()for r in v),'missingNames':len(set().union(*missing.values())),'missingReferences':sum(map(len,missing.values())),'planSHA256':hashlib.sha256(out.read_bytes()).hexdigest(),'runtimeConfirmed':False}
(Path(__file__).resolve().parents[3]/'research/world-textures-plan.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))
for f in handles:f.close()

# Native iOS opens a fixed set of global banks, not 1104 IDE-named banks.
# Flatten affiliates, normalize name hashes and include the stock interior
# supplement, keeping all game textures (including radar/weapon icons).
# World material choices follow the model-bank selection above. Resolve a
# shared name deterministically and record conflicting choices for review.
# Six auxiliary .txd/sibling names exceed the material-name capacity of this
# writer. Leave those in the untouched original game bank (native fallback),
# instead of truncating names or failing preparation of the entire map bank.
base_only_names=sorted(n for n in banks['gta3'] if len(n.encode())>31)
global_records={n:dict(r,name=n) for n,r in banks['gta3'].items() if n not in base_only_names}
choices=collections.defaultdict(list)
for records in plan['dictionaries'].values():
    for r in records:
        choices[r['name'].lower()].append(r)
conflicts={}
priority={'texdb/gta_int/':0,'texdb/samp/':1,'texdb/txd/':2,'texdb/gta3/':3,'textures/gta_int/':4,'texdb/mobile/':5}
for name,records in sorted(choices.items()):
    ordered=sorted(records,key=lambda r:(next((v for k,v in priority.items() if r['source'].startswith(k)),9),r['source'],r['offset']))
    global_records[name]=dict(ordered[0],name=name)
    variants={(r['source'],r['offset']) for r in records}
    if len(variants)>1:conflicts[name]=[list(v)for v in sorted(variants)]
global_plan={'version':2,'dictionaries':{'game':[global_records[n]for n in sorted(global_records)]},'missing':plan['missing'],'sourceManifestVersion':16}
global_path=out.with_name('world-global-textures.json');global_path.write_text(json.dumps(global_plan,separators=(',',':')))
global_report={'textures':len(global_records),'pixelPayloadBytes':sum(r['bytes']for r in global_records.values()),'planSHA256':hashlib.sha256(global_path.read_bytes()).hexdigest(),'collisionChoices':conflicts,'namesKeptInUntouchedBaseBank':base_only_names,'destination':'mods/modpack/texdb/game.bin','runtimeConfirmed':False}
(Path(__file__).resolve().parents[3]/'research/world-global-textures-plan.json').write_text(json.dumps(global_report,indent=2))
print('Global bank:',global_report['textures'],'textures,',global_report['pixelPayloadBytes'],'pixel bytes,',len(conflicts),'shared-name choices')
