#!/usr/bin/env node
// Repairs one Dependabot pull request checkout so required CI can pass without a human.
//
// Dependabot cannot regenerate docs/REPOSITORY_SOURCES.md, so every manifest or workflow
// bump fails Detect Changes. Once anyone else commits to the branch, Dependabot also stops
// rebasing it, and the next main merge leaves it conflicted forever. This script, run from
// a trusted main checkout against the PR worktree:
//   1. merges the base ref when the PR is behind and conflicted (mode "merge"),
//      resolving only the projection, pnpm-lock.yaml and the correction ledger;
//   2. regenerates the projection with the pinned generator;
//   3. refuses any result whose diff from the base reaches files the PR never touched.
// It never pushes. The workflow pushes the prepared commit with the App token afterwards.
import { execFileSync, spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { assertDataOnlyConfig, repairEnvironment } from './dependabot-repair-policy.mjs';

export const PROJECTION = 'docs/REPOSITORY_SOURCES.md';
export const LOCKFILE = 'pnpm-lock.yaml';
const RESOLVABLE = new Set([PROJECTION, LOCKFILE]);

// A merge conflict exits with its own code so the workflow can tell it from every other
// failure. Node reserves the low codes for itself.
export const CONFLICT_EXIT = 20;
export class MergeConflictError extends Error {}

const git = (cwd, args, input) =>
  execFileSync('git', ['-c', 'core.hooksPath=/dev/null', ...args], { cwd, encoding: 'utf8', input, stdio: ['pipe', 'pipe', 'pipe'] }).trim();
const lines = text => text.split('\n').filter(Boolean);

function projectionPath(worktree) {
  return JSON.parse(readFileSync(join(worktree, 'repository-docs.json'), 'utf8')).output ?? PROJECTION;
}

function python(trusted, script, args, cwd) {
  const env = repairEnvironment(trusted, cwd);
  const result = spawnSync('python3', [join(trusted, 'scripts', script), ...args], { cwd: trusted, env, encoding: 'utf8' });
  if (result.status !== 0) {
    throw new Error(`${script} ${args.join(' ')} failed: ${(result.stdout + result.stderr).trim()}`);
  }
  return result.stdout.trim();
}

function projectionFresh(trusted, worktree) {
  const result = spawnSync('python3', [join(trusted, 'scripts', 'repository_docs.py'), '--root', worktree], {
    cwd: trusted, env: repairEnvironment(trusted, worktree), encoding: 'utf8',
  });
  return result.status === 0;
}

// Merge the base into the PR branch. Only generated or lockfile conflicts are resolved here;
// anything else is a real conflict and stays loud.
function mergeBase(trusted, worktree, baseRef, identity) {
  const merge = spawnSync('git', ['-c', 'core.hooksPath=/dev/null', ...identity, 'merge', '--no-ff', '--no-commit', baseRef], {
    cwd: worktree,
    encoding: 'utf8',
  });
  const conflicted = lines(git(worktree, ['diff', '--name-only', '--diff-filter=U']));
  if (merge.status !== 0 && conflicted.length === 0) {
    throw new Error(`merge of ${baseRef} failed without conflicts: ${merge.stderr.trim()}`);
  }
  const output = projectionPath(worktree);
  const unexpected = conflicted.filter(name => !RESOLVABLE.has(name) && name !== output);
  if (unexpected.length) {
    git(worktree, ['merge', '--abort']);
    throw new MergeConflictError(`conflicts need a lane: ${unexpected.join(', ')}`);
  }
  if (conflicted.includes(LOCKFILE)) {
    // The repository's own tested resolver: seeds main's lockfile, reapplies the PR's
    // manifest bumps with pnpm --lockfile-only --ignore-scripts, regenerates and stages.
    python(trusted, 'resolve-repository-docs.py', ['--root', worktree, '--refresh-lockfile', '--seed-incoming-lockfile'], worktree);
  } else if (conflicted.includes(output)) {
    git(worktree, ['checkout', '--theirs', '--', output]);
    python(trusted, 'repository_docs.py', ['--root', worktree, '--write'], worktree);
    git(worktree, ['add', '--', output]);
  }
  git(worktree, [...identity, 'commit', '--no-edit', '-m', `chore(deps): merge ${baseRef} and regenerate ${output}`]);
}

export function repair({ trusted, worktree, baseRef, mode, identity = [] }) {
  const head = git(worktree, ['rev-parse', 'HEAD']);
  const mergeBaseSha = git(worktree, ['merge-base', 'HEAD', baseRef]);
  const touched = new Set(lines(git(worktree, ['diff', '--name-only', mergeBaseSha, head])));
  const output = projectionPath(worktree);
  let action = 'none';

  let merge = mode === 'merge';
  if (!merge && mergeBaseSha !== git(worktree, ['rev-parse', baseRef])) {
    try { assertDataOnlyConfig(trusted, worktree); } catch { merge = true; }
  }
  // A stale, unchanged config may be brought forward by data-only Git first.
  // Every pnpm invocation still checks the resulting tree before execution.
  if (merge) {
    mergeBase(trusted, worktree, baseRef, identity);
    action = 'merged';
  }
  if (!projectionFresh(trusted, worktree)) {
    python(trusted, 'repository_docs.py', ['--root', worktree, '--write'], worktree);
    git(worktree, ['add', '--', output]);
    git(worktree, [...identity, 'commit', '-m', `chore(deps): regenerate ${output}`]);
    if (action === 'none') action = 'regenerated';
  }
  if (!projectionFresh(trusted, worktree)) throw new Error(`${output} is still stale after repair`);

  // Integrity: the repaired branch may change only what the PR already reached, plus the
  // generated projection and the lockfile. Diff from the merge base: a branch that is merely
  // behind must not be charged for commits that landed on the base after it was cut.
  const allowed = new Set([...touched, output, LOCKFILE]);
  const changed = lines(git(worktree, ['diff', '--name-only', `${baseRef}...HEAD`]));
  const outside = changed.filter(name => !allowed.has(name));
  if (outside.length) throw new Error(`repair reached files the PR never touched: ${outside.join(', ')}`);

  const dirty = git(worktree, ['status', '--porcelain']);
  if (dirty) throw new Error(`repair left uncommitted changes:\n${dirty}`);
  return { action, head, result: git(worktree, ['rev-parse', 'HEAD']) };
}

function main(argv) {
  const args = Object.fromEntries(
    argv.map(arg => arg.match(/^--([^=]+)=(.*)$/)?.slice(1) ?? [arg, 'true']),
  );
  const { trusted, worktree, base = 'origin/main', mode = 'regenerate' } = args;
  if (!trusted || !worktree || !['regenerate', 'merge'].includes(mode)) {
    console.error('usage: dependabot-pr-repair.mjs --trusted=DIR --worktree=DIR [--base=REF] [--mode=regenerate|merge]');
    return 2;
  }
  const identity = ['-c', 'user.name=jovie-bot[bot]', '-c', 'user.email=jovie-bot[bot]@users.noreply.github.com'];
  console.log(JSON.stringify(repair({ trusted, worktree, baseRef: base, mode, identity })));
  return 0;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  try {
    process.exitCode = main(process.argv.slice(2));
  } catch (error) {
    console.error(`dependabot-pr-repair: ${error.message}`);
    process.exitCode = error instanceof MergeConflictError ? CONFLICT_EXIT : 1;
  }
}
