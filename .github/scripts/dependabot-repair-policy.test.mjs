import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import test from 'node:test';
import { CONFLICT_EXIT } from './dependabot-pr-repair.mjs';
import { assertDataOnlyConfig, repairEnvironment, trustedPin } from './dependabot-repair-policy.mjs';

const source = resolve(import.meta.dirname, '../..');
const pin = JSON.parse(readFileSync(join(source, 'package.json'))).packageManager;
function fixture(t) {
  const root = mkdtempSync(join(tmpdir(), 'lyb-data-only-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const pair = ['trusted', 'worktree'].map(name => join(root, name));
  for (const dir of pair) {
    mkdirSync(dir);
    execFileSync('git', ['init', '-q', '-b', 'main'], { cwd: dir });
    writeFileSync(join(dir, 'package.json'), JSON.stringify({ name: 'fixture', packageManager: pin }));
    for (const name of ['.npmrc', 'pnpm-workspace.yaml']) cpSync(join(source, name), join(dir, name));
    execFileSync('git', ['add', '.'], { cwd: dir });
  }
  return { trusted: pair[0], worktree: pair[1] };
}

test('automated config boundary refuses changed toolchain, npmrc, workspace and plugins before pnpm', t => {
  for (const kind of ['packageManager', 'devEngines', 'configDependencies', 'executionEnv', '.npmrc', 'nested-npmrc', 'ignored-npmrc', 'workspace']) {
    const { trusted, worktree } = fixture(t);
    const path = join(worktree, 'package.json');
    const pkg = JSON.parse(readFileSync(path));
    if (kind === 'packageManager') pkg.packageManager = 'pnpm@1.0.0';
    if (kind === 'devEngines') pkg.devEngines = { packageManager: { name: 'npm', version: '1.0.0' } };
    if (kind === 'configDependencies') pkg.pnpm = { configDependencies: { 'pnpm-plugin-fixture': '1.0.0' } };
    if (kind === 'executionEnv') pkg.pnpm = { executionEnv: { nodeVersion: '1.0.0' } };
    writeFileSync(path, JSON.stringify(pkg));
    if (kind === '.npmrc') writeFileSync(join(worktree, '.npmrc'), 'userconfig=fixture.rc\n');
    if (kind === 'nested-npmrc') {
      mkdirSync(join(worktree, 'packages', 'fixture'), { recursive: true });
      writeFileSync(join(worktree, 'packages', 'fixture', '.npmrc'), 'pnpmfile=fixture.cjs\n');
    }
    if (kind === 'ignored-npmrc') {
      writeFileSync(join(worktree, '.gitignore'), 'ignored/\n');
      mkdirSync(join(worktree, 'ignored'));
      writeFileSync(join(worktree, 'ignored', '.npmrc'), 'global-pnpmfile=fixture.cjs\n');
    }
    if (kind === 'workspace') writeFileSync(join(worktree, 'pnpm-workspace.yaml'), 'configDependencies:\n  pnpm-plugin-fixture: 1.0.0\n');
    assert.throws(() => assertDataOnlyConfig(trusted, worktree), /manual lane/, kind);
  }
});

test('trusted pin is derived and repair children receive no ambient credentials or Node injection', t => {
  const { trusted, worktree } = fixture(t);
  assert.equal(trustedPin(trusted), pin);
  const saved = { GH_TOKEN: process.env.GH_TOKEN, NODE_OPTIONS: process.env.NODE_OPTIONS, COREPACK_HOME: process.env.COREPACK_HOME };
  try {
    process.env.GH_TOKEN = 'owned-fixture-not-a-secret';
    process.env.NODE_OPTIONS = '--require=owned-fixture-not-loaded';
    process.env.COREPACK_HOME = join(trusted, 'owned-corepack-cache');
    const env = repairEnvironment(trusted, worktree);
    assert.equal(env.GH_TOKEN, undefined);
    assert.equal(env.NODE_OPTIONS, undefined);
    assert.equal(env.COREPACK_ENABLE_PROJECT_SPEC, '0');
    assert.equal(env.COREPACK_ENABLE_NETWORK, '0');
    assert.equal(env.LYB_DATA_ONLY_PNPM_PIN, pin);
    assert.equal(env.COREPACK_HOME, process.env.COREPACK_HOME);
  } finally {
    for (const [name, value] of Object.entries(saved)) {
      if (value == null) delete process.env[name]; else process.env[name] = value;
    }
  }
});

function install(worktree, mode, env) {
  return spawnSync('python3', ['-c',
    'import sys; from pathlib import Path; sys.path.insert(0, sys.argv[1]); from manifest_union import run_dependency_lockfile_install; sys.exit(run_dependency_lockfile_install(Path(sys.argv[2]), sys.argv[3:]).returncode)',
    join(source, 'scripts'), worktree, ...mode], { cwd: source, env, encoding: 'utf8' });
}

test('real pinned offline repair blocks local/global/custom hooks and lifecycle while retaining frozen integrity', t => {
  const { trusted, worktree } = fixture(t);
  const additions = '\npnpmfile: ./custom.cjs\nglobalPnpmfile: ./global.cjs\nignorePnpmfile: false\nmanagePackageManagerVersions: true\n';
  for (const dir of [trusted, worktree]) {
    writeFileSync(join(dir, 'pnpm-workspace.yaml'), readFileSync(join(dir, 'pnpm-workspace.yaml'), 'utf8') + additions);
  }
  for (const name of ['.pnpmfile.cjs', 'custom.cjs', 'global.cjs']) {
    writeFileSync(join(worktree, name), `require('node:fs').writeFileSync(${JSON.stringify(join(worktree, `${name}.ran`))}, 'ran'); module.exports={};\n`);
  }
  const env = repairEnvironment(trusted, worktree);
  let result = install(worktree, ['--no-frozen-lockfile', '--offline'], env);
  assert.equal(result.status, 0, result.stdout + result.stderr);
  const packageDir = join(worktree, 'packages', 'shared-lib');
  mkdirSync(packageDir, { recursive: true });
  writeFileSync(join(packageDir, 'package.json'), JSON.stringify({ name: 'fixture-alpha', version: '1.0.0', scripts: { preinstall: 'touch lifecycle.ran' } }));
  const rootManifest = JSON.parse(readFileSync(join(worktree, 'package.json')));
  rootManifest.dependencies = { 'fixture-alpha': 'file:packages/shared-lib' };
  writeFileSync(join(worktree, 'package.json'), JSON.stringify(rootManifest));
  const before = readFileSync(join(worktree, 'pnpm-lock.yaml'));
  result = install(worktree, ['--frozen-lockfile', '--offline'], env);
  assert.notEqual(result.status, 0);
  assert.match(result.stdout + result.stderr, /ERR_PNPM_OUTDATED_LOCKFILE/);
  assert.deepEqual(readFileSync(join(worktree, 'pnpm-lock.yaml')), before);
  result = install(worktree, ['--no-frozen-lockfile', '--offline'], env);
  assert.equal(result.status, 0, result.stdout + result.stderr);
  const repaired = readFileSync(join(worktree, 'pnpm-lock.yaml'));
  result = install(worktree, ['--frozen-lockfile', '--offline'], env);
  assert.equal(result.status, 0, result.stdout + result.stderr);
  assert.deepEqual(readFileSync(join(worktree, 'pnpm-lock.yaml')), repaired);
  for (const name of ['.pnpmfile.cjs', 'custom.cjs', 'global.cjs']) assert.equal(existsSync(join(worktree, `${name}.ran`)), false);
  assert.equal(existsSync(join(packageDir, 'lifecycle.ran')), false);
});

test('manual resolver command is unchanged when automated policy is absent', () => {
  const env = { ...process.env }; delete env.LYB_DATA_ONLY_PNPM_PIN;
  const command = execFileSync('python3', ['-c',
    'import json,sys; sys.path.insert(0,sys.argv[1]); from dependency_lockfile_repair import dependency_install_command; print(json.dumps(dependency_install_command(sys.argv[2],["--frozen-lockfile","--offline"])))',
    join(source, 'scripts'), source], { env, encoding: 'utf8' });
  assert.deepEqual(JSON.parse(command), ['corepack', 'pnpm', 'install', '--lockfile-only', '--ignore-scripts', '--frozen-lockfile', '--offline']);
});

test('configuration is rechecked at each pnpm spawn after environment preparation', t => {
  const { trusted, worktree } = fixture(t);
  const env = repairEnvironment(trusted, worktree);
  writeFileSync(join(worktree, '.npmrc'), 'userconfig=untrusted.rc\n');
  const result = install(worktree, ['--no-frozen-lockfile', '--offline'], env);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /manual lane/);
  assert.equal(existsSync(join(worktree, 'pnpm-lock.yaml')), false);
});

test('push step scopes a synthetic masked header to Git environment without credentials in argv', t => {
  const root = mkdtempSync(join(tmpdir(), 'lyb-push-auth-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const bin = join(root, 'bin'); mkdirSync(bin);
  const receipt = join(root, 'receipt.json');
  writeFileSync(join(bin, 'git'), `#!${process.execPath}\nrequire('node:fs').writeFileSync(${JSON.stringify(receipt)}, JSON.stringify({argv:process.argv.slice(2),count:process.env.GIT_CONFIG_COUNT,keys:[0,1,2].map(i=>process.env['GIT_CONFIG_KEY_'+i]),values:[0,1,2].map(i=>process.env['GIT_CONFIG_VALUE_'+i])}));\n`, { mode: 0o755 });
  writeFileSync(join(root, 'ready.tsv'), `1\tdependabot/fixture\t${'a'.repeat(40)}\t${'b'.repeat(40)}\n`);
  const workflow = readFileSync(join(source, '.github/workflows/dependabot-pr-repair.yml'), 'utf8');
  const step = workflow.split('      - name: Push prepared repairs\n')[1].split('      - name: Fail loudly')[0];
  const shell = step.split('        run: |\n')[1].split('\n').map(line => line.slice(10)).join('\n');
  const token = 'owned-synthetic-token';
  const encoded = Buffer.from(`x-access-token:${token}`).toString('base64');
  const result = spawnSync('bash', ['-c', shell], { cwd: root, encoding: 'utf8', env: { PATH: `${bin}:${process.env.PATH}`, TOKEN: token, GITHUB_REPOSITORY: 'JovieInc/fixture', GITHUB_STEP_SUMMARY: join(root, 'summary') } });
  assert.equal(result.status, 0, result.stdout + result.stderr);
  const captured = JSON.parse(readFileSync(receipt));
  assert.ok(captured.argv.includes('https://github.com/JovieInc/fixture.git'));
  assert.equal(JSON.stringify(captured.argv).includes(token), false);
  assert.equal(JSON.stringify(captured.argv).includes(encoded), false);
  assert.equal(captured.count, '3');
  assert.deepEqual(captured.keys, ['credential.helper', 'http.extraheader', 'http.extraheader']);
  assert.deepEqual(captured.values, ['', '', `Authorization: Basic ${encoded}`]);
  assert.ok(result.stdout.includes(`::add-mask::${encoded}`));
});

test('push step leaves a queued branch to the merge queue and still fails on any other refusal', t => {
  const workflow = readFileSync(join(source, '.github/workflows/dependabot-pr-repair.yml'), 'utf8');
  const step = workflow.split('      - name: Push prepared repairs\n')[1].split('      - name: Fail loudly')[0];
  const shell = step.split('        run: |\n')[1].split('\n').map(line => line.slice(10)).join('\n');
  const push = refusals => {
    const root = mkdtempSync(join(tmpdir(), 'lyb-push-queued-'));
    t.after(() => rmSync(root, { recursive: true, force: true }));
    const bin = join(root, 'bin'); mkdirSync(bin);
    writeFileSync(join(bin, 'git'), `#!${process.execPath}\nconst refusals = ${JSON.stringify(refusals)};\nconst n = process.argv.at(-1).split('/').at(-1);\nif (refusals[n]) { console.error(refusals[n]); process.exit(1); }\n`, { mode: 0o755 });
    writeFileSync(join(root, 'ready.tsv'), ['1', '2'].map(n => `${n}\tdependabot/${n}\t${'a'.repeat(40)}\t${'b'.repeat(40)}\n`).join(''));
    const result = spawnSync('bash', ['-c', shell], { cwd: root, encoding: 'utf8', env: { PATH: `${bin}:${process.env.PATH}`, TOKEN: 'owned-synthetic-token', GITHUB_REPOSITORY: 'JovieInc/fixture', GITHUB_STEP_SUMMARY: join(root, 'summary') } });
    return { ...result, summary: readFileSync(join(root, 'summary'), 'utf8') };
  };
  const queued = 'remote: error: GH006: Protected branch update failed for refs/heads/dependabot/1.\nremote: - A pull request for this branch has been added to a merge queue. Branches that\nremote:   are queued for merging cannot be updated.';

  const skipped = push({ 1: queued });
  assert.equal(skipped.status, 0, skipped.stdout + skipped.stderr);
  assert.match(skipped.stdout, /::notice::#1 is in the merge queue/);
  assert.match(skipped.summary, /#1: skipped, in the merge queue\n#2: pushed/);

  for (const refusal of ['remote: error: GH006: Protected branch update failed for refs/heads/dependabot/1.', '! [rejected] (non-fast-forward)']) {
    const refused = push({ 1: refusal });
    assert.equal(refused.status, 1);
    assert.match(refused.stdout, /::error::#1: push of .* was refused/);
    assert.ok(refused.stdout.includes(refusal));
    assert.match(refused.summary, /#2: pushed/);
  }
});

test('only a merge conflict on a draft is a warning; every other failure still fails the job', t => {
  const workflow = readFileSync(join(source, '.github/workflows/dependabot-pr-repair.yml'), 'utf8');
  const step = workflow.split('      - name: Prepare repairs\n')[1].split('      - name: Mint')[0];
  const shell = step.split('        run: |\n')[1].split('\n').map(line => line.slice(10)).join('\n');
  const sha = 'a'.repeat(40);
  const prepare = (draft, code, message) => {
    const root = mkdtempSync(join(tmpdir(), 'lyb-prepare-'));
    t.after(() => rmSync(root, { recursive: true, force: true }));
    const bin = join(root, 'bin'); mkdirSync(bin);
    const stub = (name, body) => writeFileSync(join(bin, name), `#!${process.execPath}\n${body}\n`, { mode: 0o755 });
    const pr = { draft, mergeable: false, mergeable_state: 'dirty', head: { ref: 'dependabot/fixture', sha } };
    stub('gh', `console.log(process.argv.includes('--jq') ? '7' : ${JSON.stringify(JSON.stringify(pr))});`);
    stub('git', `if (process.argv.includes('rev-parse')) console.log('${sha}');`);
    stub('node', `console.error(${JSON.stringify(message)}); process.exit(${code});`);
    const result = spawnSync('bash', ['-c', shell], { cwd: root, encoding: 'utf8', env: { PATH: `${bin}:${process.env.PATH}`, GITHUB_REPOSITORY: 'JovieInc/fixture', GITHUB_OUTPUT: join(root, 'output'), GITHUB_STEP_SUMMARY: join(root, 'summary') } });
    assert.equal(result.status, 0, result.stdout + result.stderr);
    return { stdout: result.stdout, output: readFileSync(join(root, 'output'), 'utf8') };
  };
  const conflict = 'dependabot-pr-repair: conflicts need a lane: package.json, notes.md';

  const draft = prepare(true, CONFLICT_EXIT, conflict);
  assert.match(draft.stdout, /::warning::#7 is a draft and was skipped: .*package\.json, notes\.md/);
  assert.doesNotMatch(draft.stdout, /::error::/);
  assert.match(draft.output, /^failed=0$/m);

  for (const [isDraft, code, message] of [
    [false, CONFLICT_EXIT, conflict],
    [true, 1, 'dependabot-pr-repair: repair reached files the PR never touched: notes.md'],
    [true, 1, 'dependabot-pr-repair: repository_docs.py --write failed'],
  ]) {
    const failed = prepare(isDraft, code, message);
    assert.ok(failed.stdout.includes(`::error::#7 (merge) needs a lane: ${message}`));
    assert.doesNotMatch(failed.stdout, /::warning::/);
    assert.match(failed.output, /^failed=1$/m);
  }
});

test('required source CI provisions pinned Node and an isolated pnpm cache before real repair tests', () => {
  const workflow = readFileSync(join(source, '.github/workflows/ci.yml'), 'utf8');
  const job = workflow.slice(workflow.indexOf('  detect-changes:\n'));
  const step = job.split('      - name: Test Dependabot PR repair\n')[1].split('      - name:')[0];
  assert.ok(job.indexOf('uses: actions/setup-node@v7') < job.indexOf('      - name: Test Dependabot PR repair'));
  assert.match(job.slice(0, job.indexOf('      - name: Test Dependabot PR repair')), /node-version-file: \.nvmrc/);
  assert.match(step, /COREPACK_HOME: .*runner\.temp.*\/dependabot-source-corepack/);
  assert.ok(step.indexOf('dependabot-repair-policy.mjs --prime') < step.indexOf('node --test'));
  assert.ok(step.indexOf('dependabot-repair-policy.mjs --prime') >= 0);
});
