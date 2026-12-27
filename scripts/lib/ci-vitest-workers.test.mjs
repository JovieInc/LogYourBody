import assert from 'node:assert/strict';
import test from 'node:test';
import { ciVitestMaxWorkers, lybCiVitestWorkers, LYB_CI_VITEST_HEAP_MB } from './ci-vitest-workers.mjs';

test('ciVitestMaxWorkers leaves headroom on 16GiB hosted runners', () => {
  const workers = ciVitestMaxWorkers({
    heapMb: LYB_CI_VITEST_HEAP_MB,
    runnerRamMb: 16_384,
    headroomMb: 4096,
    cpuCount: 8,
  });
  assert.equal(workers, 6);
  assert.ok(workers * LYB_CI_VITEST_HEAP_MB + 4096 <= 16_384);
});

test('lybCiVitestWorkers caps fan-out for CI shards', () => {
  assert.equal(lybCiVitestWorkers({ cpuCount: 8 }), 2);
});