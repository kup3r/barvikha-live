"""Run old/fixed converters in separate processes; keep the original cache intact."""
from pathlib import Path
import os,json,subprocess,shutil
temporary=Path(os.environ['RUNNER_TEMP']).resolve()
cache=temporary/'legacy-memory-cache'
out=Path('memory-results');out.mkdir(exist_ok=True)
records={}
for label in ['baseline','fixed']:
    stage=temporary/('barvikha-memory-'+label+'-output')
    assert stage.parent==temporary and stage.name.startswith('barvikha-memory-')
    report=(out/(label+'.json')).resolve()
    command=[str(temporary/('memory-'+label)),str(cache),str(stage),'research/legacy-model-conversion.json','research/barvikha-texture-conversion.json',str(report),label]
    try:
        with(out/(label+'.log')).open('wb')as log:
            run=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=600)
        records[label]={'exitCode':run.returncode}
    except subprocess.TimeoutExpired:
        records[label]={'timeoutSeconds':600}
    finally:
        if stage.exists():shutil.rmtree(stage)
    if report.exists():records[label].update(json.loads(report.read_text()))
    print(label,records[label].get('exitCode'),records[label].get('peakResidentBytes'),flush=True)
summary={'runs':records,'physicalCrashCauseConfirmed':False}
if records.get('baseline',{}).get('peakResidentBytes') and records.get('fixed',{}).get('peakResidentBytes'):
    old=records['baseline']['peakResidentBytes'];new=records['fixed']['peakResidentBytes']
    summary.update(peakReductionFraction=1-new/old,macMemoryAccumulationReproduced=old>256*1024*1024 and old>new*2)
(out/'summary.json').write_text(json.dumps(summary,indent=2))
assert records['fixed'].get('exitCode')==0,'Fixed preparation did not complete'
assert records['fixed'].get('modelSHA256Matches')==5 and records['fixed'].get('textureSHA256Matches')==7
assert records['fixed']['peakResidentBytes']<256*1024*1024,'Preparation exceeds the bounded memory budget'
print('PASS bounded preparation, all 12 output SHA256 unchanged')
