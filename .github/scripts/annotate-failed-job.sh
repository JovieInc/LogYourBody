#!/usr/bin/env bash
# Emit a Check Run API annotation so company CI intake can name the failed job.
#
# `::error::message` with no file= only prints in the log. GET
# /check-runs/{id}/annotations stays empty, so Summer files the run as
# unknown-job with "no failure annotation". A workflow-file annotation with
# title=<job name> is the row that intake reads.
set -euo pipefail

job="${FAILED_JOB_NAME:-}"
file="${FAILED_WORKFLOW_FILE:-}"
workflow="${FAILED_WORKFLOW_NAME:-${GITHUB_WORKFLOW:-}}"
run_id="${GITHUB_RUN_ID:-}"

sanitize() {
  printf '%s' "$1" | tr '\n\r,' '   ' | tr -s ' ' | sed 's/[[:space:]]*$//'
}

job="$(sanitize "$job")"
file="$(sanitize "$file")"
workflow="$(sanitize "$workflow")"
run_id="$(sanitize "$run_id")"

if [[ -z "$job" || -z "$file" ]]; then
  echo '::error file=.github/scripts/annotate-failed-job.sh,line=1,title=unknown-job::FAILED_JOB_NAME and FAILED_WORKFLOW_FILE are required to annotate a failed job.'
  exit 1
fi

if [[ "$file" != .github/workflows/*.yml ]]; then
  echo "::error file=.github/scripts/annotate-failed-job.sh,line=1,title=${job}::FAILED_WORKFLOW_FILE must be a repo workflow path."
  exit 1
fi

echo "::error file=${file},line=1,title=${job}::Job '${job}' failed in workflow '${workflow:-unknown-workflow}' (run ${run_id:-unknown}). Open the job log."
