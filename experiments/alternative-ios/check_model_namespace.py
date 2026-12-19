"""Execute production namespace admission and both skin catalogue constructors.

Inputs are the exact bundled model expansion, not hand-written sample models.
This is a Foundation/CPU regression, not a replacement for Metal admission.
"""
from pathlib import Path
import argparse,hashlib,json,re,subprocess,zipfile

def run(engine,expansion,output):
    output=output.resolve();output.mkdir(parents=True,exist_ok=True);app=engine/'ios/App'
    spec=json.loads((expansion/'model-expansion.json').read_text())
    archive=expansion/spec['filename'];assert archive.stat().st_size==spec['bytes'] and hashlib.sha256(archive.read_bytes()).hexdigest()==spec['sha256']
    with zipfile.ZipFile(archive) as z:
        manifest=json.loads(z.read('zgta-resources.json'));assert manifest['contentID']==spec['contentID']
        rows={r['path']:r for r in manifest['resources']}
        for source,target in [('game/native/models/index.json','index.json'),('game/native/samp-skins.json','skins.json')]:
            row=rows[source];data=z.read('blobs/'+row['sha256']);assert len(data)==row['bytes'] and hashlib.sha256(data).hexdigest()==row['sha256'];(output/target).write_bytes(data)
    index=json.loads((output/'index.json').read_text());old_failures=[dict(id=int(k),model=v) for k,v in index['peds'].items() if not re.fullmatch('[a-z0-9_]{1,40}',v)]
    assert len(index['peds'])==300 and len(index['vehicles'])==7 and len(old_failures)==10
    assert 'tables=try BarvikhaModelNamespace.tables(index)' in (app/'NativePreparedRuntimeVerifier.swift').read_text()
    assert (app/'NativeSAMPSkinCatalog.swift').read_text().count('BarvikhaModelNamespace.valid(')==2
    main=r'''import Foundation
var checks=0
func check(_ value:Bool,_ label:String){precondition(value,label);checks+=1}
func reject(_ label:String,_ action:()throws->Void){do{try action();preconditionFailure(label)}catch{checks+=1}}
let root=URL(fileURLWithPath:CommandLine.arguments[1])
let index=try JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("index.json")))as![String:Any]
let tables=try BarvikhaModelNamespace.tables(index)
check(tables["peds"]!.count==300 && tables["vehicles"]!.count==7 && tables["weapons"]!.count==1,"entire real bundled namespace admitted")
let catalogue=try NativeSAMPSkinCatalog(data:Data(contentsOf:root.appendingPathComponent("skins.json")))
check(catalogue.mappings.count==300,"real shipped skin JSON is decoded")
let installed=Dictionary(uniqueKeysWithValues:tables["peds"]!.map{(Int($0.key)!,$0.value)})
let retail=try NativeSAMPSkinCatalog(installedModels:installed)
for (id,name) in installed {
 check(catalogue.nativeSkin(forLegacy:id)==id && catalogue.model(forLegacy:id)==name,"hosted catalogue identity agrees with real index")
 check(retail.nativeSkin(forLegacy:id)==id && retail.model(forLegacy:id)==name,"installed catalogue identity agrees with real index")
}
for name in ["arm-gen","arm-vdv","bomj-girl","kop-dps","kop-dps2","kop-gen","kop-omon","kop-sled","otamendi-bape","girl-police"] {
 check(BarvikhaModelNamespace.valid(name),"authored hyphenated basename remains intact")
}
for name in ["",String(repeating:"a",count:41),"../arm-gen","arm/gen","arm\\gen","arm.gen","arm gen","ARM-GEN","аrm-gen","%2e%2e", "arm\u{0}gen", "arm\ngen"] {
 check(!BarvikhaModelNamespace.valid(name),"unsafe resource component denied")
 var bad=index;var peds=tables["peds"]!;peds["50"]=name;bad["peds"]=peds
 reject("unsafe index accepted"){_ = try BarvikhaModelNamespace.tables(bad)}
 let data=try JSONSerialization.data(withJSONObject:["schema":1,"skins":[["legacyID":50,"nativeID":50,"model":name]]])
 reject("unsafe hosted catalogue accepted"){_ = try NativeSAMPSkinCatalog(data:data)}
 reject("unsafe installed catalogue accepted"){_ = try NativeSAMPSkinCatalog(installedModels:[50:name])}
}
for key in ["-1","65536","hello"] {
 var bad=index;var peds=tables["peds"]!;peds[key]="arm-gen";bad["peds"]=peds
 reject("invalid model ID accepted"){_ = try BarvikhaModelNamespace.tables(bad)}
}
var empty=index;empty["weapons"]=[String:String]();reject("empty namespace accepted"){_ = try BarvikhaModelNamespace.tables(empty)}
var missing=index;missing.removeValue(forKey:"vehicles");reject("missing namespace accepted"){_ = try BarvikhaModelNamespace.tables(missing)}
var tooMany=index;tooMany["peds"]=Dictionary(uniqueKeysWithValues:(0...1024).map{(String($0),"male01")});reject("unbounded namespace accepted"){_ = try BarvikhaModelNamespace.tables(tooMany)}
var wrong=index;wrong["peds"]=["50":true];reject("non-string namespace accepted"){_ = try BarvikhaModelNamespace.tables(wrong)}
let report:[String:Any] = ["status":"PASS","checks":checks,"pedestrians":installed.count,"vehicles":tables["vehicles"]!.count,"weapons":tables["weapons"]!.count,"scope":"Actual production namespace helper used by NativePreparedRuntimeVerifier plus both actual NativeSAMPSkinCatalog entry paths, with the exact bundled index/skin JSON; no Metal or physical iPhone test."]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("model-namespace-validation.json"))
print("Model namespace checks passed:",checks)
'''
    (output/'main.swift').write_text(main)
    exe=output/'namespace-check'
    subprocess.run(['xcrun','swiftc','-swift-version','5',str(app/'BarvikhaLauncher/NativeBarvikhaModelNamespace.swift'),str(app/'NativeSAMPSkinCatalog.swift'),str(output/'main.swift'),'-o',str(exe)],check=True)
    subprocess.run([str(exe),str(output)],check=True)
    report_path=output/'model-namespace-validation.json';result=json.loads(report_path.read_text());result.update(contentID=manifest['contentID'],indexSHA256=rows['game/native/models/index.json']['sha256'],skinCatalogSHA256=rows['game/native/samp-skins.json']['sha256'],previouslyRejectedModels=old_failures)
    report_path.write_text(json.dumps(result,indent=2)+'\n')

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for k in ['engine','expansion','output']:p.add_argument('--'+k,type=Path,required=True)
    run(**vars(p.parse_args()))
