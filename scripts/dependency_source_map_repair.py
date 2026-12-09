"""Repair bot dependency source-map drift from reviewed inputs."""
import json
from pathlib import Path

import repository_docs


def resolve_dependency_pr(root, staged_bytes, resolve_staged):
    root = Path(root).resolve()
    registry = staged_bytes(root, "repository-docs.json")
    config = json.loads(registry)
    names = {"repository-docs.json", *config["entrypoints"]}
    names.update(item["path"] for item in config["sources"])
    names.update(item["destination"] for item in config["imports"])

    def check_inputs():
        for name in sorted(names):
            if repository_docs.local(root, name).read_bytes() != staged_bytes(root, name):
                raise ValueError("stage reviewed source edits before dependency PR repair: " + name)

    check_inputs()
    resolve_staged(root)
    check_inputs()
    errors = repository_docs.run(root)
    if errors:
        raise ValueError("; ".join(errors))
