/**
 * @jest-environment node
 */
import { OpenAIChatModelAdapter } from './openai-chat-model-adapter';

jest.mock('server-only', () => ({}));

it('does not repeat a persistent quota failure', async () => {
  let calls = 0;
  const fetchImpl: typeof fetch = async () => {
    calls += 1;
    return new Response(
      JSON.stringify({
        error: {
          message: 'synthetic',
          type: 'insufficient_quota',
          code: 'insufficient_quota',
        },
      }),
      { status: 429, headers: { 'content-type': 'application/json' } },
    );
  };
  const adapter = new OpenAIChatModelAdapter('sk-test', 'gpt-4o-mini', fetchImpl);
  await expect(async () => {
    for await (const event of adapter.streamText({
      messages: [{ role: 'user', content: 'synthetic' }],
      maxOutputTokens: 16,
      signal: new AbortController().signal,
    })) {
      void event;
    }
  }).rejects.toMatchObject({ status: 429, code: 'insufficient_quota' });
  expect(calls).toBe(1);
});
