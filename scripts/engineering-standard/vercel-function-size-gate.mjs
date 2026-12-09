#!/usr/bin/env node
/**
 * Vercel serverless function uncompressed size guard (JOV-17157).
 * Uses Next.js NFT manifests under apps/web/.next after `pnpm --filter logyourbody build`.
 */
import {
  existsSync,
  readFileSync,
  readdirSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = resolve(HERE, '..', '..');
export const LIMIT_BYTES = 250 * 1024 * 1024;
export const BASELINE_PATH = 'scripts/engineering-standard/vercel-function-size.baseline.json';

/** @param {string} dir */
function walkNftFiles(dir, out = []) {
  if (!existsSync(dir)) return out;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) walkNftFiles(path, out);
    else if (entry.isFile() && entry.name.endsWith('.nft.json')) out.push(path);
  }
  return out;
}

/**
 * @param {string} nftPath
 * @param {string} repoRoot
 */
export function uncompressedBytesForNft(nftPath, repoRoot = REPO_ROOT) {
  const manifest = JSON.parse(readFileSync(nftPath, 'utf8'));
  const files = Array.isArray(manifest.files) ? manifest.files : [];
  const nftDir = dirname(nftPath);
  let total = 0;
  for (const rel of files) {
    const abs = resolve(nftDir, rel);
    if (!existsSync(abs)) {
      const fromRoot = resolve(repoRoot, rel);
      if (!existsSync(fromRoot)) continue;
      total += statSync(fromRoot).size;
      continue;
    }
    total += statSync(abs).size;
  }
  return total;
}

/**
 * @param {string} nftPath
 * @param {string} serverRoot
 */
export function functionIdFromNft(nftPath, serverRoot) {
  const rel = relative(serverRoot, nftPath).replace(/\.nft\.json$/, '').replace(/\\/g, '/');
  return rel.replace(/\.js$/, '');
}

/**
 * @param {string} appDir relative to repo root (apps/web)
 */
export function measureFunctions(appDir = 'apps/web', root = REPO_ROOT) {
  const serverDir = resolve(root, appDir, '.next/server');
  const nftPaths = walkNftFiles(serverDir);
  /** @type {Record<string, number>} */
  const sizes = {};
  for (const nftPath of nftPaths) {
    const id = functionIdFromNft(nftPath, serverDir);
    const bytes = uncompressedBytesForNft(nftPath, root);
    sizes[id] = Math.max(sizes[id] ?? 0, bytes);
  }
  return sizes;
}

/**
 * @param {Record<string, number>} sizes
 * @param {{ functions?: Record<string, number> }} baseline
 */
export function checkSizes(sizes, baseline) {
  const errors = [];
  const base = baseline.functions ?? {};
  const hasBaseline = Object.keys(base).length > 0;
  for (const [id, bytes] of Object.entries(sizes)) {
    if (bytes > LIMIT_BYTES) {
      errors.push(
        `${id}: ${bytes} bytes exceeds Vercel limit ${LIMIT_BYTES} (${(bytes / (1024 * 1024)).toFixed(1)} MiB)`,
      );
    }
    const recorded = base[id];
    if (typeof recorded === 'number' && bytes > recorded) {
      errors.push(
        `${id}: grew ${recorded} -> ${bytes} bytes (ratchet; shrink bundle or justify deliberate debt)`,
      );
    }
  }
  if (hasBaseline) {
    for (const id of Object.keys(base)) {
      if (!(id in sizes)) {
        errors.push(`${id}: missing from build output (update baseline if route removed)`);
      }
    }
  }
  return errors;
}

export function loadBaseline(root = REPO_ROOT) {
  const path = resolve(root, BASELINE_PATH);
  if (!existsSync(path)) return { schema: 'lyb.vercel-function-size/v1', functions: {} };
  return JSON.parse(readFileSync(path, 'utf8'));
}

function main() {
  const args = process.argv.slice(2);
  const write = args.includes('--write-baseline');
  const appIdx = args.indexOf('--app-dir');
  const appDir = appIdx >= 0 ? args[appIdx + 1] : 'apps/web';

  const sizes = measureFunctions(appDir);
  if (Object.keys(sizes).length === 0) {
    console.error(
      '::error::No server NFT manifests found; run `pnpm --filter logyourbody build` first',
    );
    process.exit(1);
  }

  if (write) {
    const payload = {
      schema: 'lyb.vercel-function-size/v1',
      limitBytes: LIMIT_BYTES,
      functions: sizes,
    };
    const out = resolve(REPO_ROOT, BASELINE_PATH);
    writeFileSync(out, `${JSON.stringify(payload, null, 2)}\n`);
    console.log(`Wrote ${BASELINE_PATH} (${Object.keys(sizes).length} functions)`);
    return;
  }

  const baseline = loadBaseline();
  const errors = checkSizes(sizes, baseline);
  for (const error of errors) console.error(`::error::${error}`);
  if (errors.length) process.exit(1);
  console.log(`vercel-function-size: ${Object.keys(sizes).length} functions within baseline`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  main();
}