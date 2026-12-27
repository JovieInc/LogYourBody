import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const script = path.join(path.dirname(fileURLToPath(import.meta.url)), 'assert-javascript-ci.mjs');

test('assert-javascript-ci passes PR topology when optional lanes are skipped', () => {
  const result = spawnSync('node', [script], {
    encoding: 'utf8',
    env: {
      ...process.env,
      GITHUB_EVENT_NAME: 'pull_request',
      LINT_TYPECHECK_RESULT: 'success',
      TEST_SHARDS_RESULT: 'success',
    },
  });
  assert.equal(result.status, 0, result.stderr);
});

test('assert-javascript-ci requires postgres and eve on merge_group', () => {
  const missingPostgres = spawnSync('node', [script], {
    encoding: 'utf8',
    env: {
      ...process.env,
      GITHUB_EVENT_NAME: 'merge_group',
      LINT_TYPECHECK_RESULT: 'success',
      TEST_SHARDS_RESULT: 'success',
      EVE_RESULT: 'success',
    },
  });
  assert.notEqual(missingPostgres.status, 0);

  const ok = spawnSync('node', [script], {
    encoding: 'utf8',
    env: {
      ...process.env,
      GITHUB_EVENT_NAME: 'merge_group',
      LINT_TYPECHECK_RESULT: 'success',
      TEST_SHARDS_RESULT: 'success',
      POSTGRES_RESULT: 'success',
      EVE_RESULT: 'success',
    },
  });
  assert.equal(ok.status, 0, ok.stderr);
});