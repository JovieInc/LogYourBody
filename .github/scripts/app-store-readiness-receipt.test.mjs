import assert from 'node:assert/strict';
import test from 'node:test';

import { latestTestFlightUpload } from './app-store-readiness.mjs';

test('the version and build receipt comes from the Bind Release Version job', async () => {
  const raw = [];
  const github = async (path, isRaw) => {
    if (path.includes('/workflows/')) {
      return [
        {
          workflow_runs: [
            {
              id: 9,
              run_attempt: 1,
              head_sha: 'c'.repeat(40),
              head_branch: 'main',
              path: '.github/workflows/ios-release-loop.yml',
              repository: { full_name: 'JovieInc/LogYourBody' },
            },
          ],
        },
      ];
    }
    if (isRaw) {
      raw.push(path);
      return '📦 Version: 1.2.0\n🔢 Build: 20261223013656\n';
    }
    return [
      {
        jobs: [
          { id: 70, name: 'Validate Release', steps: [{ name: 'Wait for checks', conclusion: 'success' }] },
          { id: 71, name: 'Bind Release Version', steps: [{ name: 'Extract version info', conclusion: 'success' }] },
          {
            id: 72,
            name: 'Deploy to TestFlight / Deploy to TestFlight (alpha)',
            steps: [{ name: 'Upload to TestFlight', conclusion: 'success' }],
          },
        ],
      },
    ];
  };
  const upload = await latestTestFlightUpload(github);
  assert.equal(upload.version, '1.2.0');
  assert.equal(upload.build, '20261223013656');
  assert.deepEqual(raw, ['repos/JovieInc/LogYourBody/actions/jobs/71/logs']);
});
