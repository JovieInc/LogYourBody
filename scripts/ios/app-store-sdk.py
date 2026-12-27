"""Refuse to send Apple an IPA built with an outdated iPhoneOS SDK (ITMS-90725).

Reads the SDK from the exported app itself, not from the runner or workflow label.
The floor is the newest SDK Apple has announced, from the day it is announced: Apple
warns on every upload until then. JovieInc/Jovie applies the same rule (JOV-13089).
"""

import argparse
from pathlib import Path
import plistlib
import re
import sys
from zipfile import ZipFile

MINIMUM_SDK = 27
SOURCE = "https://developer.apple.com/news/?id=k1mtkt1k"


def check_sdk(sdk):
    match = re.fullmatch(r"iphoneos([1-9][0-9]*)(?:\.[0-9]+){0,2}", sdk or "")
    if not match:
        raise ValueError(f"Expected an iPhoneOS device SDK, got {sdk!r}")
    if int(match[1]) < MINIMUM_SDK:
        raise ValueError(f"{sdk} is below iOS {MINIMUM_SDK}. Rebuild with the iOS {MINIMUM_SDK} SDK or later. {SOURCE}")
    print(f"App Store SDK check passed: {sdk}")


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
    commands.add_parser("ipa").add_argument("path", type=Path)
    args = parser.parse_args()
    try:
        check_sdk(read_ipa_sdk(args.path))
    except Exception as error:  # Anything unreadable must stop the upload.
        message = str(error).replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
        print(f"::error title=ITMS-90725::{message}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
