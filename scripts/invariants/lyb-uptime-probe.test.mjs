import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import test from 'node:test';

const root = path.join(import.meta.dirname, '../..');

test('LYB-INV-WEB-002 passes on the installed uptime probe workflow', () => {
  const result = spawnSync('node', ['scripts/invariants/lyb-uptime-probe.mjs'], {
    cwd: root,
    encoding: 'utf8',
  });
  assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
});
