import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { readFileSync, readlinkSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { classifyLedger, runClassifier } from './correction-classifier.mjs';

export async function verifyStagedResolution({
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
}) {
  const expected = classifyLedger(expectedRows);
  assert.deepEqual(JSON.parse(readFileSync(ledger, 'utf8')), expected);
  assert.deepEqual(
    JSON.parse(await git('show', ':0:packages/shared-lib/corrections.json')),
    expected,
  );
  assert.equal(await git('ls-files', '-u'), '');
  if (scenario === 'unstaged-symlink-guard') {
    const path = join(repository, rows[0].guard.path);
    assert.equal(readlinkSync(path), 'unrelated.txt', 'repair preserves the working symlink');
    rmSync(path);
    writeFileSync(path, rows[0].guard.anchor);
  }
  if (scenario === 'unstaged-guard') {
    assert.equal(
      readFileSync(join(repository, rows[0].guard.path), 'utf8'),
      'missing guard',
      'staged resolution preserves unrelated working guard edits',
    );
    assert.ok((await git('diff', '--name-only')).split('\n').includes(rows[0].guard.path));
    writeFileSync(join(repository, rows[0].guard.path), rows[0].guard.anchor);
  }
  assert.equal((await git('diff', '--name-only')).trim(), 'unrelated.txt');
  assert.equal(readFileSync(unrelated, 'utf8'), 'uncommitted user edit\n');
  assert.equal(await git('rev-parse', 'HEAD', 'MERGE_HEAD'), parents);
  const resolved = readFileSync(ledger, 'utf8');
  const index = await git('ls-files', '--stage');
  if (scenario === 'additions') {
    const path = join(repository, rows[0].guard.path);
    rmSync(path);
    symlinkSync(rows[0].guard.anchor, path);
    await git('add', rows[0].guard.path);
    rmSync(path);
    writeFileSync(path, rows[0].guard.anchor);
    const symlinkIndex = await git('ls-files', '--stage');
    for (const args of [
      ['--check-merge', repository],
      ['--resolve-merge', repository],
      ['--resolve-merge', repository, '--stage'],
    ]) {
      const rejected = run(...args);
      assert.equal(rejected.status, 1, 'a symlink cannot establish staged guard coverage');
      assert.match(rejected.stderr, /missing guard anchor/);
      assert.equal(await git('ls-files', '--stage'), symlinkIndex);
      assert.equal(readFileSync(ledger, 'utf8'), resolved);
      assert.equal(readFileSync(path, 'utf8'), rows[0].guard.anchor);
    }
    await git('add', rows[0].guard.path);
    assert.equal(run('--check-merge', repository).status, 0);
    assert.equal(await git('ls-files', '--stage'), index);
    for (const args of [
      ['--check-merge', repository],
      ['--resolve-merge', repository, '--stage'],
    ]) {
      const checked = await runCLI(...args);
      assert.equal(checked.status, 0, checked.stderr);
    }
  }
  const checked = await run('--check-merge', repository);
  assert.equal(checked.status, 0, checked.stderr);
  if (scenario === 'additions') {
    const commands = [];
    const status = runClassifier(
      ['--check-merge', repository],
      {
        log() {},
        error: (message) => assert.fail(message),
      },
      (command, args, options) => {
        commands.push(args);
        return execFileSync(command, args, options);
      },
    );
    assert.equal(status, 0);
    assert.equal(
      commands.filter((args) => args.includes('rev-parse')).length,
      2,
      'snapshot the repository and both parents, then confirm parents stayed unchanged',
    );
    assert.equal(
      commands.filter((args) => args.includes('ls-files')).length,
      2,
      'snapshot index stages and modes, then confirm they stayed unchanged',
    );
    assert.equal(
      commands.filter((args) => args.includes('cat-file')).length,
      2,
      'batch the ledgers, then all staged and immutable parent guards',
    );
    assert.equal(commands.length, 6, 'verification must retain a fixed Git process budget');
    assert.equal(
      commands.filter((args) => args.includes('show')).length,
      0,
      'verification must not start Git once per ledger',
    );
    assert.equal(
      commands.filter(
        (args) =>
          args.includes('show') &&
          rows.some(({ guard }) => args.at(-1).endsWith(`:${guard.path}`)),
      ).length,
      0,
      'verification must not start Git once per guard',
    );
  }
  assert.equal(
    (await run('--resolve-merge', repository, '--stage')).status,
    0,
    'staged retry is read-only',
  );
  assert.equal(await git('ls-files', '--stage'), index);
  assert.equal(readFileSync(ledger, 'utf8'), resolved);
  const edited = JSON.parse(resolved);
  edited.push({ ...rows[1], source: `${rows[1].source}#unstaged-receipt` });
  writeLedger(edited);
  const unstaged = readFileSync(ledger, 'utf8');
  for (const args of [
    ['--resolve-merge', repository],
    ['--resolve-merge', repository, '--stage'],
    ['--check-merge', repository],
  ]) {
    const retry = await run(...args);
    assert.equal(
      retry.status,
      1,
      'merge verification must not silently ignore unstaged receipts',
    );
    assert.match(retry.stderr, /staged retry refuses unstaged ledger edits/);
    assert.equal(
      await git('ls-files', '--stage'),
      index,
      'refused verification preserves the index',
    );
    assert.equal(
      readFileSync(ledger, 'utf8'),
      unstaged,
      'refused verification preserves edits',
    );
  }
  writeFileSync(ledger, resolved);
  assert.equal((await run('--resolve-merge', repository, '--stage')).status, 0);
  const blob = (await git('rev-parse', `:0:${rows[0].guard.path}`)).trim();
  await git('update-index', '--cacheinfo', `120000,${blob},${rows[0].guard.path}`);
  const symlinkIndex = await git('ls-files', '--stage');
  for (const args of [
    ['--check-merge', repository],
    ['--resolve-merge', repository, '--stage'],
  ]) {
    const rejected = run(...args);
    assert.equal(rejected.status, 1, 'a symlink blob cannot count as a staged guard');
    assert.match(rejected.stderr, /missing guard anchor/);
    assert.equal(await git('ls-files', '--stage'), symlinkIndex);
    assert.equal(readFileSync(ledger, 'utf8'), resolved);
  }
  await git('add', rows[0].guard.path);
  assert.equal(run('--check-merge', repository).status, 0);
  await git('update-index', '--chmod=+x', rows[0].guard.path);
  assert.equal(run('--check-merge', repository).status, 0, 'executable guards remain valid');
  await git('add', rows[0].guard.path);
  if (scenario === 'additions') {
    // Removing a guard between retries must fail on the index, even with a valid working file.
    await git('update-index', '--force-remove', '--', rows[0].guard.path);
    const missingIndex = await git('ls-files', '--stage');
    for (const args of [
      ['--check-merge', repository],
      ['--resolve-merge', repository],
      ['--resolve-merge', repository, '--stage'],
    ]) {
      const rejected = run(...args);
      assert.equal(rejected.status, 1, 'a working file cannot replace a missing indexed guard');
      assert.match(rejected.stderr, /missing guard anchor/);
      assert.equal(await git('ls-files', '--stage'), missingIndex);
      assert.equal(readFileSync(ledger, 'utf8'), resolved);
      assert.equal(
        readFileSync(join(repository, rows[0].guard.path), 'utf8'),
        rows[0].guard.anchor,
      );
    }
    await git('add', rows[0].guard.path);
    assert.equal(run('--check-merge', repository).status, 0);
  }
  const ledgerPath = 'packages/shared-lib/corrections.json';
  const ledgerBlob = (await git('rev-parse', `:0:${ledgerPath}`)).trim();
  await git('update-index', '--cacheinfo', `120000,${ledgerBlob},${ledgerPath}`);
  const symlinkLedgerIndex = await git('ls-files', '--stage');
  for (const args of [
    ['--check-merge', repository],
    ['--resolve-merge', repository],
    ['--resolve-merge', repository, '--stage'],
  ]) {
    const rejected = run(...args);
    assert.equal(rejected.status, 1, 'a staged ledger must be a regular file');
    assert.match(rejected.stderr, /staged source must be a regular file/);
    assert.equal(await git('ls-files', '--stage'), symlinkLedgerIndex);
    assert.equal(readFileSync(ledger, 'utf8'), resolved);
  }
  await git('add', ledgerPath);
  assert.equal(run('--check-merge', repository).status, 0);
  if (scenario === 'additions') {
    await git('update-index', '--chmod=+x', ledgerPath);
    assert.equal(
      run('--resolve-merge', repository).status,
      0,
      'executable ledgers remain valid',
    );
    await git('add', ledgerPath);
  }
  // A clean worktree cannot hide conflict markers already staged as resolved.
  await git('config', 'color.ui', 'always');
  await git('config', 'diff.conceal.textconv', 'echo hidden-by-textconv');
  for (const [attribute, marker] of [
    ...scenarioMarkers.map((marker) => ['-diff', marker]),
    ...markers.slice(0, 4).map((marker) => ['binary', marker]),
    ['', '<<<<<<< HEAD'],
    ['', '||||||| base'],
    ['', '======='],
    ...['<<<<<<<', '|||||||', '=======', '>>>>>>>'].map((marker) => ['', `${marker}\r`]),
    ['-diff', `${'='.repeat(12)}\r`],
    ['', '>>>>>>> incoming'],
    ['-diff', '<<<<<<< HEAD'],
    ['diff=conceal', '<<<<<<< HEAD'],
    ['conflict-marker-size=1', '< HEAD'],
    ['conflict-marker-size=3', '||| base'],
    ['conflict-marker-size=3', '==='],
    ['conflict-marker-size=6', '>>>>>> incoming'],
  ]) {
    writeFileSync(join(repository, '.gitattributes'), `${rows[0].guard.path} ${attribute}\n`);
    await git('add', '.gitattributes');
    writeFileSync(join(repository, rows[0].guard.path), `${rows[0].guard.anchor}\n${marker}\n`);
    await git('add', rows[0].guard.path);
    writeFileSync(join(repository, rows[0].guard.path), rows[0].guard.anchor);
    const staged = await git('ls-files', '--stage');
    for (const args of [
      ['--check-merge', repository],
      ['--resolve-merge', repository, '--stage'],
    ]) {
      const rejected = await run(...args);
      assert.equal(rejected.status, 1);
      assert.match(rejected.stderr, /staged conflict markers/);
      assert.equal(await git('ls-files', '--stage'), staged);
      assert.equal(readFileSync(ledger, 'utf8'), resolved);
    }
  }
  await git('add', rows[0].guard.path);
  assert.equal(run('--check-merge', repository).status, 0);
  writeFileSync(
    join(repository, rows[0].guard.path),
    `${rows[0].guard.anchor}\nvalid source with trailing whitespace  \n`,
  );
  await git('add', rows[0].guard.path);
  assert.equal(
    run('--check-merge', repository).status,
    0,
    'marker checks do not add a whitespace policy',
  );
}

export async function verifyWorkingTreeResolution({
  repository,
  ledger,
  rows,
  expectedRows,
  git,
  run,
}) {
  assert.deepEqual(JSON.parse(readFileSync(ledger, 'utf8')), classifyLedger(expectedRows));
  const resolved = readFileSync(ledger, 'utf8');
  assert.equal((await run('--resolve-merge', repository)).status, 0);
  assert.equal(readFileSync(ledger, 'utf8'), resolved);
  await git('add', 'packages/shared-lib/corrections.json');
  assert.equal(
    (await run('--resolve-merge', repository)).status,
    0,
    'retry verifies a ledger staged separately after resolution',
  );
  assert.equal(readFileSync(ledger, 'utf8'), resolved);
  const index = await git('ls-files', '--stage');
  const checked = await run('--check-merge', repository);
  assert.equal(checked.status, 0, checked.stderr);
  assert.equal(await git('ls-files', '--stage'), index, 'verification never stages files');
  assert.equal(readFileSync(ledger, 'utf8'), resolved);

  writeFileSync(ledger, `${resolved}\n`);
  for (const args of [
    ['--resolve-merge', repository],
    ['--resolve-merge', repository, '--stage'],
    ['--check-merge', repository],
  ]) {
    const retry = await run(...args);
    assert.equal(retry.status, 1, 'retry must refuse even whitespace edits without staging');
    assert.match(retry.stderr, /staged retry refuses unstaged ledger edits/);
    assert.equal(await git('ls-files', '--stage'), index, 'retry never restages files');
    assert.equal(readFileSync(ledger, 'utf8'), `${resolved}\n`, 'retry preserves local edits');
  }
  writeFileSync(ledger, resolved);

  // A correct worktree cannot hide lost receipts or stale metadata in the index.
  for (const [contents, diagnostic] of [
    [JSON.stringify(classifyLedger(rows.slice(0, 2))), /removed rule/],
    [JSON.stringify(classifyLedger([rows[0], ...rows.slice(2)])), /removed rule/],
    [JSON.stringify(classifyLedger(rows.slice(0, -1))), /removed receipt/],
    [JSON.stringify(rows), /staged merge ledger must be classified/],
    [JSON.stringify(classifyLedger([...rows, rows[0]])), /duplicate receipt/],
    ['{invalid json', /correction-classifier:/],
  ]) {
    writeFileSync(ledger, contents);
    await git('add', 'packages/shared-lib/corrections.json');
    writeFileSync(ledger, resolved);
    const staged = await git('show', ':0:packages/shared-lib/corrections.json');
    for (const args of [
      ['--check-merge', repository],
      ['--resolve-merge', repository],
      ['--resolve-merge', repository, '--stage'],
    ]) {
      const refused = await run(...args);
      assert.equal(refused.status, 1);
      assert.match(refused.stderr, diagnostic);
      assert.equal(await git('show', ':0:packages/shared-lib/corrections.json'), staged);
      assert.equal(readFileSync(ledger, 'utf8'), resolved);
    }
  }
  await git('add', 'packages/shared-lib/corrections.json');
  writeFileSync(join(repository, rows[0].guard.path), 'missing guard');
  await git('add', rows[0].guard.path);
  writeFileSync(join(repository, rows[0].guard.path), rows[0].guard.anchor);
  assert.match((await run('--check-merge', repository)).stderr, /missing guard anchor/);
  await git('add', rows[0].guard.path);
  assert.equal((await run('--check-merge', repository)).status, 0);
}

export async function verifyLaterMerges({
  repository,
  ledger,
  rows,
  unrelated,
  git,
  run,
  writeLedger,
  commands,
  requestedObjects,
}) {
  for (const placement of ['prepend', 'append']) {
    await git('commit', '-m', 'test: resolved ledger');
    await git('switch', 'right');
    const incoming = JSON.parse(readFileSync(ledger, 'utf8'));
    const nextReceipt = {
      ...rows[2],
      fingerprint: `next-main-${placement}`,
      source: `${rows[2].source}#next-main-${placement}`,
    };
    const next =
      placement === 'prepend' ? [nextReceipt, ...incoming] : [...incoming, nextReceipt];
    writeLedger(classifyLedger(next));
    await git('commit', '-am', 'test: next main receipt');
    await git('switch', 'left');
    const nextMerge = spawnSync('git', ['merge', '--no-commit', 'right'], {
      cwd: repository,
      encoding: 'utf8',
      timeout: 5_000,
    });
    assert.ifError(nextMerge.error);
    assert.equal(nextMerge.status, placement === 'prepend' ? 0 : 1, nextMerge.stderr);
    if (placement === 'append') {
      assert.match(readFileSync(ledger, 'utf8'), /<<<<<<< HEAD/);
      commands.length = requestedObjects.length = 0;
      const repaired = run('--resolve-merge', repository, '--stage');
      assert.equal(repaired.status, 0, repaired.stderr);
      assert.deepEqual(
        requestedObjects, [...new Set(requestedObjects)],
        'resolution and parent verification must reuse each guard snapshot within one command',
      );
      assert.equal(
        commands.some((args) => args.includes('show')), false,
        'staged conflict resolution must batch guard reads, including repeated receipts',
      );
    }
    assert.deepEqual(
      JSON.parse(readFileSync(ledger, 'utf8')),
      classifyLedger([...next, rows[1]]),
    );
    const checked = run('--check-merge', repository);
    assert.equal(checked.status, 0, checked.stderr);
    assert.equal(readFileSync(unrelated, 'utf8'), 'uncommitted user edit\n');
  }
}
