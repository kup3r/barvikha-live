"""Install the verified resource set into an isolated simulator app container."""
from pathlib import Path
import json,zipfile,hashlib,urllib.request,stat,argparse,shutil
p=argparse.ArgumentParser();p.add_argument('--root',required=True);p.add_argument('--mode',choices=['empty','full','full_mapped'],default='empty');args=p.parse_args()
root=Path(args.root).resolve();root.mkdir(parents=True,exist_ok=True)
if args.mode=='empty':
    print('Empty root for loader/API probe',flush=True)
    raise SystemExit(0)
config=json.loads((Path(__file__).resolve().parents[2]/'config/launcher.json').read_text(encoding='utf-8'))['gameResources']
assert shutil.disk_usage(root).free>=config['required_free_bytes'],'Not enough storage for the complete cache'
packed=root.parent/'probe-part.zip'
for i,part in enumerate(config['archives']):
    digest=hashlib.sha256();size=0
    with urllib.request.urlopen(urllib.request.Request(part['url'],headers={'User-Agent':'BarvikhaCompatibilityResearch/1.0'}),timeout=90)as source,packed.open('wb')as output:
        while True:
            block=source.read(1024*1024)
            if not block:break
            output.write(block);digest.update(block);size+=len(block)
    assert size==part['bytes']and digest.hexdigest()==part['sha256'],'Bad cache archive'
    target=(root/part['target']).resolve();assert target==root or root in target.parents
    with zipfile.ZipFile(packed)as archive:
        for item in archive.infolist():
            assert not item.filename.startswith('/')and '\\'not in item.filename and ':'not in item.filename and '..'not in Path(item.filename).parts
            assert stat.S_IFMT(item.external_attr>>16)!=stat.S_IFLNK
            location=(target/item.filename).resolve();assert root in location.parents
        archive.extractall(target)
    packed.unlink();print(f'Installed verified part {i+1}/{len(config["archives"])}',flush=True)
files=[f for f in root.rglob('*')if f.is_file()]
assert len(files)==config['files']and sum(f.stat().st_size for f in files)==config['unpacked_bytes'],'Final cache does not match the manifest'
print('Complete cache prepared:',len(files),'files',config['unpacked_bytes'],'bytes')
if args.mode=='full_mapped':
    # Streaming.cpp in the pinned engine reads these VER2 archives from renamed
    # locations. Use the real Barvikha archive contents, never placeholder data.
    # The original cache contains an empty upper-case Textures directory.
    # Preserve the exact lower-case spelling expected by the native file index.
    for directory in root.iterdir():
        if directory.is_dir() and directory.name.lower()=='textures' and directory.name!='textures':
            temporary=root/'texture-case-normalization'
            assert temporary.parent==root and not temporary.exists()
            directory.rename(temporary)
            temporary.rename(root/'textures')
            break
    if (root/'Text').is_dir():
        temporary=root/'text-case-normalization'
        (root/'Text').rename(temporary)
        temporary.rename(root/'TEXT')
    aliases={
        'textures/game.img':'texdb/gta3.img',
        'textures/interiors.img':'texdb/gta_int.img',
        'textures/multiplayer.img':'texdb/samp.img',
        'textures/mpcoll.img':'texdb/SAMPCOL.img',
        'textures/player.img':'texdb/player.img',
    }
    for destination,source in aliases.items():
        src=root/source;dst=root/destination
        with src.open('rb')as stream:assert stream.read(4)==b'VER2','Not a VER2 model archive'
        dst.parent.mkdir(parents=True,exist_ok=True)
        if dst.exists():dst.unlink()
        shutil.copy2(src,dst)
        assert dst.stat().st_size==src.stat().st_size and dst.stat().st_nlink==1
    for destination,source in {'data/script/main.scm':'SAMP/main.scm','data/gta.dat':'SAMP/gta.dat'}.items():
        dst=root/destination;dst.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(root/source,dst)
    from texture_container import adapt
    report=adapt(root,root/'textures')
    (root/'texture-conversion-report.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    assert report['complete'],'Unsupported texture database; refusing incomplete native probe'
    print('Real geometry projection and seven lossless texture containers prepared',flush=True)
