#!/usr/bin/env node
/**
 * LYB-INV-WEB-002 — Public www/apex uptime probe must exist as a live workflow,
 * check both hosts, and upsert one Linear issue per hostname+class (LYB-386).
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname, '../..');
const errors = [];

const workflowPath = '.github/workflows/lyb-386-uptime-probe.yml';
const proposalPath = 'symphony-route/lyb-386-uptime-probe.workflow.yml';
const workflow = readFileSync(resolve(root, workflowPath), 'utf8');
const proposal = readFileSync(resolve(root, proposalPath), 'utf8');
const probe = readFileSync(resolve(root, '.github/scripts/lyb-uptime-probe.mjs'), 'utf8');
const probeTest = readFileSync(resolve(root, '.github/scripts/lyb-uptime-probe.test.mjs'), 'utf8');
const shard = readFileSync(resolve(root, 'scripts/ci/run-js-test-shard.mjs'), 'utf8');
const ciYml = readFileSync(resolve(root, '.github/workflows/ci.yml'), 'utf8');
const remediation = readFileSync(
  resolve(root, '.github/workflows/remediation-signal.yml'),
  'utf8',
);

if (workflow !== proposal) {
  errors.push(`${workflowPath} must match ${proposalPath} (Symphony-routed install)`);
}
if (!workflow.includes('name: LYB public uptime probe')) {
  errors.push('uptime workflow must keep a stable name');
}
if (!workflow.includes("cron: '3,13,23,33,43,53 * * * *'")) {
  errors.push('uptime workflow must keep the dead-man schedule');
}
if (!workflow.includes('run: node .github/scripts/lyb-uptime-probe.mjs')) {
  errors.push('uptime workflow must execute the probe script');
}
if (!workflow.includes('vars.LYB_UPTIME_PROBE_ENABLED == \'true\'')) {
  errors.push('uptime workflow must stay gated on LYB_UPTIME_PROBE_ENABLED');
}
if (!probe.includes("JovieInc/LogYourBody/.github/workflows/lyb-386-uptime-probe.yml@refs/heads/main")) {
  errors.push('live probe gate must require the installed workflow on main');
}
if (!probe.includes('incidentId(hostname, kind)')) {
  errors.push('probe must key Linear upserts by hostname and failure class');
}
if (probe.includes('SLACK') || workflow.includes('SLACK_WEBHOOK')) {
  errors.push('uptime probe path must not reference Slack');
}
if (!workflow.includes('SUMMER_CUSTOMER_VOICE_SIGNATURE_SECRET')) {
  errors.push('uptime workflow must wire Summer fail-loud founder-alert secrets');
}
if (!probe.includes('deliverUptimeFounderAlert')) {
  errors.push('probe must deliver through Summer fail-loud founder alerts');
}
if (!probeTest.includes('duplicate Linear issue ID')) {
  errors.push('probe tests must refuse a second Linear issue for the same key');
}
if (!probeTest.includes('already-alerted')) {
  errors.push('probe tests must replay a second failure onto the same issue');
}
if (!shard.includes('.github/scripts/lyb-uptime-probe.test.mjs')) {
  errors.push('JS shard 1 must run the uptime probe fixture drills');
}
if (!ciYml.includes('scripts/invariants/lyb-uptime-probe.mjs')) {
  errors.push('ci.yml Detect Changes must enforce LYB-INV-WEB-002');
}
if (
  !remediation.includes("vars.LYB_UPTIME_PROBE_ENABLED != 'true'") ||
  !remediation.includes("github.event_name == 'schedule'") ||
  !remediation.includes("github.event.workflow_run.name == 'CI'") ||
  !remediation.includes("github.event.workflow_run.name == 'Deploy'")
) {
  errors.push(
    'remediation-signal.yml must skip schedule/manual HTTP intake when LYB_UPTIME_PROBE_ENABLED is true, and keep CI/Deploy signals',
  );
}

if (errors.length) {
  for (const message of errors) {
    console.error(`::error::LYB-INV-WEB-002 ${message}`);
  }
  process.exit(1);
}

console.log('LYB-INV-WEB-002 lyb-uptime-probe OK');