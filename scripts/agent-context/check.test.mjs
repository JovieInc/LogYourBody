import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { evaluate } from './check.mjs';
import { proveAgentsSplit } from './prove-agents-split.mjs';
import { proveFirstAttemptInvariants } from './first-attempt-invariants.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));

test('agent context gate passes on repository tree', () => {
  const result = evaluate(root);
  assert.equal(result.ok, true, result.errors.join('; '));
  assert.ok(result.sizes['AGENTS.md'] <= 6000);
});

test('first-attempt positive invariants are present', () => {
  const result = proveFirstAttemptInvariants(root);
  assert.equal(result.ok, true, result.errors.join('; '));
  assert.ok(result.rules > 0);
});

test('verbatim section proof covers every baseline heading', () => {
  const proof = proveAgentsSplit(root);
  assert.equal(proof.ok, true, proof.errors.join('; '));
  const baseline = JSON.parse(
    readFileSync(
      resolve(root, 'scripts/agent-context/agents-sections.json'),
      'utf8'
    )
  );
  assert.equal(proof.sections, baseline.length);
});

test('rejects oversized AGENTS.md core', t => {
  const dir = mkdtempSync(resolve(tmpdir(), 'agents-context-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  mkdirSync(resolve(dir, 'scripts/agent-context'), { recursive: true });
  mkdirSync(resolve(dir, 'docs/agents'), { recursive: true });
  for (const file of [
    'scripts/agent-context/agents-split-manifest.json',
    'scripts/agent-context/agents-sections.json',
  ]) {
    writeFileSync(resolve(dir, file), readFileSync(resolve(root, file)));
  }
  for (const shard of Object.keys(
    JSON.parse(readFileSync(resolve(root, 'scripts/agent-context/agents-split-manifest.json'), 'utf8'))
  )) {
  writeFileSync(resolve(dir, shard), readFileSync(resolve(root, shard)));
  }
  writeFileSync(resolve(dir, 'AGENTS.md'), 'x'.repeat(6001));
  const result = evaluate(dir);
  assert.equal(result.ok, false);
  assert.ok(result.errors.some(e => e.includes('AGENTS.md')));
});