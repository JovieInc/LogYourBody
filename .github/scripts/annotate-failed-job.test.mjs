// Guardrail: failed iOS jobs must emit a Check Run API annotation named
// after the job. Bare `::error::` without file= is the unknown-job class
// (LYB-399, LYB-409, LYB-429, LYB-434, and the other unknown-job filings).
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const script = path.join(scriptDir, 'annotate-failed-job.sh');
const workflowsDir = path.join(scriptDir, '../workflows');

const IOS_WORKFLOWS = {
  'ios-quality.yml': 'Launch Quality',
  'ios-post-merge-quality.yml': 'Report',
  'ios-ui-diagnostics.yml': 'Focused UI Diagnostics (NONQUALIFYING)',
  'ios-unit.yml': 'Unit',
  'ios-testflight-deploy.yml': 'Deploy to TestFlight',
  'ios-app-store-approved-release.yml': 'Release Approved App Store Version',
};

function annotate(env) {
  const result = spawnSync('bash', [script], {
    encoding: 'utf8',
    env: { ...process.env, ...env },
  });
  return { status: result.status, out: `${result.stdout}${result.stderr}` };
}

test('a named job with a workflow file emits a Check Run annotation, not a log-only error', () => {
  const result = annotate({
    FAILED_JOB_NAME: 'Launch Quality',
    FAILED_WORKFLOW_FILE: '.github/workflows/ios-quality.yml',
    FAILED_WORKFLOW_NAME: 'iOS Quality',
    GITHUB_RUN_ID: '51528567445',
  });
  assert.equal(result.status, 0, result.out);
  assert.match(
    result.out,
    /^::error file=\.github\/workflows\/ios-quality\.yml,line=1,title=Launch Quality::Job 'Launch Quality' failed in workflow 'iOS Quality' \(run 51528567445\)\. Open the job log\.\n$/,
  );
  assert.doesNotMatch(result.out, /^::error::/);
});

test('missing job name or workflow file fails closed instead of filing unknown-job silently', () => {
  for (const env of [
    { FAILED_WORKFLOW_FILE: '.github/workflows/ios-quality.yml' },
    { FAILED_JOB_NAME: 'Launch Quality' },
    { FAILED_JOB_NAME: 'Launch Quality', FAILED_WORKFLOW_FILE: 'apps/ios/Fastfile' },
  ]) {
    const result = annotate(env);
    assert.equal(result.status, 1, JSON.stringify(env));
    assert.match(result.out, /file=\.github\/scripts\/annotate-failed-job\.sh,line=1/);
  }
});

test('newlines and commas cannot split the annotation command', () => {
  const result = annotate({
    FAILED_JOB_NAME: 'Launch Quality,\nRetry',
    FAILED_WORKFLOW_FILE: '.github/workflows/ios-quality.yml\n',
    FAILED_WORKFLOW_NAME: 'iOS Quality\r',
    GITHUB_RUN_ID: '1\n2',
  });
  assert.equal(result.status, 0, result.out);
  assert.equal(result.out.split('\n').filter(Boolean).length, 1);
  assert.doesNotMatch(result.out, /,\n|title=Launch Quality,/);
});

test('iOS CI workflows annotate failures with a named job and never continue-on-error the last red attempt', () => {
  for (const [file, jobName] of Object.entries(IOS_WORKFLOWS)) {
    const workflow = fs.readFileSync(path.join(workflowsDir, file), 'utf8');
    assert.match(workflow, /bash \.github\/scripts\/annotate-failed-job\.sh/, file);
    assert.match(workflow, /if: failure\(\)/, file);
    assert.match(workflow, new RegExp(`FAILED_JOB_NAME: ${jobName.replace(/[()]/g, '\\$&')}`), file);
    assert.match(workflow, new RegExp(`FAILED_WORKFLOW_FILE: \\.github/workflows/${file}`), file);
  }

  const postMerge = fs.readFileSync(path.join(workflowsDir, 'ios-post-merge-quality.yml'), 'utf8');
  const quality = postMerge.slice(postMerge.indexOf('\n  quality:\n'), postMerge.indexOf('\n  retry:\n'));
  const retry = postMerge.slice(postMerge.indexOf('\n  retry:\n'), postMerge.indexOf('\n  supersede:\n'));
  assert.match(quality, /continue-on-error: true/);
  assert.doesNotMatch(retry, /continue-on-error:/);
});
