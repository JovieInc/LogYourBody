"""Find an exact, non-transitive Launch Quality receipt in GitHub Actions."""

import json
from datetime import datetime, timedelta, timezone
import os
import re
import subprocess
import sys
from pathlib import Path


def receipt_name(digest, pr=None):
    if not re.fullmatch(r"[a-f0-9]{64}", digest):
        raise ValueError("invalid input digest")
    return f"lyb-launch-quality-v1-{'pr-' + str(pr) + '-' if pr else ''}{digest}"


def audited_names(api, run_id, job_name):
    jobs = api(f"actions/runs/{run_id}/jobs", per_page=100)["jobs"]
    return {
        step["name"].removeprefix("Record ")
        for job in jobs
        if job["name"] == job_name and job["conclusion"] == "success"
        and any(step["name"] == "Run launch quality audit" and step["conclusion"] == "success"
                for step in job["steps"])
        for step in job["steps"]
        if step["name"].startswith("Record ") and step["conclusion"] == "success"
    }


def audited_policy_revision(run, repository, pr_number):
    ref = f"refs/pull/{pr_number}/merge"
    path = f"{repository}/.github/workflows/ios-quality.yml"
    matches = [
        workflow["sha"] for workflow in run.get("referenced_workflows", [])
        if workflow.get("ref") == ref
        and re.fullmatch(r"[a-f0-9]{40}", workflow.get("sha") or "")
        and workflow.get("path") == f"{path}@{workflow['sha']}"
    ]
    return matches[0] if len(matches) == 1 else None


def find_receipt(api, same_policy, digest, event_name, repository, repository_id, pr, current_run_id, now):
    if event_name != "pull_request":
        return None

    canaries = api(
        "actions/workflows/ios-launch-quality-canary.yml/runs",
        branch="main", event="schedule", per_page=1,
    )["workflow_runs"]
    canary = canaries[0] if canaries else None
    if not canary or canary["conclusion"] != "success":
        return None
    age = now - datetime.fromisoformat(canary["created_at"])
    if not timedelta(0) <= age <= timedelta(days=8):
        return None
    proven = audited_names(api, canary["id"], "Weekly Launch Quality / Launch Quality")
    if not any(re.fullmatch(r"lyb-launch-quality-v1-[a-f0-9]{64}", name) for name in proven):
        return None
    name = receipt_name(digest)
    if name in proven:
        artifacts = api(f"actions/runs/{canary['id']}/artifacts", name=name)["artifacts"]
        if any(artifact["name"] == name and artifact["expired"] is False for artifact in artifacts):
            return canary["id"]

    if pr["head"]["repo"]["id"] != repository_id:
        return None
    name = receipt_name(digest, pr["number"])
    artifacts = api("actions/artifacts", name=name, per_page=5)["artifacts"]
    for artifact in artifacts:
        source = artifact["workflow_run"]
        if (artifact["name"] != name or artifact["expired"] is not False
                or source["id"] == current_run_id or source["repository_id"] != repository_id
                or source["head_repository_id"] != repository_id
                or source["head_branch"] != pr["head"]["ref"]):
            continue
        run = api(f"actions/runs/{source['id']}")
        if (run["event"] == "pull_request" and run["path"] == ".github/workflows/ci.yml"
                and run["conclusion"] == "success" and run["created_at"] >= pr["created_at"]
                and same_policy(audited_policy_revision(run, repository, pr["number"]))
                and name in audited_names(api, source["id"], "iOS Launch Quality Gate / Launch Quality")):
            return source["id"]
    return None


def main():
    try:
        digest = sys.argv[1]
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        repository = os.environ["GITHUB_REPOSITORY"]

        def api(endpoint, **params):
            cmd = ["gh", "api", "--method", "GET", f"repos/{repository}/{endpoint}"]
            for key, value in params.items():
                cmd.extend(["-f", f"{key}={value}"])
            return json.loads(subprocess.check_output(cmd, timeout=10, stderr=subprocess.DEVNULL))

        def same_policy(sha):
            if not sha:
                return False
            if subprocess.run(
                ["git", "cat-file", "-e", f"{sha}^{{commit}}"],
                stderr=subprocess.DEVNULL, timeout=5, check=False,
            ).returncode:
                subprocess.run(
                    ["git", "fetch", "--quiet", "--no-tags", "--depth=1", "origin", sha],
                    stderr=subprocess.DEVNULL, timeout=10, check=True,
                )
            return subprocess.run(
                ["git", "diff", "--quiet", sha, "HEAD", "--", ".github/workflows/ci.yml",
                 ".github/workflows/ios-quality.yml", ".github/scripts/launch-quality-inputs.py",
                 ".github/scripts/launch-quality-receipt.py"],
                stderr=subprocess.DEVNULL, timeout=10, check=False,
            ).returncode == 0

        run_id = find_receipt(
            api, same_policy, digest, os.environ["GITHUB_EVENT_NAME"], repository, event["repository"]["id"],
            pr=event.get("pull_request"), current_run_id=int(os.environ["GITHUB_RUN_ID"]),
            now=datetime.now(timezone.utc),
        )
    except (OSError, ValueError, LookupError, TypeError, subprocess.SubprocessError):
        print("::warning::Launch Quality receipt could not be verified; running the full audit.", file=sys.stderr)
        return
    if run_id:
        print(run_id)


if __name__ == "__main__":
    main()
