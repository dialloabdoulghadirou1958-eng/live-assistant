import test from 'node:test';
import assert from 'node:assert/strict';

import {
  buildLiveKitTokenResponse,
  DEFAULT_TOKEN_TTL_SECONDS,
  getLiveKitEnvConfig,
  getTokenSecurityConfig,
  isCorsOriginAllowed,
  issueSignedClientToken,
  LiveKitTokenError,
  MAX_TOKEN_TTL_SECONDS,
  signLiveKitAccessJwt,
  sanitizeDispatchMetadata,
  TokenRateLimiter,
  validateLiveKitModel,
  verifyBearerAuth,
} from '../livekit_token_helper.mjs';

function decodeJwtPayload(token) {
  const [, payload] = token.split('.');
  const normalized = payload.replace(/-/g, '+').replace(/_/g, '/');
  return JSON.parse(Buffer.from(normalized, 'base64').toString('utf8'));
}

test('getLiveKitEnvConfig returns null when any variable is missing', () => {
  assert.equal(getLiveKitEnvConfig({}), null);
  assert.equal(getLiveKitEnvConfig({ LIVEKIT_URL: 'wss://x', LIVEKIT_API_KEY: 'k' }), null);
  assert.deepEqual(
    getLiveKitEnvConfig({
      LIVEKIT_URL: 'wss://live.example.cloud',
      LIVEKIT_API_KEY: 'key1',
      LIVEKIT_API_SECRET: 'secret1',
    }),
    { url: 'wss://live.example.cloud', apiKey: 'key1', apiSecret: 'secret1' },
  );
});

test('validateLiveKitModel accepts only gemini-4-live and gemini-3.8-live', () => {
  assert.equal(validateLiveKitModel('gemini-4-live'), 'gemini-4-live');
  assert.equal(validateLiveKitModel(' gemini-3.8-live '), 'gemini-3.8-live');
  for (const bad of ['', 'gemini-live-1', 'google/gemini-4-live', 'gemini-2.5-flash']) {
    assert.throws(() => validateLiveKitModel(bad), LiveKitTokenError);
  }
});

test('sanitizeDispatchMetadata enforces allowed model and caps instructions', () => {
  const meta = sanitizeDispatchMetadata(
    JSON.stringify({
      model: 'gemini-3.8-live',
      voice: 'Kore',
      language: 'fr-FR',
      instructions: 'a'.repeat(20000),
    }),
  );
  assert.equal(meta.model, 'gemini-3.8-live');
  assert.equal(meta.voice, 'Kore');
  assert.equal(meta.instructions.length, 16000);
});

test('buildLiveKitTokenResponse signs valid HS256 JWT with bounded TTL and agent dispatch', () => {
  const result = buildLiveKitTokenResponse(
    {
      room_name: 'room-test-1',
      participant_identity: 'spoofed-id',
      participant_name: 'Alice',
      ttl_seconds: 99999,
      room_config: {
        agents: [
          {
            agent_name: 'live-assistant-gemini',
            metadata: JSON.stringify({
              model: 'gemini-4-live',
              voice: 'Puck',
              language: 'fr-FR',
            }),
          },
        ],
      },
    },
    {
      url: 'wss://live-assistant-lb3kx7yo.livekit.cloud',
      apiKey: 'APIkeyExample',
      apiSecret: 'super-secret-value-for-test-only',
    },
    { authenticatedSubject: 'verified-user-42' },
  );

  assert.equal(result.server_url, 'wss://live-assistant-lb3kx7yo.livekit.cloud');
  assert.equal(result.room_name, 'room-test-1');
  assert.equal(result.expires_in, MAX_TOKEN_TTL_SECONDS);

  const payload = decodeJwtPayload(result.participant_token);
  assert.equal(payload.sub, 'verified-user-42');
  assert.equal(payload.exp - payload.iat, MAX_TOKEN_TTL_SECONDS);
  assert.equal(payload.video.room, 'room-test-1');
  assert.equal(payload.video.roomJoin, true);
  assert.equal(payload.roomConfig.agents[0].agentName, 'live-assistant-gemini');
  assert.deepEqual(JSON.parse(payload.roomConfig.agents[0].metadata), {
    model: 'gemini-4-live',
    voice: 'Puck',
    language: 'fr-FR',
  });

  const defaultJwt = signLiveKitAccessJwt({
    apiKey: 'k',
    apiSecret: 's',
    roomName: 'r',
    participantIdentity: 'u',
    agentName: 'live-assistant-gemini',
    agentMetadataJson: '{"model":"gemini-4-live"}',
  });
  const defaultPayload = decodeJwtPayload(defaultJwt);
  assert.equal(defaultPayload.exp - defaultPayload.iat, DEFAULT_TOKEN_TTL_SECONDS);
});

test('buildLiveKitTokenResponse rejects missing config and unsafe room/identity', () => {
  assert.throws(() => buildLiveKitTokenResponse({}, null), LiveKitTokenError);
  assert.throws(
    () =>
      buildLiveKitTokenResponse(
        {
          room_name: 'bad room/../../x',
          metadata: { model: 'gemini-4-live' },
        },
        { url: 'wss://x', apiKey: 'k', apiSecret: 's' },
      ),
    LiveKitTokenError,
  );
});

test('verifyBearerAuth verifies HMAC session tokens, static tokens, and fails closed in production', () => {
  const secret = 'unit-test-hmac-secret-at-least-32-chars';
  const prodMissing = getTokenSecurityConfig({ NODE_ENV: 'production' });
  assert.equal(prodMissing.misconfiguredInProduction, true);
  assert.throws(() => verifyBearerAuth('', prodMissing), (err) => err.statusCode === 503);

  const devPreview = getTokenSecurityConfig({ NODE_ENV: 'development' });
  assert.equal(devPreview.authRequired, false);
  assert.equal(verifyBearerAuth('', devPreview).mode, 'anonymous-preview');

  const prodHmac = getTokenSecurityConfig({
    NODE_ENV: 'production',
    LIVEKIT_TOKEN_AUTH_SECRET: secret,
  });
  assert.throws(() => verifyBearerAuth('', prodHmac), (err) => err.statusCode === 401);
  assert.throws(() => verifyBearerAuth('Bearer invalid.token', prodHmac), (err) => err.statusCode === 401);

  const valid = issueSignedClientToken({ secret, subject: 'user-123', ttlSeconds: 300, nowSeconds: 1000 });
  const ok = verifyBearerAuth(`Bearer ${valid}`, prodHmac, 1050);
  assert.equal(ok.authenticated, true);
  assert.equal(ok.subject, 'user-123');
  assert.throws(() => verifyBearerAuth(`Bearer ${valid}`, prodHmac, 1500), (err) => err.statusCode === 401);

  const prodStatic = getTokenSecurityConfig({
    NODE_ENV: 'production',
    LIVEKIT_CLIENT_TOKENS: 'static-client-token-0123456789',
  });
  const okStatic = verifyBearerAuth('Bearer static-client-token-0123456789', prodStatic);
  assert.equal(okStatic.authenticated, true);
  assert.equal(okStatic.mode, 'static-bearer');
});

test('TokenRateLimiter enforces per-IP, per-user, and distinct room quotas', () => {
  let clock = 10000;
  const limiter = new TokenRateLimiter({
    userMaxRequests: 3,
    ipMaxRequests: 4,
    maxRoomsPerWindow: 2,
    windowMs: 60000,
    now: () => clock,
  });

  limiter.checkAndConsume({ ip: '1.2.3.4', subject: 'u1', roomName: 'r1' });
  limiter.checkAndConsume({ ip: '1.2.3.4', subject: 'u1', roomName: 'r2' });
  // Third distinct room blocked (429).
  assert.throws(
    () => limiter.checkAndConsume({ ip: '1.2.3.4', subject: 'u1', roomName: 'r3' }),
    (err) => err.statusCode === 429 && err.code === 'RATE_LIMIT_ROOMS' && err.retryAfterSeconds > 0,
  );
  // Existing room still allowed up to user limit (3rd req).
  limiter.checkAndConsume({ ip: '1.2.3.4', subject: 'u1', roomName: 'r1' });
  assert.throws(
    () => limiter.checkAndConsume({ ip: '1.2.3.4', subject: 'u1', roomName: 'r1' }),
    (err) => err.statusCode === 429 && err.code === 'RATE_LIMIT_USER',
  );
  // Window expiry resets counters cleanly.
  clock += 61000;
  assert.equal(
    limiter.checkAndConsume({ ip: '1.2.3.4', subject: 'u1', roomName: 'r3' }).allowed,
    true,
  );
});

test('isCorsOriginAllowed respects explicit allowlist and rejects untrusted origins', () => {
  assert.equal(isCorsOriginAllowed(undefined, {}, []).allowed, true);
  assert.equal(
    isCorsOriginAllowed('https://evil.example', { headers: { host: 'app.example' } }, []).allowed,
    false,
  );
  assert.equal(
    isCorsOriginAllowed(
      'https://app.example',
      { headers: { host: 'internal:8080', 'x-forwarded-host': 'app.example' } },
      [],
    ).allowed,
    true,
  );
  assert.equal(
    isCorsOriginAllowed('https://allowed.example', {}, ['https://allowed.example']).allowed,
    true,
  );
  assert.equal(
    isCorsOriginAllowed('https://other.example', {}, ['https://allowed.example']).allowed,
    false,
  );
});
