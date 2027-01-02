import { createHash, createHmac } from 'node:crypto';

export const FOUNDER_ALERT_PATH = '/ovie/v1/customer-voice/alerts';
export const FOUNDER_ALERT_SCHEMA = 'jovie.founder-alert/v1';
const SIGNATURE_HEADER = 'x-jovie-customer-voice-signature';

/** Prod-down classes page Tim by SMS via Summer founder-alert SMS policy. */
export const URGENT_FAILURE_CLASSES = new Set(['deployment-paused', 'http-503']);

export function founderAlertId(incidentUuid) {
  return createHash('sha256').update(`lyb-386-uptime:${incidentUuid}`).digest('hex');
}

export function founderAlertSignature(body, secret, domain = FOUNDER_ALERT_SCHEMA) {
  const key = secret?.trim();
  if (!key || Buffer.byteLength(key) < 32) return {};
  const digest = createHmac('sha256', key).update(domain).update('\0').update(body).digest('hex');
  return { [SIGNATURE_HEADER]: `sha256=${digest}` };
}

export function summerTransportHeaders(oidcToken, bypassSecret) {
  if (!oidcToken?.trim()) return {};
  const headers = {
    authorization: `Bearer ${oidcToken.trim()}`,
    'x-vercel-trusted-oidc-idp-token': oidcToken.trim(),
  };
  const bypass = bypassSecret?.trim();
  if (bypass && /^[\u0021-\u007E]+$/u.test(bypass)) {
    headers['x-vercel-protection-bypass'] = bypass;
  }
  return headers;
}

function cleanLine(value, max) {
  return String(value)
    .replaceAll(/[\r\n]+/gu, ' ')
    .trim()
    .slice(0, max);
}

/** Build a signed founder alert for Summer fail-loud delivery (dashboard, then Ovie; SMS when urgent). */
export function buildUptimeFounderAlert({ incidentId, signal, issue, occurredAt, drill = false }) {
  const hostname = signal.hostname;
  const headline = cleanLine(
    drill
      ? 'LYB uptime probe drill (no outage)'
      : `LYB public site unhealthy: ${hostname} (${signal.kind})`,
    120,
  );
  const lines = [
    cleanLine(signal.detail, 160),
    cleanLine(`${issue.identifier} — controlled uptime probe LYB-386.`, 160),
  ].filter(Boolean);
  const urgent = !drill && URGENT_FAILURE_CLASSES.has(signal.kind);
  return {
    schema: FOUNDER_ALERT_SCHEMA,
    id: founderAlertId(incidentId),
    kind: drill ? 'test' : urgent ? 'payment_failed' : 'stuck',
    occurredAt,
    headline,
    lines,
  };
}

export function parseFounderAlertResponse(response, payload) {
  const ok =
    response.status === 202 &&
    payload?.ok === true &&
    ['texted', 'surfaced', 'replay'].includes(payload.result?.status);
  if (ok) return { ok: true, status: payload.result.status };
  if (response.status >= 400 && response.status < 500 && response.status !== 408) {
    return { ok: false, reason: `fail_loud_rejected_${response.status}` };
  }
  return { ok: false, reason: 'fail_loud_delivery_uncertain' };
}

export async function deliverUptimeFounderAlert(alert, { origin, secret, oidcToken, bypassSecret, fetchImpl }) {
  if (!secret?.trim()) throw new Error('uptime_fail_loud_signature_missing');
  if (!origin?.trim()) throw new Error('uptime_summer_base_missing');
  if (!oidcToken?.trim()) throw new Error('uptime_vercel_oidc_missing');
  const body = JSON.stringify(alert);
  const response = await fetchImpl(new URL(FOUNDER_ALERT_PATH, origin).href, {
    method: 'POST',
    redirect: 'error',
    signal: AbortSignal.timeout(12_000),
    headers: {
      'content-type': 'application/json',
      ...summerTransportHeaders(oidcToken, bypassSecret),
      ...founderAlertSignature(body, secret),
    },
    body,
  }).catch(() => null);
  if (!response) return { ok: false, reason: 'fail_loud_delivery_uncertain' };
  const payload = await response.json().catch(() => null);
  return parseFounderAlertResponse(response, payload);
}