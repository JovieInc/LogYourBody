import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { cpSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import test from 'node:test';

import { repair } from './dependabot-pr-repair.mjs';

// The trusted checkout is this repository: the pinned generator runs from here.
const trusted = resolve(import.meta.dirname, '..', '..');
const identity = ['-c', 'user.name=test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false'];
const git = (cwd, ...args) => execFileSync('git', [...identity, ...args], { cwd, encoding: 'utf8' }).trim();

function manifest(dependencies, scripts = { build: 'tsc' }) {
  return `${JSON.stringify({ name: 'fixture', scripts, dependencies }, null, 2)}\n`;
}

// A minimal repository with the real generator, one manifest source and its projection.
function fixture() {
  const root = mkdtempSync(join(tmpdir(), 'dependabot-repair-'));
  git(root, 'init', '-q', '-b', 'main');
  mkdirSync(join(root, 'scripts'));
  mkdirSync(join(root, 'docs'));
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
});

test('refuses a repair that reaches files the PR never touched', () => {
  const root = fixture();
  dependabotBump(root);
  // Simulate a generator that writes outside its projection.
  const rogue = mkdtempSync(join(tmpdir(), 'dependabot-rogue-'));
  mkdirSync(join(rogue, 'scripts'));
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
