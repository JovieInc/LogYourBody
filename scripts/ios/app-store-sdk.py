"""Select the pinned Xcode, and refuse an IPA built with an outdated iPhoneOS SDK (ITMS-90725).

The upload check reads the SDK from the exported app itself, not from the runner or workflow label.
The floor is the newest SDK Apple has announced, from the day it is announced: Apple
warns on every upload until then. JovieInc/Jovie applies the same rule (JOV-13089).
"""

import argparse
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
MINIMUM_SDK = 27
SOURCE = "https://developer.apple.com/news/?id=k1mtkt1k"


def check_sdk(sdk):
    match = re.fullmatch(r"iphoneos([1-9][0-9]*)(?:\.[0-9]+){0,2}", sdk or "")
    if not match:
        raise ValueError(f"Expected an iPhoneOS device SDK, got {sdk!r}")
    if int(match[1]) < MINIMUM_SDK:
        raise ValueError(f"{sdk} is below iOS {MINIMUM_SDK}. Rebuild with the iOS {MINIMUM_SDK} SDK or later. {SOURCE}")
    print(f"App Store SDK check passed: {sdk}")


def command(*args, env=None):
    return subprocess.check_output(args, env=env, text=True).strip()


def select_xcode():
    version = (ROOT / ".xcode-version").read_text().strip()
    if not re.fullmatch(r"[1-9][0-9]*\.[0-9]+(?:\.[0-9]+)?", version):
        raise ValueError("Expected an exact Xcode version in .xcode-version")
    developer = Path(f"/Applications/Xcode_{version}.app/Contents/Developer")
    if not developer.is_dir() and os.environ.get("RUNNER_ENVIRONMENT") == "self-hosted":
        env = {key: value for key, value in os.environ.items() if key != "DEVELOPER_DIR"}
        developer = Path(command("xcode-select", "-p", env=env))
    if not developer.is_dir():
        raise ValueError(f"Install Xcode {version}; developer directory is missing: {developer}")

    env = {**os.environ, "DEVELOPER_DIR": str(developer)}
    installed = command("xcodebuild", "-version", env=env).splitlines()
    if not installed or installed[0] != f"Xcode {version}":
        raise ValueError(f"Install or select Xcode {version}; {developer} reported {installed!r}")
    print("\n".join(installed))
    sdk = command("xcrun", "--sdk", "iphoneos", "--show-sdk-version", env=env)
    check_sdk(f"iphoneos{sdk}")
    if sdk.split(".")[0] != version.split(".")[0]:
        raise ValueError(f"Xcode {version} selected unexpected device SDK iphoneos{sdk}")
    with Path(os.environ["GITHUB_ENV"]).open("a") as output:
        output.write(f"DEVELOPER_DIR={developer}\n")


def read_ipa_sdk(path):
    with ZipFile(path) as ipa:
        plists = [
            entry for entry in ipa.infolist()
            if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", entry.filename)
        ]
        if len(plists) != 1:
            raise ValueError(f"Expected one top-level app Info.plist in the IPA; found {len(plists)}")
        if plists[0].file_size > 1024 * 1024:
            raise ValueError("IPA Info.plist exceeds 1 MiB")
        metadata = plistlib.loads(ipa.read(plists[0]))
    sdk = metadata.get("DTSDKName") if isinstance(metadata, dict) else None
    if not isinstance(sdk, str):
        raise ValueError("IPA Info.plist is missing DTSDKName")
    return sdk


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("setup")
    commands.add_parser("ipa").add_argument("path", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "setup":
            select_xcode()
        else:
            check_sdk(read_ipa_sdk(args.path))
    except Exception as error:  # Anything unreadable must stop the upload.
        message = str(error).replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
        print(f"::error title=ITMS-90725::{message}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
