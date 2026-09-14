#!/usr/bin/env python3
"""Architectural guard rails for the Baseline app.

Two rules, both of which are cheap to enforce and expensive to discover late:

1. Baseline/Domain/ is Foundation-only.  No `import SwiftUI`, `import SwiftData`
   or `import UIKit` may appear anywhere under it, so the domain layer stays
   portable and unit-testable without a UI or persistence stack.

2. No type anywhere under Baseline/ may be named exactly `Transaction`,
   `Category` or `Section`.  Those collide with SwiftUI.Section,
   SwiftData/StoreKit.Transaction and Foundation/SwiftUI category types, and the
   resulting errors are confusing shadowing failures rather than clear ones.

Usage:  python3 Scripts/check_layering.py [project root]
Exit code 0 on PASS, 1 on FAIL.  Passes trivially while there are no Swift files.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

FORBIDDEN_DOMAIN_IMPORTS = ("SwiftUI", "SwiftData", "UIKit")
BANNED_TYPE_NAMES = ("Transaction", "Category", "Section")

IMPORT_RE = re.compile(r"^\s*(?:@\w+\s+)*(?:public\s+|internal\s+)?import\s+([A-Za-z_][\w.]*)")
DECL_RE = re.compile(
    r"^\s*(?:(?:public|internal|private|fileprivate|open|final|indirect|@\w+(?:\([^)]*\))?)\s+)*"
    r"(struct|class|enum|actor|protocol|typealias)\s+([A-Za-z_]\w*)"
)
# Strip // line comments that are not inside a string literal (good enough here).
LINE_COMMENT_RE = re.compile(r"//.*$")


def swift_files(root: Path) -> list[Path]:
    return sorted(p for p in root.rglob("*.swift") if p.is_file())


def strip_block_comments(text: str) -> str:
    out: list[str] = []
    i = 0
    depth = 0
    n = len(text)
    while i < n:
        if text.startswith("/*", i):
            depth += 1
            i += 2
            continue
        if text.startswith("*/", i) and depth:
            depth -= 1
            i += 2
            continue
        if depth == 0:
            out.append(text[i])
        elif text[i] == "\n":
            out.append("\n")  # keep line numbers stable
        i += 1
    return "".join(out)


def check_domain_imports(app_root: Path) -> list[str]:
    errors: list[str] = []
    domain = app_root / "Domain"
    if not domain.is_dir():
        return [f"expected a Domain directory at {domain}"]
    for path in swift_files(domain):
        lines = strip_block_comments(path.read_text(encoding="utf-8")).splitlines()
        for lineno, raw in enumerate(lines, start=1):
            line = LINE_COMMENT_RE.sub("", raw)
            match = IMPORT_RE.match(line)
            if not match:
                continue
            module = match.group(1).split(".")[0]
            if module in FORBIDDEN_DOMAIN_IMPORTS:
                errors.append(
                    f"{path}:{lineno}: Domain layer must be Foundation-only, found 'import {module}'"
                )
    return errors


def check_banned_type_names(app_root: Path) -> list[str]:
    errors: list[str] = []
    for path in swift_files(app_root):
        lines = strip_block_comments(path.read_text(encoding="utf-8")).splitlines()
        for lineno, raw in enumerate(lines, start=1):
            line = LINE_COMMENT_RE.sub("", raw)
            match = DECL_RE.match(line)
            if not match:
                continue
            kind, name = match.group(1), match.group(2)
            if name in BANNED_TYPE_NAMES:
                errors.append(
                    f"{path}:{lineno}: {kind} named {name!r} collides with a "
                    "SwiftUI/SwiftData/StoreKit type; pick a prefixed name instead"
                )
    return errors


def validate(project_root: Path) -> list[str]:
    app_root = project_root / "Baseline"
    if not app_root.is_dir():
        return [f"expected the app sources at {app_root}"]
    return check_domain_imports(app_root) + check_banned_type_names(app_root)


def main(argv: list[str]) -> int:
    default = Path(__file__).resolve().parent.parent
    root = Path(argv[1]).resolve() if len(argv) > 1 else default
    errors = validate(root)
    count = len(swift_files(root / "Baseline")) if (root / "Baseline").is_dir() else 0
    if errors:
        print(f"FAIL check_layering ({len(errors)} violation(s)) across {count} Swift file(s)):")
        for e in errors:
            print(f"  - {e}")
        return 1
    print(f"PASS check_layering: {count} Swift file(s) under Baseline/ checked")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
