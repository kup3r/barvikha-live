from pathlib import Path
import struct,re,io,json,hashlib,sys
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'ios-engine-probe'))
from texture_container import readable_descriptor
import argparse
p=argparse.ArgumentParser();p.add_argument('--cache',type=Path,required=True);p.add_argument('--gui-descriptor',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
cache=a.cache;out=a.output;out.mkdir(parents=True,exist_ok=True)
records=[];images={}
def extract(bank,select,descriptor=None):
 folder=cache/'texdb'/bank;txt=Path(descriptor).read_bytes() if descriptor else readable_descriptor((folder/(bank+'.txt')).read_bytes(),bank);entries=re.findall(rb'^"([^"]+)"',txt,re.M);toc=(folder/(bank+'.dxt.toc')).read_bytes()
 with (folder/(bank+'.dxt.dat')).open('rb') as f:
  for i,bname in enumerate(entries):
   name=bname.decode()
   if not select(name):continue
   off=struct.unpack_from('<I',toc,4*(i+1))[0]
   if off==0xffffffff:continue
   f.seek(off);head=f.read(16);_,codec,w,h,sz,comp=struct.unpack('<HHHHII',head);h&=32767
   if comp!=0:raise ValueError('Compressed sprite: '+name)
   four=b'DXT1' if codec in[0x83f0,0x83f1] else b'DXT3' if codec==0x83f2 else b'DXT5';length=w*h*4 if codec==0x1401 else ((w+3)//4)*((h+3)//4)*(8 if four==b'DXT1' else 16);data=f.read(length)
   if codec==0x1401:im=Image.frombytes('RGBA',(w,h),data)
   else:
    hdr=[124,0x81007,h,w,length,0,0]+[0]*11+[32,4,struct.unpack('<I',four)[0],0,0,0,0,0]+[0x1000,0,0,0,0]
    im=Image.open(io.BytesIO(b'DDS '+struct.pack('<31I',*hdr)+data)).convert('RGBA')
   images[name.lower()]=im
   records.append({'name':name.lower(),'source':f'texdb/{bank}/{bank}.dxt.dat','offset':off,'levelSHA256':hashlib.sha256(data).hexdigest(),'size':[w,h]})
extract('gta3',lambda n:bool(re.fullmatch(r'radar\d+',n,re.I)))
extract('txd',lambda n:n.lower().startswith('hud') or n.lower() in ['fist','radar_centre','radar_north','arrow_hud'])
extract('mobile',lambda n:n in ['horn','brake','handbrake','accelerate','armoricon','hud_analognub','hud_circle','hud_trailer','hud_car','hud_crouch','hud_lockon','hud_swapgun','hud_x'])
extract('gui',lambda n:n in ['micro_icon','global_settings','global_menu','global_wallet_icon','global_car','global_gps','s_turn_left','s_turn_right'], a.gui_descriptor)
atlas=Image.new('RGBA',(3072,3072))
for i in range(144):atlas.paste(images[f'radar{i:02}'],((i%12)*256,(i//12)*256))
atlas.save(out/'radar_atlas.png')
for n,im in images.items():
 if not re.fullmatch(r'radar\d+',n):im.save(out/(n+'.png'))
(out/'assets.json').write_text(json.dumps({'radar':{'tiles':144,'columns':12,'bounds':[-3000,-3000,3000,3000],'image':'radar_atlas.png'},'records':records},indent=2))
print('Extracted',len(images)-144,'HUD sprites and original 144-tile radar atlas')
