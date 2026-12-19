export interface Env {
  DB: D1Database;
  GITHUB_REPO?: string;
  DOWNLOAD_MIRROR_PREFIX?: string;
  ENABLE_PUBLIC_STATS?: string;
  // Set via `wrangler secret put ...` (never commit secrets in wrangler.toml)
  ADMIN_TOKEN?: string;
  GITHUB_TOKEN?: string;
  RATE_LIMIT_SALT?: string;
}

export interface ReleasePayload {
  version: string;
  buildNumber: number;
  notes: string;
  downloadUrl: string;
  mirrorUrl: string;
  htmlUrl: string;
  minSupportedBuild: number;
  forceUpdate: boolean;
  publishedAt: string;
  source: 'd1' | 'github';
}

export interface AnnouncementPayload {
  id: string;
  title: string;
  body: string;
  level: 'info' | 'warn';
  linkUrl: string;
  createdAt: string;
}

export interface BootstrapResponse {
  ok: true;
  serverTime: string;
  latestRelease: ReleasePayload | null;
  announcement: AnnouncementPayload | null;
  remoteConfig: Record<string, string>;
}

export interface PingBody {
  installId?: unknown;
  appVersion?: unknown;
  buildNumber?: unknown;
  platform?: unknown;
  osVersion?: unknown;
  gradeYear?: unknown;
  college?: unknown;
  major?: unknown;
  className?: unknown;
}

export interface FeedbackBody {
  category?: unknown;
  content?: unknown;
  contact?: unknown;
  appVersion?: unknown;
  buildNumber?: unknown;
  platform?: unknown;
  diagnostics?: unknown;
  installId?: unknown;
}
