"""Prepare pinned native libraries for a disposable ARM64 simulator compatibility probe."""
from pathlib import Path
import urllib.request,zipfile,hashlib,struct,plistlib,subprocess,json,argparse,shutil

HERE=Path(__file__).resolve().parent
SDK_URL='https://resa-mp.com/api/download/ios/resa-ios-1.2.3-e71c4a4a8078.ipa'
SDK_SHA='e71c4a4a807805d3f9d34906cc8106c7dc6ee0076a6779cfa0fcfd857d7ba741'

def fetch(url,path,expected=None):
    path.parent.mkdir(parents=True,exist_ok=True)
    request=urllib.request.Request(url,headers={'User-Agent':'BarvikhaCompatibilityResearch/1.0'})
    digest=hashlib.sha256();count=0
    with urllib.request.urlopen(request,timeout=90)as source,path.open('wb')as output:
        while True:
            block=source.read(1024*1024)
            if not block:break
            output.write(block);digest.update(block);count+=len(block)
    if expected and digest.hexdigest()!=expected:raise ValueError('Downloaded file SHA-256 mismatch')
    return count

def arm64_slice(data):
    magic=struct.unpack_from('>I',data)[0]
    if magic in [0xcafebabe,0xcafebabf]:
        count=struct.unpack_from('>I',data,4)[0];entries=[]
        for i in range(count):
            if magic==0xcafebabe:cpu,sub,offset,size,align=struct.unpack_from('>IIIII',data,8+i*20)
            else:cpu,sub,offset,size,align,reserved=struct.unpack_from('>IIQQII',data,8+i*32)
            if cpu==0x0100000c:entries.append((sub&0xffffff,offset,size))
        if not entries:raise ValueError('No ARM64 vendor slice')
        sub,offset,size=sorted(entries)[0];return data[offset:offset+size]
    if struct.unpack_from('<I',data)[0]!=0xfeedfacf:raise ValueError('Not ARM64 Mach-O')
    return data

def simulator_metadata(path):
    # Unsupported research adaptation only; never used for a device build.
    data=bytearray(arm64_slice(path.read_bytes()));commands,size=struct.unpack_from('<II',data,16)
    offset=32;output=[];first_section=len(data)
    for _ in range(commands):
        cmd,length=struct.unpack_from('<II',data,offset);chunk=bytearray(data[offset:offset+length])
        if cmd==0x19:
            for i in range(struct.unpack_from('<I',chunk,64)[0]):
                section=72+i*80;file_offset=struct.unpack_from('<I',chunk,section+48)[0]
                if file_offset:first_section=min(first_section,file_offset)
        if cmd==0x32:struct.pack_into('<I',chunk,8,7)
        if cmd==0x25:
            minimum,sdk=struct.unpack_from('<II',chunk,8)
            chunk=bytearray(struct.pack('<IIIIII',0x32,24,7,minimum,sdk,0))
        output.append(chunk);offset+=length
    commands_blob=b''.join(output)
    if 32+len(commands_blob)>first_section:raise ValueError('Not enough Mach-O header padding')
    data[32:32+len(commands_blob)]=commands_blob;struct.pack_into('<I',data,20,len(commands_blob))
    path.write_bytes(data)

def prepare():
    vendor=HERE/'vendor';vendor.mkdir(exist_ok=True)
    ipa=vendor/'official-resa-1.2.3.ipa'
    if not ipa.exists()or hashlib.sha256(ipa.read_bytes()).hexdigest()!=SDK_SHA:fetch(SDK_URL,ipa,SDK_SHA)
    output=vendor/'Frameworks';output.mkdir(exist_ok=True)
    with zipfile.ZipFile(ipa)as archive:
        for name in ['bass','alloader','alyn_resa']:
            prefix=f'Payload/ReSALauncher.app/Frameworks/{name}.framework/'
            framework=output/(name+'.framework');framework.mkdir(exist_ok=True)
            for entry in archive.infolist():
                if not entry.filename.startswith(prefix)or entry.is_dir():continue
                relative=entry.filename[len(prefix):]
                path=(framework/relative).resolve()
                if framework.resolve()not in path.parents:raise ValueError('Invalid SDK archive path')
                path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(archive.read(entry))
            binary=framework/name
            subprocess.run(['codesign','--remove-signature',str(binary)],capture_output=True,check=False)
            simulator_metadata(binary)
            info=framework/'Info.plist'
            properties=plistlib.loads(info.read_bytes());properties['CFBundleSupportedPlatforms']=['iPhoneSimulator'];properties['DTPlatformName']='iphonesimulator'
            info.write_bytes(plistlib.dumps(properties))
            subprocess.run(['codesign','--force','--sign','-','--timestamp=none',str(framework)],check=True)
    print('Pinned simulator-only SDK metadata prepared; no authentication code modified')

if __name__=='__main__':prepare()
