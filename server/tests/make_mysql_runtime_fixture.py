"""Create a new standalone synthetic ReLive schema-6 fixture for the runtime probe."""
from __future__ import annotations

import argparse
from contextlib import closing
import os
from pathlib import Path
import sqlite3
import sys


SCHEMA = Path(__file__).resolve().parents[1] / "mysql" / "schema6.sqlite.sql"


def build(path: Path):
    # Refuse to replace an existing fixture or create any file unless explicitly named.
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    os.close(fd)
    try:
        with closing(sqlite3.connect(path)) as db:
            db.executescript(SCHEMA.read_text(encoding="utf-8"))
            db.execute("PRAGMA foreign_keys=ON")
            db.execute("BEGIN")
            db.execute("PRAGMA user_version=6")
            for account, login, cash, bank in (
                (1, b"StageQA_0123abcd", 1100, 500),
                (2, b"StageQB_0123abcd", 2260, 0),
            ):
                db.execute(
                    "INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,cash,bank,last_login,created_at,updated_at) "
                    "VALUES(?,?,?,'fixture-only-not-a-real-hash','',0,?,?,1730001000,1730000000,1730001000)",
                    (account, login.lower().hex(), login.hex(), cash, bank),
                )
            db.execute("INSERT INTO families VALUES(1,'746573742066616d696c79','546573742046616d696c79',2,1730001000)")
            db.executemany("INSERT INTO family_members VALUES(?,1,1730001000)", [(1,), (2,)])
            if db.execute("PRAGMA foreign_key_check").fetchone():
                raise sqlite3.IntegrityError("Synthetic schema references are inconsistent.")
            db.commit()
    except BaseException:
        path.unlink(missing_ok=True)
        raise


def main(argv=None):
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--output", required=True, type=Path)
    args = cli.parse_args(argv)
    try:
        build(args.output)
    except FileExistsError:
        print("Refusing to replace an existing fixture.", file=sys.stderr)
        return 1
    except (OSError, sqlite3.Error):
        print("Could not create the synthetic fixture.", file=sys.stderr)
        return 1
    print("Created one standalone synthetic SQLite schema-6 fixture.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
