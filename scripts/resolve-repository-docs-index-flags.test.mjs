import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';
import { fixture as dependencyFixture } from './resolve-repository-docs-dependency.test.mjs';

for (const mode of ['--refresh-lockfile', '--verify-lockfile']) {
  for (const bit of ['assume-unchanged', 'skip-worktree']) {
    test(`dependency repair ${mode} refuses ${bit} manifest edits during rendering`, (t) => {
      const f = dependencyFixture(t, '.npmrc', 'staged');
      const gitBinary = execFileSync('which', ['git'], { encoding: 'utf8' }).trim();
      const index = f.git('ls-files', '--stage');
      const projection = readFileSync(join(f.root, 'SOURCES.md'));
      f.git('update-index', `--${bit}`, 'package.json');
      writeFileSync(join(f.root, 'bin/git'), `#!/usr/bin/env python3
import subprocess, sys
from pathlib import Path
result = subprocess.run([${JSON.stringify(gitBinary)}, *sys.argv[1:]])
marker = Path('changed-once')
if sys.argv[1:] == ['show', ':package.json'] and not marker.exists():
    Path('package.json').write_text('{"dependencies":{"example":"3.0.0"}}\\n')
    marker.touch()
sys.exit(result.returncode)
`, { mode: 0o755 });
      const result = f.resolve(mode);
      assert.notEqual(result.status, 0, 'hidden edits must invalidate dependency verification');
      assert.match(result.stderr, /dependency inputs changed during projection generation/);
      assert.equal(f.git('ls-files', '--stage'), index);
      assert.deepEqual(readFileSync(join(f.root, 'SOURCES.md')), projection);
      assert.match(readFileSync(join(f.root, 'package.json'), 'utf8'), /3\.0\.0/);
      f.git('update-index', `--no-${bit}`, 'package.json');
      f.git('add', 'package.json');
      assert.equal(f.resolve(mode).status, 0, 'reviewed edits can be retried');
    });
    test(`dependency repair ${mode} refuses ${bit} lockfile rewrites`, (t) => {
      const f = dependencyFixture(t, '.npmrc', 'staged');
      const index = f.git('ls-files', '--stage');
      const outputs = ['pnpm-lock.yaml', 'SOURCES.md'].map((name) => readFileSync(join(f.root, name)));
      f.git('update-index', `--${bit}`, 'pnpm-lock.yaml');
      writeFileSync(join(f.root, 'pnpm-lock.yaml'), 'unverified resolution\n');
      assert.equal(f.git('diff', '--name-only', '--', 'pnpm-lock.yaml'), '', 'the bit hides the rewrite from git diff');
      writeFileSync(join(f.root, 'pnpm-lock.yaml'), outputs[0]);
      writeFileSync(join(f.root, 'bin/corepack'), `#!/usr/bin/env python3
from pathlib import Path
marker = Path('changed-once')
if not marker.exists():
    Path('pnpm-lock.yaml').write_text('unverified resolution\\n')
    marker.touch()
`, { mode: 0o755 });
      const result = f.resolve(mode);
      assert.notEqual(result.status, 0, 'hidden lockfile bytes cannot pass frozen verification');
      assert.match(result.stderr, /dependency inputs changed during verification/);
      assert.equal(f.git('ls-files', '--stage'), index);
      for (const [i, name] of ['pnpm-lock.yaml', 'SOURCES.md'].entries()) {
        assert.deepEqual(readFileSync(join(f.root, name)), outputs[i]);
        assert.deepEqual(Buffer.from(f.git('show', `:${name}`)), outputs[i]);
      }
      f.git('update-index', `--no-${bit}`, 'pnpm-lock.yaml');
      const retry = f.resolve(mode);
      assert.equal(retry.status, 0, retry.stderr);
      assert.deepEqual(readFileSync(join(f.root, 'pnpm-lock.yaml')), outputs[0]);
      const repairedIndex = f.git('ls-files', '--stage');
      assert.equal(f.resolve(mode).status, 0, 'reviewed frozen verification remains idempotent');
      assert.equal(f.git('ls-files', '--stage'), repairedIndex);
    });
  }
}

for (const mode of ['--refresh-lockfile', '--verify-lockfile']) {
  for (const bit of ['assume-unchanged', 'skip-worktree']) {
    test(`dependency repair ${mode} refuses ${bit} manifest edits during rendering`, (t) => {
      const f = dependencyFixture(t, '.npmrc', 'staged');
      const gitBinary = execFileSync('which', ['git'], { encoding: 'utf8' }).trim();
      const index = f.git('ls-files', '--stage');
      const outputs = ['pnpm-lock.yaml', 'SOURCES.md'].map((name) => readFileSync(join(f.root, name)));
      f.git('update-index', `--${bit}`, 'package.json');
      writeFileSync(join(f.root, 'bin/git'), `#!/usr/bin/env python3
import subprocess, sys
from pathlib import Path
result = subprocess.run([${JSON.stringify(gitBinary)}, *sys.argv[1:]])
marker = Path('changed-once')
if sys.argv[1:] == ['show', ':package.json'] and not marker.exists():
    Path('package.json').write_text('{"dependencies":{"example":"3.0.0"}}\\n')
    marker.touch()
sys.exit(result.returncode)
`, { mode: 0o755 });
      const result = f.resolve(mode);
      assert.notEqual(result.status, 0, 'hidden edits during rendering must invalidate verification');
      assert.match(result.stderr, /dependency inputs changed during projection generation/);
      assert.equal(f.git('ls-files', '--stage'), index);
      assert.match(readFileSync(join(f.root, 'package.json'), 'utf8'), /3\.0\.0/);
      for (const [i, name] of ['pnpm-lock.yaml', 'SOURCES.md'].entries()) {
        assert.deepEqual(readFileSync(join(f.root, name)), outputs[i]);
      }
      f.git('update-index', `--no-${bit}`, 'package.json');
      f.git('add', 'package.json');
      assert.equal(f.resolve(mode).status, 0, 'retry succeeds after reviewing the manifest');
      assert.match(f.git('show', ':SOURCES.md'), /"example": "3\.0\.0"/);
    });
  }
}
