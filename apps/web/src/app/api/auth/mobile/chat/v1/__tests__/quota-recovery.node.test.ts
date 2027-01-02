/** @jest-environment node */

import { NextRequest } from 'next/server';
import { createChatRouteHandlers } from '../route-handlers';
import { PROVIDER_SAVED_TURN_COPY, PROVIDER_TRANSIENT_COPY } from '../provider-diagnostics';
import { MemoryConversationStore } from '../../../../../../../../tests/fixtures/chat-conversations';
import type {
  ChatModelPort,
  ChatModelStreamEvent,
  ChatModelStreamRequest,
} from '@/lib/ports/chat-model';
import type { BodyMetricsPort } from '@/lib/ports/body-metrics';
import type { UserDirectoryPort } from '@/lib/ports/user-directory';

const conversationId = '11111111-1111-4111-8111-111111111111';
const clientMessageId = '22222222-2222-4222-8222-222222222222';

class CountingModel implements ChatModelPort {
  calls = 0;
  error: Record<string, unknown> = {
    status: 429,
    code: 'insufficient_quota',
    type: 'insufficient_quota',
  };

  async *streamText(_request: ChatModelStreamRequest): AsyncIterable<ChatModelStreamEvent> {
    this.calls += 1;
    throw Object.assign(new Error('synthetic quota'), this.error);
  }
}

function handlers(model: CountingModel) {
  const store = new MemoryConversationStore();
  return {
    store,
    model,
    handlers: createChatRouteHandlers({
      authenticate: async () => ({ sub: 'user-a' }),
      conversations: store,
      bodyMetrics: { list: async () => [], upsert: jest.fn() } as BodyMetricsPort,
      users: {
        recordSignIn: jest.fn(),
        getUser: async () => ({
          subject: 'user-a',
          phoneNumber: null,
          email: null,
          displayName: null,
          avatarUrl: null,
          profileData: {},
          onboardingCompletedAt: null,
          legalAcceptedAt: null,
          termsVersion: null,
          privacyVersion: null,
        }),
        updateProfile: jest.fn(),
        deleteUser: jest.fn(),
      } as unknown as UserDirectoryPort,
      createModel: () => model,
      modelName: 'fixture-model',
      createLeaseToken: () => '33333333-3333-4333-8333-000000000001',
    }),
  };
}

function post() {
  return new NextRequest('http://localhost/api/auth/mobile/chat/v1', {
    method: 'POST',
    headers: { authorization: 'Bearer user-a', 'content-type': 'application/json' },
    body: JSON.stringify({
      protocolVersion: 1,
      conversationId,
      clientMessageId,
      message: 'How am I doing?',
    }),
  });
}

it('keeps persistent quota recoverable without a timing promise or extra model calls', async () => {
  const { handlers: route, model, store } = handlers(new CountingModel());
  const stream = await (await route.POST(post())).text();
  expect(model.calls).toBe(1);
  expect(stream).toContain(PROVIDER_SAVED_TURN_COPY);
  expect(stream).not.toContain('few minutes');
  expect(stream).toContain('"retryable":true');
  expect([...store.turns.values()][0]?.status).toBe('failed');

  const retried = await route.POST(post());
  expect(await retried.text()).toContain(PROVIDER_SAVED_TURN_COPY);
  expect(model.calls).toBe(2);
});

it('classifies configuration failure as non-retryable and throttling as retryable', async () => {
  const configModel = new CountingModel();
  configModel.error = { status: 401, code: 'invalid_api_key', type: 'authentication_error' };
  const configRoute = handlers(configModel);
  const configStream = await (await configRoute.handlers.POST(post())).text();
  expect(configStream).toContain(PROVIDER_SAVED_TURN_COPY);
  expect(configStream).toContain('"retryable":false');

  const throttleModel = new CountingModel();
  throttleModel.error = { status: 429, code: 'rate_limit_exceeded', type: 'rate_limit_error' };
  const throttleRoute = handlers(throttleModel);
  const throttleStream = await (await throttleRoute.handlers.POST(post())).text();
  expect(throttleStream).toContain(PROVIDER_TRANSIENT_COPY);
  expect(throttleStream).not.toContain('few minutes');
  expect(throttleStream).toContain('"retryable":true');
});
