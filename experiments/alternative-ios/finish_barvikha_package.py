"""Build runtime metadata from actual converted cache files and source tables.

The package targets the current Foundation: skin 8, standard car slot 411 mapped
to Divo, unarmed and pistol. Missing source models are reported, never fabricated.
"""
from pathlib import Path
import argparse,hashlib,json,math,os,re,shutil,struct
from PIL import Image,ImageOps

def write(path,value):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_text(json.dumps(value,separators=(',',':'),ensure_ascii=False)+'\n',encoding='utf-8')

def durations(path):
    data=path.read_bytes();magic,count,aliases,version=struct.unpack_from('<4sIII',data);at=16
    if magic!=b'CLP1' or version!=1:raise ValueError('Missing real CLP1 library')
    def string():
        nonlocal at
        n=struct.unpack_from('<H',data,at)[0];at+=2
        value=data[at:at+n].decode();at+=n;return value
    result={}
    for _ in range(count):
        name=string();length,tracks=struct.unpack_from('<fI',data,at);at+=8;result[name]=length
        for _ in range(tracks):
            bone,keys,positioned=struct.unpack_from('<iII',data,at);at+=12
            if positioned>1 or not 0<keys<=100000:raise ValueError('Invalid animation track')
            at+=keys*(32 if positioned else 20)
    for _ in range(aliases):
        name,source,base=string(),string(),string();result[name]=result[source]
    if at!=len(data):raise ValueError('Animation library trailing bytes')
    return result

def combat(cache,game,clips):
    rows={};active=False
    for line in (cache/'data/melee.dat').read_text(encoding='latin1').splitlines():
        f=line.split('#',1)[0].split()
        if f==['START_COMBO','UNARMED_1']:active=True;continue
        if active and f==['END_COMBO']:break
        if active and f:rows[f[0]]=f[1:]
    if rows.get('ANIMGROUP')!=['melee_1']:raise ValueError('Unsupported unarmed association')
    def blow(key):
        f=rows[key]
        return dict(hit=float(f[0]),chain=float(f[1]),radius=float(f[2]),level=f[3],damage=float(f[4]))
    def swing(clip,key,repeat=None):
        source=blow(key);length=clips[clip];end=min(length,source['chain']/30)
        if source['hit']/30>length:raise ValueError('Unarmed clip and source marker disagree')
        loop=dict(start=0,end=end,fire=source['hit']/30,every=end)
        if repeat is not None:loop['again']=repeat
        return dict(clip=clip,loop=loop)
    attacks=[swing('ped/fighta_'+str(n),'ATTACK'+str(n)) for n in range(1,4)]
    unarmed=dict(id=0,loop=attacks[0]['loop'],crouched=attacks[0]['loop'],twin=False,arm=False,reloads=False,through=True,
        clips=dict(fire=attacks[0]['clip'],guardIdle='ped/fightidle',guardBlock='ped/fighta_block'),swings=attacks,
        moving=swing('ped/fighta_m','AMOVING'),ground=swing('ped/fighta_g','AGROUND',float(rows['AGROUND'][7])/30),
        guardAt=float(rows['ABLOCK'][0])/30,guardTo=float(rows['ABLOCK'][1])/30,use='melee',aims=False)
    melee=dict(id=0,range=float(rows['RANGES'][0]),blocks=True,combo=dict(group='melee_1',
        attacks=[blow('ATTACK'+str(n)) for n in range(1,4)],flags=rows['FLAGS'][0]),moving=blow('AMOVING'),ground=blow('AGROUND'))
    candidates=[]
    for line in (cache/'SAMP/weapon.dat').read_text(encoding='latin1').splitlines():
        f=line.split('#',1)[0].split()
        if len(f)>=26 and f[:2]==['$','PISTOL'] and f[5]=='346' and f[14]=='1':candidates.append(f)
    if len(candidates)!=1:raise ValueError('Pistol source row is not unique')
    f=candidates[0];flags=int(f[25],16)
    pistol_clips=dict(fire='colt45/colt45_fire',crouchFire='colt45/colt45_crouchfire',
        reload='colt45/colt45_reload',crouchReload='colt45/colt45_crouchreload')
    if not all(clips.get(c,0)>0 for c in pistol_clips.values()):raise ValueError('Missing original pistol animation')
    loop=lambda offset:dict(zip(['start','end','fire'],[float(v)/30 for v in f[offset:offset+3]]))
    pistol=dict(id=22,skill=1,loop=loop(18),crouched=loop(21),twin=bool(flags&0x800),arm=bool(flags&2),
        reloads=bool(flags&0x1000),through=False,moveSpeed=float(f[17]),breakout=float(f[24])/30,
        continuous=bool(flags&0x400),clips=pistol_clips,use='gun',aims=bool(flags&13),
        flags=dict(firstPerson=bool(flags&4),arm=bool(flags&2),heavy=bool(flags&0x200),
            crouchFire=bool(flags&0x2000),moveAim=bool(flags&16),moveFire=bool(flags&32)))
    write(game/'native/foot-animation.json',dict(version=1,weapons=[unarmed,pistol]))
    write(game/'native/melee.json',dict(version=1,weapons=[melee]))
    write(game/'native/weapons.json',dict(version=1,definitions=[dict(id=0,name='Кулак',slot=0),
        dict(id=22,name='Пистолет',modelName='colt45',slot=int(f[7]))],stats={
            '0':dict(range=melee['range'],clip=0,loop=[0,10,5],anim='unarmed',fire='MELEE',damage=melee['combo']['attacks'][0]['damage']),
            '22':dict(range=float(f[4]),targetRange=float(f[3]),clip=int(f[9]),damage=float(f[10]),
                loop=list(map(float,f[18:21])),anim=f[8],fire=f[2],accuracy=float(f[16]),slot=int(f[7]))}))

def rider_metadata(cache,game,clips):
    """Match upstream NativeInstalledCarRider's ordinary/low-car definitions.

    Seat coordinates remain authored GTA Z-up, before runtime body conversion.
    """
    physical=json.loads((game/'native/vehicles.physics.json').read_text())['models']
    source={}
    for line in (cache/'SAMP/handling.cfg').read_text().splitlines():
        f=line.split(';',1)[0].split()
        if len(f)==36 and f[0].upper() in ['TAXI','SUPERGT']:source[f[0].upper()]=f
    riders={};seating={}
    for ident,row in physical.items():
        f=source['SUPERGT' if ident=='411' else 'TAXI'];flags=int(f[31],16);family=int(f[35])
        low=bool(flags&4);low_doors=family==1 if family in [0,1,2,13,15,16,17,18,19,20,21,25] else low
        sides=lambda stem:['ped/'+stem+'_lhs','ped/'+stem+'_rhs']
        group=dict(open=sides('car_open'),openRear=sides('car_open'),getIn=sides('car_getinl' if low_doors else 'car_getin'),
            getInRear=sides('car_getinl' if low_doors else 'car_getin'),pullOut=sides('car_pulloutl' if low_doors else 'car_pullout'),
            closeIn=sides('car_closedoorl' if low_doors else 'car_closedoor'),closeInRear=sides('car_closedoorl' if low_doors else 'car_closedoor'),
            getOut=sides('car_getoutl' if low_doors else 'car_getout'),getOutRear=sides('car_getoutl' if low_doors else 'car_getout'),
            closeOut=sides('car_close'),closeOutRear=sides('car_close'),getInTime=0.5,getOutTime=-0.5,
            doorOpenOut=[.41,.8],doorCloseIn=[.3,.45],doorOpenIn=[.06,.43],doorCloseOut=[.2,.43],special=0,
            shuffle='ped/car_lshuffle_rhs' if low_doors else 'ped/car_shuffle_rhs',
            jacked=['ped/car_ljackedlhs','ped/car_ljackedrhs'] if low_doors else ['ped/car_jackedlhs','ped/car_jackedrhs'])
        selected=dict(sit='ped/car_lsit' if low else 'ped/car_sit',still='ped/car_lsit' if low else 'ped/car_sit',
            passenger='ped/car_sitplo' if low else 'ped/car_sitp',left='ped/drive_lo_l' if low else 'ped/drive_l',
            right='ped/drive_lo_r' if low else 'ped/drive_r',deadLeft='ped/car_dead_lhs',deadRight='ped/car_dead_rhs',
            entry=group['getIn'][0],exit=group['getOut'][0])
        names=list(selected.values())+[c for k,v in group.items() for c in (v if isinstance(v,list) else [v]) if isinstance(c,str)]
        if not all(clips.get(c,0)>0 for c in names):raise ValueError('Source car association has missing clips: '+ident)
        seats=[dict(at=p,side=-1 if n%2==0 else 1,rear=n>=2,opens=n<len(row['doorPositions']),
            door=n+2) for n,p in enumerate(row['seatPositions'])]
        riders[ident]=dict(model=row['model'],astride=False,clips=selected,seats=seats,origin=row['origin'],group=group,
            originalVehicleAnimationGroup=family,afloat=False)
        seating[ident]=dict(astride=False,clips=selected,boarding={k:v for k,v in group.items() if isinstance(v,list) and v and isinstance(v[0],str)})
    write(game/'native/riders.json',dict(version=2,models=riders))
    write(game/'native/seating.json',dict(version=1,models=seating))

def hud(cache,root,textures):
    textures_index=json.loads((textures/'textures.json').read_text())['textures']
    game=root/'game';out=game/'native/hud';out.mkdir(parents=True,exist_ok=True)
    metrics={};font=None;tag=''
    for line in (cache/'data/fonts.dat').read_bytes().decode('latin1').splitlines():
        line=line.split('#',1)[0].strip()
        if not line:continue
        if line.startswith('['):tag=line;continue
        n=list(map(int,line.split()))
        if tag=='[FONT_ID]':font=n[0];metrics[font]={}
        elif tag in ['[PROP]','[UNPROP]','[REPLACEMENT_SPACE_CHAR]']:metrics[font].setdefault(tag,[]).extend(n)
    def table(n):
        m=metrics[n]
        if len(m['[PROP]'])!=208:raise ValueError('Invalid source font metrics')
        return dict(widths=m['[PROP]'],fixed=m['[UNPROP]'][0],space=m['[REPLACEMENT_SPACE_CHAR]'][0])
    write(out/'font-layout.json',dict(font1=table(1),font2=table(0)))
    for name in ['font1','font2']:
        source=Image.open(textures/textures_index[name]['png']).convert('RGBA')
        white=Image.new('RGBA',source.size,(255,255,255,255));white.putalpha(source.getchannel('A'));white.save(out/(name+'-white.png'))
    names=sorted(n for n,r in textures_index.items() if (n.startswith('radar_') or r['source'].lower().startswith('texdb/hud')) and n not in ['font1','font2'])
    if 'radar_rim' not in names and 'radardisc' in names:names.append('radar_rim')
    atlas=Image.new('RGBA',(2048,math.ceil(len(names)/16)*128));rectangles={}
    for n,name in enumerate(names):
        if name=='radar_rim' and name not in textures_index:
            # The source stores a quadrant, not a complete circular rim.
            quarter=Image.open(textures/textures_index['radardisc']['png']).convert('RGBA');side=quarter.width
            source=Image.new('RGBA',(side*2,side*2));source.paste(quarter,(0,0));source.paste(ImageOps.mirror(quarter),(side,0))
            source.paste(ImageOps.flip(quarter),(0,side));source.paste(ImageOps.flip(ImageOps.mirror(quarter)),(side,side))
        else:source=Image.open(textures/textures_index[name]['png']).convert('RGBA')
        source.thumbnail((128,128),Image.Resampling.LANCZOS)
        x,y=(n%16)*128,(n//16)*128;atlas.paste(source,(x,y));rectangles[name]=[x,y,source.width,source.height]
    atlas.save(out/'sprites.png');write(out/'sprites.json',dict(rectangles=rectangles));write(out/'places.json',dict(places=[]))
    missing=[];map_image=Image.new('RGBA',(3072,3072))
    for i in range(144):
        name='radar'+str(i).zfill(2)
        if name not in textures_index:missing.append(name);continue
        source=Image.open(textures/textures_index[name]['png']).convert('RGBA').resize((256,256),Image.Resampling.LANCZOS)
        map_image.paste(source,((i%12)*256,(i//12)*256))
    if missing:raise ValueError('Missing actual map tiles: '+','.join(missing))
    target=root/'tools/map';target.mkdir(parents=True,exist_ok=True);map_image.save(target/'radar.webp',lossless=True)

def finish(cache,root,textures):
    game=root/'game';report=json.loads((game/'world/conversion-report.json').read_text())
    errors={k:v for k,v in report['cells'].items() if 'error'in v}
    if errors:raise ValueError('Refusing incomplete native cells: '+str(errors))
    water=[]
    for line in (cache/'data/water.dat').read_text().splitlines():
        f=line.split('#',1)[0].split()
        if not f or f==['processed']:continue
        count=len(f)//7
        if count not in [3,4] or len(f)%7 not in [0,1]:raise ValueError('Water source layout')
        flag=int(f[-1]) if len(f)%7 else 0
        points=[[float(v) for v in f[i*7:i*7+3]] for i in range(count)]
        if flag&1 and max(p[2] for p in points)<=950:water.append([v for point in sorted(points,key=lambda p:(p[1],p[0])) for v in point])
    convert=lambda prefix:[{k:r[k] for k in ['cell','layers','triangles','blend','sharp']} for name,r in report['cells'].items() if name.startswith(prefix)]
    write(game/'world/index.json',dict(sourceProfile='barvikha-mobile-v16',bootstrapCell=136,farPolicy='detail-only',
        cell=64,columns=32,tiles=[],detail=dict(cell=128,columns=16,cells=convert('c')),inside=dict(cells=convert('i')),water=water))
    write(game/'world/source-report.json',report)
    write(game/'world/peds.json',dict(styles=dict(man=dict(walk='walk_player',run='run_player',sprint='sprint_civi',idle='idle_stance')),
        peds=[['male01','male01','man','civmale',9],['1chel_v_kepke','bmotR1','man','civmale',9]]))
    write(game/'native/samp-skins.json',dict(schema=1,skins=[dict(legacyID=7,nativeID=7,model='male01'),dict(legacyID=8,nativeID=8,model='1chel_v_kepke')]))
    clips=durations(game/'native/models/animations.clips.bin');combat(cache,game,clips);rider_metadata(cache,game,clips);hud(cache,root,textures)
    return dict(exteriorCells=len(convert('c')),interiorCells=len(convert('i')),animationNames=len(clips),sourceModelIssues=len(report['modelIssues']),
        missingSourceTextures=report['missingTextures'],farLOD=False,physicalDeviceValidated=False)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--cache',type=Path,required=True);p.add_argument('--root',type=Path,required=True)
    p.add_argument('--textures',type=Path,required=True);a=p.parse_args()
    print(json.dumps(finish(a.cache,a.root,a.textures),indent=2))
