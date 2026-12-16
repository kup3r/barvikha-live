"""Pinned upstream bcrypt plugin and license; never download mutable 'latest'."""
from pathlib import Path
import hashlib,urllib.request,zipfile,shutil

VERSION='0.4.2'
COMMIT='91fdf129692abb58c52c4b24f075161803353e5c'
LICENSE_SHA256='0da76b63df3a65e41a589db3c452c2ec2238a43fc73784729c0fd90b0a759c57'
ASSETS={'windows':'cc697427982cb6ba852a13555050938f3fa4ea7b1dbad3c2b5f5a2283c48de61',
        'linux':'c966a29bb6fd18f9e07d0e77d7f5281d4fa011ba5b858ad59bdf85cfbac7823f'}

def install(root:Path,cache:Path,platform:str):
    cache.mkdir(parents=True,exist_ok=True)
    archive=cache/f'samp-bcrypt-{platform}-x86.zip'
    if not archive.exists() or hashlib.sha256(archive.read_bytes()).hexdigest()!=ASSETS[platform]:
        urllib.request.urlretrieve(f'https://github.com/Sreyas-Sreelal/samp-bcrypt/releases/download/{VERSION}/'+archive.name,archive)
    assert hashlib.sha256(archive.read_bytes()).hexdigest()==ASSETS[platform]
    extension='dll' if platform=='windows' else 'so'
    (root/'plugins').mkdir(exist_ok=True)
    includes=root/'barvikha-includes';includes.mkdir(exist_ok=True)
    with zipfile.ZipFile(archive) as z:
        (root/'plugins'/('samp_bcrypt.'+extension)).write_bytes(z.read('plugins/samp_bcrypt.'+extension))
        (includes/'samp_bcrypt.inc').write_bytes(z.read('includes/samp_bcrypt.inc'))
    license_file=cache/'bcrypt-LICENSE.txt'
    if not license_file.exists() or hashlib.sha256(license_file.read_bytes()).hexdigest()!=LICENSE_SHA256:
        urllib.request.urlretrieve(f'https://raw.githubusercontent.com/Sreyas-Sreelal/samp-bcrypt/{COMMIT}/LICENSE',license_file)
    assert hashlib.sha256(license_file.read_bytes()).hexdigest()==LICENSE_SHA256
    shutil.copy2(license_file,root/'bcrypt-LICENSE.txt')

if __name__=='__main__':
    import argparse
    p=argparse.ArgumentParser();p.add_argument('root',type=Path);p.add_argument('cache',type=Path);p.add_argument('platform',choices=ASSETS)
    a=p.parse_args();install(a.root,a.cache,a.platform)
