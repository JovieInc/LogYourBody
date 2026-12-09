#!/usr/bin/env node
/**
 * Deliberate tech debt gate (JOV-17157).
 * PR_BODY, PR_LABELS (JSON array), DIFF_TEXT (optional; git diff) from CI.
 */
import { execSync } from 'node:child_process';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const SHARED_PREFIXES = [
  'AGENTS.md',
  'docs/agents/',
  'packages/shared-lib/',
  'packages/product-registry/',
  '.claude/rules/',
  'scripts/agent-context/',
];

const SUPPRESSION =
  /(?:eslint-disable(?:-next-line|-line)?|@ts-expect-error|@ts-ignore|biome-ignore|istanbul ignore next)/;

const LINEAR = /(?:https?:\/\/linear\.app\/\S+|\b(?:JOV|LYB)-\d+\b)/i;
const PAYOFF = /payoff\s*date\s*:\s*(\d{4}-\d{2}-\d{2})/i;

export function parseLabels(raw) {
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.map(String) : [];
  } catch {
    return [];
  }
}

export function deliberateDebtSection(body = '') {
  const lines = body.split(/\r?\n/);
  const start = lines.findIndex((l) => /^##\s+deliberate tech debt\b/i.test(l));
  if (start < 0) return null;
  const end = lines.findIndex(
    (l, i) => i > start && /^##\s+/.test(l) && !/^##\s+deliberate tech debt\b/i.test(l),
  );
  return lines.slice(start, end < 0 ? undefined : end).join('\n');
}

export function evaluate({ body = '', labels = [], diff = '' } = {}) {
  const errors = [];
  const labelSet = new Set(labels.map((l) => l.toLowerCase()));
  const hasDebtLabel = labelSet.has('tech-debt');
  const section = deliberateDebtSection(body);
  const sectionText = section ?? body;

  if (hasDebtLabel || section) {
    if (!hasDebtLabel) {
      errors.push('Deliberate tech debt section requires the GitHub label `tech-debt`');
    }
    if (!LINEAR.test(sectionText)) {
      errors.push('Deliberate tech debt requires a Linear issue link or JOV-/LYB- id');
    }
    const payoff = PAYOFF.exec(sectionText);
    if (!payoff) {
      errors.push('Deliberate tech debt requires `Payoff date: YYYY-MM-DD`');
    } else {
      const date = new Date(`${payoff[1]}T12:00:00Z`);
      if (Number.isNaN(date.getTime())) {
        errors.push(`Invalid payoff date: ${payoff[1]}`);
      }
    }
  }

  const touchedPaths = diff
    .split('\n')
    .filter((line) => line.startsWith('+++ '))
    .map((line) => line.slice(4).replace(/^[ab]\//, ''));
  const touchedShared = SHARED_PREFIXES.some((prefix) =>
    touchedPaths.some((path) => path.startsWith(prefix)),
  );
  const addedSuppressions =
    touchedShared &&
    diff
      .split(/\r?\n/)
      .filter((line) => line.startsWith('+') && !line.startsWith('+++'))
      .some((line) => SUPPRESSION.test(line));

  if (addedSuppressions && !hasDebtLabel) {
    errors.push(
      'New lint/type suppressions under shared or agent-replicated paths require the `tech-debt` label and a Deliberate tech debt PR section',
    );
  }

  return { ok: errors.length === 0, errors };
}

function loadDiff() {
  if (process.env.DIFF_TEXT) return process.env.DIFF_TEXT;
  const base = process.env.BASE_SHA;
  const head = process.env.HEAD_SHA;
  if (!base || !head) return '';
  try {
    return execSync(`git diff --unified=0 ${base}...${head}`, {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  } catch {
    return '';
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const labels = parseLabels(process.env.PR_LABELS);
  const result = evaluate({
    body: process.env.PR_BODY ?? '',
    labels,
    diff: loadDiff(),
  });
  for (const error of result.errors) {
    console.error(`::error::${error}`);
  }
  process.exit(result.ok ? 0 : 1);
}