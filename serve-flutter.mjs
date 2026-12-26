import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';
import { WebSocket, WebSocketServer } from 'ws';
import {
  buildLiveKitTokenResponse,
  getLiveKitEnvConfig,
  getTokenSecurityConfig,
  isCorsOriginAllowed,
  LiveKitTokenError,
  parseAndValidateTokenRequest,
  resolveClientIp,
  TokenRateLimiter,
  verifyBearerAuth,
} from './livekit_token_helper.mjs';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const GEMINI_API_BASE = 'https://generativelanguage.googleapis.com/v1beta';
const GEMINI_LIVE_WS_URL =
  'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';
const USER_AGENT_HEADER = 'aistudio-build';

const ALLOWED_WEBRTC_MODELS = new Set([
  'gemini-live-1',
  'gemini-live-duplex-1',
]);

const SAFE_ID_RE = /^[A-Za-z0-9._\-]+$/;
const MAX_JSON_BODY_BYTES = 64 * 1024;
const MAX_SYSTEM_INSTRUCTION_LENGTH = 16000;
const MIN_TOKEN_TTL_SECONDS = 60;
const MAX_TOKEN_TTL_SECONDS = 20 * 60 * 60;

const tokenSecurityConfig = getTokenSecurityConfig(process.env);
const livekitRateLimiter = new TokenRateLimiter({
  userMaxRequests: tokenSecurityConfig.rateLimit.userMaxRequests,
  ipMaxRequests: tokenSecurityConfig.rateLimit.ipMaxRequests,
  maxRoomsPerWindow: tokenSecurityConfig.rateLimit.maxRoomsPerWindow,
  windowMs: tokenSecurityConfig.rateLimit.windowMs,
});

function parseArgs(argv) {
  let port = Number(process.env.PORT || 3000);
  let host = process.env.HOST || '0.0.0.0';
  let root = path.join(__dirname, 'build', 'web');

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if ((arg === '--port' || arg === '-p') && argv[i + 1]) {
      port = Number(argv[++i]);
    } else if (arg.startsWith('--port=')) {
      port = Number(arg.slice('--port='.length));
    } else if ((arg === '--host' || arg === '-H') && argv[i + 1]) {
      host = argv[++i];
    } else if (arg.startsWith('--host=')) {
      host = arg.slice('--host='.length);
    } else if (arg === '--root' && argv[i + 1]) {
      root = path.resolve(argv[++i]);
    } else if (arg.startsWith('--root=')) {
      root = path.resolve(arg.slice('--root='.length));
    }
  }

  if (!Number.isFinite(port) || port <= 0) {
    port = 3000;
  }

  return { port, host, root };
}

function getServerApiKey() {
  const key = (process.env.GEMINI_API_KEY || '').trim();
  return key.length > 0 ? key : null;
}

function sanitizeErrorText(text) {
  if (typeof text !== 'string') return 'Erreur serveur Gemini.';
  return text
    .replace(/AIza[0-9A-Za-z\-_]{20,}/g, '[REDACTED]')
    .replace(/auth_tokens\/[A-Za-z0-9._\-]+/g, 'auth_tokens/[REDACTED]')
    .replace(/([?&](?:key|auth_token|access_token)=)[^&\s]+/gi, '$1[REDACTED]')
    .replace(/(x-goog-api-key|authorization)\s*[:=]\s*[^\s,;]+/gi, '$1: [REDACTED]')
    .slice(0, 400);
}

function isOriginAllowed(req) {
  return isCorsOriginAllowed(
    req.headers.origin,
    req,
    tokenSecurityConfig.allowedOrigins,
  ).allowed;
}

function sendJson(res, statusCode, payload, method = 'GET', extraHeaders = {}) {
  const body = Buffer.from(JSON.stringify(payload), 'utf8');
  const headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store, no-cache, must-revalidate',
    'Content-Length': body.length,
    'X-Content-Type-Options': 'nosniff',
    ...extraHeaders,
  };
  res.writeHead(statusCode, headers);
  if (method === 'HEAD') {
    res.end();
  } else {
    res.end(body);
  }
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let totalBytes = 0;
    let settled = false;
    req.on('data', (chunk) => {
      if (settled) return;
      totalBytes += chunk.length;
      if (totalBytes > MAX_JSON_BODY_BYTES) {
        settled = true;
        chunks.length = 0;
        req.pause();
        reject(new Error('PAYLOAD_TOO_LARGE'));
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (settled) return;
      settled = true;
      const raw = Buffer.concat(chunks).toString('utf8').trim();
      if (!raw) {
        resolve({});
        return;
      }
      try {
        const parsed = JSON.parse(raw);
        if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
          resolve(parsed);
        } else {
          reject(new Error('INVALID_JSON'));
        }
      } catch {
        reject(new Error('INVALID_JSON'));
      }
    });
    req.on('error', (err) => {
      if (settled) return;
      settled = true;
      reject(err);
    });
  });
}

function extractUpstreamErrorMessage(rawBody, fallback) {
  try {
    const parsed = JSON.parse(rawBody);
    const msg = parsed?.error?.message || parsed?.message;
    if (typeof msg === 'string' && msg.trim()) {
      return sanitizeErrorText(msg.trim());
    }
  } catch {
    // Fallback below.
  }
  return fallback;
}

function clampTokenTtlSeconds(raw) {
  const num = Number(raw);
  if (!Number.isFinite(num)) return 15 * 60;
  return Math.max(MIN_TOKEN_TTL_SECONDS, Math.min(MAX_TOKEN_TTL_SECONDS, Math.round(num)));
}

async function mintUpstreamToken(apiKey, interactionId, ttlSeconds) {
  const expiresAt = new Date(Date.now() + ttlSeconds * 1000).toISOString();
  const url = `${GEMINI_API_BASE}/interactions/${encodeURIComponent(interactionId)}/auth_tokens`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      'x-goog-api-key': apiKey,
      'User-Agent': USER_AGENT_HEADER,
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    },
    body: JSON.stringify({ expire_time: expiresAt }),
    signal: AbortSignal.timeout(15000),
  });
  const text = await resp.text();
  if (!resp.ok) {
    const err = new Error(
      extractUpstreamErrorMessage(text, `Échec d'émission du jeton (HTTP ${resp.status}).`),
    );
    err.statusCode = resp.status;
    throw err;
  }
  const decoded = JSON.parse(text);
  const authToken = String(decoded.auth_token || decoded.token || '').trim();
  if (!authToken) {
    const err = new Error('Jeton temporaire absent dans la réponse Gemini.');
    err.statusCode = 502;
    throw err;
  }
  return {
    auth_token: authToken,
    expire_time: String(decoded.expire_time || decoded.expires_at || expiresAt),
    name: typeof decoded.name === 'string' ? decoded.name : undefined,
  };
}

async function handleApiRequest(req, res, urlObj) {
  const method = req.method || 'GET';
  const pathname = urlObj.pathname;

  const corsCheck = isCorsOriginAllowed(
    req.headers.origin,
    req,
    tokenSecurityConfig.allowedOrigins,
  );
  if (!corsCheck.allowed) {
    sendJson(res, 403, { error: 'Origine non autorisée.' }, method);
    return;
  }
  const corsHeaders = corsCheck.matchedOrigin
    ? {
        'Access-Control-Allow-Origin': corsCheck.matchedOrigin,
        'Vary': 'Origin',
        'Access-Control-Allow-Headers': 'Content-Type, Authorization',
        'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
      }
    : {};

  if (method === 'OPTIONS') {
    res.writeHead(204, {
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      ...corsHeaders,
    });
    res.end();
    return;
  }

  // GET /api/live/status — never returns any key material.
  if (pathname === '/api/live/status' && (method === 'GET' || method === 'HEAD')) {
    sendJson(
      res,
      200,
      {
        configured: Boolean(getServerApiKey()),
        livekitConfigured: Boolean(getLiveKitEnvConfig()),
        mode: tokenSecurityConfig.isProduction ? 'production' : 'server',
        authRequired: tokenSecurityConfig.authRequired,
        authConfigured: tokenSecurityConfig.authConfigured,
        tokenTtlSeconds: tokenSecurityConfig.defaultTtlSeconds,
        rateLimitMode: tokenSecurityConfig.rateLimit.storeMode,
      },
      method,
      corsHeaders,
    );
    return;
  }

  // POST /api/livekit/token — mints scoped LiveKit participant JWT + strict model dispatch.
  if (pathname === '/api/livekit/token' && method === 'POST') {
    let authResult;
    try {
      authResult = verifyBearerAuth(req.headers.authorization, tokenSecurityConfig);
    } catch (err) {
      if (err instanceof LiveKitTokenError) {
        const extra = err.statusCode === 401
          ? { 'WWW-Authenticate': 'Bearer realm="live-assistant"', ...corsHeaders }
          : corsHeaders;
        sendJson(res, err.statusCode, { error: err.message, code: err.code }, method, extra);
        return;
      }
      sendJson(res, 500, { error: 'Erreur vérification authentification.' }, method, corsHeaders);
      return;
    }

    let body = {};
    try {
      body = await readJsonBody(req);
    } catch (err) {
      const code = err.message === 'PAYLOAD_TOO_LARGE' ? 413 : 400;
      const extra = code === 413 ? { Connection: 'close', ...corsHeaders } : corsHeaders;
      if (code === 413) {
        res.once('finish', () => req.destroy());
      }
      sendJson(res, code, { error: 'Corps de requête invalide.' }, method, extra);
      return;
    }

    try {
      const parsedRequest = parseAndValidateTokenRequest(body, {
        defaultTtlSeconds: tokenSecurityConfig.defaultTtlSeconds,
      });
      livekitRateLimiter.checkAndConsume({
        ip: resolveClientIp(req),
        subject: authResult.subject,
        roomName: parsedRequest.roomName,
      });
      const payload = buildLiveKitTokenResponse(body, getLiveKitEnvConfig(), {
        ttlSeconds: tokenSecurityConfig.defaultTtlSeconds,
        authenticatedSubject: authResult.subject,
      });
      sendJson(res, 200, payload, method, corsHeaders);
    } catch (err) {
      if (err instanceof LiveKitTokenError) {
        const extra = err.retryAfterSeconds
          ? { 'Retry-After': String(err.retryAfterSeconds), ...corsHeaders }
          : corsHeaders;
        sendJson(
          res,
          err.statusCode,
          { error: err.message, ...(err.code ? { code: err.code } : {}) },
          method,
          extra,
        );
      } else {
        sendJson(res, 500, { error: 'Erreur génération jeton LiveKit.' }, method, corsHeaders);
      }
    }
    return;
  }

  // POST /api/live/validate — verifies API key server-side via v1beta/models.
  if (pathname === '/api/live/validate' && method === 'POST') {
    let body = {};
    try {
      body = await readJsonBody(req);
    } catch (err) {
      const code = err.message === 'PAYLOAD_TOO_LARGE' ? 413 : 400;
      sendJson(res, code, { ok: false, error: 'Requête invalide.' }, method);
      return;
    }

    const serverKey = getServerApiKey();
    const candidateKey =
      typeof body.apiKey === 'string' && body.apiKey.trim().length > 0
        ? body.apiKey.trim()
        : serverKey;

    if (!candidateKey) {
      sendJson(res, 400, { ok: false, error: 'Aucune clé API configurée.' }, method);
      return;
    }

    try {
      const resp = await fetch(`${GEMINI_API_BASE}/models`, {
        method: 'GET',
        headers: {
          'x-goog-api-key': candidateKey,
          'User-Agent': USER_AGENT_HEADER,
          'Accept': 'application/json',
        },
        signal: AbortSignal.timeout(15000),
      });
      sendJson(res, 200, { ok: resp.status === 200 }, method);
    } catch {
      sendJson(res, 200, { ok: false }, method);
    }
    return;
  }

  // POST /api/live/session — creates v1beta interaction + ephemeral token for WebRTC.
  if (pathname === '/api/live/session' && method === 'POST') {
    const apiKey = getServerApiKey();
    if (!apiKey) {
      sendJson(res, 503, { error: 'GEMINI_API_KEY non configurée sur le serveur.' }, method);
      return;
    }

    let body;
    try {
      body = await readJsonBody(req);
    } catch (err) {
      const code = err.message === 'PAYLOAD_TOO_LARGE' ? 413 : 400;
      sendJson(res, code, { error: 'Corps de requête invalide.' }, method);
      return;
    }

    const model = typeof body.model === 'string' ? body.model.trim() : '';
    if (!ALLOWED_WEBRTC_MODELS.has(model)) {
      sendJson(
        res,
        400,
        { error: 'Modèle non pris en charge pour WebRTC (gemini-live-1 ou gemini-live-duplex-1).' },
        method,
      );
      return;
    }

    const systemInstruction =
      typeof body.system_instruction === 'string' ? body.system_instruction.trim() : '';
    if (systemInstruction.length > MAX_SYSTEM_INSTRUCTION_LENGTH) {
      sendJson(res, 400, { error: 'Instruction système trop longue.' }, method);
      return;
    }

    const voice = typeof body.voice === 'string' ? body.voice.trim() : '';
    const language = typeof body.language_code === 'string' ? body.language_code.trim() : '';
    const ttlSeconds = clampTokenTtlSeconds(body.token_ttl_seconds);

    const upstreamBody = {
      model,
      store: false,
      ...(systemInstruction ? { system_instruction: systemInstruction } : {}),
      ...(voice || language
        ? {
            generation_config: {
              speech_config: [
                {
                  ...(language ? { language } : {}),
                  ...(voice ? { voice } : {}),
                },
              ],
            },
          }
        : {}),
    };

    try {
      const resp = await fetch(`${GEMINI_API_BASE}/interactions`, {
        method: 'POST',
        headers: {
          'x-goog-api-key': apiKey,
          'User-Agent': USER_AGENT_HEADER,
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: JSON.stringify(upstreamBody),
        signal: AbortSignal.timeout(15000),
      });
      const text = await resp.text();
      if (!resp.ok) {
        sendJson(
          res,
          resp.status,
          { error: extractUpstreamErrorMessage(text, `Échec création session (HTTP ${resp.status}).`) },
          method,
        );
        return;
      }

      const decoded = JSON.parse(text);
      const rawName = typeof decoded.name === 'string' ? decoded.name.trim() : '';
      const interactionId =
        (typeof decoded.id === 'string' && decoded.id.trim()) ||
        (rawName.includes('/') ? rawName.split('/').pop().trim() : rawName);

      if (!interactionId || !SAFE_ID_RE.test(interactionId)) {
        sendJson(res, 502, { error: 'Identifiant de session invalide.' }, method);
        return;
      }

      const tokenPayload = await mintUpstreamToken(apiKey, interactionId, ttlSeconds);
      sendJson(
        res,
        200,
        {
          interaction_id: interactionId,
          model: typeof decoded.model === 'string' ? decoded.model.trim() : model,
          auth_token: tokenPayload.auth_token,
          expire_time: tokenPayload.expire_time,
          ...(tokenPayload.name ? { name: tokenPayload.name } : {}),
        },
        method,
      );
    } catch (err) {
      const statusCode = Number.isInteger(err.statusCode) ? err.statusCode : 502;
      sendJson(res, statusCode, { error: sanitizeErrorText(err.message) }, method);
    }
    return;
  }

  // POST /api/live/token — refreshes an ephemeral token for an existing interaction.
  if (pathname === '/api/live/token' && method === 'POST') {
    const apiKey = getServerApiKey();
    if (!apiKey) {
      sendJson(res, 503, { error: 'GEMINI_API_KEY non configurée sur le serveur.' }, method);
      return;
    }
    let body;
    try {
      body = await readJsonBody(req);
    } catch (err) {
      const code = err.message === 'PAYLOAD_TOO_LARGE' ? 413 : 400;
      sendJson(res, code, { error: 'Corps de requête invalide.' }, method);
      return;
    }
    const interactionId =
      typeof body.interaction_id === 'string' ? body.interaction_id.trim() : '';
    if (!interactionId || !SAFE_ID_RE.test(interactionId)) {
      sendJson(res, 400, { error: 'Identifiant d’interaction invalide.' }, method);
      return;
    }
    const ttlSeconds = clampTokenTtlSeconds(body.token_ttl_seconds);
    try {
      const tokenPayload = await mintUpstreamToken(apiKey, interactionId, ttlSeconds);
      sendJson(res, 200, tokenPayload, method);
    } catch (err) {
      const statusCode = Number.isInteger(err.statusCode) ? err.statusCode : 502;
      sendJson(res, statusCode, { error: sanitizeErrorText(err.message) }, method);
    }
    return;
  }

  // DELETE /api/live/token — best-effort revocation of an ephemeral token.
  if (pathname === '/api/live/token' && method === 'DELETE') {
    const apiKey = getServerApiKey();
    if (!apiKey) {
      sendJson(res, 503, { error: 'GEMINI_API_KEY non configurée sur le serveur.' }, method);
      return;
    }
    let body;
    try {
      body = await readJsonBody(req);
    } catch {
      sendJson(res, 400, { error: 'Corps de requête invalide.' }, method);
      return;
    }
    const interactionId =
      typeof body.interaction_id === 'string' ? body.interaction_id.trim() : '';
    const tokenSegment =
      typeof body.token_segment === 'string' ? body.token_segment.trim() : '';
    if (
      !interactionId ||
      !SAFE_ID_RE.test(interactionId) ||
      !tokenSegment ||
      !SAFE_ID_RE.test(tokenSegment)
    ) {
      sendJson(res, 400, { error: 'Paramètres de révocation invalides.' }, method);
      return;
    }
    try {
      const url = `${GEMINI_API_BASE}/interactions/${encodeURIComponent(interactionId)}/auth_tokens/${encodeURIComponent(tokenSegment)}`;
      const resp = await fetch(url, {
        method: 'DELETE',
        headers: {
          'x-goog-api-key': apiKey,
          'User-Agent': USER_AGENT_HEADER,
        },
        signal: AbortSignal.timeout(10000),
      });
      res.writeHead(resp.ok ? 204 : resp.status, {
        'Cache-Control': 'no-store',
        'X-Content-Type-Options': 'nosniff',
      });
      res.end();
    } catch {
      sendJson(res, 502, { error: 'Échec de révocation.' }, method);
    }
    return;
  }

  sendJson(res, 404, { error: 'Route API introuvable.' }, method);
}

function safeCloseCode(code) {
  if (
    typeof code === 'number' &&
    ((code >= 1000 && code <= 1014 && code !== 1004 && code !== 1005 && code !== 1006) ||
      (code >= 3000 && code <= 4999))
  ) {
    return code;
  }
  return 1000;
}

function truncateUtf8Bytes(text, maxBytes) {
  const buf = Buffer.from(text, 'utf8');
  if (buf.length <= maxBytes) return text;
  let end = maxBytes;
  // Walk back past any UTF-8 continuation bytes (10xxxxxx).
  while (end > 0 && (buf[end] & 0xc0) === 0x80) {
    end--;
  }
  return buf.subarray(0, end).toString('utf8');
}

function attachLiveWsProxy(server) {
  const wss = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 * 1024 });

  server.on('upgrade', (req, socket, head) => {
    let urlObj;
    try {
      urlObj = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    } catch {
      socket.destroy();
      return;
    }

    if (urlObj.pathname !== '/api/live/ws') {
      socket.destroy();
      return;
    }

    if (!isOriginAllowed(req)) {
      socket.write('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }

    wss.handleUpgrade(req, socket, head, (clientWs) => {
      wss.emit('connection', clientWs, req);
    });
  });

  wss.on('connection', (clientWs) => {
    const apiKey = getServerApiKey();
    if (!apiKey) {
      clientWs.close(1011, 'GEMINI_API_KEY not configured on server');
      return;
    }

    let closed = false;
    const pendingClientFrames = [];
    let pendingBytes = 0;
    const MAX_PENDING_BYTES = 2 * 1024 * 1024;

    const upstreamWs = new WebSocket(GEMINI_LIVE_WS_URL, {
      headers: {
        'x-goog-api-key': apiKey,
        'User-Agent': USER_AGENT_HEADER,
      },
      perMessageDeflate: false,
    });

    const safePing = (ws) => {
      if (ws.readyState !== WebSocket.OPEN) return;
      try {
        ws.ping();
      } catch {
        // Socket closing mid-tick.
      }
    };

    const safeSend = (ws, data, isBinary) => {
      if (ws.readyState !== WebSocket.OPEN) return;
      try {
        ws.send(data, { binary: isBinary });
      } catch {
        // Socket closing mid-send.
      }
    };

    const normalizeClientLivePayload = (data, isBinary) => {
      if (isBinary) return data;
      const raw = Buffer.isBuffer(data) ? data.toString('utf8') : String(data);
      if (
        !raw.includes('audio_stream_end') &&
        !raw.includes('media_chunks') &&
        !raw.includes('activity_start') &&
        !raw.includes('activity_end')
      ) {
        return data;
      }
      try {
        const parsed = JSON.parse(raw);
        const rt = parsed?.realtimeInput;
        if (!rt || typeof rt !== 'object') return data;
        let mutated = false;
        const pairs = [
          ['audioStreamEnd', 'audio_stream_end'],
          ['mediaChunks', 'media_chunks'],
          ['activityStart', 'activity_start'],
          ['activityEnd', 'activity_end'],
        ];
        for (const [camel, snake] of pairs) {
          if (Object.hasOwn(rt, camel) && Object.hasOwn(rt, snake)) {
            delete rt[snake];
            mutated = true;
          }
        }
        return mutated ? JSON.stringify(parsed) : data;
      } catch {
        return data;
      }
    };

    const keepAliveTimer = setInterval(() => {
      safePing(clientWs);
      safePing(upstreamWs);
    }, 20000);

    const cleanup = () => {
      if (closed) return;
      closed = true;
      clearInterval(keepAliveTimer);
      pendingClientFrames.length = 0;
    };

    upstreamWs.on('open', () => {
      if (closed) {
        upstreamWs.close(1000);
        return;
      }
      while (pendingClientFrames.length > 0 && upstreamWs.readyState === WebSocket.OPEN) {
        const frame = pendingClientFrames.shift();
        safeSend(upstreamWs, frame.data, frame.isBinary);
      }
      pendingBytes = 0;
    });

    upstreamWs.on('message', (data, isBinary) => {
      safeSend(clientWs, data, isBinary);
    });

    upstreamWs.on('unexpected-response', (_req, res) => {
      cleanup();
      const status = res?.statusCode || 502;
      const closeCode = status === 401 || status === 403 || status === 404 ? 1008 : 1011;
      try {
        res?.resume();
      } catch {
        // Ignore stream drain failures.
      }
      if (clientWs.readyState === WebSocket.OPEN || clientWs.readyState === WebSocket.CONNECTING) {
        clientWs.close(closeCode, `Upstream HTTP ${status}`);
      }
    });

    upstreamWs.on('close', (code, reason) => {
      cleanup();
      if (clientWs.readyState === WebSocket.OPEN || clientWs.readyState === WebSocket.CONNECTING) {
        const textReason = truncateUtf8Bytes(
          sanitizeErrorText(reason ? reason.toString('utf8') : ''),
          120,
        );
        clientWs.close(safeCloseCode(code), textReason);
      }
    });

    upstreamWs.on('error', () => {
      cleanup();
      if (clientWs.readyState === WebSocket.OPEN || clientWs.readyState === WebSocket.CONNECTING) {
        clientWs.close(1011, 'Upstream Live API error');
      }
    });

    clientWs.on('message', (data, isBinary) => {
      const normalized = normalizeClientLivePayload(data, isBinary);
      if (upstreamWs.readyState === WebSocket.OPEN) {
        safeSend(upstreamWs, normalized, isBinary);
      } else if (upstreamWs.readyState === WebSocket.CONNECTING) {
        const size = Buffer.isBuffer(normalized)
          ? normalized.length
          : Buffer.byteLength(normalized);
        if (pendingBytes + size <= MAX_PENDING_BYTES) {
          pendingClientFrames.push({ data: normalized, isBinary });
          pendingBytes += size;
        }
      }
    });

    clientWs.on('close', (code) => {
      cleanup();
      if (upstreamWs.readyState === WebSocket.OPEN || upstreamWs.readyState === WebSocket.CONNECTING) {
        upstreamWs.close(safeCloseCode(code));
      }
    });

    clientWs.on('error', () => {
      cleanup();
      if (upstreamWs.readyState === WebSocket.OPEN || upstreamWs.readyState === WebSocket.CONNECTING) {
        upstreamWs.terminate();
      }
    });
  });

  return wss;
}

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.map': 'application/json; charset=utf-8',
  '.webmanifest': 'application/manifest+json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.xml': 'application/xml; charset=utf-8',
  '.bin': 'application/octet-stream',
  '.frag': 'application/octet-stream',
};

const COMPRESSIBLE_EXTS = new Set([
  '.html',
  '.js',
  '.mjs',
  '.css',
  '.json',
  '.map',
  '.webmanifest',
  '.wasm',
  '.svg',
  '.txt',
  '.xml',
  '.ttf',
  '.otf',
]);

const NO_CACHE_FILES = new Set([
  'index.html',
  'flutter_bootstrap.js',
  'flutter_service_worker.js',
  'flutter.js',
  'main.dart.js',
  'manifest.json',
  'precache_manifest.json',
  'version.json',
]);

// Cache compressed payloads keyed by absolute file path + mtimeMs + size.
const gzipCache = new Map();

function getCacheControl(relPath) {
  const baseName = path.posix.basename(relPath);
  if (NO_CACHE_FILES.has(baseName)) {
    return 'no-store, no-cache, must-revalidate';
  }
  if (relPath.startsWith('canvaskit/')) {
    // Non-content-hashed local CanvasKit/Skwasm assets must not be immutable.
    return 'public, max-age=3600';
  }
  // Content-hashed Flutter entrypoints/assets (e.g. main.dart.<hash>.js).
  if (/\.[0-9a-f]{8,}\./i.test(baseName)) {
    return 'public, max-age=31536000, immutable';
  }
  return 'no-cache, must-revalidate';
}

function getFilePayload(filePath, stat, useGzip) {
  const ext = path.extname(filePath).toLowerCase();
  const canGzip = useGzip && COMPRESSIBLE_EXTS.has(ext) && stat.size >= 512;

  if (!canGzip) {
    return {
      body: fs.readFileSync(filePath),
      gzipped: false,
    };
  }

  const cacheKey = `${filePath}:${stat.mtimeMs}:${stat.size}`;
  let cached = gzipCache.get(cacheKey);
  if (!cached) {
    const prefix = `${filePath}:`;
    for (const key of gzipCache.keys()) {
      if (key.startsWith(prefix)) {
        gzipCache.delete(key);
      }
    }
    const raw = fs.readFileSync(filePath);
    cached = zlib.gzipSync(raw, { level: 6 });
    if (gzipCache.size > 128) {
      const oldestKey = gzipCache.keys().next().value;
      if (oldestKey) gzipCache.delete(oldestKey);
    }
    gzipCache.set(cacheKey, cached);
  }

  return {
    body: cached,
    gzipped: true,
  };
}

function safeResolve(root, reqPathname) {
  let decoded;
  try {
    decoded = decodeURIComponent(reqPathname);
  } catch {
    return null;
  }
  if (decoded.includes('\0')) return null;

  const normalized = path.posix.normalize(decoded);
  const rel = normalized.replace(/^\/+/, '');
  const candidate = path.resolve(root, rel);
  const rootWithSep = root.endsWith(path.sep) ? root : root + path.sep;

  if (candidate !== root && !candidate.startsWith(rootWithSep)) {
    return null;
  }

  return { candidate, rel };
}

function startServer() {
  const { port, host, root } = parseArgs(process.argv.slice(2));

  const server = http.createServer((req, res) => {
    const method = req.method || 'GET';
    const urlObj = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);

    if (urlObj.pathname === '/healthz' && (method === 'GET' || method === 'HEAD')) {
      sendJson(res, 200, { ok: true }, method);
      return;
    }

    if (urlObj.pathname.startsWith('/api/live/') || urlObj.pathname === '/api/livekit/token') {
      handleApiRequest(req, res, urlObj).catch(() => {
        if (!res.headersSent) {
          sendJson(res, 500, { error: 'Erreur interne du serveur.' }, method);
        }
      });
      return;
    }

    if (method !== 'GET' && method !== 'HEAD') {
      res.writeHead(405, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Method Not Allowed');
      return;
    }

    const resolved = safeResolve(root, urlObj.pathname);
    if (!resolved) {
      res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Bad Request');
      return;
    }

    let filePath = resolved.candidate;
    let relPath = resolved.rel.split(path.sep).join('/');
    let stat = null;

    if (relPath === '') {
      filePath = path.join(root, 'index.html');
      relPath = 'index.html';
    }

    try {
      const s = fs.statSync(filePath);
      if (s.isFile()) {
        stat = s;
      } else if (s.isDirectory()) {
        const idx = path.join(filePath, 'index.html');
        if (fs.existsSync(idx)) {
          filePath = idx;
          relPath = path.posix.join(relPath, 'index.html');
          stat = fs.statSync(filePath);
        }
      }
    } catch {
      stat = null;
    }

    // SPA fallback for client routes without a file extension.
    if (!stat) {
      const hasExtension = path.posix.extname(relPath) !== '';
      if (!hasExtension) {
        const indexHtml = path.join(root, 'index.html');
        try {
          const s = fs.statSync(indexHtml);
          if (s.isFile()) {
            filePath = indexHtml;
            relPath = 'index.html';
            stat = s;
          }
        } catch {
          stat = null;
        }
      }
    }

    if (!stat) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end(method === 'HEAD' ? undefined : 'Not Found');
      return;
    }

    const ext = path.extname(filePath).toLowerCase();
    const contentType = MIME_TYPES[ext] || 'application/octet-stream';
    const acceptEncoding = String(req.headers['accept-encoding'] || '');
    const acceptsGzip = /\bgzip\b/i.test(acceptEncoding);

    try {
      const { body, gzipped } = getFilePayload(filePath, stat, acceptsGzip);
      const headers = {
        'Content-Type': contentType,
        'Cache-Control': getCacheControl(relPath),
        'Content-Length': body.length,
        'Vary': 'Accept-Encoding',
        'X-Content-Type-Options': 'nosniff',
        'Permissions-Policy': 'microphone=*, autoplay=*',
      };
      if (gzipped) {
        headers['Content-Encoding'] = 'gzip';
      }

      res.writeHead(200, headers);
      if (method === 'HEAD') {
        res.end();
      } else {
        res.end(body);
      }
    } catch (err) {
      console.error('[serve-flutter] Error serving file:', filePath, err);
      res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end(method === 'HEAD' ? undefined : 'Internal Server Error');
    }
  });

  const wss = attachLiveWsProxy(server);

  // Prevent connection drops behind Cloud Run / nginx reverse proxy.
  server.keepAliveTimeout = 65000;
  server.headersTimeout = 66000;

  server.listen(port, host, () => {
    const mode = getServerApiKey() ? 'configured' : 'unset';
    console.log(
      `Flutter Web preview server listening on http://${host}:${port} (root: ${root}, geminiKey: ${mode})`,
    );
  });

  const shutdown = () => {
    wss.close();
    server.close(() => process.exit(0));
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

startServer();
