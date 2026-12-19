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


PAWN = Path(__file__).resolve().parent / "mysql" / "runtime_probe.pwn"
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
    shutil.copy2(PAWN, root / "gamemodes" / "mysql_runtime_probe.pwn")
    (root / "config.json").write_text(json.dumps({
        "name": "Private ReLive MySQL probe", "announce": False, "enable_query": False,
        "max_players": 0, "artwork": {"enable": False},
        "network": {"bind": "127.0.0.1", "port": args.udp_port, "public_addr": ""},
        "rcon": {"enable": False},
        "logging": {"log_queries": False, "log_chat": False, "log_sqlite": False,
                    "log_sqlite_queries": False},
        "pawn": {"main_scripts": ["mysql_runtime_probe 1"], "side_scripts": [], "legacy_plugins": []},
    }), encoding="utf-8")
    (root / "mysql-runtime-probe.ini").write_text(
        "host=127.0.0.1\n"
        f"user={args.mysql_user}\npassword=${{{ENV_SECRET}}}\n"
        f"database={args.mysql_database}\nport={args.mysql_port}\n"
        f"ssl_mode=2\nssl_ca={root / 'probe-ca.pem'}\n"
        "tls_version=TLSv1.2,TLSv1.3\nauto_reconnect=0\npool_size=1\ndebug=0\n",
        encoding="utf-8",
    )


def report_from_log(log):
    match = RESULT.search(log)
    if match is None:
        return None
    checks = {label: status for status, label in CHECK.findall(log) if label in EXPECTED_CHECKS}
    total, failures = map(int, match.groups())
    is_pass = (total == len(EXPECTED_CHECKS) and failures == 0 and
               checks.keys() == EXPECTED_CHECKS and all(status == "PASS" for status in checks.values()))
    return {"status": "PASS" if is_pass else "FAIL", "checks": total, "failures": failures,
            "results": checks, "login_tested": False, "production_writes": False,
            "scope": "Synthetic imported schema-6 account/family read and temporary InnoDB transaction probe"}


def run(args):
    validated_args(args)
    with tempfile.TemporaryDirectory(prefix="relive_mysql_probe_") as private:
        root = Path(private).resolve()
        install_fixture(root, args)
        mode = root / "gamemodes" / "mysql_runtime_probe.pwn"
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
                    result = report_from_log(console.read_text(encoding="utf-8", errors="replace"))
                    if result is not None:
                        result.update(component_sha256=args.component_sha256.lower(),
                                      include_sha256=args.include_sha256.lower())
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
