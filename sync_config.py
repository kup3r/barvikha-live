"""Synchronize the reviewed launcher manifest into both application bundles."""
from pathlib import Path
import json

root = Path(__file__).resolve().parent
source = root / 'config/launcher.json'
config = json.loads(source.read_text(encoding='utf-8'))
servers = config['servers']
assert [s['id'] for s in servers] == list(range(1, 10)), 'Original UI requires the nine ordered server slots'
assert len(config['news']) >= 3, 'Original UI requires three news cards'
assert len({s['id'] for s in servers}) == len(servers), 'Duplicate server id'
assert all(1 <= s['port'] <= 65535 for s in servers), 'Invalid server port'
for key, platform in [('androidCache', 'android-legacy'), ('iosCache', 'ios')]:
    package = config.get(key)
    if package is not None:
        assert package['platform'] == platform, 'Wrong cache platform'
        assert package['url'].startswith('https://'), 'HTTPS is required'
        assert len(package['sha256']) == 64 and all(c in '0123456789abcdef' for c in package['sha256']), 'Invalid SHA-256'
        assert package['bytes'] > 0, 'Invalid cache size'
for path in ['android/app/src/main/assets/launcher.json', 'ios/Resources/launcher.json']:
    (root / path).write_text(json.dumps(config, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
print('Android and iOS manifests synchronized')
