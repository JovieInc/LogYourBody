import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import {
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import test from 'node:test';
import {
  assertRubyPresent,
  bootstrap,
  installCorrectionLedgerMergeDriver,
  installGitHooks,
  maybeRunCli,
} from './codex-setup.mjs';

function fixture(t, behavior = '') {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'jovie-codex-')));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  mkdirSync(join(root, 'bin'));
  symlinkSync(process.execPath, join(root, 'bin/node'));
  writeFileSync(join(root, '.nvmrc'), process.versions.node);
  writeFileSync(join(root, 'package.json'), JSON.stringify({ packageManager: 'pnpm@9.15.9' }));
  writeFileSync(join(root, 'pnpm-lock.yaml'), 'preserve lock');
  writeFileSync(join(root, '.env.local'), 'preserve environment');
  writeFileSync(
    join(root, 'bin/pnpm'),
    `#!/bin/bash
set -eu
if [[ "$*" == '--version' ]]; then
  ${behavior || "echo '9.15.9'"}
  exit 0
fi
if [[ "$*" == 'exec husky' ]]; then
  git config core.hooksPath .husky
  printf 'husky\\n' > "$PWD/husky-receipt"
  exit 0
fi
printf '%s\\n' "$PWD" "$*" "$PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD" "\${ONNXRUNTIME_NODE_INSTALL:-unset}" > "$PWD/install-receipt"
exit "\${INSTALL_STATUS:-0}"
`,
    { mode: 0o755 },
  );
  return { root, env: { PATH: `${join(root, 'bin')}:/usr/bin:/bin` } };
}

function armHookLayout(root) {
  mkdirSync(join(root, 'scripts/hooks'), { recursive: true });
  mkdirSync(join(root, '.husky'), { recursive: true });
  for (const name of ['pre-commit', 'pre-push']) {
    writeFileSync(join(root, `.husky/${name}`), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  }
  copyFileSync(resolve('scripts/hooks/verify-git-hooks.sh'), join(root, 'scripts/hooks/verify-git-hooks.sh'));
}

test('bootstrap requires Ruby for shared-lib guard parity', (t) => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'jovie-codex-ruby-')));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  assert.throws(
    () => assertRubyPresent({ cwd: root, encoding: 'utf8', env: { PATH: '/empty' } }),
    /Ruby is required/,
  );
  assertRubyPresent({ cwd: root, encoding: 'utf8', env: process.env });
});

test('installs the correction ledger merge driver in a git checkout', (t) => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'jovie-codex-driver-')));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...process.env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  assert.equal(installCorrectionLedgerMergeDriver(root, options.env), false);
  execFileSync('git', ['init'], options);
  assert.equal(installCorrectionLedgerMergeDriver(root, options.env), true);
  assert.equal(
    execFileSync(
      'git',
      ['config', '--local', '--get', 'merge.correction-ledger.driver'],
      options,
    ).trim(),
    'node scripts/correction-classifier.mjs --merge-driver %O %A %B',
  );
});

test('propagates merge driver configuration failures and signals', (t) => {
  for (const [behavior, expected] of [
    ['exit 42', /merge driver was not installed \(42\)/],
    ['kill -TERM $$', /merge driver was not installed \(SIGTERM\)/],
  ]) {
    const { root, env } = fixture(t);
    writeFileSync(
      join(root, 'bin/git'),
      `#!/bin/bash\nif [[ "$1" == 'rev-parse' ]]; then exit 0; fi\n${behavior}\n`,
      { mode: 0o755 },
    );
    assert.throws(() => installCorrectionLedgerMergeDriver(root, env), expected);
  }
});

test('handles missing git and reports its disappearance after the checkout probe', (t) => {
  const { root } = fixture(t);
  assert.equal(installCorrectionLedgerMergeDriver(root, { PATH: join(root, 'missing') }), false);
  writeFileSync(join(root, 'bin/git'), '#!/bin/bash\n/bin/rm -- "$0"\n', { mode: 0o755 });
  assert.throws(() => installCorrectionLedgerMergeDriver(root, { PATH: join(root, 'bin') }), {
    code: 'ENOENT',
  });
});

test('the successful CLI installs dependencies and the merge driver in its own checkout', (t) => {
  const { root, env } = fixture(t);
  mkdirSync(join(root, 'scripts'));
  mkdirSync(join(root, 'nested'));
  copyFileSync(resolve('scripts/codex-setup.mjs'), join(root, 'scripts/codex-setup.mjs'));
  armHookLayout(root);
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  execFileSync('git', ['config', 'commit.gpgsign', 'false'], options);
  const result = spawnSync(process.execPath, [join(root, 'scripts/codex-setup.mjs')], {
    ...options,
    cwd: join(root, 'nested'),
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(
    readFileSync(join(root, 'install-receipt'), 'utf8'),
    `${root}\ninstall --frozen-lockfile --prefer-offline\n1\nunset\n`,
  );
  assert.equal(
    execFileSync(
      'git',
      ['config', '--local', '--get', 'merge.correction-ledger.driver'],
      options,
    ).trim(),
    'node scripts/correction-classifier.mjs --merge-driver %O %A %B',
  );
  assert.equal(
    execFileSync('git', ['config', '--get', 'core.hooksPath'], options).trim(),
    '.husky',
  );
});

test('installs frozen dependencies in the repository without touching environment or lockfiles', (t) => {
  const { root, env } = fixture(t);
  bootstrap(root, env);
  assert.equal(
    readFileSync(join(root, 'install-receipt'), 'utf8'),
    `${root}\ninstall --frozen-lockfile --prefer-offline\n1\nunset\n`,
  );
  assert.equal(readFileSync(join(root, '.env.local'), 'utf8'), 'preserve environment');
  assert.equal(readFileSync(join(root, 'pnpm-lock.yaml'), 'utf8'), 'preserve lock');
});


test('installGitHooks skips when the directory is not a git checkout', (t) => {
  const { root, env } = fixture(t);
  assert.equal(installGitHooks(root, env), false);
});

test('Codex setup in a git checkout installs husky and fails if pre-push is missing', (t) => {
  const { root, env } = fixture(t);
  mkdirSync(join(root, 'scripts/hooks'), { recursive: true });
  mkdirSync(join(root, '.husky'), { recursive: true });
  writeFileSync(join(root, '.husky/pre-commit'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  copyFileSync(resolve('scripts/hooks/verify-git-hooks.sh'), join(root, 'scripts/hooks/verify-git-hooks.sh'));
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  execFileSync('git', ['config', 'commit.gpgsign', 'false'], options);
  assert.throws(() => bootstrap(root, options.env), /pre-push is missing|git hook verify failed/);
});

test('Codex setup in a git checkout fails if pre-commit is missing', (t) => {
  const { root, env } = fixture(t);
  mkdirSync(join(root, 'scripts/hooks'), { recursive: true });
  mkdirSync(join(root, '.husky'), { recursive: true });
  writeFileSync(join(root, '.husky/pre-push'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  copyFileSync(resolve('scripts/hooks/verify-git-hooks.sh'), join(root, 'scripts/hooks/verify-git-hooks.sh'));
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  execFileSync('git', ['config', 'commit.gpgsign', 'false'], options);
  assert.throws(() => bootstrap(root, options.env), /pre-commit is missing|git hook verify failed/);
});

test('Codex setup in a git checkout arms core.hooksPath and the pre-push hook', (t) => {
  const { root, env } = fixture(t);
  armHookLayout(root);
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  execFileSync('git', ['config', 'commit.gpgsign', 'false'], options);
  bootstrap(root, options.env);
  assert.equal(readFileSync(join(root, 'husky-receipt'), 'utf8').trim(), 'husky');
  assert.equal(execFileSync('git', ['config', '--get', 'core.hooksPath'], options).trim(), '.husky');
});

test('maybeRunCli only bootstraps when this file is the process entrypoint', (t) => {
  const { root, env } = fixture(t);
  armHookLayout(root);
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  execFileSync('git', ['config', 'commit.gpgsign', 'false'], options);
  const modulePath = realpathSync(resolve('scripts/codex-setup.mjs'));
  assert.equal(maybeRunCli({ argv: [process.execPath], modulePath, root, env: options.env }), false);
  assert.equal(
    maybeRunCli({ argv: [process.execPath, realpathSync(resolve('scripts/codex-setup.test.mjs'))], modulePath, root, env: options.env }),
    false,
  );
  assert.equal(
    maybeRunCli({ argv: [process.execPath, modulePath], modulePath, root, env: options.env }),
    true,
  );
  assert.equal(execFileSync('git', ['config', '--get', 'core.hooksPath'], options).trim(), '.husky');
});

test('installGitHooks fails closed when husky exits nonzero', (t) => {
  const { root, env } = fixture(t);
  armHookLayout(root);
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  writeFileSync(
    join(root, 'bin/pnpm'),
    `#!/bin/bash
if [[ "$*" == '--version' ]]; then echo '9.15.9'; exit 0; fi
if [[ "$*" == 'exec husky' ]]; then exit 42; fi
exit 0
`,
    { mode: 0o755 },
  );
  assert.throws(() => installGitHooks(root, options.env), /husky hook install failed \(42\)/);
});

test('installGitHooks fails closed when core.hooksPath cannot be set', (t) => {
  const { root, env } = fixture(t);
  armHookLayout(root);
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  const realGit = execFileSync('which', ['git'], { encoding: 'utf8' }).trim();
  writeFileSync(
    join(root, 'bin/pnpm'),
    `#!/bin/bash
if [[ "$*" == '--version' ]]; then echo '9.15.9'; exit 0; fi
if [[ "$*" == 'exec husky' ]]; then exit 0; fi
exit 0
`,
    { mode: 0o755 },
  );
  writeFileSync(
    join(root, 'bin/git'),
    `#!/bin/bash
if [[ "$*" == 'config core.hooksPath .husky' ]]; then exit 42; fi
exec ${JSON.stringify(realGit)} "$@"
`,
    { mode: 0o755 },
  );
  assert.throws(() => installGitHooks(root, options.env), /core.hooksPath was not set \(42\)/);
});

test('installGitHooks propagates husky, hooksPath, and verify failures and signals', (t) => {
  const realGit = execFileSync('which', ['git'], { encoding: 'utf8' }).trim();

  const { root: missingPnpmRoot, env: missingPnpmEnv } = fixture(t);
  execFileSync('git', ['init', '--quiet'], {
    cwd: missingPnpmRoot,
    env: { ...missingPnpmEnv, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  });
  assert.throws(
    () => installGitHooks(missingPnpmRoot, { PATH: '/usr/bin:/bin' }),
    { code: 'ENOENT' },
  );

  for (const [script, expected] of [
    [
      `#!/bin/bash
if [[ "$*" == '--version' ]]; then echo '9.15.9'; exit 0; fi
if [[ "$*" == 'exec husky' ]]; then kill -TERM $$; fi
exit 0
`,
      /husky hook install failed \(SIGTERM\)/,
    ],
  ]) {
    const { root, env } = fixture(t);
    armHookLayout(root);
    const options = {
      cwd: root,
      encoding: 'utf8',
      env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
    };
    execFileSync('git', ['init', '--quiet'], options);
    writeFileSync(join(root, 'bin/pnpm'), script, { mode: 0o755 });
    assert.throws(() => installGitHooks(root, options.env), expected);
  }

  const { root, env } = fixture(t);
  armHookLayout(root);
  const options = {
    cwd: root,
    encoding: 'utf8',
    env: { ...env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], options);
  writeFileSync(
    join(root, 'bin/pnpm'),
    `#!/bin/bash
if [[ "$*" == '--version' ]]; then echo '9.15.9'; exit 0; fi
if [[ "$*" == 'exec husky' ]]; then exit 0; fi
exit 0
`,
    { mode: 0o755 },
  );
  writeFileSync(
    join(root, 'bin/git'),
    `#!/bin/bash
if [[ "$*" == 'config core.hooksPath .husky' ]]; then kill -TERM $$; fi
exec ${JSON.stringify(realGit)} "$@"
`,
    { mode: 0o755 },
  );
  assert.throws(() => installGitHooks(root, options.env), /core.hooksPath was not set \(SIGTERM\)/);

  const verifyFixture = fixture(t);
  armHookLayout(verifyFixture.root);
  const verifyOptions = {
    cwd: verifyFixture.root,
    encoding: 'utf8',
    env: { ...verifyFixture.env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  };
  execFileSync('git', ['init', '--quiet'], verifyOptions);
  writeFileSync(join(verifyFixture.root, 'scripts/hooks/verify-git-hooks.sh'), '#!/bin/bash\nkill -TERM $$\n', {
    mode: 0o755,
  });
  assert.throws(
    () => installGitHooks(verifyFixture.root, verifyOptions.env),
    /git hook verify failed \(SIGTERM\)/,
  );
});

test('rejects a runtime mismatch before running the installer', (t) => {
  const { root, env } = fixture(t);
  writeFileSync(join(root, '.nvmrc'), '0.0.0');
  assert.throws(() => bootstrap(root, env), /Expected Node/);
});

test('requires an exact pnpm pin', (t) => {
  const { root, env } = fixture(t);
  for (const packageManager of [undefined, 'npm@10.0.0', 'pnpm@latest']) {
    writeFileSync(join(root, 'package.json'), JSON.stringify({ packageManager }));
    assert.throws(() => bootstrap(root, env), /exact pnpm/);
  }
});

test('fails closed on missing pnpm, wrong package manager, and failed version probe', (t) => {
  for (const behavior of ["echo '10.0.0'", 'exit 7']) {
    const { root, env } = fixture(t, behavior);
    assert.throws(() => bootstrap(root, env), /pnpm must resolve/);
  }
  const { root } = fixture(t);
  assert.throws(
    () => bootstrap(root, { PATH: `${join(root, 'missing')}:/usr/bin:/bin` }),
    /ENOENT/,
  );
});

test('propagates installer failures and signals', (t) => {
  const { root, env } = fixture(t);
  assert.throws(() => bootstrap(root, { ...env, INSTALL_STATUS: '42' }), /failed \(42\)/);
  writeFileSync(
    join(root, 'bin/pnpm'),
    '#!/bin/bash\nif [[ "$*" == "--version" ]]; then echo 9.15.9; else kill -TERM $$; fi\n',
    { mode: 0o755 },
  );
  assert.throws(() => bootstrap(root, env), /SIGTERM/);
});

test('reports executable disappearance between probe and install', (t) => {
  const { root, env } = fixture(t, 'echo 9.15.9; rm -- "$0"');
  assert.throws(() => bootstrap(root, env), /ENOENT/);
});

test('secret-free SessionStart uses the dependency lane and emits valid hook JSON from any cwd', (t) => {
  const { root, env } = fixture(t);
  mkdirSync(join(root, 'scripts'));
  mkdirSync(join(root, 'nested'));
  for (const name of ['codex-setup.sh', 'codex-setup.mjs'])
    copyFileSync(resolve('scripts', name), join(root, 'scripts', name));

  const result = spawnSync('bash', [join(root, 'scripts/codex-setup.sh'), '--codex-hook'], {
    cwd: join(root, 'nested'),
    encoding: 'utf8',
    input: '{}',
    env: { ...env, PATH: `${env.PATH}:${process.env.PATH}`, NVM_DIR: join(root, 'missing') },
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(JSON.parse(result.stdout).hookSpecificOutput.hookEventName, 'SessionStart');
  assert.match(JSON.parse(result.stdout).hookSpecificOutput.additionalContext, /secret-free/);
});

test('the CLI exits nonzero when the frozen dependency installation fails', (t) => {
  const { root, env } = fixture(t);
  mkdirSync(join(root, 'scripts'));
  copyFileSync(resolve('scripts/codex-setup.mjs'), join(root, 'scripts/codex-setup.mjs'));
  symlinkSync(root, join(root, 'linked-root'));
  const result = spawnSync(process.execPath, [join(root, 'linked-root/scripts/codex-setup.mjs')], {
    encoding: 'utf8',
    env: { ...env, INSTALL_STATUS: '42' },
  });
  assert.equal(result.status, 1);
  assert.match(result.stderr, /pnpm install failed/);
});

test('desktop actions select the repository and forward arguments without reinstalling', (t) => {
  const { root, env } = fixture(t);
  mkdirSync(join(root, 'scripts'));
  mkdirSync(join(root, 'nested'));
  copyFileSync(resolve('scripts/codex-setup.sh'), join(root, 'scripts/codex-setup.sh'));
  writeFileSync(join(root, 'bin/pnpm'), '#!/bin/bash\nprintf "%s\\n" "$PWD" "$*"\n', {
    mode: 0o755,
  });
  const options = {
    cwd: join(root, 'nested'),
    encoding: 'utf8',
    env: { ...env, NVM_DIR: join(root, 'missing') },
  };
  const result = spawnSync(
    'bash',
    [join(root, 'scripts/codex-setup.sh'), '--run', 'test', '--bail'],
    options,
  );
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, `${root}\ntest --bail\n`);
  const invalid = spawnSync('bash', [join(root, 'scripts/codex-setup.sh'), '--run'], options);
  assert.equal(invalid.status, 2);
});

test('cleanup preserves dirty source, caches and Git metadata and rejects apply', (t) => {
  const { root, env } = fixture(t);
  const script = resolve('scripts/codex-cleanup.sh');
  const sentinels = ['source.txt', 'git-metadata', 'cached-build'];
  for (const name of sentinels) writeFileSync(join(root, name), 'preserve');
  for (const args of [[], ['--dry-run'], ['--codex-hook']]) {
    const result = spawnSync('bash', [script, ...args], {
      cwd: root,
      env,
      input: '{}',
      encoding: 'utf8',
    });
    assert.equal(result.status, 0, result.stderr);
    if (args.includes('--codex-hook'))
      assert.deepEqual(JSON.parse(result.stdout), { continue: true });
    for (const name of sentinels) assert.equal(readFileSync(join(root, name), 'utf8'), 'preserve');
  }
  assert.equal(spawnSync('bash', [script, '--apply'], { env }).status, 2);
});
