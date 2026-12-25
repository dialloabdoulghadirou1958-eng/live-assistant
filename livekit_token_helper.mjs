import crypto from 'node:crypto';

export const ALLOWED_LIVEKIT_MODELS = Object.freeze(
  new Set(['gemini-4-live', 'gemini-3.8-live']),
);

export const DEFAULT_LIVEKIT_AGENT_NAME = 'live-assistant-gemini';

const SAFE_ROOM_ID_RE = /^[A-Za-z0-9._\-:]{1,128}$/;

export class LiveKitTokenError extends Error {
  constructor(statusCode, message) {
    super(message);
    this.name = 'LiveKitTokenError';
    this.statusCode = statusCode;
  }
}

export function getLiveKitEnvConfig(env = process.env) {
  const url = String(env.LIVEKIT_URL || '').trim();
  const apiKey = String(env.LIVEKIT_API_KEY || '').trim();
  const apiSecret = String(env.LIVEKIT_API_SECRET || '').trim();
  if (!url || !apiKey || !apiSecret) {
    return null;
  }
  return { url, apiKey, apiSecret };
}

export function validateLiveKitModel(model) {
  if (typeof model !== 'string') {
    throw new LiveKitTokenError(
      400,
      'Modèle LiveKit manquant : choisissez gemini-4-live ou gemini-3.8-live.',
    );
  }
  const trimmed = model.trim();
  if (!ALLOWED_LIVEKIT_MODELS.has(trimmed)) {
    throw new LiveKitTokenError(
      400,
      `Modèle LiveKit non autorisé ("${trimmed.slice(0, 64)}"). Seuls gemini-4-live et gemini-3.8-live sont acceptés.`,
    );
  }
  return trimmed;
}

export function sanitizeDispatchMetadata(rawMetadata) {
  let parsed;
  if (typeof rawMetadata === 'string') {
    if (!rawMetadata.trim()) {
      throw new LiveKitTokenError(400, 'Métadonnées agent LiveKit manquantes.');
    }
    try {
      parsed = JSON.parse(rawMetadata);
    } catch {
      throw new LiveKitTokenError(400, 'Métadonnées agent LiveKit JSON invalides.');
    }
  } else if (rawMetadata && typeof rawMetadata === 'object' && !Array.isArray(rawMetadata)) {
    parsed = rawMetadata;
  } else {
    throw new LiveKitTokenError(400, 'Métadonnées agent LiveKit manquantes.');
  }

  const model = validateLiveKitModel(parsed.model);
  const voice = typeof parsed.voice === 'string' && parsed.voice.trim()
    ? parsed.voice.trim().slice(0, 64)
    : 'Puck';
  const language = typeof parsed.language === 'string' && parsed.language.trim()
    ? parsed.language.trim().slice(0, 32)
    : 'fr-FR';
  const instructions = typeof parsed.instructions === 'string'
    ? parsed.instructions.trim().slice(0, 16000)
    : '';

  return {
    model,
    voice,
    language,
    ...(instructions ? { instructions } : {}),
  };
}

function base64UrlEncode(input) {
  return Buffer.from(input)
    .toString('base64')
    .replace(/=+$/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

export function signLiveKitAccessJwt({
  apiKey,
  apiSecret,
  roomName,
  participantIdentity,
  participantName,
  agentName,
  agentMetadataJson,
  ttlSeconds = 3600,
  nowSeconds = Math.floor(Date.now() / 1000),
}) {
  const header = base64UrlEncode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payloadObj = {
    iss: apiKey,
    sub: participantIdentity,
    ...(participantName ? { name: participantName } : {}),
    iat: nowSeconds,
    nbf: nowSeconds,
    exp: nowSeconds + ttlSeconds,
    jti: participantIdentity,
    video: {
      roomJoin: true,
      room: roomName,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    },
    roomConfig: {
      agents: [
        {
          agentName,
          metadata: agentMetadataJson,
        },
      ],
    },
  };
  const payload = base64UrlEncode(JSON.stringify(payloadObj));
  const signingInput = `${header}.${payload}`;
  const signature = crypto
    .createHmac('sha256', apiSecret)
    .update(signingInput)
    .digest('base64')
    .replace(/=+$/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');

  return `${signingInput}.${signature}`;
}

export function buildLiveKitTokenResponse(body, config) {
  if (!config || !config.url || !config.apiKey || !config.apiSecret) {
    throw new LiveKitTokenError(
      503,
      'LIVEKIT_URL, LIVEKIT_API_KEY ou LIVEKIT_API_SECRET non configurés sur le serveur.',
    );
  }

  const rawRoom = typeof body.room_name === 'string'
    ? body.room_name.trim()
    : (typeof body.roomName === 'string' ? body.roomName.trim() : '');
  const roomName = rawRoom || `live-assistant-${Date.now().toString(36)}`;
  if (!SAFE_ROOM_ID_RE.test(roomName)) {
    throw new LiveKitTokenError(400, 'Nom de room LiveKit invalide.');
  }

  const rawIdentity = typeof body.participant_identity === 'string'
    ? body.participant_identity.trim()
    : (typeof body.participantIdentity === 'string' ? body.participantIdentity.trim() : '');
  const participantIdentity = rawIdentity || `client-${crypto.randomUUID().slice(0, 8)}`;
  if (!SAFE_ROOM_ID_RE.test(participantIdentity)) {
    throw new LiveKitTokenError(400, 'Identité participant LiveKit invalide.');
  }

  const rawName = typeof body.participant_name === 'string'
    ? body.participant_name.trim()
    : (typeof body.participantName === 'string' ? body.participantName.trim() : '');
  const participantName = (rawName || 'Utilisateur').slice(0, 80);

  const roomConfig = body.room_config || body.roomConfig || {};
  const agents = Array.isArray(roomConfig.agents) ? roomConfig.agents : [];
  const firstAgent = agents[0] || {};

  const rawAgentName =
    (typeof firstAgent.agent_name === 'string' && firstAgent.agent_name.trim()) ||
    (typeof firstAgent.agentName === 'string' && firstAgent.agentName.trim()) ||
    DEFAULT_LIVEKIT_AGENT_NAME;
  if (!SAFE_ROOM_ID_RE.test(rawAgentName)) {
    throw new LiveKitTokenError(400, 'Nom d’agent LiveKit invalide.');
  }

  const rawMetadata =
    firstAgent.metadata !== undefined ? firstAgent.metadata : body.metadata;
  const sanitizedMetadata = sanitizeDispatchMetadata(rawMetadata);
  const metadataJson = JSON.stringify(sanitizedMetadata);

  const token = signLiveKitAccessJwt({
    apiKey: config.apiKey,
    apiSecret: config.apiSecret,
    roomName,
    participantIdentity,
    participantName,
    agentName: rawAgentName,
    agentMetadataJson: metadataJson,
  });

  return {
    server_url: config.url,
    participant_token: token,
    room_name: roomName,
    participant_name: participantName,
  };
}
