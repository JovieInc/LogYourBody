// SDK fields are untrusted. Even a single token can be a name, prompt or key.
const codes = new Set([
  'insufficient_quota',
  'rate_limit_exceeded',
  'invalid_api_key',
  'model_not_found',
  'context_length_exceeded',
  'billing_hard_limit_reached',
  'account_deactivated',
  'unsupported_parameter',
  'invalid_value',
  'server_error',
  'service_unavailable',
  'ETIMEDOUT',
  'ECONNRESET',
  'ENOTFOUND',
  'empty_response',
  'response_too_long',
]);
const types = new Set([
  'insufficient_quota',
  'rate_limit_error',
  'invalid_request_error',
  'authentication_error',
  'permission_error',
  'server_error',
  'api_error',
  'tokens',
  'requests',
]);
const persistentQuota = new Set(['insufficient_quota', 'billing_hard_limit_reached']);
const persistentConfig = new Set([
  'invalid_api_key',
  'model_not_found',
  'account_deactivated',
  'unsupported_parameter',
  'invalid_value',
  'context_length_exceeded',
]);

export const PROVIDER_SAVED_TURN_COPY =
  'Ask is unavailable. Your message is saved. Retry when you’re ready.';
export const PROVIDER_TRANSIENT_COPY =
  'Ask is down right now. Your message is saved. Retry when you’re ready.';

function known(value: unknown, allowed: Set<string>) {
  return typeof value === 'string' && allowed.has(value) ? value : null;
}

export function providerDiagnostics(error: unknown, model: string, started: number) {
  const details = {
    model,
    elapsedMs: Math.max(0, Math.round(performance.now() - started)),
    status: null as number | null,
    code: null as string | null,
    type: null as string | null,
  };
  try {
    if (typeof error === 'object' && error !== null) {
      const value = error as Record<string, unknown>;
      const status = value.status;
      if (typeof status === 'number' && Number.isInteger(status) && status >= 100 && status <= 599)
        details.status = status;
      details.code = known(value.code, codes);
      details.type = known(value.type, types);
    }
  } catch {
    // A throwing SDK accessor must not interfere with finalizing the turn.
  }
  return details;
}

export type ProviderFailureKind =
  'persistent_quota' | 'persistent_config' | 'transient' | 'unknown';

export function classifyProviderFailure(
  details: ReturnType<typeof providerDiagnostics>,
): ProviderFailureKind {
  if (details.code && persistentQuota.has(details.code)) return 'persistent_quota';
  if (details.code && persistentConfig.has(details.code)) return 'persistent_config';
  if (details.code === 'rate_limit_exceeded' || details.type === 'rate_limit_error') {
    return 'transient';
  }
  if (
    details.status === 429 ||
    details.status === 503 ||
    details.code === 'server_error' ||
    details.code === 'service_unavailable' ||
    details.code === 'ETIMEDOUT' ||
    details.code === 'ECONNRESET' ||
    details.code === 'ENOTFOUND'
  ) {
    return 'transient';
  }
  return 'unknown';
}

export function providerFailurePresentation(details: ReturnType<typeof providerDiagnostics>) {
  const kind = classifyProviderFailure(details);
  return {
    kind,
    retryable: kind !== 'persistent_config',
    message:
      kind === 'persistent_quota' || kind === 'persistent_config'
        ? PROVIDER_SAVED_TURN_COPY
        : PROVIDER_TRANSIENT_COPY,
  };
}
