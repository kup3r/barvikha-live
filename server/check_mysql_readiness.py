"""Read-only ReLive schema-6 readiness check. Does not switch the Pawn server."""
from __future__ import annotations

import argparse
from collections import defaultdict
from contextlib import closing
import re
import sys

from migrate_sqlite_to_mysql import MigrationError, canonical_schema, connect


TABLES_SQL = """
SELECT TABLE_NAME, TABLE_TYPE, ENGINE FROM information_schema.TABLES
WHERE CAST(TABLE_SCHEMA AS BINARY)=CAST(%s AS BINARY)
"""
COLUMNS_SQL = """
SELECT TABLE_NAME, COLUMN_NAME, IS_NULLABLE FROM information_schema.COLUMNS
WHERE CAST(TABLE_SCHEMA AS BINARY)=CAST(%s AS BINARY)
"""
KEYS_SQL = """
SELECT TABLE_NAME, INDEX_NAME, NON_UNIQUE, SEQ_IN_INDEX, COLUMN_NAME, SUB_PART, `EXPRESSION`
FROM information_schema.STATISTICS
WHERE CAST(TABLE_SCHEMA AS BINARY)=CAST(%s AS BINARY)
"""
SERVER_SQL = "SELECT DATABASE(), VERSION(), @@version_comment, @@SESSION.foreign_key_checks, @@GLOBAL.foreign_key_checks"


class PreflightError(Exception):
    pass


def query(cursor, stage, statement, parameters=()):
    try:
        cursor.execute(statement, parameters)
        return tuple(cursor.fetchall())
    except Exception:
        raise PreflightError(f"{stage}: metadata query unavailable.") from None


def expected_unique_keys(table):
    # The source shape includes both inline UNIQUE and compound PK/UNIQUE constraints.
    keys = {table.pk}
    keys.update(columns for columns, unique, partial in table.indexes if unique and not partial)
    return keys


def unique_keys(rows):
    grouped = defaultdict(list)
    for table, index, nonunique, position, column, prefix, expression in rows:
        grouped[table, index].append((position, nonunique, column, prefix, expression))
    keys = defaultdict(set)
    for (table, _), parts in grouped.items():
        parts.sort(key=lambda part: part[0])
        if not all(
            position == offset and nonunique == 0 and column is not None
            and prefix is None and expression is None
            for offset, (position, nonunique, column, prefix, expression) in enumerate(parts, 1)
        ):
            continue
        keys[table].add(tuple(part[2] for part in parts))
    return keys


def verify(connection, database, expected):
    with connection.cursor() as cursor:
        rows = query(cursor, "server identity", SERVER_SQL)
        if len(rows) != 1 or rows[0][0] != database:
            raise PreflightError("server identity: the selected database is not the requested database.")
        _, version, comment, session_fk, global_fk = rows[0]
        release = re.fullmatch(r"(8\.4\.\d+)(?:[-+][A-Za-z0-9._+~-]+)?", str(version))
        fingerprint = f"{version} {comment}".casefold()
        if not release or any(fork in fingerprint for fork in ("mariadb", "percona", "aurora", "tidb")):
            raise PreflightError("server identity: expected Oracle MySQL 8.4.")
        if session_fk != 1 or global_fk != 1:
            raise PreflightError("server settings: session and global foreign_key_checks must be ON.")

        params = (database,)
        rows = query(cursor, "table layout", TABLES_SQL, params)
        tables = {name: (kind, engine) for name, kind, engine in rows}
        if len(rows) != len(expected) or set(tables) != set(expected):
            raise PreflightError(f"table layout: expected exactly {len(expected)} ReLive schema-6 tables.")
        for table in expected:
            if tables[table] != ("BASE TABLE", "InnoDB"):
                raise PreflightError(f"table layout: {table} is not an InnoDB base table.")

        columns = defaultdict(dict)
        for table, name, nullable in query(cursor, "columns", COLUMNS_SQL, params):
            columns[table][name] = nullable
        for table, shape in expected.items():
            if set(columns[table]) != set(shape.names):
                raise PreflightError(f"columns: wrong set of columns in {table}.")
            for column in shape.columns:
                name=column[1]
                if (column[3] or column[5]) and columns[table][name] != "NO":
                    raise PreflightError(f"columns: required column {table}.{name} permits NULL.")

        actual = unique_keys(query(cursor, "unique keys", KEYS_SQL, params))
        key_count = 0
        for table, shape in expected.items():
            for key in sorted(expected_unique_keys(shape)):
                if key not in actual[table]:
                    raise PreflightError(
                        f"unique keys: {table} requires a full unique index on ({', '.join(key)})."
                    )
                key_count += 1
    return release.group(1), len(expected), key_count


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mysql-host", default="127.0.0.1")
    parser.add_argument("--mysql-port", type=int, default=3306)
    parser.add_argument("--mysql-socket")
    parser.add_argument("--mysql-database", required=True)
    parser.add_argument("--mysql-user", required=True)
    parser.add_argument("--mysql-tls-ca")
    parser.add_argument("--password-env", metavar="ENV_VAR")
    args = parser.parse_args(argv)
    try:
        expected, _ = canonical_schema()
        if len(expected) != 32:
            raise PreflightError("bundled schema: expected 32 ReLive schema-6 tables.")
    except Exception:
        print("Readiness failed: bundled schema unavailable or invalid.", file=sys.stderr)
        return 1
    try:
        connection, _ = connect(args)
    except MigrationError as error:
        # connect() emits only its own transport/argument guard messages, not connector payloads.
        print(f"Readiness failed: connection: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("Readiness interrupted.", file=sys.stderr)
        return 1
    except Exception:
        print("Readiness failed: connection or authentication unavailable.", file=sys.stderr)
        return 1
    try:
        with closing(connection):
            version, tables, keys = verify(connection, args.mysql_database, expected)
    except PreflightError as error:
        print(f"Readiness failed: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("Readiness interrupted.", file=sys.stderr)
        return 1
    except Exception:
        print("Readiness failed: metadata response unavailable or invalid.", file=sys.stderr)
        return 1
    print(f"PASS: MySQL {version}; {tables} InnoDB tables; {keys} full unique keys; foreign_key_checks ON.")
    print("Metadata only. No player data read; no changes made; Pawn still requires a MySQL runtime port.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
