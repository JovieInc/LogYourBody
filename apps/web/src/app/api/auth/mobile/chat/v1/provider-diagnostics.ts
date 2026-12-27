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
