<div align="center">
  <img src="assets/images/shuichi_logo.png" alt="水池 Pool Logo" width="108" />
  <h1>水池 · Pool</h1>
  <p><strong>面向河北水利电力学院 (HBWE) 的极简一体化校园 App</strong></p>
  <p>无广告 · 零隐私托管 · 离线秒开 · 开源免费</p>

  <p>
    <a href="https://github.com/Yyyy-tag/pool/releases/latest">
      <img src="https://img.shields.io/github/v/release/Yyyy-tag/pool?style=flat-square&label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=1565C0" alt="Latest Release" />
    </a>
    <img src="https://img.shields.io/badge/Android-arm64--v8a-059669?style=flat-square" alt="Android" />
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/License-MIT-64748B?style=flat-square" alt="MIT License" />
    </a>
  </p>

  <p>
    <a href="https://github.com/Yyyy-tag/pool/releases/latest"><strong>立即下载安装包 (GitHub Releases)</strong></a>
    &nbsp;·&nbsp;
    <a href="https://github.com/Yyyy-tag/pool/issues/new/choose"><strong>问题反馈与建议</strong></a>
  </p>
</div>

---

## 这是什么？

**水池 (Pool)** 是一款专为 **河北水利电力学院** 同学打造的轻量级校园聚合工具。  
把日常高频用到的**课表、空教室、成绩绩点、考试倒计时、四六级成绩单、中青二课、作息与校历**整合到一个极简顺手的应用里，打开即看、离线也能查。

## 核心功能一览

- **周课表 & 今日日程**：支持 11 节制一屏全览与今日日程双视图，左右滑切周、左上角滑动条带微震实时切周；内置冬/夏令与自定义作息预设，并自动抓取高清学校校历离线查看。
- **空教室秒查**：自动拉全全校空闲教室，支持 20 周滑动日期栏、按教学楼与楼层折叠收纳；输入 `4b4` 即可顺序前缀优先检索 4 号楼 B 栋 4 层，点击教室直接查看场地课表。
- **成绩绩点 & 考试倒计时**：大一至大四按年级直观切换学期，自动统计加权 GPA 与学分；将教务期末考试与四六级笔试统一排序倒计时。
- **英语四六级 (CET-4 / CET-6)**：内置中国教育考试网网页一键导入历史/当次成绩与分项详情，自动识别并保存高清电子成绩报告单（支持预览与导出至下载目录）。
- **中青二课**：直观查看必修/选修总分与各子类达标进度、学分来源明细及我的申报记录。
- **个性化与小细节**：支持自定义底部导航栏（2–5 项自由排序）、18 款高清矢量动态头像、右上角「池」快捷检查更新与一键反馈，还有退出登录下方的小彩蛋。

## 安装与上手

1. 前往 [**Releases 页面**](https://github.com/Yyyy-tag/pool/releases/latest) 下载最新的 `shuichi-v*.apk`（约 20 MB，支持主流 64 位安卓手机）。
2. 安装后使用 **正方教务系统学号与密码** 登录（支持「记住并自动续登」，也提供免登录的「离线体验演示」模式先逛逛）。
3. 首次使用若开学第一周日期略有偏差，可在课表右上角 **设置 → 学期第 1 周** 校准。
4. 后续有新版本时，App 内会自动提醒并支持**国内加速镜像一键下载**，无需手动翻找安装包。

## 隐私与安全承诺

- **所有校园数据直连官方服务器**：教务系统、中青二课、中国教育考试网的所有登录与查询请求，均由你的手机**直接连接官方接口**，不经过任何第三方中转。
- **凭证仅保存在本机硬件安全区**：学号、密码与登录态仅使用 Android Keystore / iOS Keychain 本地加密存储，绝不上传、绝不收集。
- **诊断日志自动脱敏**：通过 App 右上角「池」提交反馈或复制日志时，会自动过滤学号、Cookie、Token 等敏感字段。

## 常见问题

<details>
<summary><strong>1. 登录时提示跳转统一身份认证 (CAS) 怎么办？</strong></summary>

可在登录页或「我的 → 教务原版网页」中完成一次网页登录，回到教务首页后 App 会自动同步登录状态；平时开启自动续登后隔天会话过期也会自动无感恢复。
</details>

<details>
<summary><strong>2. 如何导入四六级成绩和电子成绩报告单？</strong></summary>

进入「学业 → 成绩」点击英语四六级区域的 **导入**，在内置官网页面正常登录中国教育考试网即可自动识别成绩；在成绩详情页可直接下载并保存电子成绩报告单。
</details>

<details>
<summary><strong>3. 遇到闪退、接口变动或有新功能想法去哪反馈？</strong></summary>

直接在 App 右上角点击 **「池」→「问题反馈与建议」** 即可免账号提交（默认附带已脱敏的诊断日志），也可以到 [GitHub Issues](https://github.com/Yyyy-tag/pool/issues) 留言。
</details>

---

<p align="center">
  <sub>开发者文档与架构说明见 <a href="PROJECT_HANDOFF.md">PROJECT_HANDOFF.md</a> · 本项目基于 <a href="LICENSE">MIT License</a> 开源</sub>
</p>
