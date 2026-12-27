"""The picture hop keeps app pictures and nothing else from a capture artifact."""

from pathlib import Path

import pytest

import take_capture_pictures as pictures

WORKFLOW = Path(__file__).parents[2] / ".github/workflows/ios-capture-pictures.yml"
PNG = pictures.PNG_SIGNATURE + b"rest"


def test_keeps_only_flat_named_pngs(tmp_path: Path) -> None:
    source = tmp_path / "from"
    (source / "iphone-6.9-folder.png").mkdir(parents=True)
    (source / "iphone-6.9-paywall-plans.png").write_bytes(PNG)
    (source / "ipad-13-progress-bodyFat.png").write_bytes(PNG)
    (source / "iphone-6.9-script.png").write_bytes(b"#!/bin/sh")
    (source / "iphone-6.9-big.png").write_bytes(PNG + b"0" * pictures.MAX_BYTES)
    (source / "index.tsv").write_text("screen")
    (source / "iphone-6.9-$(id).png").write_bytes(PNG)
    (source / "iphone-6.9-link.png").symlink_to(source / "index.tsv")

    kept = pictures.take(source, tmp_path / "to")

    assert kept == ["ipad-13-progress-bodyFat.png", "iphone-6.9-paywall-plans.png"]
    assert sorted(path.name for path in (tmp_path / "to").iterdir()) == kept


def test_picture_branch_only_comes_from_a_capture_branch() -> None:
    assert pictures.picture_branch("capture/lyb-438-progress") == "pr-visual-lyb-438-progress"
    for name in ("main", "capture/", "capture/a b", "capture/../main", "capture/a:main", "capture/a\nb"):
        with pytest.raises(ValueError):
            pictures.picture_branch(name)


def test_the_hop_runs_main_code_without_secrets() -> None:
    text = WORKFLOW.read_text()
    code = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
    assert "secrets." not in code
    assert "pull_request" not in code
    assert "\npermissions: {}\n" in code
    assert "head_repository.full_name == github.repository" in code
    assert "github.event.workflow_run.event == 'push'" in code
    assert "ref: ${{ github.event.repository.default_branch }}" in code
    assert "persist-credentials: false" in code
