"""Audit and convert every IDE skin, and prepare every authored vehicle input.

This is a staging tool. Its report does not declare an incomplete model set
playable; vehicle rig/physics, pose and runtime admission remain separate.
"""
from pathlib import Path
import argparse,hashlib,json,re,shutil,struct,sys
from audit_barvikha_cache import archive_index
from mobile_textures import MobileTextures,pc_dictionary
from prepare_barvikha_world import original_materials

def inventory(cache,kind):
    rows={}
    for path in [cache/'data'/(kind+'.ide'),cache/'SAMP'/(kind+'.ide')]:
        if not path.exists():continue
        for line in path.read_text(encoding='utf-8',errors='replace').splitlines():
            fields=re.split(r'[\s,]+',line.split('#',1)[0].strip())
            if len(fields)>3 and fields[0].isdigit():rows[int(fields[0])]=fields
    return rows

def referenced_textures(reader,data,geometry):
    """Require pixels for actual faces, preserving unused material declarations.

    Some authored DFFs retain unrelated materials without a triangle using them.
    The real native reader also skips empty material buckets. No DFF or pixel is
    rewritten here; used missing names still fail below and in native admission.
    """
    required=set();declared=set()
    for child in reader.children(data,geometry):
        if child[0]!=15:continue
        parts=reader.children(data,child);info=reader.first(parts,1)
        if info is None or info[2]-info[1]<16:raise ValueError('Missing geometry struct')
        flags,tex,native,triangles,vertices,morphs=struct.unpack_from('<HBBIII',data,info[1])
        if native or triangles>2_000_000 or vertices>2_000_000:raise ValueError('Unsupported geometry for texture references')
        palette=reader.materials(data,reader.first(parts,8))
        declared.update(name for _,name in palette if name)
        tex=tex or (1 if flags&4 else 2 if flags&0x80 else 0)
        at=info[1]+16+vertices*(4 if flags&8 else 0)+vertices*8*tex
        if at+triangles*8>info[2]:raise ValueError('Truncated source triangle table')
        for i in range(triangles):
            a,b,material,c=struct.unpack_from('<4H',data,at+i*8)
            if max(a,b,c)>=vertices or material>=len(palette):raise ValueError('Invalid source triangle/material reference')
            name=palette[material][1]
            if name:required.add(name)
    return required,declared-required

def canonical_handling(source,destination):
    """Translate only the mobile ABS boolean spelling to the PC 0/1 spelling."""
    raw=source.read_bytes();text=raw.decode('ascii');rows=[];changes=[]
    for line in text.splitlines():
        content,separator,comment=line.partition(';');fields=content.split()
        if len(fields)==36 and fields[0][0] not in '!%$^' and fields[19].lower() in ['true','false']:
            before=fields[19];fields[19]='1' if before.lower()=='true' else '0'
            changes.append(dict(identifier=fields[0],column=19,source=before,canonical=fields[19]))
            line=' '.join(fields)+(separator+comment if separator else '')
        rows.append(line)
    data=('\n'.join(rows)+'\n').encode('ascii');destination.write_bytes(data)
    destination.with_suffix('.adaptation.json').write_text(json.dumps(dict(sourceSHA256=hashlib.sha256(raw).hexdigest(),canonicalSHA256=hashlib.sha256(data).hexdigest(),changes=changes),indent=2)+'\n')

def canonical_empty_shadow(reader,data):
    """Canonicalize the empty COL3 shadow marker in a derived DFF only.

    Real GTA's V3 loader derives shadow availability from all three count/offset
    fields (gta-reversed commit 7beed6d04dc4a113dcce06e096c1d432882896de,
    source/game_sa/FileLoader.cpp, LoadCollisionModelVer3). Our strict native
    reader additionally requires flag 16 to agree. A genuinely empty shadow has
    no pixels, vertices or physical triangles to discard. All other records stay
    byte-identical and still pass through the unchanged bounded native reader.
    """
    body=bytearray(data);changes=[]
    clump=reader.first(list(reader.chunks(data,0,len(data))),16)
    for extension in reader.children(data,clump):
        if extension[0]!=3:continue
        for plugin in reader.children(data,extension):
            if plugin[0]!=0x253f2fa:continue
            at,end=plugin[1],plugin[2]
            while at+8<=end and data[at:at+4] in [b'COLL',b'COL2',b'COL3']:
                size=struct.unpack_from('<I',data,at+4)[0];last=at+8+size
                if size<24 or last>end:raise ValueError('Truncated authored COL model')
                if data[at:at+4]==b'COL3':
                    if last-at<120:raise ValueError('Truncated COL3 header')
                    flags=struct.unpack_from('<I',data,at+80)[0]
                    if flags&16 and struct.unpack_from('<3I',data,at+108)==(0,0,0):
                        struct.pack_into('<I',body,at+80,flags&~16)
                        changes.append(dict(offset=at+80,originalFlags=flags,canonicalFlags=flags&~16,policy='empty-shadow-count-and-offsets'))
                at=last
    return bytes(body),changes

def prepare(cache,decoded,engine,plan,out,base,retry=False,vehicles_only=False):
    sys.path.insert(0,str(engine.resolve()))
    from tools.assets import prepare_native_models as models,prepare_native_skeletons as skeletons
    game=out/'game';target=game/'native/models';target.mkdir(parents=True,exist_ok=True)
    world=game/'world';world.mkdir(exist_ok=True)
    if not vehicles_only:
        for file in (base/'game/world').glob('anim*.bin'):shutil.copy2(file,world/file.name)
        for name in ['pedanims.bin','anims.json']:shutil.copy2(base/'game/world'/name,world/name)
    models.GAME=game;models.OUTPUT=target;skeletons.GAME=game;skeletons.OUTPUT=target
    models.materials=lambda data,chunk:original_materials(models,data,chunk)
    bank=MobileTextures(cache,json.loads(plan.read_text()));textures={r['name'].lower():r for r in bank.dictionaries['game']}
    assets=archive_index(decoded);tables={kind:inventory(cache,kind) for kind in ['peds','vehicles']}
    report=dict(sourceSkins=len(tables['peds']),sourceVehicles=len(tables['vehicles']),skins=[],vehicles=[],errors=[],stage='staging; runtime admission not performed')
    pending=None
    if retry:
        report=json.loads((out/'full-actor-report.json').read_text())
        pending={(r['kind'],r['id']) for r in report['errors']};report['errors']=[]
    for kind,rows in tables.items():
        if vehicles_only and kind=='peds':continue
        for identifier,row in sorted(rows.items()):
            if pending is not None and (kind,identifier) not in pending:continue
            name=row[1].lower()
            try:
                candidates=assets.get(name+'.dff',[])
                if not candidates:raise ValueError('No authored DFF in decoded source archives')
                path,offset,length=candidates[-1]
                with path.open('rb') as stream:stream.seek(offset);data=stream.read(length)
                if len(data)<12:raise ValueError('Truncated DFF')
                chunk,size,_=struct.unpack_from('<III',data)
                if chunk!=16 or size>len(data)-12:raise ValueError('Unsupported DFF wrapper')
                data=data[:size+12];source_digest=hashlib.sha256(data).hexdigest()
                data,collision_changes=canonical_empty_shadow(models,data) if kind=='vehicles' else (data,[])
                (game/(name+'.dff')).write_bytes(data)
                clump=models.first(list(models.chunks(data,0,len(data))),16)
                geometry=models.first(models.children(data,clump),26)
                used,unused=referenced_textures(models,data,geometry)
                selected={}
                for texture in used:
                    source=texture if texture in textures else texture[:-4] if texture.endswith('.png') and texture[:-4] in textures else None
                    if source is not None:selected[texture]={**textures[source],'name':texture}
                missing=used-selected.keys()
                if missing:raise ValueError('Missing actual textures: '+','.join(sorted(missing)))
                if kind=='vehicles' and 'vehiclelightson128' in textures:selected['vehiclelightson128']=textures['vehiclelightson128']
                (game/(name+'.txd')).write_bytes(pc_dictionary(bank,[selected[n] for n in sorted(selected)]))
                record=dict(id=identifier,model=name,sourceSHA256=source_digest,preparedDFFSHA256=hashlib.sha256(data).hexdigest(),collisionNormalization=collision_changes,textures=len(used),unusedDeclaredTextures=sorted(unused),
                    textureAliases={name:name[:-4] for name in selected if name.endswith('.png') and name not in textures})
                if kind=='peds':
                    vertices,triangles=models.convert(game/(name+'.dff'),target/(name+'.bin'),pedestrian=True)
                    skeleton=skeletons.export_skeleton(name)
                    record.update(vertices=vertices,triangles=triangles,bones=skeleton['bones'])
                    report['skins'].append(record)
                else:
                    record.update(handling=row[4].lower(),type=row[3].lower(),ide=row)
                    report['vehicles'].append(record)
            except Exception as error:
                report['errors'].append(dict(kind=kind,id=identifier,model=name,error=str(error)))
            if identifier%20==0:
                print(kind,identifier,'skins',len(report['skins']),'vehicle inputs',len(report['vehicles']),'issues',len(report['errors']),flush=True)
                (out/'full-actor-report.json').write_text(json.dumps(report,indent=2)+'\n')
    bank.close()
    if not vehicles_only:(target/'index.json').write_text(json.dumps(dict(peds={str(r['id']):r['model'] for r in report['skins']},vehicles={},weapons={})))
    inputs=out/'inputs';inputs.mkdir(exist_ok=True)
    vehicles=[dict(id=r['id'],sourceID=r['id'],model=r['model'],handling=r['handling'],type=r['type'],animation=r['ide'][6]) for r in report['vehicles']]
    (inputs/'vehicles.json').write_text(json.dumps(vehicles,indent=2))
    (inputs/'vehicles.ide').write_text('cars\n'+'\n'.join(', '.join(r['ide']) for r in report['vehicles'])+'\nend\n')
    canonical_handling(cache/'SAMP/handling.cfg',inputs/'handling.cfg');shutil.copy2(cache/'data/carcols.dat',inputs/'carcols.dat')
    (out/'full-actor-report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({k:len(v) if isinstance(v,list) else v for k,v in report.items()},indent=2))

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for name in ['cache','decoded','engine','plan','out','base']:p.add_argument('--'+name,type=Path,required=True)
    p.add_argument('--retry',action='store_true')
    p.add_argument('--vehicles-only',action='store_true')
    a=p.parse_args();prepare(a.cache,a.decoded,a.engine,a.plan,a.out,a.base,a.retry,a.vehicles_only)
