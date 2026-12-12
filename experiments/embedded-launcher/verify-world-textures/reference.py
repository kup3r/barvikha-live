"""Independent RSC1 writer for comparison with the Swift device preparation."""
from pathlib import Path
import hashlib,json,struct,zlib,argparse
p=argparse.ArgumentParser();p.add_argument('cache',type=Path);p.add_argument('plan',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
plan=json.loads(a.plan.read_text());records={};total=0
paths={p.relative_to(a.cache).as_posix().lower():p for p in a.cache.rglob('*')if p.is_file()}
handles={}
try:
    for name,entries in sorted(plan['dictionaries'].items()):
        text=b'cat=0 name=Default onfoot=5 slow=5 fast=5 defaultformat=2 defaultstream=0\n';toc=[];size=0
        for entry in entries:
            h=bytes.fromhex(entry['header']);w,height=struct.unpack_from('<HH',h,4);height&=32767
            text+=f'"{entry["name"]}" width={w} height={height} {entry.get("attributes", "")}\n'.encode();toc.append(size);size+=entry['bytes']
        toc=struct.pack('<'+'I'*(len(toc)+1),size,*toc);dat=64+len(text)+len(toc);end=dat+size
        header=struct.pack('<16I',0x31435352,1,64,end,len(entries),2,64,len(text),zlib.crc32(text),64+len(text),len(toc),zlib.crc32(toc),dat,size,end,0)
        sha=hashlib.sha256(header+text+toc)
        for entry in entries:
            key=entry['source'].lower()
            if key not in handles:handles[key]=paths[key].open('rb')
            stream=handles[key];stream.seek(entry['offset']);header=stream.read(16);assert header.hex()==entry['header']
            h=0
            for c in entry['name'].lower().encode()[:31]:h=(h*33+c)&0xffffffff
            h=(h+(h>>5))&0xffff;sha.update(struct.pack('<H',h)+header[2:]);remaining=entry['bytes']-16
            while remaining:
                chunk=stream.read(min(remaining,1024*1024));assert chunk;sha.update(chunk);remaining-=len(chunk)
        records[name]={'bytes':end,'sha256':sha.hexdigest()};total+=end
finally:
    for stream in handles.values():stream.close()
a.output.write_text(json.dumps({'planSHA256':hashlib.sha256(a.plan.read_bytes()).hexdigest(),'dictionaries':records,'bytes':total},indent=2))
print('Independent reference:',len(records),'dictionaries;',total,'bytes')
