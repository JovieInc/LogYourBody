"""Prepare dependency release notes for review without changing a remote PR."""
import html
import re
import sys
from contextlib import redirect_stdout
from pathlib import Path


def register_dependency_pr_options(mode):
    mode.add_argument("--dependency-pr-body", metavar="PATH", help="print dependency release notes with HTML code converted to Markdown; never edit the PR")
    mode.add_argument("--repair-dependency-pr", metavar="PATH", help="verify the lockfile, refresh parity and print a proposed PR body; never publish it")


def dispatch_dependency_pr(args, resolve):
    if args.repair_dependency_pr:
        repair_dependency_pr(args.root, args.repair_dependency_pr, resolve)
    elif args.dependency_pr_body:
        print(dependency_pr_body(Path(args.dependency_pr_body).read_text()), end="")
    else:
        return False
    return True


def repair_dependency_pr(root, path, resolve):
    body = dependency_machine_body(Path(path).read_text())
    with redirect_stdout(sys.stderr):
        resolve(root, verify_lockfile=True, install_output=sys.stderr)
    print(body, end="")


def dependency_machine_body(body):
    """Add repair metadata without rewriting release notes or their HTML."""
    parts = re.split(r"(```[\s\S]*?```|`[^`\n]*`)", body)
    machine = "Machine: built scripts/resolve-repository-docs.py"
    metadata = [line for line in body.splitlines() if re.match(r"^(?:Machine|Machine-gap)(?: waiver)?:", line)]
    if metadata:
        if metadata != [machine] or not any(machine in part.splitlines() for part in parts[::2]):
            raise ValueError("dependency PR body requires one matching Machine line")
        return body
    return body + ("\n" if body.endswith("\n") else "\n\n") + machine + "\n"


def dependency_pr_body(text):
    def code_span(match):
        original = match[1]
        content = html.unescape(original)
        if "<" in original or any(char in content for char in "`\r\n"):
            raise ValueError("dependency PR body requires plain, single-line HTML code spans")
        # Markdown strips one surrounding space when both ends contain spaces.
        if content.startswith(" ") and content.endswith(" ") and content.strip():
            content = " " + content + " "
        return "`" + content + "`"

    # Preserve existing Markdown code exactly, matching the pinned mention guard.
    parts = re.split(r"(```[\s\S]*?```|`[^`\n]*`)", text)
    for index in range(0, len(parts), 2):
        parts[index] = re.sub(r"<code>(.*?)</code>", code_span, parts[index], flags=re.S | re.I)
        if re.search(r"</?code\b", parts[index], re.I):
            raise ValueError("dependency PR body contains an unsupported HTML code span")
    return dependency_machine_body("".join(parts))
