"""Prepare dependency release notes for review without changing a remote PR."""
import html
import re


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

    def code_block(match):
        language, original = match.groups()
        if "<" in original or "\r" in original:
            raise ValueError("dependency PR body requires plain HTML code blocks")
        content = html.unescape(original)
        if "\r" in content:
            raise ValueError("dependency PR body requires plain HTML code blocks")
        fence = "`" * max(3, max((len(run) + 1 for run in re.findall(r"`+", content)), default=3))
        return fence + (language or "") + "\n" + content + ("" if content.endswith("\n") else "\n") + fence

    # Preserve existing Markdown code exactly, matching the pinned mention guard.
    parts = re.split(r"(```[\s\S]*?```|`[^`\n]*`)", text)
    for index in range(0, len(parts), 2):
        blocks = re.split(r'(<pre(?:\s+lang="[a-zA-Z0-9_+.-]+")?>\s*<code>.*?</code>\s*</pre>)',
                          parts[index], flags=re.S | re.I)
        for block_index in range(len(blocks)):
            if block_index % 2:
                if (blocks[block_index - 1].rsplit("\n", 1)[-1].strip()
                        or blocks[block_index + 1].split("\n", 1)[0].strip()):
                    raise ValueError("dependency PR body requires standalone HTML code blocks")
                blocks[block_index] = re.sub(
                    r'<pre(?:\s+lang="([a-zA-Z0-9_+.-]+)")?>\s*<code>(.*?)</code>\s*</pre>',
                    code_block, blocks[block_index], flags=re.S | re.I,
                )
            else:
                parts[index] = blocks[block_index]
                parts[index] = re.sub(r"<code>(.*?)</code>", code_span, parts[index], flags=re.S | re.I)
                if re.search(r"</?(?:code|pre)\b", parts[index], re.I):
                    raise ValueError("dependency PR body contains unsupported HTML code")
                blocks[block_index] = parts[index]
        parts[index] = "".join(blocks)
    body = "".join(parts)
    machine = "Machine: built scripts/resolve-repository-docs.py"
    metadata = [line for line in body.splitlines() if re.match(r"^(?:Machine|Machine-gap)(?: waiver)?:", line)]
    if metadata:
        if metadata != [machine] or not any(machine in part.splitlines() for part in parts[::2]):
            raise ValueError("dependency PR body requires one matching Machine line")
        return body
    return body + ("\n" if body.endswith("\n") else "\n\n") + machine + "\n"
