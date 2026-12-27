import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const scriptPath = resolve(dirname(fileURLToPath(import.meta.url)), 'run-js-test-shard.mjs');

test('run-js-test-shard uses bounded vitest workers and three-way sharding', () => {
  const source = readFileSync(scriptPath, 'utf8');
  assert.match(source, /lybCiVitestWorkers/);
  assert.match(source, /LYB_CI_VITEST_HEAP_MB/);
  assert.match(source, /--shard=\$\{vitestShard\}/);
  assert.match(source, /jest.*--shard=1\/2/);
  assert.match(source, /jest.*--shard=2\/2/);
  assert.match(source, /run\('pnpm', \['test:launch-e2e', '--list'\]\)/);
});

test('shard 1 checks committed registry output before turbo can rebuild it', () => {
  const source = readFileSync(scriptPath, 'utf8');
  const check = source.indexOf("'generate:check'");
  assert.notEqual(check, -1);
  assert.ok(check < source.indexOf("'--filter=@jovieinc/product-registry'"));
});
