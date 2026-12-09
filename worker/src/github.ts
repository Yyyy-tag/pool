import type { Env, ReleasePayload } from './types';
import { buildMirrorUrl } from './utils';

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

/**
 * Fetches the latest GitHub Release for `GITHUB_REPO` with a 10-minute edge cache
 * so clients never hit GitHub's 60 req/hr unauthenticated IP rate limit.
 */
export async function fetchLatestGitHubRelease(env: Env): Promise<ReleasePayload | null> {
  const repo = (env.GITHUB_REPO ?? 'Yyyy-tag/pool').trim();
  if (!repo) return null;

  const cacheKeyUrl = `https://cache.shuichi.internal/github-release/${encodeURIComponent(repo)}`;
  const cacheKey = new Request(cacheKeyUrl, { method: 'GET' });
  const edgeCache = getDefaultCache();

  if (edgeCache) {
    const cached = await edgeCache.match(cacheKey);
    if (cached) {
      try {
        return (await cached.json()) as ReleasePayload;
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
  if (!res.ok) return null;

  const data = (await res.json()) as GitHubLatestRelease;
  const rawTag = (data.tag_name ?? '').trim();
  if (!rawTag) return null;

  const cleanVersion = rawTag.replace(/^[vV]/, '');
  const assets = Array.isArray(data.assets) ? data.assets : [];
  const apkAsset = assets.find(
    (a) => typeof a.name === 'string' && a.name.toLowerCase().endsWith('.apk'),
  );
  const htmlUrl = data.html_url || `https://github.com/${repo}/releases/tag/${rawTag}`;
  const downloadUrl = apkAsset?.browser_download_url || htmlUrl;
  const mirrorUrl = buildMirrorUrl(downloadUrl, env.DOWNLOAD_MIRROR_PREFIX ?? '');

  const payload: ReleasePayload = {
    version: cleanVersion,
    buildNumber: 0,
    notes: (data.body ?? '').trim().slice(0, 4000),
    downloadUrl,
    mirrorUrl,
    htmlUrl,
    minSupportedBuild: 0,
    forceUpdate: false,
    publishedAt: data.published_at || new Date().toISOString(),
    source: 'github',
  };

  if (edgeCache) {
    await edgeCache.put(
      cacheKey,
      new Response(JSON.stringify(payload), {
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': 'public, max-age=600',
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
