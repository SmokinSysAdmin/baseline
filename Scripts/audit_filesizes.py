#!/usr/bin/env python3
"""Report oversized Swift files.

House rule: many small files beats a few large ones.  Over 400 lines is a
warning, over 800 lines is a failure.

Usage:  python3 Scripts/audit_filesizes.py [project root]
Exit code 0 when no file exceeds the hard limit, 1 otherwise.
"""

from __future__ import annotations

import sys
from pathlib import Path

WARN_LINES = 400
FAIL_LINES = 800
SEARCH_DIRS = ("Baseline", "BaselineTests")


def line_count(path: Path) -> int:
    with path.open("rb") as handle:
        return sum(1 for _ in handle)


def collect(root: Path) -> list[tuple[Path, int]]:
    files: list[tuple[Path, int]] = []
    for name in SEARCH_DIRS:
        directory = root / name
        if not directory.is_dir():
            continue
        for path in sorted(directory.rglob("*.swift")):
            if path.is_file():
                files.append((path, line_count(path)))
    return files


def main(argv: list[str]) -> int:
    root = Path(argv[1]).resolve() if len(argv) > 1 else Path(__file__).resolve().parent.parent
    files = collect(root)
    warns = [(p, n) for p, n in files if WARN_LINES < n <= FAIL_LINES]
    fails = [(p, n) for p, n in files if n > FAIL_LINES]

    for path, n in warns:
        print(f"  WARN  {n:>5} lines  {path.relative_to(root)}  (over {WARN_LINES})")
    for path, n in fails:
        print(f"  FAIL  {n:>5} lines  {path.relative_to(root)}  (over {FAIL_LINES})")

    largest = max((n for _, n in files), default=0)
    if fails:
        print(f"FAIL audit_filesizes: {len(fails)} file(s) over {FAIL_LINES} lines")
        return 1
    print(
        f"PASS audit_filesizes: {len(files)} Swift file(s), largest {largest} lines, "
        f"{len(warns)} warning(s)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
