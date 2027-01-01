#!/usr/bin/env node
/**
 * LYB-INV-CHAT-001 — Ask must not auto-retry persistent provider quota, promise a
 * recovery time, or collapse quota into an undifferentiated stream error.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname, '../..');
const errors = [];

function read(path) {
  return readFileSync(resolve(root, path), 'utf8');
}

const adapter = read('apps/web/src/lib/adapters/openai-chat-model-adapter.ts');
if (!/maxRetries:\s*0/.test(adapter)) {
  errors.push('openai-chat-model-adapter.ts must disable SDK retries (maxRetries: 0)');
}

const route = read('apps/web/src/app/api/auth/mobile/chat/v1/route-handlers.ts');
const native = read('apps/ios/LogYourBody/Services/ChatService.swift');
if (/few minutes/.test(route) || /few minutes/.test(native)) {
  errors.push('Ask copy must not promise recovery in a few minutes');
}
if (!/providerFailurePresentation/.test(route)) {
  errors.push('chat route-handlers must present classified provider failures');
}

const sentry = read('apps/web/src/lib/adapters/sentry.ts');
if (!/fingerprint: \['lyb-chat-provider-error', kind, code\]/.test(sentry)) {
  errors.push('Sentry chat alerts must fingerprint kind and allowlisted code');
}
if (!/kind === 'persistent_quota'/.test(sentry)) {
  errors.push('Sentry chat alerts must treat persistent quota as warning, not error');
}

const live = read('apps/web/src/app/api/auth/mobile/chat/v1/route.ts');
if (!/alertChatProviderError\(\{ code: details\?\.code/.test(live)) {
  errors.push('live chat route must pass classified provider diagnostics to Sentry');
}

if (errors.length) {
  for (const message of errors) {
    console.error(`::error::LYB-INV-CHAT-001 ${message}`);
  }
  process.exit(1);
}

console.log('LYB-INV-CHAT-001 chat-provider-quota OK');
