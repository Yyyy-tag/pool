export function renderLandingHtml(repo: string): string {
  const safeRepo = repo.replace(/[^a-zA-Z0-9_.-/]/g, '');
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>水池 (Pool) 云端服务</title>
  <style>
    *{box-sizing:border-box}
    body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;background:#F4F7FB;color:#111827;display:flex;min-height:100vh;align-items:center;justify-content:center;padding:20px}
    .card{background:#fff;border:1px solid #E5EAF2;border-radius:20px;max-width:440px;width:100%;padding:28px;box-shadow:0 8px 24px rgba(15,23,42,.04)}
    .head{display:flex;align-items:center;gap:12px;margin-bottom:14px}
    .badge{width:42px;height:42px;border-radius:12px;background:#1565C0;color:#fff;display:grid;place-items:center;font-weight:900;font-size:20px}
    h1{margin:0;font-size:20px;font-weight:800}
    .sub{margin:2px 0 0;font-size:13px;color:#64748B}
    .status{display:inline-flex;align-items:center;gap:6px;background:#ECFDF5;color:#047857;font-size:12px;font-weight:700;padding:4px 10px;border-radius:999px;margin:8px 0 18px}
    .dot{width:7px;height:7px;border-radius:50%;background:#10B981}
    .btns{display:grid;gap:10px}
    a.btn{display:block;text-align:center;text-decoration:none;padding:11px 16px;border-radius:12px;font-weight:700;font-size:14px}
    a.primary{background:#1565C0;color:#fff}
    a.ghost{background:#F1F5F9;color:#1E293B}
    .meta{margin-top:16px;font-size:12px;color:#94A3B8;display:flex;justify-content:space-between}
  </style>
</head>
<body>
  <div class="card">
    <div class="head">
      <div class="badge">池</div>
      <div>
        <h1>水池 (Pool) API</h1>
        <p class="sub">河北水利电力学院校园 App 轻量云服务</p>
      </div>
    </div>
    <div class="status"><span class="dot"></span>Cloudflare Worker + D1 运行中</div>
    <div class="btns">
      <a class="btn primary" href="/admin">进入后台管理看板</a>
      <a class="btn ghost" href="/api/v1/health">查看服务健康状态 (JSON)</a>
      <a class="btn ghost" href="https://github.com/${safeRepo}/releases" target="_blank" rel="noopener">GitHub Releases 下载页</a>
    </div>
    <div class="meta"><span>零隐私托管架构</span><span>${safeRepo}</span></div>
  </div>
</body>
</html>`;
}

export function renderAdminHtml(repo: string): string {
  const safeRepo = repo.replace(/[^a-zA-Z0-9_.-/]/g, '');
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>水池 (Pool) 后台管理看板</title>
  <style>
    :root{--bg:#F4F7FB;--card:#FFFFFF;--border:#E5EAF2;--text:#0F172A;--muted:#64748B;--primary:#1565C0;--primary-soft:#E8F1FC;--warn:#D97706;--warn-soft:#FEF3C7;--ok:#059669;--ok-soft:#D1FAE5;--err:#DC2626;--err-soft:#FEE2E2}
    *{box-sizing:border-box}
    body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;background:var(--bg);color:var(--text);font-size:14px;line-height:1.5}
    .topbar{position:sticky;top:0;z-index:20;background:rgba(255,255,255,.92);backdrop-filter:blur(10px);border-bottom:1px solid var(--border);padding:10px 18px;display:flex;align-items:center;justify-content:space-between;gap:12px}
    .brand{display:flex;align-items:center;gap:10px;font-weight:800;font-size:16px}
    .logo{width:30px;height:30px;border-radius:9px;background:var(--primary);color:#fff;display:grid;place-items:center;font-weight:900}
    .wrap{max-width:1040px;margin:0 auto;padding:18px}
    .card{background:var(--card);border:1px solid var(--border);border-radius:16px;padding:18px;margin-bottom:16px}
    .login-box{max-width:420px;margin:64px auto}
    h2{margin:0 0 12px;font-size:16px;font-weight:800}
    h3{margin:0 0 10px;font-size:14px;font-weight:700;color:#334155}
    .muted{color:var(--muted);font-size:12.5px}
    .tabs{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:16px}
    .tab{border:1px solid var(--border);background:#fff;color:#334155;padding:8px 14px;border-radius:10px;font-weight:700;cursor:pointer;font-size:13px}
    .tab.active{background:var(--primary);border-color:var(--primary);color:#fff}
    .grid-kpi{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px;margin-bottom:16px}
    @media (max-width:640px){.grid-kpi{grid-template-columns:repeat(2,minmax(0,1fr))}}
    .nowrap{white-space:nowrap}
    .kpi{background:#fff;border:1px solid var(--border);border-radius:14px;padding:14px}
    .kpi .label{font-size:12px;color:var(--muted)}
    .kpi .val{font-size:26px;font-weight:900;margin-top:4px;color:var(--text)}
    .grid-2{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:16px}
    label{display:block;font-size:12.5px;font-weight:700;color:#334155;margin:10px 0 4px}
    input,textarea,select{width:100%;padding:9px 11px;border:1px solid #CBD5E1;border-radius:10px;font-size:13.5px;font-family:inherit;background:#fff;color:var(--text)}
    input:focus,textarea:focus,select:focus{outline:none;border-color:var(--primary);box-shadow:0 0 0 3px rgba(21,101,192,.12)}
    textarea{min-height:84px;resize:vertical}
    .row{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
    .row > *{flex:1}
    .check-row{display:flex;align-items:center;gap:8px;margin-top:10px;font-size:13px;font-weight:600}
    .check-row input{width:auto}
    button{border:none;border-radius:10px;padding:9px 14px;font-weight:700;font-size:13px;cursor:pointer;font-family:inherit}
    .btn-primary{background:var(--primary);color:#fff}
    .btn-primary:hover{opacity:.92}
    .btn-soft{background:var(--primary-soft);color:var(--primary)}
    .btn-ghost{background:#F1F5F9;color:#334155}
    .btn-ok{background:var(--ok-soft);color:var(--ok)}
    .btn-warn{background:var(--warn-soft);color:var(--warn)}
    .btn-err{background:var(--err-soft);color:var(--err)}
    .btn-sm{padding:5px 10px;font-size:12px;border-radius:8px}
    .bar-item{margin-bottom:9px}
    .bar-head{display:flex;justify-content:space-between;font-size:12.5px;margin-bottom:3px}
    .bar-track{height:8px;border-radius:999px;background:#EEF2F7;overflow:hidden}
    .bar-fill{height:100%;background:var(--primary);border-radius:999px}
    .chart{display:flex;align-items:flex-end;gap:4px;height:120px;padding-top:12px;border-bottom:1px solid var(--border);overflow-x:auto}
    .chart-col{flex:1;min-width:14px;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;height:100%}
    .chart-bar{width:100%;max-width:22px;background:var(--primary);border-radius:4px 4px 0 0;min-height:2px}
    .chart-lbl{font-size:10px;color:var(--muted);margin-top:4px;white-space:nowrap}
    .item{border:1px solid var(--border);border-radius:12px;padding:12px 14px;margin-bottom:10px;background:#FCFDFE}
    .pill{display:inline-block;padding:2px 8px;border-radius:999px;font-size:11.5px;font-weight:700;margin-right:6px}
    .pill-blue{background:var(--primary-soft);color:var(--primary)}
    .pill-ok{background:var(--ok-soft);color:var(--ok)}
    .pill-warn{background:var(--warn-soft);color:var(--warn)}
    .pill-err{background:var(--err-soft);color:var(--err)}
    .pill-gray{background:#E2E8F0;color:#475569}
    pre{background:#0F172A;color:#E2E8F0;padding:10px;border-radius:10px;font-size:11.5px;overflow-x:auto;white-space:pre-wrap;word-break:break-all;margin:8px 0 0}
    .toast{position:fixed;bottom:20px;left:50%;transform:translateX(-50%);background:#0F172A;color:#fff;padding:10px 16px;border-radius:10px;font-size:13px;font-weight:600;display:none;z-index:50;box-shadow:0 8px 20px rgba(0,0,0,.2)}
    .hidden{display:none!important}
  </style>
</head>
<body>
  <div class="topbar">
    <div class="brand"><div class="logo">池</div><span>水池 (Pool) 后台看板</span></div>
    <div class="row" style="flex:0 0 auto;flex-wrap:nowrap">
      <a class="nowrap" href="https://github.com/${safeRepo}/releases" target="_blank" rel="noopener" style="text-decoration:none;color:var(--primary);font-weight:700;font-size:13px">GitHub Releases</a>
      <button id="btnRefresh" class="btn-soft btn-sm nowrap hidden" onclick="refreshAll()">刷新</button>
      <button id="btnLogout" class="btn-ghost btn-sm nowrap hidden" onclick="logout()">退出</button>
    </div>
  </div>

  <div class="wrap">
    <!-- Login View -->
    <div id="loginView" class="card login-box">
      <h2>管理员登录</h2>
      <p class="muted">请输入 Cloudflare Worker Secret 中配置的 <code>ADMIN_TOKEN</code>。令牌仅保存在当前浏览器本地，不会上传第三方。</p>
      <label for="tokenInput">ADMIN_TOKEN</label>
      <input id="tokenInput" type="password" placeholder="pool_adm_..." onkeydown="if(event.key==='Enter')doLogin()" />
      <div style="margin-top:14px">
        <button class="btn-primary" style="width:100%" onclick="doLogin()">进入看板</button>
      </div>
      <p id="loginErr" class="muted" style="color:var(--err);margin-top:10px"></p>
    </div>

    <!-- Main Dashboard -->
    <div id="appView" class="hidden">
      <div class="tabs">
        <button class="tab active" data-tab="stats" onclick="switchTab('stats')">数据概览</button>
        <button class="tab" data-tab="releases" onclick="switchTab('releases')">版本推送</button>
        <button class="tab" data-tab="announcements" onclick="switchTab('announcements')">校园公告</button>
        <button class="tab" data-tab="feedbacks" onclick="switchTab('feedbacks')">用户反馈</button>
        <button class="tab" data-tab="config" onclick="switchTab('config')">热配置</button>
      </div>

      <!-- TAB 1: Stats -->
      <section id="tab-stats">
        <div class="grid-kpi" id="kpiGrid"></div>
        <div class="card">
          <h2>近 30 天日活趋势 (DAU · 北京时间)</h2>
          <div id="trendChart" class="chart"></div>
        </div>
        <div class="grid-2">
          <div class="card">
            <h2>版本分布</h2>
            <div id="versionBars"></div>
          </div>
          <div class="card">
            <h2>平台分布</h2>
            <div id="platformBars"></div>
          </div>
        </div>
      </section>

      <!-- TAB 2: Releases -->
      <section id="tab-releases" class="hidden">
        <div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:8px">
            <h2 style="margin:0">APK 国内下载镜像（自动生效）</h2>
            <button class="btn-soft btn-sm" onclick="previewBootstrap()">预览 App 实时下发结果</button>
          </div>
          <p class="muted" style="margin-top:0">无需进入 Cloudflare 后台：点选即可切换全校同学下载 GitHub APK 时自动拼接的国内加速前缀（留空则直连 GitHub）。</p>
          <div class="row" style="margin-bottom:10px">
            <input id="mirrorPrefixInput" placeholder="https://ghfast.top/" />
            <button class="btn-primary nowrap" style="flex:0 0 auto" onclick="saveMirrorPrefix()">保存镜像前缀</button>
          </div>
          <div style="display:flex;gap:8px;flex-wrap:wrap">
            <button class="btn-soft btn-sm" onclick="setMirrorPreset('https://ghfast.top/')">ghfast.top（推荐）</button>
            <button class="btn-soft btn-sm" onclick="setMirrorPreset('https://gh-proxy.com/')">gh-proxy.com（备用）</button>
            <button class="btn-ghost btn-sm" onclick="setMirrorPreset('')">关闭镜像（直连 GitHub）</button>
          </div>
          <pre id="bootstrapPreview" class="hidden"></pre>
        </div>

        <div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:8px">
            <h2 style="margin:0">推送 / 覆盖新版本</h2>
            <button class="btn-soft btn-sm" onclick="prefillFromGitHub()">从 GitHub 最新 Release 自动填充</button>
          </div>
          <p class="muted" style="margin-top:0">若此表无启用记录，App 会自动使用 GitHub Releases 最新版本；在此发布一条启用记录后，可立即推送更新、配置国内加速镜像或开启强制更新。</p>
          <div class="row">
            <div><label>版本号 *</label><input id="relVer" placeholder="例如 2.1.18" /></div>
            <div><label>Build 号 (pubspec +后面的数字)</label><input id="relBuild" type="number" placeholder="例如 25" /></div>
            <div><label>最低支持 Build (低于则强更)</label><input id="relMinBuild" type="number" value="0" /></div>
          </div>
          <label>APK 下载直链 (https://) *</label>
          <input id="relDownload" placeholder="https://github.com/${safeRepo}/releases/download/v2.1.18/shuichi-v2.1.18.apk" />
          <label>国内镜像加速链接（选填，客户端优先使用）</label>
          <input id="relMirror" placeholder="https://dl.yourdomain.com/shuichi-v2.1.18.apk" />
          <label>更新日志（支持多行）</label>
          <textarea id="relNotes" placeholder="- 修复已知问题&#10;- 优化课表与空教室体验"></textarea>
          <div class="row">
            <label class="check-row"><input id="relForce" type="checkbox" />强制更新（不可跳过）</label>
            <label class="check-row"><input id="relActive" type="checkbox" checked />立即生效</label>
          </div>
          <div style="margin-top:14px">
            <button class="btn-primary" onclick="saveRelease()">发布 / 更新版本</button>
          </div>
        </div>
        <div class="card">
          <h2>已登记版本列表</h2>
          <div id="releasesList"></div>
        </div>
      </section>

      <!-- TAB 3: Announcements -->
      <section id="tab-announcements" class="hidden">
        <div class="card">
          <h2>发布 / 编辑校园公告</h2>
          <p class="muted" style="margin-top:0">生效中的最新一条公告将轻量展示在 App 右上角「池」水池中心顶部（无公告时不占位）。</p>
          <div class="row">
            <div><label>公告 ID（留空自动生成，同 ID 则覆盖更新）</label><input id="annId" placeholder="例如 jwxt-maint-202612" /></div>
            <div><label>级别</label><select id="annLevel"><option value="info">普通通知 (蓝)</option><option value="warn">重要提醒 (橙)</option></select></div>
          </div>
          <label>公告标题 *</label>
          <input id="annTitle" placeholder="例如 教务系统今晚 23:00 例行维护" />
          <label>正文内容</label>
          <textarea id="annBody" placeholder="维护期间可离线查看已缓存的课表、考试和成绩。"></textarea>
          <div class="row">
            <div><label>点击跳转链接（选填）</label><input id="annLink" placeholder="https://..." /></div>
            <div><label>自动失效时间 ISO（选填，UTC）</label><input id="annEnds" placeholder="2026-12-31T16:00:00Z" /></div>
          </div>
          <label class="check-row"><input id="annActive" type="checkbox" checked />立即展示</label>
          <div style="margin-top:14px">
            <button class="btn-primary" onclick="saveAnnouncement()">保存公告</button>
          </div>
        </div>
        <div class="card">
          <h2>公告历史</h2>
          <div id="annList"></div>
        </div>
      </section>

      <!-- TAB 4: Feedbacks -->
      <section id="tab-feedbacks" class="hidden">
        <div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:12px">
            <h2 style="margin:0">应用内用户反馈</h2>
            <select id="fbFilter" style="width:auto" onchange="loadFeedbacks()">
              <option value="open">待处理</option>
              <option value="resolved">已解决</option>
              <option value="ignored">已忽略</option>
              <option value="all">全部</option>
            </select>
          </div>
          <div id="fbList"></div>
        </div>
      </section>

      <!-- TAB 5: Remote Config -->
      <section id="tab-config" class="hidden">
        <div class="card">
          <h2>全局只读热配置</h2>
          <div class="row">
            <div><label>配置键 Key *</label><input id="cfgKey" placeholder="例如 term_start_monday" /></div>
            <div><label>配置值 Value</label><input id="cfgVal" placeholder="例如 2026-08-31" /></div>
          </div>
          <div style="margin-top:14px">
            <button class="btn-primary" onclick="saveConfig()">保存配置</button>
          </div>
        </div>
        <div class="card">
          <h2>当前配置项</h2>
          <div id="cfgList"></div>
        </div>
      </section>
    </div>
  </div>

  <div id="toast" class="toast"></div>

  <script>
    const TOKEN_KEY = 'shuichi_pool_admin_token';
    let token = localStorage.getItem(TOKEN_KEY) || '';
    let cachedReleases = [];
    let cachedAnns = [];

    function esc(s) {
      return String(s ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
    }
    function toast(msg) {
      const el = document.getElementById('toast');
      el.textContent = msg;
      el.style.display = 'block';
      clearTimeout(window._t);
      window._t = setTimeout(() => el.style.display = 'none', 2600);
    }
    async function api(path, opts = {}) {
      const res = await fetch(path, {
        ...opts,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + token,
          ...(opts.headers || {}),
        },
      });
      const data = await res.json().catch(() => ({}));
      if (res.status === 401) {
        logout();
        throw new Error('令牌无效或已失效，请重新登录');
      }
      if (!res.ok || data.ok === false) {
        throw new Error(data?.error?.message || ('请求失败 (' + res.status + ')'));
      }
      return data;
    }

    async function doLogin() {
      const val = document.getElementById('tokenInput').value.trim();
      const errEl = document.getElementById('loginErr');
      errEl.textContent = '';
      if (!val) { errEl.textContent = '请输入 ADMIN_TOKEN'; return; }
      token = val;
      try {
        await api('/api/v1/admin/stats?days=30');
        localStorage.setItem(TOKEN_KEY, token);
        showApp();
      } catch (e) {
        token = '';
        errEl.textContent = e.message;
      }
    }

    function logout() {
      token = '';
      localStorage.removeItem(TOKEN_KEY);
      document.getElementById('appView').classList.add('hidden');
      document.getElementById('btnRefresh').classList.add('hidden');
      document.getElementById('btnLogout').classList.add('hidden');
      document.getElementById('loginView').classList.remove('hidden');
    }

    function showApp() {
      document.getElementById('loginView').classList.add('hidden');
      document.getElementById('appView').classList.remove('hidden');
      document.getElementById('btnRefresh').classList.remove('hidden');
      document.getElementById('btnLogout').classList.remove('hidden');
      refreshAll();
    }

    function switchTab(name) {
      document.querySelectorAll('.tab').forEach(b => b.classList.toggle('active', b.dataset.tab === name));
      ['stats','releases','announcements','feedbacks','config'].forEach(t => {
        document.getElementById('tab-' + t).classList.toggle('hidden', t !== name);
      });
    }

    async function refreshAll() {
      try {
        await Promise.all([loadStats(), loadReleases(), loadAnnouncements(), loadFeedbacks(), loadConfig()]);
      } catch (e) {
        toast(e.message);
      }
    }

    async function loadStats() {
      const d = await api('/api/v1/admin/stats?days=30');
      const s = d.summary || {};
      const kpis = [
        ['累计装机', s.totalInstalls ?? 0],
        ['今日 DAU', s.todayDau ?? 0],
        ['昨日 DAU', s.yesterdayDau ?? 0],
        ['近 7 日 WAU', s.wau ?? 0],
        ['近 30 日 MAU', s.mau ?? 0],
        ['待处理反馈', s.openFeedbacks ?? 0],
      ];
      document.getElementById('kpiGrid').innerHTML = kpis.map(([l, v]) =>
        '<div class="kpi"><div class="label">' + esc(l) + '</div><div class="val">' + esc(v) + '</div></div>'
      ).join('');

      const trend = d.dailyTrend || [];
      const maxDau = Math.max(1, ...trend.map(x => x.dau || 0));
      document.getElementById('trendChart').innerHTML = trend.length
        ? trend.map(x => {
            const h = Math.max(4, Math.round(((x.dau || 0) / maxDau) * 86));
            return '<div class="chart-col" title="' + esc(x.day) + ': ' + esc(x.dau) + '"><div class="chart-bar" style="height:' + h + 'px"></div><div class="chart-lbl">' + esc(x.day.slice(5)) + '</div></div>';
          }).join('')
        : '<div class="muted" style="padding:20px 0">暂无活跃记录（App 接入后每日自动上报）</div>';

      renderBars('versionBars', d.versions || [], 'version');
      renderBars('platformBars', d.platforms || [], 'platform');
    }

    function renderBars(elId, rows, key) {
      const el = document.getElementById(elId);
      if (!rows.length) { el.innerHTML = '<div class="muted">暂无数据</div>'; return; }
      const total = rows.reduce((a, b) => a + (b.count || 0), 0) || 1;
      el.innerHTML = rows.map(r => {
        const pct = Math.round(((r.count || 0) / total) * 100);
        return '<div class="bar-item"><div class="bar-head"><span>' + esc(r[key] || 'unknown') + '</span><span>' + esc(r.count) + ' (' + pct + '%)</span></div><div class="bar-track"><div class="bar-fill" style="width:' + pct + '%"></div></div></div>';
      }).join('');
    }

    async function prefillFromGitHub() {
      try {
        const d = await api('/api/v1/admin/github-latest');
        const r = d.release;
        if (!r) { toast('GitHub 暂未发布任何 Release'); return; }
        document.getElementById('relVer').value = r.version || '';
        document.getElementById('relDownload').value = r.downloadUrl || '';
        document.getElementById('relMirror').value = r.mirrorUrl || '';
        document.getElementById('relNotes').value = r.notes || '';
        toast('已自动填充 GitHub v' + r.version);
      } catch (e) { toast(e.message); }
    }

    async function loadReleases() {
      const d = await api('/api/v1/admin/releases');
      cachedReleases = d.items || [];
      const el = document.getElementById('releasesList');
      if (!cachedReleases.length) {
        el.innerHTML = '<div class="muted">尚未在 D1 手动登记版本（客户端当前自动同步 GitHub Releases 最新版本）</div>';
        return;
      }
      el.innerHTML = cachedReleases.map((r, idx) =>
        '<div class="item">' +
          '<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
            '<div><strong>v' + esc(r.version) + '</strong> <span class="muted">build ' + esc(r.build_number) + '</span> ' +
              (r.is_active ? '<span class="pill pill-ok">生效中</span>' : '<span class="pill pill-gray">已停用</span>') +
              (r.force_update ? '<span class="pill pill-err">强制更新</span>' : '') +
            '</div>' +
            '<div style="display:flex;gap:6px">' +
              '<button class="btn-soft btn-sm" onclick="editRelease(' + idx + ')">编辑</button>' +
              '<button class="btn-ghost btn-sm" onclick="toggleRelease(' + idx + ')">' + (r.is_active ? '停用' : '启用') + '</button>' +
            '</div>' +
          '</div>' +
          '<div class="muted" style="margin-top:6px;word-break:break-all">直链：' + esc(r.download_url) + (r.mirror_url ? '<br/>镜像：' + esc(r.mirror_url) : '') + '</div>' +
          (r.notes ? '<div style="margin-top:6px;white-space:pre-wrap;font-size:13px">' + esc(r.notes) + '</div>' : '') +
        '</div>'
      ).join('');
    }

    function editRelease(idx) {
      const r = cachedReleases[idx];
      if (!r) return;
      document.getElementById('relVer').value = r.version || '';
      document.getElementById('relBuild').value = r.build_number || 0;
      document.getElementById('relMinBuild').value = r.min_supported_build || 0;
      document.getElementById('relDownload').value = r.download_url || '';
      document.getElementById('relMirror').value = r.mirror_url || '';
      document.getElementById('relNotes').value = r.notes || '';
      document.getElementById('relForce').checked = !!r.force_update;
      document.getElementById('relActive').checked = !!r.is_active;
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }

    async function toggleRelease(idx) {
      const r = cachedReleases[idx];
      if (!r) return;
      try {
        await api('/api/v1/admin/releases', {
          method: 'POST',
          body: JSON.stringify({
            version: r.version,
            buildNumber: r.build_number,
            notes: r.notes,
            downloadUrl: r.download_url,
            mirrorUrl: r.mirror_url,
            minSupportedBuild: r.min_supported_build,
            forceUpdate: !!r.force_update,
            isActive: !r.is_active,
          }),
        });
        toast(r.is_active ? '已停用 v' + r.version : '已启用 v' + r.version);
        await loadReleases();
      } catch (e) { toast(e.message); }
    }

    async function saveRelease() {
      try {
        await api('/api/v1/admin/releases', {
          method: 'POST',
          body: JSON.stringify({
            version: document.getElementById('relVer').value.trim(),
            buildNumber: Number(document.getElementById('relBuild').value || 0),
            minSupportedBuild: Number(document.getElementById('relMinBuild').value || 0),
            downloadUrl: document.getElementById('relDownload').value.trim(),
            mirrorUrl: document.getElementById('relMirror').value.trim(),
            notes: document.getElementById('relNotes').value.trim(),
            forceUpdate: document.getElementById('relForce').checked,
            isActive: document.getElementById('relActive').checked,
          }),
        });
        toast('版本信息已发布');
        await loadReleases();
      } catch (e) { toast(e.message); }
    }

    async function loadAnnouncements() {
      const d = await api('/api/v1/admin/announcements');
      cachedAnns = d.items || [];
      const el = document.getElementById('annList');
      if (!cachedAnns.length) { el.innerHTML = '<div class="muted">暂无公告</div>'; return; }
      el.innerHTML = cachedAnns.map((a, idx) =>
        '<div class="item">' +
          '<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
            '<div>' +
              (a.is_active ? '<span class="pill pill-ok">展示中</span>' : '<span class="pill pill-gray">已下线</span>') +
              (a.level === 'warn' ? '<span class="pill pill-warn">提醒</span>' : '<span class="pill pill-blue">通知</span>') +
              '<strong>' + esc(a.title) + '</strong> <span class="muted">(' + esc(a.id) + ')</span>' +
            '</div>' +
            '<div style="display:flex;gap:6px">' +
              '<button class="btn-soft btn-sm" onclick="editAnn(' + idx + ')">编辑</button>' +
              '<button class="btn-ghost btn-sm" onclick="toggleAnn(' + idx + ')">' + (a.is_active ? '下线' : '上线') + '</button>' +
            '</div>' +
          '</div>' +
          (a.body ? '<div style="margin-top:6px;font-size:13px">' + esc(a.body) + '</div>' : '') +
        '</div>'
      ).join('');
    }

    function editAnn(idx) {
      const a = cachedAnns[idx];
      if (!a) return;
      document.getElementById('annId').value = a.id || '';
      document.getElementById('annLevel').value = a.level === 'warn' ? 'warn' : 'info';
      document.getElementById('annTitle').value = a.title || '';
      document.getElementById('annBody').value = a.body || '';
      document.getElementById('annLink').value = a.link_url || '';
      document.getElementById('annEnds').value = a.ends_at || '';
      document.getElementById('annActive').checked = !!a.is_active;
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }

    async function toggleAnn(idx) {
      const a = cachedAnns[idx];
      if (!a) return;
      try {
        await api('/api/v1/admin/announcements', {
          method: 'POST',
          body: JSON.stringify({
            id: a.id, title: a.title, body: a.body, level: a.level,
            linkUrl: a.link_url, endsAt: a.ends_at, isActive: !a.is_active,
          }),
        });
        toast(a.is_active ? '公告已下线' : '公告已上线');
        await loadAnnouncements();
      } catch (e) { toast(e.message); }
    }

    async function saveAnnouncement() {
      try {
        await api('/api/v1/admin/announcements', {
          method: 'POST',
          body: JSON.stringify({
            id: document.getElementById('annId').value.trim(),
            level: document.getElementById('annLevel').value,
            title: document.getElementById('annTitle').value.trim(),
            body: document.getElementById('annBody').value.trim(),
            linkUrl: document.getElementById('annLink').value.trim(),
            endsAt: document.getElementById('annEnds').value.trim(),
            isActive: document.getElementById('annActive').checked,
          }),
        });
        toast('公告已保存');
        await loadAnnouncements();
      } catch (e) { toast(e.message); }
    }

    async function loadFeedbacks() {
      const status = document.getElementById('fbFilter').value;
      const d = await api('/api/v1/admin/feedbacks?status=' + encodeURIComponent(status) + '&limit=80');
      const items = d.items || [];
      const el = document.getElementById('fbList');
      if (!items.length) { el.innerHTML = '<div class="muted">当前筛选下暂无反馈</div>'; return; }
      const catMap = { bug: '问题反馈', feature: '功能建议', adapt: '页面适配', other: '其他' };
      el.innerHTML = items.map(f =>
        '<div class="item">' +
          '<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
            '<div>' +
              '<span class="pill pill-blue">#' + esc(f.id) + ' ' + esc(catMap[f.category] || f.category) + '</span>' +
              '<span class="muted">v' + esc(f.app_version || '?') + '+' + esc(f.build_number || 0) + ' · ' + esc(f.platform) + ' · ' + esc((f.created_at || '').slice(0,19).replace('T',' ')) + '</span>' +
            '</div>' +
            '<div style="display:flex;gap:6px">' +
              (f.status !== 'resolved' ? '<button class="btn-ok btn-sm" onclick="patchFb(' + f.id + ',\\'resolved\\')">已解决</button>' : '') +
              (f.status !== 'ignored' ? '<button class="btn-ghost btn-sm" onclick="patchFb(' + f.id + ',\\'ignored\\')">忽略</button>' : '') +
              (f.status !== 'open' ? '<button class="btn-warn btn-sm" onclick="patchFb(' + f.id + ',\\'open\\')">重开</button>' : '') +
            '</div>' +
          '</div>' +
          '<div style="margin-top:8px;white-space:pre-wrap">' + esc(f.content) + '</div>' +
          (f.contact ? '<div class="muted" style="margin-top:6px">联系方式：' + esc(f.contact) + '</div>' : '') +
          (f.github_issue_url ? '<div style="margin-top:4px"><a href="' + esc(f.github_issue_url) + '" target="_blank" rel="noopener" style="font-size:12.5px;color:var(--primary)">查看关联 GitHub Issue</a></div>' : '') +
          (f.diagnostics ? '<details style="margin-top:8px"><summary class="muted" style="cursor:pointer">展开脱敏诊断日志</summary><pre>' + esc(f.diagnostics) + '</pre></details>' : '') +
        '</div>'
      ).join('');
    }

    async function patchFb(id, status) {
      try {
        await api('/api/v1/admin/feedbacks/' + id, { method: 'PATCH', body: JSON.stringify({ status }) });
        toast('已更新反馈 #' + id);
        await Promise.all([loadFeedbacks(), loadStats()]);
      } catch (e) { toast(e.message); }
    }

    async function previewBootstrap() {
      try {
        const res = await fetch('/api/v1/bootstrap?version=2.1.17&build=24&platform=android');
        const data = await res.json();
        const pre = document.getElementById('bootstrapPreview');
        pre.textContent = JSON.stringify(data, null, 2);
        pre.classList.remove('hidden');
        toast('已拉取 App 当前实时下发内容');
      } catch (e) { toast(e.message); }
    }

    function setMirrorPreset(val) {
      document.getElementById('mirrorPrefixInput').value = val;
      saveMirrorPrefix();
    }

    async function saveMirrorPrefix() {
      const val = document.getElementById('mirrorPrefixInput').value.trim();
      try {
        await api('/api/v1/admin/config', {
          method: 'PUT',
          body: JSON.stringify({ key: 'download_mirror_prefix', value: val }),
        });
        toast(val ? '已切换镜像前缀为 ' + val : '已切换为直连 GitHub');
        await loadConfig();
      } catch (e) { toast(e.message); }
    }

    async function loadConfig() {
      const d = await api('/api/v1/admin/config');
      const items = d.items || [];
      const mirrorRow = items.find(c => c.key === 'download_mirror_prefix');
      const mirrorInput = document.getElementById('mirrorPrefixInput');
      if (mirrorInput) {
        mirrorInput.value = mirrorRow ? mirrorRow.value : 'https://ghfast.top/';
      }
      const el = document.getElementById('cfgList');
      if (!items.length) { el.innerHTML = '<div class="muted">暂无热配置项</div>'; return; }
      el.innerHTML = items.map(c =>
        '<div class="item" style="display:flex;justify-content:space-between;align-items:center;gap:10px">' +
          '<div><strong>' + esc(c.key) + '</strong> = <code>' + esc(c.value) + '</code></div>' +
          '<span class="muted">' + esc((c.updated_at || '').slice(0,19).replace('T',' ')) + '</span>' +
        '</div>'
      ).join('');
    }

    async function saveConfig() {
      try {
        await api('/api/v1/admin/config', {
          method: 'PUT',
          body: JSON.stringify({
            key: document.getElementById('cfgKey').value.trim(),
            value: document.getElementById('cfgVal').value.trim(),
          }),
        });
        toast('热配置已保存');
        await loadConfig();
      } catch (e) { toast(e.message); }
    }

    if (token) {
      api('/api/v1/admin/stats?days=30').then(() => showApp()).catch(() => logout());
    }
  </script>
</body>
</html>`;
}
