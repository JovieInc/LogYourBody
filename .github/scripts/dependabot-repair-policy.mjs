// Only trusted tools run in the privileged repair job. PR configuration is data.
import { execFileSync } from 'node:child_process';
import { lstatSync, readFileSync } from 'node:fs';
import { isAbsolute, join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { fileURLToPath } from 'node:url';

const git = (cwd, args) => execFileSync('git', ['-c', 'core.hooksPath=/dev/null', ...args], { cwd, encoding: 'utf8' });
const paths = (cwd, patterns, extra = []) => git(cwd, ['ls-files', '-z', ...extra, '--', ...patterns]).split('\0').filter(Boolean);
const refusal = name => new Error(`automated repair needs a manual lane: ${name} differs from trusted configuration`);

function bytes(root, name) {
  try {
    if (!lstatSync(join(root, name)).isFile()) throw refusal(name);
    return readFileSync(join(root, name));
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
}

export function trustedPin(trusted) {
  const pin = JSON.parse(readFileSync(join(trusted, 'package.json'), 'utf8')).packageManager;
  if (!/^pnpm@\d+\.\d+\.\d+(?:\+sha(?:224|256|384|512)\.[a-f0-9]+)?$/.test(pin ?? '')) {
    throw new Error('trusted packageManager must pin an exact pnpm release');
  }
  return pin;
}

export function assertDataOnlyConfig(trusted, worktree) {
  const configs = new Set(['pnpm-workspace.yaml']);
  for (const root of [trusted, worktree]) {
    for (const flags of [[], ['--others', '--exclude-standard'], ['--others', '--ignored', '--exclude-standard']]) {
      for (const name of paths(root, ['.npmrc', '**/.npmrc', 'package.json5', '**/package.json5', 'package.yaml', '**/package.yaml'], flags)) configs.add(name);
    }
  }
  // Without an installed trusted YAML parser, workspace settings are supported
  // only unchanged. Catalog/override/config updates retain their manual lane.
  for (const name of configs) {
    const a = bytes(trusted, name);
    const b = bytes(worktree, name);
    if (!isDeepStrictEqual(a, b)) throw refusal(name);
  }
  const manifests = new Set([...paths(trusted, ['package.json', '**/package.json']), ...paths(worktree, ['package.json', '**/package.json'])]);
  for (const name of manifests) {
    const a = JSON.parse(bytes(trusted, name) ?? '{}');
    const b = JSON.parse(bytes(worktree, name) ?? '{}');
    for (const field of ['packageManager', 'devEngines']) {
      if (!isDeepStrictEqual(a[field], b[field])) throw refusal(`${name}:${field}`);
    }
    if (!isDeepStrictEqual(a.pnpm?.executionEnv, b.pnpm?.executionEnv)) throw refusal(`${name}:pnpm.executionEnv`);
    if (Object.keys(b.pnpm?.configDependencies ?? {}).length) throw refusal(`${name}:pnpm.configDependencies`);
  }
}

export function repairEnvironment(trusted, worktree) {
  assertDataOnlyConfig(trusted, worktree);
  const pin = trustedPin(trusted);
  const corepack = execFileSync('which', ['corepack'], { cwd: trusted, encoding: 'utf8' }).trim();
  if (!isAbsolute(corepack)) throw new Error('trusted Corepack path must be absolute');
  const env = {};
  for (const name of ['PATH', 'HOME', 'LANG', 'LC_ALL', 'TMPDIR', 'TMP', 'TEMP', 'CI', 'GITHUB_ACTIONS', 'COREPACK_HOME']) {
    if (process.env[name] != null) env[name] = process.env[name];
  }
  return {
    ...env,
    GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null',
    COREPACK_ENABLE_PROJECT_SPEC: '0', COREPACK_ENABLE_AUTO_PIN: '0',
    COREPACK_DEFAULT_TO_LATEST: '0', COREPACK_ENABLE_NETWORK: '0',
    LYB_DATA_ONLY_PNPM_PIN: pin,
    LYB_TRUSTED_NODE: process.execPath,
    LYB_TRUSTED_COREPACK: corepack,
    LYB_TRUSTED_POLICY: fileURLToPath(import.meta.url),
    LYB_TRUSTED_ROOT: trusted,
  };
}

// Prime the exact trusted release before any PR worktree/configuration is read.
export function primeTrustedPnpm(trusted) {
  const pin = trustedPin(trusted);
  const version = execFileSync('corepack', [pin, '--version'], {
    cwd: trusted,
    env: { ...process.env, COREPACK_ENABLE_PROJECT_SPEC: '0', COREPACK_ENABLE_AUTO_PIN: '0', COREPACK_DEFAULT_TO_LATEST: '0', COREPACK_ENABLE_NETWORK: '1' },
    encoding: 'utf8',
  }).trim();
  if (version !== pin.slice(5).split('+')[0]) throw new Error('trusted pnpm version mismatch');
  return version;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  if (process.argv[2] === '--check' && process.argv[3] && process.argv[4]) {
    assertDataOnlyConfig(process.argv[3], process.argv[4]);
    if (trustedPin(process.argv[3]) !== process.env.LYB_DATA_ONLY_PNPM_PIN) throw new Error('trusted pnpm pin changed during repair');
  } else if (process.argv[2] === '--prime' && process.argv[3]) {
    console.log(primeTrustedPnpm(process.argv[3]));
  } else throw new Error('usage: dependabot-repair-policy.mjs --prime TRUSTED | --check TRUSTED WORKTREE');
}
