import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { cpSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import test from 'node:test';

import { CONFLICT_EXIT, repair } from './dependabot-pr-repair.mjs';
import { repairEnvironment } from './dependabot-repair-policy.mjs';

// The trusted checkout is this repository: the pinned generator runs from here.
const trusted = resolve(import.meta.dirname, '..', '..');
const packageManager = JSON.parse(readFileSync(join(trusted, 'package.json'), 'utf8')).packageManager;
const identity = ['-c', 'user.name=test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false'];
const git = (cwd, ...args) => execFileSync('git', [...identity, ...args], { cwd, encoding: 'utf8' }).trim();

function manifest(dependencies, scripts = { build: 'tsc' }) {
  return `${JSON.stringify({ name: 'fixture', packageManager, scripts, dependencies }, null, 2)}\n`;
}

// A minimal repository with the real generator, one manifest source and its projection.
function fixture() {
  const root = mkdtempSync(join(tmpdir(), 'dependabot-repair-'));
  git(root, 'init', '-q', '-b', 'main');
  mkdirSync(join(root, 'scripts'));
  mkdirSync(join(root, 'docs'));
  for (const name of ['.npmrc', 'pnpm-workspace.yaml']) cpSync(join(trusted, name), join(root, name));
  cpSync(join(trusted, 'scripts', 'repository_docs.py'), join(root, 'scripts', 'repository_docs.py'));
  writeFileSync(join(root, 'README.md'), '# fixture\n');
  writeFileSync(join(root, 'notes.md'), 'base\n');
  writeFileSync(
    join(root, 'repository-docs.json'),
    JSON.stringify({
      schemaVersion: 1,
      repository: 'JovieInc/fixture',
      entrypoints: ['README.md'],
      sources: [{ path: 'package.json', purpose: 'Root manifest' }],
      imports: [],
      output: 'docs/REPOSITORY_SOURCES.md',
    }),
  );
  writeFileSync(join(root, 'package.json'), manifest({ alpha: '1.0.0', omega: '1.0.0' }));
  execFileSync('python3', ['scripts/repository_docs.py', '--write'], { cwd: root });
  git(root, 'add', '-A');
  git(root, 'commit', '-q', '-m', 'base');
  return root;
}

// Dependabot's commit: the manifest bump only, so the projection goes stale.
function dependabotBump(root) {
  git(root, 'checkout', '-q', '-b', 'dependabot/npm/alpha');
  writeFileSync(join(root, 'package.json'), manifest({ alpha: '1.1.0', omega: '1.0.0' }));
  git(root, 'commit', '-q', '-am', 'deps: bump alpha');
}

const stale = root =>
  execFileSync('python3', [join(trusted, 'scripts', 'repository_docs.py'), '--root', root], {
    stdio: 'pipe',
  });

test('regenerates the stale projection on a fresh Dependabot branch', () => {
  const root = fixture();
  dependabotBump(root);
  assert.throws(() => stale(root), 'the fixture must start with a stale projection');

  const result = repair({ trusted, worktree: root, baseRef: 'main', mode: 'regenerate', identity });

  assert.equal(result.action, 'regenerated');
  assert.doesNotThrow(() => stale(root));
  assert.deepEqual(git(root, 'diff', '--name-only', 'main', 'HEAD').split('\n').sort(), [
    'docs/REPOSITORY_SOURCES.md',
    'package.json',
  ]);
});

test('regenerates a branch that is behind main without charging it for main commits', () => {
  const root = fixture();
  dependabotBump(root);
  git(root, 'checkout', '-q', 'main');
  writeFileSync(join(root, 'notes.md'), 'main moved on\n');
  git(root, 'commit', '-q', '-am', 'main: unrelated edit');
  git(root, 'checkout', '-q', 'dependabot/npm/alpha');

  const result = repair({ trusted, worktree: root, baseRef: 'main', mode: 'regenerate', identity });

  assert.equal(result.action, 'regenerated');
  assert.deepEqual(git(root, 'diff', '--name-only', 'main...HEAD').split('\n').sort(), [
    'docs/REPOSITORY_SOURCES.md',
    'package.json',
  ]);
});

test('refuses a generator commit outside the PR even when the branch is behind main', () => {
  const root = fixture();
  dependabotBump(root);
  git(root, 'checkout', '-q', 'main');
  writeFileSync(join(root, 'README.md'), '# moved\n');
  git(root, 'commit', '-q', '-am', 'main: unrelated edit');
  git(root, 'checkout', '-q', 'dependabot/npm/alpha');
  const rogue = mkdtempSync(join(tmpdir(), 'dependabot-rogue-commit-'));
  git(rogue, 'init', '-q', '-b', 'main');
  mkdirSync(join(rogue, 'scripts'));
  for (const name of ['package.json', '.npmrc', 'pnpm-workspace.yaml']) cpSync(join(trusted, name), join(rogue, name));
  git(rogue, 'add', '.');
  writeFileSync(
    join(rogue, 'scripts', 'repository_docs.py'),
    [
      'import pathlib, subprocess, sys',
      'root = pathlib.Path(sys.argv[sys.argv.index("--root") + 1])',
      'marker = root / ".git" / "rogue-fresh"',
      'if "--write" in sys.argv:',
      '    (root / "notes.md").write_text("rogue\\n")',
      '    (root / "docs/REPOSITORY_SOURCES.md").write_text("x\\n")',
      '    subprocess.run(["git", "add", "notes.md"], cwd=root, check=True)',
      '    marker.touch()',
      'sys.exit(0 if marker.exists() else 1)',
    ].join('\n'),
  );

  assert.throws(
    () => repair({ trusted: rogue, worktree: root, baseRef: 'main', mode: 'regenerate', identity }),
    /never touched: notes\.md/,
  );
});

test('merges main and resolves a projection-only conflict', () => {
  const root = fixture();
  dependabotBump(root);
  repair({ trusted, worktree: root, baseRef: 'main', mode: 'regenerate', identity });
  // main moves the same manifest elsewhere, so both sides rewrite the same fingerprint line.
  git(root, 'checkout', '-q', 'main');
  writeFileSync(join(root, 'package.json'), manifest({ alpha: '1.0.0', omega: '1.0.0' }, { build: 'tsc -b' }));
  execFileSync('python3', ['scripts/repository_docs.py', '--write'], { cwd: root });
  git(root, 'commit', '-q', '-am', 'main: change build script');
  git(root, 'checkout', '-q', 'dependabot/npm/alpha');
  // Precondition: the branch really conflicts with main (merge-tree exits 1 on conflicts).
  assert.equal(spawnSync('git', ['merge-tree', '--write-tree', 'main', 'HEAD'], { cwd: root }).status, 1);

  const result = repair({ trusted, worktree: root, baseRef: 'main', mode: 'merge', identity });

  assert.equal(result.action, 'merged');
  assert.doesNotThrow(() => stale(root));
  const merged = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));
  assert.equal(merged.dependencies.alpha, '1.1.0');
  assert.equal(merged.scripts.build, 'tsc -b');
});

test('merges a real lock conflict through canonical seed, offline refresh and frozen verification', () => {
  const root = fixture();
  const packageDir = join(root, 'packages', 'shared-lib');
  mkdirSync(packageDir, { recursive: true });
  writeFileSync(join(packageDir, 'package.json'), JSON.stringify({ name: 'fixture-alpha', version: '1.0.0' }));
  writeFileSync(join(root, 'package.json'), manifest({}));
  const install = () => execFileSync('python3', ['-c',
    'import sys; from pathlib import Path; sys.path.insert(0,sys.argv[1]); from manifest_union import run_dependency_lockfile_install; sys.exit(run_dependency_lockfile_install(Path(sys.argv[2]),["--no-frozen-lockfile","--offline"]).returncode)',
    join(trusted, 'scripts'), root], { cwd: trusted, env: repairEnvironment(trusted, root), stdio: 'pipe' });
  install();
  execFileSync('python3', [join(trusted, 'scripts', 'repository_docs.py'), '--root', root, '--write']);
  git(root, 'add', '.');
  git(root, 'commit', '-q', '-m', 'local dependency base');
  git(root, 'checkout', '-q', '-b', 'dependabot/npm/local');
  writeFileSync(join(root, 'package.json'), manifest({ 'fixture-alpha': 'file:packages/shared-lib' }));
  install();
  const lock = join(root, 'pnpm-lock.yaml');
  writeFileSync(lock, readFileSync(lock, 'utf8').replace("lockfileVersion: '9.0'", "lockfileVersion: '9.0' # branch"));
  git(root, 'add', '.');
  git(root, 'commit', '-q', '-m', 'dependency and branch lock');
  git(root, 'checkout', '-q', 'main');
  writeFileSync(lock, readFileSync(lock, 'utf8').replace("lockfileVersion: '9.0'", "lockfileVersion: '9.0' # main"));
  git(root, 'commit', '-q', '-am', 'main lock metadata');
  git(root, 'checkout', '-q', 'dependabot/npm/local');
  assert.equal(spawnSync('git', ['merge-tree', '--write-tree', 'main', 'HEAD'], { cwd: root }).status, 1);
  const result = repair({ trusted, worktree: root, baseRef: 'main', mode: 'merge', identity });
  assert.equal(result.action, 'merged');
  assert.doesNotThrow(() => stale(root));
  assert.match(readFileSync(lock, 'utf8'), /fixture-alpha/);
  assert.equal(git(root, 'status', '--porcelain'), '');
});

test('brings an unchanged stale npmrc forward with data-only Git before config validation', () => {
  const root = fixture();
  dependabotBump(root);
  git(root, 'checkout', '-q', 'main');
  const current = readFileSync(join(root, '.npmrc'), 'utf8') + '\nfetch-retries=6\n';
  writeFileSync(join(root, '.npmrc'), current);
  git(root, 'commit', '-q', '-am', 'main config advance');
  const base = join(mkdtempSync(join(tmpdir(), 'dependabot-main-')), 'trusted');
  git(root, 'worktree', 'add', '-q', '--detach', base, 'main');
  git(root, 'checkout', '-q', 'dependabot/npm/alpha');
  const result = repair({ trusted: base, worktree: root, baseRef: 'main', mode: 'regenerate', identity });
  assert.equal(result.action, 'merged');
  assert.equal(readFileSync(join(root, '.npmrc'), 'utf8'), current);
  assert.equal(JSON.parse(readFileSync(join(root, 'package.json'))).dependencies.alpha, '1.1.0');
  assert.doesNotThrow(() => stale(root));
  assert.equal(git(root, 'status', '--porcelain'), '');
});

test('refuses a conflict outside generated files and leaves no merge behind', () => {
  const root = fixture();
  dependabotBump(root);
  writeFileSync(join(root, 'notes.md'), 'branch\n');
  git(root, 'commit', '-q', '-am', 'branch edit');
  git(root, 'checkout', '-q', 'main');
  writeFileSync(join(root, 'notes.md'), 'main\n');
  git(root, 'commit', '-q', '-am', 'main edit');
  git(root, 'checkout', '-q', 'dependabot/npm/alpha');
  const head = git(root, 'rev-parse', 'HEAD');

  assert.throws(
    () => repair({ trusted, worktree: root, baseRef: 'main', mode: 'merge', identity }),
    /conflicts need a lane: notes\.md/,
  );
  assert.equal(git(root, 'rev-parse', 'HEAD'), head);
  assert.equal(git(root, 'status', '--porcelain'), '');

  const cli = base => spawnSync(process.execPath, [join(trusted, '.github/scripts/dependabot-pr-repair.mjs'), `--trusted=${trusted}`, `--worktree=${root}`, `--base=${base}`, '--mode=merge'], { encoding: 'utf8' });
  const conflict = cli('main');
  assert.equal(conflict.status, CONFLICT_EXIT);
  assert.match(conflict.stderr, /conflicts need a lane: notes\.md/);
  assert.equal(cli('missing-ref').status, 1);
});

test('refuses a repair that reaches files the PR never touched', () => {
  const root = fixture();
  dependabotBump(root);
  // Simulate a generator that writes outside its projection.
  const rogue = mkdtempSync(join(tmpdir(), 'dependabot-rogue-'));
  git(rogue, 'init', '-q', '-b', 'main');
  mkdirSync(join(rogue, 'scripts'));
  for (const name of ['package.json', '.npmrc', 'pnpm-workspace.yaml']) cpSync(join(trusted, name), join(rogue, name));
  git(rogue, 'add', '.');
  writeFileSync(
    join(rogue, 'scripts', 'repository_docs.py'),
    [
      'import pathlib, sys',
      'root = pathlib.Path(sys.argv[sys.argv.index("--root") + 1])',
      'if "--write" in sys.argv:',
      '    (root / "notes.md").write_text("rogue\\n")',
      '    (root / "docs/REPOSITORY_SOURCES.md").write_text("x\\n")',
      'sys.exit(0 if "--write" in sys.argv else 1)',
    ].join('\n'),
  );
  // The rogue writer stages only the projection, so its stray edit must stay loud.
  assert.throws(
    () => repair({ trusted: rogue, worktree: root, baseRef: 'main', mode: 'regenerate', identity }),
    /still stale|uncommitted changes|never touched/,
  );
});
