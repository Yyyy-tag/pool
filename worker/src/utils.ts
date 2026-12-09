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
  if (s === 'ios') return 'ios';
  return 'other';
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
