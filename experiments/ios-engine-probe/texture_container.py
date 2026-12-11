"""Lossless RSC1 wrapping of readable legacy MobileTexDB streams.

An experimental file-format adapter, not a renderer or a cache decryptor.
Input files are never modified. Unsupported descriptors fail closed. The old
thumbnail stream is preserved verbatim; runtime thumbnail support is unproven.
"""
from pathlib import Path
import hashlib
import json
import shutil
import struct
import subprocess
import uuid
import zlib


class UnsupportedTextureDatabase(ValueError):
    pass


DATABASES = {
    'game': ('gta3', 'dxt'), 'interiors': ('gta_int', 'dxt'),
    'multiplayer': ('samp', 'dxt'), 'menu': ('menu', 'dxt'),
    'mobile': ('mobile', 'dxt'), 'player': ('player', 'pvr'),
    'txd': ('txd', 'dxt'),
}


def readable_descriptor(text, database):
    if text.startswith(b'cat='):
        return text
    # Asset-file encoding from the user's old APK, libclient.so SHA-256
    # 2174f80fef3f44b89ae44e2f8d935a5ac47651b3bf92314b620c4ac38c6a4c6f.
    # Its file-read hook at 0x42a60 uses AES-CBC for complete 32-byte groups,
    # leaving the tail unchanged. These are fixed file-format constants, not
    # account/session credentials. No native checks or online APIs are changed.
    expected_input = '066c446083530eadf7bab1c91c47c2c58d16839eab03e9252e507d9a16869348'
    expected_output = '23563c484710364baf3c689d0e887283db32d52ede5bb391d243c453693bc6a1'
    if database != 'samp' or hashlib.sha256(text).hexdigest() != expected_input:
        raise UnsupportedTextureDatabase(f'{database}: descriptor is not readable MobileTexDB text')
    key = bytes.fromhex('a81a94fd239f15199afa05af82ab0292')
    iv = bytes.fromhex('102f0a04afdf105f389da0bfdc0f00aa')
    length = len(text) // 32 * 32
    try:
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    except ImportError:
        result = subprocess.run(['openssl', 'enc', '-d', '-aes-128-cbc', '-nopad',
                                 '-K', key.hex(), '-iv', iv.hex()], input=text[:length],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True)
        decoded = result.stdout + text[length:]
    else:
        context = Cipher(algorithms.AES(key), modes.CBC(iv)).decryptor()
        decoded = context.update(text[:length]) + context.finalize() + text[length:]
    if hashlib.sha256(decoded).hexdigest() != expected_output:
        raise UnsupportedTextureDatabase('samp: decoded descriptor checksum mismatch')
    return decoded


def describe(root, database, variant):
    folder = Path(root) / 'texdb' / database
    text = readable_descriptor((folder / (database + '.txt')).read_bytes(), database)
    if not text.startswith(b'cat=') or b'\0' in text:
        raise UnsupportedTextureDatabase(f'{database}: descriptor is not readable MobileTexDB text')
    try:
        text.decode('utf-8')
    except UnicodeDecodeError as error:
        raise UnsupportedTextureDatabase(f'{database}: descriptor encoding unsupported') from error
    entries = [line for line in text.splitlines() if line.startswith(b'"')]
    toc = (folder / f'{database}.{variant}.toc').read_bytes()
    data = folder / f'{database}.{variant}.dat'
    thumbs = folder / f'{database}.{variant}.tmb'
    if not 1 <= len(entries) <= 131072 or len(toc) != 4 * (len(entries) + 1):
        raise UnsupportedTextureDatabase(f'{database}: descriptor/TOC count mismatch')
    words = struct.unpack('<' + 'I' * (len(toc) // 4), toc)
    if words[0] != data.stat().st_size or not 16 <= words[0] < 2**31:
        raise UnsupportedTextureDatabase(f'{database}: TOC data size mismatch')
    formats = set()
    with data.open('rb') as stream:
        for line, offset in zip(entries, words[1:]):
            if offset == 0xffffffff:
                if b'affiliate=' not in line:
                    raise UnsupportedTextureDatabase(f'{database}: data hole without an affiliate')
                continue
            if offset > words[0] - 16:
                raise UnsupportedTextureDatabase(f'{database}: texture offset outside data')
            stream.seek(offset)
            hash16, codec, width, height, size = struct.unpack('<HHHHI', stream.read(12))
            if not width or not (height & 0x7fff) or size < 4 or offset + 12 + size > words[0]:
                raise UnsupportedTextureDatabase(f'{database}: malformed texture record')
            formats.add(codec)
    # Format 2 selects the pinned engine's DXT database reader. The player
    # database has only a .pvr filename, but contains actual DXT/RGBA records.
    # Do not label PVRTC payloads DXT based on the extension alone.
    supported = {0x83f0, 0x83f1, 0x83f2, 0x83f3, 0x1401, 0x8363, 0x8033, 0x8034}
    if not formats <= supported:
        raise UnsupportedTextureDatabase(f'{database}: unsupported payload codecs {sorted(formats - supported)}')
    return text, toc, data, thumbs, len(entries), sorted(formats)


def wrap(root, destination, database, variant):
    text, toc, data, thumbs, count, formats = describe(root, database, variant)
    sections = [len(text), len(toc), data.stat().st_size, thumbs.stat().st_size]
    total = 64 + sum(sections)
    if total >= 2**31:
        raise UnsupportedTextureDatabase(f'{database}: container exceeds the pinned ABI limit')
    text_offset = 64
    toc_offset = text_offset + sections[0]
    data_offset = toc_offset + sections[1]
    thumbs_offset = data_offset + sections[2]
    header = struct.pack('<4s15I', b'RSC1', 1, 64, total, count, 2,
                         text_offset, sections[0], zlib.crc32(text),
                         toc_offset, sections[1], zlib.crc32(toc),
                         data_offset, sections[2], thumbs_offset, sections[3])
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        raise FileExistsError(destination)
    temporary = destination.with_name(destination.name + '.' + uuid.uuid4().hex + '.partial')
    try:
        with temporary.open('xb') as output:
            output.write(header); output.write(text); output.write(toc)
            for source in [data, thumbs]:
                with source.open('rb') as stream:
                    shutil.copyfileobj(stream, output, 1024 * 1024)
        if temporary.stat().st_size != total:
            raise ValueError('Incomplete container write')
        with temporary.open('rb') as stream:
            digest = hashlib.file_digest(stream, 'sha256').hexdigest()
        temporary.rename(destination)
    finally:
        temporary.unlink(missing_ok=True)
    return {'database': database, 'variant': variant, 'textures': count,
            'bytes': total, 'sha256': digest, 'codecs': formats,
            'thumbnailFormat': 'legacy-preserved', 'runtimeConfirmed': False}


def adapt(root, destination):
    report = {'complete': False, 'gameWorldConfirmed': False, 'containers': [], 'unsupported': []}
    for target, (database, variant) in DATABASES.items():
        try:
            record = wrap(root, Path(destination) / (target + '.bin'), database, variant)
            record['file'] = target + '.bin'
            report['containers'].append(record)
        except UnsupportedTextureDatabase as error:
            report['unsupported'].append(str(error))
    report['complete'] = not report['unsupported']
    return report


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', required=True)
    parser.add_argument('--destination', required=True)
    args = parser.parse_args()
    result = adapt(args.root, args.destination)
    (Path(args.destination) / 'conversion-report.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
    print(json.dumps(result, indent=2))
