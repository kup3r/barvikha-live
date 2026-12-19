"""Create a verified local review package without live config or databases."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import struct
import tempfile
import zipfile

from bcrypt_dependency import install, VERSION, COMMIT, ASSETS


SOURCE_FILES = (
    'README.txt', 'STAGE1.md', 'STAGE2.md', 'STAGE3.md', 'STAGE4.md', 'STAGE5.md',
    'NATIVE-UI-PROTOCOL.md', 'config.openmp.example.json', 'server.cfg.example',
    'gamemodes/barviha.pwn', 'include/bv_family.inc', 'include/bv_opg_admin.inc', 'include/bv_map_markers.inc',
    'GPS_MARKERS.md', 'tests/map_marker_checks.pwn', 'FAMILIES.md', 'OPG.md', 'tests/family_checks.pwn',
    'HOUSING.md', 'include/bv_housing.inc', 'tests/housing_checks.pwn',
    'GAMEPLAY-EXPANSION.md', 'MODEL-CATALOGUE.md', 'BUSINESSES.md', 'include/bv_business.inc', 'include/bv_business_finance.inc', 'include/bv_dealer_showrooms.inc', 'tests/business_finance_checks.pwn', 'tests/business_checks.pwn',
    'FAMILY_WARS.md', 'include/bv_family_war.inc', 'tests/family_war_checks.pwn',
    'FUEL.md', 'include/bv_fuel.inc', 'tests/fuel_checks.pwn',
    'include/bv_clothes.inc', 'tests/clothes_checks.pwn',
    'PHONE.md', 'include/bv_phone.inc', 'tests/phone_checks.pwn',
    'ADMIN_WORLD.md', 'include/bv_admin_world.inc',
    'ADMIN_EVENTS.md', 'include/bv_mp_events.inc', 'tests/mp_event_checks.pwn',
    'PLAYER_JOURNAL.md', 'include/bv_player_journal.inc', 'tests/player_journal_checks.pwn',
    'STARTER_QUESTS.md', 'include/bv_starter_quests.inc', 'tests/starter_quest_checks.pwn',
    'filterscripts/bv_console.pwn', 'prepare.py', 'bcrypt_dependency.py', 'make_package.py',
    'stage1_test.py', 'migration_test.py', 'smoke_test.py', 'tests/stage1_test.pwn',
    'tests/stage2_prefix.pwn', 'tests/stage2_checks.pwn', 'tests/stage3_jobs.pwn',
    'tests/stage4_checks.pwn', 'tests/stage5_checks.pwn', 'tests/stage5_bank.pwn',
    'tests/stage5_moderation.pwn', 'tests/stage1-schema.sql', 'tests/stage2_migration.pwn',
    'include/bv_chat.inc', 'include/bv_names.inc', 'chat_test.py', 'tests/chat_test.pwn', 'tests/name_test.pwn',
    'include/bv_classifieds.inc', 'tests/classifieds_checks.pwn',
    'COMMUNITY_POLLS.md', 'include/bv_community_poll.inc', 'tests/community_poll_checks.pwn',
    'include/bv_roleplay_scene.inc', 'tests/roleplay_scene_checks.pwn',
    'include/bv_landmarks.inc', 'tests/landmarks_checks.pwn',
    'TAXI.md', 'include/bv_taxi.inc', 'tests/taxi_checks.pwn',
    'PUBLIC_SHUTTLE.md', 'include/bv_shuttle.inc', 'tests/shuttle_checks.pwn',
    'include/bv_contacts.inc', 'tests/contacts_checks.pwn',
    'FAMILY_CONTRACTS.md', 'include/bv_family_contract.inc', 'tests/family_contract_checks.pwn',
    'include/bv_home_storage.inc', 'tests/home_storage_checks.pwn',
    'USED_CARS.md', 'include/bv_used_cars.inc', 'tests/used_car_checks.pwn',
    'EVENT_CALENDAR.md', 'include/bv_event_calendar.inc', 'tests/event_calendar_checks.pwn',
    'include/bv_missed_calls.inc', 'tests/missed_calls_checks.pwn',
    'BP-REWARDS.md', 'include/bv_battle_pass.inc', 'include/bv_bp_rewards.inc', 'include/bv_bp_quests.inc',
    'tests/bp_rewards_checks.pwn', 'tests/bp_quest_checks.pwn', 'tests/battle_pass_checks.pwn',
    'PACKAGING.md', 'tests/test_make_package.py',
)
DEPENDENCIES = (
    'plugins/samp_bcrypt.dll', 'plugins/samp_bcrypt.so',
    'barvikha-includes/samp_bcrypt.inc', 'bcrypt-LICENSE.txt',
)
REVIEW_REPORTS = (
    'stage5-server-validation.json', 'stage5-server-smoke.json',
    'stage5-migration-validation.json', 'stage5-gps-validation.json',
)
CI_PROOF = 'stage5-ci-server-validation.json'
OWNER_KEY = 'scriptfiles/owner-bootstrap.key'
CI_CHECKS = ('stage5Checks', 'migrationChecks', 'chatChecks', 'nameChecks')


def _source_directory() -> Path:
    return Path(__file__).resolve().parent


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _declared_schema_version(raw_source: bytes) -> int:
    """Bind package metadata to the production migration and future-schema guard."""
    writes = re.findall(rb'BV_SQL\("PRAGMA user_version=([1-9][0-9]{0,3})"\)', raw_source)
    guards = re.findall(rb'if\(version>([1-9][0-9]{0,3})\)\{print\("\[Barviha\] Unsupported database schema', raw_source)
    if len(writes) != 1 or writes != guards:
        raise ValueError('Cannot establish one consistent declared SQLite schema version.')
    return int(writes[0])


def _normalized(data: bytes) -> bytes:
    return data.replace(b'\r\n', b'\n').replace(b'\r', b'\n')


def _amx(data: bytes, label: str) -> None:
    if len(data) < 6 or struct.unpack_from('<H', data, 4)[0] != 0xF1E0:
        raise ValueError(f'{label}: expected a compiled AMX file')


def _verify_ci(path: Path, amx_sha: str, input_source: bytes) -> dict:
    if not path.is_file():
        raise ValueError('Missing CI evidence. Supply matching Windows/Linux evidence with --ci-evidence.')
    try:
        ci = json.loads(path.read_text(encoding='utf-8'))
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise ValueError('CI evidence must be a UTF-8 JSON object.') from None
    if not isinstance(ci, dict) or ci.get('status') != 'PASS' or ci.get('binaryIdenticalAcrossPlatforms') is not True:
        raise ValueError('CI evidence does not prove a passing, identical Windows/Linux AMX.')
    run, commit, results = ci.get('runURL'), ci.get('commit'), ci.get('results')
    if not isinstance(run, str) or not re.fullmatch(r'https://github\.com/[\w.-]+/[\w.-]+/actions/runs/\d+', run, re.ASCII):
        raise ValueError('CI evidence must name a GitHub Actions run URL.')
    if not isinstance(commit, str) or not re.fullmatch(r'[a-f0-9]{40}', commit):
        raise ValueError('CI evidence must name the full commit SHA.')
    if not isinstance(results, list) or len(results) != 2:
        raise ValueError('CI evidence must include one Windows and one Linux result.')

    local_sha = _sha(input_source)
    lf = _normalized(input_source)
    allowed_sources = {local_sha, _sha(lf), _sha(lf.replace(b'\n', b'\r\n'))}
    platforms, matched_exact, safe_rows = set(), False, []
    for result in results:
        if not isinstance(result, dict) or result.get('platform') not in ('Windows', 'Linux'):
            raise ValueError('CI evidence must include one Windows and one Linux result.')
        platforms.add(result['platform'])
        if result.get('amxSHA256') != amx_sha:
            raise ValueError('Compiled AMX does not match the CI evidence; use matching artifacts, not stale proof.')
        raw = result.get('rawSourceSHA256')
        if not isinstance(raw, str) or raw not in allowed_sources:
            raise ValueError('Pawn source does not match the CI evidence (allowing only LF/CRLF variants).')
        matched_exact |= raw == local_sha
        safe_row = {'platform': result['platform'], 'amxSHA256': amx_sha, 'rawSourceSHA256': raw}
        for key in CI_CHECKS:
            if key in result and type(result[key]) is int and result[key] >= 0:
                safe_row[key] = result[key]
        safe_rows.append(safe_row)
    if platforms != {'Windows', 'Linux'} or not matched_exact:
        raise ValueError('CI evidence requires two distinct platforms and an exact raw source SHA-256 match.')
    # Do not copy an arbitrary supplied JSON blob into a shareable package.
    return {'status': 'PASS', 'runURL': run, 'commit': commit,
            'binaryIdenticalAcrossPlatforms': True, 'results': safe_rows}


def _check_archive(archive: Path, private: bool) -> None:
    with zipfile.ZipFile(archive) as z:
        names = z.namelist()
        if z.testzip() is not None or len(names) != len(set(names)):
            raise ValueError('Package integrity verification failed.')
        if ('build.json' not in names or f'validation/{CI_PROOF}' not in names or
                (OWNER_KEY in names) != private):
            raise ValueError('Package is missing its manifest/evidence or has an unexpected private key.')
        for entry in names:
            name = Path(entry).name.lower()
            if (name in {'server.cfg', 'config.json'} or
                    name.endswith(('.sqlite', '.sqlite3', '.db', '-wal', '-shm', '-journal'))):
                raise ValueError('Review package must not contain live config or databases.')
            if name == 'owner-bootstrap.key' and (not private or entry != OWNER_KEY):
                raise ValueError('Unexpected bootstrap key in review package.')


def _exists(output: Path) -> None:
    # lexists detects a dangling symlink too.
    if os.path.lexists(output):
        raise FileExistsError(f'Refusing to replace existing artifact: {output}')


def package(amx: Path, output: Path, owner_key: Path | None = None,
            ci_evidence: Path | None = None) -> str:
    _exists(output)
    source = _source_directory()
    docs = source.parent if (source.parent / 'COVERAGE.md').exists() else source
    reports = docs / 'research' if (docs / 'research').exists() else docs / 'validation'
    if amx.name != 'barviha.amx':
        raise ValueError('Expected barviha.amx from the prepared runtime.')
    data = amx.read_bytes()
    _amx(data, 'barviha.amx')
    root = amx.resolve().parents[1]
    bridge = (root / 'filterscripts/bv_console.amx').read_bytes()
    _amx(bridge, 'bv_console.amx')
    raw_source = (source / 'gamemodes/barviha.pwn').read_bytes()
    compiled_source = (root / 'gamemodes/barviha.pwn').read_bytes()
    if _normalized(compiled_source).decode('cp1251') != _normalized(raw_source).decode('utf-8'):
        raise ValueError('Compiled runtime copy does not match the Pawn source in this checkout.')
    schema_version = _declared_schema_version(raw_source)
    amx_sha, src_sha = _sha(data), _sha(raw_source)
    ci = _verify_ci(ci_evidence or reports / CI_PROOF, amx_sha, raw_source)

    private_code = None
    if owner_key is not None:
        private_code = owner_key.read_bytes().strip()
        if not re.fullmatch(rb'[a-f0-9]{48}', private_code):
            raise ValueError('Invalid owner bootstrap key format.')
    manifest = {
        'gamemode': 'Barviha Stage 5 / 0.8', 'schemaVersion': schema_version,
        'nativeUIRequires': 'iOS 0.22.0(30) for map-close teleport; 0.21 supports expanded models/coloured chat, basic dialogs and Divo also support 0.18',
        'runtimeTested': 'Matching evidence reports open.mp v1.6.7.3218 Windows x86 and Linux x86 in GitHub Actions; loopback only',
        'linuxPlugin': 'ELF32 i386 verified; see CI evidence for runtime scope',
        'amxSHA256': amx_sha, 'sourceSHA256': src_sha, 'persistentAccounts': True,
        'sourceEncoding': 'UTF-8; prepare.py compiles Windows-1251 copy',
        'bcrypt': {'version': VERSION, 'commit': COMMIT, 'archiveSHA256': ASSETS},
        'databaseIncluded': False, 'deployed': False, 'verificationRun': ci['runURL'],
        'ownerBootstrapKeyIncluded': private_code is not None,
    }

    output.parent.mkdir(parents=True, exist_ok=True)
    fd, draft_path = tempfile.mkstemp(prefix='.barviha-package-', suffix='.tmp', dir=output.parent)
    draft = Path(draft_path)
    try:
        os.close(fd)
        with tempfile.TemporaryDirectory(prefix='barviha-package-dependencies-') as temp:
            dependencies = Path(temp)
            cache = root.parent / 'bcrypt-cache'
            for platform in ('windows', 'linux'):
                install(dependencies, cache, platform)
            linux = (dependencies / 'plugins/samp_bcrypt.so').read_bytes()
            if len(linux) < 20 or linux[:6] != b'\x7fELF\x01\x01' or struct.unpack_from('<H', linux, 18)[0] != 3:
                raise ValueError('Expected little-endian x86 Linux ELF32 plugin.')
            with zipfile.ZipFile(draft, 'w', compression=zipfile.ZIP_DEFLATED) as z:
                z.writestr('gamemodes/barviha.amx', data)
                z.writestr('filterscripts/bv_console.amx', bridge)
                for name in SOURCE_FILES:
                    if name == 'gamemodes/barviha.pwn':
                        z.writestr(name, raw_source)
                    else:
                        z.write(source / name, name)
                for name in DEPENDENCIES:
                    z.write(dependencies / name, name)
                for name in ('COVERAGE.md', 'DECISIONS.md'):
                    z.write(docs / name, name)
                for name in REVIEW_REPORTS:
                    z.write(reports / name, f'validation/{name}')
                z.writestr(f'validation/{CI_PROOF}', json.dumps(ci, indent=2))
                z.writestr('scriptfiles/bv_names/README.txt',
                           'Optional legacy name preferences: preserve existing files. Accounts now live in '
                           'scriptfiles/barviha_accounts.sqlite3, created by the server. No database is distributed.\n')
                if private_code is not None:
                    z.writestr(OWNER_KEY, private_code + b'\n')
                z.writestr('build.json', json.dumps(manifest, indent=2))
        _check_archive(draft, private_code is not None)
        with draft.open('r+b') as stream:
            os.fsync(stream.fileno())
            archive_hash = hashlib.sha256()
            for chunk in iter(lambda: stream.read(1024 * 1024), b''):
                archive_hash.update(chunk)
            digest = archive_hash.hexdigest()
        try:
            # Same-directory hard link publishes the complete verified inode and never
            # replaces an existing artifact, including one created after the first check.
            os.link(draft, output)
        except FileExistsError as exc:
            raise FileExistsError(f'Refusing to replace existing artifact: {output}') from exc
        except OSError as exc:
            raise OSError(f'Atomic publication requires hard-link support in {output.parent}: {exc}') from exc
    finally:
        draft.unlink(missing_ok=True)
    print(output, digest)
    return digest


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--amx', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--ci-evidence', type=Path, help='Matching two-platform CI report; defaults to the checked-in proof')
    parser.add_argument('--owner-key-file', type=Path, help='Private local delivery only; omit for public artifacts')
    args = parser.parse_args()
    try:
        package(args.amx, args.output, args.owner_key_file, args.ci_evidence)
    except (OSError, ValueError, zipfile.BadZipFile) as exc:
        parser.exit(1, f'Packaging failed: {exc}\n')
