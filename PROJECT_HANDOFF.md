# 水池 (Shuichi) — 项目交接与架构总览

> 面向 **河北水利电力学院 (HBWE)** 的一体化极简校园 App（Flutter Android + iOS）。
>
> - **当前版本**：`v2.1.28+36`（2026-12-19）
> - **GitHub 开源仓库**：`https://github.com/Yyyy-tag/pool`（**协作约定**：每次修改先本地验证与构建，经用户明确确认后再推送 GitHub 与发版）
> - **云端服务 & 后台看板**：`https://hbwepool.kdns.fr`（后台看板 `https://hbwepool.kdns.fr/admin`，支持自设管理密码、用户总量展示与设备明细清理、用户年级分布与各专业/班级使用人数统计、近半年日活热力图、可视化全局设置与一键镜像检测）
> - **工程目录**：`D:\Gemini workplace\hbwe_jwxt`
> - **最新安装包**：`D:\Gemini workplace\hbwe_jwxt\releases\shuichi-v2.1.28.apk`（`arm64-v8a` 直映模式 `extractNativeLibs=false` 最小手机实占空间 + 原生 Android Keystore AES-256-GCM + Impeller GLSL 液态玻璃着色器 + R8 压缩与符号剥离 + 竖屏锁定 + 固定 Release Keystore 签名；`/releases/`、`*.jks`、`android/key.properties` 均已 `.gitignore`）
> - **设计原图**：`D:\Gemini workplace\hbwe_jwxt\design_assets\`
> - **彩蛋源素材**：`D:\Gemini workplace\oiia_cat_loop\oiia_cat_loop_transparent.webm`（当前启用原版正常实现：`assets/easter_egg/oiia_loop.ogg` + `MediaPlayer` + 84 帧 `Ticker`；无限旋转版音频归档于 `D:\Gemini workplace\oiia_cat_loop\oiia_spin_loop.wav`）

---

## 1. 核心设计规范（后续开发务必严格保持）

- **Less is More × Liquid Glass（移植 `Kyant0/AndroidLiquidGlass` 光学与物理引擎）**：
  - 极简克制，不放多余解释文案、输入提示示例或免责声明；设置项仅保留简洁标题与右侧状态值。
  - **纯白干净画布 + 统一设计语言**：全局还原纯白清爽画布（`AppTheme.surfaceBg = #F7F8FA`，无彩色雾状底纹；课表柔光卡片已针对纯白背景重做微渐变+描边高对比度适配）；学业·成绩（`#1565C0`）、学业·考试（`#3949AB`）、中青二课（`#5E35B1`）顶部 Hero Banner 严格保持 **`172px` 三段式几何**（`AppTheme.heroBannerHeight`）。
  - **单 Pass Impeller GLSL 液态玻璃管线**：`shaders/liquid_glass.frag` + `lib/ui/liquid_glass/` 完整实现 `RoundedRectSDF`、`circleMap` 凸透镜折射、角落微色散、32-tap 黄金角 Vogel 螺旋高斯磨砂、色彩鲜活度 `vibrancy`、立体内外弯月面与 45° 双向 Fresnel 镜面高光；单 Ticker 240Hz 弹簧与 `easeOutQuart` 缓出曲线引擎（`liquid_glass_physics.dart`）驱动零死区 0px-slop 原始指针跟手。
  - **关键 Impeller `ImageFilter.shader` 工程红线（后续务必严守）**：
    1. 严禁使用 `ImageFilter.compose(outer: shader, inner: blur)`（Impeller 下采样会导致弹窗开关闪烁与底部灰条），统一使用纯单 Pass `ImageFilter.shader` 或纯硬件高斯磨砂 `useShader: false`。
    2. 严禁在着色器驱动的 `LiquidGlassSurface` 外层套 `Transform.scale / Transform.translate`（会导致 Impeller 背景采样 UV 偏移）；缩放与位移必须通过 `Stack` 直接子级 `Positioned(left, top, width, height)` 或内边距动画完成。
    3. `LiquidGlassSurface` 已将 `BackdropFilterLayer` 解耦至 `Stack` 底层独立叶子节点（非嵌套），并自动监听 `ModalRoute.of(context)?.animation` 与全部祖先 `ScrollableState.position`（解决弹窗内分段条/开关、路由滑动与嵌套滚动容器坐标偏移）。
  - **组件分工**：底部悬浮底栏外框采用统一柔滑硬件磨砂玻璃（`useShader: false`，零重影零边缘扭曲），按压/拖曳浮层水滴与分段选择（`饱满|柔光`、`成绩|考试`、`作息|校历`、`待考|已考`）、`LiquidToggle`、下拉刷新/同步/Toast 立体果冻胶囊（`LiquidJellyPill`）、弹窗/对话框保持真实 GLSL 液态折射；周次滑动条 `LiquidSlider` 使用晶透水滴模式（`useShader: false`）；各主页 `44px` 顶栏在 `Stack` 顶层后绘制，确保「此刻空闲」「回本周」「水池标」拖曳时浮于星期栏上方。
  - **翻页动画实时可交互**：`InteractivePageController` + `InteractivePageScrollPhysics`（`lib/ui/widgets/interactive_page_view.dart`）解除 Flutter `PageView` 惯性/过渡动画期间的 `IgnorePointer` 锁死，并采用高阻尼利落回弹曲线，翻页动画未结束时按钮即可即时点按不吞触控。
  - **课表右下角液态玻璃「回本周」、默认柔光 20 色无冲突配色与双页课程/教室详情**：默认启用「柔光」卡片风格（`UiPreferences.cardStyle = TimetableCardStyle.pastel`，含旧版本一次迁移），内置 20 色高区分度色板 + 互质步长无冲突分配（`AppTheme.buildCourseColorMap`）确保 20 门以内课程零重复配色；非本周时在课表右下角悬浮真 GLSL 液态玻璃「回本周」胶囊（`Positioned` 平移 + `repaint` 绑定零偏移）；点击课程弹出双页滑动液态玻璃详情（第 1 页「课程详情」展示节次与课程信息，左滑第 2 页「教室详情」无缝展示 `RoomDetailContent` 完整场地课表并仅在对应节段行高亮本节课与节数，支持顶部 `课程详情 | 教室详情` 分段条联动及列表顶部下拉退出）。
  - **空教室过滤、时段阴影、「定位教室」、切换保位滚动与精简星期栏**：自动过滤无效/虚拟占位场地（`网络学习`、`校内普通教室`、`校内机房`、`校园`）、外校场地（`沧州师院`）及`高新区校区`/`7号楼`（同步清洗解析层与本地缓存）；加深左侧节段按钮立体阴影；切换时段或刷新时保持列表挂载与滚动位置记忆，不回顶；当前时段有课或下课后 10 分钟内，顶栏「此刻空闲」自动变为紫色「定位教室」，一键定位上课教室并打开当天场地课表详情；场地课表标题栏明确显示当天星期，下方切换栏精简为 `一 二 三 四 五 六 日`。
  - **中青二课证明材料上传与学分规则**：通过 `MainActivity.kt` 原生 SAF 文件选择器桥接 `AndroidWebViewController.setOnShowFileSelector`，完整修复中青二课及所有内置网页 `<input type="file">` 上传证明材料；学分进度严格执行「必修每项需修满 1 分、选修总计修够 1 分」。
  - **精简更新日志与免手动同步**：`.github/scripts/generate_release_notes.dart` 仅输出简洁单行主要更新；Cloudflare Worker 自动比对 GitHub 最新 Release 并在 API 限流时回退 Atom/页面解析同步更新日志；应用内更新界面隐藏镜像/线路字样，后台仍静默优先高速通道并自动回退。
  - **导航栏、成绩页与考试页极简收敛**：导航栏设置合并为实时可交互底栏预览 + 单列表 `LiquidToggle`（单次震动、切换不让整行变暗）+ 拖拽排序；成绩页移除四六级卡片/筛选项与「搜索课程」输入框（四六级成绩 UI 完整归档保留至 `lib/ui/screens/cet_grades_backup.dart`，连同 `cet_webview_screen.dart` / `cet_parser.dart` / `models/cet.dart` 备用，待后续打磨后重新启用）；考试页移除学期选择器，保留通栏 `待考 | 已考` 液态玻璃分段条。
- **全板块统一 `44px` 顶栏与「池」按钮**：
  - 5 个主板块（课表 / 空教室 / 学业 / 二课 / 我的）顶栏严格 `44px`，右上角固定像素位置放置汉字按钮「池」（`lib/ui/widgets/shuichi_hub_button.dart`），切换板块 0.0px 零抖动。
  - 点击「池」呼出水池中心 Sheet（GitHub 开源仓库 `Yyyy-tag/pool`、问题反馈与建议、应用内直下更新、可选校园公告、脱敏诊断日志一键复制）；问题反馈页采用四列对称分类胶囊与内置字数计数卡片，提交成功后在液态玻璃弹窗内丝滑切换为透明敬礼握手猫动图（`assets/easter_egg/salute_cat.webp`，207 KB 43 帧 24fps 独立全画幅 `disposal=1, blend=1` 无重影透明动态 WebP）与致谢文案「感谢反馈，水池会记住你的贡献」。客户端内置 `HubCloudService`（Cloudflare Worker + D1 SQLite 与 GitHub Releases 双模式）与 `AppUpdateService` + `AppUpdateDialog` + Android 原生 `cn.edu.hbwe.shuichi/updater`（应用内流式下载进度/网速显示、静默高速通道自动回退 GitHub 原链、APK 魔数与体积校验、本地缓存复用、未知来源权限引导与返回自动拉起系统安装器）。
- **一体化下拉刷新与同步提示**：
  - 全局使用 `ShuichiRefreshWrapper` 与 `SyncStatusBar` 协同（`ShuichiRefreshCoordinator` 去重）。
  - 下拉及上拉取消时页面锁定不动；拉满震动提示「松手刷新」→「正在同步...」→「已同步」→ 平滑向上收回。
  - `SyncStatusBar` 在课表/空教室页自动下移至 `top: 90`（空教室 `left: 64`），**永不遮挡星期栏与左侧节段栏**。
- **品牌图标与动态头像**：
  - App 图标基于 `Pool Logo Simple.svg`（青蓝泳池瓷砖网格 + 纯白几何 `pool` 字标）生成 Android API 26+ 纯矢量自适应图标（`mipmap-anydpi-v26/ic_launcher.xml` + `drawable/ic_launcher_background.xml` / `ic_launcher_foreground.xml`）及全密度 `mipmap-*/ic_launcher.png` 与 `assets/images/shuichi_logo.png`。
  - 「我的」页支持 18 款精选 `TelegramAnimatedEmoji` 原始 `.tgs` 纯矢量 Lottie 动画头像（普通表情 `17, 23, 48, 54, 65, 123, 130, 128, 207, 218, 237` + 鸭子表情 `2, 6, 8, 11, 12, 19, 20`，全部合计仅 **275 KB**），由 `ShuichiTgsAvatar` 以 `FrameRate.max` 满帧原速纯透明矢量渲染并做内外边框隔离，零黑边零慢放，点击头像即可切换并持久化至 `UiPreferences.avatarId`。

---

## 2. 功能模块与已验证协议

### 2.1 正方教务系统 (`https://jwxt.hbwe.edu.cn/jwglxt`)
- **鉴权与防风控**：
  - `PersistCookieJar` 持久化 Cookie + `flutter_secure_storage` 本地加密保存学号密码，RSA（PKCS#1 v1.5）加密登录（`lib/core/rsa_encryptor.dart`）。
  - **Cookie 路径去重**：导入/导出均统一规范至 `/jwglxt` 路径，新登录前清空旧主机 Cookie，彻底根治 `/` 与 `/jwglxt` 双 `JSESSIONID` 碰撞导致的循环续登。
  - **隔天自动续登 & 防循环续登闭环**：
    - `_DeduplicatingJwxtCookieJar` 包装 `PersistCookieJar`，写入与读取时严格按目标主机去重（`route` 固定 `/`、会话 `JSESSIONID` 统一 host-only `/jwglxt`，并在初始化时自动清洗历史残留的 `.domains` 与 `/jwglxt/` 重复路径），彻底杜绝请求携带双 `JSESSIONID` 导致每次同步都续登。
    - `syncAllRealtime()` 仅以课表接口为唯一会话探针；课表成功即确认会话有效，随后考试/成绩/筛选次级模块以 `allowAutoRelogin: false` 并行容错拉取（单模块暂不可用或 302 绝不误触发静默续登或清空有效 Cookie）；15 秒内已确认会话有效时遇单点 302 亦先校验首页而非盲目续登。
    - 关闭「自动续登」开关仅关闭自动续登标志，不再误删 Keystore 加密保存的学号密码，重新打开即生效。
    - 受保护接口会话过期返回 `302` 或跳转 CAS 时统一识别为 `SessionExpiredException` 并触发单飞静默续登（`90s` 冷却 + 每日上限 6 次 + 鉴权失败 `30min` 退避，弱网异常不消耗次数）；仅直连登录页本身强跳 CAS 才报 CAS 异常。
    - **原生 Android `CookieManager` 桥接**（`MainActivity.kt` `cn.edu.hbwe.shuichi/cookies` + `lib/services/native_cookie_helper.dart`）：打开「教务原版网页」前主动校验/刷新过期会话，注入前先 `removeAllCookies` + 清除 WebView HTTP 缓存，登录回到教务首页后完整回写含 `HttpOnly` 的 `JSESSIONID` 至 Dio。
- **冷启动零掉帧与极简轻量化**：
  - `MainShell` 懒挂载页签（冷启动仅构建默认页签，未访问页签零构建/零请求/零 OIIA 13MB 贴图解码），已访问页签用 `TickerMode` + `RepaintBoundary` 隔离；`AppController.bootstrap()` 并行读取基础配置并两阶段异步水合次级缓存（CET 报告单改用 16KB 异步文件头校验，零主线程同步 IO），网络同步延后至首帧渲染完成后执行；`MainActivity.ensureOiiaLoaded` 切至后台线程；`ImageCache` 限制 36MB 上限。
  - **包体与缓存压缩**：移除未使用的 `cupertino_icons` 与 `intl`（改用零依赖 `ShuichiTimeFormat`），压缩 `shuichi_logo.png`、CET 报告单预览（1280px JPEG 88）与校历图（1400px JPEG 85）；空教室与场地课表大缓存迁出 `SharedPreferences` 至临时目录并 LRU 自动裁剪、自动清理孤儿文件；「我的」页提供带实时体积展示的一键「清理缓存」；Android 启用 R8 `isMinifyEnabled`/`isShrinkResources`、`resourceConfigurations` 裁剪与 `arm64-v8a` 符号剥离构建。
- **年级化入学至毕业学期**：
  - `JwxtConstants.inferEnrollmentYear()` 依据 `gradeYear` / `studentId` / `className` 推断入学年份；全局学期统一展示为 **`大一上学期` ~ `大四下学期`**，且 `TermPickerSheet` 仅列出入学到毕业的学期选项并标记「当前」。
- **课表** (`lib/ui/screens/timetable_screen.dart`)：
  - 11 节制（`1-2`, `3-4`, `5` 上午 `11:30-12:15`, `6-7`, `8-9`, `10-11`；45m/5m/15m；冬令 14:00/19:00，夏令 14:30/19:30），支持左右滑动切周、左上角 `showWeekSliderSheet` 微震滑动条实时切周、一屏全览、持久化自定义作息预设；**「周课表 / 今日日程」视图切换状态持久化至 `UiPreferences.timetableAgendaMode`**。
  - 星期栏左侧月份跟随当日日期，其他周跟随离当日最近的星期（`JwxtConstants.monthClosestTo`）。
  - **「学期第 1 周」日期校准已整合至「课表设置」Sheet**（不再占用「我的」页入口）。
- **作息与校历** (`lib/ui/screens/schedule_settings_screen.dart` + `lib/ui/widgets/calendar_webview_crawler.dart` + `lib/services/school_calendar_service.dart` + `lib/ui/screens/school_calendar_webview_screen.dart`)：
  - 左右分段切换并支持 `PageView` 滑动（左：**作息时间**，右：**学校校历**）。
  - **后台真实 WebView 自动抓取**：进入学校校历页或下拉刷新时，通过隐藏的 Chrome WebView 自动访问 `https://jiaowu.hbwe.edu.cn/xl.htm` 并依次巡航各年页面抓取高清校历图；按年份折叠收纳并带宽高校验、字节去重与页面顺序保留，不额外标注春/秋季。
- **空教室** (`lib/ui/screens/empty_room_screen.dart` + `lib/models/empty_room.dart`)：
  - 每页 500 条自动翻页拉全；星期栏支持 `PageView` 20 周左右滑周，**划周后在点击具体日期前不改变当前空闲教室**；左侧月份严格随所选日期及离所选日期最近的星期变化。
  - 左侧竖向节段栏宽度 **`64px`**，仅展示竖排节段数字；楼栋（`A栋/B栋/C栋` 默认收起）与楼层均具备 `AnimatedSize` + `AnimatedRotation` 展开收纳动画。
  - **顺序前缀优先搜索**：`EmptyRoomItem.canonicalSearchKey` + `searchMatchRank()` 确保输入 `4` 优先按 `A/B/C` 显示 4 号楼教室，输入 `4b4` 优先显示 4 号楼 B 栋 4 层教室；搜索时覆盖全校教室目录缓存，点击可查看实时/缓存场地课表。

### 2.2 学业与四六级 CET-4 / CET-6 (`grades_screen.dart` / `exams_screen.dart` / `cet_webview_screen.dart`)
- 合并「成绩」与「考试」，支持 `PageView` 左右滑动切换。
- **四六级官网抓取**（`lib/services/cet_parser.dart` + `lib/ui/screens/cet_webview_screen.dart`）：
  - 支持中国教育考试网当次成绩（`cjcx.neea.edu.cn/html1/folder/21083/9970-1.htm`）、历史成绩（`cjcx.neea.edu.cn/html1/folder/21033/653-1.htm`）与报名/准考证（`cet-bm.neea.edu.cn`）；用户直接在内置 WebView 中完成官网登录与验证（无任何反爬绕过）。
  - 被动拦截顶层与同源 `iframe` 的 `fetch`/`XHR` JSON、结构化表格行、移动端卡片块与 PDF.js 文本层；严格过滤「四、六级」标题与「满分710/425」说明文本，杜绝串行误识别。
  - **时间与分项全覆盖抓取**：`CetParser` 同时支持 JSON（含 `SCO_LC/SCO_RD/SCO_RC/SCO_WT/SCO_W_T`、嵌套 `score` 对象、请求 URL 参数及 15 位准考证/报告单编号反推考试时间）、表头映射横表、键值详情纵表与多行文本防断行解析；WebView 捕获到新数据时立即自动持久化，返回不丢数据。
  - **电子成绩报告单下载与严格防串号绑定**：移除 `fetch` 对随机站点图片抓取，仅捕获官方 PDF 或符合 A4 竖版比例（`0.95 <= h/w <= 1.95`、`w >= 420 && h >= 480`）的报告单图像，杜绝抓取「中国教育考试网」顶部宽横幅；启动时自动清理历史缓存中的非法横幅图；下载 PDF/URL 时自动解析 15 位报告单/准考证号与科目级别，`attachReportFilesWithMatch` 严格校验 `CetLevel` 与编号一致（四级绝不串绑六级，并支持自动归档到对应科目）；Android 端通过原生 `PdfRenderer` 渲染高清预览图并支持 `FileProvider` 查看与 `MediaStore` 导出。
  - **精简导入流程与排版**：成绩页统一「导入」入口默认直达「历史成绩（含报告单）」，WebView 移除重复刷新/手动识别按钮与冗余「完成」按钮，顶部单行引导在捕获后自动切为绿色完成条；支持从单条成绩详情直达定向下载报告单。精简 CET-4/CET-6 双栏最高分卡片与折叠历史记录，独立三列展示听/读/写译分项进度条。
  - 考试页将抓取到的四六级考试安排与教务期末考试按时间统一排序，共享倒计时 Banner 与待考/已考统计。

### 2.3 中青二课 (`https://frant.zq2ke.com` / API `https://api.zq2ke.com`)
- **鉴权**：Pinia 持久化在 `localStorage["userInfo"]`（JSON 含 `token`、`user.userNo`、`user.userName`）；请求头为原始 **`Authorization: <token>`**（**无 `Bearer ` 前缀**）。
- **核心接口**：
  - `GET /app/h5/student/creditDetails` → 总分、无效分及 `creditCategoryDetailsList`（必修/选修与子类）
  - `GET /app/h5/studentTranscript/type/grades?categoryId=...&bizType=&pageNum=1&pageSize=100` → 各分类学分来源明细
  - `GET /app/h5/creditRecord/page?pageNum=1&pageSize=100` → 全局流水兜底
  - `GET /app/h5/projectApplication/declarationRecords?studentNo=<userNo>` → 我的申报记录
- Banner 右上角「我的」直达 `https://frant.zq2ke.com/#/mine`；「我的」页亦提供「二课原版网页」入口。

### 2.4 全应用统一网页返回逻辑 (`lib/ui/widgets/shuichi_web_helpers.dart`)
- 全部 3 个内置网页（`WebViewPortalScreen` / `Zq2keWebViewScreen` / `CetWebViewScreen`）统一接入 `ShuichiWebBackGuard` + `ShuichiWebLeading` + `ShuichiWebBottomBar`：
  - 自动改写 `window.open` 与 `target="_blank"` 为页内跳转（确保详情/成绩单不丢页）。
  - 系统返回键与顶栏 `←` 均优先页内后退，**内置重定向回弹防死循环保护**（1.5s 内回退后仍停留在同一 URL 或处于 CAS 跳转页时直接退出回水池）；顶栏 `×` 随时一键关闭返回 App。

### 2.5 「我的」页与 OIIA 小猫彩蛋
- 已移除校园卡模块（旧版底栏配置自动平滑迁移）；交互式自定义底栏支持 2–5 项增删拖拽，「我的」永久锁定最右侧。
- 退出登录下方内置透明背景 OIIA 小猫彩蛋（`lib/ui/widgets/oiia_cat_easter_egg.dart` + `assets/easter_egg/oiia_sheet.webp` / `oiia_wu.wav` / `oiia_loop.ogg` + `MainActivity.kt` 原生 `SoundPool`/`MediaPlayer`/`Vibrator`）：
  - **原版正常实现（当前启用）**：点击触发零延迟 `wu!` 音效与震动并旋转，长按拖拽悬停手指上方，通过 `MediaPlayer(oiia_loop.ogg)` 与 84 帧 30fps `Ticker` 流畅播放。
  - **无限旋转版音频存档**：`D:\Gemini workplace\oiia_cat_loop\oiia_spin_loop.wav`（3.20s `wuiiaioiiiiai + wuiiaioiiiia~`）。

---

## 3. 核心目录速查

```text
lib/
├── core/
│   ├── app_theme.dart                # 主题色板、172px 纯色 Banner 常量
│   ├── bitmask_utils.dart            # 正方周次/节次位掩码与当前周计算
│   ├── constants.dart                # 版本号、官网 URL、入学年推断、年级学期、monthClosestTo
│   └── rsa_encryptor.dart            # 正方登录 PKCS#1 v1.5 RSA 加密
├── models/
│   ├── cet_data.dart                 # CET-4/6 成绩/考试/成绩单图片模型与字段级合并
│   ├── empty_room.dart               # 空教室分组、顺序前缀检索 searchMatchRank、场地课表
│   ├── school_calendar.dart          # 校历本地缓存项模型
│   └── ...                           # course_item / exam_item / grade_item / schedule_config / second_class / sync_status / user_session
├── services/
│   ├── cet_parser.dart               # NEEA JSON/JSONP + 表格/卡片/文本层高精度解析器
│   ├── jwxt_client.dart              # 正方客户端（Cookie 去重、每日限 1 次续登、CAS 识别）
│   ├── jwxt_parser.dart              # 正方 HTML/JSON 解析器
│   ├── local_cache.dart              # SharedPreferences 离线快照缓存
│   ├── school_calendar_service.dart  # jiaowu.hbwe.edu.cn/xl.htm 增量抓取与图片缓存
│   ├── secure_vault.dart             # Keystore/Keychain 凭证与每日续登日期存储
│   └── zq2ke_client.dart             # 中青二课 API 客户端
├── state/
│   └── app_controller.dart           # 全局 ChangeNotifier 状态控制器
├── ui/
│   ├── liquid_glass/                 # Kyant0 液态玻璃引擎（shader/physics/surface/bottom_tabs/button/slider/toggle/segmented/sheet_dialog/ambient_backdrop）
│   ├── screens/                      # main_shell / timetable / empty_room / academics / grades / exams / second_class / profile / schedule_settings / webview_portal / zq2ke_webview / cet_webview / navbar_settings / login
│   └── widgets/                      # shuichi_hub_button / shuichi_refresh_wrapper / sync_status_bar / shuichi_web_helpers / zoom_image_viewer / term_picker_sheet / room_detail_sheet / oiia_cat_easter_egg / captcha_dialog
shaders/
└── liquid_glass.frag                 # Impeller GPU 液态玻璃片元着色器（SDF 凸透镜折射 + 7 波段色散 + 模糊 + 镜面高光）
```

---

## 4. 构建、测试与已知注意事项

```powershell
# 注意：Windows 下禁止并发执行多条 flutter 命令（会触发 cache/lockfile 死锁），请顺序执行：
flutter --suppress-analytics --no-version-check pub get --offline
flutter --suppress-analytics --no-version-check analyze --no-pub
flutter --suppress-analytics --no-version-check test --no-pub
flutter --suppress-analytics --no-version-check build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=build/app/outputs/symbols --no-pub
```

- `android/gradle.properties` 已配置 `kotlin.incremental=false`，避免 C/D 跨盘符增量缓存报错。
- 截至 `v2.1.28+36`：`flutter analyze --no-pub` **0 issues**，`flutter test --no-pub` **51 / 51 全部通过**。

## 5. 云端扩展、iOS 适配与后续运维
- **Cloudflare Worker + D1 SQLite 云服务（`worker/` + `docs/CLOUDFLARE_D1_GUIDE.md`）**：已完整实现 D1 建表迁移（`0001_init.sql` / `0002_admin_auth.sql` / `0003_install_demographics.sql`，含 `installs` 年级/院系/专业/班级匿名群体分布统计、`daily_active` / `feedbacks` / `releases` / `announcements` / `remote_config` / `rate_limits`）、边缘缓存更新检查、匿名日活与年级/专业/班级分布看板、免账号应用内反馈（可选自动转发 GitHub Issue）及 GitHub Actions 自动部署工作流（`.github/workflows/deploy-worker.yml`）。
- **iOS 原生适配与无签名 IPA 自动构建（`ios/Runner/` + `.github/workflows/release-apk.yml`）**：完整实现 iOS `AppDelegate.swift` 五大原生桥接（Keychain 安全存储、WKWebView Cookie 同步、PDFKit 渲染与系统分享/「文件」App 导出、IDFV 匿名去重标识、Taptic Engine 震动与音效）、全尺寸矢量应用图标（1024px RGB 无透明通道）及中文 `Info.plist`（含 `hbwe.edu.cn` ATS 兼容与相册/相机权限说明）；推送 `v*` Tag 或手动触发 `.github/workflows/release-apk.yml` 时，GitHub Actions 并行在 `ubuntu-latest` 与免费 `macos-latest` 构建 `shuichi-vX.Y.Z.apk` 与 `shuichi-vX.Y.Z-unsigned.ipa` 并一同发布至 GitHub Releases（供 SideStore / AltStore / Sideloadly / 个人证书自签安装）。
- **CET 官网真机持续调优**：若中国教育考试网后续改版导致特定页面字段名变更，可在「水池中心 -> 复制诊断日志」或 `CetParser` 中补充新字段映射并回归单元测试。
