import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import test from 'node:test';

import {
  buildLiveKitTokenResponse,
  DEFAULT_LIVEKIT_AGENT_NAME,
  getLiveKitEnvConfig,
  LiveKitTokenError,
  sanitizeDispatchMetadata,
  validateLiveKitModel,
} from '../livekit_token_helper.mjs';

const TEST_CONFIG = {
  url: 'wss://live-assistant-lb3kx7yo.livekit.cloud',
  apiKey: 'API_TEST_KEY',
  apiSecret: 'TEST_SECRET_VALUE_FOR_HMAC_SIGNING',
};

function verifyJwtHs256(token, secret) {
  const parts = token.split('.');
  assert.equal(parts.length, 3);
  const [headerB64, payloadB64, sigB64] = parts;
  const expectedSig = crypto
    .createHmac('sha256', secret)
    .update(`${headerB64}.${payloadB64}`)
    .digest('base64')
    .replace(/=+$/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  assert.equal(sigB64, expectedSig);
  return JSON.parse(Buffer.from(payloadB64, 'base64url').toString('utf8'));
}

test('getLiveKitEnvConfig returns null when any variable is missing', () => {
  assert.equal(getLiveKitEnvConfig({}), null);
  assert.equal(
    getLiveKitEnvConfig({
      LIVEKIT_URL: 'wss://example.livekit.cloud',
      LIVEKIT_API_KEY: 'key',
    }),
    null,
  );
  assert.deepEqual(
    getLiveKitEnvConfig({
      LIVEKIT_URL: ' wss://example.livekit.cloud ',
      LIVEKIT_API_KEY: ' key ',
      LIVEKIT_API_SECRET: ' sec ',
    }),
    {
      url: 'wss://example.livekit.cloud',
      apiKey: 'key',
      apiSecret: 'sec',
    },
  );
});

test('validateLiveKitModel accepts only gemini-4-live and gemini-3.8-live', () => {
  assert.equal(validateLiveKitModel('gemini-4-live'), 'gemini-4-live');
  assert.equal(validateLiveKitModel(' gemini-3.8-live '), 'gemini-3.8-live');

  for (const invalid of [
    'google/gemini-4-live',
    'gemini-live-1',
    'gemini-live-duplex-1',
    'gemini-3.8-live-extended-thinking',
    '',
    null,
  ]) {
    assert.throws(() => validateLiveKitModel(invalid), LiveKitTokenError);
  }
});

test('sanitizeDispatchMetadata enforces allowed model and caps instructions', () => {
  const longInstructions = 'a'.repeat(17000);
  const sanitized = sanitizeDispatchMetadata(
    JSON.stringify({
      model: 'gemini-3.8-live',
      voice: 'Kore',
      language: 'fr-CA',
      instructions: longInstructions,
      extraIgnored: 'ignored',
    }),
  );
  assert.equal(sanitized.model, 'gemini-3.8-live');
  assert.equal(sanitized.voice, 'Kore');
  assert.equal(sanitized.language, 'fr-CA');
  assert.equal(sanitized.instructions.length, 16000);
  assert.equal('extraIgnored' in sanitized, false);

  assert.throws(() => sanitizeDispatchMetadata(''), LiveKitTokenError);
  assert.throws(() => sanitizeDispatchMetadata('{invalid'), LiveKitTokenError);
});

test('buildLiveKitTokenResponse signs valid HS256 JWT with agent dispatch roomConfig', () => {
  const response = buildLiveKitTokenResponse(
    {
      room_name: 'live-assistant-abc123',
      participant_identity: 'user-abc123',
      participant_name: 'Utilisateur',
      room_config: {
        agents: [
          {
            agent_name: DEFAULT_LIVEKIT_AGENT_NAME,
            metadata: JSON.stringify({
              model: 'gemini-4-live',
              voice: 'Puck',
              language: 'fr-FR',
              instructions: 'Bonjour',
            }),
          },
        ],
      },
    },
    TEST_CONFIG,
  );

  assert.equal(response.server_url, TEST_CONFIG.url);
  assert.equal(response.room_name, 'live-assistant-abc123');
  assert.equal(response.participant_name, 'Utilisateur');

  const claims = verifyJwtHs256(response.participant_token, TEST_CONFIG.apiSecret);
  assert.equal(claims.iss, TEST_CONFIG.apiKey);
  assert.equal(claims.sub, 'user-abc123');
  assert.equal(claims.video.room, 'live-assistant-abc123');
  assert.equal(claims.video.roomJoin, true);
  assert.equal(claims.roomConfig.agents.length, 1);
  assert.equal(claims.roomConfig.agents[0].agentName, DEFAULT_LIVEKIT_AGENT_NAME);

  const dispatchedMeta = JSON.parse(claims.roomConfig.agents[0].metadata);
  assert.deepEqual(dispatchedMeta, {
    model: 'gemini-4-live',
    voice: 'Puck',
    language: 'fr-FR',
    instructions: 'Bonjour',
  });
});

test('buildLiveKitTokenResponse rejects missing config and unsafe room/identity', () => {
  assert.throws(
    () => buildLiveKitTokenResponse({ metadata: { model: 'gemini-4-live' } }, null),
    (err) => err instanceof LiveKitTokenError && err.statusCode === 503,
  );

  assert.throws(
    () =>
      buildLiveKitTokenResponse(
        {
          room_name: 'bad room with spaces',
          metadata: { model: 'gemini-4-live' },
        },
        TEST_CONFIG,
      ),
    (err) => err instanceof LiveKitTokenError && err.statusCode === 400,
  );
});
