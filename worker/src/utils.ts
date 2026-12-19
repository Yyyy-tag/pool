import type { Env } from './types';

export const CORS_HEADERS: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, PUT, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
};

export function jsonResponse(
  data: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

export function errorResponse(
  status: number,
  code: string,
  message: string,
): Response {
  return jsonResponse({ ok: false, error: { code, message } }, status);
}

/** Returns current date in Asia/Shanghai (UTC+8) formatted as YYYY-MM-DD. */
export function beijingDay(now: Date = new Date()): string {
  const shifted = new Date(now.getTime() + 8 * 60 * 60 * 1000);
  return shifted.toISOString().slice(0, 10);
}

/** Returns YYYY-MM-DD in Asia/Shanghai offset by [deltaDays] (e.g. -6 for 7-day window). */
export function beijingDayOffset(deltaDays: number, now: Date = new Date()): string {
  const shifted = new Date(now.getTime() + (8 * 60 + deltaDays * 1440) * 60 * 1000);
  return shifted.toISOString().slice(0, 10);
}

export function clampString(value: unknown, maxLen: number): string {
  if (typeof value !== 'string') return '';
  const trimmed = value.trim();
  return trimmed.length > maxLen ? trimmed.slice(0, maxLen) : trimmed;
}

export function parseIntSafe(value: unknown, fallback = 0, min = 0, max = 9999999): number {
  const n = typeof value === 'number' ? Math.trunc(value) : Number.parseInt(String(value ?? ''), 10);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(Math.max(n, min), max);
}

export function isValidInstallId(id: string): boolean {
  return /^[a-zA-Z0-9_-]{12,64}$/.test(id);
}

export function isValidVersion(v: string): boolean {
  return /^v?\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$/.test(v);
}

export function normalizePlatform(raw: unknown): 'android' | 'ios' | 'other' {
  const s = clampString(raw, 16).toLowerCase();
  if (s === 'android') return 'android';
  if (s === 'ios' || s === 'iphone' || s === 'ipad' || s === 'apple') return 'ios';
  return 'other';
}

export function normalizeGradeYear(raw: unknown): string {
  const s = clampString(raw, 24);
  if (!s) return '';
  const m = s.match(/(20\d{2})/);
  if (!m) return '';
  const y = Number.parseInt(m[1], 10);
  if (!Number.isFinite(y) || y < 2015 || y > 2040) return '';
  return `${y}级`;
}

export function inferGradeYearFromClass(className: string): string {
  if (!className) return '';
  const m4 = className.match(/(20[1-3]\d)/);
  if (m4) {
    const y4 = Number.parseInt(m4[1], 10);
    if (y4 >= 2015 && y4 <= 2040) return `${y4}级`;
  }
  // Leading 2-digit year e.g. "24级土木1班", "24软件工程1班", "23水工2班"
  const mLead = className.match(/^\s*([1-3]\d)(?:级|[\u4e00-\u9fa5])/);
  if (mLead) {
    const yLead = 2000 + Number.parseInt(mLead[1], 10);
    if (yLead >= 2015 && yLead <= 2040) return `${yLead}级`;
  }
  // 2-digit year + 2-digit class no e.g. "水工2402班", "土木2301"
  const m2 = className.match(/(?:^|[^\d])([1-3]\d)\d{2}(?:[^\d]|$)/);
  if (m2) {
    const y2 = 2000 + Number.parseInt(m2[1], 10);
    if (y2 >= 2015 && y2 <= 2040) return `${y2}级`;
  }
  // 2-digit year + separator + class no e.g. "计算机24-1班", "软工24(1)", "土木24_2"
  const mSep = className.match(/(?:^|[^\d])([1-3]\d)[-_.(（]\d{1,2}[)）]?班?/);
  if (mSep) {
    const ySep = 2000 + Number.parseInt(mSep[1], 10);
    if (ySep >= 2015 && ySep <= 2040) return `${ySep}级`;
  }
  // 2-digit year + 1-digit class no after Chinese name e.g. "水工241班", "软件232"
  const m3 = className.match(/[\u4e00-\u9fa5]([2-3]\d)[1-9]班?$/);
  if (m3) {
    const y3 = 2000 + Number.parseInt(m3[1], 10);
    if (y3 >= 2020 && y3 <= 2040) return `${y3}级`;
  }
  return '';
}

export function sanitizeCohortLabel(raw: unknown, maxLen: number): string {
  const s = clampString(raw, maxLen)
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/\s{2,}/g, ' ')
    .trim();
  if (!s) return '';
  // Strictly block accidental student IDs or long numeric identifiers
  if (/\b20[1-3]\d{7,9}\b/.test(s) || /^\d{7,}$/.test(s)) {
    return '';
  }
  return s;
}

export function normalizeFeedbackCategory(raw: unknown): 'bug' | 'feature' | 'adapt' | 'other' {
  const s = clampString(raw, 16).toLowerCase();
  if (s === 'bug' || s === 'feature' || s === 'adapt' || s === 'other') return s;
  return 'other';
}

/**
 * Redacts accidental student IDs, cookies, tokens, and authorization headers
 * before persisting user-submitted diagnostics to D1 or forwarding to GitHub Issues.
 */
export function sanitizeDiagnostics(raw: string): string {
  if (!raw) return '';
  return raw
    .replace(/JSESSIONID=[^;\s\r\n]+/gi, 'JSESSIONID=[REDACTED]')
    .replace(/(route|token|cookie|authorization|password|mm)\s*[:=]\s*[^\s;,&\r\n]+/gi, '$1=[REDACTED]')
    .replace(/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/g, '[JWT_REDACTED]')
    .replace(/\b20[1-3]\d{7,9}\b/g, '[STUDENT_ID_REDACTED]')
    .slice(0, 8000);
}

/** Salted SHA-256 hash so raw client IP addresses are never stored in D1. */
export async function hashClientIp(request: Request, salt: string): Promise<string> {
  const ip =
    request.headers.get('CF-Connecting-IP') ||
    request.headers.get('X-Forwarded-For')?.split(',')[0]?.trim() ||
    'unknown';
  const payload = new TextEncoder().encode(`${salt}::${ip}`);
  const digest = await crypto.subtle.digest('SHA-256', payload);
  return Array.from(new Uint8Array(digest))
    .slice(0, 16)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

/** Constant-time string comparison to protect admin bearer tokens. */
export function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  const len = Math.max(ab.length, bb.length);
  let diff = ab.length ^ bb.length;
  for (let i = 0; i < len; i++) {
    diff |= (ab[i] ?? 0) ^ (bb[i] ?? 0);
  }
  return diff === 0;
}

export function isAuthorizedAdmin(request: Request, env: Env): boolean {
  const expected = (env.ADMIN_TOKEN ?? '').trim();
  if (!expected) return false;
  const header = request.headers.get('Authorization') ?? '';
  if (!header.startsWith('Bearer ')) return false;
  const provided = header.slice('Bearer '.length).trim();
  if (!provided) return false;
  return timingSafeEqual(provided, expected);
}

export function randomHex(byteLen: number): string {
  const buf = new Uint8Array(byteLen);
  crypto.getRandomValues(buf);
  return Array.from(buf)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

/** Derives a PBKDF2-SHA256 hash (100,000 iterations) for storing custom admin passwords safely. */
export async function hashAdminPassword(password: string, salt: string): Promise<string> {
  const enc = new TextEncoder();
  const baseKey = await crypto.subtle.importKey(
    'raw',
    enc.encode(password),
    'PBKDF2',
    false,
    ['deriveBits'],
  );
  const bits = await crypto.subtle.deriveBits(
    {
      name: 'PBKDF2',
      salt: enc.encode(`shuichi-admin::${salt}`),
      iterations: 100000,
      hash: 'SHA-256',
    },
    baseKey,
    256,
  );
  return Array.from(new Uint8Array(bits))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

async function signSessionPayload(payload: string, secret: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    enc.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, enc.encode(payload));
  return Array.from(new Uint8Array(sig))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export async function issueAdminSessionToken(
  env: Env,
  sessionSecret: string,
  ttlSeconds = 30 * 86400,
): Promise<string> {
  const exp = Math.floor(Date.now() / 1000) + ttlSeconds;
  const payload = `v1.${exp}`;
  const signingKey = `${(env.ADMIN_TOKEN ?? '').trim()}::${sessionSecret}`;
  const sig = await signSessionPayload(payload, signingKey);
  return `${payload}.${sig}`;
}

export async function verifyAdminSessionToken(
  token: string,
  env: Env,
  sessionSecret: string,
): Promise<boolean> {
  const parts = token.split('.');
  if (parts.length !== 3 || parts[0] !== 'v1') return false;
  const exp = Number.parseInt(parts[1], 10);
  if (!Number.isFinite(exp) || exp <= Math.floor(Date.now() / 1000)) return false;
  const signingKey = `${(env.ADMIN_TOKEN ?? '').trim()}::${sessionSecret}`;
  const expectedSig = await signSessionPayload(`v1.${exp}`, signingKey);
  return timingSafeEqual(parts[2], expectedSig);
}

export interface AdminAuthRow {
  password_salt: string;
  password_hash: string;
  session_secret: string;
  updated_at: string;
}

export async function loadAdminAuth(db: D1Database): Promise<AdminAuthRow | null> {
  try {
    return await db
      .prepare('SELECT password_salt, password_hash, session_secret, updated_at FROM admin_auth WHERE id = 1')
      .first<AdminAuthRow>();
  } catch {
    return null;
  }
}

/**
 * Authorizes admin requests via either:
 * 1) Master Cloudflare Secret `ADMIN_TOKEN` (always works as recovery / API key), OR
 * 2) Signed 30-day session token obtained from `POST /api/v1/admin/login`.
 */
export async function isAuthorizedAdminAsync(request: Request, env: Env): Promise<boolean> {
  if (isAuthorizedAdmin(request, env)) return true;
  const header = request.headers.get('Authorization') ?? '';
  if (!header.startsWith('Bearer ')) return false;
  const provided = header.slice('Bearer '.length).trim();
  if (!provided.startsWith('v1.')) return false;
  const authRow = await loadAdminAuth(env.DB);
  const sessionSecret = authRow?.session_secret || 'default-session';
  return verifyAdminSessionToken(provided, env, sessionSecret);
}

/**
 * Atomic single-statement sliding-window rate limiter backed by D1 SQLite.
 * Returns true if the request is allowed, false if rate-limited.
 */
export async function checkRateLimit(
  db: D1Database,
  bucketKey: string,
  maxHits: number,
  windowSeconds: number,
): Promise<boolean> {
  const nowSec = Math.floor(Date.now() / 1000);
  const row = await db
    .prepare(
      `INSERT INTO rate_limits (bucket_key, hits, window_start)
       VALUES (?1, 1, ?2)
       ON CONFLICT(bucket_key) DO UPDATE SET
         hits = CASE WHEN (?2 - rate_limits.window_start) >= ?3 THEN 1 ELSE rate_limits.hits + 1 END,
         window_start = CASE WHEN (?2 - rate_limits.window_start) >= ?3 THEN ?2 ELSE rate_limits.window_start END
       RETURNING hits`,
    )
    .bind(bucketKey, nowSec, windowSeconds)
    .first<{ hits: number }>();

  return (row?.hits ?? 1) <= maxHits;
}

export async function readJsonBody<T>(request: Request, maxBytes = 24 * 1024): Promise<T | null> {
  const lenHeader = request.headers.get('Content-Length');
  if (lenHeader && Number.parseInt(lenHeader, 10) > maxBytes) {
    return null;
  }
  const text = await request.text();
  if (!text || text.length > maxBytes) return null;
  try {
    const parsed = JSON.parse(text);
    return parsed && typeof parsed === 'object' ? (parsed as T) : null;
  } catch {
    return null;
  }
}

export function buildMirrorUrl(downloadUrl: string, mirrorPrefix: string): string {
  const prefix = mirrorPrefix.trim();
  if (!prefix || !downloadUrl.startsWith('https://github.com/')) return '';
  return prefix.endsWith('/') ? `${prefix}${downloadUrl}` : `${prefix}/${downloadUrl}`;
}

/** Compares two semantic version strings (e.g. `2.1.25` vs `v2.1.24`). */
export function compareSemver(a: string, b: string): number {
  const parse = (raw: string): [number, number, number] => {
    const clean = raw.trim().replace(/^[vV]/, '').split(/[-+]/)[0] ?? '';
    const parts = clean.split('.');
    return [
      Number.parseInt((parts[0] ?? '0').replace(/\D/g, ''), 10) || 0,
      Number.parseInt((parts[1] ?? '0').replace(/\D/g, ''), 10) || 0,
      Number.parseInt((parts[2] ?? '0').replace(/\D/g, ''), 10) || 0,
    ];
  };
  const pa = parse(a);
  const pb = parse(b);
  for (let i = 0; i < 3; i++) {
    if (pa[i] !== pb[i]) return pa[i] - pb[i];
  }
  return 0;
}

/**
 * Normalizes GitHub Release notes into crisp single-line update bullets for
 * in-app display, stripping package metadata, hashes, and mirror download links.
 */
export function formatReleaseNotesForApp(raw: string): string {
  if (!raw) return '';
  const out: string[] = [];
  const seen = new Set<string>();

  for (const rawLine of raw.split(/\r?\n/)) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;
    // Stop once package metadata section starts (legacy release bodies)
    if (/^#{1,4}\s*.*(安装包信息|下载|checksum|sha-?256)/i.test(trimmed)) {
      break;
    }
    // Skip boilerplate intro/header/blockquote lines
    if (
      /^对比上一版本/.test(trimmed) ||
      /^本次\s*`?v?\d/.test(trimmed) ||
      /^>\s*涉及模块/.test(trimmed) ||
      /^#{1,4}\s+/.test(trimmed)
    ) {
      continue;
    }
    // Skip mirror / sha / filename / compare lines
    if (
      /(国内镜像|镜像加速|sha-?256|完整变更对比|文件名.*apk|ghfast\.top|gh-proxy)/i.test(trimmed)
    ) {
      continue;
    }

    let clean = trimmed
      .replace(/^[-*•·]\s+/, '')
      .replace(/\*\*([^*]+)\*\*/g, '$1')
      .replace(/`([^`]+)`/g, '$1')
      .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
      .replace(/\s{2,}/g, ' ')
      .trim();

    if (clean.length < 2) continue;
    const key = clean.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(`- ${clean}`);
    if (out.length >= 12) break;
  }

  return out.join('\n').slice(0, 2000);
}
