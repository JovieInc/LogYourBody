import { providerDiagnostics, providerFailurePresentation } from './provider-diagnostics';
import { NextRequest, NextResponse } from 'next/server';
import { z } from 'zod';
import type { JovieUserInfo } from '@/lib/auth/jovie-oauth';
import { applyClinicalGuardrail, holdCoachReplyForReview } from '@/lib/chat/coach-scaffold';
import { buildChatModelMessages, isTrainingQuestion } from '@/lib/chat/context';
import { hasUnauthorizedTrainingQuantity } from '@/lib/chat/training-number-boundary';
import { coachPersonaGuardrailsEnabled } from '@/lib/flags/coach-persona';
import type { NextWorkoutResult } from '@/lib/training/service';
import {
  CHAT_PROTOCOL_VERSION,
  type ChatConversationPort,
  type StoredChatMessage,
} from '@/lib/ports/chat-conversations';
import type { ChatModelMessage, ChatModelPort } from '@/lib/ports/chat-model';
import type { BodyMetricsPort } from '@/lib/ports/body-metrics';
import type { UserDirectoryPort } from '@/lib/ports/user-directory';

const ChatRequestSchema = z
  .object({
    protocolVersion: z.literal(CHAT_PROTOCOL_VERSION),
    conversationId: z.string().uuid(),
    clientMessageId: z.string().uuid(),
    message: z.string().trim().min(1).max(2_000),
    voiceMode: z.boolean().optional().default(false),
  })
  .strict();

type ChatStreamOutcome =
  | 'started'
  | 'completed'
  | 'provider_error'
  | 'completion_persistence_error'
  | 'client_cancelled'
  | 'failure_persistence_error';

type ChatRouteDependencies = {
  proposeTrainingSteering?: (input: {
    subject: string;
    requestId: string;
    utterance: string;
  }) => Promise<{ content: string; proposalId?: string } | null>;
  authenticate: (request: NextRequest) => Promise<JovieUserInfo | null>;
  conversations: ChatConversationPort;
  bodyMetrics: BodyMetricsPort;
  users: UserDirectoryPort;
  createModel: () => ChatModelPort;
  modelName: string;
  createLeaseToken: () => string;
  reportStreamOutcome?: (
    outcome: ChatStreamOutcome,
    details?: ReturnType<typeof providerDiagnostics>,
  ) => void;
  getTrainingOutput?: (subject: string) => Promise<NextWorkoutResult | null>;
};

const encoder = new TextEncoder();
const TRAINING_NUMBER_FALLBACK =
  'Use the workout shown in your app. I can explain the plan, but I cannot add quantities the engine did not return.';

function event(name: string, payload: Record<string, unknown>): Uint8Array {
  return encoder.encode(`event: ${name}\ndata: ${JSON.stringify(payload)}\n\n`);
}

function streamHeaders() {
  return {
    'Cache-Control': 'no-cache, no-store, no-transform',
    'Content-Type': 'text/event-stream; charset=utf-8',
    'X-Accel-Buffering': 'no',
  };
}

function jsonError(code: string, status: number, headers?: HeadersInit) {
  return NextResponse.json(
    { version: CHAT_PROTOCOL_VERSION, error: code },
    { status, headers: { 'Cache-Control': 'no-store', ...headers } },
  );
}

function replayResponse(input: {
  conversationId: string;
  clientMessageId: string;
  message: StoredChatMessage;
}) {
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(
        event('meta', {
          version: CHAT_PROTOCOL_VERSION,
          conversationId: input.conversationId,
          clientMessageId: input.clientMessageId,
          replayed: true,
        }),
      );
      controller.enqueue(
        event('delta', {
          version: CHAT_PROTOCOL_VERSION,
          text: input.message.content,
        }),
      );
      controller.enqueue(
        event('done', {
          version: CHAT_PROTOCOL_VERSION,
          messageId: input.message.id,
          createdAt: input.message.createdAt,
          replayed: true,
        }),
      );
      controller.close();
    },
  });
  return new Response(body, { status: 200, headers: streamHeaders() });
}

export function createChatRouteHandlers(dependencies: ChatRouteDependencies) {
  function reportStreamOutcome(
    outcome: ChatStreamOutcome,
    details?: ReturnType<typeof providerDiagnostics>,
  ) {
    try {
      if (details) dependencies.reportStreamOutcome?.(outcome, details);
      else dependencies.reportStreamOutcome?.(outcome);
    } catch {
      // An unavailable diagnostic sink must not interrupt the answer lifecycle.
    }
  }

  async function authorized(request: NextRequest) {
    return dependencies.authenticate(request);
  }

  return {
    async GET(request: NextRequest) {
      const identity = await authorized(request);
      if (!identity) return jsonError('unauthorized', 401);

      await dependencies.conversations.purgeExpired();
      const conversation = await dependencies.conversations.getLatest(identity.sub);
      return NextResponse.json(
        { version: CHAT_PROTOCOL_VERSION, conversation },
        { headers: { 'Cache-Control': 'no-store' } },
      );
    },

    async DELETE(request: NextRequest) {
      const identity = await authorized(request);
      if (!identity) return jsonError('unauthorized', 401);

      const conversationId = request.nextUrl.searchParams.get('conversationId');
      if (!conversationId || !z.string().uuid().safeParse(conversationId).success) {
        return jsonError('invalid_conversation_id', 400);
      }

      await dependencies.conversations.purgeExpired();
      const deleted = await dependencies.conversations.deleteConversation(
        identity.sub,
        conversationId,
      );
      if (!deleted) return jsonError('conversation_not_found', 404);
      return new NextResponse(null, { status: 204, headers: { 'Cache-Control': 'no-store' } });
    },

    async POST(request: NextRequest) {
      const identity = await authorized(request);
      if (!identity) return jsonError('unauthorized', 401);

      const parsed = ChatRequestSchema.safeParse(await request.json().catch(() => null));
      if (!parsed.success) return jsonError('invalid_request', 400);
      const input = parsed.data;

      const rateLimit = await dependencies.conversations.reserveRequest(identity.sub);
      if (!rateLimit.allowed) {
        return jsonError('rate_limited', 429, {
          'Retry-After': String(rateLimit.retryAfterSeconds),
        });
      }

      await dependencies.conversations.purgeExpired();
      const leaseToken = dependencies.createLeaseToken();
      const turn = await dependencies.conversations.beginTurn({
        subject: identity.sub,
        conversationId: input.conversationId,
        clientMessageId: input.clientMessageId,
        content: input.message,
        title: input.message.slice(0, 120),
        leaseToken,
      });

      if (turn.kind === 'replay') {
        return replayResponse({
          conversationId: turn.conversationId,
          clientMessageId: input.clientMessageId,
          message: turn.assistantMessage,
        });
      }
      if (turn.kind === 'in_progress') {
        return jsonError('turn_in_progress', 409, { 'Retry-After': '2' });
      }
      if (turn.kind === 'idempotency_conflict') {
        return jsonError('idempotency_conflict', 409);
      }
      if (turn.kind === 'not_found') {
        return jsonError('conversation_not_found', 404);
      }

      const abortController = new AbortController();
      const abortFromRequest = () => abortController.abort();
      request.signal.addEventListener('abort', abortFromRequest, { once: true });
      if (request.signal.aborted) abortFromRequest();

      let model: ChatModelPort;
      let modelMessages: ChatModelMessage[];
      const trainingTurn = isTrainingQuestion(input.message);
      const guardrailsEnabled = coachPersonaGuardrailsEnabled();
      const holdForReview = holdCoachReplyForReview(trainingTurn, guardrailsEnabled);
      let trainingOutput: NextWorkoutResult | null = null;
      let trainingSteering: { content: string; proposalId?: string } | null = null;
      try {
        abortController.signal.throwIfAborted();
        trainingSteering =
          (await dependencies.proposeTrainingSteering?.({
            subject: identity.sub,
            requestId: input.clientMessageId,
            utterance: input.message,
          })) ?? null;
        const [user, metrics] = await Promise.all([
          dependencies.users.getUser(identity.sub),
          dependencies.bodyMetrics.list(identity.sub, 30),
        ]);
        abortController.signal.throwIfAborted();
        trainingOutput =
          trainingTurn && !trainingSteering && dependencies.getTrainingOutput
            ? await dependencies.getTrainingOutput(identity.sub)
            : null;
        abortController.signal.throwIfAborted();
        modelMessages = buildChatModelMessages({
          user,
          metrics,
          conversationMessages: turn.conversation.messages,
          trainingOutput,
          voiceMode: input.voiceMode,
        });
        const steering = trainingSteering;
        model = steering
          ? {
              async *streamText() {
                yield { type: 'text_delta' as const, text: steering.content };
              },
            }
          : dependencies.createModel();
      } catch {
        request.signal.removeEventListener('abort', abortFromRequest);
        const cancelled = abortController.signal.aborted;
        if (cancelled) reportStreamOutcome('client_cancelled');
        try {
          await dependencies.conversations.failTurn({
            subject: identity.sub,
            turnId: turn.turnId,
            leaseToken,
            status: cancelled ? 'cancelled' : 'failed',
            failureCode: cancelled ? 'client_cancelled' : 'context_unavailable',
          });
        } catch {
          reportStreamOutcome('failure_persistence_error');
        }
        if (cancelled) return jsonError('client_cancelled', 499);
        return jsonError('chat_unavailable', 503, { 'Retry-After': '5' });
      }

      const subject = identity.sub;
      const turnId = turn.turnId;
      let phase: 'streaming' | 'completing' | 'settled' = 'streaming';
      let consumerCancelled = false;

      async function failTurnOnce(status: 'failed' | 'cancelled', failureCode: string) {
        if (phase === 'settled') return;
        phase = 'settled';
        try {
          await dependencies.conversations.failTurn({
            subject,
            turnId,
            leaseToken,
            status,
            failureCode,
          });
        } catch {
          // Persistence failure cannot suppress the terminal client error.
          reportStreamOutcome('failure_persistence_error');
        }
      }

      const body = new ReadableStream<Uint8Array>({
        async start(controller) {
          const send = (chunk: Uint8Array) => {
            if (!consumerCancelled) controller.enqueue(chunk);
          };

          send(
            event('meta', {
              version: CHAT_PROTOCOL_VERSION,
              conversationId: input.conversationId,
              clientMessageId: input.clientMessageId,
              replayed: false,
            }),
          );

          reportStreamOutcome('started');
          if (trainingSteering?.proposalId)
            send(
              event('plan_proposal', {
                version: CHAT_PROTOCOL_VERSION,
                proposalId: trainingSteering.proposalId,
                applied: false,
              }),
            );
          const started = performance.now();
          let content = '';
          let inputTokens: number | null = null;
          let outputTokens: number | null = null;

          try {
            abortController.signal.throwIfAborted();
            for await (const modelEvent of model.streamText({
              messages: modelMessages,
              maxOutputTokens: 600,
              signal: abortController.signal,
            })) {
              abortController.signal.throwIfAborted();
              if (modelEvent.type === 'text_delta') {
                content += modelEvent.text;
                if (content.length > 12_000)
                  throw Object.assign(new Error('CHAT_RESPONSE_TOO_LONG'), {
                    code: 'response_too_long',
                  });
                if (!holdForReview) {
                  send(
                    event('delta', {
                      version: CHAT_PROTOCOL_VERSION,
                      text: modelEvent.text,
                    }),
                  );
                }
              } else {
                inputTokens = modelEvent.inputTokens;
                outputTokens = modelEvent.outputTokens;
              }
            }

            abortController.signal.throwIfAborted();
            if (!content.trim())
              throw Object.assign(new Error('CHAT_EMPTY_RESPONSE'), { code: 'empty_response' });
            const trainingSafe =
              trainingTurn &&
              !trainingSteering &&
              hasUnauthorizedTrainingQuantity(content, trainingOutput)
                ? TRAINING_NUMBER_FALLBACK
                : content;
            const deliveredContent = applyClinicalGuardrail(trainingSafe, guardrailsEnabled);
            if (holdForReview) {
              send(
                event('delta', {
                  version: CHAT_PROTOCOL_VERSION,
                  text: deliveredContent,
                }),
              );
            }
            phase = 'completing';
            const stored = await dependencies.conversations.completeTurn({
              subject: identity.sub,
              turnId,
              leaseToken,
              content: deliveredContent,
              model: dependencies.modelName,
              inputTokens,
              outputTokens,
            });
            phase = 'settled';
            send(
              event('done', {
                version: CHAT_PROTOCOL_VERSION,
                messageId: stored.id,
                createdAt: stored.createdAt,
                replayed: false,
              }),
            );
            reportStreamOutcome('completed');
          } catch (error) {
            if (phase === 'settled') return;
            const cancelled = abortController.signal.aborted;
            const failureCode =
              phase === 'completing'
                ? 'completion_persistence_error'
                : cancelled
                  ? 'client_cancelled'
                  : 'provider_error';
            const diagnostics =
              failureCode === 'provider_error'
                ? providerDiagnostics(error, dependencies.modelName, started)
                : undefined;
            reportStreamOutcome(failureCode, diagnostics);
            const presentation = diagnostics
              ? providerFailurePresentation(diagnostics)
              : { retryable: true, message: 'The answer could not be completed.' };
            const writeFailure = failTurnOnce(
              failureCode === 'client_cancelled' ? 'cancelled' : 'failed',
              failureCode,
            );
            if (!cancelled) {
              send(
                event('error', {
                  version: CHAT_PROTOCOL_VERSION,
                  code: failureCode,
                  // beginTurn has committed the user message before streaming starts.
                  message:
                    failureCode === 'provider_error'
                      ? presentation.message
                      : 'The answer could not be completed.',
                  retryable: failureCode === 'provider_error' ? presentation.retryable : true,
                }),
              );
            }
            await writeFailure;
          } finally {
            request.signal.removeEventListener('abort', abortFromRequest);
            if (!consumerCancelled) controller.close();
          }
        },
        async cancel() {
          consumerCancelled = true;
          abortController.abort();
          // A completion already being written owns the turn; letting a second
          // finalizer run here could erase a durable answer.
          if (phase !== 'streaming') return;
          reportStreamOutcome('client_cancelled');
          await failTurnOnce('cancelled', 'client_cancelled');
        },
      });

      return new Response(body, { status: 200, headers: streamHeaders() });
    },
  };
}
