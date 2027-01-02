#!/usr/bin/env node
/**
 * LYB-INV-WEB-001 — Apex host must 301/308 to www, never to itself, and must
 * not redirect Universal Links association files (LYB-385).
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname, '../..');
const errors = [];

const nextConfig = readFileSync(resolve(root, 'apps/web/next.config.ts'), 'utf8');
const canonicalHost = readFileSync(resolve(root, 'apps/web/src/lib/canonical-host.ts'), 'utf8');
const metadataTest = readFileSync(
  resolve(root, 'apps/web/src/app/__tests__/public-metadata.node.test.ts'),
  'utf8',
);
const probe = readFileSync(resolve(root, '.github/scripts/lyb-uptime-probe.mjs'), 'utf8');
const probeTest = readFileSync(resolve(root, '.github/scripts/lyb-uptime-probe.test.mjs'), 'utf8');

if (!canonicalHost.includes('apexHostPattern = `^${apexHost.replace(/\\./g, \'\\\\.\')}$`')) {
  errors.push('canonical-host must anchor the apex host regex so www cannot match');
}
if (!canonicalHost.includes('\\.well-known')) {
  errors.push('canonical-host must keep /.well-known off the public apex redirect');
}
if (!canonicalHost.includes('apple-app-site-association')) {
  errors.push('canonical-host must keep apple-app-site-association off the public apex redirect');
}
if (!nextConfig.includes('apexPublicRedirectSource')) {
  errors.push('next.config.ts must use the path-aware apex redirect source');
}
if (!nextConfig.includes('apexHostPattern')) {
  errors.push('next.config.ts must use the anchored apex host matcher');
}
if (!nextConfig.includes('permanent: true')) {
  errors.push('next.config.ts must permanently redirect ordinary apex traffic (308)');
}
if (!metadataTest.includes('/.well-known/apple-app-site-association')) {
  errors.push('public-metadata tests must assert AASA is not host-redirected');
}
if (!metadataTest.includes('/consumer-health-data?utm_source=redirect-check')) {
  errors.push('public-metadata tests must preserve path and query on the apex hop');
}
if (!probe.includes("failed('redirect-loop'")) {
  errors.push('uptime probe must classify a self-Location as redirect-loop');
}
if (!probeTest.includes("['apex 308 self-loop', apex, redirect(308, apex), 'redirect-loop']")) {
  errors.push('uptime probe tests must drill the apex self-loop failure class');
}

if (errors.length) {
  for (const message of errors) {
    console.error(`::error::LYB-INV-WEB-001 ${message}`);
  }
  process.exit(1);
}

assert.ok(nextConfig.includes('canonicalOrigin'));
console.log('LYB-INV-WEB-001 lyb-canonical-host OK');
