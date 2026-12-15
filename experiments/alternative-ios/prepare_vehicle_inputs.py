"""Select the actual Barvikha vehicle rows for our Foundation's standard slots."""
from pathlib import Path
import argparse,json,re,shutil

def prepare(cache,out):
    out.mkdir(parents=True,exist_ok=True)
    lines=(cache/'SAMP/vehicles.ide').read_text().splitlines();rows=[];table=[]
    for target,source,name in [(411,15145,'bugattidivo'),(420,420,'taxi')]:
        candidates=[re.split(r'[\s,]+',line.strip()) for line in lines if re.match(r'^\s*'+str(source)+r'\s*,',line)]
        if len(candidates)!=1:raise ValueError('Source vehicle row is not unique')
        row=candidates[0]
        if row[1].lower()!=name:raise ValueError('Source identity differs')
        row[0]=str(target);table.append(', '.join(row))
        rows.append({'id':target,'sourceID':source,'model':name,'handling':row[4].lower()})
    (out/'vehicles.ide').write_text('cars\n'+'\n'.join(table)+'\nend\n')
    shutil.copy2(cache/'SAMP/handling.cfg',out/'handling.cfg')
    shutil.copy2(cache/'data/carcols.dat',out/'carcols.dat')
    (out/'vehicles.json').write_text(json.dumps(rows,indent=2))
    return rows

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--cache',type=Path,required=True);p.add_argument('--out',type=Path,required=True)
    a=p.parse_args();print(prepare(a.cache,a.out))
