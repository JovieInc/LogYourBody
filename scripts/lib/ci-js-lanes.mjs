/**
 * JavaScript CI lane policy: critical path on pull_request, full matrix on merge_group / main push.
 */

export const JS_TEST_SHARD_COUNT = 3;
export const JS_GATE_JOB_NAME = 'JavaScript/TypeScript';
export const JS_SHARD_MAX_MINUTES = 15;

/** @typedef {'pull_request' | 'merge_group' | 'push' | string} CiEvent */

/**
 * @param {CiEvent} eventName
 */
export function jsPostgresLaneEnabled(eventName) {
  return eventName === 'merge_group' || eventName === 'push';
}

/**
 * @param {CiEvent} eventName
 */
export function jsEveLaneEnabled(eventName) {
  return eventName === 'merge_group';
}

/**
 * Nightly / manual Playwright launch funnel (not PR critical path).
 * @param {CiEvent} eventName
 */
export function jsPlaywrightLaneEnabled(eventName) {
  return eventName === 'schedule' || eventName === 'workflow_dispatch';
}

/**
 * @param {number} shard
 * @param {number} [total]
 */
export function assertShardIndex(shard, total = JS_TEST_SHARD_COUNT) {
  if (!Number.isInteger(shard) || shard < 1 || shard > total) {
    throw new Error(`Invalid JS test shard ${shard}/${total}`);
  }
}