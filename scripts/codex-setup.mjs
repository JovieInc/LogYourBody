#!/usr/bin/env node
// Dependency-only bootstrap shared by local worktrees and Codex Cloud.
import { spawnSync } from 'node:child_process';
import { chmodSync, readFileSync, realpathSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const RUBY_REQUIRED_MESSAGE =
  'Ruby is required for shared-lib guard tests (fastlane/release scripts). Install Ruby before pnpm test or git push.';

export function assertRubyPresent(options) {
  const ruby = spawnSync('ruby', ['--version'], { ...options, stdio: 'pipe' });
  if (ruby.error || ruby.status !== 0) {
    throw new Error(RUBY_REQUIRED_MESSAGE);
  }
}

export function bootstrap(root, env = process.env) {
  const pin = readFileSync(resolve(root, '.nvmrc'), 'utf8').trim();
  const pkg = JSON.parse(readFileSync(resolve(root, 'package.json'), 'utf8'));
  if (process.version !== `v${pin}`) {
    throw new Error(
      `Expected Node ${pin}; got ${process.version}. Activate the pinned runtime first.`,
    );
  }
  if (!/^pnpm@\d+\.\d+\.\d+$/u.test(pkg.packageManager ?? '')) {
    throw new Error('Expected an exact pnpm version in package.json packageManager.');
  }
  const options = { cwd: root, env, encoding: 'utf8' };
  assertRubyPresent(options);
  const version = spawnSync('pnpm', ['--version'], options);
  if (version.error) throw version.error;
  if (version.status !== 0 || version.stdout.trim() !== pkg.packageManager.slice(5)) {
    throw new Error(
      `pnpm must resolve ${pkg.packageManager}; dependency install was not attempted.`,
    );
  }
  const install = spawnSync('pnpm', ['install', '--frozen-lockfile', '--prefer-offline'], {
    ...options,
    env: { ...env, PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD: '1' },
    stdio: 'inherit',
  });
  if (install.error) throw install.error;
  if (install.status !== 0)
    throw new Error(`pnpm install failed (${install.status ?? install.signal}).`);
  installGitHooks(root, env);
}

export function installGitHooks(root, env = process.env) {
  const options = { cwd: root, env, encoding: 'utf8' };
  const probe = spawnSync('git', ['rev-parse', '--show-toplevel'], options);
  if (probe.status !== 0) return false;
  const husky = spawnSync('pnpm', ['exec', 'husky'], { ...options, stdio: 'inherit' });
  if (husky.error) throw husky.error;
  if (husky.status !== 0) {
    throw new Error(`husky hook install failed (${husky.status ?? husky.signal}).`);
  }
  // Husky is the repo installer; also pin hooksPath to the tracked hooks so a
  // generated `.husky/_` wrapper path cannot silently disable pre-push.
  const config = spawnSync('git', ['config', 'core.hooksPath', '.husky'], options);
  if (config.error) throw config.error;
  if (config.status !== 0) {
    throw new Error(`core.hooksPath was not set (${config.status ?? config.signal}).`);
  }
  for (const name of ['pre-commit', 'pre-push']) {
    try {
      chmodSync(resolve(root, '.husky', name), 0o755);
    } catch (error) {
      if (error?.code !== 'ENOENT') throw error;
    }
  }
  const verify = spawnSync('bash', [resolve(root, 'scripts/hooks/verify-git-hooks.sh')], {
    ...options,
    stdio: 'inherit',
  });
  if (verify.error) throw verify.error;
  if (verify.status !== 0) {
    throw new Error(`git hook verify failed (${verify.status ?? verify.signal}).`);
  }
  return true;
}

export const CORRECTION_LEDGER_MERGE_DRIVER =
  'node scripts/correction-classifier.mjs --merge-driver %O %A %B';

export function installCorrectionLedgerMergeDriver(root, env = process.env) {
  const options = { cwd: root, env, encoding: 'utf8' };
  const probe = spawnSync('git', ['rev-parse', '--git-dir'], options);
  if (probe.status !== 0) return false;
  const config = spawnSync(
    'git',
    ['config', '--local', 'merge.correction-ledger.driver', CORRECTION_LEDGER_MERGE_DRIVER],
    options,
  );
  if (config.error) throw config.error;
  if (config.status !== 0) {
    throw new Error(
      `correction ledger merge driver was not installed (${config.status ?? config.signal}).`,
    );
  }
  return true;
}

export function runCli(root, env) {
  bootstrap(root, env);
  installCorrectionLedgerMergeDriver(root, env);
}

export function maybeRunCli({
  argv = process.argv,
  modulePath = fileURLToPath(import.meta.url),
  root = resolve(dirname(modulePath), '..'),
  env = process.env,
} = {}) {
  if (argv[1] && realpathSync(argv[1]) === modulePath) {
    runCli(root, env);
    return true;
  }
  return false;
}

maybeRunCli();
