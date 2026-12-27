#!/usr/bin/env python3
"""Copy only app pictures out of a downloaded capture artifact.

The artifact was made by code on a capture/** branch, so it is read as data:
flat PNG files with an expected name, a PNG signature and a size cap are kept.
Links, folders and everything else are left behind. Nothing in it is run.
"""

import re
import shutil
import sys
from pathlib import Path

PICTURE = re.compile(r"(?:iphone|ipad)-[0-9.]{1,4}-[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*\.png")
BRANCH = re.compile(r"capture/([a-z0-9]+(?:-[a-z0-9]+)*)")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
MAX_BYTES = 8 * 1024 * 1024
MAX_PICTURES = 60


def picture_branch(capture_branch: str) -> str:
    """capture/lyb-1-plans shows its pictures on pr-visual-lyb-1-plans."""
    match = BRANCH.fullmatch(capture_branch)
    if not match or len(capture_branch) > 80:
        raise ValueError("Expected a branch like capture/lyb-123-plans")
    return f"pr-visual-{match.group(1)}"


def take(source: Path, target: Path) -> list[str]:
    target.mkdir(parents=True, exist_ok=True)
    kept: list[str] = []
    for path in sorted(source.iterdir()):
        if len(kept) == MAX_PICTURES:
            break
        if path.is_symlink() or not path.is_file() or not PICTURE.fullmatch(path.name):
            continue
        if path.stat().st_size > MAX_BYTES:
            continue
        with path.open("rb") as picture:
            if picture.read(len(PNG_SIGNATURE)) != PNG_SIGNATURE:
                continue
        shutil.copyfile(path, target / path.name)
        kept.append(path.name)
    return kept


def main(arguments: list[str]) -> int:
    if len(arguments) == 2 and arguments[0] == "branch":
        print(picture_branch(arguments[1]))
        return 0
    if len(arguments) == 3 and arguments[0] == "take":
        print("\n".join(take(Path(arguments[1]), Path(arguments[2]))))
        return 0
    print("usage: take_capture_pictures.py branch <name> | take <from> <to>", file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
