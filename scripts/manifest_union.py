#!/usr/bin/env python3
"""Union additive shared-lib test wiring and resolve correction ledgers during a merge.

The repository-docs resolver keeps this sibling so it stays within the company
500-line ratchet. Unchanged manifest bytes are copied from the branch; only
added test-script tokens and turbo strings are inserted.
"""
import json
import re
import subprocess
from collections import Counter
from contextlib import contextmanager
from pathlib import Path

import repository_docs
from dependency_lockfile_repair import dependency_install_command
from json_union import _skip, _parse_json_node
from audit_registration_union import _resolve_registration

LAUNCH_BINDINGS = "scripts/fixtures/lyb-launch-route-bindings.json"
LAUNCH_MANIFEST = "scripts/fixtures/lyb-launch-route-manifest.json"
MANIFESTS = (
    "packages/shared-lib/package.json",
    "packages/shared-lib/turbo.json",
    LAUNCH_BINDINGS,
)
# Additive launch-audit sibling registrations keep every parent export.
AUDIT_REGISTRATIONS = (
    "scripts/ios/launch-ui-regression-audit.py",
    "scripts/ios/test_launch_ui_regression_audit.py",
    "packages/shared-lib/src/launch-ui-regression-audit.test.ts",
)
# The correction ledger has its own resolver and must not deadlock manifest union.
LEDGER = "packages/shared-lib/corrections.json"
# A conflicted diagnostic project pin stays for the reviewed digest resolver.
DIAGNOSTIC_PIN_WORKFLOW = ".github/workflows/ios-ui-diagnostics.yml"
UNION_REFUSAL = "additive manifest union keeps every parent test input"


def parse_json_spans(text):
    if "\r" in text or re.search(r"(?m)^(?:<{2,}|\|{2,}|={2,}|>{2,})(?: |\r?$)", text):
        raise ValueError(UNION_REFUSAL + ": parent is not clean manifest text")
    node = _parse_json_node(text, 0)
    if _skip(text, node[3]) != len(text):
        raise ValueError("manifest union expected one JSON value")
    return node


def node_value(node):
    if node[0] in {"str", "lit"}:
        return node[1]
    if node[0] == "arr":
        return [node_value(item) for item in node[1]]
    return {key: node_value(value) for key, value in node[1]}


def _subsequence(needle, haystack):
    position = 0
    for item in haystack:
        if position < len(needle) and item == needle[position]:
            position += 1
    return position == len(needle)


def _union_strings_exact(base, ours, theirs):
    # Preserved repeated inputs, such as a workflow listed twice, stay in branch order.
    for sequence in (ours, theirs):
        if not _subsequence(base, sequence):
            raise ValueError(UNION_REFUSAL)
    result = list(ours)
    index = {item: position for position, item in enumerate(result)}
    previous = None
    for item in theirs:
        if item in index:
            previous = item
            continue
        insert_at = 0 if previous is None else index[previous] + 1
        result.insert(insert_at, item)
        index = {value: position for position, value in enumerate(result)}
        previous = item
    if set(result) != set(ours) | set(theirs):
        raise ValueError(UNION_REFUSAL)
    return result


def union_strings(base, ours, theirs):
    try:
        return _union_strings_exact(base, ours, theirs)
    except ValueError:
        # A parent may replace enumerated inputs with one new glob that matches them.
        globs = [
            token for token in (*ours, *theirs)
            if token not in base and _replacement_glob(token)
        ]
        covered = [
            item for item in (*base, *ours, *theirs)
            if any(_covered_by_glob(glob, item) for glob in globs)
        ]
        if not globs or not covered:
            raise ValueError(UNION_REFUSAL) from None
        return _union_strings_exact(
            *[_strip_replaced(list(sequence), globs) for sequence in (base, ours, theirs)]
        )


def union_json(base, ours, theirs, path=(), union_arrays=False):
    if path == ("scripts", "test"):
        if not all(isinstance(value, str) for value in (base, ours, theirs)):
            raise ValueError(UNION_REFUSAL)
        return " ".join(union_strings(base.split(), ours.split(), theirs.split()))
    if isinstance(base, dict):
        if (
            not isinstance(ours, dict) or not isinstance(theirs, dict)
            or list(base) != list(ours) or list(base) != list(theirs)
        ):
            raise ValueError(UNION_REFUSAL + ": keys changed")
        return {
            key: union_json(base[key], ours[key], theirs[key], path + (key,), union_arrays)
            for key in ours
        }
    if isinstance(base, list) and union_arrays and all(
        isinstance(item, str) for item in (*base, *ours, *theirs)
    ):
        return union_strings(base, ours, theirs)
    if base == ours == theirs:
        return ours
    raise ValueError(UNION_REFUSAL + ": changed " + ".".join(path))


def _rebuild_array(text, node, values):
    _kind, items, start, end = node
    if not items:
        raise ValueError(UNION_REFUSAL + ": empty array")
    encoded = {item[1]: text[item[2]:item[3]] for item in items}
    pieces = [encoded.get(value, json.dumps(value)) for value in values]
    if "\n" not in text[start + 1:end - 1]:
        return "[" + ", ".join(pieces) + "]"
    line_start = text.rfind("\n", 0, items[-1][2]) + 1
    indent = text[line_start:items[-1][2]]
    close_indent = text[text.rfind("\n", 0, end - 1) + 1:end - 1]
    return "[" + "\n" + ",\n".join(indent + piece for piece in pieces) + "\n" + close_indent + "]"


def render_updated(text, node, updated):
    replacements = []

    def walk(current, value):
        if node_value(current) == value:
            return
        if current[0] == "arr" and all(item[0] == "str" for item in current[1]):
            replacements.append((current[2], current[3], _rebuild_array(text, current, value)))
            return
        if current[0] == "str":
            replacements.append((current[2], current[3], json.dumps(value)))
            return
        if current[0] == "obj":
            for key, child in current[1]:
                walk(child, value[key])
            return
        raise ValueError(UNION_REFUSAL + ": cannot render this change")

    walk(node, updated)
    for start, end, replacement in sorted(replacements, reverse=True):
        text = text[:start] + replacement + text[end:]
    return text if text.endswith("\n") else text + "\n"


def _stage_texts(root, name):
    listed = subprocess.run(
        ["git", "ls-files", "--unmerged", "-z", "--", name],
        cwd=root, check=True, capture_output=True,
    ).stdout.decode().strip("\0").split("\0")
    stages = [row.split("\t", 1)[0].split() for row in listed if row]
    if len(stages) != 3 or {row[2] for row in stages if len(row) == 3} != {"1", "2", "3"}:
        raise ValueError("manifest union requires all three unmerged stages")
    if any(row[0] not in {"100644", "100755"} for row in stages):
        raise ValueError("manifest union requires regular files")
    texts = []
    for stage in ("1", "2", "3"):
        shown = subprocess.run(
            ["git", "show", f":{stage}:{name}"], cwd=root, check=True, capture_output=True,
        ).stdout
        try:
            texts.append(shown.decode())
        except UnicodeDecodeError as exc:
            raise ValueError(UNION_REFUSAL + ": manifest is not text") from exc
    return texts


def apply_manifest_union(root):
    root = Path(root).resolve()
    subprocess.run(
        ["git", "rev-parse", "--verify", "MERGE_HEAD"],
        cwd=root, check=True, capture_output=True,
    )
    output = json.loads(repository_docs.local(root, "repository-docs.json").read_text())["output"]
    conflicts = {
        name for name in subprocess.run(
            ["git", "diff", "--name-only", "--diff-filter=U", "-z"],
            cwd=root, check=True, capture_output=True,
        ).stdout.decode().split("\0") if name
    }
    planned = []
    for name in AUDIT_REGISTRATIONS:
        if name in conflicts:
            planned.append((name, _resolve_registration(root, name)))
    unrelated = sorted(conflicts - {output, *MANIFESTS, LEDGER, *AUDIT_REGISTRATIONS, DIAGNOSTIC_PIN_WORKFLOW, LAUNCH_MANIFEST})
    if unrelated:
        raise ValueError("manifest union refuses unrelated conflicts: " + ", ".join(unrelated))
    for name in MANIFESTS:
        if name not in conflicts:
            continue
        base_text, ours_text, theirs_text = _stage_texts(root, name)
        ours_node = parse_json_spans(ours_text)
        merged = union_json(
            node_value(parse_json_spans(base_text)),
            node_value(ours_node),
            node_value(parse_json_spans(theirs_text)),
            # Launch bindings retain every parent XCTest selector, just like test inputs.
            union_arrays=name.endswith("turbo.json") or name == LAUNCH_BINDINGS,
        )
        rendered = render_updated(ours_text, ours_node, merged)
        if json.loads(rendered) != merged:
            raise ValueError(UNION_REFUSAL + ": rendered JSON drifted")
        planned.append((name, rendered))
    originals = {
        repository_docs.local(root, name): repository_docs.local(root, name).read_bytes()
        for name, _rendered in planned
    }
    try:
        for name, rendered in planned:
            repository_docs.local(root, name).write_text(rendered)
        if planned:
            subprocess.run(
                ["git", "add", "--", *[name for name, _rendered in planned]],
                cwd=root, check=True,
            )
    except (OSError, subprocess.CalledProcessError):
        for path, original in originals.items():
            path.write_bytes(original)
        raise


def _blob(root, spec):
    shown = subprocess.run(["git", "show", spec], cwd=root, capture_output=True)
    if shown.returncode:
        return None
    try:
        return shown.stdout.decode()
    except UnicodeDecodeError as exc:
        raise ValueError(UNION_REFUSAL + ": manifest is not text") from exc


def _replacement_glob(token):
    if token.count("*") != 1 or any(char in token for char in "?[]"):
        return None
    prefix, suffix = token.split("*", 1)
    if not prefix or not suffix:
        return None
    return prefix, suffix


def _covered_by_glob(token, item):
    # A new glob does not cover itself or another pattern.
    if item == token or "*" in item or "?" in item:
        return False
    parts = _replacement_glob(token)
    if parts is None:
        return False
    prefix, suffix = parts
    return item.startswith(prefix) and item.endswith(suffix) and len(item) >= len(prefix) + len(suffix)


def _strip_replaced(sequence, globs):
    return [item for item in sequence if not any(_covered_by_glob(glob, item) for glob in globs)]


def _matches_union(expected, ours, theirs, merged):
    return (
        Counter(merged) == Counter(expected)
        and _subsequence(ours, merged)
        and _subsequence(theirs, merged)
    )


def _require_parent_inputs(base, ours, theirs, merged, path):
    location = ".".join(path) or "manifest"
    base, ours, theirs, merged = list(base), list(ours), list(theirs), list(merged)
    try:
        expected = _union_strings_exact(base, ours, theirs)
    except ValueError:
        # A parent may replace enumerated inputs with one new glob that matches them.
        globs = [
            token for token in ours + theirs
            if token not in base and token in merged and _replacement_glob(token)
        ]
        if not globs:
            raise ValueError(UNION_REFUSAL + ": auto-merged " + location) from None
        stripped = [_strip_replaced(seq, globs) for seq in (base, ours, theirs, merged)]
        try:
            expected = _union_strings_exact(*stripped[:3])
        except ValueError:
            raise ValueError(UNION_REFUSAL + ": auto-merged " + location) from None
        if not _matches_union(expected, *stripped[1:]):
            raise ValueError(UNION_REFUSAL + ": auto-merged " + location)
        return
    if not _matches_union(expected, ours, theirs, merged):
        raise ValueError(UNION_REFUSAL + ": auto-merged " + location)


def _preserved(base, ours, theirs, merged, path):
    if path == ("scripts", "test") and all(
        isinstance(value, str) for value in (base, ours, theirs, merged)
    ):
        if ours != base and theirs != base:
            _require_parent_inputs(
                base.split(), ours.split(), theirs.split(), merged.split(), path,
            )
        return
    if all(isinstance(value, list) for value in (base, ours, theirs, merged)) and all(
        isinstance(item, str) for item in (*base, *ours, *theirs, *merged)
    ):
        if ours != base and theirs != base:
            _require_parent_inputs(base, ours, theirs, merged, path)
        return
    if all(isinstance(value, dict) for value in (base, ours, theirs, merged)):
        for key in set(base) & set(ours) & set(theirs) & set(merged):
            _preserved(base[key], ours[key], theirs[key], merged[key], path + (str(key),))


def read_verified_react_lockfile(path):
    lockfile = path.read_bytes()
    # A dependency repair must keep React and its DOM renderer on the same version.
    snapshots = re.findall(
        r"""(?m)^ {2}(?P<quote>['"]?)react-dom@([^\s(]+)\(react@([^\s)]+)\)"""
        r"(?P=quote):[ \t]*(?:\{\})?[ \t]*\r?$",
        lockfile.decode(),
    )
    for _, renderer, react in snapshots:
        if renderer != react:
            raise ValueError(f"react-dom@{renderer} requires matching react, got {react}")
    versions = sorted({react for _, _, react in snapshots})
    if len(versions) > 1:
        raise ValueError("multiple React runtime versions: " + ", ".join(versions))

    return lockfile

def run_dependency_lockfile_install(root, mode, **options):
    """Permit lockfile changes only during the explicit non-frozen install."""
    lockfile = repository_docs.local(root, "pnpm-lock.yaml")
    frozen_bytes = lockfile.read_bytes() if "--frozen-lockfile" in mode else None
    completed = subprocess.run(
        dependency_install_command(root, mode),
        cwd=root, **options,
    )
    if frozen_bytes is not None:
        after = lockfile.read_bytes() if lockfile.exists() else None
        if after != frozen_bytes:
            raise ValueError(
                "dependency inputs changed during verification: frozen verification changed pnpm-lock.yaml"
            )
    return completed


def dependency_verification_drift(root, inputs, verified_index, include_lockfile):
    """Compare filtered worktree hashes so assume-unchanged bits cannot hide lockfile edits."""
    root = str(Path(root).resolve())
    stage = subprocess.run(
        ["git", "ls-files", "--stage", "-z"],
        cwd=root, check=True, capture_output=True,
    ).stdout
    if stage != verified_index:
        return True
    listed = subprocess.run(
        ["git", "ls-files", "--stage", "-z", "--", *inputs],
        cwd=root, check=True, capture_output=True,
    ).stdout
    for entry in listed.split(b"\0"):
        if not entry:
            continue
        meta, name = entry.split(b"\t", 1)
        if name == b"pnpm-lock.yaml" and not include_lockfile:
            continue
        index_hash = meta.split(b" ")[1]
        hashed = subprocess.run(
            ["git", "hash-object", f"--path={name.decode()}", "--", name.decode()],
            cwd=root, capture_output=True,
        )
        if hashed.returncode or hashed.stdout.split()[:1] != [index_hash]:
            return True
    return False


def assert_auto_merged_parent_inputs(root):
    """An auto-merged manifest must keep every parent test input."""
    root = Path(root).resolve()
    if subprocess.run(
        ["git", "rev-parse", "--verify", "MERGE_HEAD"], cwd=root, capture_output=True,
    ).returncode:
        return
    base_rev = subprocess.run(
        ["git", "merge-base", "HEAD", "MERGE_HEAD"],
        cwd=root, check=True, capture_output=True, text=True,
    ).stdout.strip()
    for name in MANIFESTS:
        unmerged = subprocess.run(
            ["git", "ls-files", "--unmerged", "--", name],
            cwd=root, check=True, capture_output=True, text=True,
        ).stdout
        if unmerged.strip():
            raise ValueError("manifest union requires resolved stages before projection rebuild: " + name)
        ours, theirs, base, merged = (
            _blob(root, spec) for spec in (f"HEAD:{name}", f"MERGE_HEAD:{name}", f"{base_rev}:{name}", f":{name}")
        )
        if None in (ours, theirs, base, merged) or ours == base or theirs == base or ours == theirs:
            continue
        if name == LAUNCH_BINDINGS and any(set(json.loads(parent)) - set(json.loads(merged)) for parent in (ours, theirs)):
            raise ValueError(UNION_REFUSAL + ": auto-merged launch path missing")
        _preserved(
            node_value(parse_json_spans(base)),
            node_value(parse_json_spans(ours)),
            node_value(parse_json_spans(theirs)),
            node_value(parse_json_spans(merged)),
            (),
        )


def projection_is_unmerged(root, output):
    result = subprocess.run(
        ["git", "ls-files", "--unmerged", "--", output],
        cwd=root, check=True, capture_output=True, text=True,
    )
    return bool(result.stdout.strip())


@contextmanager
def restore_dependency_artifacts_on_failure(root, output):
    paths = [repository_docs.local(root, name) for name in ("pnpm-lock.yaml", output)]
    originals = {path: path.read_bytes() if path.exists() else None for path in paths}
    try:
        yield
    except (ValueError, OSError, subprocess.CalledProcessError):
        # Failed dependency repairs restore both artifacts, including staging failures.
        for path, original in originals.items():
            if original is None:
                path.unlink(missing_ok=True)
            else:
                path.write_bytes(original)
        raise


def merge_ledger(root, resolve_staged, staged_bytes, git_bytes):
    """Refresh the staged projection before the parent-preserving ledger resolver."""
    root = Path(root).resolve()
    git_bytes(root, "rev-parse", "--verify", "MERGE_HEAD")
    config = json.loads(staged_bytes(root, "repository-docs.json"))
    output = config["output"]
    conflicts = set(git_bytes(
        root, "diff", "--name-only", "--diff-filter=U", "--relative", "-z",
    ).decode().split("\0")) - {"", output, LEDGER}
    if conflicts:
        raise ValueError("resolve source conflicts first: " + ", ".join(sorted(conflicts)))
    path = repository_docs.local(root, output)
    original = path.read_bytes() if path.exists() else None
    index = git_bytes(root, "ls-files", "--stage", "--", output)
    source_args = ("ls-files", "--stage", "-z", "--", ".", ":!" + LEDGER, ":!" + output)
    source_index = git_bytes(root, *source_args)
    # Rendering refusals preserve concurrent projection edits; only roll back our completed render.
    resolve_staged(root)
    rendered = path.read_bytes() if path.exists() else None
    rendered_identity = path.lstat()[:3]  # File mode, inode and device, without following links.
    rendered_index = git_bytes(root, "ls-files", "--stage", "--", output)
    try:
        subprocess.run(
            ["node", str(Path(__file__).with_name("correction-classifier.mjs")),
             "--resolve-merge", str(root), "--stage"], cwd=root, check=True,
        )
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        # Rollback owns only our rendered projection, never another writer's edits.
        # Identical bytes do not authorize rollback through a replaced file or symlink.
        current_identity = path.lstat()[:3] if path.exists() or path.is_symlink() else None
        if current_identity != rendered_identity:
            raise ValueError("source projection changed during ledger validation; review and retry") from error
        current = path.read_bytes() if path.exists() else None
        if current != rendered or git_bytes(root, "ls-files", "--stage", "--", output) != rendered_index:
            raise ValueError("source projection changed during ledger validation; review and retry") from error
        # A refused ledger repair restores the projection and its conflict stages.
        if original is None:
            path.unlink(missing_ok=True)
        else:
            path.write_bytes(original)
        subprocess.run(["git", "update-index", "--force-remove", "--", output], cwd=root, check=True)
        subprocess.run(["git", "update-index", "--index-info"], cwd=root, input=index, check=True)
        raise
    # The classifier may start after a source edit; retain the render's source snapshot.
    if (git_bytes(root, *source_args) != source_index
            or git_bytes(root, "ls-files", "--stage", "--", output) != rendered_index):
        raise ValueError("source index changed during ledger validation; review staged inputs and retry")
