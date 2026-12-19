import { renderAdminHtml, renderLandingHtml } from './admin_ui';
import { createGitHubIssueForFeedback, fetchLatestGitHubRelease } from './github';
import type {
  AnnouncementPayload,
  BootstrapResponse,
  Env,
  FeedbackBody,
  PingBody,
  ReleasePayload,
} from './types';
import {
  beijingDay,
  beijingDayOffset,
  buildMirrorUrl,
  checkRateLimit,
  clampString,
  compareSemver,
  CORS_HEADERS,
  errorResponse,
  formatReleaseNotesForApp,
  hashAdminPassword,
  hashClientIp,
  inferGradeYearFromClass,
  isAuthorizedAdminAsync,
  isValidInstallId,
  isValidVersion,
  issueAdminSessionToken,
  jsonResponse,
  loadAdminAuth,
  normalizeFeedbackCategory,
  normalizeGradeYear,
  normalizePlatform,
  parseIntSafe,
  randomHex,
  readJsonBody,
  sanitizeCohortLabel,
  sanitizeDiagnostics,
  timingSafeEqual,
} from './utils';

interface ReleaseRow {
  version: string;
  build_number: number;
  notes: string;
  download_url: string;
  mirror_url: string;
  min_supported_build: number;
  force_update: number;
  published_at: string;
}

interface AnnouncementRow {
  id: string;
  title: string;
  body: string;
  level: string;
  link_url: string;
  created_at: string;
}

async function handleHealth(env: Env): Promise<Response> {
  const probe = await env.DB.prepare('SELECT 1 AS ok').first<{ ok: number }>();
  return jsonResponse({
    ok: probe?.ok === 1,
    service: 'shuichi-pool-api',
    day: beijingDay(),
    serverTime: new Date().toISOString(),
  });
}

async function getEffectiveMirrorPrefix(env: Env, remoteConfig?: Record<string, string>): Promise<string> {
  if (remoteConfig && Object.prototype.hasOwnProperty.call(remoteConfig, 'download_mirror_prefix')) {
    return remoteConfig.download_mirror_prefix.trim();
  }
  const row = await env.DB.prepare("SELECT value FROM remote_config WHERE key = 'download_mirror_prefix'")
    .first<{ value: string }>();
  if (row) return row.value.trim();
  return (env.DOWNLOAD_MIRROR_PREFIX ?? '').trim();
}

async function handleBootstrap(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const clientBuild = parseIntSafe(url.searchParams.get('build'), 0, 0, 999999);
  const nowIso = new Date().toISOString();

  // Read global remote config first so dynamic mirror prefix applies immediately.
  const cfgRes = await env.DB.prepare('SELECT key, value FROM remote_config').all<{
    key: string;
    value: string;
  }>();
  const remoteConfig: Record<string, string> = {};
  for (const row of cfgRes.results ?? []) {
    remoteConfig[row.key] = row.value;
  }
  const mirrorPrefix = await getEffectiveMirrorPrefix(env, remoteConfig);

  // 1. Resolve latest release: compare D1 manual override against latest GitHub Release.
  //    If a newer GitHub Release exists without being manually pushed in /admin,
  //    automatically serve the GitHub Release (with its synced changelog notes!).
  let latestRelease: ReleasePayload | null = null;
  const [managed, ghRelease] = await Promise.all([
    env.DB.prepare(
      `SELECT version, build_number, notes, download_url, mirror_url,
              min_supported_build, force_update, published_at
         FROM releases
        WHERE is_active = 1
        ORDER BY build_number DESC, published_at DESC
        LIMIT 1`,
    ).first<ReleaseRow>(),
    fetchLatestGitHubRelease(env, mirrorPrefix).catch(() => null),
  ]);

  const managedVersion = managed ? managed.version.replace(/^[vV]/, '') : '';
  const ghIsNewer =
    Boolean(ghRelease) &&
    (!managed || compareSemver(ghRelease!.version, managedVersion) > 0);

  if (ghIsNewer && ghRelease) {
    latestRelease = ghRelease;
  } else if (managed) {
    const repo = (env.GITHUB_REPO ?? 'Yyyy-tag/pool').trim();
    const sameAsGh =
      Boolean(ghRelease) &&
      compareSemver(ghRelease!.version, managedVersion) === 0;
    const rawNotes = managed.notes.trim()
      ? formatReleaseNotesForApp(managed.notes)
      : (sameAsGh ? ghRelease!.notes : '');
    latestRelease = {
      version: managedVersion,
      buildNumber: managed.build_number,
      notes: rawNotes,
      downloadUrl: managed.download_url,
      mirrorUrl:
        managed.mirror_url ||
        buildMirrorUrl(managed.download_url, mirrorPrefix),
      htmlUrl: `https://github.com/${repo}/releases`,
      minSupportedBuild: managed.min_supported_build,
      forceUpdate:
        managed.force_update === 1 ||
        (clientBuild > 0 && managed.min_supported_build > 0 && clientBuild < managed.min_supported_build),
      publishedAt: managed.published_at,
      source: 'd1',
    };
  } else {
    latestRelease = ghRelease;
  }

  // 2. Resolve active announcement applicable to current time & build range.
  const annRow = await env.DB.prepare(
    `SELECT id, title, body, level, link_url, created_at
       FROM announcements
      WHERE is_active = 1
        AND (starts_at = '' OR starts_at <= ?1)
        AND (ends_at = '' OR ends_at >= ?1)
        AND (?2 = 0 OR (min_build <= ?2 AND max_build >= ?2))
      ORDER BY created_at DESC
      LIMIT 1`,
  )
    .bind(nowIso, clientBuild)
    .first<AnnouncementRow>();

  const announcement: AnnouncementPayload | null = annRow
    ? {
        id: annRow.id,
        title: annRow.title,
        body: annRow.body,
        level: annRow.level === 'warn' ? 'warn' : 'info',
        linkUrl: annRow.link_url,
        createdAt: annRow.created_at,
      }
    : null;

  const body: BootstrapResponse = {
    ok: true,
    serverTime: nowIso,
    latestRelease,
    announcement,
    remoteConfig,
  };
  return jsonResponse(body, 200, { 'Cache-Control': 'no-store' });
}

async function handlePing(request: Request, env: Env): Promise<Response> {
  const salt = env.RATE_LIMIT_SALT || 'shuichi-default-salt';
  const ipHash = await hashClientIp(request, salt);
  const allowed = await checkRateLimit(env.DB, `ping:${ipHash}`, 30, 3600);
  if (!allowed) {
    return errorResponse(429, 'RATE_LIMITED', 'Too many requests');
  }

  const body = await readJsonBody<PingBody>(request, 4096);
  if (!body) {
    return errorResponse(400, 'INVALID_JSON', 'Invalid JSON body');
  }

  const installId = clampString(body.installId, 64);
  const appVersion = clampString(body.appVersion, 32).replace(/^[vV]/, '');
  const buildNumber = parseIntSafe(body.buildNumber, 0, 0, 999999);
  const platform = normalizePlatform(body.platform);
  const osVersion = clampString(body.osVersion, 48);
  const college = sanitizeCohortLabel(body.college, 40);
  const major = sanitizeCohortLabel(body.major, 48);
  const className = sanitizeCohortLabel(body.className, 48);
  const gradeYear = normalizeGradeYear(body.gradeYear) || inferGradeYearFromClass(className);

  if (!isValidInstallId(installId)) {
    return errorResponse(400, 'INVALID_INSTALL_ID', 'installId must be 12-64 url-safe characters');
  }
  if (!isValidVersion(appVersion)) {
    return errorResponse(400, 'INVALID_VERSION', 'Invalid appVersion format');
  }

  const nowIso = new Date().toISOString();
  const day = beijingDay();

  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO installs (
         install_id, platform, first_version, last_version,
         last_build, os_version, first_seen_at, last_seen_at, total_pings,
         grade_year, college, major, class_name
       )
       VALUES (?1, ?2, ?3, ?3, ?4, ?5, ?6, ?6, 1, ?7, ?8, ?9, ?10)
       ON CONFLICT(install_id) DO UPDATE SET
         platform = excluded.platform,
         last_version = excluded.last_version,
         last_build = excluded.last_build,
         os_version = CASE WHEN excluded.os_version != '' THEN excluded.os_version ELSE installs.os_version END,
         last_seen_at = excluded.last_seen_at,
         total_pings = installs.total_pings + 1,
         grade_year = CASE WHEN excluded.grade_year != '' THEN excluded.grade_year ELSE installs.grade_year END,
         college = CASE WHEN excluded.college != '' THEN excluded.college ELSE installs.college END,
         major = CASE WHEN excluded.major != '' THEN excluded.major ELSE installs.major END,
         class_name = CASE WHEN excluded.class_name != '' THEN excluded.class_name ELSE installs.class_name END`,
    ).bind(
      installId,
      platform,
      appVersion,
      buildNumber,
      osVersion,
      nowIso,
      gradeYear,
      college,
      major,
      className,
    ),
    env.DB.prepare(
      `INSERT INTO daily_active (day, install_id, app_version, build_number, platform, created_at)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6)
       ON CONFLICT(day, install_id) DO UPDATE SET
         app_version = excluded.app_version,
         build_number = excluded.build_number,
         platform = excluded.platform`,
    ).bind(day, installId, appVersion, buildNumber, platform, nowIso),
  ]);

  return jsonResponse({ ok: true, day, cohortSaved: true });
}

async function handleFeedback(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
): Promise<Response> {
  const salt = env.RATE_LIMIT_SALT || 'shuichi-default-salt';
  const ipHash = await hashClientIp(request, salt);
  const allowed = await checkRateLimit(env.DB, `feedback:${ipHash}`, 5, 3600);
  if (!allowed) {
    return errorResponse(429, 'RATE_LIMITED', '提交过于频繁，请稍后再试');
  }

  const body = await readJsonBody<FeedbackBody>(request, 32 * 1024);
  if (!body) {
    return errorResponse(400, 'INVALID_JSON', 'Invalid JSON body');
  }

  const category = normalizeFeedbackCategory(body.category);
  const content = clampString(body.content, 2000);
  const contact = clampString(body.contact, 120);
  const appVersion = clampString(body.appVersion, 32).replace(/^[vV]/, '');
  const buildNumber = parseIntSafe(body.buildNumber, 0, 0, 999999);
  const platform = normalizePlatform(body.platform);
  const diagnostics = sanitizeDiagnostics(clampString(body.diagnostics, 10000));
  const installId = clampString(body.installId, 64);

  if (content.length < 4) {
    return errorResponse(400, 'CONTENT_TOO_SHORT', '请至少输入 4 个字的反馈说明');
  }

  const nowIso = new Date().toISOString();
  const inserted = await env.DB.prepare(
    `INSERT INTO feedbacks (
       category, content, contact, app_version, build_number,
       platform, diagnostics, install_id, ip_hash, status, created_at
     )
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, 'open', ?10)
     RETURNING id`,
  )
    .bind(
      category,
      content,
      contact,
      appVersion,
      buildNumber,
      platform,
      diagnostics,
      isValidInstallId(installId) ? installId : '',
      ipHash,
      nowIso,
    )
    .first<{ id: number }>();

  const feedbackId = inserted?.id ?? 0;

  // Optionally forward to GitHub Issues asynchronously so response stays fast.
  if (feedbackId > 0 && env.GITHUB_TOKEN && env.GITHUB_TOKEN.trim().length > 0) {
    ctx.waitUntil(
      (async () => {
        const issueUrl = await createGitHubIssueForFeedback(env, {
          feedbackId,
          category,
          content,
          contact,
          appVersion,
          buildNumber,
          platform,
          diagnostics,
        });
        if (issueUrl) {
          await env.DB.prepare('UPDATE feedbacks SET github_issue_url = ?1 WHERE id = ?2')
            .bind(issueUrl, feedbackId)
            .run();
        }
      })(),
    );
  }

  return jsonResponse({ ok: true, id: feedbackId }, 201);
}

async function handlePublicStats(env: Env): Promise<Response> {
  if ((env.ENABLE_PUBLIC_STATS ?? 'false').toLowerCase() !== 'true') {
    return errorResponse(403, 'DISABLED', 'Public stats endpoint is disabled');
  }
  const today = beijingDay();
  const day7 = beijingDayOffset(-6);

  const [totalRow, dauRow, wauRow] = await Promise.all([
    env.DB.prepare('SELECT COUNT(*) AS c FROM installs').first<{ c: number }>(),
    env.DB.prepare('SELECT COUNT(*) AS c FROM daily_active WHERE day = ?1')
      .bind(today)
      .first<{ c: number }>(),
    env.DB.prepare('SELECT COUNT(DISTINCT install_id) AS c FROM daily_active WHERE day >= ?1')
      .bind(day7)
      .first<{ c: number }>(),
  ]);

  return jsonResponse(
    {
      ok: true,
      day: today,
      totalInstalls: totalRow?.c ?? 0,
      dau: dauRow?.c ?? 0,
      wau: wauRow?.c ?? 0,
    },
    200,
    { 'Cache-Control': 'public, max-age=300' },
  );
}

async function handleAdminStats(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const days = parseIntSafe(url.searchParams.get('days'), 182, 1, 365);
  const today = beijingDay();
  const yesterday = beijingDayOffset(-1);
  const day7 = beijingDayOffset(-6);
  const day30 = beijingDayOffset(-29);
  const trendStart = beijingDayOffset(-(days - 1));

  const [
    totalInstalls,
    todayDau,
    yesterdayDau,
    wau,
    mau,
    openFeedbacks,
    versions,
    platforms,
    grades,
    majors,
    classes,
    demoCoverage,
    dailyTrend,
    recentDevices,
  ] = await Promise.all([
    env.DB.prepare('SELECT COUNT(*) AS c FROM installs').first<{ c: number }>(),
    env.DB.prepare('SELECT COUNT(*) AS c FROM daily_active WHERE day = ?1')
      .bind(today)
      .first<{ c: number }>(),
    env.DB.prepare('SELECT COUNT(*) AS c FROM daily_active WHERE day = ?1')
      .bind(yesterday)
      .first<{ c: number }>(),
    env.DB.prepare('SELECT COUNT(DISTINCT install_id) AS c FROM daily_active WHERE day >= ?1')
      .bind(day7)
      .first<{ c: number }>(),
    env.DB.prepare('SELECT COUNT(DISTINCT install_id) AS c FROM daily_active WHERE day >= ?1')
      .bind(day30)
      .first<{ c: number }>(),
    env.DB.prepare("SELECT COUNT(*) AS c FROM feedbacks WHERE status = 'open'").first<{
      c: number;
    }>(),
    env.DB.prepare(
      `SELECT last_version AS version, COUNT(*) AS count
         FROM installs
        GROUP BY last_version
        ORDER BY count DESC, last_version DESC
        LIMIT 20`,
    ).all<{ version: string; count: number }>(),
    env.DB.prepare(
      `SELECT platform, COUNT(*) AS count
         FROM installs
        GROUP BY platform
        ORDER BY count DESC`,
    ).all<{ platform: string; count: number }>(),
    env.DB.prepare(
      `SELECT CASE WHEN grade_year = '' THEN '未上报' ELSE grade_year END AS grade_year,
              COUNT(*) AS count
         FROM installs
        GROUP BY CASE WHEN grade_year = '' THEN '未上报' ELSE grade_year END
        ORDER BY CASE WHEN grade_year = '未上报' THEN 1 ELSE 0 END ASC, grade_year DESC`,
    ).all<{ grade_year: string; count: number }>(),
    env.DB.prepare(
      `SELECT major, MAX(college) AS college, COUNT(*) AS count
         FROM installs
        WHERE major != ''
        GROUP BY major
        ORDER BY count DESC, major ASC
        LIMIT 80`,
    ).all<{ major: string; college: string; count: number }>(),
    env.DB.prepare(
      `SELECT class_name, MAX(major) AS major, MAX(grade_year) AS grade_year, COUNT(*) AS count
         FROM installs
        WHERE class_name != ''
        GROUP BY class_name
        ORDER BY count DESC, class_name ASC
        LIMIT 150`,
    ).all<{ class_name: string; major: string; grade_year: string; count: number }>(),
    env.DB.prepare(
      `SELECT SUM(CASE WHEN grade_year != '' THEN 1 ELSE 0 END) AS with_grade,
              SUM(CASE WHEN major != '' THEN 1 ELSE 0 END) AS with_major,
              SUM(CASE WHEN class_name != '' THEN 1 ELSE 0 END) AS with_class
         FROM installs`,
    ).first<{ with_grade: number | null; with_major: number | null; with_class: number | null }>(),
    env.DB.prepare(
      `SELECT day, COUNT(*) AS dau
         FROM daily_active
        WHERE day >= ?1
        GROUP BY day
        ORDER BY day ASC`,
    )
      .bind(trendStart)
      .all<{ day: string; dau: number }>(),
    env.DB.prepare(
      `SELECT install_id, platform, first_version, last_version, last_build,
              first_seen_at, last_seen_at, total_pings,
              grade_year, college, major, class_name
         FROM installs
        ORDER BY last_seen_at DESC
        LIMIT 50`,
    ).all<{
      install_id: string;
      platform: string;
      first_version: string;
      last_version: string;
      last_build: number;
      first_seen_at: string;
      last_seen_at: string;
      total_pings: number;
      grade_year: string;
      college: string;
      major: string;
      class_name: string;
    }>(),
  ]);

  const platformCounts = new Map<string, number>([
    ['android', 0],
    ['ios', 0],
  ]);
  for (const row of platforms.results ?? []) {
    const k = row.platform === 'android' || row.platform === 'ios' ? row.platform : 'other';
    platformCounts.set(k, (platformCounts.get(k) ?? 0) + Number(row.count ?? 0));
  }
  const normalizedPlatforms: Array<{ platform: string; count: number }> = [
    { platform: 'Android', count: platformCounts.get('android') ?? 0 },
    { platform: 'iOS (苹果)', count: platformCounts.get('ios') ?? 0 },
  ];
  const otherPlatformCount = platformCounts.get('other') ?? 0;
  if (otherPlatformCount > 0) {
    normalizedPlatforms.push({ platform: '其他', count: otherPlatformCount });
  }

  return jsonResponse({
    ok: true,
    day: today,
    summary: {
      totalInstalls: totalInstalls?.c ?? 0,
      todayDau: todayDau?.c ?? 0,
      yesterdayDau: yesterdayDau?.c ?? 0,
      wau: wau?.c ?? 0,
      mau: mau?.c ?? 0,
      openFeedbacks: openFeedbacks?.c ?? 0,
    },
    demographicSummary: {
      withGrade: Number(demoCoverage?.with_grade ?? 0),
      withMajor: Number(demoCoverage?.with_major ?? 0),
      withClass: Number(demoCoverage?.with_class ?? 0),
    },
    versions: versions.results ?? [],
    platforms: normalizedPlatforms,
    grades: grades.results ?? [],
    majors: majors.results ?? [],
    classes: classes.results ?? [],
    dailyTrend: dailyTrend.results ?? [],
    recentDevices: recentDevices.results ?? [],
  });
}

async function handleAdminDeleteDevice(installId: string, env: Env): Promise<Response> {
  const cleanId = clampString(installId, 64);
  if (!isValidInstallId(cleanId)) {
    return errorResponse(400, 'INVALID_INSTALL_ID', '无效的设备标识');
  }
  await env.DB.batch([
    env.DB.prepare('DELETE FROM daily_active WHERE install_id = ?1').bind(cleanId),
    env.DB.prepare('DELETE FROM installs WHERE install_id = ?1').bind(cleanId),
  ]);
  return jsonResponse({ ok: true, installId: cleanId });
}

async function handleAdminListFeedbacks(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const status = clampString(url.searchParams.get('status') ?? 'open', 16);
  const limit = parseIntSafe(url.searchParams.get('limit'), 50, 1, 200);

  const query =
    status === 'all'
      ? env.DB.prepare(
          `SELECT id, category, content, contact, app_version, build_number,
                  platform, diagnostics, github_issue_url, status, created_at
             FROM feedbacks
            ORDER BY created_at DESC
            LIMIT ?1`,
        ).bind(limit)
      : env.DB.prepare(
          `SELECT id, category, content, contact, app_version, build_number,
                  platform, diagnostics, github_issue_url, status, created_at
             FROM feedbacks
            WHERE status = ?1
            ORDER BY created_at DESC
            LIMIT ?2`,
        ).bind(status, limit);

  const res = await query.all();
  return jsonResponse({ ok: true, items: res.results ?? [] });
}

async function handleAdminPatchFeedback(
  id: number,
  request: Request,
  env: Env,
): Promise<Response> {
  const body = await readJsonBody<{ status?: unknown }>(request, 1024);
  const status = clampString(body?.status, 16);
  if (!['open', 'resolved', 'ignored'].includes(status)) {
    return errorResponse(400, 'INVALID_STATUS', 'status must be open, resolved, or ignored');
  }
  await env.DB.prepare('UPDATE feedbacks SET status = ?1 WHERE id = ?2')
    .bind(status, id)
    .run();
  return jsonResponse({ ok: true, id, status });
}

async function handleAdminUpsertRelease(request: Request, env: Env): Promise<Response> {
  const body = await readJsonBody<Record<string, unknown>>(request, 16 * 1024);
  if (!body) return errorResponse(400, 'INVALID_JSON', 'Invalid JSON body');

  const version = clampString(body.version, 32).replace(/^[vV]/, '');
  const downloadUrl = clampString(body.downloadUrl, 512);
  if (!isValidVersion(version) || !downloadUrl.startsWith('https://')) {
    return errorResponse(400, 'INVALID_RELEASE', 'version and https downloadUrl are required');
  }

  const buildNumber = parseIntSafe(body.buildNumber, 0, 0, 999999);
  const notes = clampString(body.notes, 4000);
  const mirrorUrl = clampString(body.mirrorUrl, 512);
  const minSupportedBuild = parseIntSafe(body.minSupportedBuild, 0, 0, 999999);
  const forceUpdate = body.forceUpdate === true ? 1 : 0;
  const isActive = body.isActive === false ? 0 : 1;
  const publishedAt = clampString(body.publishedAt, 64) || new Date().toISOString();

  await env.DB.prepare(
    `INSERT INTO releases (
       version, build_number, notes, download_url, mirror_url,
       min_supported_build, force_update, published_at, is_active
     )
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
     ON CONFLICT(version) DO UPDATE SET
       build_number = excluded.build_number,
       notes = excluded.notes,
       download_url = excluded.download_url,
       mirror_url = excluded.mirror_url,
       min_supported_build = excluded.min_supported_build,
       force_update = excluded.force_update,
       published_at = excluded.published_at,
       is_active = excluded.is_active`,
  )
    .bind(
      version,
      buildNumber,
      notes,
      downloadUrl,
      mirrorUrl,
      minSupportedBuild,
      forceUpdate,
      publishedAt,
      isActive,
    )
    .run();

  return jsonResponse({ ok: true, version });
}

async function handleAdminUpsertAnnouncement(request: Request, env: Env): Promise<Response> {
  const body = await readJsonBody<Record<string, unknown>>(request, 8 * 1024);
  if (!body) return errorResponse(400, 'INVALID_JSON', 'Invalid JSON body');

  const id = clampString(body.id, 64) || `ann_${Date.now()}`;
  const title = clampString(body.title, 120);
  if (!title) return errorResponse(400, 'INVALID_TITLE', 'title is required');

  const content = clampString(body.body, 1000);
  const level = clampString(body.level, 16) === 'warn' ? 'warn' : 'info';
  const minBuild = parseIntSafe(body.minBuild, 0, 0, 999999);
  const maxBuild = parseIntSafe(body.maxBuild, 999999, 0, 999999);
  const linkUrl = clampString(body.linkUrl, 512);
  const startsAt = clampString(body.startsAt, 64);
  const endsAt = clampString(body.endsAt, 64);
  const isActive = body.isActive === false ? 0 : 1;
  const createdAt = new Date().toISOString();

  await env.DB.prepare(
    `INSERT INTO announcements (
       id, title, body, level, min_build, max_build,
       link_url, starts_at, ends_at, is_active, created_at
     )
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
     ON CONFLICT(id) DO UPDATE SET
       title = excluded.title,
       body = excluded.body,
       level = excluded.level,
       min_build = excluded.min_build,
       max_build = excluded.max_build,
       link_url = excluded.link_url,
       starts_at = excluded.starts_at,
       ends_at = excluded.ends_at,
       is_active = excluded.is_active`,
  )
    .bind(id, title, content, level, minBuild, maxBuild, linkUrl, startsAt, endsAt, isActive, createdAt)
    .run();

  return jsonResponse({ ok: true, id, isActive: isActive === 1 });
}

async function handleAdminListReleases(env: Env): Promise<Response> {
  const res = await env.DB.prepare(
    `SELECT version, build_number, notes, download_url, mirror_url,
            min_supported_build, force_update, published_at, is_active
       FROM releases
      ORDER BY build_number DESC, published_at DESC
      LIMIT 50`,
  ).all();
  return jsonResponse({ ok: true, items: res.results ?? [] });
}

async function handleAdminListAnnouncements(env: Env): Promise<Response> {
  const res = await env.DB.prepare(
    `SELECT id, title, body, level, min_build, max_build,
            link_url, starts_at, ends_at, is_active, created_at
       FROM announcements
      ORDER BY created_at DESC
      LIMIT 50`,
  ).all();
  return jsonResponse({ ok: true, items: res.results ?? [] });
}

async function handleAdminListConfig(env: Env): Promise<Response> {
  const res = await env.DB.prepare(
    `SELECT key, value, updated_at FROM remote_config ORDER BY key ASC`,
  ).all();
  return jsonResponse({ ok: true, items: res.results ?? [] });
}

async function handleAdminLogin(request: Request, env: Env): Promise<Response> {
  const salt = env.RATE_LIMIT_SALT || 'shuichi-default-salt';
  const ipHash = await hashClientIp(request, salt);
  const allowed = await checkRateLimit(env.DB, `admin_login:${ipHash}`, 8, 900);
  if (!allowed) {
    return errorResponse(429, 'RATE_LIMITED', '尝试次数过多，请 15 分钟后再试');
  }

  const body = await readJsonBody<{ password?: unknown }>(request, 2048);
  const password = clampString(body?.password, 128);
  if (!password) {
    return errorResponse(400, 'EMPTY_PASSWORD', '请输入登录密码或管理员令牌');
  }

  const master = (env.ADMIN_TOKEN ?? '').trim();
  const authRow = await loadAdminAuth(env.DB);
  let valid = false;

  if (master && timingSafeEqual(password, master)) {
    valid = true;
  } else if (authRow && authRow.password_hash) {
    const derived = await hashAdminPassword(password, authRow.password_salt);
    valid = timingSafeEqual(derived, authRow.password_hash);
  }

  if (!valid) {
    return errorResponse(401, 'INVALID_PASSWORD', '密码或令牌不正确');
  }

  const sessionSecret = authRow?.session_secret || 'default-session';
  const token = await issueAdminSessionToken(env, sessionSecret);
  return jsonResponse({
    ok: true,
    token,
    hasCustomPassword: Boolean(authRow?.password_hash),
  });
}

async function handleAdminSetPassword(request: Request, env: Env): Promise<Response> {
  const body = await readJsonBody<{ newPassword?: unknown }>(request, 2048);
  const nextPw = clampString(body?.newPassword, 128);
  if (nextPw.length < 6) {
    return errorResponse(400, 'PASSWORD_TOO_SHORT', '为了账号安全，自定义密码至少需要 6 位字符');
  }

  const pwSalt = randomHex(16);
  const pwHash = await hashAdminPassword(nextPw, pwSalt);
  const sessionSecret = randomHex(24);
  const nowIso = new Date().toISOString();

  await env.DB.prepare(
    `INSERT INTO admin_auth (id, password_salt, password_hash, session_secret, updated_at)
     VALUES (1, ?1, ?2, ?3, ?4)
     ON CONFLICT(id) DO UPDATE SET
       password_salt = excluded.password_salt,
       password_hash = excluded.password_hash,
       session_secret = excluded.session_secret,
       updated_at = excluded.updated_at`,
  )
    .bind(pwSalt, pwHash, sessionSecret, nowIso)
    .run();

  const token = await issueAdminSessionToken(env, sessionSecret);
  return jsonResponse({ ok: true, token, updatedAt: nowIso });
}

async function handleAdminAuthStatus(env: Env): Promise<Response> {
  const authRow = await loadAdminAuth(env.DB);
  return jsonResponse({
    ok: true,
    hasCustomPassword: Boolean(authRow?.password_hash),
    updatedAt: authRow?.updated_at ?? '',
  });
}

async function handleAdminCheckMirror(request: Request, env: Env): Promise<Response> {
  const body = await readJsonBody<{ prefix?: unknown }>(request, 1024);
  const prefix = clampString(body?.prefix, 256);
  const repo = (env.GITHUB_REPO ?? 'Yyyy-tag/pool').trim();
  const latest = await fetchLatestGitHubRelease(env, prefix);
  const sampleUrl = latest?.downloadUrl || `https://github.com/${repo}/releases/latest`;
  const testUrl = prefix ? buildMirrorUrl(sampleUrl, prefix) || sampleUrl : sampleUrl;

  const started = Date.now();
  try {
    const res = await fetch(testUrl, {
      method: 'HEAD',
      redirect: 'follow',
      headers: { 'User-Agent': 'shuichi-pool-worker/1.0' },
    });
    const latencyMs = Date.now() - started;
    return jsonResponse({
      ok: true,
      reachable: res.ok,
      status: res.status,
      latencyMs,
      testUrl,
    });
  } catch (e) {
    return jsonResponse({
      ok: true,
      reachable: false,
      status: 0,
      latencyMs: Date.now() - started,
      testUrl,
      error: e instanceof Error ? e.message : '连接失败',
    });
  }
}

async function handleAdminUpsertConfig(request: Request, env: Env): Promise<Response> {
  const body = await readJsonBody<{ key?: unknown; value?: unknown }>(request, 4096);
  const key = clampString(body?.key, 64);
  const value = clampString(body?.value, 512);
  if (!key || !/^[a-zA-Z0-9_.-]+$/.test(key)) {
    return errorResponse(400, 'INVALID_KEY', 'Invalid config key');
  }
  const nowIso = new Date().toISOString();
  await env.DB.prepare(
    `INSERT INTO remote_config (key, value, updated_at)
     VALUES (?1, ?2, ?3)
     ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at`,
  )
    .bind(key, value, nowIso)
    .run();
  return jsonResponse({ ok: true, key, value });
}

function htmlResponse(html: string): Response {
  return new Response(html, {
    status: 200,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
    },
  });
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, '') || '/';

    try {
      // Web landing & built-in admin dashboard
      if (request.method === 'GET' && path === '/') {
        return htmlResponse(renderLandingHtml(env.GITHUB_REPO ?? 'Yyyy-tag/pool'));
      }
      if (request.method === 'GET' && path === '/admin') {
        return htmlResponse(renderAdminHtml(env.GITHUB_REPO ?? 'Yyyy-tag/pool'));
      }

      // Public API routes
      if (request.method === 'GET' && path === '/api/v1/health') {
        return await handleHealth(env);
      }
      if (request.method === 'GET' && path === '/api/v1/bootstrap') {
        return await handleBootstrap(request, env);
      }
      if (request.method === 'POST' && path === '/api/v1/ping') {
        return await handlePing(request, env);
      }
      if (request.method === 'POST' && path === '/api/v1/feedback') {
        return await handleFeedback(request, env, ctx);
      }
      if (request.method === 'GET' && path === '/api/v1/stats/public') {
        return await handlePublicStats(env);
      }

      // Admin login (public endpoint with strict rate-limiting)
      if (request.method === 'POST' && path === '/api/v1/admin/login') {
        return await handleAdminLogin(request, env);
      }

      // Admin API routes
      if (path.startsWith('/api/v1/admin/')) {
        if (!(await isAuthorizedAdminAsync(request, env))) {
          return errorResponse(401, 'UNAUTHORIZED', '登录状态已失效，请重新登录');
        }
        if (request.method === 'GET' && path === '/api/v1/admin/auth-status') {
          return await handleAdminAuthStatus(env);
        }
        if (request.method === 'POST' && path === '/api/v1/admin/password') {
          return await handleAdminSetPassword(request, env);
        }
        if (request.method === 'POST' && path === '/api/v1/admin/check-mirror') {
          return await handleAdminCheckMirror(request, env);
        }
        if (request.method === 'GET' && path === '/api/v1/admin/stats') {
          return await handleAdminStats(request, env);
        }
        const delDevMatch = path.match(/^\/api\/v1\/admin\/devices\/([A-Za-z0-9_-]{12,64})$/);
        if (request.method === 'DELETE' && delDevMatch) {
          return await handleAdminDeleteDevice(delDevMatch[1], env);
        }
        if (request.method === 'GET' && path === '/api/v1/admin/github-latest') {
          const mirrorPrefix = await getEffectiveMirrorPrefix(env);
          const release = await fetchLatestGitHubRelease(env, mirrorPrefix);
          return jsonResponse({ ok: true, release, mirrorPrefix });
        }
        if (request.method === 'GET' && path === '/api/v1/admin/feedbacks') {
          return await handleAdminListFeedbacks(request, env);
        }
        const patchMatch = path.match(/^\/api\/v1\/admin\/feedbacks\/(\d+)$/);
        if (request.method === 'PATCH' && patchMatch) {
          return await handleAdminPatchFeedback(Number.parseInt(patchMatch[1], 10), request, env);
        }
        if (request.method === 'GET' && path === '/api/v1/admin/releases') {
          return await handleAdminListReleases(env);
        }
        if (request.method === 'POST' && path === '/api/v1/admin/releases') {
          return await handleAdminUpsertRelease(request, env);
        }
        if (request.method === 'GET' && path === '/api/v1/admin/announcements') {
          return await handleAdminListAnnouncements(env);
        }
        if (request.method === 'POST' && path === '/api/v1/admin/announcements') {
          return await handleAdminUpsertAnnouncement(request, env);
        }
        if (request.method === 'GET' && path === '/api/v1/admin/config') {
          return await handleAdminListConfig(env);
        }
        if (request.method === 'PUT' && path === '/api/v1/admin/config') {
          return await handleAdminUpsertConfig(request, env);
        }
      }

      return errorResponse(404, 'NOT_FOUND', `Route not found: ${request.method} ${path}`);
    } catch (err) {
      const detail = err instanceof Error ? err.message : 'Internal server error';
      console.error(
        JSON.stringify({
          event: 'request_error',
          method: request.method,
          path,
          error: detail,
        }),
      );
      return errorResponse(500, 'INTERNAL_ERROR', detail);
    }
  },

  async scheduled(_controller: ScheduledController, env: Env, _ctx: ExecutionContext): Promise<void> {
    // Prune rate-limit windows older than 24 hours so D1 storage stays minimal.
    const cutoff = Math.floor(Date.now() / 1000) - 86400;
    const res = await env.DB.prepare('DELETE FROM rate_limits WHERE window_start < ?1')
      .bind(cutoff)
      .run();
    console.log(
      JSON.stringify({
        event: 'cron_prune_rate_limits',
        cutoff,
        changes: res.meta?.changes ?? 0,
      }),
    );
  },
} satisfies ExportedHandler<Env>;
