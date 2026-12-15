"""Publishable verified blob archive; raw APK/cache archives stay local."""
from pathlib import Path
import argparse,hashlib,json,zipfile
from serve_prepared_cache import package

def prepare(root,output):
    manifest,raw,blobs=package(root)
    output.mkdir(parents=True,exist_ok=True)
    tag='native-cache-v16-'+manifest['contentID'][:8]
    archive=output/'Barvikha-native-cache.zip'
    with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=3,allowZip64=True) as z:
        z.writestr('zgta-resources.json',raw)
        for digest,path in sorted(blobs.items()):z.write(path,'blobs/'+digest)
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None
        assert len(z.infolist())==len(blobs)+1
    with archive.open('rb') as f:digest=hashlib.file_digest(f,'sha256').hexdigest()
    result=dict(schema=1,contentID=manifest['contentID'],bytes=archive.stat().st_size,sha256=digest,
        resources=len(manifest['resources']),expandedBytes=sum(r['bytes'] for r in manifest['resources']),
        url='https://github.com/kup3r/barvikha-live/releases/download/'+tag+'/'+archive.name)
    (output/'public-cache.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))
    return result

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--output',type=Path,required=True)
    a=p.parse_args();prepare(a.root,a.output)
