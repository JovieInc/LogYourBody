import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { classifyLedger, runClassifier } from './correction-classifier.mjs';
import { fixture, runCli } from './correction-classifier-merge.test-support.mjs';
import { assertLedgerMergeReady } from '../packages/shared-lib/scripts/correction-coverage.mjs';

const root = fileURLToPath(new URL('..', import.meta.url));

test('fixture assigns one level and matching rule id for each ordered rule', () => {
  const input = fixture();
  const output = classifyLedger(input);
  assert.deepEqual(
    output.map(({ level, ruleId }) => [level, ruleId]),
    [
      ['codebase', 'type-or-schema'],
      ['codebase', 'code-prevention'],
      ['static', 'file-pattern-or-string'],
      ['static', 'ci-invariant'],
      ['prose', 'prose-guidance'],
      ['human', 'human-judgment'],
    ],
  );
  assert.deepEqual(classifyLedger(output), output);
  assert.equal(input[0].level, undefined, 'classification must not mutate its input');
  for (let index = 0; index < input.length; index++) {
    const { level, ruleId, ...retained } = output[index];
    assert.equal(typeof level, 'string');
    assert.equal(typeof ruleId, 'string');
    assert.deepEqual(retained, input[index]);
  }
});

test('reviewed feasibility wins over incidental wording and later feasible levels', () => {
  const rows = fixture();
  rows[0].correction = 'A human must review the prose and lint result.';
  rows[0].classification.human = { feasible: true, rationale: 'Human review is also possible.' };
  rows[5].correction = 'Approve schema.ts after reviewing the schema and CI output.';
  const output = classifyLedger(rows);
  assert.equal(output[0].level, 'codebase');
  assert.equal(output[5].level, 'human');
});

test('file names, globs and quoted strings route static corrections to the lint rule', () => {
  for (const correction of [
    'Reject imports in apps/web/src/page.tsx.',
    'Reject imports in **/*.swift.',
    'Reject changes in config-*.',
    'Reject the string "forbidden import".',
    'Reject the string `forbidden import`.',
    "Reject the string 'forbidden import'.",
  ]) {
    const row = { ...fixture()[3], correction };
    assert.equal(classifyLedger([row])[0].ruleId, 'file-pattern-or-string');
  }
  const row = {
    ...fixture()[3],
    correction: "Must the user's checks preserve the guard's invariant?",
  };
  assert.equal(classifyLedger([row])[0].ruleId, 'ci-invariant');
});

test('distinct receipts for a fingerprint receive consistent classification metadata', () => {
  const row = fixture()[3];
  const duplicate = {
    ...structuredClone(row),
    fingerprint: ` ${row.fingerprint.toUpperCase()} `,
    correction: 'Keep the invariant in build.yml.',
    source: `${row.source}#second`,
  };
  const output = classifyLedger([row, duplicate]);
  assert.deepEqual(
    output.map(({ ruleId }) => ruleId),
    ['file-pattern-or-string', 'file-pattern-or-string'],
  );
  assert.deepEqual(classifyLedger(output), output);
  duplicate.classification.static.rationale = 'A different reviewed rationale.';
  assert.throws(() => classifyLedger([row, duplicate]), /conflicting coverage annotations/);
});

test('existing levels may be promoted and can never be downgraded', () => {
  for (const [index, level, expected] of [
    [0, 'static', 'codebase'],
    [2, 'prose', 'static'],
    [4, 'human', 'prose'],
  ]) {
    assert.equal(classifyLedger([{ ...fixture()[index], level }])[0].level, expected);
  }
  for (const [index, level] of [
    [2, 'codebase'],
    [4, 'static'],
    [5, 'static'],
    [5, 'prose'],
  ]) {
    const row = { ...fixture()[index], level };
    assert.throws(() => classifyLedger([row]), /refusing to downgrade.*existing level/);
  }
});

test('unknown or incomplete shapes fail with an actionable location', () => {
  for (const rows of [null, {}, 'ledger']) {
    assert.throws(() => classifyLedger(rows), /ledger must be an array/);
  }
  const valid = fixture()[0];
  const cases = [
    [null, /entry 1.*object/],
    [[], /entry 1.*object/],
    [{ ...valid, typo: true }, /entry 1.*unknown field: typo/],
    [{ ...valid, correction: '' }, /entry 1.*correction/],
    [{ ...valid, source: 'http://example.com' }, /invalid_correction_source/],
    [{ ...valid, classification: undefined }, /entry 1.*classification.*object/],
    [{ ...valid, classification: {} }, /assessment required for codebase/],
    [{ ...valid, classification: { unknown: {} } }, /classification.*unknown field: unknown/],
    [{ ...valid, classification: { codebase: null } }, /codebase.*object/],
    [
      { ...valid, classification: { codebase: { feasible: 'true', rationale: 'reason' } } },
      /codebase.feasible/,
    ],
    [
      { ...valid, classification: { codebase: { feasible: true, rationale: '' } } },
      /codebase.rationale/,
    ],
    [
      {
        ...valid,
        classification: {
          ...valid.classification,
          human: { feasible: 'yes', rationale: 'Later assessment' },
        },
      },
      /human.feasible/,
    ],
    [
      { ...valid, classification: { codebase: { ...valid.classification.codebase, typo: true } } },
      /codebase.*unknown field: typo/,
    ],
    [{ ...valid, level: 'lint' }, /entry 1.*unknown level/],
    [{ ...valid, level: ['codebase'] }, /entry 1.*unknown level/],
    [{ ...valid, ruleId: 'unknown' }, /entry 1.*unknown ruleId/],
    [{ ...valid, level: 'static', ruleId: 'type-or-schema' }, /entry 1.*ruleId.*level/],
    [{ ...valid, guard: [] }, /guard.*object/],
    [{ ...valid, guard: { ...valid.guard, typo: true } }, /guard.*unknown field: typo/],
    [{ ...valid, guard: { anchor: valid.guard.anchor } }, /guard.path/],
    [
      { ...valid, guard: { ...valid.guard, ratchet: { typo: true } } },
      /ratchet.*unknown field: typo/,
    ],
    [{ ...valid, guard: { ...valid.guard, ratchet: {} } }, /ratchet.baseline/],
    [{ ...valid, proseOnlyReason: false }, /proseOnlyReason/],
  ];
  for (const [row, message] of cases) {
    assert.throws(() => classifyLedger([row]), message);
  }
  const noFeasibleLevel = fixture()[5];
  noFeasibleLevel.classification.human.feasible = false;
  assert.throws(() => classifyLedger([noFeasibleLevel]), /no enforceable correction level/);
});

test('CLI writes only after validation and preserves bytes on repeat runs and failures', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'lyb-classifier-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const ledger = join(directory, 'ledger.json');
  const run = (...args) => runCli(args, directory);
  writeFileSync(ledger, JSON.stringify(fixture()));
  assert.equal(run(ledger).status, 0);
  const classified = readFileSync(ledger, 'utf8');
  assert.deepEqual(JSON.parse(classified), classifyLedger(fixture()));
  assert.equal(run(ledger).status, 0);
  assert.equal(readFileSync(ledger, 'utf8'), classified);

  const invalid = fixture();
  invalid.push({ ...invalid[0], fingerprint: 'last-row', level: 'human', ruleId: 'unknown' });
  for (const contents of [
    JSON.stringify(invalid),
    '{invalid json',
    JSON.stringify([{ ...fixture()[2], level: 'codebase' }]),
  ]) {
    writeFileSync(ledger, contents);
    const result = run(ledger);
    assert.equal(result.status, 1);
    assert.match(result.stderr, /correction-classifier:/);
    assert.equal(readFileSync(ledger, 'utf8'), contents);
  }
  assert.match(run('--unknown').stderr, /usage:/);
  assert.match(run(ledger, ledger).stderr, /usage:/);
  assert.match(run(join(directory, 'missing.json')).stderr, /ENOENT/);
});

test('command runner returns status without leaking failure into the next invocation', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'lyb-classifier-command-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const ledger = join(directory, 'ledger.json');
  const messages = [];
  const logger = {
    log: (message) => messages.push(message),
    error: (message) => messages.push(message),
  };
  const exitCode = process.exitCode;
  writeFileSync(ledger, '{invalid json');
  assert.equal(runClassifier([ledger], logger), 1);
  assert.match(messages.pop(), /correction-classifier:/);
  assert.equal(readFileSync(ledger, 'utf8'), '{invalid json');
  writeFileSync(ledger, JSON.stringify(fixture()));
  assert.equal(runClassifier([ledger], logger), 0);
  assert.match(messages.pop(), /classified 6 receipts/);
  assert.deepEqual(JSON.parse(readFileSync(ledger, 'utf8')), classifyLedger(fixture()));
  assert.equal(process.exitCode, exitCode);
});

test('pre-commit classifies a staged correction ledger', () => {
  const hook = readFileSync(join(root, '.husky/pre-commit'), 'utf8');
  assert.match(hook, /packages\/shared-lib\/corrections\.json/);
  assert.match(hook, /node scripts\/correction-classifier\.mjs \|\| exit \$\?/);
  assert.match(hook, /git add -- packages\/shared-lib\/corrections\.json/);
  assert.match(
    hook,
    /if git rev-parse -q --verify MERGE_HEAD >\/dev\/null; then\s+node scripts\/correction-classifier\.mjs --check-merge \. \|\| exit \$\?/,
  );
  const repair = hook.indexOf('python3 scripts/resolve-repository-docs.py --staged');
  const check = hook.indexOf('node scripts/correction-classifier.mjs --check-merge .');
  assert.ok(
    repair > 0 && check > repair,
    'rebuild a conflicted source map before the merge ledger check',
  );
});

test('CLI merges parent ledgers without losing receipts or accepting conflicting evidence', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'lyb-classifier-merge-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const left = join(directory, 'left.json');
  const right = join(directory, 'right.json');
  const rows = fixture();
  const run = (...args) => runCli(args, directory);
  writeFileSync(left, JSON.stringify(rows.slice(0, 2)));
  // Main may already contain derived metadata absent from the older branch.
  writeFileSync(right, JSON.stringify(classifyLedger(rows.slice(1))));
  const rightBefore = readFileSync(right, 'utf8');
  const merged = run(left, '--merge', right);
  assert.equal(merged.status, 0, merged.stderr);
  assert.deepEqual(JSON.parse(readFileSync(left, 'utf8')), classifyLedger(rows));
  const before = readFileSync(left, 'utf8');
  assert.equal(run(left, '--merge', right).status, 0);
  assert.equal(readFileSync(left, 'utf8'), before);
  assert.equal(readFileSync(right, 'utf8'), rightBefore);

  const normalized = { ...rows[0], fingerprint: ` ${rows[0].fingerprint.toUpperCase()} ` };
  writeFileSync(right, JSON.stringify([normalized]));
  assert.equal(run(left, '--merge', right).status, 0);
  assert.equal(readFileSync(left, 'utf8'), before);

  for (const contents of [
    JSON.stringify([{ ...rows[0], correction: 'Conflicting parent evidence.' }]),
    JSON.stringify([{ ...rows[0], source: undefined }]),
    '{invalid json',
  ]) {
    writeFileSync(right, contents);
    const result = run(left, '--merge', right);
    assert.equal(result.status, 1);
    assert.match(result.stderr, /correction-classifier:/);
    assert.equal(readFileSync(left, 'utf8'), before);
    assert.equal(readFileSync(right, 'utf8'), contents);
  }
  assert.match(run(left, '--merge').stderr, /usage:/);
  assert.match(run(left, '--unknown', right).stderr, /usage:/);
  assert.match(run(left, '--merge', '--unknown').stderr, /usage:/);
});

test('ordinary CLI classification and file merges reject duplicate receipt identities without writes', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'lyb-classifier-duplicates-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const duplicated = join(directory, 'duplicated.json');
  const valid = join(directory, 'valid.json');
  const row = fixture()[0];
  const validBefore = JSON.stringify([row]);
  writeFileSync(valid, validBefore);
  for (const duplicate of [
    { ...row },
    { ...row, fingerprint: ` ${row.fingerprint.toUpperCase()} ` },
    { ...row, correction: 'Conflicting text under the same receipt identity.' },
  ]) {
    const before = JSON.stringify([row, duplicate]);
    writeFileSync(duplicated, before);
    for (const args of [
      [duplicated],
      [duplicated, '--merge', valid],
      [valid, '--merge', duplicated],
    ]) {
      const result = runCli(args, directory);
      assert.equal(result.status, 1, 'every input ledger must have unique receipt identities');
      assert.match(result.stderr, /duplicate receipt/);
      assert.equal(readFileSync(duplicated, 'utf8'), before);
      assert.equal(readFileSync(valid, 'utf8'), validBefore);
    }
  }
  writeFileSync(duplicated, validBefore);
  assert.equal(runCli([duplicated], directory).status, 0, 'a corrected ledger is retryable');
  assert.deepEqual(JSON.parse(readFileSync(duplicated, 'utf8')), classifyLedger([row]));
});

test('committed ledger is classified and the default CLI run is idempotent', () => {
  const path = join(root, 'packages/shared-lib/corrections.json');
  const before = readFileSync(path, 'utf8');
  assert.deepEqual(classifyLedger(JSON.parse(before)), JSON.parse(before));
  const result = runCli([], tmpdir());
  assert.equal(result.status, 0, result.stderr);
  assert.equal(readFileSync(path, 'utf8'), before);
});

test('staged preflight scans complete normal merges above the default buffer and fails closed above its bound', () => {
  const repository = mkdtempSync(join(tmpdir(), 'lyb-large-staged-preflight-'));
  const git = (...args) => execFileSync('git', args, {
    cwd: repository,
    encoding: 'utf8',
    env: {
      ...process.env,
      GIT_CONFIG_GLOBAL: '/dev/null',
      GIT_CONFIG_NOSYSTEM: '1',
      GIT_AUTHOR_NAME: 'Fixture',
      GIT_AUTHOR_EMAIL: 'fixture@example.invalid',
      GIT_COMMITTER_NAME: 'Fixture',
      GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
    },
  });
  try {
    git('init', '-q');
    const ledger = join(repository, 'packages/shared-lib/corrections.json');
    mkdirSync(join(repository, 'packages/shared-lib'), { recursive: true });
    writeFileSync(ledger, '[]\n');
    writeFileSync(join(repository, 'large-merge.txt'), 'original source\n');
    git('add', '.');
    git('commit', '-qm', 'test: retained source');
    const payload = 'clean staged merge\n'.repeat(130_000);
    assert.ok(Buffer.byteLength(payload) > 1024 * 1024);
    writeFileSync(join(repository, 'large-merge.txt'), payload);
    git('add', 'large-merge.txt');
    const cleanIndex = git('ls-files', '--stage');
    assert.doesNotThrow(() => assertLedgerMergeReady(repository));
    assert.equal(git('ls-files', '--stage'), cleanIndex);
    writeFileSync(join(repository, 'large-merge.txt'), `${payload}<<<<<<< HEAD\n`);
    git('add', 'large-merge.txt');
    const markedIndex = git('ls-files', '--stage');
    assert.throws(() => assertLedgerMergeReady(repository), /resolve staged conflict markers first/);
    assert.equal(git('ls-files', '--stage'), markedIndex);
    writeFileSync(join(repository, 'large-merge.txt'), 'x'.repeat(17 * 1024 * 1024));
    git('add', 'large-merge.txt');
    const oversizedIndex = git('ls-files', '--stage');
    assert.throws(() => assertLedgerMergeReady(repository), (error) => error.code === 'ENOBUFS');
    assert.equal(git('ls-files', '--stage'), oversizedIndex);
    assert.equal(readFileSync(ledger, 'utf8'), '[]\n');
  } finally {
    rmSync(repository, { recursive: true, force: true });
  }
});

test('CLI refuses unusable merge arguments and repositories', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'lyb-classifier-git-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const run = (...args) => runCli(args, tmpdir());
  // These argument and repository failures do not depend on a merge scenario.
  // Exercise them once instead of starting the same seven CLIs for every case.
  assert.match(run('--resolve-merge').stderr, /usage:/);
  assert.match(run('--resolve-merge', '--unknown').stderr, /usage:/);
  assert.match(run('--resolve-merge', directory, 'extra').stderr, /usage:/);
  assert.match(run('--check-merge').stderr, /usage:/);
  assert.match(run('--check-merge', '--unknown').stderr, /usage:/);
  assert.match(run('--check-merge', directory, 'extra').stderr, /usage:/);
  assert.equal(run('--resolve-merge', directory).status, 1, 'refuse a non-repository');
});
