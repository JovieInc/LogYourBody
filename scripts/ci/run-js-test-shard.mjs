#!/usr/bin/env node
/**
 * Runs one parallel JS CI test shard (Vitest/Jest packages) with bounded heap and workers.
 */
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { assertShardIndex, JS_TEST_SHARD_COUNT } from '../lib/ci-js-lanes.mjs';
import { LYB_CI_VITEST_HEAP_MB, lybCiVitestWorkers } from '../lib/ci-vitest-workers.mjs';

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const shardArg = process.argv.find((arg) => arg.startsWith('--shard='));
const shard = Number(shardArg?.split('=')[1] ?? '');
assertShardIndex(shard);

const workers = lybCiVitestWorkers();
const vitestEnv = {
  ...process.env,
  NODE_OPTIONS: `--max-old-space-size=${LYB_CI_VITEST_HEAP_MB}`,
};

const run = (command, args, { env = process.env } = {}) => {
  execFileSync(command, args, { cwd: repoRoot, stdio: 'inherit', env });
};

const vitestShard = `${shard}/${JS_TEST_SHARD_COUNT}`;

if (shard === 1) {
  // Building the registry rewrites its generated files, so the committed copies must be
  // checked before turbo builds anything; the check inside its test task runs too late.
  run('pnpm', ['--filter', '@jovieinc/product-registry', 'generate:check']);
  run('pnpm', [
    'exec',
    'turbo',
    'run',
    'test',
    '--filter=@logyourbody/design-tokens',
    '--filter=@jovieinc/product-registry',
    '--filter=@logyourbody/customer-voice-email',
    '--filter=@jovie/ui',
  ]);
  run(
    'pnpm',
    ['--filter', '@logyourbody/shared-lib', 'exec', 'vitest', 'run', `--shard=${vitestShard}`, `--maxWorkers=${workers}`],
    { env: vitestEnv },
  );
  run('node', [
    '--test',
    '.github/scripts/ci-remediation.test.mjs',
    '.github/scripts/remediation-signal.test.mjs',
    '.github/scripts/lyb-uptime-probe.test.mjs',
    '.github/scripts/app-store-whats-new.test.mjs',
    '.github/scripts/web-production-smoke.test.mjs',
    '.github/scripts/verify-public-build-env.test.mjs',
    '.github/scripts/signing-expiry.test.mjs',
    '.github/scripts/signing-expiry-client.test.mjs',
    '.github/scripts/release-signing-provisioned.test.mjs',
  ]);
}

if (shard === 2) {
  run(
    'pnpm',
    ['--filter', '@logyourbody/shared-lib', 'exec', 'vitest', 'run', `--shard=${vitestShard}`, `--maxWorkers=${workers}`],
    { env: vitestEnv },
  );
  run('pnpm', ['--filter', 'logyourbody', 'exec', 'jest', '--runInBand', '--shard=1/2']);
  run('pnpm', ['--filter', 'logyourbody', 'exec', 'tsx', '--test', 'scripts/voice-adapters.test.ts']);
}

if (shard === 3) {
  run(
    'pnpm',
    ['--filter', '@logyourbody/shared-lib', 'exec', 'vitest', 'run', `--shard=${vitestShard}`, `--maxWorkers=${workers}`],
    { env: vitestEnv },
  );
  run('pnpm', ['--filter', 'logyourbody', 'exec', 'jest', '--runInBand', '--shard=2/2']);
  run('pnpm', [
    '--filter',
    'logyourbody',
    'exec',
    'tsx',
    '--conditions=react-server',
    '--test',
    'scripts/customer-voice.test.ts',
  ]);
  // Nightly runs these specs in a browser. Collecting them here makes a spec that cannot
  // load (or an empty project) fail the PR; --list starts no web server or browser.
  run('pnpm', ['test:launch-e2e', '--list']);
}

console.log(`JS test shard ${shard}/${JS_TEST_SHARD_COUNT} complete (vitest workers=${workers}, heapMb=${LYB_CI_VITEST_HEAP_MB})`);