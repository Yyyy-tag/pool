# 水池 (Pool / Shuichi)

> 面向 **河北水利电力学院 (HBWE)** 的极简一体化校园聚合工具（Flutter Android / iOS）。

## 核心特性

- **极简设计语言（Less is More）**：纯色块 Banner + 纯白内容卡片、全板块统一 `44px` 顶栏与右上角「池」快捷中心、无多余冗余提示。
- **课表与作息校历**：11 节制周课表 / 今日日程双视图、冬/夏令与自定义作息预设、学校校历自动抓取与本地离线缓存。
- **空教室查询**：全校空教室自动翻页拉全、20 周滑动日期栏、楼栋/楼层展开收纳、`4b4` 顺序前缀优先搜索与场地课表预览。
- **学业与四六级 (CET-4 / CET-6)**：教务成绩与 GPA 统计、期末与四六级统一考试倒计时、内置官网 WebView 无感抓取成绩与 A4 电子成绩报告单下载导出。
- **中青二课**：直连中青二课 H5/API，展示必修/选修学分进度、分类明细与申报记录。
- **轻量云端中心（可选 Cloudflare Worker + D1）**：支持应用内检查更新（自动回退 GitHub Releases）、免 GitHub 账号反馈提交、校园临时公告下发与零隐私匿名活跃统计。
- **隐私与安全红线**：所有教务、二课、四六级请求均由客户端**直连官方服务器**；学号密码仅使用 Android Keystore / iOS Keychain 本地加密保存，绝不上传至任何第三方服务器。

## 项目结构

```text
.
├── lib/                    # Flutter 客户端源码
│   ├── core/               # 主题、常量、正方位掩码、RSA 加密
│   ├── models/             # 课表 / 空教室 / 成绩 / 考试 / CET / 二课 / 云端中心模型
│   ├── services/           # 教务 / 二课 / 校历 / CET 解析 / 本地缓存 / Hub 云客户端
│   ├── state/              # 全局状态控制器 AppController
│   └── ui/                 # 五大主板块与组件
├── worker/                 # Cloudflare Worker + D1 SQLite 轻量后端
│   ├── migrations/         # D1 SQLite 建表迁移脚本
│   ├── src/                # Worker TypeScript 路由、限流、GitHub 缓存与转发
│   └── wrangler.jsonc      # Cloudflare 部署配置（绑定 D1 + 日志/链路追踪）
├── docs/                   # 架构与部署文档
│   └── CLOUDFLARE_D1_GUIDE.md
├── test/                   # Flutter 单元测试与 Widget 集成测试
└── PROJECT_HANDOFF.md      # 完整设计规范与项目交接文档
```

## 本地开发与构建

> Windows 环境下请顺序执行 `flutter` 命令（避免并发触发锁文件冲突）。

```powershell
# 获取依赖
flutter pub get

# 静态分析与测试
flutter analyze
flutter test

# 构建 Release APK (arm64-v8a，自动代码/资源压缩与符号剥离)
flutter build apk --release --target-platform android-arm64 `
  --obfuscate --split-debug-info=build/app/outputs/symbols

# 如已部署 Cloudflare Worker，可在构建时注入云端 API 地址：
flutter build apk --release --target-platform android-arm64 `
  --obfuscate --split-debug-info=build/app/outputs/symbols `
  --dart-define=SHUICHI_API_BASE=https://api.yourdomain.com
```

## Cloudflare Worker + D1 轻量后端

完整架构说明、表结构设计、国内自定义域名绑定与 GitHub Actions 零本地 Node 自动部署教程，请查阅：

- [Cloudflare Worker + D1 SQLite 实现与部署指南](docs/CLOUDFLARE_D1_GUIDE.md)
- [Worker 接口速查](worker/README.md)

## 问题反馈

- 建议在 App 右上角 **「池」→「复制诊断日志」** 获取已脱敏的运行日志后，前往 [GitHub Issues](https://github.com/Yyyy-tag/pool/issues) 反馈，或在启用云端服务后直接于 App 内提交。

## License

[MIT](LICENSE)
