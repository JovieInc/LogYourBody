import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { proveFirstAttemptInvariants } from './first-attempt-invariants.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));

test('first-attempt invariants gate passes on repository tree', () => {
  const result = proveFirstAttemptInvariants(root);
  assert.equal(result.ok, true, result.errors.join('; '));
});