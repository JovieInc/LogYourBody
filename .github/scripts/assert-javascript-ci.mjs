#!/usr/bin/env node
/**
 * Aggregate gate for split JavaScript/TypeScript CI lanes (LYB-INV-CI-001).
 */
import { jsEveLaneEnabled, jsPostgresLaneEnabled } from '../../scripts/lib/ci-js-lanes.mjs';

const eventName = process.env.GITHUB_EVENT_NAME ?? 'pull_request';

/** @param {string | undefined} result */
function requireSuccess(result, jobName) {
  if (result === 'skipped') return;
  if (result !== 'success') {
    console.error(`::error::${jobName} was '${result ?? 'missing'}'; JavaScript/TypeScript gate failed`);
    process.exit(1);
  }
}

requireSuccess(process.env.LINT_TYPECHECK_RESULT, 'JavaScript Lint & Typecheck');
requireSuccess(process.env.TEST_SHARDS_RESULT, 'JavaScript Tests');

if (jsPostgresLaneEnabled(eventName)) {
  requireSuccess(process.env.POSTGRES_RESULT, 'JavaScript Postgres Contracts');
}

if (jsEveLaneEnabled(eventName)) {
  requireSuccess(process.env.EVE_RESULT, 'JavaScript Eve Smoke');
}

console.log('JavaScript/TypeScript aggregate gate passed');