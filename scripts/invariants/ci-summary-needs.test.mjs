import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import test from 'node:test';

test('ci-summary depends on split JavaScript lanes', () => {
  const ci = readFileSync(resolve(import.meta.dirname, '../../.github/workflows/ci.yml'), 'utf8');
  const block = ci.split('\n  ci-summary:\n')[1].split('\n  cancel-superseded-merge-groups-final:')[0];
  for (const need of [
    'js-lint-typecheck',
    'js-test',
    'js-postgres',
    'js-eve',
    'js',
    'ios_storekit',
  ]) {
    assert.match(block, new RegExp(need));
  }
});