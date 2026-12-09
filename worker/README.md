# Shuichi Pool API (`worker/`)

面向 **水池 (Pool)** 的轻量级、零隐私托管 **Cloudflare Worker + D1 (SQLite)** 云端服务。

## 为什么选择 Cloudflare Worker + D1？

- **零运维 & 免费额度极宽裕**：
  - Workers Free：每日 **100,000 次请求**（足够数千名在校生日常使用）
  - D1 SQLite Free：**5 GB 存储**、每日 **500 万行读取** / **10 万行写入**
- **严格零隐私原则**：
  - 教务、中青二课、四六级所有请求严格由 App 客户端直连官方服务器；
  - 本后端**绝不接收、不存储**学号、姓名、密码、Cookie、课表、成绩或明文 IP。

## 接口一览

| 方法 | 路径 | 鉴权 | 用途 |
| :--- | :--- | :--- | :--- |
| `GET` | `/` | 公开 | 服务状态首页（含进入后台看板入口） |
| `GET` | `/admin` | 页面内填 `ADMIN_TOKEN` | **内置 Web 后台管理看板**（统计图表、推更新、发公告、处理反馈、热配置） |
| `GET` | `/api/v1/health` | 公开 | 健康检查与 D1 连通性探针 |
| `GET` | `/api/v1/bootstrap?version=&build=&platform=` | 公开 | 获取最新版本（优先 D1，回退至边缘缓存 GitHub Releases）、有效公告、全局热配置 |
| `POST` | `/api/v1/ping` | 公开（限流） | 匿名每日活跃统计（本地随机 UUID，每日仅记 1 条） |
| `POST` | `/api/v1/feedback` | 公开（限流） | 应用内免账号反馈（自动脱敏入库，可选同步创建 GitHub Issue） |
| `GET` | `/api/v1/stats/public` | 公开（需开关） | 仅返回聚合统计（累计装机 / 今日 DAU / 近 7 日活跃） |
| `GET` | `/api/v1/admin/stats?days=30` | Bearer `ADMIN_TOKEN` | 完整 DAU/WAU/MAU 趋势、版本/平台分布、待处理反馈数 |
| `GET` | `/api/v1/admin/feedbacks?status=open` | Bearer `ADMIN_TOKEN` | 拉取反馈列表 |
| `PATCH` | `/api/v1/admin/feedbacks/:id` | Bearer `ADMIN_TOKEN` | 标记反馈为 `open` / `resolved` / `ignored` |
| `POST` | `/api/v1/admin/releases` | Bearer `ADMIN_TOKEN` | 发布/覆盖最新版本、强更门槛与国内镜像链接 |
| `POST` | `/api/v1/admin/announcements` | Bearer `ADMIN_TOKEN` | 发布或下线校园公告（支持按版本号与时间窗口定向） |
| `PUT` | `/api/v1/admin/config` | Bearer `ADMIN_TOKEN` | 更新全局只读热配置（如推荐的 `term_start_monday`） |

## 快速部署

详细图文步骤与 GitHub Actions 零本地 Node 自动部署方案见仓库文档：[docs/CLOUDFLARE_D1_GUIDE.md](../docs/CLOUDFLARE_D1_GUIDE.md)。

```bash
cd worker
npm install
npx wrangler login
npx wrangler d1 create shuichi-pool-db
# 已绑定生产 D1 (APAC): b0d77e34-dfdc-448f-9b84-949615d33a0e（见 worker/wrangler.jsonc）
npm run db:migrate:remote
npx wrangler secret put ADMIN_TOKEN
npx wrangler secret put RATE_LIMIT_SALT
# 可选：用于反馈自动转发 GitHub Issue 及提升 GitHub Releases API 配额
npx wrangler secret put GITHUB_TOKEN
npm run deploy
```
