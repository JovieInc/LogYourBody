import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = resolve(HERE, '..', '..');

/**
 * @param {string} [root]
 * @returns {{ ok: boolean, errors: string[], rules: number }}
 */
export function proveFirstAttemptInvariants(root = REPO_ROOT) {
  const specPath = resolve(root, 'scripts/agent-context/first-attempt-invariants.json');
  const errors = [];
  if (!existsSync(specPath)) {
    return { ok: false, errors: ['missing scripts/agent-context/first-attempt-invariants.json'], rules: 0 };
  }
  const spec = JSON.parse(readFileSync(specPath, 'utf8'));
  const files = Array.isArray(spec.files) ? spec.files : [];
  let rules = 0;
  for (const entry of files) {
    const rel = entry?.path;
    const needles = entry?.mustInclude;
    if (typeof rel !== 'string' || !Array.isArray(needles)) {
      errors.push('invalid first-attempt-invariants.json entry');
      continue;
    }
    const path = resolve(root, rel);
    if (!existsSync(path)) {
      errors.push(`missing ${rel}`);
      continue;
    }
    const text = readFileSync(path, 'utf8');
    for (const needle of needles) {
      rules += 1;
      if (!text.includes(needle)) {
        errors.push(`${rel}: missing required marker ${JSON.stringify(needle)}`);
      }
    }
  }
  return { ok: errors.length === 0, errors, rules };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const result = proveFirstAttemptInvariants();
  for (const error of result.errors) console.error(`::error::${error}`);
  console.log(JSON.stringify(result, null, 2));
  process.exitCode = result.ok ? 0 : 1;
}