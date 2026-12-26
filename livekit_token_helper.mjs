import crypto from 'node:crypto';

export const ALLOWED_LIVEKIT_MODELS = Object.freeze(
  new Set(['gemini-4-live', 'gemini-3.8-live']),
);

export const DEFAULT_LIVEKIT_AGENT_NAME = 'live-assistant-gemini';
export const DEFAULT_TOKEN_TTL_SECONDS = 900; // 15 minutes
export const MIN_TOKEN_TTL_SECONDS = 60;
export const MAX_TOKEN_TTL_SECONDS = 1800; // 30 minutes max

const SAFE_ROOM_ID_RE = /^[A-Za-z0-9._\-:]{1,128}$/;

export class LiveKitTokenError extends Error {
  constructor(statusCode, message, { retryAfterSeconds = null, code = null } = {}) {
    super(message);
    this.name = 'LiveKitTokenError';
    this.statusCode = statusCode;
    this.retryAfterSeconds = retryAfterSeconds;
    this.code = code;
  }
}

export function sanitizeLogText(text) {
  return String(text || '')
    .replace(/AIza[0-9A-Za-z\-_]{10,}/g, '[REDACTED_KEY]')
    .replace(/eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}/g, '[REDACTED_JWT]')
    .replace(/(Bearer\s+)[A-Za-z0-9._\-~+/=]+/gi, '$1[REDACTED]')
    .replace(/([?&](?:key|token|auth_token|access_token)=)[^&\s]+/gi, '$1[REDACTED]')
    .slice(0, 300);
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

export function clampTokenTtlSeconds(raw, fallback = DEFAULT_TOKEN_TTL_SECONDS) {
  const num = Number(raw);
  const base = Number.isFinite(num) && num > 0 ? num : fallback;
  return Math.max(MIN_TOKEN_TTL_SECONDS, Math.min(MAX_TOKEN_TTL_SECONDS, Math.round(base)));
}

export function getTokenSecurityConfig(env = process.env) {
  const nodeEnv = String(env.NODE_ENV || '').trim().toLowerCase();
  const isProduction = nodeEnv === 'production';
  const authSecret = String(env.LIVEKIT_TOKEN_AUTH_SECRET || '').trim();
  const staticTokensRaw = String(env.LIVEKIT_CLIENT_TOKENS || '').trim();
  const staticTokens = staticTokensRaw
    ? staticTokensRaw.split(',').map((t) => t.trim()).filter((t) => t.length >= 16)
    : [];
  const allowAnonymous = String(env.LIVEKIT_ALLOW_ANONYMOUS_TOKENS || '').trim() === '1';
  const allowedOriginsRaw = String(env.LIVEKIT_ALLOWED_ORIGINS || '').trim();
  const allowedOrigins = allowedOriginsRaw
    ? allowedOriginsRaw.split(',').map((o) => o.trim().toLowerCase()).filter(Boolean)
    : [];
  const defaultTtlSeconds = clampTokenTtlSeconds(
    env.LIVEKIT_TOKEN_TTL_SECONDS,
    DEFAULT_TOKEN_TTL_SECONDS,
  );
  const userMaxRequests = Math.max(
    1,
    Number.parseInt(String(env.LIVEKIT_RATE_LIMIT_USER_MAX || '12'), 10) || 12,
  );
  const ipMaxRequests = Math.max(
    1,
    Number.parseInt(String(env.LIVEKIT_RATE_LIMIT_IP_MAX || '20'), 10) || 20,
  );
  const maxRoomsPerWindow = Math.max(
    1,
    Number.parseInt(String(env.LIVEKIT_RATE_LIMIT_ROOMS_MAX || '6'), 10) || 6,
  );
  const windowMs = Math.max(
    1000,
    Number.parseInt(String(env.LIVEKIT_RATE_LIMIT_WINDOW_MS || String(10 * 60 * 1000)), 10) ||
      10 * 60 * 1000,
  );

  const authConfigured = authSecret.length >= 16 || staticTokens.length > 0;
  // Production fails closed if no auth secret/token is configured unless
  // explicitly opted into anonymous mode.
  const authRequired = authConfigured || (isProduction && !allowAnonymous);
  const misconfiguredInProduction = isProduction && !authConfigured && !allowAnonymous;

  return {
    isProduction,
    authSecret,
    staticTokens,
    allowAnonymous,
    authConfigured,
    authRequired,
    misconfiguredInProduction,
    allowedOrigins,
    defaultTtlSeconds,
    rateLimit: {
      userMaxRequests,
      ipMaxRequests,
      maxRoomsPerWindow,
      windowMs,
      storeMode: 'in-memory-single-instance',
    },
  };
}

function base64UrlEncode(input) {
  return Buffer.from(input)
    .toString('base64')
    .replace(/=+$/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

function base64UrlDecodeToBuffer(segment) {
  const normalized = String(segment || '').replace(/-/g, '+').replace(/_/g, '/');
  const pad = normalized.length % 4;
  const padded = pad === 0 ? normalized : normalized + '='.repeat(4 - pad);
  return Buffer.from(padded, 'base64');
}

function timingSafeEqualUtf8(a, b) {
  const bufA = Buffer.from(String(a), 'utf8');
  const bufB = Buffer.from(String(b), 'utf8');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

/**
 * Issues a short-lived HMAC-SHA256 client session token for authenticating
 * requests to `POST /api/livekit/token` without storing server secrets in the app.
 */
export function issueSignedClientToken({
  secret,
  subject,
  ttlSeconds = 3600,
  nowSeconds = Math.floor(Date.now() / 1000),
}) {
  if (!secret || secret.length < 16) {
    throw new Error('LIVEKIT_TOKEN_AUTH_SECRET must be at least 16 characters.');
  }
  const cleanSub = String(subject || '').trim();
  if (!SAFE_ROOM_ID_RE.test(cleanSub)) {
    throw new Error('Invalid subject identifier.');
  }
  const payload = base64UrlEncode(
    JSON.stringify({
      sub: cleanSub,
      iat: nowSeconds,
      exp: nowSeconds + Math.max(60, Math.round(ttlSeconds)),
      scope: 'livekit:token',
    }),
  );
  const sig = crypto
    .createHmac('sha256', secret)
    .update(payload)
    .digest('base64')
    .replace(/=+$/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  return `${payload}.${sig}`;
}

/**
 * Verifies `Authorization: Bearer <token>` against HMAC-SHA256 signed session
 * tokens or configured static bearer tokens using constant-time comparison.
 */
export function verifyBearerAuth(authHeader, securityConfig, nowSeconds = Math.floor(Date.now() / 1000)) {
  if (securityConfig.misconfiguredInProduction) {
    throw new LiveKitTokenError(
      503,
      'Authentification requise en production : configurez LIVEKIT_TOKEN_AUTH_SECRET ou LIVEKIT_CLIENT_TOKENS sur le serveur.',
      { code: 'AUTH_NOT_CONFIGURED' },
    );
  }

  if (!securityConfig.authRequired) {
    return { authenticated: false, subject: null, mode: 'anonymous-preview' };
  }

  const rawHeader = String(authHeader || '').trim();
  if (!rawHeader.toLowerCase().startsWith('bearer ')) {
    throw new LiveKitTokenError(
      401,
      'Authentification requise (en-tête Authorization: Bearer manquant).',
      { code: 'AUTH_MISSING' },
    );
  }
  const token = rawHeader.slice(7).trim();
  if (!token) {
    throw new LiveKitTokenError(401, 'Jeton Bearer vide.', { code: 'AUTH_INVALID' });
  }

  // 1. Check HMAC-signed client session token (`<payload>.<sig>`).
  if (securityConfig.authSecret.length >= 16 && token.includes('.')) {
    const parts = token.split('.');
    if (parts.length === 2 && parts[0] && parts[1]) {
      const expectedSig = crypto
        .createHmac('sha256', securityConfig.authSecret)
        .update(parts[0])
        .digest('base64')
        .replace(/=+$/g, '')
        .replace(/\+/g, '-')
        .replace(/\//g, '_');
      if (timingSafeEqualUtf8(parts[1], expectedSig)) {
        let claims;
        try {
          claims = JSON.parse(base64UrlDecodeToBuffer(parts[0]).toString('utf8'));
        } catch {
          throw new LiveKitTokenError(401, 'Jeton de session invalide.', { code: 'AUTH_INVALID' });
        }
        if (
          !claims ||
          typeof claims !== 'object' ||
          typeof claims.sub !== 'string' ||
          !SAFE_ROOM_ID_RE.test(claims.sub) ||
          typeof claims.exp !== 'number' ||
          claims.exp <= nowSeconds
        ) {
          throw new LiveKitTokenError(401, 'Jeton de session expiré ou invalide.', {
            code: 'AUTH_EXPIRED',
          });
        }
        if (claims.scope && claims.scope !== 'livekit:token') {
          throw new LiveKitTokenError(403, 'Portée du jeton insuffisante.', {
            code: 'AUTH_SCOPE_INVALID',
          });
        }
        return { authenticated: true, subject: claims.sub, mode: 'hmac-bearer' };
      }
    }
  }

  // 2. Check configured static client tokens (hashed ID derived without storing secret).
  for (let i = 0; i < securityConfig.staticTokens.length; i++) {
    if (timingSafeEqualUtf8(token, securityConfig.staticTokens[i])) {
      const digest = crypto.createHash('sha256').update(token).digest('hex').slice(0, 12);
      return { authenticated: true, subject: `client-${digest}`, mode: 'static-bearer' };
    }
  }

  throw new LiveKitTokenError(401, 'Jeton d’authentification invalide.', { code: 'AUTH_INVALID' });
}

export function resolveClientIp(req) {
  const xff = String(req?.headers?.['x-forwarded-for'] || '').trim();
  if (xff) {
    const first = xff.split(',')[0].trim();
    if (first && first.length <= 64) return first;
  }
  const remote = String(req?.socket?.remoteAddress || '').trim();
  return remote || 'unknown';
}

/**
 * Checks whether an HTTP Origin header is allowed without using wildcard `*`.
 * Allows missing `Origin` (native Android/curl) so Bearer auth guards API access.
 */
export function isCorsOriginAllowed(origin, req, allowedOrigins = []) {
  if (!origin) return { allowed: true, matchedOrigin: null };
  let parsed;
  try {
    parsed = new URL(String(origin));
  } catch {
    return { allowed: false, matchedOrigin: null };
  }
  if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') {
    return { allowed: false, matchedOrigin: null };
  }
  const normalizedOrigin = parsed.origin.toLowerCase();
  if (Array.isArray(allowedOrigins) && allowedOrigins.length > 0) {
    return {
      allowed: allowedOrigins.includes(normalizedOrigin),
      matchedOrigin: allowedOrigins.includes(normalizedOrigin) ? parsed.origin : null,
    };
  }
  const originHost = parsed.host.toLowerCase();
  const forwardedHost = String(req?.headers?.['x-forwarded-host'] || '')
    .split(',')[0]
    .trim()
    .toLowerCase();
  const host = String(req?.headers?.host || '').trim().toLowerCase();
  if ((forwardedHost && originHost === forwardedHost) || (host && originHost === host)) {
    return { allowed: true, matchedOrigin: parsed.origin };
  }
  return { allowed: false, matchedOrigin: null };
}

/**
 * Sliding-window rate limiter enforcing per-user, per-IP, and distinct room
 * creation quotas. Uses an atomic single-instance in-memory store by default;
 * serverless/multi-instance deployments should inject a shared Redis/Firestore store.
 */
export class TokenRateLimiter {
  constructor({
    userMaxRequests = 12,
    ipMaxRequests = 20,
    maxRoomsPerWindow = 6,
    windowMs = 10 * 60 * 1000,
    now = () => Date.now(),
  } = {}) {
    this.userMaxRequests = userMaxRequests;
    this.ipMaxRequests = ipMaxRequests;
    this.maxRoomsPerWindow = maxRoomsPerWindow;
    this.windowMs = windowMs;
    this._now = now;
    this._buckets = new Map();
    this._rooms = new Map();
  }

  _pruneTimestamps(key, ts) {
    const cutoff = ts - this.windowMs;
    const arr = this._buckets.get(key) || [];
    const kept = arr.filter((t) => t > cutoff);
    if (kept.length === 0) {
      this._buckets.delete(key);
    } else {
      this._buckets.set(key, kept);
    }
    return kept;
  }

  _pruneRooms(key, ts) {
    const cutoff = ts - this.windowMs;
    const map = this._rooms.get(key) || new Map();
    for (const [room, createdAt] of map.entries()) {
      if (createdAt <= cutoff) map.delete(room);
    }
    if (map.size === 0) {
      this._rooms.delete(key);
    } else {
      this._rooms.set(key, map);
    }
    return map;
  }

  _retryAfter(timestamps, ts) {
    if (!timestamps.length) return Math.ceil(this.windowMs / 1000);
    const oldest = timestamps[0];
    return Math.max(1, Math.ceil((oldest + this.windowMs - ts) / 1000));
  }

  _evictIfNeeded() {
    if (this._buckets.size > 5000) {
      const oldestKey = this._buckets.keys().next().value;
      if (oldestKey) this._buckets.delete(oldestKey);
    }
    if (this._rooms.size > 5000) {
      const oldestKey = this._rooms.keys().next().value;
      if (oldestKey) this._rooms.delete(oldestKey);
    }
  }

  checkAndConsume({ ip, subject = null, roomName }) {
    const ts = this._now();
    const ipKey = `ip:${ip || 'unknown'}`;
    const ipTimestamps = this._pruneTimestamps(ipKey, ts);
    if (ipTimestamps.length >= this.ipMaxRequests) {
      throw new LiveKitTokenError(
        429,
        'Trop de requêtes de jetons depuis cette adresse IP. Réessayez plus tard.',
        {
          retryAfterSeconds: this._retryAfter(ipTimestamps, ts),
          code: 'RATE_LIMIT_IP',
        },
      );
    }

    const actorKey = subject ? `user:${subject}` : ipKey;
    if (subject) {
      const userTimestamps = this._pruneTimestamps(actorKey, ts);
      if (userTimestamps.length >= this.userMaxRequests) {
        throw new LiveKitTokenError(
          429,
          'Quota de requêtes de jetons atteint pour cet utilisateur.',
          {
            retryAfterSeconds: this._retryAfter(userTimestamps, ts),
            code: 'RATE_LIMIT_USER',
          },
        );
      }
    }

    const roomMap = this._pruneRooms(actorKey, ts);
    const cleanRoom = String(roomName || '').trim();
    if (cleanRoom && !roomMap.has(cleanRoom) && roomMap.size >= this.maxRoomsPerWindow) {
      const oldestRoomTs = Math.min(...roomMap.values());
      throw new LiveKitTokenError(
        429,
        'Limite de création de salles LiveKit atteinte sur la fenêtre en cours.',
        {
          retryAfterSeconds: Math.max(1, Math.ceil((oldestRoomTs + this.windowMs - ts) / 1000)),
          code: 'RATE_LIMIT_ROOMS',
        },
      );
    }

    ipTimestamps.push(ts);
    this._buckets.set(ipKey, ipTimestamps);
    if (subject) {
      const userTimestamps = this._buckets.get(actorKey) || [];
      userTimestamps.push(ts);
      this._buckets.set(actorKey, userTimestamps);
    }
    if (cleanRoom && !roomMap.has(cleanRoom)) {
      roomMap.set(cleanRoom, ts);
      this._rooms.set(actorKey, roomMap);
    }
    this._evictIfNeeded();
    return { allowed: true };
  }
}

export function validateLiveKitModel(model) {
  if (typeof model !== 'string') {
    throw new LiveKitTokenError(
      400,
      'Modèle LiveKit manquant : choisissez gemini-4-live ou gemini-3.8-live.',
      { code: 'MODEL_MISSING' },
    );
  }
  const trimmed = model.trim();
  if (!ALLOWED_LIVEKIT_MODELS.has(trimmed)) {
    throw new LiveKitTokenError(
      400,
      `Modèle LiveKit non autorisé ("${sanitizeLogText(trimmed.slice(0, 64))}"). Seuls gemini-4-live et gemini-3.8-live sont acceptés.`,
      { code: 'MODEL_DISALLOWED' },
    );
  }
  return trimmed;
}

export function sanitizeDispatchMetadata(rawMetadata) {
  let parsed;
  if (typeof rawMetadata === 'string') {
    if (!rawMetadata.trim()) {
      throw new LiveKitTokenError(400, 'Métadonnées agent LiveKit manquantes.', {
        code: 'METADATA_MISSING',
      });
    }
    try {
      parsed = JSON.parse(rawMetadata);
    } catch {
      throw new LiveKitTokenError(400, 'Métadonnées agent LiveKit JSON invalides.', {
        code: 'METADATA_INVALID',
      });
    }
  } else if (rawMetadata && typeof rawMetadata === 'object' && !Array.isArray(rawMetadata)) {
    parsed = rawMetadata;
  } else {
    throw new LiveKitTokenError(400, 'Métadonnées agent LiveKit manquantes.', {
      code: 'METADATA_MISSING',
    });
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

export function signLiveKitAccessJwt({
  apiKey,
  apiSecret,
  roomName,
  participantIdentity,
  participantName,
  agentName,
  agentMetadataJson,
  ttlSeconds = DEFAULT_TOKEN_TTL_SECONDS,
  nowSeconds = Math.floor(Date.now() / 1000),
}) {
  const safeTtl = clampTokenTtlSeconds(ttlSeconds, DEFAULT_TOKEN_TTL_SECONDS);
  const header = base64UrlEncode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payloadObj = {
    iss: apiKey,
    sub: participantIdentity,
    ...(participantName ? { name: participantName } : {}),
    iat: nowSeconds,
    nbf: nowSeconds,
    exp: nowSeconds + safeTtl,
    jti: crypto.randomUUID(),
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

export function parseAndValidateTokenRequest(body, { defaultTtlSeconds = DEFAULT_TOKEN_TTL_SECONDS } = {}) {
  const rawRoom = typeof body?.room_name === 'string'
    ? body.room_name.trim()
    : (typeof body?.roomName === 'string' ? body.roomName.trim() : '');
  const roomName = rawRoom || `live-assistant-${Date.now().toString(36)}-${crypto.randomBytes(3).toString('hex')}`;
  if (!SAFE_ROOM_ID_RE.test(roomName)) {
    throw new LiveKitTokenError(400, 'Nom de room LiveKit invalide.', { code: 'ROOM_INVALID' });
  }

  const rawIdentity = typeof body?.participant_identity === 'string'
    ? body.participant_identity.trim()
    : (typeof body?.participantIdentity === 'string' ? body.participantIdentity.trim() : '');
  const participantIdentity = rawIdentity || `client-${crypto.randomUUID().slice(0, 8)}`;
  if (!SAFE_ROOM_ID_RE.test(participantIdentity)) {
    throw new LiveKitTokenError(400, 'Identité participant LiveKit invalide.', {
      code: 'IDENTITY_INVALID',
    });
  }

  const rawName = typeof body?.participant_name === 'string'
    ? body.participant_name.trim()
    : (typeof body?.participantName === 'string' ? body.participantName.trim() : '');
  const participantName = (rawName || 'Utilisateur').slice(0, 80);

  const roomConfig = body?.room_config || body?.roomConfig || {};
  const agents = Array.isArray(roomConfig.agents) ? roomConfig.agents : [];
  const firstAgent = agents[0] || {};

  const rawAgentName =
    (typeof firstAgent.agent_name === 'string' && firstAgent.agent_name.trim()) ||
    (typeof firstAgent.agentName === 'string' && firstAgent.agentName.trim()) ||
    DEFAULT_LIVEKIT_AGENT_NAME;
  if (!SAFE_ROOM_ID_RE.test(rawAgentName)) {
    throw new LiveKitTokenError(400, 'Nom d’agent LiveKit invalide.', {
      code: 'AGENT_INVALID',
    });
  }

  const rawMetadata =
    firstAgent.metadata !== undefined ? firstAgent.metadata : body?.metadata;
  const sanitizedMetadata = sanitizeDispatchMetadata(rawMetadata);
  const ttlSeconds = clampTokenTtlSeconds(
    body?.ttl_seconds ?? body?.ttlSeconds,
    defaultTtlSeconds,
  );

  return {
    roomName,
    participantIdentity,
    participantName,
    agentName: rawAgentName,
    sanitizedMetadata,
    ttlSeconds,
  };
}

export function buildLiveKitTokenResponse(body, config, options = {}) {
  if (!config || !config.url || !config.apiKey || !config.apiSecret) {
    throw new LiveKitTokenError(
      503,
      'LIVEKIT_URL, LIVEKIT_API_KEY ou LIVEKIT_API_SECRET non configurés sur le serveur.',
      { code: 'LIVEKIT_NOT_CONFIGURED' },
    );
  }

  const parsed = parseAndValidateTokenRequest(body, {
    defaultTtlSeconds: options.ttlSeconds ?? DEFAULT_TOKEN_TTL_SECONDS,
  });
  // Never trust a caller-supplied identity when server authentication provides one.
  const effectiveIdentity = options.authenticatedSubject
    ? `${options.authenticatedSubject}`.slice(0, 64)
    : parsed.participantIdentity;

  const metadataJson = JSON.stringify(parsed.sanitizedMetadata);
  const token = signLiveKitAccessJwt({
    apiKey: config.apiKey,
    apiSecret: config.apiSecret,
    roomName: parsed.roomName,
    participantIdentity: effectiveIdentity,
    participantName: parsed.participantName,
    agentName: parsed.agentName,
    agentMetadataJson: metadataJson,
    ttlSeconds: parsed.ttlSeconds,
  });

  return {
    server_url: config.url,
    participant_token: token,
    room_name: parsed.roomName,
    participant_name: parsed.participantName,
    expires_in: parsed.ttlSeconds,
  };
}
