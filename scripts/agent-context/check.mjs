import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { proveAgentsSplit } from './prove-agents-split.mjs';
import { proveFirstAttemptInvariants } from './first-attempt-invariants.mjs';

export const budgets = {
  'AGENTS.md': 6000,
};
export const warnBudgets = {
  'AGENTS.md': 4800,
};
export const shardGlob = 'docs/agents';

export function emitBudgetErrors(errors, write = console.error, warnings = []) {
  for (const error of errors) write(`::error::${error}`);
  for (const warning of warnings) write(`::warning::${warning}`);
}

/**
 * @param {string} root
 */
export function evaluate(root) {
  const errors = [];
  const warnings = [];
  const sizes = {};

  for (const [file, limit] of Object.entries(budgets)) {
    const path = resolve(root, file);
    if (!existsSync(path)) {
      errors.push(`missing: ${file}`);
      continue;
    }
    const text = readFileSync(path, 'utf8');
    sizes[file] = Buffer.byteLength(text);
    if (sizes[file] > limit) {
      errors.push(`${file}: ${sizes[file]} bytes exceeds ${limit}`);
    }
    const warn = warnBudgets[file];
    if (typeof warn === 'number' && sizes[file] > warn && sizes[file] <= limit) {
      warnings.push(`${file}: ${sizes[file]} bytes exceeds warn ${warn}`);
    }
    for (const [, target] of text.matchAll(/\[[^\]\n]*\]\(([^)]+)\)/g)) {
      if (/^(https?:|#)/.test(target)) continue;
      const local = target.split('#')[0];
      if (local && !existsSync(resolve(dirname(path), local))) {
        errors.push(`${file}: broken link ${target}`);
      }
    }
  }

  const manifestPath = resolve(root, 'scripts/agent-context/agents-split-manifest.json');
  if (!existsSync(manifestPath)) {
    errors.push('missing scripts/agent-context/agents-split-manifest.json');
  } else {
    const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
    for (const shard of Object.keys(manifest)) {
      if (!existsSync(resolve(root, shard))) {
        errors.push(`missing shard ${shard}`);
      }
    }
  }

  const proof = proveAgentsSplit(root);
  if (!proof.ok) errors.push(...proof.errors);

  const firstAttempt = proveFirstAttemptInvariants(root);
  if (!firstAttempt.ok) errors.push(...firstAttempt.errors);

  return {
    ok: errors.length === 0,
    sizes,
    errors,
    warnings,
    proof,
    firstAttempt,
  };
}

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(resolve(process.argv[1])).href
) {
  const result = evaluate(process.cwd());
  emitBudgetErrors(result.errors, console.error, result.warnings);
  console.log(JSON.stringify(result, null, 2));
  process.exitCode = result.ok ? 0 : 1;
}