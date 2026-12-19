"""Compile and run a disposable Pawn smoke mode against a synthetic schema-6 MySQL import."""
from __future__ import annotations

import argparse
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import struct
import subprocess
import sys
import tempfile
import time


SERVER = Path(__file__).resolve().parent
PAWN = SERVER / "mysql" / "runtime_probe.pwn"
AUTH_PAWN = SERVER / "mysql" / "auth_probe.pwn"
BCRYPT_COMPONENT_SHA256 = "b25a8c4f19a983d37f9c3dde1c645d67cb5dfdedcce02e498c78020a0deb55a2"
BCRYPT_INCLUDE_SHA256 = "7fdf26c09049378a4c7a6002c8cb8bc33e0ffde49dc7b138b272dd399819aeba"
AUTH_CHECKS = frozenset("""
verified_tls_connection private_fixture_password_loaded login_key_matches_production_contract
wrong_password_denied missing_login_denied stale_sql_after_disconnect stale_sql_after_supersession
newer_attempt_owns_slot stale_bcrypt_after_slot_reuse wrong_account_callback_rejected
correct_cyrillic_password_verified duplicate_bcrypt_completion_ignored duplicate_sql_completion_ignored
""".split())
ENV_SECRET = "RELIVE_PROBE_MYSQL_PASSWORD"
EXPECTED_CHECKS = frozenset("""
verified_tls_connection tls_negotiated prepared_account_query bound_fixture_login_key
scheduled_account_query prepared_account_readback imported_family_membership
primary_connection_identity temporary_balance temporary_journal temporary_fixture
same_session_transaction read_own_uncommitted_update rollback_restores_balance
commit_applies_debit replayed_order_not_debited_twice conflicting_replay_rejected
same_session_after_commit_and_replay
""".split())
CHECK = re.compile(r"RELIVE_MYSQL_CHECK (PASS|FAIL) ([a-z_]+)")
RESULT = re.compile(r"RELIVE_MYSQL_RESULT checks=(\d+) failures=(\d+)")


class ProbeError(Exception):
    pass


def verify_artifact(path, digest, elf=False):
    if not re.fullmatch("[0-9a-fA-F]{64}", digest):
        raise ProbeError("Invalid artifact digest.")
    if not path.is_file() or path.stat().st_size == 0 or path.stat().st_size > 64 * 1024 * 1024:
        raise ProbeError("Probe requires an explicit, nonempty, bounded component/include artifact.")
    artifact = path.read_bytes()
    if hashlib.sha256(artifact).hexdigest() != digest.lower():
        raise ProbeError("Explicit component/include digest does not match.")
    if elf and (len(artifact) < 20 or artifact[:6] != b"\x7fELF\x01\x01" or
                struct.unpack_from("<HH", artifact, 16) != (3, 3)):
        raise ProbeError("The component must be a Linux x86 ELF32 shared object.")
    return artifact


def fixture(path, account_id):
    path = path.resolve(strict=True)
    if not path.is_file() or any(Path(str(path) + suffix).exists() for suffix in ("-wal", "-shm", "-journal")):
        raise ProbeError("Use a standalone synthetic SQLite fixture, not a live database.")
    if not 1 <= account_id <= 2_000_000_000:
        raise ProbeError("Fixture account ID is out of the supported Pawn range.")
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
        db.execute("PRAGMA query_only=ON")
        if db.execute("PRAGMA user_version").fetchone() != (6,):
            raise ProbeError("Expected schema 6 in the synthetic fixture.")
        row = db.execute(
            "SELECT a.login_key,a.cash,a.bank,a.last_login,COALESCE(m.family_id,0) "
            "FROM accounts a LEFT JOIN family_members m ON a.id=m.account_id WHERE a.id=?",
            (account_id,),
        ).fetchone()
    if row is None:
        raise ProbeError("Fixture account not found.")
    login, cash, bank, last_login, family = row
    if type(login) is not str or not re.fullmatch("[0-9a-f]{4,48}", login) or len(login) % 2:
        raise ProbeError("Synthetic fixture has an invalid stored login key.")
    if not re.fullmatch(rb"stageq[ab]_[a-f0-9]{8}", bytes.fromhex(login)):
        raise ProbeError("Only the synthetic Stage QA accounts are accepted.")
    for value in (cash, bank, last_login, family):
        if type(value) is not int or not 0 <= value <= 2_147_483_647:
            raise ProbeError("A synthetic field falls outside the supported Pawn range.")
    # The probe must cover imported relationships, not just a missing-family fallback.
    if family == 0:
        raise ProbeError("Choose a synthetic test account with persisted family membership.")
    return (
        f'#define PROBE_LOGIN_KEY "{login}"\n'
        f"#define PROBE_ACCOUNT ({account_id})\n"
        f"#define PROBE_CASH ({cash})\n"
        f"#define PROBE_BANK ({bank})\n"
        f"#define PROBE_LAST_LOGIN ({last_login})\n"
        f"#define PROBE_FAMILY ({family})\n"
    )


def auth_contract(source):
    """Compile only the pure, existing SQLite-side format helpers, not its login path."""
    pieces = []
    for macro in ("BV_PASSWORD_MIN", "BV_PASSWORD_MAX"):
        matches = re.findall(rf"(?m)^#define {macro} \(\d+\)$", source)
        if len(matches) != 1:
            raise ProbeError("The production password bounds are unavailable.")
        pieces.append(matches[0])
    for method in ("BV_Hex", "BVAuth_ValidHash", "BVAuth_Password"):
        matches = re.findall(rf"(?ms)^stock bool:{method}\([^\n]*\) \{{\n.*?^\}}$", source)
        if len(matches) != 1:
            raise ProbeError("The pure production auth contract could not be extracted.")
        pieces.append(matches[0])
    return "\n\n".join(pieces) + "\n"


def auth_fixture(path, account_id, password):
    path = path.resolve(strict=True)
    try:
        encoded = password.encode("cp1251")
    except UnicodeEncodeError:
        raise ProbeError("Use the Cyrillic fixture's Windows-1251 password from the Stage QA test.") from None
    if (not 8 <= len(encoded) <= 32 or not any(b >= 192 or b in (168, 184) for b in encoded)
            or any(b < 32 or b in (127, 152) for b in encoded)):
        raise ProbeError("The opt-in verifier requires the known Cyrillic Stage QA fixture password.")
    # Called only after fixture() validated a standalone schema-6 synthetic account.
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
        row = db.execute("SELECT login_hex,password_scheme,password_hash FROM accounts WHERE id=?", (account_id,)).fetchone()
        missing = b"stageqz_absent".hex()
        already_present = db.execute("SELECT 1 FROM accounts WHERE login_key=?", (missing,)).fetchone()
    if row is None or already_present:
        raise ProbeError("Auth fixture is missing or its reserved missing-account case has been used.")
    login_hex, scheme, stored = row
    if (scheme != "bcrypt-cp1251hex-v1" or type(stored) is not str or
            not re.fullmatch(r"\$2b\$12\$[A-Za-z0-9./]{53}", stored)):
        raise ProbeError("Use a snapshot from the full Stage QA bcrypt fixture, not the lookup-only fixture generator.")
    if type(login_hex) is not str or not re.fullmatch(r"(?:[0-9a-f]{2}){1,24}", login_hex):
        raise ProbeError("The fixture display login has an invalid encoding.")
    original = bytes.fromhex(login_hex)
    if not re.fullmatch(rb"StageQ[AB]_[a-f0-9]{8}", original, re.I):
        raise ProbeError("Only synthetic Stage QA logins are accepted.")
    macros = f'#define PROBE_RAW_LOGIN "{original.decode("ascii")}"\n#define PROBE_ABSENT_KEY "{missing}"\n'
    # Match logs silently in both plausible encodings, plus the exact stored hash.
    forbidden = (encoded, password.encode("utf-8"), encoded.hex().encode("ascii"), stored.encode("ascii"),
                 b"wrong_only_for_synthetic_auth_9", b"wrong_only_for_synthetic_auth_9".hex().encode("ascii"))
    return macros, encoded, forbidden


def validated_args(args):
    if not re.fullmatch("relive_probe_[a-z0-9_]{1,51}", args.mysql_database):
        raise ProbeError("Only isolated schemas named relive_probe_* are accepted.")
    if not re.fullmatch("relive_probe_[a-z0-9_]{1,19}", args.mysql_user):
        raise ProbeError("Use a dedicated account named relive_probe_*, not an admin/root account.")
    if not (1024 <= args.mysql_port <= 65535 and 1024 <= args.udp_port <= 65535):
        raise ProbeError("Both ports must be in 1024..65535.")
    if args.password_env not in os.environ or not os.environ[args.password_env]:
        raise ProbeError("Set the password in the requested environment variable.")
    if bool(args.qemu) != bool(args.qemu_root):
        raise ProbeError("Supply both --qemu and --qemu-root, or neither.")
    if args.auth_probe and not os.environ.get(args.auth_password_env):
        raise ProbeError("Set the protected environment variable for the synthetic auth fixture password.")
    if args.auth_probe and args.password_env == args.auth_password_env:
        raise ProbeError("Use separate environment variables for database and synthetic game passwords.")
    if args.report and args.report.exists():
        raise ProbeError("Refusing to overwrite the existing report.")


def command(args, binary, *argv, libraries=()):
    lib_dirs = [*libraries, *args.library_dir]
    if args.qemu:
        lib_dirs.insert(0, args.qemu_root.resolve(strict=True) / "usr" / "lib32")
    library_path = os.pathsep.join(str(p.resolve(strict=True)) for p in lib_dirs)
    base = [str(binary), *map(str, argv)]
    if args.qemu:
        emulator = args.qemu.resolve(strict=True)
        base = [str(emulator), "-L", str(args.qemu_root.resolve(strict=True)),
                "-E", "LD_LIBRARY_PATH=" + library_path, *base]
    return base, library_path


def install_fixture(root, args):
    runtime = args.runtime.resolve(strict=True)
    if not (runtime / "omp-server").is_file() or not (runtime / "qawno" / "include" / "open.mp.inc").is_file():
        raise ProbeError("Expected the pinned Linux open.mp Server directory.")
    artifacts = verify_artifact(args.component, args.component_sha256, elf=True)
    header = verify_artifact(args.include, args.include_sha256)
    expected = fixture(args.fixture_sqlite, args.account_id)
    mode_name = "mysql_auth_probe" if args.auth_probe else "mysql_runtime_probe"
    fixture_password = b""
    forbidden = ()
    if args.auth_probe:
        extra, fixture_password, forbidden = auth_fixture(
            args.fixture_sqlite, args.account_id, os.environ[args.auth_password_env])
        expected += extra

    with open(root / "probe-ca.pem", "xb") as ca:
        ca.write(args.mysql_ca.read_bytes())
    shutil.copy2(runtime / "omp-server", root / "omp-server")
    shutil.copytree(runtime / "components", root / "components",
                    ignore=shutil.ignore_patterns("*mysql*"))
    shutil.copytree(runtime / "qawno", root / "qawno")
    shutil.copytree(runtime / "models", root / "models")
    (root / "components" / "omp-mysql.so").write_bytes(artifacts)
    (root / "qawno" / "include" / "omp-mysql.inc").write_bytes(header)
    (root / "gamemodes").mkdir()
    (root / "scriptfiles").mkdir()
    (root / "gamemodes" / "runtime_probe_fixture.inc").write_text(expected, encoding="ascii")
    mode = root / "gamemodes" / (mode_name + ".pwn")
    shutil.copy2(AUTH_PAWN if args.auth_probe else PAWN, mode)
    if args.auth_probe:
        (root / "plugins").mkdir()
        (root / "plugins" / "samp_bcrypt.so").write_bytes(
            verify_artifact(runtime / "plugins" / "samp_bcrypt.so", BCRYPT_COMPONENT_SHA256, elf=True))
        (root / "qawno" / "include" / "samp_bcrypt.inc").write_bytes(
            verify_artifact(runtime / "barvikha-includes" / "samp_bcrypt.inc", BCRYPT_INCLUDE_SHA256))
        contract = auth_contract((SERVER / "gamemodes" / "barviha.pwn").read_text(encoding="utf-8"))
        (root / "gamemodes" / "auth_probe_contract.inc").write_text(contract, encoding="cp1251")
        password_file = root / "scriptfiles" / "synthetic-auth-password.bin"
        fd = os.open(password_file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as out:
            out.write(fixture_password)

    (root / "config.json").write_text(json.dumps({
        "name": "Private ReLive MySQL probe", "announce": False, "enable_query": False,
        "max_players": 0, "artwork": {"enable": False},
        "network": {"bind": "127.0.0.1", "port": args.udp_port, "public_addr": ""},
        "rcon": {"enable": False},
        "logging": {"log_queries": False, "log_chat": False, "log_sqlite": False,
                    "log_sqlite_queries": False},
        "pawn": {"main_scripts": [mode_name + " 1"], "side_scripts": [],
                 "legacy_plugins": ["samp_bcrypt"] if args.auth_probe else []},
    }), encoding="utf-8")
    (root / "mysql-runtime-probe.ini").write_text(
        "host=127.0.0.1\n"
        f"user={args.mysql_user}\npassword=${{{ENV_SECRET}}}\n"
        f"database={args.mysql_database}\nport={args.mysql_port}\n"
        f"ssl_mode=2\nssl_ca={root / 'probe-ca.pem'}\n"
        "tls_version=TLSv1.2,TLSv1.3\nauto_reconnect=0\npool_size=1\ndebug=0\n",
        encoding="utf-8",
    )

    return mode, forbidden


def report_from_log(log, auth_probe=False):
    match = RESULT.search(log)
    if match is None:
        return None
    expected = AUTH_CHECKS if auth_probe else EXPECTED_CHECKS
    checks = {label: status for status, label in CHECK.findall(log) if label in expected}
    total, failures = map(int, match.groups())
    is_pass = (total == len(expected) and failures == 0 and
               checks.keys() == expected and all(status == "PASS" for status in checks.values()))
    report = {"status": "PASS" if is_pass else "FAIL", "checks": total, "failures": failures,
              "results": checks, "login_tested": False, "production_writes": False,
              "scope": "Synthetic imported schema-6 account/family read and temporary InnoDB transaction probe"}
    if auth_probe:
        report.update(scope="Synthetic imported schema-6 prepared lookup and bcrypt auth callback verification only",
                      synthetic_password_verified=is_pass)
    return report


def run(args):
    validated_args(args)
    with tempfile.TemporaryDirectory(prefix="relive_mysql_probe_") as private:
        root = Path(private).resolve()
        mode, forbidden = install_fixture(root, args)
        compiler = root / "qawno" / "pawncc"
        cmd, libs = command(args, compiler, mode, "-i" + str(compiler.parent / "include"),
                            "-o" + str(mode.with_suffix(".amx")), "-d0", libraries=(compiler.parent,))
        env = {"HOME": str(root), "PATH": os.defpath, "LC_ALL": "C", "LD_LIBRARY_PATH": libs}
        result = subprocess.run(cmd, cwd=compiler.parent, env=env, capture_output=True, timeout=45)
        if result.returncode != 0 or not mode.with_suffix(".amx").is_file():
            # Only fixed compiler classification tokens; don't print private fixture buffers.
            diagnostics = re.findall(r"(?:error|fatal error) \d+", (result.stdout + result.stderr).decode(errors="replace"))
            raise ProbeError("Pawn compile failed" + (": " + ", ".join(diagnostics[:4]) if diagnostics else "."))
        app = root / "omp-server"
        cmd, libs = command(args, app, libraries=(root,))
        env["LD_LIBRARY_PATH"] = libs
        env[ENV_SECRET] = os.environ[args.password_env]
        console = root / "private-console.log"
        with console.open("wb") as output:
            process = subprocess.Popen(cmd, cwd=root, env=env, stdin=subprocess.DEVNULL,
                                       stdout=output, stderr=subprocess.STDOUT)
            try:
                limit = time.monotonic() + args.timeout
                while time.monotonic() < limit:
                    log = console.read_bytes()
                    if any(secret in log for secret in forbidden):
                        raise ProbeError("Synthetic authentication material appeared in private probe output; output suppressed.")
                    result = report_from_log(log.decode("utf-8", errors="replace"), args.auth_probe)
                    if result is not None:
                        result.update(component_sha256=args.component_sha256.lower(),
                                      include_sha256=args.include_sha256.lower())
                        if args.auth_probe:
                            runtime_log = root / "log.txt"
                            if runtime_log.exists() and any(secret in runtime_log.read_bytes() for secret in forbidden):
                                raise ProbeError("Synthetic authentication material appeared in the private runtime log; output suppressed.")
                            result.update(password_log_scan="PASS", auth_scheme="bcrypt-cp1251hex-v1",
                                          bcrypt_component_sha256=BCRYPT_COMPONENT_SHA256)
                        return result
                    if process.poll() is not None:
                        raise ProbeError("open.mp stopped before the probe result. Check the driver and runtime prerequisites.")
                    time.sleep(0.1)
                raise ProbeError("The probe timed out waiting for a connection or prepared-query callback.")
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait(timeout=5)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ("fixture-sqlite", "runtime", "component", "include", "mysql-ca"):
        parser.add_argument("--" + flag, required=True, type=Path)
    for flag in ("component-sha256", "include-sha256", "mysql-database", "mysql-user"):
        parser.add_argument("--" + flag, required=True)
    parser.add_argument("--mysql-port", required=True, type=int)
    parser.add_argument("--account-id", default=1, type=int)
    parser.add_argument("--udp-port", default=25271, type=int)
    parser.add_argument("--password-env", default=ENV_SECRET)
    parser.add_argument("--auth-probe", action="store_true", help="Verify a disposable Stage QA password via prepared lookup and existing bcrypt.")
    parser.add_argument("--auth-password-env", default="RELIVE_PROBE_AUTH_PASSWORD", metavar="ENV_VAR")
    parser.add_argument("--qemu", type=Path)
    parser.add_argument("--qemu-root", type=Path)
    parser.add_argument("--library-dir", type=Path, action="append", default=[])
    parser.add_argument("--report", type=Path)
    parser.add_argument("--timeout", default=35, type=int, choices=range(10, 91), metavar="10..90")
    args = parser.parse_args(argv)
    try:
        report = run(args)
        text = json.dumps(report, ensure_ascii=True, indent=2) + "\n"
        if args.report:
            with args.report.open("x", encoding="utf-8") as out:
                out.write(text)
        print(text, end="")
        return 0 if report["status"] == "PASS" else 1
    except ProbeError as exc:
        print(f"Probe stopped: {exc}", file=sys.stderr)
    except (OSError, sqlite3.Error, subprocess.SubprocessError, KeyboardInterrupt) as exc:
        print(f"Probe did not complete ({type(exc).__name__}).", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
