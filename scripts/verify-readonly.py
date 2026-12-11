#!/usr/bin/env python3
"""Fail if any .sql file contains a mutating statement outside comments/strings.

Usage: python3 scripts/verify-readonly.py [repo_root]
"""
import pathlib
import re
import sys

FORBIDDEN = [
    r"INSERT", r"UPDATE", r"DELETE", r"DROP", r"ALTER", r"TRUNCATE",
    r"CREATE", r"MERGE", r"GRANT", r"REVOKE", r"EXEC(?:UTE)?\s+(?:\w+\.)*sp_",
    r"EXEC(?:UTE)?\s+xp_", r"SELECT\s+[^;]*\bINTO\b", r"DBCC", r"KILL",
]
PATTERN = re.compile(r"\b(?:" + "|".join(FORBIDDEN) + r")\b", re.IGNORECASE)


def strip_sql(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)       # block comments
    text = re.sub(r"--[^\n]*", " ", text)                    # line comments
    text = re.sub(r"'(?:[^']|'')*'", "''", text)             # string literals
    return text


def main() -> int:
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    files = sorted((root / "sql").glob("*.sql"))
    if not files:
        print("No .sql files found")
        return 1
    failed = False
    for f in files:
        code = strip_sql(f.read_text(encoding="utf-8"))
        hits = sorted({m.group(0).upper() for m in PATTERN.finditer(code)})
        if hits:
            failed = True
            print(f"FAIL {f}: {', '.join(hits)}")
        else:
            print(f"ok   {f}")
    print("\nAll SQL scripts are read-only." if not failed else "\nMutating keyword found!")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
