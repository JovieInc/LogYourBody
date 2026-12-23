import assert from 'node:assert/strict';
import { execFile, execFileSync, spawnSync } from 'node:child_process';
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { classifyLedger, runClassifier } from './correction-classifier.mjs';
import {
  verifyLaterMerges,
  verifyStagedResolution,
  verifyWorkingTreeResolution,
} from './correction-classifier-merge-checks.test-support.mjs';

const script = fileURLToPath(new URL('./correction-classifier.mjs', import.meta.url));
export function runCli(args, cwd) {
  const result = spawnSync(process.execPath, [script, ...args], {
    cwd,
    encoding: 'utf8',
    timeout: 5_000,
  });
  assert.ifError(result.error);
  return result;
}
export const fixture = () =>
  JSON.parse(
    readFileSync(new URL('./fixtures/correction-classifier.json', import.meta.url), 'utf8'),
  );

const markerScenarios = [
  'staged-marker',
  'binary-marker',
  'nul-marker',
  'textconv-marker',
  'external-marker',
  'color-marker',
  'single-marker',
];
export const mergeScenarios = [
  'additions',
  'ours-edit',
  'theirs-edit',
  'concurrent',
  'deleted',
  'missing-guard',
  'guard-conflict',
  ...markerScenarios,
  'manual-resolution',
  'manual-missing-receipt',
  'manual-invalid',
  'cherry-pick',
  'duplicate-parent',
  'short-ledger-markers',
  'minimum-ledger-markers',
].map((scenario) => [scenario, false]);
mergeScenarios.push(
  ['additions', true],
  ['unstaged-guard', true],
  ['concurrent', true],
  ['missing-index-guard', true],
  ['missing-index-source', true],
  ['symlink-index-guard', true],
  ['symlink-index-blob', true],
  ['unstaged-symlink-guard', true],
  ['guard-conflict', true],
  ['unrelated-conflict', true],
  ...markerScenarios.map((scenario) => [scenario, true]),
  ...[
    'manual-resolution',
    'manual-missing-receipt',
    'manual-invalid',
    'cherry-pick',
    'duplicate-parent',
    'short-ledger-markers',
    'minimum-ledger-markers',
  ].map((scenario) => [scenario, true]),
);

// Every Git command blocks its process, so scenarios only overlap across test files.
const mergeShards = 4;

export function testMergeScenarios(shard) {
  test('CLI resolves Git ledger conflicts', { concurrency: 2 }, async (t) => {
    const directory = mkdtempSync(join(tmpdir(), 'lyb-classifier-git-'));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const rows = fixture().slice(0, 4);
    rows[3].guard.path = 'coverage guard 🧪.mjs';
    rows.push({ ...rows[0], source: `${rows[0].source}#another-receipt` });
    const markers = [
      '<<<<<<< HEAD',
      '||||||| base',
      '=======',
      '>>>>>>> incoming',
      '<< HEAD',
      '|| base',
      '==',
      '>> incoming',
    ];
    const runScenario = async ([scenario, stageMerge]) => {
      const scenarioMarkers =
        scenario === 'single-marker' ? ['< HEAD', '| base', '=', '> incoming'] : markers;
      const refused = [
        'concurrent',
        'deleted',
        'missing-guard',
        'missing-index-guard',
        'missing-index-source',
        'symlink-index-guard',
        'symlink-index-blob',
        'guard-conflict',
        ...markerScenarios,
        'manual-missing-receipt',
        'manual-invalid',
        'cherry-pick',
      ].includes(scenario);
      const repository = join(directory, `repository with spaces ${scenario} ${stageMerge}`);
      const ledger = join(repository, 'packages/shared-lib/corrections.json');
      mkdirSync(join(repository, 'packages/shared-lib'), { recursive: true });
      const git = async (...args) => {
        const result = await new Promise((resolve, reject) => {
          execFile(
            'git',
            args,
            {
              cwd: repository,
              encoding: 'utf8',
              timeout: 5_000,
            },
            (error, stdout, stderr) => {
              if (error && typeof error.code !== 'number') reject(error);
              else resolve({ status: error?.code ?? 0, stdout, stderr });
            },
          );
        });
        assert.equal(
          result.status,
          ['merge', 'cherry-pick'].includes(args[0]) ? 1 : 0,
          result.stderr,
        );
        return result.stdout;
      };
      // Exercise the real CLI once per scenario; reuse its command runner for retries.
      const commands = [];
      const requestedObjects = [];
      const run = (...args) => {
        let stdout = '';
        let stderr = '';
        const status = runClassifier(
          args,
          {
            log: (message) => {
              stdout += `${message}\n`;
            },
            error: (message) => {
              stderr += `${message}\n`;
            },
          },
          (command, args, options) => {
            commands.push(args);
            if (args.includes('cat-file')) requestedObjects.push(...options.input.trim().split('\n'));
            return execFileSync(command, args, options);
          },
        );
        return { status, stdout, stderr };
      };
      const runCLI = (...args) =>
        new Promise((resolve) => {
          execFile(
            process.execPath,
            [script, ...args],
            { cwd: tmpdir(), encoding: 'utf8', timeout: 5_000 },
            (error, stdout, stderr) => {
              resolve({ status: error ? error.code : 0, stdout, stderr });
            },
          );
        });
      const writeLedger = (receipts) =>
        writeFileSync(ledger, `${JSON.stringify(receipts, null, 2)}\n`);
      await git('init', '--initial-branch=left');
      await git('config', 'user.name', 'Ledger fixture');
      await git('config', 'user.email', 'fixture@example.test');
      if (['short-ledger-markers', 'minimum-ledger-markers'].includes(scenario)) {
        const markerSize = scenario === 'minimum-ledger-markers' ? 1 : 2;
        writeFileSync(
          join(repository, '.gitattributes'),
          `packages/shared-lib/corrections.json conflict-marker-size=${markerSize}\n`,
        );
      }
      for (const { guard } of rows.filter(({ guard }) => guard)) {
        writeFileSync(join(repository, guard.path), guard.anchor);
      }
      // Batch responses use byte lengths, even for Unicode paths and binary contents.
      writeFileSync(
        join(repository, rows[3].guard.path),
        `${rows[3].guard.anchor}\né中\n\0trailer\n`,
      );
      if (scenario === 'additions' && stageMerge) {
        // The real ledger's combined guard snapshots exceed execFileSync's 1 MiB default.
        writeFileSync(
          join(repository, rows[3].guard.path),
          `${rows[3].guard.anchor}\n${'é'.repeat(200_000)}`,
        );
      }
      writeLedger(scenario === 'duplicate-parent' ? [rows[0], rows[0]] : [rows[0]]);
      writeFileSync(join(repository, 'unrelated.txt'), 'committed\n');
      await git('add', '.');
      await git('commit', '-m', 'test: base ledger');
      if (scenario === 'additions' && !stageMerge) {
        assert.equal(run('--check-merge', repository).status, 1, 'a merge must be active');
        assert.equal(
          run('--resolve-merge', repository, '--stage').status,
          1,
          'staging requires an active merge',
        );
      }
      await git('branch', 'right');
      const ours = ['ours-edit', 'concurrent'].includes(scenario)
        ? { ...rows[0], correction: 'Clarified evidence on the feature branch.' }
        : rows[0];
      writeLedger(
        scenario === 'deleted'
          ? [rows[1]]
          : scenario === 'duplicate-parent'
            ? [rows[1], ours, ours]
            : [rows[1], ours],
      );
      if (scenario === 'guard-conflict') {
        writeFileSync(join(repository, rows[0].guard.path), `${rows[0].guard.anchor}\nleft\n`);
      }
      if (scenario === 'unrelated-conflict') {
        writeFileSync(join(repository, 'unrelated.txt'), 'left\n');
      }
      await git('commit', '-am', 'test: left receipt');
      await git('switch', 'right');
      const shared = ['theirs-edit', 'concurrent'].includes(scenario)
        ? { ...rows[0], correction: 'Clarified evidence on main.' }
        : rows[0];
      writeLedger(
        classifyLedger([
          ...rows.slice(2),
          shared,
          ...(scenario === 'duplicate-parent' ? [shared] : []),
        ]),
      );
      if (scenario === 'guard-conflict') {
        writeFileSync(join(repository, rows[0].guard.path), `${rows[0].guard.anchor}\nright\n`);
      }
      if (scenario === 'unrelated-conflict') {
        writeFileSync(join(repository, 'unrelated.txt'), 'right\n');
      }
      await git('commit', '-am', 'test: right receipts');
      await git('switch', 'left');
      await git(scenario === 'cherry-pick' ? 'cherry-pick' : 'merge', '--no-commit', 'right');
      let before = readFileSync(ledger, 'utf8');
      assert.match(before, /^<+ HEAD/m);
      if (scenario === 'additions' && !stageMerge) {
        const resolved = runCli(['--resolve-merge', repository], tmpdir());
        assert.equal(resolved.status, 0, resolved.stderr);
        // Restore the actual conflict before running the same case in-process.
        writeFileSync(ledger, before);
      }
      if (scenario === 'unrelated-conflict') {
        writeLedger(classifyLedger([...rows.slice(2), shared, rows[1]]));
        await git('add', 'packages/shared-lib/corrections.json');
        const resolved = readFileSync(ledger, 'utf8');
        const index = await git('ls-files', '--stage');
        const unrelated = readFileSync(join(repository, 'unrelated.txt'), 'utf8');
        assert.match(unrelated, /<<<<<<< HEAD/);
        for (const args of [
          ['--check-merge', repository],
          ['--resolve-merge', repository, '--stage'],
        ]) {
          const result = await runCLI(...args);
          assert.equal(result.status, 1, 'a staged ledger cannot hide another merge conflict');
          assert.match(result.stderr, /resolve other conflicts first: unrelated.txt/);
          assert.equal(await git('ls-files', '--stage'), index);
          assert.equal(readFileSync(ledger, 'utf8'), resolved);
          assert.equal(readFileSync(join(repository, 'unrelated.txt'), 'utf8'), unrelated);
        }
        return;
      }
      if (scenario === 'guard-conflict') {
        assert.match(readFileSync(join(repository, rows[0].guard.path), 'utf8'), /<<<<<<< HEAD/);
      }
      const stages = await git('ls-files', '-u');
      assert.equal((await run('--check-merge', repository)).status, 1, 'the ledger must be staged');
      const operationHead = scenario === 'cherry-pick' ? 'right' : 'MERGE_HEAD';
      const parents = await git('rev-parse', 'HEAD', operationHead);
      const unrelated = join(repository, 'unrelated.txt');
      writeFileSync(unrelated, 'uncommitted user edit\n');
      if (['missing-guard', 'unstaged-guard'].includes(scenario)) {
        writeFileSync(join(repository, rows[0].guard.path), 'missing guard');
      }
      if (scenario === 'missing-index-guard') {
        writeFileSync(join(repository, rows[0].guard.path), 'missing guard');
        await git('add', rows[0].guard.path);
        writeFileSync(join(repository, rows[0].guard.path), rows[0].guard.anchor);
      }
      if (scenario === 'missing-index-source') {
        await git('rm', rows[0].guard.path);
        writeFileSync(join(repository, rows[0].guard.path), rows[0].guard.anchor);
      }
      if (scenario === 'symlink-index-guard') {
        const path = join(repository, rows[0].guard.path);
        rmSync(path);
        // A symlink target can contain the anchor without supplying executable guard source.
        symlinkSync(rows[0].guard.anchor, path);
        await git('add', rows[0].guard.path);
        rmSync(path);
        writeFileSync(path, rows[0].guard.anchor);
      }
      if (scenario === 'symlink-index-blob') {
        // Matching blob text is not evidence when the staged guard is a symlink.
        const blob = (await git('rev-parse', `:0:${rows[0].guard.path}`)).trim();
        await git('update-index', '--cacheinfo', `120000,${blob},${rows[0].guard.path}`);
      }
      if (scenario === 'unstaged-symlink-guard') {
        // A staged repair must ignore the unrelated working file's type as well as its text.
        const path = join(repository, rows[0].guard.path);
        rmSync(path);
        symlinkSync('unrelated.txt', path);
      }
      if (scenario === 'binary-marker') {
        // Binary attributes must not hide markers from either resolver mode.
        writeFileSync(join(repository, '.gitattributes'), `${rows[0].guard.path} binary\n`);
        await git('add', '.gitattributes');
      }
      if (scenario === 'textconv-marker') {
        // A diff driver must not conceal the actual staged merge contents.
        writeFileSync(join(repository, '.gitattributes'), `${rows[0].guard.path} diff=hidden\n`);
        await git('config', 'diff.hidden.textconv', 'echo filtered-source');
        await git('add', '.gitattributes');
      }
      if (scenario === 'external-marker') {
        // An external diff driver must not hide markers from either repair mode.
        await git('config', 'diff.external', 'echo filtered-source');
      }
      if (scenario === 'color-marker') {
        // User presentation settings cannot hide conflict markers from the resolver.
        await git('config', 'color.ui', 'always');
      }
      if (scenario === 'single-marker') {
        writeFileSync(
          join(repository, '.gitattributes'),
          `${rows[0].guard.path} conflict-marker-size=1\n`,
        );
        await git('add', '.gitattributes');
      }
      if (markerScenarios.includes(scenario)) {
        // Every presentation variant must reject every marker in both repair modes.
        for (const marker of scenarioMarkers) {
          const prefix = scenario === 'nul-marker' ? '\0' : '';
          writeFileSync(
            join(repository, rows[0].guard.path),
            `${prefix}${rows[0].guard.anchor}\n${marker}\n`,
          );
          await git('add', rows[0].guard.path);
          writeFileSync(join(repository, rows[0].guard.path), rows[0].guard.anchor);
          const index = await git('ls-files', '--stage');
          const rejected = run('--resolve-merge', repository, ...(stageMerge ? ['--stage'] : []));
          assert.equal(rejected.status, 1, `${scenario} ${marker}: ${rejected.stderr}`);
          assert.match(rejected.stderr, /staged conflict markers/);
          assert.equal(await git('ls-files', '--stage'), index, 'refused repair preserves the index');
          assert.equal(readFileSync(ledger, 'utf8'), before, 'refused repair preserves the ledger');
        }
      }
      const manualReceipt = { ...rows[1], source: `${rows[1].source}#manual-resolution` };
      const expectedRows = [...rows.slice(2), scenario === 'ours-edit' ? ours : shared, rows[1]];
      if (scenario === 'manual-resolution') {
        expectedRows.push(manualReceipt);
        const index = await git('ls-files', '--stage');
        for (const receipts of [expectedRows, classifyLedger(expectedRows)]) {
          writeLedger(receipts);
          const manual = readFileSync(ledger, 'utf8');
          const refused = await runCLI(
            '--resolve-merge',
            repository,
            ...(stageMerge ? ['--stage'] : []),
          );
          assert.equal(refused.status, 1, 'manual receipts require explicit staging');
          assert.match(refused.stderr, /manually resolved ledger/);
          assert.equal(readFileSync(ledger, 'utf8'), manual, 'manual receipts remain untouched');
          assert.equal(await git('ls-files', '--stage'), index);
        }
        await git('add', 'packages/shared-lib/corrections.json');
        const staged = await git('ls-files', '--stage');
        for (const args of [
          ['--resolve-merge', repository],
          ['--resolve-merge', repository, '--stage'],
          ['--check-merge', repository],
        ]) {
          const verified = run(...args);
          assert.equal(verified.status, 0, verified.stderr);
          assert.deepEqual(JSON.parse(readFileSync(ledger, 'utf8')), classifyLedger(expectedRows));
          assert.equal(await git('ls-files', '--stage'), staged);
          assert.equal(readFileSync(unrelated, 'utf8'), 'uncommitted user edit\n');
          assert.equal(await git('rev-parse', 'HEAD', 'MERGE_HEAD'), parents);
        }
        return;
      }
      if (scenario === 'manual-missing-receipt') writeLedger(rows.slice(0, -1));
      if (scenario === 'manual-invalid') writeFileSync(ledger, '{invalid json');
      before = readFileSync(ledger, 'utf8');
      const indexBefore = await git('ls-files', '--stage');
      if (scenario === 'additions' && stageMerge) {
        // A failed Git staging write must leave the conflict intact for a safe retry.
        const lock = join(repository, (await git('rev-parse', '--git-path', 'index.lock')).trim());
        writeFileSync(lock, 'another Git writer\n');
        try {
          for (const attempt of [run, runCLI]) {
            const failed = await attempt('--resolve-merge', repository, '--stage');
            assert.equal(failed.status, 1, 'a locked index must refuse staging');
            assert.match(failed.stderr, /index\.lock/);
            assert.equal(await git('ls-files', '--stage'), indexBefore);
            assert.equal(
              readFileSync(ledger, 'utf8'),
              before,
              'failed staging restores ledger bytes',
            );
          }
        } finally {
          rmSync(lock);
        }
      }
      const result = await runCLI('--resolve-merge', repository, ...(stageMerge ? ['--stage'] : []));
      assert.equal(result.status, refused ? 1 : 0, `${scenario}: ${result.stderr}`);
      const context = {
        scenario,
        repository,
        ledger,
        rows,
        expectedRows,
        markers,
        scenarioMarkers,
        unrelated,
        parents,
        git,
        run,
        runCLI,
        writeLedger,
        commands,
        requestedObjects,
      };
      if (stageMerge && !refused) {
        await verifyStagedResolution(context);
        return;
      }
      assert.equal(await git('ls-files', '-u'), stages, 'resolution does not stage files');
      if (refused) {
        assert.equal(
          await git('ls-files', '--stage'),
          indexBefore,
          'failed repair preserves the index',
        );
        assert.match(
          result.stderr,
          /concurrent receipt edits|removed receipt|missing guard anchor|resolve other conflicts first|staged conflict markers|Expected property name|MERGE_HEAD|manually resolved ledger/,
        );
        assert.equal(readFileSync(ledger, 'utf8'), before);
        if (scenario === 'binary-marker') {
          await git('add', rows[0].guard.path);
          const repaired = run('--resolve-merge', repository, '--stage');
          assert.equal(repaired.status, 0, repaired.stderr);
          assert.deepEqual(
            JSON.parse(await git('show', ':0:packages/shared-lib/corrections.json')),
            classifyLedger(expectedRows),
          );
          assert.equal(
            run('--check-merge', repository).status,
            0,
            'binary attributes alone must not reject resolved source',
          );
        }
      } else {
        await verifyWorkingTreeResolution(context);
      }
      assert.equal(readFileSync(unrelated, 'utf8'), 'uncommitted user edit\n');
      assert.equal(await git('rev-parse', 'HEAD', operationHead), parents);
      assert.match(await git('diff', '--name-only'), /unrelated.txt/);
      if (scenario === 'additions') { // Future main receipts may arrive at either end.
        await verifyLaterMerges(context);
      }
    };
    // Each scenario owns a separate repository; overlap real Git and CLI I/O within the deadline.
    await Promise.all(
      mergeScenarios
        .filter((_, index) => index % mergeShards === shard)
        .map((args) => t.test(`${args[0]} (stage=${args[1]})`, () => runScenario(args))),
    );
  });
}
