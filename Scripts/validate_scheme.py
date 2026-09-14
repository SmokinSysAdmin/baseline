#!/usr/bin/env python3
"""Cross-check Baseline.xcscheme against project.pbxproj.

A scheme whose BlueprintIdentifier does not exist in the project silently turns
into a "missing target" placeholder in Xcode, which is exactly the kind of
failure we cannot see from Linux.  This script re-uses the pbxproj parser from
validate_pbxproj.py so both files are read with the same code.

Usage:  python3 Scripts/validate_scheme.py [path/to/Baseline.xcodeproj]
Exit code 0 on PASS, 1 on FAIL.
"""

from __future__ import annotations

import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from validate_pbxproj import ParseError, Parser  # noqa: E402

PRODUCT_TYPE_EXTENSION = {
    "com.apple.product-type.application": ".app",
    "com.apple.product-type.bundle.unit-test": ".xctest",
    "com.apple.product-type.bundle.ui-testing": ".xctest",
    "com.apple.product-type.app-extension": ".appex",
    "com.apple.product-type.framework": ".framework",
}


def load_targets(pbxproj: Path) -> tuple[dict[str, dict], list[str]]:
    """Return {target id: {'name', 'product_name', 'product_type'}} plus errors."""
    errors: list[str] = []
    try:
        root = Parser(pbxproj.read_text(encoding="utf-8")).parse_root()
    except ParseError as exc:
        return {}, [f"could not parse {pbxproj}: {exc}"]

    objects = root.get("objects", {})
    targets: dict[str, dict] = {}
    for oid, obj in objects.items():
        if not isinstance(obj, dict) or obj.get("isa") != "PBXNativeTarget":
            continue
        product_type = obj.get("productType", "")
        ext = PRODUCT_TYPE_EXTENSION.get(product_type)
        if ext is None:
            errors.append(f"target {obj.get('name')!r} has unrecognised productType {product_type!r}")
            ext = ""
        prod_ref = obj.get("productReference")
        product_path = objects.get(prod_ref, {}).get("path") if prod_ref else None
        targets[oid] = {
            "name": obj.get("name", ""),
            "product_type": product_type,
            "buildable_name": product_path or f"{obj.get('name', '')}{ext}",
        }
    return targets, errors


def validate(xcodeproj: Path) -> list[str]:
    errors: list[str] = []
    pbxproj = xcodeproj / "project.pbxproj"
    project_name = xcodeproj.name  # e.g. Baseline.xcodeproj
    scheme_dir = xcodeproj / "xcshareddata" / "xcschemes"

    if not pbxproj.is_file():
        return [f"missing {pbxproj}"]
    if not scheme_dir.is_dir():
        return [f"missing shared scheme directory {scheme_dir}"]

    schemes = sorted(scheme_dir.glob("*.xcscheme"))
    if not schemes:
        return [f"no .xcscheme files in {scheme_dir}"]

    targets, load_errors = load_targets(pbxproj)
    errors.extend(load_errors)
    name_to_id = {t["name"]: tid for tid, t in targets.items()}

    for scheme_path in schemes:
        tag = scheme_path.name
        try:
            tree = ET.parse(scheme_path)
        except ET.ParseError as exc:
            errors.append(f"{tag}: XML is not well formed: {exc}")
            continue
        scheme = tree.getroot()
        if scheme.tag != "Scheme":
            errors.append(f"{tag}: root element is {scheme.tag!r}, expected 'Scheme'")
            continue

        refs = scheme.findall(".//BuildableReference")
        if not refs:
            errors.append(f"{tag}: contains no BuildableReference")

        for ref in refs:
            blueprint_id = ref.get("BlueprintIdentifier")
            blueprint_name = ref.get("BlueprintName")
            buildable_name = ref.get("BuildableName")
            container = ref.get("ReferencedContainer")
            where = f"{tag}: BuildableReference {blueprint_name or blueprint_id!r}"

            if ref.get("BuildableIdentifier") != "primary":
                errors.append(f"{where}: BuildableIdentifier is {ref.get('BuildableIdentifier')!r}, expected 'primary'")
            if blueprint_id not in targets:
                errors.append(
                    f"{where}: BlueprintIdentifier {blueprint_id!r} is not a PBXNativeTarget in project.pbxproj"
                )
                continue
            target = targets[blueprint_id]
            if blueprint_name != target["name"]:
                errors.append(
                    f"{where}: BlueprintName {blueprint_name!r} does not match target name {target['name']!r}"
                )
            if buildable_name != target["buildable_name"]:
                errors.append(
                    f"{where}: BuildableName {buildable_name!r} does not match expected "
                    f"{target['buildable_name']!r}"
                )
            expected_container = f"container:{project_name}"
            if container != expected_container:
                errors.append(
                    f"{where}: ReferencedContainer {container!r} does not match {expected_container!r}"
                )

        # BuildAction
        build_action = scheme.find("BuildAction")
        if build_action is None:
            errors.append(f"{tag}: no BuildAction")
        else:
            if build_action.get("buildImplicitDependencies") != "YES":
                errors.append(f"{tag}: BuildAction buildImplicitDependencies must be YES")
            entries = build_action.findall(".//BuildActionEntry")
            if not entries:
                errors.append(f"{tag}: BuildAction has no BuildActionEntry")
            app_ids = {
                r.get("BlueprintIdentifier")
                for e in entries
                for r in e.findall("BuildableReference")
            }
            app_targets = {
                tid for tid, t in targets.items()
                if t["product_type"] == "com.apple.product-type.application"
            }
            if not (app_ids & app_targets):
                errors.append(f"{tag}: BuildAction does not build the application target")

        # TestAction
        test_action = scheme.find("TestAction")
        if test_action is None:
            errors.append(f"{tag}: no TestAction")
        else:
            if test_action.get("codeCoverageEnabled") != "YES":
                errors.append(f"{tag}: TestAction codeCoverageEnabled must be YES")
            if test_action.get("shouldAutocreateTestPlan") != "YES":
                errors.append(f"{tag}: TestAction shouldAutocreateTestPlan must be YES")
            testable_ids = {
                r.get("BlueprintIdentifier")
                for r in test_action.findall(".//TestableReference/BuildableReference")
            }
            unit_test_targets = {
                tid for tid, t in targets.items()
                if t["product_type"] == "com.apple.product-type.bundle.unit-test"
            }
            for tid in sorted(unit_test_targets):
                if tid not in testable_ids:
                    errors.append(
                        f"{tag}: unit-test target {targets[tid]['name']!r} ({tid}) "
                        "does not appear in TestAction/Testables"
                    )
            for testable in test_action.findall(".//TestableReference"):
                if testable.get("skipped") != "NO":
                    ref = testable.find("BuildableReference")
                    name = ref.get("BlueprintName") if ref is not None else "?"
                    errors.append(f"{tag}: TestableReference {name!r} is skipped")

        # LaunchAction
        launch_action = scheme.find("LaunchAction")
        if launch_action is None:
            errors.append(f"{tag}: no LaunchAction")
        elif launch_action.find(".//BuildableProductRunnable/BuildableReference") is None:
            errors.append(f"{tag}: LaunchAction has no BuildableProductRunnable/BuildableReference")

        # The scheme file name should match a target name (Xcode's own convention).
        if scheme_path.stem not in name_to_id:
            errors.append(
                f"{tag}: scheme file name {scheme_path.stem!r} does not match any target name "
                f"({sorted(name_to_id)})"
            )

    return errors


def main(argv: list[str]) -> int:
    default = Path(__file__).resolve().parent.parent / "Baseline.xcodeproj"
    xcodeproj = Path(argv[1]).resolve() if len(argv) > 1 else default
    if not xcodeproj.is_dir():
        print(f"FAIL validate_scheme: no such .xcodeproj: {xcodeproj}")
        return 1
    errors = validate(xcodeproj)
    if errors:
        print(f"FAIL validate_scheme ({len(errors)} problem(s)) in {xcodeproj}:")
        for e in errors:
            print(f"  - {e}")
        return 1
    print(f"PASS validate_scheme: {xcodeproj}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
