import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// Fixtures for the native merge-queue enrollment inline script, kept separate so
// the test suites stay under the 500-line ratchet (LYB-405).

const directory = path.dirname(fileURLToPath(import.meta.url));
export const nativeWorkflow = fs.readFileSync(
  path.join(directory, '../workflows/native-merge-queue.yml'),
  'utf8',
);
export const tokenWorkflow = fs.readFileSync(
  path.join(directory, '../workflows/merge-queue-token-enrollment.yml'),
  'utf8',
);
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
export const head = 'a'.repeat(40);
export const repository = 'JovieInc/LogYourBody';

export function inlineScript(workflow) {
  const match = workflow.match(/          script: \|\n([\s\S]*)/);
  assert.ok(match, 'Execute the production inline script without checking out privileged code');
  return new AsyncFunction(
    'github',
    'context',
    'core',
    match[1]
      .split('\n')
      .map((line) => line.slice(12))
      .join('\n'),
  );
}

export function recordingCore() {
  const messages = [];
  const tables = [];
  const summary = {
    addHeading() {
      return this;
    },
    addTable(rows) {
      tables.push(rows);
      return this;
    },
    async write() {},
  };
  return {
    messages,
    tables,
    summary,
    info: (message) => messages.push(message),
    notice: (message) => messages.push(message),
  };
}

export async function nativeScenario({
  mutate = () => {},
  enqueueError,
  queuedMutate = () => {},
  removals = [],
} = {}) {
  const run = {
    name: 'CI',
    event: 'pull_request',
    status: 'completed',
    conclusion: 'success',
    head_sha: head,
    created_at: '2026-10-10T00:00:00Z',
    repository: { full_name: repository },
    pull_requests: [{ number: 1284 }],
  };
  const pull = {
    number: 1284,
    node_id: 'PR_fixture',
    draft: false,
    state: 'open',
    labels: [],
    base: { ref: 'main', repo: { full_name: repository } },
    head: { sha: head, repo: { full_name: repository } },
  };
  const context = {
    repo: { owner: 'JovieInc', repo: 'LogYourBody' },
    eventName: 'workflow_run',
    payload: { workflow_run: run, action: 'completed', pull_request: pull },
  };
  const queued = {
    number: 1284,
    state: 'OPEN',
    isDraft: false,
    baseRefName: 'main',
    headRefOid: head,
    headRepository: { nameWithOwner: repository },
    mergeQueueEntry: { id: 'MQ_fixture', position: 1 },
  };
  mutate({ run, pull, context });
  queuedMutate(queued);
  const calls = [];
  const core = recordingCore();
  const github = {
    rest: {
      actions: {
        async listWorkflowRuns() {
          return { data: { workflow_runs: [run] } };
        },
      },
      pulls: {
        async get() {
          return { data: pull };
        },
      },
    },
    async graphql(query, variables) {
      calls.push({ query, variables });
      if (query.includes('mutation Enqueue')) {
        if (enqueueError) throw enqueueError;
        return { enqueuePullRequest: { mergeQueueEntry: queued.mergeQueueEntry } };
      }
      if (query.includes('query Removals')) {
        return { repository: { pullRequest: { timelineItems: { nodes: removals } } } };
      }
      return { repository: { pullRequest: queued } };
    },
  };
  await inlineScript(nativeWorkflow)(github, context, core);
  return { calls, core };
}

export const dequeued = ({ context }) => {
  context.eventName = 'pull_request_target';
  context.payload.action = 'dequeued';
};
export const removal = (reason, createdAt = '2026-10-11T00:00:00Z') => ({ reason, createdAt });

export function alreadyQueuedError(type = 'UNPROCESSABLE') {
  return Object.assign(new Error('GraphQL enrollment failed'), {
    errors: [{ type, message: 'Pull request is already in the queue' }],
  });
}

export function graphqlFailure(errors) {
  return Object.assign(new Error('GraphQL enrollment failed'), { errors });
}
