"""Unpack a local copy of the pinned 18-part cache for future map development.

Usage: python scripts/unpack_verified_cache.py --archives PATH --output PATH
The archives directory must contain archive-index.json; no network is used.
The destination must not exist. The original archives are retained.
"""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
import stat
import uuid
import zipfile


def inside(root, relative):
    if not relative or relative.startswith('/') or '\\' in relative or ':' in relative:
        raise ValueError('Unsafe path')
    if any(p in ('.', '..') for p in relative.split('/')):
        raise ValueError('Unsafe path')
    result = (root / relative).resolve()
    if not result.is_relative_to(root) or result == root:
        raise ValueError('Path leaves the destination')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archives', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    config = json.loads((Path(__file__).resolve().parents[1] / 'config/launcher.json').read_text(encoding='utf-8'))['gameResources']
    source = args.archives.resolve()
    index = json.loads((source / 'archive-index.json').read_text(encoding='utf-8'))
    target = args.output.resolve()
    if target.exists():
        raise ValueError('Destination exists; choose a new folder')
    target.parent.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(target.parent).free < config['unpacked_bytes'] + 64 * 1024 * 1024:
        raise OSError('Not enough storage')
    staging = target.parent / (target.name + '.staging-' + str(uuid.uuid4()))
    assert staging.resolve().parent == target.parent and staging.name.startswith(target.name + '.staging-')
    staging.mkdir()
    try:
        assert len(index['archives']) == len(config['archives'])
        for number, (part, local) in enumerate(zip(config['archives'], index['archives']), 1):
            archive_path = inside(source, local['file'])
            assert archive_path.stat().st_size == part['bytes'], 'Wrong archive size'
            with archive_path.open('rb') as stream:
                assert hashlib.file_digest(stream, 'sha256').hexdigest() == part['sha256'], 'Wrong archive hash'
            folder = inside(staging, part['target']) if part['target'] else staging
            folder.mkdir(parents=True, exist_ok=True)
            expanded = 0
            count = 0
            with zipfile.ZipFile(archive_path) as archive:
                for entry in archive.infolist():
                    assert stat.S_IFMT(entry.external_attr >> 16) != stat.S_IFLNK, 'Symlink rejected'
                    destination = inside(folder, entry.filename)
                    if entry.is_dir():
                        destination.mkdir(parents=True, exist_ok=True)
                        continue
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    with archive.open(entry) as src, destination.open('wb') as dst:
                        shutil.copyfileobj(src, dst, 1024 * 1024)
                    expanded += destination.stat().st_size
                    count += 1
            assert expanded == part['unpacked_bytes'] and count == part['files'], 'Wrong archive contents'
            print(f'Installed verified archive {number}/{len(config["archives"])}', flush=True)
        files = [p for p in staging.rglob('*') if p.is_file()]
        assert len(files) == config['files'] and sum(p.stat().st_size for p in files) == config['unpacked_bytes'], 'Wrong final cache'
        assert staging.resolve().parent == target.parent and not target.exists()
        staging.rename(target)
        print(f'Complete cache: {len(files)} files, {config["unpacked_bytes"]} bytes', flush=True)
    finally:
        if staging.exists():
            assert staging.resolve().parent == target.parent and staging.name.startswith(target.name + '.staging-')
            shutil.rmtree(staging)


if __name__ == '__main__':
    main()
