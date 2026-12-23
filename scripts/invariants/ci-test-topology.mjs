#!/usr/bin/env node
/**
 * LYB-INV-CI-001 — JavaScript CI must stay parallel-sharded; do not collapse into serial test:ci on PRs.
 * Fails loud when topology regresses (timeouts as the only lever, missing lanes, or heap-only mitigations).
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname, '../..');
const ciYml = readFileSync(resolve(root, '.github/workflows/ci.yml'), 'utf8');
const iosQuality = readFileSync(resolve(root, '.github/workflows/ios-quality.yml'), 'utf8');

const errors = [];

if (!/name: JavaScript Lint & Typecheck/.test(ciYml)) {
  errors.push('ci.yml missing JavaScript Lint & Typecheck job');
}
if (!/strategy:\s*\n\s*fail-fast: true\s*\n\s*matrix:\s*\n\s*shard: \[1, 2, 3\]/.test(ciYml)) {
  errors.push('ci.yml must matrix JavaScript Tests across three shards');
}
if (/pnpm test:ci/.test(ciYml)) {
  errors.push('ci.yml must not call monolithic pnpm test:ci in required lanes');
}
if (!/assert-javascript-ci\.mjs/.test(ciYml)) {
  errors.push('ci.yml missing JavaScript/TypeScript aggregate gate script');
}
if (!/timeout-minutes: 15/.test(ciYml) || !/JavaScript Tests/.test(ciYml)) {
  errors.push('ci.yml must cap JavaScript test shard wall time at 15 minutes');
}
if (!/MACOS_DERIVED_DATA|DerivedData cleanup|derived data cleanup/i.test(iosQuality)) {
  errors.push('ios-quality.yml must always clean hosted derived data (MACOS_DERIVED_DATA_PATH)');
}
if (!/run-js-test-shard\.mjs/.test(ciYml)) {
  errors.push('ci.yml must invoke scripts/ci/run-js-test-shard.mjs');
}

// Two Playwright versions mean specs register with one runner while the CLI collects from the
// other, so every spec fails to load and Nightly reports "No tests found".
const webDev = JSON.parse(readFileSync(resolve(root, 'apps/web/package.json'), 'utf8')).devDependencies;
if (!/^\d+\.\d+\.\d+$/.test(webDev.playwright ?? '') || webDev.playwright !== webDev['@playwright/test']) {
  errors.push(
    `apps/web must pin playwright (${webDev.playwright}) and @playwright/test (${webDev['@playwright/test']}) to one exact version`,
  );
}

if (errors.length) {
  for (const message of errors) {
    console.error(`::error::LYB-INV-CI-001 ${message}`);
  }
  process.exit(1);
}

console.log('LYB-INV-CI-001 ci-test-topology OK');