import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { normalizeSectionLinks, splitTopLevelSections } from './prove-agents-split.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = resolve(HERE, '..', '..');

const agentsPath = resolve(REPO_ROOT, 'AGENTS.md');
const manifest = JSON.parse(
  readFileSync(resolve(HERE, 'agents-split-manifest.json'), 'utf8')
);

const full = readFileSync(agentsPath, 'utf8');
const sections = splitTopLevelSections(full);

// Trailing content after last ## (turborepo block + company canon) attaches to repository-documentation
const repoDocHeading = '## Repository documentation';
const repoIdx = full.indexOf(repoDocHeading);
if (repoIdx < 0) throw new Error('missing repository documentation section');
const tailFromRepo = full.slice(repoIdx);

const baseline = [];
for (const [shard, headings] of Object.entries(manifest)) {
  let body = '';
  for (const heading of headings) {
    if (heading === repoDocHeading) {
      body += tailFromRepo;
      const hash = createHash('sha256')
        .update(normalizeSectionLinks(tailFromRepo))
        .digest('hex');
      baseline.push({ heading, sha256: hash, shard });
      continue;
    }
    const section = sections.get(heading);
    if (!section) throw new Error(`missing section in AGENTS.md: ${heading}`);
    body += section;
    const hash = createHash('sha256').update(normalizeSectionLinks(section)).digest('hex');
    baseline.push({ heading, sha256: hash, shard });
  }
  const out = resolve(REPO_ROOT, shard);
  mkdirSync(dirname(out), { recursive: true });
  writeFileSync(out, body.endsWith('\n') ? body : `${body}\n`);
}

writeFileSync(
  resolve(HERE, 'agents-sections.json'),
  `${JSON.stringify(baseline, null, 2)}\n`
);
console.log(`Wrote ${baseline.length} section hashes and ${Object.keys(manifest).length} shards.`);