import assert from 'node:assert/strict';
import test from 'node:test';
import {
  JS_TEST_SHARD_COUNT,
  jsEveLaneEnabled,
  jsPlaywrightLaneEnabled,
  jsPostgresLaneEnabled,
} from './ci-js-lanes.mjs';

test('JS lane gating matches topology policy', () => {
  assert.equal(jsPostgresLaneEnabled('pull_request'), false);
  assert.equal(jsPostgresLaneEnabled('merge_group'), true);
  assert.equal(jsPostgresLaneEnabled('push'), true);
  assert.equal(jsEveLaneEnabled('pull_request'), false);
  assert.equal(jsEveLaneEnabled('merge_group'), true);
  assert.equal(jsPlaywrightLaneEnabled('pull_request'), false);
  assert.equal(jsPlaywrightLaneEnabled('schedule'), true);
  assert.equal(JS_TEST_SHARD_COUNT, 3);
});