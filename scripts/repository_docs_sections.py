import difflib
import re
from pathlib import Path
import repository_docs
from json_union import _unmerged_texts


def merge_sections(root, name):
    """Propose an additive documentation merge from immutable index stages; never write."""
    root = Path(root).resolve()
    repository_docs.local(root, name)
    if not name.startswith("docs/") or not name.endswith(".md"):
        raise ValueError("section merging requires a docs/*.md path")

    base, ours, theirs = _unmerged_texts(root, name, "section merging")
    # Independent paragraph insertions retain their common-base positions.
    original = base.splitlines(keepends=True)
    insertions = []
    for source in (ours, theirs):
        incoming = source.splitlines(keepends=True)
        edits = {}
        for tag, start, _, first, last in difflib.SequenceMatcher(
            None, original, incoming, autojunk=False,
        ).get_opcodes():
            if tag == "equal":
                continue
            block = "".join(incoming[first:last])
            if block.startswith("\n") and start < len(original) and original[start] == "\n":
                start += 1
                block = block[1:] + "\n"
            prefix = "".join(original[:start])
            if (tag != "insert" or not block.endswith("\n\n")
                    or (start and original[start - 1].strip())
                    or re.search(r"(?m)^(?:#|`{3,}|~{3,})", block)
                    or len(re.findall(r"(?m)^(?:`{3,}|~{3,})", prefix)) % 2):
                break
            edits[start] = block
        else:
            insertions.append(edits)
            continue
        break
    if len(insertions) == 2 and any(insertions):
        left, right = insertions
        return "".join(
            left.get(index, "")
            + (right.get(index, "") if right.get(index) != left.get(index) else "")
            + (original[index] if index < len(original) else "")
            for index in range(len(original) + 1)
        )
    headings = lambda source: [
        " ".join(title.split()).casefold()
        for title in re.findall(r"(?m)^#{1,6} +(.+?) *#*\s*$", source)
    ]
    known = set(headings(base) + headings(ours))
    original, incoming = base.splitlines(keepends=True), theirs.splitlines(keepends=True)
    additions = []
    for tag, start, _, first, last in difflib.SequenceMatcher(
        None, original, incoming, autojunk=False,
    ).get_opcodes():
        if tag == "equal":
            continue
        if tag != "insert":
            raise ValueError("incoming documentation must only add standalone sections")
        block = "".join(incoming[first:last]).strip("\n")
        prefix = "".join(original[:start])
        if (not block.startswith("## ") or re.search(r"(?m)^# ", block)
                or len(re.findall(r"(?m)^(?:`{3,}|~{3,})", prefix)) % 2):
            raise ValueError("incoming additions must start with a standalone level-two section")
        for title in headings(block):
            if title in known:
                raise ValueError("incoming section heading already exists: " + title)
            known.add(title)
        additions.append(block)
    if not additions:
        raise ValueError("no incoming sections to merge")
    return ours.rstrip("\n") + "\n\n" + "\n\n".join(additions) + "\n"
