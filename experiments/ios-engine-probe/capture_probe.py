"""Bounded native launch/capture, including diagnostics when a game hangs."""
from pathlib import Path
import argparse
import json
import shutil
import subprocess
import time

parser = argparse.ArgumentParser()
parser.add_argument('--device', required=True)
parser.add_argument('--container', required=True)
args = parser.parse_args()
container = Path(args.container)
out = Path('probe-output'); out.mkdir(exist_ok=True)
results = []


def command(name, arguments, timeout=30):
    record = {'step': name}
    log = out / (name + '.log')
    try:
        with log.open('wb') as output:
            process = subprocess.run(arguments, stdout=output, stderr=subprocess.STDOUT, timeout=timeout)
        record['exitCode'] = process.returncode
    except subprocess.TimeoutExpired:
        record['timeout'] = timeout
    if log.stat().st_size > 2 * 1024 * 1024:
        with log.open('rb') as stream:
            stream.seek(-2 * 1024 * 1024, 2)
            tail = stream.read()
        log.write_bytes(tail)
    results.append(record)
    (out / 'capture-status.json').write_text(json.dumps(results, indent=2))


def collect():
    for name in ['engine-probe.json', 'texture-conversion-report.json']:
        source = container / 'Documents' / name
        if source.is_file(): shutil.copy2(source, out / name)
    destination = out / 'native-files'; destination.mkdir(exist_ok=True)
    for source in container.rglob('*.log'):
        if source.is_file():
            # Preserve a useful tail even if a repeating native error is large.
            with source.open('rb') as stream:
                stream.seek(max(0, source.stat().st_size - 2 * 1024 * 1024))
                data = stream.read(2 * 1024 * 1024)
            (destination / '--'.join(source.relative_to(container).parts)).write_bytes(data)


command('launch', ['xcrun','simctl','launch','--stdout='+str((out/'stdout.log').resolve()),
                    '--stderr='+str((out/'stderr.log').resolve()),args.device,'com.barvikha.revival.engineprobe'])
started = time.monotonic()
for seconds in [10, 30, 60]:
    remaining = started + seconds - time.monotonic()
    if remaining > 0: time.sleep(remaining)
    collect()
    command('screenshot-'+str(seconds), ['xcrun','simctl','io',args.device,'screenshot',str(out/f'frame-{seconds}.png')], timeout=20)
collect()
command('native-console', ['xcrun','simctl','spawn',args.device,'log','show','--last','5m','--style','compact','--predicate','process == "EngineProbe"'])
command('simulator', ['xcrun','simctl','list','devices'])
diagnostics = Path.home() / 'Library/Logs/DiagnosticReports'
if diagnostics.is_dir():
    for file in diagnostics.glob('EngineProbe*'):
        if file.is_file() and file.stat().st_size < 5 * 1024 * 1024:
            shutil.copy2(file, out / file.name)
