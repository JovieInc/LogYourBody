import { execFileSync } from 'node:child_process';
import { cpSync, mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const resolver = fileURLToPath(new URL('./resolve-repository-docs.py', import.meta.url));
export const env = {
  ...Object.fromEntries(Object.entries(process.env).filter(([key]) => !key.startsWith('GIT_'))),
  GIT_CONFIG_NOSYSTEM: '1',
  GIT_CONFIG_GLOBAL: '/dev/null',
  GIT_AUTHOR_NAME: 'fixture',
  GIT_AUTHOR_EMAIL: 'fixture@example.invalid',
  GIT_COMMITTER_NAME: 'fixture',
  GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
};

const templates = new Map();

// Repositories with the same starting commits are built once and copied for each test.
// Builders turn off Git's background maintenance: its lock file can vanish during a copy.
export function copyTemplate(t, prefix, build) {
  if (!templates.has(prefix)) {
    const template = mkdtempSync(join(tmpdir(), `${prefix}template-`));
    process.once('exit', () => rmSync(template, { recursive: true, force: true }));
    build(template);
    templates.set(prefix, template);
  }
  const root = mkdtempSync(join(tmpdir(), prefix));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  cpSync(templates.get(prefix), root, { recursive: true });
  return root;
}

function openSourceMap(root) {
  const git = (...args) => execFileSync('git', args, { cwd: root, env, encoding: 'utf8' });
  const output = 'SOURCES.md';
  const generate = () => execFileSync('python3', [
    fileURLToPath(new URL('./repository_docs.py', import.meta.url)), '--root', root, '--write',
  ], { env });
  const commit = () => {
    git('add', '-A');
    git('commit', '-qm', 'fixture');
  };
  return { root, git, output, generate, commit };
}

export function sourceMapFixture(t) {
  return openSourceMap(copyTemplate(t, 'lyb-source-map-', (root) => {
    const { git, output, generate, commit } = openSourceMap(root);
    git('init', '-q', '-b', 'ours');
    git('config', 'core.hooksPath', '/dev/null');
    git('config', 'maintenance.auto', 'false');
    writeFileSync(join(root, 'README.md'), 'Local instructions\n');
    writeFileSync(join(root, 'repository-docs.json'), JSON.stringify({
      schemaVersion: 1, repository: 'example/app', entrypoints: ['README.md'],
      sources: [
        { path: 'a.txt', purpose: 'First fingerprint' },
        { path: 'b.txt', purpose: 'Second fingerprint' },
      ],
      imports: [], output,
    }));
    writeFileSync(join(root, 'a.txt'), 'base-a\n');
    writeFileSync(join(root, 'b.txt'), 'base-b\n');
    generate();
    commit();
    git('branch', 'theirs');
  }));
}

export function openManifestRepo(root) {
  const git = (...args) => execFileSync('git', args, { cwd: root, env, encoding: 'utf8' });
  const pkg = 'packages/shared-lib/package.json';
  const turbo = 'packages/shared-lib/turbo.json';
  const output = 'docs/REPOSITORY_SOURCES.md';
  const writeManifests = (testScript, inputs) => {
    mkdirSync(dirname(join(root, pkg)), { recursive: true });
    writeFileSync(join(root, pkg), `${JSON.stringify({
      name: 'shared',
      scripts: { test: testScript },
    }, null, 2)}\n`);
    writeFileSync(join(root, turbo), `{
  "extends": ["//"],
  "tasks": {
    "test": {
      "outputs": ["$TURBO_EXTENDS$"],
      "inputs": [
${inputs.map((item) => `        ${JSON.stringify(item)}`).join(',\n')}
      ]
    },
    "test:mutation": {
      "cache": false
    }
  }
}
`);
  };
  const project = () => execFileSync('python3', [
    fileURLToPath(new URL('./repository_docs.py', import.meta.url)), '--root', root, '--write',
  ], { env });
  const commit = (testScript, inputs, message) => {
    writeManifests(testScript, inputs);
    project();
    git('add', '.');
    git('commit', '-qm', message);
  };
  return { root, git, pkg, turbo, output, commit };
}

export function manifestRepo(t) {
  return openManifestRepo(copyTemplate(t, 'lyb-manifest-union-', (root) => {
    const { git, pkg, turbo, output, commit } = openManifestRepo(root);
    git('init', '-q', '-b', 'feature');
    git('config', 'core.hooksPath', '/dev/null');
    git('config', 'maintenance.auto', 'false');
    mkdirSync(join(root, 'docs'), { recursive: true });
    writeFileSync(join(root, 'README.md'), 'Local instructions\n');
    writeFileSync(join(root, 'NOTES.md'), 'Shared note\n');
    writeFileSync(join(root, 'repository-docs.json'), JSON.stringify({
      schemaVersion: 1,
      repository: 'example/app',
      entrypoints: ['README.md'],
      sources: [
        { path: pkg, purpose: 'Test wiring' },
        { path: turbo, purpose: 'Cache inputs' },
      ],
      imports: [],
      output,
    }));
    commit('node --test shared.test.mjs', ['$TURBO_DEFAULT$', 'shared.mjs', 'workflow.yml', 'workflow.yml'], 'base');
  }));
}
