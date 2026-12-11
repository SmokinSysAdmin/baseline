#!/usr/bin/env python3
"""Run every Baseline scaffold check and return a single exit code.

This is the closest thing we have to a compiler: the project is authored on
Linux with no Xcode, no xcodebuild and no Swift toolchain, so everything that
can be checked statically is checked here.

Usage:  python3 Scripts/validate_all.py [project root]
Exit code 0 only when every check passes.
"""

from __future__ import annotations

import json
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SCRIPTS = (
    "validate_pbxproj.py",
    "validate_scheme.py",
    "check_layering.py",
    "audit_filesizes.py",
)

REQUIRED_FILES = (
    "Baseline.xcodeproj/project.pbxproj",
    "Baseline.xcodeproj/project.xcworkspace/contents.xcworkspacedata",
    "Baseline.xcodeproj/xcshareddata/xcschemes/Baseline.xcscheme",
    "Baseline/Resources/Assets.xcassets/Contents.json",
    "Baseline/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json",
    "Baseline/Resources/PrivacyInfo.xcprivacy",
    ".gitignore",
)

XML_SUFFIXES = (".xcprivacy", ".plist", ".xcscheme", ".xcworkspacedata", ".entitlements")

SCAN_DIRS = ("Baseline", "BaselineTests", "Baseline.xcodeproj")


def plist_to_python(node: ET.Element):
    """Convert an Apple plist XML element into Python values."""
    tag = node.tag
    if tag == "plist":
        children = list(node)
        return plist_to_python(children[0]) if children else None
    if tag == "dict":
        out = {}
        children = list(node)
        for i in range(0, len(children) - 1, 2):
            key_el, value_el = children[i], children[i + 1]
            if key_el.tag != "key":
                raise ValueError(f"expected <key>, found <{key_el.tag}>")
            out[key_el.text or ""] = plist_to_python(value_el)
        return out
    if tag == "array":
        return [plist_to_python(child) for child in node]
    if tag == "true":
        return True
    if tag == "false":
        return False
    if tag == "string":
        return node.text or ""
    if tag in ("integer", "real"):
        return float(node.text) if tag == "real" else int(node.text or "0")
    return node.text


def check_app_icon_image(iconset: Path, filename: object) -> list[str]:
    """App Store Connect rejects an upload without a 1024x1024 opaque PNG icon,
    and it only says so at the very end of a TestFlight run."""
    if not isinstance(filename, str) or not filename:
        return ["AppIcon.appiconset: the 1024x1024 slot names no image file; App Store Connect rejects the upload"]
    image = iconset / filename
    if not image.is_file():
        return [f"AppIcon.appiconset: slot names {filename!r} but that file is missing"]
    header = image.read_bytes()[:26]
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        return [f"AppIcon.appiconset/{filename}: not a PNG"]
    width, height = int.from_bytes(header[16:20], "big"), int.from_bytes(header[20:24], "big")
    errors: list[str] = []
    if (width, height) != (1024, 1024):
        errors.append(f"AppIcon.appiconset/{filename}: is {width}x{height}, must be exactly 1024x1024")
    # Colour types 4 and 6 carry an alpha channel; a tRNS chunk adds one to the rest.
    if header[25] in (4, 6) or b"tRNS" in image.read_bytes():
        errors.append(f"AppIcon.appiconset/{filename}: has transparency; App Store icons must be opaque")
    return errors


def check_resources(root: Path) -> list[str]:
    errors: list[str] = []

    for rel in REQUIRED_FILES:
        if not (root / rel).is_file():
            errors.append(f"required file is missing: {rel}")

    # -- every JSON file parses --------------------------------------------- #
    json_files: list[Path] = []
    for name in SCAN_DIRS:
        directory = root / name
        if directory.is_dir():
            json_files.extend(sorted(directory.rglob("*.json")))
    for path in json_files:
        try:
            with path.open(encoding="utf-8") as handle:
                json.load(handle)
        except (json.JSONDecodeError, UnicodeDecodeError) as exc:
            errors.append(f"{path.relative_to(root)}: invalid JSON: {exc}")

    # -- every plist-ish XML file parses ------------------------------------ #
    xml_files: list[Path] = []
    for name in SCAN_DIRS:
        directory = root / name
        if directory.is_dir():
            xml_files.extend(
                sorted(p for p in directory.rglob("*") if p.suffix in XML_SUFFIXES and p.is_file())
            )
    for path in xml_files:
        try:
            ET.parse(path)
        except ET.ParseError as exc:
            errors.append(f"{path.relative_to(root)}: invalid XML: {exc}")

    # -- asset catalog ------------------------------------------------------ #
    catalog = root / "Baseline/Resources/Assets.xcassets/Contents.json"
    if catalog.is_file():
        try:
            data = json.loads(catalog.read_text(encoding="utf-8"))
            info = data.get("info", {})
            if info.get("author") != "xcode" or info.get("version") != 1:
                errors.append("Assets.xcassets/Contents.json: info must be {author: xcode, version: 1}")
        except json.JSONDecodeError:
            pass  # already reported above

    appicon = root / "Baseline/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json"
    if appicon.is_file():
        try:
            data = json.loads(appicon.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            data = None
        if isinstance(data, dict):
            images = data.get("images")
            if not isinstance(images, list) or len(images) != 1:
                errors.append("AppIcon.appiconset/Contents.json: expected exactly one image slot")
            else:
                slot = images[0]
                if slot.get("size") != "1024x1024":
                    errors.append(
                        f"AppIcon.appiconset: slot size is {slot.get('size')!r}, expected '1024x1024'"
                    )
                if slot.get("idiom") not in ("universal", "ios-marketing"):
                    errors.append(
                        f"AppIcon.appiconset: slot idiom is {slot.get('idiom')!r}, "
                        "expected 'universal' or 'ios-marketing'"
                    )
                errors.extend(check_app_icon_image(appicon.parent, slot.get("filename")))
            info = data.get("info", {})
            if info.get("author") != "xcode" or info.get("version") != 1:
                errors.append("AppIcon.appiconset/Contents.json: info must be {author: xcode, version: 1}")

    # -- privacy manifest --------------------------------------------------- #
    privacy = root / "Baseline/Resources/PrivacyInfo.xcprivacy"
    if privacy.is_file():
        try:
            data = plist_to_python(ET.parse(privacy).getroot())
        except (ET.ParseError, ValueError) as exc:
            errors.append(f"PrivacyInfo.xcprivacy: {exc}")
            data = None
        if isinstance(data, dict):
            if data.get("NSPrivacyTracking") is not False:
                errors.append("PrivacyInfo.xcprivacy: NSPrivacyTracking must be <false/>")
            if data.get("NSPrivacyTrackingDomains") != []:
                errors.append("PrivacyInfo.xcprivacy: NSPrivacyTrackingDomains must be an empty array")
            # Since Phase 2 the household ledger and the sign-in identity live on
            # the server. Exactly these are declared, each linked to the user,
            # never used for tracking, and only for app functionality.
            expected_types = {
                "NSPrivacyCollectedDataTypeEmailAddress",
                "NSPrivacyCollectedDataTypeName",
                "NSPrivacyCollectedDataTypeUserID",
                "NSPrivacyCollectedDataTypeOtherFinancialInfo",
            }
            collected = data.get("NSPrivacyCollectedDataTypes")
            if not isinstance(collected, list):
                errors.append("PrivacyInfo.xcprivacy: NSPrivacyCollectedDataTypes must be an array")
            else:
                declared = {entry.get("NSPrivacyCollectedDataType") for entry in collected if isinstance(entry, dict)}
                if declared != expected_types or len(collected) != len(expected_types):
                    errors.append(f"PrivacyInfo.xcprivacy: collected data types are {sorted(declared)}, expected {sorted(expected_types)}")
                for entry in collected:
                    if not isinstance(entry, dict):
                        continue
                    if entry.get("NSPrivacyCollectedDataTypeTracking") is not False:
                        errors.append(f"PrivacyInfo.xcprivacy: {entry.get('NSPrivacyCollectedDataType')} must not be used for tracking")
                    if entry.get("NSPrivacyCollectedDataTypeLinked") is not True:
                        errors.append(f"PrivacyInfo.xcprivacy: {entry.get('NSPrivacyCollectedDataType')} must be declared as linked")
                    if entry.get("NSPrivacyCollectedDataTypePurposes") != ["NSPrivacyCollectedDataTypePurposeAppFunctionality"]:
                        errors.append(f"PrivacyInfo.xcprivacy: {entry.get('NSPrivacyCollectedDataType')} purposes must be app functionality only")
            api_types = data.get("NSPrivacyAccessedAPITypes")
            if not isinstance(api_types, list) or len(api_types) != 1:
                errors.append("PrivacyInfo.xcprivacy: expected exactly one NSPrivacyAccessedAPITypes entry")
            else:
                entry = api_types[0]
                if entry.get("NSPrivacyAccessedAPIType") != "NSPrivacyAccessedAPICategoryUserDefaults":
                    errors.append(
                        "PrivacyInfo.xcprivacy: entry must be NSPrivacyAccessedAPICategoryUserDefaults"
                    )
                if entry.get("NSPrivacyAccessedAPITypeReasons") != ["CA92.1"]:
                    errors.append("PrivacyInfo.xcprivacy: reasons must be exactly ['CA92.1']")
        elif data is not None:
            errors.append("PrivacyInfo.xcprivacy: top level is not a dictionary")

    # -- no stray Info.plist inside a synchronized folder ------------------- #
    for name in ("Baseline", "BaselineTests"):
        for stray in (root / name).rglob("Info.plist") if (root / name).is_dir() else []:
            errors.append(
                f"{stray.relative_to(root)}: this project is INFOPLIST_KEY_* only; a stray "
                "Info.plist in a synchronized folder is misclassified as a resource"
            )

    # -- no two resources with the same name in one synchronized folder ---- #
    # Every non-source file in a synchronized folder is copied flat into the
    # bundle root, so two files with the same name (the classic case: a
    # .gitkeep in each subfolder) fail the build with "Multiple commands
    # produce". Asset catalogs are compiled as a unit, so their contents
    # are exempt.
    for name in ("Baseline", "BaselineTests"):
        directory = root / name
        if not directory.is_dir():
            continue
        seen: dict[str, Path] = {}
        for path in sorted(p for p in directory.rglob("*") if p.is_file()):
            rel = path.relative_to(directory)
            if path.suffix == ".swift" or any(part.endswith(".xcassets") for part in rel.parts):
                continue
            if path.name in seen:
                errors.append(
                    f"{path.relative_to(root)}: same file name as {seen[path.name].relative_to(root)}; "
                    "both are copied to the bundle root and collide"
                )
            else:
                seen[path.name] = path

    # -- workspace ---------------------------------------------------------- #
    workspace = root / "Baseline.xcodeproj/project.xcworkspace/contents.xcworkspacedata"
    if workspace.is_file():
        try:
            ws = ET.parse(workspace).getroot()
            locations = [ref.get("location") for ref in ws.findall(".//FileRef")]
            if locations != ["self:"]:
                errors.append(f"contents.xcworkspacedata: FileRef locations are {locations}, expected ['self:']")
        except ET.ParseError:
            pass  # already reported

    # -- gitignore ---------------------------------------------------------- #
    gitignore = root / ".gitignore"
    if gitignore.is_file():
        lines = [
            line.strip()
            for line in gitignore.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.strip().startswith("#")
        ]
        for needed in ("xcuserdata/", "*.xcuserstate", "DerivedData/", "build/", ".DS_Store", "*.ipa", "*.dSYM.zip"):
            if needed not in lines:
                errors.append(f".gitignore is missing an entry for {needed!r}")
        for forbidden in lines:
            if "xcshareddata" in forbidden:
                errors.append(
                    f".gitignore must not ignore {forbidden!r}; the shared scheme has to be committed"
                )

    return errors


def main(argv: list[str]) -> int:
    root = Path(argv[1]).resolve() if len(argv) > 1 else Path(__file__).resolve().parent.parent
    scripts_dir = Path(__file__).resolve().parent
    failures: list[str] = []

    print("=" * 72)
    print(f"Baseline scaffold validation  --  {root}")
    print("=" * 72)

    print("\n[resources] JSON / plist / asset catalog / workspace / .gitignore")
    resource_errors = check_resources(root)
    if resource_errors:
        print(f"FAIL resources ({len(resource_errors)} problem(s)):")
        for e in resource_errors:
            print(f"  - {e}")
        failures.append("resources")
    else:
        print("PASS resources")

    script_args = {
        "validate_pbxproj.py": str(root / "Baseline.xcodeproj" / "project.pbxproj"),
        "validate_scheme.py": str(root / "Baseline.xcodeproj"),
        "check_layering.py": str(root),
        "audit_filesizes.py": str(root),
    }

    for script in SCRIPTS:
        print(f"\n[{script}]")
        result = subprocess.run(
            [sys.executable, str(scripts_dir / script), script_args[script]],
            capture_output=True,
            text=True,
        )
        sys.stdout.write(result.stdout)
        if result.stderr:
            sys.stderr.write(result.stderr)
        if result.returncode != 0:
            failures.append(script)

    print("\n" + "=" * 72)
    if failures:
        print(f"OVERALL: FAIL  ({len(failures)} check(s) failed: {', '.join(failures)})")
        return 1
    print("OVERALL: PASS  (all checks green)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
