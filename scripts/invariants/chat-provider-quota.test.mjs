import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import test from 'node:test';

const root = path.join(import.meta.dirname, '../..');

test('LYB-INV-CHAT-001 passes on the Ask quota and stream-alert contract', () => {
  const result = spawnSync('node', ['scripts/invariants/chat-provider-quota.mjs'], {
    cwd: root,
    encoding: 'utf8',
  });
  assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
});
