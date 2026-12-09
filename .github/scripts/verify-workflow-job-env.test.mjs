import assert from 'node:assert/strict';
import test from 'node:test';

import { jobEnvViolations, scan } from './verify-workflow-job-env.mjs';

function workflow(jobEnv, stepEnv = '          GH_TOKEN: ${{ github.token }}') {
  return `name: Fixture
on: push
jobs:
  repair:
    runs-on: ubuntu-latest
    env:
${jobEnv}
    steps:
      - name: Run
        env:
${stepEnv}
        run: echo ok
`;
}

test('a job-level env rejects a context the runner only resolves per step', () => {
  const violations = jobEnvViolations(workflow('      COREPACK_HOME: ${{ runner.temp }}/corepack'));
  assert.equal(violations.length, 1);
  assert.equal(violations[0].context, 'runner');
  assert.equal(violations[0].job, 'repair');
  assert.equal(violations[0].line, 7);
});

test('job-level env keeps the documented contexts and ignores step-level env', () => {
  const jobEnv = [
    '      TARGET: ${{ github.workspace }}/out',
    '      FLAG: ${{ vars.FLAG }}',
    '      TOKEN: ${{ secrets.TOKEN }}',
    '      REPO: ${{ github.repository }}',
  ].join('\n');
  assert.deepEqual(jobEnvViolations(workflow(jobEnv)), []);
  assert.deepEqual(
    jobEnvViolations(workflow('      TARGET: ${{ github.workspace }}', '          TEMP: ${{ runner.temp }}')),
    [],
  );
});

test('every workflow in the repository resolves its job-level env', () => {
  assert.deepEqual(scan(), []);
});
