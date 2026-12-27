// Execute the workflow shell against simulated job results in CI Summary tests.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

export function runSummaryGate(jobBlock, { headings = 'success', web, ios, quality = ios, js, iosResult, qualityResult, event = 'pull_request', storekitResult, staticResult }) {
  const block = jobBlock('ci-summary');
  const script = block
    .slice(block.indexOf('run: |') + 'run: |'.length)
    .split('\n')
    .map((line) => line.replace(/^ {10}/, ''))
    .join('\n');
  const values = {
    'github.event_name': event,
    'needs.detect-changes.result': 'success',
    'needs.marketing-headings.result': headings,
    'needs.mac-runner-routing-tests.result': 'success',
    'needs.detect-changes.outputs.web': web,
    'needs.detect-changes.outputs.ios_unit': ios,
    'needs.detect-changes.outputs.ios_quality': quality,
    'needs.detect-changes.outputs.ios_quality_deferred': 'false',
    'needs.detect-changes.outputs.ios_changed': ios === 'true' || quality === 'true' ? 'true' : 'false',
    'needs.js.result': js,
    'needs.ios.result': iosResult,
    'needs.ios_quality.result': qualityResult,
    'needs.ios_static.result': staticResult ?? qualityResult,
    'needs.ios_storekit.result': storekitResult ?? (event === 'push' || (event === 'merge_group' && (ios === 'true' || quality === 'true')) ? 'success' : 'skipped'), 'needs.detect-changes.outputs.signing': 'false', 'needs.release-signing.result': 'skipped', 'needs.release-signing.outputs.conclusion': '', 'github.event.pull_request.head.repo.fork': 'false',
  };
  const rendered = script.replace(/\$\{\{\s*([^}]+?)\s*\}\}/g, (_, expr) => {
    assert.ok(expr in values, `unrendered expression ${expr}`);
    return values[expr];
  });
  const summary = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'ci-summary-')), 'summary.md');
  return spawnSync('bash', ['-e', '-c', rendered], { encoding: 'utf8', env: { ...process.env, GITHUB_STEP_SUMMARY: summary } }).status;
}
