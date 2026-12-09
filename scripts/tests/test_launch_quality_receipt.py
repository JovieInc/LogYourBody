"""Prove Launch Quality reuse needs a fresh, scope-bound native pass."""

import importlib.util
from datetime import datetime
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "receipt", ROOT / ".github/scripts/launch-quality-receipt.py"
)
receipt = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(receipt)
DIGEST = "a" * 64
CANARY_PATH = "actions/workflows/ios-launch-quality-canary.yml/runs"
PR = {"number": 42, "created_at": "2026-12-01T12:00:01Z",
      "head": {"repo": {"id": 1}, "ref": "feature"}}
NOW = datetime.fromisoformat("2026-12-03T12:00:01Z")
CANARY = {"id": 7, "conclusion": "success", "created_at": "2026-12-01T01:00:01Z"}
REPO = "JovieInc/LogYourBody"
MERGE_SHA = "c" * 40


def job(name, artifact_name, audit_result="success", proof_result="success"):
    return {"name": name, "conclusion": "success",
            "steps": [{"name": "Run launch quality audit", "conclusion": audit_result},
                      {"name": f"Record {artifact_name}", "conclusion": proof_result}]}


def lookup(responses, *, event="pull_request", digest=DIGEST, same_policy=True):
    def api(path, **params):
        return responses[(path, params.get("name", ""))]

    return receipt.find_receipt(
        api, lambda sha: same_policy and sha == MERGE_SHA, digest, event, REPO, 1, PR, 100, NOW,
    )


def passing_pr():
    name = receipt.receipt_name(DIGEST, PR["number"])
    return {
        (CANARY_PATH, ""): {"workflow_runs": [dict(CANARY)]},
        ("actions/runs/7/jobs", ""): {
            "jobs": [job("Weekly Launch Quality / Launch Quality", receipt.receipt_name("c" * 64))]},
        ("actions/artifacts", name): {
            "artifacts": [{"name": name, "expired": False,
                           "workflow_run": {"id": 99, "repository_id": 1, "head_repository_id": 1,
                                            "head_branch": "feature"}}]},
        ("actions/runs/99", ""): {"event": "pull_request", "path": ".github/workflows/ci.yml",
                                 "conclusion": "success", "head_sha": "b" * 40,
                                 "created_at": "2026-12-02T12:00:01Z",
                                 "referenced_workflows": [
                                     {"path": f"{REPO}/.github/workflows/ios-quality.yml@{MERGE_SHA}",
                                      "ref": "refs/pull/42/merge", "sha": MERGE_SHA}
                                 ]},
        ("actions/runs/99/jobs", ""): {"jobs": [job("iOS Launch Quality Gate / Launch Quality", name)]},
    }


def test_only_exact_hash_and_a_real_prior_pass_can_reuse():
    fixture = passing_pr()
    other_digest = "b" * 64
    fixture["actions/artifacts", receipt.receipt_name(other_digest, 42)] = {"artifacts": []}
    assert lookup(fixture) == 99
    assert lookup(fixture, digest=other_digest) is None
    assert lookup(fixture, same_policy=False) is None


@pytest.mark.parametrize("event", ["schedule", "push", "workflow_dispatch", "merge_group"])
def test_only_pr_gate_uses_receipts(event):
    assert lookup({}, event=event) is None


@pytest.mark.parametrize("key,value", [
    ("id", 100), ("repository_id", 2), ("head_repository_id", 2), ("head_branch", "other"),
])
def test_run_cannot_reuse_current_run_or_another_pr_scope(key, value):
    fixture = passing_pr()
    fixture["actions/artifacts", receipt.receipt_name(DIGEST, 42)]["artifacts"][0]["workflow_run"][key] = value
    assert lookup(fixture) is None


@pytest.mark.parametrize("key,value", [
    ("event", "workflow_dispatch"),
    ("path", ".github/workflows/other.yml"),
    ("conclusion", "failure"),
    ("created_at", "2026-11-30T12:00:01Z"),
])
def test_run_must_be_passing_ci_for_this_pr(key, value):
    fixture = passing_pr()
    fixture["actions/runs/99", ""][key] = value
    assert lookup(fixture) is None


def test_artifact_cannot_substitute_for_a_successful_native_step_or_exact_step_record():
    fixture = passing_pr()
    job_data = fixture["actions/runs/99/jobs", ""]["jobs"][0]
    job_data["steps"][0]["conclusion"] = "skipped"
    assert lookup(fixture) is None
    job_data["steps"][0]["conclusion"] = "success"
    job_data["steps"][1]["name"] = f"Record {receipt.receipt_name('b' * 64, 42)}"
    assert lookup(fixture) is None


@pytest.mark.parametrize("change", [
    {"ref": "refs/pull/21/merge"}, {"ref": "refs/heads/main"},
    {"path": "other/.github/workflows/ios-quality.yml"}, {"sha": "b" * 40},
])
def test_policy_requires_the_server_recorded_execution_revision_for_this_pr(change):
    fixture = passing_pr()
    fixture["actions/runs/99", ""]["referenced_workflows"][0].update(change)
    assert lookup(fixture) is None
    fixture["actions/runs/99", ""]["referenced_workflows"] = []
    assert lookup(fixture) is None


def test_expired_artifact_is_not_reused():
    fixture = passing_pr()
    fixture["actions/artifacts", receipt.receipt_name(DIGEST, 42)]["artifacts"][0]["expired"] = True
    assert lookup(fixture) is None


@pytest.mark.parametrize("conclusion", ["failure", "cancelled", None])
def test_unhealthy_latest_weekly_canary_disables_even_pr_reuse(conclusion):
    fixture = passing_pr()
    fixture[CANARY_PATH, ""]["workflow_runs"][0]["conclusion"] = conclusion
    assert lookup(fixture) is None


def test_missing_stale_and_unrecorded_weekly_canaries_cannot_enable_reuse():
    fixture = passing_pr()
    fixture[CANARY_PATH, ""]["workflow_runs"][0]["created_at"] = "2026-11-20T01:00:01Z"
    assert lookup(fixture) is None
    fixture[CANARY_PATH, ""]["workflow_runs"] = []
    assert lookup(fixture) is None
    fixture[CANARY_PATH, ""]["workflow_runs"] = [dict(CANARY)]
    fixture["actions/runs/7/jobs", ""]["jobs"] = []
    assert lookup(fixture) is None


def test_passing_weekly_canary_provides_shared_exact_hash():
    fixture = passing_pr()
    name = receipt.receipt_name(DIGEST)
    fixture["actions/runs/7/artifacts", name] = {"artifacts": [{"name": name, "expired": False}]}
    fixture["actions/runs/7/jobs", ""] = {"jobs": [job("Weekly Launch Quality / Launch Quality", name)]}
    assert lookup(fixture) == 7
    fixture["actions/runs/7/artifacts", name]["artifacts"][0]["expired"] = True
    assert lookup(fixture) == 99


def test_canary_uses_native_audit_but_cannot_read_or_skip_it():
    canary = (ROOT / ".github/workflows/ios-launch-quality-canary.yml").read_text()
    quality = (ROOT / ".github/workflows/ios-quality.yml").read_text()
    assert "  schedule:\n" in canary and "receipt-mode: canary" in canary
    assert "static-audits: false" in canary
    assert "github.ref == 'refs/heads/main'" in canary
    resolver = quality.split("id: launch-receipt", 1)[1].split("- name:", 1)[0]
    assert resolver.index("if [[ \"$RECEIPT_MODE\" == 'ci' ]]") < resolver.index("launch-quality-receipt.py")
    assert "python3 -I .github/scripts/launch-quality-inputs.py" in resolver
    assert "python3 -I .github/scripts/launch-quality-receipt.py" in resolver
    audit = quality.split("id: native-audit", 1)[1].split("- name:", 1)[0]
    assert "if: steps.launch-receipt.outputs.reused != 'true'" in audit
    assert "run: bash scripts/ios/launch-quality-audit.sh" in audit
    assert "steps.native-audit.outcome == 'success'" in quality.split("id: receipt-source", 1)[1].split("- name:", 1)[0]
    assert quality.count("if: steps.receipt-source.outputs.unchanged == 'true'") == 2
