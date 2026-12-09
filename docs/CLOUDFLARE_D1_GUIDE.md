# 水池 (Pool) — Cloudflare Worker + D1 SQLite 实现与部署指南

本文档完整说明如何用 **Cloudflare Worker + D1 (SQLite)** 为「水池」校园 App 搭建一套**零服务器成本、零隐私托管、国内稳定直连**的轻量后端服务，并完成与 Flutter 客户端及 GitHub 仓库的闭环对接。

---

## 1. 架构定位与隐私红线

```text
┌────────────────────────────┐
│    水池 Flutter 客户端      │
│                            │
│  [1] 教务 / 二课 / 四六级   │ ──────────► 直连官方服务器（完全不经过本后端）
│  [2] 更新 / 公告 / 反馈统计 │ ──────────► Cloudflare Worker (自定义域名)
└────────────────────────────┘                   │
                                                 ├──► Cloudflare D1 (SQLite 持久化)
                                                 │      • installs / daily_active (匿名统计)
                                                 │      • feedbacks (应用内反馈)
                                                 │      • releases / announcements / remote_config
                                                 │      • rate_limits (IP 哈希限流)
                                                 └──► GitHub API (10 分钟边缘缓存 + 可选 Issue 转发)
```

### 严格零隐私边界
1. **绝不代理教务请求**：学号、密码、Cookie、成绩、课表、二课 Token 始终只保存在本机 Keystore/Keychain 与本地缓存中。
2. **匿名统计去标识化**：客户端首次启动生成随机 128-bit UUID（`install_id`），与学号、设备硬件号零关联；每日最多发送 1 次心跳。
3. **双层诊断日志脱敏**：客户端复制/提交前与 Worker 写入 D1 前均执行敏感字段正则脱敏，剔除 `JSESSIONID`、JWT、Cookie、学号样式数字串。
4. **不存明文 IP**：限流仅保存 `SHA-256(RATE_LIMIT_SALT + "::" + CF-Connecting-IP)` 前 16 字节哈希，且每日定时任务自动清理过期桶。

---

## 2. D1 SQLite 表结构设计 (`worker/migrations/0001_init.sql`)

| 表名 | 作用 | 核心字段 / 约束 |
| :--- | :--- | :--- |
| `installs` | 累计匿名安装数与版本分布 | `install_id PRIMARY KEY`, `platform`, `first_version`, `last_version`, `last_build`, `total_pings` |
| `daily_active` | 每日活跃（DAU / WAU / MAU） | 联合主键 `(day, install_id)`，`day` 统一按北京时间 `UTC+8` (`YYYY-MM-DD`) 计算 |
| `feedbacks` | 应用内问题反馈（免 GitHub 账号） | `id`, `category`, `content`, `contact`, `app_version`, `diagnostics`, `github_issue_url`, `status` |
| `releases` | 版本管理与国内镜像覆盖 | `version PRIMARY KEY`, `build_number`, `download_url`, `mirror_url`, `min_supported_build`, `force_update` |
| `announcements` | 校园维护/重要通知公告 | `id`, `title`, `body`, `level`, `min_build`, `max_build`, `starts_at`, `ends_at`, `is_active` |
| `remote_config` | 全局只读热配置 | `key PRIMARY KEY`, `value`, `updated_at`（如 `term_start_monday`） |
| `rate_limits` | 原子滑动窗口防刷限流 | `bucket_key PRIMARY KEY`, `hits`, `window_start`（单条 SQL `ON CONFLICT ... RETURNING` 原子递增） |

---

## 3. 两种部署方式

### 方式 A：GitHub Actions 零本地环境自动部署（推荐，无需本地安装 Node.js）

仓库已内置 [`.github/workflows/deploy-worker.yml`](../.github/workflows/deploy-worker.yml)，只需一次性在 Cloudflare 网页端创建 D1 并配置 GitHub Secrets：

1. D1 数据库 `shuichi-pool-db` 已在亚太区（APAC）创建并完成建表，其 `database_id`（`b0d77e34-dfdc-448f-9b84-949615d33a0e`）已写入 [`worker/wrangler.jsonc`](../worker/wrangler.jsonc) 并绑定至 Worker `pool`。
2. 在 Cloudflare Dashboard → 右上角头像 → **My Profile → API Tokens → Create Token**，选择 **Edit Cloudflare Workers** 模板（额外勾选 **Account → D1 → Edit**），复制 Token 与 **Account ID**。
3. 打开本 GitHub 仓库 `Settings → Secrets and variables → Actions`，添加以下 **Repository Secrets**：
   - `CLOUDFLARE_API_TOKEN`：刚创建的 Cloudflare API Token
   - `CLOUDFLARE_ACCOUNT_ID`：你的 Cloudflare Account ID
4. 后续每次更新 `worker/` 或在 GitHub 仓库的 **Actions** 页点击 **Deploy Cloudflare Worker & D1 → Run workflow**，工作流会自动执行：
   - TypeScript 类型校验 (`npm run typecheck`)
   - 自动在远端增量执行 `worker/migrations/` 迁移脚本
   - 部署 `pool` Worker
5. 如需轮换密钥或新增 GitHub Issue 自动转发，可在 Cloudflare Dashboard → **Workers & Pages → pool → Settings → Variables and Secrets** 中管理加密 Secret：
   - `ADMIN_TOKEN`：管理接口鉴权令牌
   - `RATE_LIMIT_SALT`：IP 哈希限流盐值
   - `GITHUB_TOKEN`（可选）：带有本仓库 `Issues: Read and write` 权限的 Fine-grained PAT，开启后应用内反馈会自动同步创建 GitHub Issue。

### 方式 B：本地 CLI 部署（已安装 Node.js 20+）

```powershell
cd worker
npm install
npx wrangler login
npm run db:migrate:remote
npx wrangler secret put ADMIN_TOKEN
npx wrangler secret put RATE_LIMIT_SALT
npx wrangler secret put GITHUB_TOKEN   # 可选
npm run deploy
```

---

## 4. 国内直连注意事项（关键！）

> Cloudflare 默认分配的 `*.workers.dev` 域名在中国大陆部分运营商网络下可能被 DNS 污染或阻断。

**生产环境强烈建议绑定自定义域名**：
1. 准备一个托管在 Cloudflare DNS 的域名（如 `pool.example.com`）。
2. 在 Cloudflare Dashboard → `pool` → **Settings → Domains & Routes → Add → Custom Domain**，填入 `api.pool.example.com`（或取消注释 `worker/wrangler.jsonc` 中的 `routes` 字段）。
3. Cloudflare 会自动签发 HTTPS 证书并全球 Anycast 路由，国内访问速度与稳定性远优于 `*.workers.dev`。
4. 如希望 APK 下载在校园网更快，可在 `worker/wrangler.jsonc` 设置 `DOWNLOAD_MIRROR_PREFIX`（或将 APK 上传至 Cloudflare R2 自定义域名并调用 `/api/v1/admin/releases` 登记 `mirrorUrl`）。

---

## 5. Flutter 客户端接入方式

Flutter 客户端已内置 [`lib/services/hub_cloud_service.dart`](../lib/services/hub_cloud_service.dart)，**开箱即支持双模式**：

- **未配置 `SHUICHI_API_BASE`（默认零后端模式）**：
  - 「检查更新」自动直连 GitHub Releases API (`https://api.github.com/repos/Yyyy-tag/pool/releases/latest`) 对比语义化版本号并弹窗引导下载；
  - 「问题反馈与建议」支持一键复制脱敏诊断日志并跳转 GitHub Issues；
  - 不发送任何统计心跳。
- **配置 `SHUICHI_API_BASE`（Cloudflare Worker + D1 完整模式）**：
  - 构建 APK 时通过 `--dart-define` 注入（或在 `lib/core/constants.dart` 填入默认值）：
    ```powershell
    flutter build apk --release --target-platform android-arm64 `
      --obfuscate --split-debug-info=build/app/outputs/symbols `
      --dart-define=SHUICHI_API_BASE=https://api.yourdomain.com
    ```
  - 同时支持在 GitHub Repository Variables 中设置 `SHUICHI_API_BASE`，打 Tag 发布时 [`release-apk.yml`](../.github/workflows/release-apk.yml) 会自动注入！
  - 自动解锁：免登录应用内反馈表单、Worker 边缘缓存更新检查（含国内镜像优先）、校园公告栏、匿名日活统计；即使 Worker 偶发不可达也会自动回退到 GitHub Releases API。

---

## 6. 使用内置 Web 后台管理看板（`/admin`）

Worker 已自带零依赖的可视化后台看板，访问：
- `https://api.yourdomain.com/admin`（或未绑自定义域名时在代理环境下访问 `https://pool.m19556511036.workers.dev/admin`）

输入 `ADMIN_TOKEN` 登录后即可一站式操作：
1. **数据概览**：查看累计装机、今日/昨日 DAU、近 7 日 WAU、近 30 日 MAU、30 天日活柱状图、版本/平台分布。
2. **版本推送**：点击「从 GitHub 最新 Release 自动填充」或手动填写版本号/国内镜像链接/强更标记，立即向 App 推送更新弹窗。
3. **校园公告**：发布或下线临时通知（如教务系统维护提醒），实时展示在 App「池」水池中心顶部。
4. **用户反馈**：筛选待处理反馈、展开脱敏诊断日志、一键标记「已解决」或「忽略」。
5. **热配置**：动态维护全局只读配置项（如 `term_start_monday`）。

### 命令行运维参考（curl 示例）

```bash
API="https://api.yourdomain.com"
TOKEN="你的ADMIN_TOKEN"

# 1. 查看近 30 天 DAU/WAU/MAU 与版本分布
curl -H "Authorization: Bearer $TOKEN" "$API/api/v1/admin/stats?days=30"

# 2. 查看待处理反馈
curl -H "Authorization: Bearer $TOKEN" "$API/api/v1/admin/feedbacks?status=open"

# 3. 标记某条反馈为已解决
curl -X PATCH -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"status":"resolved"}' "$API/api/v1/admin/feedbacks/1"

# 4. 发布一条临时公告（例如教务维护通知）
curl -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{
    "id": "jwxt-maint-202612",
    "title": "教务系统今晚 23:00 维护",
    "body": "预计 00:30 恢复，维护期间仍可离线查看已缓存课表与成绩。",
    "level": "warn",
    "endsAt": "2026-12-10T16:30:00Z",
    "isActive": true
  }' "$API/api/v1/admin/announcements"

# 5. 发布/覆盖新版本（带国内镜像下载链接）
curl -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{
    "version": "2.1.18",
    "buildNumber": 25,
    "notes": "- 修复空教室筛选项\n- 优化冷启动速度",
    "downloadUrl": "https://github.com/Yyyy-tag/pool/releases/download/v2.1.18/shuichi-v2.1.18.apk",
    "mirrorUrl": "https://dl.yourdomain.com/shuichi-v2.1.18.apk",
    "forceUpdate": false
  }' "$API/api/v1/admin/releases"
```
