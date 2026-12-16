/**
 * Cap Vitest fork workers so heap × workers fits hosted runner RAM with OS headroom.
 * LYB-INV-CI-001: do not raise heap to mask fan-out; bound workers instead ([JOV-16988]).
 */

const DEFAULT_HEAP_MB = 2048;
const DEFAULT_RUNNER_RAM_MB = 16_384;
const DEFAULT_HEADROOM_MB = 4096;

/**
 * @param {{
 *   heapMb?: number;
 *   runnerRamMb?: number;
 *   headroomMb?: number;
 *   cpuCount?: number;
 * }} [options]
 */
export function ciVitestMaxWorkers(options = {}) {
  const heapMb = options.heapMb ?? DEFAULT_HEAP_MB;
  const runnerRamMb = options.runnerRamMb ?? DEFAULT_RUNNER_RAM_MB;
  const headroomMb = options.headroomMb ?? DEFAULT_HEADROOM_MB;
  const cpuCount = options.cpuCount ?? 4;
  if (heapMb <= 0 || runnerRamMb <= headroomMb) {
    throw new Error('ciVitestMaxWorkers: invalid heap or runner RAM');
  }
  const budget = Math.floor((runnerRamMb - headroomMb) / heapMb);
  return Math.max(1, Math.min(cpuCount, budget));
}

export const LYB_CI_VITEST_HEAP_MB = DEFAULT_HEAP_MB;
export const LYB_CI_VITEST_WORKER_CAP = 2;

/**
 * Workers used in GitHub Actions js test shards (hard cap keeps shards under RAM envelope).
 * @param {{ cpuCount?: number }} [options]
 */
export function lybCiVitestWorkers(options = {}) {
  return Math.min(LYB_CI_VITEST_WORKER_CAP, ciVitestMaxWorkers(options));
}