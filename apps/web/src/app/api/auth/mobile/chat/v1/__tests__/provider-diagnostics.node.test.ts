/** @jest-environment node */
import {
  classifyProviderFailure,
  providerDiagnostics,
  providerFailurePresentation,
  PROVIDER_SAVED_TURN_COPY,
  PROVIDER_TRANSIENT_COPY,
} from '../provider-diagnostics';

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

it('separates persistent quota from transient throttling without a timing promise', () => {
  const quota = providerDiagnostics(
    { status: 429, code: 'insufficient_quota', type: 'insufficient_quota' },
    'fixture-model',
    performance.now(),
  );
  expect(classifyProviderFailure(quota)).toBe('persistent_quota');
  expect(providerFailurePresentation(quota)).toEqual({
    kind: 'persistent_quota',
    retryable: true,
    message: PROVIDER_SAVED_TURN_COPY,
  });
  expect(PROVIDER_SAVED_TURN_COPY).not.toMatch(/minute/);

  const throttle = providerDiagnostics(
    { status: 429, code: 'rate_limit_exceeded', type: 'rate_limit_error' },
    'fixture-model',
    performance.now(),
  );
  expect(classifyProviderFailure(throttle)).toBe('transient');
  expect(providerFailurePresentation(throttle).message).toBe(PROVIDER_TRANSIENT_COPY);
  expect(PROVIDER_TRANSIENT_COPY).not.toMatch(/minute/);
});
