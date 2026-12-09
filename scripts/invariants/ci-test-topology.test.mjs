import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import test from 'node:test';

const root = path.join(import.meta.dirname, '../..');

test('LYB-INV-CI-001 passes on repository workflow topology', () => {
  const result = spawnSync('node', ['scripts/invariants/ci-test-topology.mjs'], {
    cwd: root,
    encoding: 'utf8',
  });
  assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
});

test('ci-summary lists split JavaScript lane dependencies', () => {
  const result = spawnSync('node', ['--test', 'scripts/invariants/ci-summary-needs.test.mjs'], {
    cwd: root,
    encoding: 'utf8',
  });
  assert.equal(result.status, 0, result.stderr);
});