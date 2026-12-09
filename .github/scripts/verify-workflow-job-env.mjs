#!/usr/bin/env node

// A job-level `env` resolves only github, needs, strategy, matrix, vars, secrets
// and inputs. Anything else makes the workflow unstartable and GitHub records a
// zero-job failure with no log: dependabot-pr-repair.yml used `runner.temp` there
// and never ran a single job (LYB-405). Step-level env accepts the runner context.

import { readdirSync, readFileSync } from 'node:fs';
import { basename } from 'node:path';

const WORKFLOW_DIRECTORY = '.github/workflows';
const ALLOWED = new Set(['github', 'needs', 'strategy', 'matrix', 'vars', 'secrets', 'inputs']);
const EXPRESSION = /\$\{\{([^}]*)\}\}/g;
const CONTEXT = /(?:^|[^.\w])([A-Za-z_][A-Za-z0-9_-]*)\s*(?:\.[\w]|\[)/g;

export function jobEnvViolations(source) {
  const violations = [];
  let inJobs = false;
  let job = '';
  let collecting = false;
  const lines = String(source).split('\n');

  for (const [index, raw] of lines.entries()) {
    const line = raw.replace(/\r$/, '');
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    const indent = line.length - line.trimStart().length;

    if (indent === 0) {
      inJobs = /^jobs:\s*$/.test(trimmed);
      job = '';
      collecting = false;
      continue;
    }
    if (!inJobs) continue;

    if (indent === 2) {
      job = trimmed.endsWith(':') ? trimmed.slice(0, -1).trim() : '';
      collecting = false;
      continue;
    }
    if (indent <= 4) {
      collecting = indent === 4 && /^env:\s*$/.test(trimmed);
      continue;
    }
    if (!collecting || indent !== 6) continue;

    for (const expression of line.matchAll(EXPRESSION)) {
      for (const context of ` ${expression[1]}`.matchAll(CONTEXT)) {
        if (ALLOWED.has(context[1])) continue;
        violations.push({
          line: index + 1,
          job,
          context: context[1],
          text: trimmed,
        });
      }
    }
  }
  return violations;
}

export function scan(directory = WORKFLOW_DIRECTORY) {
  const failures = [];
  for (const file of readdirSync(directory).filter((name) => /\.ya?ml$/.test(name)).sort()) {
    const source = readFileSync(`${directory}/${file}`, 'utf8');
    for (const violation of jobEnvViolations(source)) {
      failures.push(
        `${basename(file)}:${violation.line} job "${violation.job}" env uses the ${violation.context} context; `
          + 'move that value to a step-level env',
      );
    }
  }
  return failures;
}

if (process.argv[1] && import.meta.url === `file://${process.argv[1]}`) {
  const failures = scan();
  for (const failure of failures) console.error(failure);
  if (failures.length > 0) process.exitCode = 1;
}
