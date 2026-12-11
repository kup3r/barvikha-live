"""Use the pinned official universal XcodeGen release in GitHub Actions."""
import hashlib
import os
from pathlib import Path
import stat
import tempfile
import urllib.request
import zipfile

url = 'https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip'
expected = '85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b'
root = Path(tempfile.mkdtemp(prefix='barvikha-xcodegen-', dir=os.environ['RUNNER_TEMP']))
packed = root / 'release.zip'
with urllib.request.urlopen(url, timeout=90) as source:
    packed.write_bytes(source.read())
assert hashlib.sha256(packed.read_bytes()).hexdigest() == expected, 'XcodeGen release checksum mismatch'
with zipfile.ZipFile(packed) as archive:
    for item in archive.infolist():
        parts = Path(item.filename).parts
        assert not Path(item.filename).is_absolute() and '..' not in parts and '\\' not in item.filename
        assert stat.S_IFMT(item.external_attr >> 16) != stat.S_IFLNK
    archive.extractall(root)
binary = root / 'xcodegen/bin/xcodegen'
assert binary.is_file()
binary.chmod(0o755)
with Path(os.environ['GITHUB_PATH']).open('a', encoding='utf-8') as output:
    output.write(str(binary.parent) + '\n')
print('Verified XcodeGen 2.49.1 prepared')
