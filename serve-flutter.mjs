import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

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
    // Evict stale versions of the same file.
    const prefix = `${filePath}:`;
    for (const key of gzipCache.keys()) {
      if (key.startsWith(prefix)) {
        gzipCache.delete(key);
      }
    }
    const raw = fs.readFileSync(filePath);
    cached = zlib.gzipSync(raw, { level: 6 });
    // Only cache reasonable sizes to keep memory modest inside 4 GiB container.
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
    if (method !== 'GET' && method !== 'HEAD') {
      res.writeHead(405, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Method Not Allowed');
      return;
    }

    const urlObj = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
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

  // Prevent connection drops behind Cloud Run / nginx reverse proxy.
  server.keepAliveTimeout = 65000;
  server.headersTimeout = 66000;

  server.listen(port, host, () => {
    console.log(`Flutter Web preview server listening on http://${host}:${port} (root: ${root})`);
  });

  const shutdown = () => {
    server.close(() => process.exit(0));
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

startServer();
