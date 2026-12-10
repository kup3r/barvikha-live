"""Create the iOS asset catalog from the recovered, unchanged artwork."""
from pathlib import Path
import json
import shutil

root = Path(__file__).resolve().parents[1]
resources = root / 'ios' / 'Resources'
catalog = resources / 'LauncherAssets.xcassets'
catalog.mkdir(exist_ok=True)
metadata = {'info': {'author': 'xcode', 'version': 1}}
(catalog / 'Contents.json').write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
for source in sorted((resources / 'Original').iterdir()):
    if source.suffix.lower() not in {'.png', '.jpg'}:
        continue
    target = catalog / (source.stem + '.imageset')
    target.mkdir(exist_ok=True)
    shutil.copy2(source, target / source.name)
    contents = {**metadata, 'images': [{'idiom': 'universal', 'filename': source.name}]}
    (target / 'Contents.json').write_text(json.dumps(contents, indent=2) + '\n', encoding='utf-8')
print('iOS artwork catalog:', len(list(catalog.glob('*.imageset'))), 'images')
