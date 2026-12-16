import type { Env, ReleasePayload } from './types';
import { buildMirrorUrl, formatReleaseNotesForApp } from './utils';

interface GitHubReleaseAsset {
  name?: string;
  browser_download_url?: string;
}

interface GitHubLatestRelease {
  tag_name?: string;
  name?: string;
  body?: string;
  html_url?: string;
  published_at?: string;
  assets?: GitHubReleaseAsset[];
}

function getDefaultCache(): Cache | null {
  const storage = caches as unknown as { default?: Cache };
  return storage?.default ?? null;
}

/** Reads at most [maxBytes] of UTF-8 text from a Response stream safely. */
async function readBoundedText(res: Response, maxBytes: number): Promise<string> {
  if (!res.body) return '';
  const reader = res.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (total < maxBytes) {
      const { done, value } = await reader.read();
      if (done || !value) break;
      const remaining = maxBytes - total;
      if (value.byteLength > remaining) {
        chunks.push(value.subarray(0, remaining));
        total += remaining;
        await reader.cancel();
        break;
      }
      chunks.push(value);
      total += value.byteLength;
    }
  } catch {
    // Ignore stream cancel errors
  }
  const merged = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    merged.set(c, offset);
    offset += c.byteLength;
  }
  return new TextDecoder('utf-8', { fatal: false }).decode(merged);
}

function decodeHtmlEntities(s: string): string {
  return s
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&');
}

function htmlFragmentToLines(html: string): string {
  const withBreaks = html
    .replace(/<h[1-6][^>]*>([\s\S]*?)<\/h[1-6]>/gi, '\n### $1\n')
    .replace(/<li[^>]*>([\s\S]*?)<\/li>/gi, '\n- $1\n')
    .replace(/<p[^>]*>([\s\S]*?)<\/p>/gi, '\n$1\n')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<[^>]+>/g, '');
  return formatReleaseNotesForApp(decodeHtmlEntities(withBreaks));
}

function extractNotesFromAtomFeed(xml: string, rawTag: string): string {
  const entries = xml.match(/<entry[\s\S]*?<\/entry>/gi) ?? [];
  const lowerTag = rawTag.toLowerCase();
  for (const entry of entries) {
    const idMatch = entry.match(/<id[^>]*>([\s\S]*?)<\/id>/i);
    const linkMatch = entry.match(/href="([^"]*\/releases\/tag\/[^"]+)"/i);
    const matchesTag =
      (idMatch && idMatch[1].toLowerCase().includes(lowerTag)) ||
      (linkMatch && decodeURIComponent(linkMatch[1]).toLowerCase().endsWith(`/tag/${lowerTag}`));
    if (!matchesTag && entries.length > 1) continue;
    const contentMatch = entry.match(/<content[^>]*>([\s\S]*?)<\/content>/i);
    if (contentMatch) {
      const decodedHtml = decodeHtmlEntities(contentMatch[1]);
      const notes = htmlFragmentToLines(decodedHtml);
      if (notes) return notes;
    }
  }
  return '';
}

function extractNotesFromReleasePage(html: string): string {
  const m = html.match(/<div[^>]*class="[^"]*markdown-body[^"]*"[^>]*>([\s\S]*?)<\/div>/i);
  if (!m) return '';
  return htmlFragmentToLines(m[1]);
}

async function fetchReleaseNotesFallback(repo: string, rawTag: string): Promise<string> {
  // 1. Prefer lightweight GitHub releases.atom feed (no REST API rate limit)
  try {
    const atomRes = await fetch(`https://github.com/${repo}/releases.atom`, {
      headers: {
        Accept: 'application/atom+xml, application/xml, text/xml',
        'User-Agent': 'shuichi-pool-worker/1.0',
      },
    });
    if (atomRes.ok) {
      const xml = await readBoundedText(atomRes, 96 * 1024);
      const notes = extractNotesFromAtomFeed(xml, rawTag);
      if (notes) return notes;
    }
  } catch {
    // Continue to tag HTML fallback
  }

  // 2. Fallback: scrape rendered markdown body directly from the tag page
  try {
    const pageRes = await fetch(
      `https://github.com/${repo}/releases/tag/${encodeURIComponent(rawTag)}`,
      {
        headers: {
          Accept: 'text/html',
          'User-Agent': 'shuichi-pool-worker/1.0',
        },
      },
    );
    if (pageRes.ok) {
      const html = await readBoundedText(pageRes, 256 * 1024);
      const notes = extractNotesFromReleasePage(html);
      if (notes) return notes;
    }
  } catch {
    // Ignore
  }
  return '';
}

/**
 * Fetches the latest GitHub Release for `GITHUB_REPO` with edge caching and
 * automatic Atom/HTML changelog fallback when `api.github.com` is rate-limited.
 */
export async function fetchLatestGitHubRelease(
  env: Env,
  mirrorPrefixOverride?: string,
): Promise<ReleasePayload | null> {
  const repo = (env.GITHUB_REPO ?? 'Yyyy-tag/pool').trim();
  if (!repo) return null;

  const effectiveMirror =
    mirrorPrefixOverride !== undefined
      ? mirrorPrefixOverride
      : (env.DOWNLOAD_MIRROR_PREFIX ?? '');

  const cacheKeyUrl = `https://cache.shuichi.internal/github-release-v2/${encodeURIComponent(repo)}`;
  const cacheKey = new Request(cacheKeyUrl, { method: 'GET' });
  const edgeCache = getDefaultCache();

  if (edgeCache) {
    const cached = await edgeCache.match(cacheKey);
    if (cached) {
      try {
        const parsed = (await cached.json()) as ReleasePayload;
        return {
          ...parsed,
          mirrorUrl: buildMirrorUrl(parsed.downloadUrl, effectiveMirror),
        };
      } catch {
        // Fall through to live fetch
      }
    }
  }

  const headers: Record<string, string> = {
    Accept: 'application/vnd.github+json',
    'User-Agent': 'shuichi-pool-worker/1.0',
  };
  if (env.GITHUB_TOKEN && env.GITHUB_TOKEN.trim().length > 0) {
    headers.Authorization = `Bearer ${env.GITHUB_TOKEN.trim()}`;
  }

  const res = await fetch(`https://api.github.com/repos/${repo}/releases/latest`, {
    headers,
  });

  let payload: ReleasePayload | null = null;
  if (res.ok) {
    const data = (await res.json()) as GitHubLatestRelease;
    const rawTag = (data.tag_name ?? '').trim();
    if (rawTag) {
      const cleanVersion = rawTag.replace(/^[vV]/, '');
      const assets = Array.isArray(data.assets) ? data.assets : [];
      const apkAsset = assets.find(
        (a) => typeof a.name === 'string' && a.name.toLowerCase().endsWith('.apk'),
      );
      const htmlUrl = data.html_url || `https://github.com/${repo}/releases/tag/${rawTag}`;
      const downloadUrl = apkAsset?.browser_download_url || htmlUrl;
      payload = {
        version: cleanVersion,
        buildNumber: 0,
        notes: formatReleaseNotesForApp(data.body ?? ''),
        downloadUrl,
        mirrorUrl: buildMirrorUrl(downloadUrl, effectiveMirror),
        htmlUrl,
        minSupportedBuild: 0,
        forceUpdate: false,
        publishedAt: data.published_at || new Date().toISOString(),
        source: 'github',
      };
    }
  } else {
    // Fallback when shared Workers egress IP hits api.github.com 60 req/hr rate limit:
    // Resolve latest tag via 302 Location header AND sync release notes via Atom/HTML.
    const webRes = await fetch(`https://github.com/${repo}/releases/latest`, {
      redirect: 'manual',
      headers: { 'User-Agent': 'shuichi-pool-worker/1.0' },
    });
    const loc = webRes.headers.get('location') ?? '';
    const match = loc.match(/\/releases\/tag\/([^/?#]+)/);
    if (match) {
      const rawTag = decodeURIComponent(match[1]);
      const cleanVersion = rawTag.replace(/^[vV]/, '');
      const htmlUrl = `https://github.com/${repo}/releases/tag/${rawTag}`;
      const downloadUrl = `https://github.com/${repo}/releases/download/${rawTag}/shuichi-${rawTag}.apk`;
      const syncedNotes = await fetchReleaseNotesFallback(repo, rawTag);
      payload = {
        version: cleanVersion,
        buildNumber: 0,
        notes: syncedNotes,
        downloadUrl,
        mirrorUrl: buildMirrorUrl(downloadUrl, effectiveMirror),
        htmlUrl,
        minSupportedBuild: 0,
        forceUpdate: false,
        publishedAt: new Date().toISOString(),
        source: 'github',
      };
    }
  }

  if (!payload) return null;

  if (edgeCache) {
    const ttlSeconds = payload.notes ? 600 : 60;
    await edgeCache.put(
      cacheKey,
      new Response(JSON.stringify(payload), {
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': `public, max-age=${ttlSeconds}`,
        },
      }),
    );
  }

  return payload;
}

/**
 * Optionally mirrors an in-app feedback submission to a GitHub Issue when
 * `GITHUB_TOKEN` (with `issues:write` scope) is configured as a Worker secret.
 */
export async function createGitHubIssueForFeedback(
  env: Env,
  input: {
    feedbackId: number;
    category: string;
    content: string;
    contact: string;
    appVersion: string;
    buildNumber: number;
    platform: string;
    diagnostics: string;
  },
): Promise<string> {
  const token = (env.GITHUB_TOKEN ?? '').trim();
  const repo = (env.GITHUB_REPO ?? 'Yyyy-tag/pool').trim();
  if (!token || !repo) return '';

  const categoryLabels: Record<string, string> = {
    bug: 'bug',
    feature: 'enhancement',
    adapt: 'compatibility',
    other: 'feedback',
  };
  const titlePrefix: Record<string, string> = {
    bug: '[Bug]',
    feature: '[建议]',
    adapt: '[适配]',
    other: '[反馈]',
  };

  const firstLine = input.content.split(/\r?\n/)[0].trim().slice(0, 60);
  const title = `${titlePrefix[input.category] ?? '[反馈]'} ${firstLine} (#${input.feedbackId})`;

  const sections = [
    `> 来自「水池」应用内匿名反馈 #${input.feedbackId}`,
    '',
    `- **版本**：\`v${input.appVersion || 'unknown'}+${input.buildNumber}\``,
    `- **平台**：\`${input.platform}\``,
    ...(input.contact ? [`- **联系方式**：${input.contact}`] : []),
    '',
    '### 反馈内容',
    input.content,
  ];

  if (input.diagnostics) {
    sections.push('', '<details><summary>脱敏诊断日志</summary>', '', '```text', input.diagnostics, '```', '</details>');
  }

  try {
    const res = await fetch(`https://api.github.com/repos/${repo}/issues`, {
      method: 'POST',
      headers: {
        Accept: 'application/vnd.github+json',
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        'User-Agent': 'shuichi-pool-worker/1.0',
      },
      body: JSON.stringify({
        title,
        body: sections.join('\n'),
        labels: [categoryLabels[input.category] ?? 'feedback', 'in-app'],
      }),
    });
    if (!res.ok) return '';
    const created = (await res.json()) as { html_url?: string };
    return created.html_url ?? '';
  } catch {
    return '';
  }
}
