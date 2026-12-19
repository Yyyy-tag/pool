export function renderLandingHtml(repo: string): string {
  const safeRepo = repo.replace(/[^a-zA-Z0-9_./-]/g, '');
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
        <h1>水池 (Pool) 云端中心</h1>
        <p class="sub">河北水利电力学院校园 App 轻量云服务</p>
      </div>
    </div>
    <div class="status"><span class="dot"></span>服务运行正常 · 零隐私托管</div>
    <div class="btns">
      <a class="btn primary" href="/admin">进入后台管理看板</a>
      <a class="btn ghost" href="https://github.com/${safeRepo}/releases/latest" target="_blank" rel="noopener">下载最新版安装包 (GitHub)</a>
      <a class="btn ghost" href="https://github.com/${safeRepo}" target="_blank" rel="noopener">访问开源项目主页</a>
    </div>
    <div class="meta"><span>水池 · HBWE</span><span>${safeRepo}</span></div>
  </div>
</body>
</html>`;
}

export function renderAdminHtml(repo: string): string {
  const safeRepo = repo.replace(/[^a-zA-Z0-9_./-]/g, '');
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>水池 (Pool) 管理看板</title>
  <style>
    :root{
      --bg:#F4F7FB;--card:#FFFFFF;--border:#E5EAF2;--text:#0F172A;--muted:#64748B;
      --primary:#1565C0;--primary-soft:#E8F1FC;--warn:#D97706;--warn-soft:#FEF3C7;
      --ok:#059669;--ok-soft:#D1FAE5;--err:#DC2626;--err-soft:#FEE2E2;
      --hm0:#EEF2F7;--hm1:#BFDBFE;--hm2:#60A5FA;--hm3:#2563EB;--hm4:#1E3A8A;
    }
    *{box-sizing:border-box}
    body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;background:var(--bg);color:var(--text);font-size:14px;line-height:1.5}
    .topbar{position:sticky;top:0;z-index:20;background:rgba(255,255,255,.94);backdrop-filter:blur(10px);border-bottom:1px solid var(--border);padding:10px 18px;display:flex;align-items:center;justify-content:space-between;gap:12px}
    .brand{display:flex;align-items:center;gap:10px;font-weight:800;font-size:16px}
    .logo{width:30px;height:30px;border-radius:9px;background:var(--primary);color:#fff;display:grid;place-items:center;font-weight:900}
    .wrap{max-width:1060px;margin:0 auto;padding:18px}
    .card{background:var(--card);border:1px solid var(--border);border-radius:16px;padding:18px;margin-bottom:16px}
    .login-box{max-width:420px;margin:64px auto}
    h2{margin:0 0 10px;font-size:16px;font-weight:800}
    .muted{color:var(--muted);font-size:12.5px}
    .nowrap{white-space:nowrap}
    .banner{display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;padding:11px 14px;border-radius:12px;margin-bottom:14px;font-size:13px;font-weight:600}
    .banner-warn{background:var(--warn-soft);color:#92400E;border:1px solid #FDE68A}
    .status-strip{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:14px}
    .stat-chip{display:inline-flex;align-items:center;gap:6px;background:#fff;border:1px solid var(--border);border-radius:999px;padding:5px 12px;font-size:12.5px;font-weight:600;color:#334155}
    .stat-dot{width:7px;height:7px;border-radius:50%;background:var(--ok)}
    .tabs{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:16px}
    .tab{position:relative;border:1px solid var(--border);background:#fff;color:#334155;padding:8px 14px;border-radius:10px;font-weight:700;cursor:pointer;font-size:13px;display:inline-flex;align-items:center;gap:6px}
    .tab.active{background:var(--primary);border-color:var(--primary);color:#fff}
    .tab .badge-cnt{background:var(--err);color:#fff;border-radius:999px;padding:1px 6px;font-size:11px;font-weight:800;line-height:1.3}
    .grid-kpi{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px;margin-bottom:16px}
    @media (max-width:640px){.grid-kpi{grid-template-columns:repeat(2,minmax(0,1fr))}}
    .kpi{background:#fff;border:1px solid var(--border);border-radius:14px;padding:14px 16px}
    .kpi.kpi-hero{border-color:#BFDBFE;background:linear-gradient(180deg,#F8FBFF 0%,#FFFFFF 100%)}
    .kpi .label{font-size:12px;color:var(--muted);font-weight:600}
    .kpi .val{font-size:26px;font-weight:900;margin-top:4px;color:var(--text)}
    .kpi.kpi-hero .val{color:var(--primary)}
    .kpi .sub{font-size:11.5px;color:#94A3B8;margin-top:2px}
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
    .btn-sm{padding:5px 10px;font-size:12px;border-radius:8px}
    /* GitHub-style DAU Heatmap */
    .hm-wrap{overflow-x:auto;padding-bottom:6px}
    .hm-months{display:grid;grid-auto-flow:column;grid-auto-columns:15px;gap:4px;margin-left:28px;margin-bottom:4px;font-size:11px;color:var(--muted);height:16px}
    .hm-body{display:flex;align-items:flex-start;gap:6px}
    .hm-days{display:grid;grid-template-rows:repeat(7,15px);gap:4px;font-size:10.5px;color:var(--muted);width:22px;text-align:right;line-height:15px}
    .hm-grid{display:grid;grid-template-rows:repeat(7,15px);grid-auto-flow:column;grid-auto-columns:15px;gap:4px}
    .hm-cell{width:15px;height:15px;border-radius:3.5px;cursor:pointer;transition:transform .1s ease,box-shadow .1s ease}
    .hm-cell:hover,.hm-cell.selected{transform:scale(1.18);box-shadow:0 0 0 2px rgba(21,101,192,.35)}
    .hm-0{background:var(--hm0)} .hm-1{background:var(--hm1)} .hm-2{background:var(--hm2)} .hm-3{background:var(--hm3)} .hm-4{background:var(--hm4)}
    .hm-foot{display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-top:10px;font-size:12px;color:var(--muted)}
    .hm-legend{display:inline-flex;align-items:center;gap:4px}
    .hm-legend span{width:12px;height:12px;border-radius:3px;display:inline-block}
    .hm-detail{font-weight:700;color:var(--text)}
    /* Bars & mini chart */
    .bar-item{margin-bottom:9px}
    .bar-head{display:flex;justify-content:space-between;font-size:12.5px;margin-bottom:3px}
    .bar-track{height:8px;border-radius:999px;background:#EEF2F7;overflow:hidden}
    .bar-fill{height:100%;background:var(--primary);border-radius:999px}
    .bar-fill-muted{background:#94A3B8}
    .bar-fill-teal{background:#0D9488}
    .bar-sub{color:var(--muted);font-size:11.5px;margin-left:6px;font-weight:500}
    .cohort-head{display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:10px}
    .cohort-head h2{margin:0}
    .cohort-filter{max-width:220px;padding:6px 10px;font-size:12.5px}
    .scroll-box{max-height:320px;overflow-y:auto;padding-right:4px}
    .cohort-table{width:100%;border-collapse:collapse;font-size:13px}
    .cohort-table th{text-align:left;font-size:11.5px;color:var(--muted);font-weight:700;padding:7px 8px;border-bottom:1px solid var(--border);position:sticky;top:0;background:#fff}
    .cohort-table td{padding:8px;border-bottom:1px solid #F1F5F9;vertical-align:middle}
    .cohort-table tr:last-child td{border-bottom:none}
    .cohort-rank{font-weight:800;color:var(--muted);width:36px}
    .cohort-cnt{font-weight:800;color:var(--primary);text-align:right;white-space:nowrap}
    .chart{display:flex;align-items:flex-end;gap:6px;height:110px;padding-top:14px;border-bottom:1px solid var(--border);overflow-x:auto}
    .chart-col{flex:1;min-width:22px;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;height:100%}
    .chart-val{font-size:10px;color:var(--muted);margin-bottom:3px}
    .chart-bar{width:100%;max-width:26px;background:var(--primary);border-radius:5px 5px 0 0;min-height:3px}
    .chart-lbl{font-size:10.5px;color:var(--muted);margin-top:4px;white-space:nowrap}
    .item{border:1px solid var(--border);border-radius:12px;padding:12px 14px;margin-bottom:10px;background:#FCFDFE}
    .pill{display:inline-block;padding:2px 8px;border-radius:999px;font-size:11.5px;font-weight:700;margin-right:6px}
    .pill-blue{background:var(--primary-soft);color:var(--primary)}
    .pill-ok{background:var(--ok-soft);color:var(--ok)}
    .pill-warn{background:var(--warn-soft);color:var(--warn)}
    .pill-err{background:var(--err-soft);color:var(--err)}
    .pill-gray{background:#E2E8F0;color:#475569}
    .guide-box{background:#F8FAFC;border:1px dashed #CBD5E1;border-radius:12px;padding:10px 14px;margin-bottom:12px;font-size:12.5px;color:#334155}
    .sec-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:10px}
    .sec-item{background:#F8FAFC;border:1px solid var(--border);border-radius:12px;padding:10px 12px;font-size:12.5px}
    .sec-item strong{display:block;margin-bottom:2px;color:var(--text)}
    pre{background:#0F172A;color:#E2E8F0;padding:10px;border-radius:10px;font-size:11.5px;overflow-x:auto;white-space:pre-wrap;word-break:break-all;margin:8px 0 0}
    .toast{position:fixed;bottom:20px;left:50%;transform:translateX(-50%);background:#0F172A;color:#fff;padding:10px 16px;border-radius:10px;font-size:13px;font-weight:600;display:none;z-index:50;box-shadow:0 8px 20px rgba(0,0,0,.2)}
    .hidden{display:none!important}
  </style>
</head>
<body>
  <div class="topbar">
    <div class="brand"><div class="logo">池</div><span class="nowrap">水池 (Pool) 管理看板</span></div>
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
      <p class="muted">支持输入你<strong>自设的管理密码</strong>，或初始管理员令牌（登录后可在「全局设置」随时改成好记的密码，本设备免重复输入 30 天）。</p>
      <label for="tokenInput">管理密码 / 管理员令牌</label>
      <input id="tokenInput" type="password" placeholder="输入密码或 pool_adm_..." onkeydown="if(event.key==='Enter')doLogin()" />
      <div style="margin-top:14px">
        <button id="btnLogin" class="btn-primary" style="width:100%" onclick="doLogin()">登录看板</button>
      </div>
      <p id="loginErr" class="muted" style="color:var(--err);margin-top:10px"></p>
    </div>

    <!-- Main Dashboard -->
    <div id="appView" class="hidden">
      <div id="pwSuggestBanner" class="banner banner-warn hidden">
        <span>你目前仍在使用随机令牌登录，建议去设置一个好记的自定义管理密码。</span>
        <button class="btn-warn btn-sm nowrap" onclick="switchTab('settings')">去设置密码</button>
      </div>

      <div id="liveStatusStrip" class="status-strip"></div>

      <div class="tabs">
        <button class="tab active" data-tab="stats" onclick="switchTab('stats')">数据概览</button>
        <button class="tab" data-tab="releases" onclick="switchTab('releases')">版本推送</button>
        <button class="tab" data-tab="announcements" onclick="switchTab('announcements')">校园公告</button>
        <button class="tab" data-tab="feedbacks" onclick="switchTab('feedbacks')">用户反馈 <span id="fbBadge" class="badge-cnt hidden">0</span></button>
        <button class="tab" data-tab="settings" onclick="switchTab('settings')">全局设置</button>
      </div>

      <!-- TAB 1: Stats & Heatmap -->
      <section id="tab-stats">
        <div class="grid-kpi" id="kpiGrid"></div>

        <div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:8px">
            <h2 style="margin:0">近半年日活热力图（GitHub 风格 · 北京时间）</h2>
            <span class="muted" id="hmSummary">最近 26 周</span>
          </div>
          <div class="hm-wrap">
            <div id="hmMonths" class="hm-months"></div>
            <div class="hm-body">
              <div class="hm-days">
                <span>一</span><span></span><span>三</span><span></span><span>五</span><span></span><span>日</span>
              </div>
              <div id="hmGrid" class="hm-grid"></div>
            </div>
          </div>
          <div class="hm-foot">
            <span id="hmDetail" class="hm-detail">悬停或点击任意色块查看当日活跃人数</span>
            <span class="hm-legend">少 <span class="hm-0"></span><span class="hm-1"></span><span class="hm-2"></span><span class="hm-3"></span><span class="hm-4"></span> 多</span>
          </div>
        </div>

        <div class="card">
          <h2>近 14 天日活走势</h2>
          <div id="trendChart" class="chart"></div>
        </div>

        <div class="grid-2">
          <div class="card">
            <div class="cohort-head">
              <h2 id="gradeTitle">用户年级分布</h2>
              <span class="muted" id="gradeSub"></span>
            </div>
            <div id="gradeBars"></div>
          </div>
          <div class="card">
            <div class="cohort-head">
              <h2 id="majorTitle">各专业使用人数</h2>
              <input id="majorFilterInput" class="cohort-filter hidden" placeholder="筛选专业 / 院系..." oninput="renderMajors()" />
            </div>
            <div id="majorBars" class="scroll-box"></div>
          </div>
        </div>

        <div class="card">
          <div class="cohort-head">
            <div>
              <h2 id="classTitle">各班级使用人数</h2>
              <div class="muted" id="classSub">零隐私统计：仅记录匿名年级、专业与班级名称，不采集学号与姓名</div>
            </div>
            <input id="classFilterInput" class="cohort-filter hidden" placeholder="搜索班级 / 专业 / 年级..." oninput="renderClasses()" />
          </div>
          <div id="classTableWrap" class="scroll-box"></div>
        </div>

        <div class="grid-2">
          <div class="card"><h2 id="versionTitle">版本分布</h2><div id="versionBars"></div></div>
          <div class="card"><h2 id="platformTitle">平台分布</h2><div id="platformBars"></div></div>
        </div>

        <details class="card" style="padding:14px 18px">
          <summary style="cursor:pointer;font-weight:700;color:#475569">独立设备记录明细（支持清理旧版重装 / 测试产生的多余记录）</summary>
          <p class="muted" style="margin:8px 0 10px">v2.1.22 起 Android 端已改用不可逆哈希设备标识，同机卸载重装或覆盖升级均自动合并为同一设备；此前切换签名/重装留下的旧记录可在此一键清理。</p>
          <div id="devicesList"></div>
        </details>
      </section>

      <!-- TAB 2: Releases -->
      <section id="tab-releases" class="hidden">
        <div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:8px">
            <h2 style="margin:0">推送新版本更新</h2>
            <button class="btn-soft btn-sm" onclick="prefillFromGitHub()">从 GitHub 最新 Release 自动填充</button>
          </div>
          <div class="guide-box">
            <strong>平时发版很简单：</strong>① GitHub 发布新版本后，App 会自动识别并走国内镜像下载；② 如果想<strong>改更新文案、换加速链接或强制更新</strong>，点右上角「自动填充」修改后点「发布」即可秒级生效。
          </div>
          <div class="row">
            <div><label>版本号 *</label><input id="relVer" placeholder="例如 2.1.20" /></div>
            <div><label>Build 号（选填）</label><input id="relBuild" type="number" placeholder="例如 27" /></div>
            <div><label>最低支持 Build（低于则强制更新）</label><input id="relMinBuild" type="number" value="0" /></div>
          </div>
          <label>APK 下载直链 (https://) *</label>
          <input id="relDownload" placeholder="https://github.com/${safeRepo}/releases/download/v2.1.20/shuichi-v2.1.20.apk" />
          <label>专属国内加速链接（留空则自动使用全局镜像前缀）</label>
          <input id="relMirror" placeholder="留空自动拼接全局镜像" />
          <label>更新内容（同学在更新弹窗中看到的文字）</label>
          <textarea id="relNotes" placeholder="- 课表和空教室新增震动滑动条切周&#10;- 优化启动速度与问题修复"></textarea>
          <div class="row">
            <label class="check-row"><input id="relForce" type="checkbox" />强制更新（弹窗不可点稍后关闭）</label>
            <label class="check-row"><input id="relActive" type="checkbox" checked />立即生效</label>
          </div>
          <div style="margin-top:14px">
            <button class="btn-primary" onclick="saveRelease()">发布 / 更新版本</button>
          </div>
        </div>
        <div class="card">
          <h2>已登记版本记录</h2>
          <div id="releasesList"></div>
        </div>
      </section>

      <!-- TAB 3: Announcements -->
      <section id="tab-announcements" class="hidden">
        <div class="card">
          <h2>发布校园公告</h2>
          <p class="muted" style="margin-top:0">生效中的最新一条公告会轻量展示在 App 右上角「池」水池中心顶部，点「下线」即可随时撤回。</p>
          <div class="row">
            <div><label>公告标题 *</label><input id="annTitle" placeholder="例如 教务系统今晚 23:00 例行维护" /></div>
            <div style="flex:0 0 180px"><label>提醒样式</label><select id="annLevel"><option value="info">普通通知（蓝色）</option><option value="warn">重要提醒（橙色）</option></select></div>
          </div>
          <label>公告正文</label>
          <textarea id="annBody" placeholder="维护期间可离线查看已缓存的课表、考试和成绩。"></textarea>
          <div class="row">
            <div><label>点击跳转链接（选填）</label><input id="annLink" placeholder="https://..." /></div>
            <div><label>自动过期时间（选填，留空则一直展示直到手动下线）</label><input id="annEndsLocal" type="datetime-local" /></div>
          </div>
          <input id="annId" type="hidden" />
          <div class="row" style="margin-top:10px">
            <label class="check-row" style="margin:0"><input id="annActive" type="checkbox" checked />保存后立即展示</label>
            <div style="flex:0 0 auto;display:flex;gap:8px">
              <button class="btn-ghost btn-sm" onclick="resetAnnForm()">清空表单</button>
              <button class="btn-primary" onclick="saveAnnouncement()">保存并发布公告</button>
            </div>
          </div>
        </div>
        <div class="card">
          <h2>公告记录</h2>
          <div id="annList"></div>
        </div>
      </section>

      <!-- TAB 4: Feedbacks -->
      <section id="tab-feedbacks" class="hidden">
        <div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:12px">
            <h2 style="margin:0">同学提交的反馈</h2>
            <select id="fbFilter" style="width:auto" onchange="loadFeedbacks()">
              <option value="open">待处理</option>
              <option value="resolved">已解决</option>
              <option value="ignored">已忽略</option>
              <option value="all">全部记录</option>
            </select>
          </div>
          <div id="fbList"></div>
        </div>
      </section>

      <!-- TAB 5: Visual Global Settings -->
      <section id="tab-settings" class="hidden">
        <div class="card">
          <h2>1. 管理员登录密码</h2>
          <p class="muted" style="margin-top:0" id="authStatusDesc">可设置一个自己好记的密码（至少 6 位）；加密存储在 D1 中，原 Cloudflare 管理员令牌始终作为应急找回密码保留。</p>
          <div class="row">
            <div><label>新管理密码（至少 6 位）</label><input id="newPw1" type="password" placeholder="输入自定义密码" /></div>
            <div><label>再次确认新密码</label><input id="newPw2" type="password" placeholder="再次输入确认" /></div>
          </div>
          <div style="margin-top:12px">
            <button class="btn-primary" onclick="saveCustomPassword()">保存自定义密码</button>
          </div>
        </div>

        <div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:6px">
            <h2 style="margin:0">2. APK 国内下载加速镜像</h2>
            <div style="display:flex;gap:6px;flex-wrap:wrap">
              <button class="btn-soft btn-sm" onclick="testMirrorLive()">一键检测当前镜像</button>
              <button class="btn-ghost btn-sm" onclick="previewBootstrap()">预览 App 实时下发</button>
            </div>
          </div>
          <p class="muted" style="margin-top:0">同学点击「加速下载」时会自动拼接此前缀。如果某个公益镜像维护了，在这里点一下切换到备用镜像，全校立刻生效，无需重新发版。</p>
          <div class="row" style="margin-bottom:10px">
            <input id="mirrorPrefixInput" placeholder="https://ghfast.top/" />
            <button class="btn-primary nowrap" style="flex:0 0 auto" onclick="saveMirrorPrefix()">保存镜像</button>
          </div>
          <div style="display:flex;gap:8px;flex-wrap:wrap">
            <button class="btn-soft btn-sm" onclick="setMirrorPreset('https://ghfast.top/')">ghfast.top（主推）</button>
            <button class="btn-soft btn-sm" onclick="setMirrorPreset('https://gh-proxy.com/')">gh-proxy.com（备用）</button>
            <button class="btn-ghost btn-sm" onclick="setMirrorPreset('')">关闭镜像（直连 GitHub）</button>
          </div>
          <div id="mirrorTestResult" class="muted" style="margin-top:10px"></div>
          <pre id="bootstrapPreview" class="hidden"></pre>
        </div>

        <div class="card">
          <h2>3. 开学第一周周一（全校参考日期）</h2>
          <p class="muted" style="margin-top:0">供后续版本自动校准新学期第 1 周使用，不用记格式，直接点日历选周一即可。</p>
          <div class="row">
            <div style="max-width:260px"><input id="termStartDateInput" type="date" /></div>
            <div style="flex:0 0 auto"><button class="btn-primary" onclick="saveTermStartDate()">保存日期</button></div>
          </div>
        </div>

        <div class="card">
          <h2>4. 当前安全与防攻击状态</h2>
          <div class="sec-grid">
            <div class="sec-item"><strong>免费额度零扣费</strong>Worker / D1 免费版超额自动限流，不会产生天价账单。</div>
            <div class="sec-item"><strong>登录与接口防刷</strong>登录 15 分钟限错 8 次；反馈每小时限 5 次；心跳每小时限 30 次。</div>
            <div class="sec-item"><strong>业务完全解耦</strong>教务/二课/四六级直连官网，云端即使遭攻击也不影响查课查成绩。</div>
            <div class="sec-item"><strong>全链路零隐私</strong>学号、密码、Cookie 永不离开手机本地，日志自动二次脱敏。</div>
          </div>
        </div>

        <details class="card" style="padding:14px 18px">
          <summary style="cursor:pointer;font-weight:700;color:#475569">高级：查看 / 编辑原始键值配置</summary>
          <div style="margin-top:12px">
            <div class="row">
              <div><label>键 Key</label><input id="cfgKey" placeholder="例如 download_mirror_prefix" /></div>
              <div><label>值 Value</label><input id="cfgVal" placeholder="配置值" /></div>
            </div>
            <div style="margin-top:10px;margin-bottom:14px"><button class="btn-soft btn-sm" onclick="saveConfig()">保存键值</button></div>
            <div id="cfgList"></div>
          </div>
        </details>
      </section>
    </div>
  </div>

  <div id="toast" class="toast"></div>

  <script>
    const TOKEN_KEY = 'shuichi_pool_admin_token';
    let token = localStorage.getItem(TOKEN_KEY) || '';
    let cachedReleases = [];
    let cachedAnns = [];
    let cachedTotalUsers = null;
    let cachedMajors = [];
    let cachedClasses = [];

    function esc(s) {
      return String(s ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
    }
    function toast(msg) {
      const el = document.getElementById('toast');
      el.textContent = msg;
      el.style.display = 'block';
      clearTimeout(window._t);
      window._t = setTimeout(() => el.style.display = 'none', 2800);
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
        throw new Error('登录已失效，请重新输入密码');
      }
      if (!res.ok || data.ok === false) {
        throw new Error(data?.error?.message || ('请求失败 (' + res.status + ')'));
      }
      return data;
    }

    async function doLogin() {
      const val = document.getElementById('tokenInput').value.trim();
      const errEl = document.getElementById('loginErr');
      const btn = document.getElementById('btnLogin');
      errEl.textContent = '';
      if (!val) { errEl.textContent = '请输入管理密码或管理员令牌'; return; }
      btn.disabled = true;
      btn.textContent = '验证中...';
      try {
        const res = await fetch('/api/v1/admin/login', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ password: val }),
        });
        const data = await res.json().catch(() => ({}));
        if (!res.ok || !data.ok) {
          throw new Error(data?.error?.message || '密码不正确');
        }
        token = data.token;
        localStorage.setItem(TOKEN_KEY, token);
        document.getElementById('tokenInput').value = '';
        showApp();
      } catch (e) {
        errEl.textContent = e.message;
      } finally {
        btn.disabled = false;
        btn.textContent = '登录看板';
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
      ['stats','releases','announcements','feedbacks','settings'].forEach(t => {
        document.getElementById('tab-' + t).classList.toggle('hidden', t !== name);
      });
    }

    async function refreshAll() {
      try {
        await Promise.all([
          loadStats(),
          loadReleases(),
          loadAnnouncements(),
          loadFeedbacks(),
          loadConfig(),
          loadAuthStatus(),
          loadLiveStrip(),
        ]);
      } catch (e) {
        toast(e.message);
      }
    }

    async function loadLiveStrip() {
      try {
        const res = await fetch('/api/v1/bootstrap?version=0.0.0&build=0&platform=android');
        const b = await res.json();
        const ver = b.latestRelease ? ('v' + b.latestRelease.version + (b.latestRelease.source === 'd1' ? ' (看板覆盖)' : ' (GitHub)')) : '未发布';
        const ann = b.announcement ? ('展示中：' + b.announcement.title) : '当前无公告';
        const mir = b.remoteConfig?.download_mirror_prefix ? b.remoteConfig.download_mirror_prefix.replace(/^https?:\\/\\//, '').replace(/\\/$/, '') : '直连 GitHub';
        const totalChip = cachedTotalUsers !== null
          ? '<span class="stat-chip" style="color:var(--primary);border-color:#BFDBFE;background:#F8FBFF">用户总量：' + esc(cachedTotalUsers) + ' 人</span>'
          : '';
        document.getElementById('liveStatusStrip').innerHTML =
          totalChip +
          '<span class="stat-chip"><span class="stat-dot"></span>线上版本：' + esc(ver) + '</span>' +
          '<span class="stat-chip">加速镜像：' + esc(mir) + '</span>' +
          '<span class="stat-chip">公告：' + esc(ann) + '</span>';
      } catch {}
    }

    async function loadAuthStatus() {
      const d = await api('/api/v1/admin/auth-status');
      const banner = document.getElementById('pwSuggestBanner');
      const desc = document.getElementById('authStatusDesc');
      if (d.hasCustomPassword) {
        banner.classList.add('hidden');
        desc.innerHTML = '<span class="pill pill-ok">已启用自定义密码</span> 上次修改：' + esc((d.updatedAt || '').slice(0,19).replace('T',' ')) + '（原管理员令牌仍可作找回密码）。';
      } else {
        banner.classList.remove('hidden');
      }
    }

    async function saveCustomPassword() {
      const p1 = document.getElementById('newPw1').value.trim();
      const p2 = document.getElementById('newPw2').value.trim();
      if (p1.length < 6) { toast('密码至少需要 6 位字符'); return; }
      if (p1 !== p2) { toast('两次输入的密码不一致'); return; }
      try {
        const d = await api('/api/v1/admin/password', {
          method: 'POST',
          body: JSON.stringify({ newPassword: p1 }),
        });
        if (d.token) {
          token = d.token;
          localStorage.setItem(TOKEN_KEY, token);
        }
        document.getElementById('newPw1').value = '';
        document.getElementById('newPw2').value = '';
        toast('自定义密码已保存，以后直接用新密码登录即可');
        await loadAuthStatus();
      } catch (e) { toast(e.message); }
    }

    function renderHeatmap(todayStr, trendRows) {
      const map = {};
      let maxVal = 0;
      let activeDays = 0;
      let totalPings = 0;
      for (const r of trendRows) {
        const v = Number(r.dau || 0);
        map[r.day] = v;
        if (v > maxVal) maxVal = v;
        if (v > 0) { activeDays++; totalPings += v; }
      }
      const [ty, tm, td] = todayStr.split('-').map(Number);
      const todayUtc = new Date(Date.UTC(ty, tm - 1, td));
      const todayDow = (todayUtc.getUTCDay() + 6) % 7; // Mon=0..Sun=6
      const totalWeeks = 26;
      const startUtc = new Date(todayUtc.getTime() - ((totalWeeks - 1) * 7 + todayDow) * 86400000);
      const weekNames = ['周一','周二','周三','周四','周五','周六','周日'];

      const cells = [];
      const monthHeaders = [];
      let prevMonth = -1;
      for (let w = 0; w < totalWeeks; w++) {
        const weekMon = new Date(startUtc.getTime() + w * 7 * 86400000);
        const m = weekMon.getUTCMonth() + 1;
        monthHeaders.push('<span>' + (m !== prevMonth ? (m + '月') : '') + '</span>');
        prevMonth = m;
        for (let d = 0; d < 7; d++) {
          const cur = new Date(startUtc.getTime() + (w * 7 + d) * 86400000);
          const iso = cur.toISOString().slice(0, 10);
          const isFuture = cur.getTime() > todayUtc.getTime();
          const val = map[iso] || 0;
          let lv = 0;
          if (val > 0) {
            if (maxVal <= 4) lv = Math.min(4, val);
            else lv = Math.min(4, Math.ceil((val / maxVal) * 4));
          }
          const label = iso + '（' + weekNames[d] + '）· ' + val + ' 人活跃';
          cells.push(
            '<div class="hm-cell hm-' + lv + '"' +
            (isFuture ? ' style="opacity:.25;pointer-events:none"' : '') +
            ' title="' + esc(label) + '"' +
            ' onmouseenter="showHmTip(this,\\'' + esc(label) + '\\')"' +
            ' onclick="showHmTip(this,\\'' + esc(label) + '\\')"></div>'
          );
        }
      }
      document.getElementById('hmMonths').innerHTML = monthHeaders.join('');
      document.getElementById('hmGrid').innerHTML = cells.join('');
      document.getElementById('hmSummary').textContent = '近半年有活跃 ' + activeDays + ' 天 · 累计日活 ' + totalPings + ' 人次';
    }

    function showHmTip(el, text) {
      document.querySelectorAll('.hm-cell.selected').forEach(x => x.classList.remove('selected'));
      if (el) el.classList.add('selected');
      document.getElementById('hmDetail').textContent = text;
    }

    async function loadStats() {
      const d = await api('/api/v1/admin/stats?days=182');
      const s = d.summary || {};
      const totalUsers = Number(s.totalInstalls ?? 0);
      cachedTotalUsers = totalUsers;
      const openCnt = Number(s.openFeedbacks ?? 0);
      const fbBadge = document.getElementById('fbBadge');
      fbBadge.textContent = String(openCnt);
      fbBadge.classList.toggle('hidden', openCnt <= 0);

      const kpis = [
        ['用户总量', totalUsers, '独立去重设备', true],
        ['今日活跃 (DAU)', s.todayDau ?? 0, '北京时间今日', false],
        ['昨日活跃', s.yesterdayDau ?? 0, '北京时间昨日', false],
        ['近 7 日活跃 (WAU)', s.wau ?? 0, '近 7 天去重', false],
        ['近 30 日活跃 (MAU)', s.mau ?? 0, '近 30 天去重', false],
        ['待处理反馈', openCnt, '未关闭反馈数', false],
      ];
      document.getElementById('kpiGrid').innerHTML = kpis.map(([l, v, sub, hero]) =>
        '<div class="kpi' + (hero ? ' kpi-hero' : '') + '"><div class="label">' + esc(l) + '</div><div class="val">' + esc(v) + '</div><div class="sub">' + esc(sub) + '</div></div>'
      ).join('');
      loadLiveStrip();

      const allTrend = d.dailyTrend || [];
      renderHeatmap(d.day || new Date().toISOString().slice(0, 10), allTrend);

      const recent14 = allTrend.slice(-14);
      const maxDau = Math.max(1, ...recent14.map(x => x.dau || 0));
      document.getElementById('trendChart').innerHTML = recent14.length
        ? recent14.map(x => {
            const h = Math.max(4, Math.round(((x.dau || 0) / maxDau) * 72));
            return '<div class="chart-col" title="' + esc(x.day) + ': ' + esc(x.dau) + '"><div class="chart-val">' + esc(x.dau) + '</div><div class="chart-bar" style="height:' + h + 'px"></div><div class="chart-lbl">' + esc(x.day.slice(5)) + '</div></div>';
          }).join('')
        : '<div class="muted" style="padding:20px 0">暂无活跃记录（同学打开新版 App 后每日自动上报一次）</div>';

      const demo = d.demographicSummary || {};
      const withGrade = Number(demo.withGrade ?? 0);
      document.getElementById('gradeTitle').textContent = '用户年级分布';
      document.getElementById('gradeSub').textContent = '已上报 ' + withGrade + ' / ' + totalUsers + ' 台';
      renderGradeBars(d.grades || []);

      cachedMajors = d.majors || [];
      document.getElementById('majorTitle').textContent = '各专业使用人数（' + cachedMajors.length + ' 个专业）';
      document.getElementById('majorFilterInput').classList.toggle('hidden', cachedMajors.length < 6);
      renderMajors();

      cachedClasses = d.classes || [];
      document.getElementById('classTitle').textContent = '各班级使用人数（' + cachedClasses.length + ' 个班级）';
      document.getElementById('classFilterInput').classList.toggle('hidden', cachedClasses.length < 6);
      renderClasses();

      document.getElementById('versionTitle').textContent = '版本分布（共 ' + totalUsers + ' 台设备）';
      document.getElementById('platformTitle').textContent = '平台分布（共 ' + totalUsers + ' 台设备）';
      renderBars('versionBars', d.versions || [], 'version');
      renderBars('platformBars', d.platforms || [], 'platform');
      renderDevices(d.recentDevices || []);
    }

    function renderGradeBars(rows) {
      const el = document.getElementById('gradeBars');
      if (!rows.length) { el.innerHTML = '<div class="muted">暂无年级统计数据</div>'; return; }
      const total = rows.reduce((a, b) => a + (b.count || 0), 0) || 1;
      el.innerHTML = rows.map(r => {
        const label = r.grade_year || '未上报';
        const isUnknown = label === '未上报';
        const pct = Math.round(((r.count || 0) / total) * 100);
        return '<div class="bar-item"><div class="bar-head"><span>' + esc(label) + '</span><span>' + esc(r.count) + ' 人 (' + pct + '%)</span></div>' +
          '<div class="bar-track"><div class="bar-fill' + (isUnknown ? ' bar-fill-muted' : '') + '" style="width:' + pct + '%"></div></div></div>';
      }).join('');
    }

    function renderMajors() {
      const el = document.getElementById('majorBars');
      const q = (document.getElementById('majorFilterInput')?.value || '').trim().toLowerCase();
      const rows = q
        ? cachedMajors.filter(r => ((r.major || '') + ' ' + (r.college || '')).toLowerCase().includes(q))
        : cachedMajors;
      if (!cachedMajors.length) {
        el.innerHTML = '<div class="muted">暂无专业统计（同学升级至 v2.1.27+ 并同步课表后将自动上报匿名专业分布）</div>';
        return;
      }
      if (!rows.length) {
        el.innerHTML = '<div class="muted">未匹配到相关专业</div>';
        return;
      }
      const total = cachedMajors.reduce((a, b) => a + (b.count || 0), 0) || 1;
      el.innerHTML = rows.map(r => {
        const pct = Math.round(((r.count || 0) / total) * 100);
        const collegeTag = r.college ? '<span class="bar-sub">' + esc(r.college) + '</span>' : '';
        return '<div class="bar-item"><div class="bar-head"><span><strong>' + esc(r.major) + '</strong>' + collegeTag + '</span><span>' + esc(r.count) + ' 人 (' + pct + '%)</span></div>' +
          '<div class="bar-track"><div class="bar-fill bar-fill-teal" style="width:' + Math.max(pct, 2) + '%"></div></div></div>';
      }).join('');
    }

    function renderClasses() {
      const el = document.getElementById('classTableWrap');
      const q = (document.getElementById('classFilterInput')?.value || '').trim().toLowerCase();
      const rows = q
        ? cachedClasses.filter(r => ((r.class_name || '') + ' ' + (r.major || '') + ' ' + (r.grade_year || '')).toLowerCase().includes(q))
        : cachedClasses;
      if (!cachedClasses.length) {
        el.innerHTML = '<div class="muted">暂无班级统计（同学升级至 v2.1.27+ 并同步课表后将自动上报匿名班级分布）</div>';
        return;
      }
      if (!rows.length) {
        el.innerHTML = '<div class="muted">未匹配到相关班级</div>';
        return;
      }
      const maxCnt = Math.max(1, ...cachedClasses.map(r => r.count || 0));
      el.innerHTML =
        '<table class="cohort-table"><thead><tr><th>#</th><th>班级</th><th>专业</th><th>年级</th><th style="text-align:right">使用人数</th></tr></thead><tbody>' +
        rows.map((r, i) => {
          const barW = Math.max(6, Math.round(((r.count || 0) / maxCnt) * 100));
          return '<tr>' +
            '<td class="cohort-rank">' + (i + 1) + '</td>' +
            '<td><strong>' + esc(r.class_name) + '</strong></td>' +
            '<td>' + esc(r.major || '—') + '</td>' +
            '<td>' + (r.grade_year ? '<span class="pill pill-blue">' + esc(r.grade_year) + '</span>' : '<span class="muted">—</span>') + '</td>' +
            '<td class="cohort-cnt">' + esc(r.count) + ' 人<div class="bar-track" style="height:5px;width:72px;margin-left:auto;margin-top:3px"><div class="bar-fill" style="width:' + barW + '%"></div></div></td>' +
          '</tr>';
        }).join('') +
        '</tbody></table>';
    }

    function renderDevices(rows) {
      const el = document.getElementById('devicesList');
      if (!rows.length) { el.innerHTML = '<div class="muted">暂无设备记录</div>'; return; }
      el.innerHTML = rows.map(r => {
        const shortId = (r.install_id || '').slice(0, 8) + '…' + (r.install_id || '').slice(-4);
        const lastSeen = (r.last_seen_at || '').slice(0, 19).replace('T', ' ');
        const cohortTags =
          (r.grade_year ? ' <span class="pill pill-blue">' + esc(r.grade_year) + '</span>' : '') +
          (r.major ? ' <span class="pill pill-ok">' + esc(r.major) + '</span>' : '') +
          (r.class_name ? ' <span class="pill pill-gray">' + esc(r.class_name) + '</span>' : '');
        const platLabel = r.platform === 'ios' ? 'iOS (苹果)' : (r.platform === 'android' ? 'Android' : (r.platform || '其他'));
        return '<div class="item" style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap">' +
          '<div><code>' + esc(shortId) + '</code> <span class="pill pill-blue">v' + esc(r.last_version) + '</span> <span class="pill pill-gray">' + esc(platLabel) + '</span>' + cohortTags +
          '<div class="muted" style="margin-top:3px">首次 v' + esc(r.first_version) + ' · 最近活跃 ' + esc(lastSeen) + ' UTC · 上报 ' + esc(r.total_pings) + ' 次</div></div>' +
          '<button class="btn-ghost btn-sm" onclick="deleteDevice(\\'' + esc(r.install_id) + '\\')">清理</button>' +
        '</div>';
      }).join('');
    }

    async function deleteDevice(installId) {
      try {
        await api('/api/v1/admin/devices/' + encodeURIComponent(installId), { method: 'DELETE' });
        toast('已清理该设备记录');
        await loadStats();
      } catch (e) { toast(e.message); }
    }

    function renderBars(elId, rows, key) {
      const el = document.getElementById(elId);
      if (!rows.length) { el.innerHTML = '<div class="muted">暂无数据</div>'; return; }
      const total = rows.reduce((a, b) => a + (b.count || 0), 0);
      el.innerHTML = rows.map(r => {
        const cnt = Number(r.count || 0);
        const pct = total > 0 ? Math.round((cnt / total) * 100) : 0;
        const fillClass = cnt === 0 ? 'bar-fill bar-fill-muted' : 'bar-fill';
        return '<div class="bar-item"><div class="bar-head"><span>' + esc(r[key] || 'unknown') + '</span><span>' + esc(cnt) + ' (' + pct + '%)</span></div><div class="bar-track"><div class="' + fillClass + '" style="width:' + pct + '%"></div></div></div>';
      }).join('');
    }

    async function testMirrorLive() {
      const prefix = document.getElementById('mirrorPrefixInput').value.trim();
      const box = document.getElementById('mirrorTestResult');
      box.textContent = '正在检测镜像连通性...';
      try {
        const d = await api('/api/v1/admin/check-mirror', {
          method: 'POST',
          body: JSON.stringify({ prefix }),
        });
        if (d.reachable) {
          box.innerHTML = '<span class="pill pill-ok">可用</span> HTTP ' + esc(d.status) + ' · 耗时 ' + esc(d.latencyMs) + 'ms · 实测地址：<code>' + esc(d.testUrl) + '</code>';
        } else {
          box.innerHTML = '<span class="pill pill-err">不可用</span> 状态 ' + esc(d.status) + ' ' + esc(d.error || '') + ' · 建议切换其他镜像';
        }
      } catch (e) { box.textContent = e.message; }
    }

    async function previewBootstrap() {
      try {
        const res = await fetch('/api/v1/bootstrap?version=0.0.0&build=0&platform=android');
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
        toast(val ? '已切换镜像为 ' + val : '已切换为直连 GitHub');
        await Promise.all([loadConfig(), loadLiveStrip()]);
      } catch (e) { toast(e.message); }
    }

    async function saveTermStartDate() {
      const val = document.getElementById('termStartDateInput').value.trim();
      try {
        await api('/api/v1/admin/config', {
          method: 'PUT',
          body: JSON.stringify({ key: 'term_start_monday', value: val }),
        });
        toast(val ? '已保存开学第一周参考日期：' + val : '已清空参考日期');
        await loadConfig();
      } catch (e) { toast(e.message); }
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
        el.innerHTML = '<div class="muted">当前直接自动同步 GitHub Releases 最新版本（无需手动登记即可正常检查更新）。</div>';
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
            version: r.version, buildNumber: r.build_number, notes: r.notes,
            downloadUrl: r.download_url, mirrorUrl: r.mirror_url,
            minSupportedBuild: r.min_supported_build, forceUpdate: !!r.force_update,
            isActive: !r.is_active,
          }),
        });
        toast(r.is_active ? '已停用 v' + r.version : '已启用 v' + r.version);
        await Promise.all([loadReleases(), loadLiveStrip()]);
      } catch (e) { toast(e.message); }
    }

    async function saveRelease() {
      const ver = document.getElementById('relVer').value.trim();
      const dl = document.getElementById('relDownload').value.trim();
      if (!ver || !dl.startsWith('https://')) { toast('请填写正确的版本号和 https:// 下载链接'); return; }
      try {
        await api('/api/v1/admin/releases', {
          method: 'POST',
          body: JSON.stringify({
            version: ver,
            buildNumber: Number(document.getElementById('relBuild').value || 0),
            minSupportedBuild: Number(document.getElementById('relMinBuild').value || 0),
            downloadUrl: dl,
            mirrorUrl: document.getElementById('relMirror').value.trim(),
            notes: document.getElementById('relNotes').value.trim(),
            forceUpdate: document.getElementById('relForce').checked,
            isActive: document.getElementById('relActive').checked,
          }),
        });
        toast('版本推送已生效');
        await Promise.all([loadReleases(), loadLiveStrip()]);
      } catch (e) { toast(e.message); }
    }

    function isoToLocalInput(iso) {
      if (!iso) return '';
      const d = new Date(iso);
      if (isNaN(d.getTime())) return '';
      const pad = n => String(n).padStart(2, '0');
      return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + 'T' + pad(d.getHours()) + ':' + pad(d.getMinutes());
    }

    function resetAnnForm() {
      document.getElementById('annId').value = '';
      document.getElementById('annLevel').value = 'info';
      document.getElementById('annTitle').value = '';
      document.getElementById('annBody').value = '';
      document.getElementById('annLink').value = '';
      document.getElementById('annEndsLocal').value = '';
      document.getElementById('annActive').checked = true;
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
              '<strong>' + esc(a.title) + '</strong>' +
            '</div>' +
            '<div style="display:flex;gap:6px">' +
              '<button class="btn-soft btn-sm" onclick="editAnn(' + idx + ')">编辑</button>' +
              '<button class="btn-ghost btn-sm" onclick="toggleAnn(' + idx + ')">' + (a.is_active ? '下线' : '上线') + '</button>' +
            '</div>' +
          '</div>' +
          (a.body ? '<div style="margin-top:6px;font-size:13px">' + esc(a.body) + '</div>' : '') +
          (a.ends_at ? '<div class="muted" style="margin-top:4px">自动过期：' + esc(isoToLocalInput(a.ends_at).replace('T',' ')) + '</div>' : '') +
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
      document.getElementById('annEndsLocal').value = isoToLocalInput(a.ends_at);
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
        toast(a.is_active ? '公告已下线' : '公告已上线展示');
        await Promise.all([loadAnnouncements(), loadLiveStrip()]);
      } catch (e) { toast(e.message); }
    }

    async function saveAnnouncement() {
      const title = document.getElementById('annTitle').value.trim();
      if (!title) { toast('请填写公告标题'); return; }
      const localEnds = document.getElementById('annEndsLocal').value.trim();
      const endsAt = localEnds ? new Date(localEnds).toISOString() : '';
      try {
        await api('/api/v1/admin/announcements', {
          method: 'POST',
          body: JSON.stringify({
            id: document.getElementById('annId').value.trim(),
            level: document.getElementById('annLevel').value,
            title,
            body: document.getElementById('annBody').value.trim(),
            linkUrl: document.getElementById('annLink').value.trim(),
            endsAt,
            isActive: document.getElementById('annActive').checked,
          }),
        });
        toast('公告已保存');
        resetAnnForm();
        await Promise.all([loadAnnouncements(), loadLiveStrip()]);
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
              '<span class="muted">v' + esc(f.app_version || '?') + '+' + esc(f.build_number || 0) + ' · ' + esc(f.platform === 'ios' ? 'iOS (苹果)' : (f.platform === 'android' ? 'Android' : (f.platform || '其他'))) + ' · ' + esc((f.created_at || '').slice(0,19).replace('T',' ')) + '</span>' +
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

    async function loadConfig() {
      const d = await api('/api/v1/admin/config');
      const items = d.items || [];
      const mirrorRow = items.find(c => c.key === 'download_mirror_prefix');
      const termRow = items.find(c => c.key === 'term_start_monday');
      const mi = document.getElementById('mirrorPrefixInput');
      if (mi) mi.value = mirrorRow ? mirrorRow.value : 'https://ghfast.top/';
      const ti = document.getElementById('termStartDateInput');
      if (ti) ti.value = termRow ? termRow.value : '';
      const el = document.getElementById('cfgList');
      if (!items.length) { el.innerHTML = '<div class="muted">暂无配置项</div>'; return; }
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
        toast('配置已保存');
        await Promise.all([loadConfig(), loadLiveStrip()]);
      } catch (e) { toast(e.message); }
    }

    if (token) {
      api('/api/v1/admin/auth-status').then(() => showApp()).catch(() => logout());
    }
  </script>
</body>
</html>`;
}
