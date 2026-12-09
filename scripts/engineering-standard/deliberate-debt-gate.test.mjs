import assert from 'node:assert/strict';
import { test } from 'node:test';
import { deliberateDebtSection, evaluate, parseLabels } from './deliberate-debt-gate.mjs';

test('parseLabels accepts JSON array', () => {
  assert.deepEqual(parseLabels('["tech-debt","ci"]'), ['tech-debt', 'ci']);
});

test('tech-debt label requires Linear and payoff date', () => {
  const fail = evaluate({ body: 'noop', labels: ['tech-debt'] });
  assert.equal(fail.ok, false);
  assert.ok(fail.errors.length >= 2);

  const ok = evaluate({
    labels: ['tech-debt'],
    body: `## Deliberate tech debt
- Linear: JOV-17157
- Payoff date: 2026-12-31
`,
  });
  assert.equal(ok.ok, true);
});

test('shared-path suppression without label fails', () => {
  const diff = `--- a/packages/shared-lib/foo.ts
+++ b/packages/shared-lib/foo.ts
@@
+// eslint-disable-next-line no-console
`;
  const result = evaluate({ body: '', labels: [], diff });
  assert.equal(result.ok, false);
});

test('deliberateDebtSection extracts block', () => {
  const body = 'intro\n## Deliberate tech debt\nline\n## Other\n';
  assert.match(deliberateDebtSection(body), /line/);
});