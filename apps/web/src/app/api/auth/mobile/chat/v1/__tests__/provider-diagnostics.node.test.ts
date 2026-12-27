/** @jest-environment node */
import { providerDiagnostics } from '../provider-diagnostics';

it('rejects user-controlled strings even in SDK metadata fields', () => {
  const details = providerDiagnostics(
    {
      status: 'synthetic-question',
      code: 'synthetic_person',
      type: 'synthetic_answer',
      message: 'synthetic raw message',
    },
    'fixture-model',
    performance.now(),
  );
  expect(details).toEqual({
    model: 'fixture-model',
    elapsedMs: expect.any(Number),
    status: null,
    code: null,
    type: null,
  });
});
