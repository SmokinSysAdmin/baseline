#!/usr/bin/env python3
"""Structural validator for Baseline.xcodeproj/project.pbxproj.

We build on Linux with no Xcode, no xcodebuild and no Swift toolchain, so this
script is the only thing standing between a hand-written project file and a
project the user cannot open at all.  It implements a small parser for the
OpenStep-plist subset that Xcode emits and then asserts the invariants that
matter for an objectVersion 77 project using PBXFileSystemSynchronizedRootGroup.

Usage:  python3 Scripts/validate_pbxproj.py [path/to/project.pbxproj]
Exit code 0 on PASS, 1 on FAIL.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

UUID_RE = re.compile(r"^[0-9A-F]{24}$")
UUID_LIKE_RE = re.compile(r"^[0-9A-Za-z]{24}$")

# Keys whose scalar value is an object identifier.
SCALAR_ID_KEYS = {
    "rootObject",
    "mainGroup",
    "productRefGroup",
    "buildConfigurationList",
    "productReference",
    "target",
    "targetProxy",
    "containerPortal",
    "remoteGlobalIDString",
    "fileRef",
    "TestTargetID",
}

# Keys whose value is a list of object identifiers.
LIST_ID_KEYS = {
    "children",
    "buildPhases",
    "files",
    "dependencies",
    "targets",
    "buildConfigurations",
    "fileSystemSynchronizedGroups",
    "packageProductDependencies",
    "packageReferences",
    "buildRules",
    "exceptions",
    "membershipExceptions",
}

DELIMITERS = set(' \t\n\r{}()=;,"')


class ParseError(Exception):
    pass


# --------------------------------------------------------------------------- #
# Lexical balance check on the raw text (runs before parsing so that a broken
# file produces a message about the imbalance rather than a confusing parse
# error deep in the file).
# --------------------------------------------------------------------------- #
def check_balance(text: str) -> list[str]:
    errors: list[str] = []
    stack: list[tuple[str, int]] = []
    i = 0
    line = 1
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == "\n":
            line += 1
            i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            if end == -1:
                errors.append(f"line {line}: unterminated /* comment")
                return errors
            line += text.count("\n", i, end)
            i = end + 2
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            end = text.find("\n", i)
            i = n if end == -1 else end
            continue
        if ch == '"':
            j = i + 1
            while j < n:
                if text[j] == "\\":
                    j += 2
                    continue
                if text[j] == '"':
                    break
                if text[j] == "\n":
                    line += 1
                j += 1
            if j >= n:
                errors.append(f"line {line}: unterminated double-quoted string")
                return errors
            i = j + 1
            continue
        if ch in "{(":
            stack.append((ch, line))
            i += 1
            continue
        if ch in "})":
            want = "{" if ch == "}" else "("
            if not stack:
                errors.append(f"line {line}: stray closing '{ch}'")
                return errors
            open_ch, open_line = stack.pop()
            if open_ch != want:
                errors.append(
                    f"line {line}: closing '{ch}' does not match "
                    f"'{open_ch}' opened on line {open_line}"
                )
                return errors
            i += 1
            continue
        i += 1
    for open_ch, open_line in stack:
        errors.append(f"unclosed '{open_ch}' opened on line {open_line}")
    return errors


# --------------------------------------------------------------------------- #
# Parser for the OpenStep plist subset Xcode emits.
# --------------------------------------------------------------------------- #
class Parser:
    def __init__(self, text: str) -> None:
        self.text = text
        self.i = 0
        self.n = len(text)

    def line_of(self, pos: int) -> int:
        return self.text.count("\n", 0, pos) + 1

    def fail(self, msg: str) -> None:
        raise ParseError(f"line {self.line_of(self.i)}: {msg}")

    def skip(self) -> None:
        while self.i < self.n:
            ch = self.text[self.i]
            if ch in " \t\n\r":
                self.i += 1
            elif ch == "/" and self.i + 1 < self.n and self.text[self.i + 1] == "*":
                end = self.text.find("*/", self.i + 2)
                if end == -1:
                    self.fail("unterminated /* comment")
                self.i = end + 2
            elif ch == "/" and self.i + 1 < self.n and self.text[self.i + 1] == "/":
                end = self.text.find("\n", self.i)
                self.i = self.n if end == -1 else end
            else:
                return

    def parse_root(self) -> dict:
        self.skip()
        value = self.parse_value()
        self.skip()
        if self.i != self.n:
            self.fail("unexpected trailing content after top-level object")
        if not isinstance(value, dict):
            raise ParseError("top-level value is not a dictionary")
        return value

    def parse_value(self):
        self.skip()
        if self.i >= self.n:
            self.fail("unexpected end of file")
        ch = self.text[self.i]
        if ch == "{":
            return self.parse_dict()
        if ch == "(":
            return self.parse_array()
        if ch == '"':
            return self.parse_quoted()
        return self.parse_bare()

    def parse_dict(self) -> dict:
        self.i += 1  # consume '{'
        out: dict = {}
        while True:
            self.skip()
            if self.i >= self.n:
                self.fail("unexpected end of file inside dictionary")
            if self.text[self.i] == "}":
                self.i += 1
                return out
            key_pos = self.i
            key = self.parse_value()
            if not isinstance(key, str):
                self.i = key_pos
                self.fail("dictionary key is not a string")
            self.skip()
            if self.i >= self.n or self.text[self.i] != "=":
                self.fail(f"expected '=' after key {key!r}")
            self.i += 1
            value = self.parse_value()
            self.skip()
            if self.i >= self.n or self.text[self.i] != ";":
                self.fail(f"expected ';' after value for key {key!r}")
            self.i += 1
            if key in out:
                self.i = key_pos
                self.fail(f"duplicate dictionary key {key!r}")
            out[key] = value

    def parse_array(self) -> list:
        self.i += 1  # consume '('
        out: list = []
        while True:
            self.skip()
            if self.i >= self.n:
                self.fail("unexpected end of file inside array")
            if self.text[self.i] == ")":
                self.i += 1
                return out
            out.append(self.parse_value())
            self.skip()
            if self.i < self.n and self.text[self.i] == ",":
                self.i += 1
            elif self.i < self.n and self.text[self.i] == ")":
                self.i += 1
                return out
            else:
                self.fail("expected ',' or ')' in array")

    def parse_quoted(self) -> str:
        self.i += 1
        chunks: list[str] = []
        while self.i < self.n:
            ch = self.text[self.i]
            if ch == "\\":
                chunks.append(self.text[self.i : self.i + 2])
                self.i += 2
                continue
            if ch == '"':
                self.i += 1
                return "".join(chunks)
            chunks.append(ch)
            self.i += 1
        self.fail("unterminated quoted string")
        return ""  # unreachable

    def parse_bare(self) -> str:
        start = self.i
        while self.i < self.n:
            ch = self.text[self.i]
            if ch in DELIMITERS:
                break
            if ch == "/" and self.i + 1 < self.n and self.text[self.i + 1] in "*/":
                break
            self.i += 1
        if self.i == start:
            self.fail(f"unexpected character {self.text[self.i]!r}")
        return self.text[start:self.i]


# --------------------------------------------------------------------------- #
# Reference collection
# --------------------------------------------------------------------------- #
def collect_references(root: dict, objects: dict) -> tuple[set[str], list[str]]:
    """Return (referenced ids, malformed-id errors)."""
    refs: set[str] = set()
    errors: list[str] = []

    def note(value: object, where: str) -> None:
        if not isinstance(value, str):
            errors.append(f"{where}: expected an identifier, got {type(value).__name__}")
            return
        if UUID_RE.match(value):
            refs.add(value)
        elif UUID_LIKE_RE.match(value):
            errors.append(f"{where}: {value!r} looks like an identifier but is not 24 uppercase hex chars")
        # Anything else (e.g. a symbolic value) is left alone.

    def walk(node: object, where: str, objects_dict: bool = False) -> None:
        if isinstance(node, dict):
            for key, value in node.items():
                child_where = f"{where}.{key}"
                if objects_dict:
                    # Keys are object definitions, not references.
                    walk(value, f"objects[{key}]")
                    continue
                if where.endswith(".TargetAttributes"):
                    note(key, f"{where} key")
                if key in SCALAR_ID_KEYS:
                    note(value, child_where)
                elif key in LIST_ID_KEYS:
                    if not isinstance(node[key], list):
                        errors.append(f"{child_where}: expected a list")
                    else:
                        for idx, item in enumerate(value):
                            if isinstance(item, str) and not UUID_RE.match(item) \
                                    and not UUID_LIKE_RE.match(item):
                                continue  # e.g. membershipExceptions holds file names
                            note(item, f"{child_where}[{idx}]")
                else:
                    walk(value, child_where)
        elif isinstance(node, list):
            for idx, item in enumerate(node):
                walk(item, f"{where}[{idx}]")

    for key, value in root.items():
        if key == "objects":
            walk(value, "objects", objects_dict=True)
        elif key in SCALAR_ID_KEYS:
            note(value, key)
        else:
            walk(value, key)
    return refs, errors


# --------------------------------------------------------------------------- #
# Structural assertions
# --------------------------------------------------------------------------- #
def validate(path: Path) -> list[str]:
    errors: list[str] = []
    text = path.read_text(encoding="utf-8")

    if not text.startswith("// !$*UTF8*$!"):
        errors.append("missing the '// !$*UTF8*$!' magic header on line 1")

    balance_errors = check_balance(text)
    errors.extend(f"balance: {e}" for e in balance_errors)
    if balance_errors:
        return errors  # parsing a structurally broken file is pointless

    try:
        root = Parser(text).parse_root()
    except ParseError as exc:
        errors.append(f"parse: {exc}")
        return errors

    for required in ("archiveVersion", "objectVersion", "objects", "rootObject"):
        if required not in root:
            errors.append(f"top level is missing required key {required!r}")
    if root.get("objectVersion") != "77":
        errors.append(f"objectVersion is {root.get('objectVersion')!r}, expected '77'")
    if "compatibilityVersion" in root:
        errors.append("compatibilityVersion must be absent at objectVersion 77")

    objects = root.get("objects")
    if not isinstance(objects, dict):
        errors.append("'objects' is not a dictionary")
        return errors

    # -- identifier hygiene ------------------------------------------------- #
    for oid in objects:
        if not UUID_RE.match(oid):
            errors.append(f"object key {oid!r} does not match ^[0-9A-F]{{24}}$")
        if not isinstance(objects[oid], dict):
            errors.append(f"object {oid} is not a dictionary")
        elif "isa" not in objects[oid]:
            errors.append(f"object {oid} has no 'isa'")

    refs, ref_errors = collect_references(root, objects)
    errors.extend(ref_errors)

    root_object = root.get("rootObject")
    for ref in sorted(refs):
        if ref not in objects:
            errors.append(f"identifier {ref} is referenced but never defined")
    for oid in sorted(objects):
        if oid == root_object:
            continue
        if oid not in refs:
            isa = objects[oid].get("isa") if isinstance(objects[oid], dict) else "?"
            errors.append(f"object {oid} ({isa}) is defined but never referenced")

    if root_object not in objects:
        errors.append(f"rootObject {root_object!r} is not defined in 'objects'")

    def by_isa(isa: str) -> dict[str, dict]:
        return {
            k: v
            for k, v in objects.items()
            if isinstance(v, dict) and v.get("isa") == isa
        }

    # -- PBXProject --------------------------------------------------------- #
    projects = by_isa("PBXProject")
    if len(projects) != 1:
        errors.append(f"expected exactly 1 PBXProject, found {len(projects)}")
    for pid, proj in projects.items():
        for key in ("mainGroup", "productRefGroup", "targets", "buildConfigurationList"):
            if key not in proj:
                errors.append(f"PBXProject {pid} is missing {key!r}")
        if proj.get("minimizedProjectReferenceProxies") != "1":
            errors.append(f"PBXProject {pid}: minimizedProjectReferenceProxies should be 1")
        if proj.get("preferredProjectObjectVersion") != "77":
            errors.append(f"PBXProject {pid}: preferredProjectObjectVersion should be 77")
        main_group = proj.get("mainGroup")
        if main_group in objects and objects[main_group].get("isa") != "PBXGroup":
            errors.append(f"mainGroup {main_group} is not a PBXGroup")
        attrs = proj.get("attributes", {})
        target_attrs = attrs.get("TargetAttributes", {}) if isinstance(attrs, dict) else {}
        if not isinstance(target_attrs, dict) or not target_attrs:
            errors.append(f"PBXProject {pid}: attributes.TargetAttributes is missing or empty")

    # -- PBXNativeTarget ---------------------------------------------------- #
    targets = by_isa("PBXNativeTarget")
    if not targets:
        errors.append("no PBXNativeTarget found")
    test_target_ids: list[str] = []
    for tid, target in sorted(targets.items()):
        name = target.get("name", "?")
        for key in ("productType", "buildConfigurationList", "fileSystemSynchronizedGroups"):
            if key not in target:
                errors.append(f"PBXNativeTarget {name} ({tid}) is missing {key!r}")
        if "packageProductDependencies" not in target:
            errors.append(f"PBXNativeTarget {name} ({tid}) is missing 'packageProductDependencies'")
        groups = target.get("fileSystemSynchronizedGroups", [])
        if isinstance(groups, list):
            if not groups:
                errors.append(f"PBXNativeTarget {name}: fileSystemSynchronizedGroups is empty")
            for gid in groups:
                isa = objects.get(gid, {}).get("isa")
                if isa != "PBXFileSystemSynchronizedRootGroup":
                    errors.append(
                        f"PBXNativeTarget {name}: fileSystemSynchronizedGroups entry {gid} "
                        f"has isa {isa!r}, expected PBXFileSystemSynchronizedRootGroup"
                    )
        prod = target.get("productReference")
        if prod and objects.get(prod, {}).get("isa") != "PBXFileReference":
            errors.append(f"PBXNativeTarget {name}: productReference {prod} is not a PBXFileReference")
        if target.get("productType") == "com.apple.product-type.bundle.unit-test":
            test_target_ids.append(tid)
            if not target.get("dependencies"):
                errors.append(f"unit-test target {name} has no dependencies (needs the app target)")

    # -- TestTargetID for every unit-test target ---------------------------- #
    for pid, proj in projects.items():
        attrs = proj.get("attributes", {})
        target_attrs = attrs.get("TargetAttributes", {}) if isinstance(attrs, dict) else {}
        for tid in test_target_ids:
            entry = target_attrs.get(tid) if isinstance(target_attrs, dict) else None
            if not isinstance(entry, dict) or "TestTargetID" not in entry:
                errors.append(
                    f"TargetAttributes[{tid}] is missing TestTargetID for the unit-test target"
                )

    # -- synchronized root groups ------------------------------------------- #
    sync_groups = by_isa("PBXFileSystemSynchronizedRootGroup")
    if not sync_groups:
        errors.append("no PBXFileSystemSynchronizedRootGroup found")
    project_dir = path.parent.parent
    for gid, group in sorted(sync_groups.items()):
        if "path" not in group:
            errors.append(f"PBXFileSystemSynchronizedRootGroup {gid} has no 'path'")
            continue
        for key in ("exceptions", "explicitFileTypes", "explicitFolders"):
            value = group.get(key)
            if isinstance(value, (list, dict)) and len(value) == 0:
                errors.append(
                    f"PBXFileSystemSynchronizedRootGroup {group['path']}: {key} is present "
                    "but empty; omit it entirely"
                )
        folder = project_dir / group["path"]
        if not folder.is_dir():
            errors.append(
                f"PBXFileSystemSynchronizedRootGroup path {group['path']!r} "
                f"does not exist on disk at {folder}"
            )

    # -- build phases ------------------------------------------------------- #
    for isa in ("PBXSourcesBuildPhase", "PBXResourcesBuildPhase"):
        for pid, phase in sorted(by_isa(isa).items()):
            files = phase.get("files")
            if not isinstance(files, list):
                errors.append(f"{isa} {pid} has no 'files' list")
            elif files:
                errors.append(
                    f"{isa} {pid} lists {len(files)} file(s); it must be 'files = ( );' so that "
                    "the synchronized folder stays the single source of truth"
                )

    # -- container item proxies -------------------------------------------- #
    for pid, proxy in sorted(by_isa("PBXContainerItemProxy").items()):
        if proxy.get("proxyType") != "1":
            errors.append(f"PBXContainerItemProxy {pid}: proxyType is {proxy.get('proxyType')!r}, expected '1'")
        remote = proxy.get("remoteGlobalIDString")
        if remote not in objects:
            errors.append(f"PBXContainerItemProxy {pid}: remoteGlobalIDString {remote!r} is not a defined object")

    # -- configuration lists ----------------------------------------------- #
    for cid, clist in sorted(by_isa("XCConfigurationList").items()):
        configs = clist.get("buildConfigurations", [])
        names = {
            objects.get(c, {}).get("name")
            for c in configs
            if isinstance(c, str)
        }
        if names != {"Debug", "Release"}:
            errors.append(f"XCConfigurationList {cid} has configurations {sorted(map(str, names))}, expected Debug+Release")

    # -- required build settings ------------------------------------------- #
    settings_by_name: dict[str, list[dict]] = {}
    for bid, cfg in by_isa("XCBuildConfiguration").items():
        settings = cfg.get("buildSettings", {})
        if not isinstance(settings, dict):
            errors.append(f"XCBuildConfiguration {bid} has no buildSettings dictionary")
            continue
        settings_by_name.setdefault(cfg.get("name", "?"), []).append(settings)
        if "DEVELOPMENT_TEAM" in settings:
            errors.append(f"XCBuildConfiguration {bid}: DEVELOPMENT_TEAM must not be set")
        if settings.get("SWIFT_VERSION") not in (None, "5.0"):
            errors.append(
                f"XCBuildConfiguration {bid}: SWIFT_VERSION is "
                f"{settings['SWIFT_VERSION']!r}, expected 5.0"
            )

    all_settings = [s for group in settings_by_name.values() for s in group]
    def present_anywhere(key: str) -> bool:
        return any(key in s for s in all_settings)

    for key in (
        "IPHONEOS_DEPLOYMENT_TARGET",
        "SWIFT_VERSION",
        "SWIFT_STRICT_CONCURRENCY",
        "PRODUCT_BUNDLE_IDENTIFIER",
        "INFOPLIST_KEY_NSFaceIDUsageDescription",
        "ASSETCATALOG_COMPILER_APPICON_NAME",
        "BUNDLE_LOADER",
        "TEST_HOST",
        "GENERATE_INFOPLIST_FILE",
    ):
        if not present_anywhere(key):
            errors.append(f"no build configuration sets {key}")

    for s in all_settings:
        if "TEST_HOST" in s:
            expected = "$(BUILT_PRODUCTS_DIR)/Baseline.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Baseline"
            if s["TEST_HOST"] != expected:
                errors.append(f"TEST_HOST is {s['TEST_HOST']!r}, expected {expected!r}")
            if s.get("BUNDLE_LOADER") != "$(TEST_HOST)":
                errors.append("a configuration sets TEST_HOST without BUNDLE_LOADER = $(TEST_HOST)")
        if "INFOPLIST_FILE" in s:
            errors.append("INFOPLIST_FILE is set; this project is INFOPLIST_KEY_* only")

    if any("ENABLE_TESTABILITY" in s for s in settings_by_name.get("Release", [])):
        errors.append("ENABLE_TESTABILITY should only be set in Debug")

    return errors


def main(argv: list[str]) -> int:
    default = Path(__file__).resolve().parent.parent / "Baseline.xcodeproj" / "project.pbxproj"
    path = Path(argv[1]).resolve() if len(argv) > 1 else default
    if not path.is_file():
        print(f"FAIL validate_pbxproj: no such file: {path}")
        return 1
    errors = validate(path)
    if errors:
        print(f"FAIL validate_pbxproj ({len(errors)} problem(s)) in {path}:")
        for e in errors:
            print(f"  - {e}")
        return 1
    print(f"PASS validate_pbxproj: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
