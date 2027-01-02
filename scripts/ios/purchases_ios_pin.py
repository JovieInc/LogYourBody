"""Refuse a purchases-ios pin that cannot compile on the pinned Xcode 27 toolchain.

5.47.0 fails Swift 6.4's initializer rules. 5.78.0 is the first release with that
fix, but its unused RevenueCatUI target redeclares localizedPricePerPeriod and
breaks Launch Quality. Link only products the app imports.
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "apps/ios/LogYourBody.xcodeproj/project.pbxproj"
LOCK = ROOT / "apps/ios/LogYourBody.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
APP_SWIFT = ROOT / "apps/ios"
MINIMUM = (5, 78, 0)
BROKEN_UI = {(5, 78, 0)}


def parse_version(value: str) -> tuple[int, ...]:
    match = re.fullmatch(r"([0-9]+(?:\.[0-9]+){0,3})", value or "")
    if not match:
        raise ValueError(f"Expected a purchases-ios version, got {value!r}")
    parts = tuple(int(part) for part in match[1].split("."))
    return parts + (0,) * (3 - len(parts))


def lock_version(text: str) -> str:
    document = json.loads(text)
    pins = [pin for pin in document.get("pins", []) if pin.get("identity") == "purchases-ios"]
    if len(pins) != 1:
        raise ValueError(f"Expected one purchases-ios pin, found {len(pins)}")
    version = pins[0].get("state", {}).get("version")
    if not isinstance(version, str):
        raise ValueError("Package.resolved is missing purchases-ios version")
    return version


def project_minimum(text: str) -> str:
    match = re.search(
        r'repositoryURL = "https://github.com/RevenueCat/purchases-ios";\s*'
        r"requirement = \{\s*kind = upToNextMajorVersion;\s*minimumVersion = ([0-9.]+);",
        text,
    )
    if not match:
        raise ValueError("project.pbxproj is missing the purchases-ios minimumVersion")
    return match[1]


def linked_products(text: str) -> set[str]:
    return set(re.findall(r"productName = (RevenueCat(?:UI)?);", text))


def imported_modules(root: Path) -> set[str]:
    found: set[str] = set()
    for path in root.rglob("*.swift"):
        if "Vendor" in path.parts or path.name.endswith(".generated.swift"):
            continue
        text = path.read_text(encoding="utf-8")
        if re.search(r"^import RevenueCatUI\b", text, re.M):
            found.add("RevenueCatUI")
        if re.search(r"^import RevenueCat\b", text, re.M):
            found.add("RevenueCat")
    return found


def check(lock_text: str, project_text: str, imported: set[str]) -> list[str]:
    errors: list[str] = []
    lock = parse_version(lock_version(lock_text))
    minimum = parse_version(project_minimum(project_text))
    if lock < MINIMUM:
        errors.append(
            f"purchases-ios {lock_version(lock_text)} is below {'.'.join(map(str, MINIMUM))}, "
            "which is the first release that compiles under Swift 6.4"
        )
    if minimum < MINIMUM:
        errors.append(
            f"purchases-ios minimumVersion {project_minimum(project_text)} is below "
            f"{'.'.join(map(str, MINIMUM))}"
        )
    products = linked_products(project_text)
    if "RevenueCat" not in products:
        errors.append("LogYourBody must link the RevenueCat product")
    if "RevenueCatUI" in products and "RevenueCatUI" not in imported:
        errors.append("RevenueCatUI is linked but never imported; compiling it is not required")
    if "RevenueCatUI" in products and lock in BROKEN_UI:
        errors.append(
            f"purchases-ios {lock_version(lock_text)} RevenueCatUI redeclares localizedPricePerPeriod "
            "under Swift 6.4; unlink RevenueCatUI or pin a later SDK"
        )
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    errors = check(LOCK.read_text(), PROJECT.read_text(), imported_modules(APP_SWIFT))
    for error in errors:
        print(f"::error title=purchases-ios::{error}")
    if errors:
        return 1
    print(
        f"purchases-ios pin ok: {lock_version(LOCK.read_text())} "
        f"(minimum {project_minimum(PROJECT.read_text())})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
