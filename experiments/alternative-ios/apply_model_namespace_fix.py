"""Keep prepared-resource admission and both skin-catalogue entry paths aligned."""
from pathlib import Path
import shutil

def patch(app:Path):
    here=Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaModelNamespace.swift',app/'BarvikhaLauncher/NativeBarvikhaModelNamespace.swift')
    p=app/'NativePreparedRuntimeVerifier.swift';s=p.read_text(encoding='utf-8')
    start=s.index('        func name(_ value: String) -> Bool {');end=s.index('        func u32(',start)
    s=s[:start]+s[end:]
    start=s.index('            var tables = [String: [String: String]]()');end=s.index('            guard tables["peds"]?',start)
    s=s[:start]+'''            let tables:[String:[String:String]]
            do{tables=try BarvikhaModelNamespace.tables(index)}
            catch{throw Failure.invalid("models/index.json",error.localizedDescription)}
'''+s[end:];p.write_text(s,encoding='utf-8')
    p=app/'NativeSAMPSkinCatalog.swift';s=p.read_text(encoding='utf-8')
    first='(1...40).contains(model.utf8.count),model.utf8.allSatisfy({(97...122).contains($0)||(48...57).contains($0)||$0==95})'
    second='''(1...40).contains(name.utf8.count),
                  name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 })'''
    assert s.count(first)==1 and s.count(second)==1
    s=s.replace(first,'BarvikhaModelNamespace.valid(model)').replace(second,'BarvikhaModelNamespace.valid(name)')
    p.write_text(s,encoding='utf-8')
