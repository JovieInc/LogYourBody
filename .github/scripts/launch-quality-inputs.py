#!/usr/bin/env python3
"""Print the launch-quality source and selected macOS toolchain fingerprint."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys


TREE_INPUTS = (
    "apps/ios",
    "scripts/ios",
    ".github/actions/setup-ios-build",
    ".github/actions/setup-ruby-bundler",
)
FILE_INPUTS = (
    ".gitattributes",
    ".xcode-version",
    ".github/workflows/ci.yml",
    ".github/workflows/ios-quality.yml",
    ".github/workflows/ios-post-merge-quality.yml",
    ".github/workflows/ios-launch-quality-canary.yml",
    ".github/workflows/mac-lane-route.yml",
    ".github/workflows/mac-lane.yml",
    ".github/scripts/launch-quality-inputs.py",
    ".github/scripts/launch-quality-receipt.py",
    ".github/scripts/detect-changes.sh",
    ".github/scripts/mac-lane.sh",
    "scripts/download-release-asset.sh",
)
REQUIRED_PATHS = FILE_INPUTS + (
    "apps/ios/Gemfile",
    "apps/ios/Gemfile.lock",
    "apps/ios/LogYourBody.xcodeproj/project.pbxproj",
    "apps/ios/LogYourBody.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved",
    "apps/ios/LogYourBody.xcodeproj/xcshareddata/xcschemes/LogYourBody.xcscheme",
    "scripts/ios/launch-quality-audit.sh",
    "scripts/ios/native-coverage-baseline.json",
    ".github/actions/setup-ios-build/action.yml",
    ".github/actions/setup-ruby-bundler/action.yml",
)
BASELINE_PATH = "scripts/ios/native-coverage-baseline.json"


def run(root: Path, *args: str) -> bytes:
    return subprocess.check_output(args, cwd=root, stderr=subprocess.PIPE, timeout=30)


def tree_entries(root: Path) -> dict[str, str]:
    output = run(root, "git", "ls-tree", "-r", "-z", "HEAD", "--", *TREE_INPUTS, *FILE_INPUTS)
    entries: dict[str, str] = {}
    for row in output.split(b"\0"):
        if not row:
            continue
        header, raw_path = row.split(b"\t", 1)
        mode, kind, _ = header.decode("ascii").split()
        if kind != "blob" or mode not in {"100644", "100755"}:
            raise ValueError("declared input is not a regular file")
        entries[os.fsdecode(raw_path)] = mode
    return entries


def check_clean(root: Path) -> None:
    status = run(
        root, "git", "status", "--porcelain=v1", "-z", "--untracked-files=all",
        "--ignored=matching", "--", *TREE_INPUTS, *FILE_INPUTS,
    )
    if status:
        raise ValueError("declared launch-quality inputs are dirty")


def revision(root: Path, ref: str) -> str:
    value = run(root, "git", "rev-parse", "--verify", ref + "^{commit}").decode().strip()
    if not re.fullmatch(r"[0-9a-f]{40}", value):
        raise ValueError(f"invalid launch-quality comparison revision: {ref}")
    return value


def comparison_baseline(root: Path, head: str) -> bytes:
    event_base = os.environ.get("BASE_SHA", "")
    if event_base:
        if not re.fullmatch(r"[0-9a-f]{40}", event_base):
            raise ValueError("BASE_SHA must be an exact 40-character commit")
        base = revision(root, event_base)
        if base != event_base:
            raise ValueError("BASE_SHA is not an exact commit")
    else:
        canonical = revision(root, "refs/remotes/origin/main")
        base = revision(root, canonical + "^") if head == canonical else canonical
    row = run(root, "git", "ls-tree", "-z", base, "--", BASELINE_PATH)
    if not row:
        raise ValueError("comparison coverage baseline is missing")
    header, path = row.rstrip(b"\0").split(b"\t", 1)
    mode, kind, oid = header.decode("ascii").split()
    if os.fsdecode(path) != BASELINE_PATH or kind != "blob":
        raise ValueError("comparison coverage baseline is not a regular blob")
    return run(root, "git", "cat-file", "blob", oid)


def simulator_rank(name: str) -> int:
    if name == "iPhone 16":
        return 0
    return next((rank for rank, model in enumerate(("iPhone 16", "iPhone 17", "iPhone 15"), 1)
                 if model in name), 4)


def xcode_facts(root: Path, probe=run) -> dict[str, object]:
    xcode = probe(root, "xcodebuild", "-version").decode().strip()
    if not re.search(r"(?m)^Build version \S+$", xcode):
        raise ValueError("xcodebuild -version did not report a build identifier")
    sw_version = probe(root, "sw_vers", "-productVersion").decode().strip()
    sw_build = probe(root, "sw_vers", "-buildVersion").decode().strip()
    if not sw_version or not sw_build:
        raise ValueError("sw_vers did not report macOS version and build")
    simctl = json.loads(probe(root, "xcrun", "simctl", "list", "--json"))
    runtimes = {}
    for item in simctl["runtimes"]:
        identifier = item["identifier"]
        if item.get("isAvailable") is True and identifier.startswith("com.apple.CoreSimulator.SimRuntime.iOS-"):
            version, build = item["version"], item.get("buildversion") or item.get("buildVersion")
            if not re.fullmatch(r"\d+(?:\.\d+)*", version) or not isinstance(build, str) or not build.strip():
                raise ValueError("available iOS simulator runtime lacks an exact version or build")
            runtimes[identifier] = (version, build)
    device_types = sorted({
        item["identifier"]
        for item in simctl.get("devicetypes", simctl.get("deviceTypes", []))
        if isinstance(item, dict)
        and item.get("isAvailable", True) is True
        and isinstance(item.get("identifier"), str)
        and item["identifier"].startswith(
            (
                "com.apple.CoreSimulator.SimDeviceType.iPhone-",
                "com.apple.CoreSimulator.SimDeviceType.iPad-",
            )
        )
    })
    devices = []
    for runtime, (version, _) in runtimes.items():
        for item in simctl["devices"].get(runtime, []):
            name = item["name"]
            if item.get("isAvailable") is not True or not name.startswith("iPhone"):
                continue
            device_type, udid, state = item["deviceTypeIdentifier"], item["udid"], item["state"]
            if device_type not in device_types or not udid or not state:
                raise ValueError("available iPhone simulator lacks an exact identity")
            identity = (runtime, name, device_type)
            order = (simulator_rank(name), tuple(map(int, version.split("."))), state != "Booted", udid)
            devices.append((order, identity))
    if not runtimes or not device_types or not devices:
        raise ValueError("simctl did not report a reusable iPhone destination; running the full audit")
    return {
        "xcode": xcode,
        "macOS": {"version": sw_version, "build": sw_build},
        "iOSSimulator": {"runtimes": runtimes, "deviceTypes": device_types,
                         "devices": sorted({identity for _, identity in devices}),
                         "destination": min(devices)[1]},
    }


def frame(hasher, value: bytes) -> None:
    hasher.update(len(value).to_bytes(8, "big"))
    hasher.update(value)


def fingerprint(root: Path, probe=run) -> str:
    root = root.resolve()
    check_clean(root)
    head = revision(root, "HEAD")
    entries = tree_entries(root)
    missing = sorted(set(REQUIRED_PATHS) - entries.keys())
    if missing:
        raise ValueError("required launch-quality inputs missing: " + ", ".join(missing))
    baseline = comparison_baseline(root, head)
    facts = xcode_facts(root, probe)
    hasher = hashlib.sha256()
    frame(hasher, b"jovie-launch-quality-inputs-v1")
    for path, mode in sorted(entries.items()):
        frame(hasher, os.fsencode(path))
        frame(hasher, mode.encode("ascii"))
        with (root / path).open("rb") as source:
            frame(hasher, hashlib.file_digest(source, "sha256").digest())
    frame(hasher, baseline)
    frame(hasher, json.dumps(facts, sort_keys=True, separators=(",", ":")).encode())
    return hasher.hexdigest()


def main() -> int:
    try:
        print(fingerprint(Path.cwd()))
        return 0
    except (OSError, subprocess.SubprocessError, ValueError, LookupError, AttributeError, TypeError) as error:
        print(f"launch-quality inputs: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
