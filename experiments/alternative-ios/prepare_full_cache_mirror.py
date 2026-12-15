"""Verify and mirror all 18 original cache parts, not the selected runtime profile."""
from pathlib import Path
import argparse,hashlib,json,subprocess

def prepare(config,distribution,output,publish):
    package=json.loads(config.read_text(encoding='utf-8'))['gameResources']
    local=json.loads((distribution/'archive-index.json').read_text(encoding='utf-8'))['archives']
    by_digest={r['sha256']:distribution/r['file'] for r in local}
    tag='barvikha-full-cache-v16';base='https://github.com/kup3r/barvikha-live/releases/download/'+tag+'/'
    files=[]
    for row in package['archives']:
        path=by_digest[row['sha256']]
        assert path.stat().st_size==row['bytes']
        with path.open('rb') as stream:assert hashlib.file_digest(stream,'sha256').hexdigest()==row['sha256']
        row['url']=base+path.name;files.append(path)
    assert len(files)==18 and len({p.name for p in files})==18
    assert sum(p.stat().st_size for p in files)==package['bytes']
    package['url']=package['archives'][0]['url']
    package['notice']='Полный исходный кэш Барвихи. Состав исходников и готовность моделей нативного движка учитываются отдельно.'
    output.mkdir(parents=True,exist_ok=True)
    manifest=output/'public-full-cache.json';manifest.write_text(json.dumps(package,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    notes=output/'FULL-CACHE.txt'
    notes.write_text('Complete original Barvikha mobile cache, version 16. All 18 existing ZIP parts verified by size and SHA-256.\n'
        'Download bytes: '+str(package['bytes'])+'; unpacked bytes: '+str(package['unpacked_bytes'])+'.\n'
        'This archive set preserves all source files. It is separate from the native prepared runtime and does not claim every model has already been ported.\n',encoding='utf-8')
    print('Verified full cache:',len(files),'parts;',package['bytes'],'download bytes;',package['unpacked_bytes'],'unpacked bytes',flush=True)
    if publish:
        subprocess.run(['gh','release','create',tag,*map(str,files),str(manifest),'--repo','kup3r/barvikha-live','--draft','--prerelease',
            '--title','Barvikha full source cache v16','--notes-file',str(notes)],check=True)
    return package

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--config',type=Path,required=True);p.add_argument('--distribution',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True);p.add_argument('--upload',action='store_true');a=p.parse_args()
    prepare(a.config,a.distribution,a.output,a.upload)
