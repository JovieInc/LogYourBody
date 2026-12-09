import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { test } from 'node:test';
import {
  LIMIT_BYTES,
  checkSizes,
  functionIdFromNft,
  uncompressedBytesForNft,
} from './vercel-function-size-gate.mjs';

test('functionIdFromNft normalizes path', () => {
  const server = '/tmp/server';
  const id = functionIdFromNft('/tmp/server/app/api/foo/route.js.nft.json', server);
  assert.equal(id, 'app/api/foo/route');
});

test('uncompressedBytesForNft sums traced files', () => {
  const root = mkdtempSync(join(tmpdir(), 'nft-'));
  const file = join(root, 'payload.txt');
  writeFileSync(file, 'abcd');
  const nft = join(root, 'fn.nft.json');
  writeFileSync(nft, JSON.stringify({ files: [file] }));
  assert.equal(uncompressedBytesForNft(nft, root), 4);
});

test('checkSizes enforces limit and growth', () => {
  const over = LIMIT_BYTES + 1;
  const errors = checkSizes({ 'app/api/chat/route': over }, { functions: {} });
  assert.ok(errors.some((e) => e.includes('exceeds Vercel limit')));

  const growth = checkSizes(
    { 'app/api/a/route': 200 },
    { functions: { 'app/api/a/route': 100 } },
  );
  assert.ok(growth.some((e) => e.includes('grew')));

  const shrink = checkSizes(
    { 'app/api/a/route': 50 },
    { functions: { 'app/api/a/route': 100 } },
  );
  assert.equal(shrink.length, 0);
});