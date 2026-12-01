# AI-HUB（com.dsh.mobile）安卓客户端 UI 参考

> 目标读者：要在 HarmonyOS（ArkUI）上重做同一个客户端的人。本文描述**现有安卓版长什么样、说什么话**，
> 以便鸿蒙版可以直接照抄信息架构与文案，而不必重新设计。

| 项 | 值 |
| --- | --- |
| 应用名（界面内） | AI-HUB（JS 内 `onboarding.heroTitle` = `AI-HUB`） |
| 包名 | `com.dsh.mobile` |
| versionName / nativeBuild | `0.5.107` / `523` |
| JS 运行时 | React Native + Hermes（bundle 43.7 MB，bytecode v99，`runtimeVersion` 178，`embeddedOtaId` 420） |
| 配对端 | 电脑上的 DeepSeek Harness（DSH）+ 其「移动端」插件 |
| 语言 | zh-Hans / zh-Hant / en / ja / ko / de / es / fr / pt / ru / tr（11 套） |

## 0. 数据来源与可信度

**怎么来的**：`_apk/res/` 被混淆成扁平文件名、`resources.arsc` 里只有 AppCompat 等库资源，
`values-zh-rCN/strings.xml` 之类**根本不存在**——这个 App 的所有界面文字都在 JS bundle 里。
本机对 `_apk/assets/index.android.bundle` 的 Hermes 字符串表与对象字面量做了解析，
共得到 **4999 个 i18n key**（其中 4810 个有 zh-Hans、4782 个有英文），按 key 分组如下文。

**所以**：

- 第 2 章的中文/英文都是**逐字取到的实际文案**，不是翻译、不是意译；键名就是代码里的键名，可直接当资源 key 用。
- 第 3 章的数值（字号、圆角、间距、颜色值）是从代码里的样式对象**统计得到的观测值**，
  反映的是「这个 App 实际用了哪些值、各用了多少次」，但没法精确到「某个组件用了哪个」。
- **拿不到的东西**（不要以为是漏了）：图标名（bundle 里没有 Ionicons/MaterialIcons 字形表，只有 2 个疑似名字），
  动画参数（只有静态样式，没有时长/曲线常量），精确像素布局与颜色归属。这些请在鸿蒙版里自行定一套，
  不要照抄本文之外的东西。
- 一份 bundle 里还混进了第三方库（PDF.js 的 cmaps、Vant 组件文案等），已排除；
  下文所有 key 都属于 App 自己的命名空间。

## 1. 信息架构与屏幕清单

### 1.1 整体结构

**没有底部 Tab 栏。**主框架是**左侧抽屉（drawer）+ 内容区**：抽屉里三视图（会话 / 工作区 / 已归档），
顶部一排圆形入口图标，桌面端宽屏时抽屉可常驻为侧边栏（`drawer.sidebar`），
并有一条可收起的「侧轨」（`edgeRail`，贴在屏幕左右边缘的圆钮，展开后是一列快捷入口）。

```text
首次启动 → 引导（欢迎 → 怎么拿配对信息 → 扫码配对 → 绑定成功，4 步）
                     │
                     ▼
主框架（抽屉 + 内容区）
 ├─ 抽屉：◐ 主题切换 · 会话/工作区/已归档 三视图 · 搜索 · 视图选项(分组/排序)
 │        顶部图标：公告 · 收藏 · 无限画布 · 统计 · 定时任务 · 设置
 ├─ 会话列表（按工作区分组 / 按时间分组，含「关注会话」区）
 ├─ 对话页（核心）：消息流 + 输入器 + 顶部菜单 + 右侧/底部各种卡片
 ├─ 设备管理 → 单设备页 → 网络(线路)/插件/宿主设置/已授权手机
 └─ 设置 → 个性化 · 语言 · 设备 · 模型/渠道 · 扩展 · 提醒与输入 · 隐私
            · 清理 · 语音 · 本机 Agent · 调试 · 更新 · 订阅 · 关于
```

### 1.2 屏幕总表

| # | 屏幕 / 路由 | 入口 | 用途 | 空态 / 加载 / 错误 |
| --- | --- | --- | --- | --- |
| 1 | 引导·欢迎 `onboarding.step.welcome` | 首启 | 品牌页：AI-HUB 大标题 + 副标题 + 3 条卖点 + 检查更新/发邮件 | — |
| 2 | 引导·怎么拿到配对信息 `onboarding.setup.title` | 上一步 | 四张步骤卡（装插件 / 打开配置页 / 配网络 / 回手机扫码） | — |
| 3 | 引导·扫码配对 `onboarding.fill.title` | 上一步 | 相机取景框 + 扫码/相册/全屏扫码 + 线路探测进度列表 | `pair.scanTapToStart` 点击启动相机；`pair.scanHint` 取景提示 |
| 4 | 引导·绑定成功 `onboarding.done.title` | 扫码成功 | 设备命名输入 + 完成 | `onboarding.done.subtitle` 说明留空也行 |
| 5 | 主框架·抽屉 `drawer.*` | 左滑/按钮 | 三视图切换、搜索、会话列表、顶部图标入口 | `drawer.empty` 暂无会话；`drawer.emptySearch` 无匹配 |
| 6 | 会话列表（会话视图） | 抽屉默认 | 按工作区分组 + 「关注会话」置顶区 + 时间分组 | `drawer.loading` 正在加载；下拉刷新提示 |
| 7 | 会话列表（工作区视图）`drawer.view.workspaces` | 抽屉切换 | 工作区（目录）列表 + 每个工作区下的会话数 | `drawer.workspace` 相关空态 |
| 8 | 会话列表（已归档）`drawer.view.archived` | 抽屉切换 | 归档会话，可取消归档/删除 | `drawer.archived.empty` 没有已归档的会话 |
| 9 | 对话页 `chat.*` | 点会话/新建 | 消息流、输入器、工具调用卡、审批/提问卡、产物与文件 | 离线横幅、`chat.screen.sessionNotReady`、流式加载历史 |
| 10 | 新建会话 `sessions.newChat.title` | ＋ | 选设备 + 选工作区（目录） | `sessions.newChat.offline` 离线设备不可选 |
| 11 | 设备管理 `devices.title` | 设置/抽屉 | 已配对设备列表 + 添加设备 | `devices.paired.emptyTitle` 还没有配对设备 |
| 12 | 扫码添加设备 `devices.scan.title` | 设备页＋ | 取景框扫电脑二维码 | `devices.scan.modalHint` 把二维码放进框内 |
| 13 | 单设备·网络 `devices.network.*` | 设备卡 | 线路选择（自动/直连/局域网/中转/Cloudflare/P2P/TCP/隧道/第三方/IPv6）+ 一键测线路 | `devices.state.offline` 离线；体检徽标 |
| 14 | 单设备·插件 `devices.plugin.*` | 设备卡 | 移动端插件版本、重连中转、重启后台服务、重生配对码、吊销授权 | 各类确认对话框 |
| 15 | 单设备·宿主设置 `devices.host.*` | 设备卡 | 宿主的所有设置项（就地编辑，密钥只写不读） | `host.namespacesEmpty` 还没有设置项 |
| 16 | 已授权的手机 `trust.devices.pageTitle` | 设备/隐私 | 这台电脑上还连着哪些手机，逐台撤销 | `trust.devices.empty` 还没有别的已授权设备 |
| 17 | 换新手机 `devices.sync.*` | 设备页 | 导出码/导入码在两台手机间搬设备 | `devices.sync.reason.offline` 电脑离线了 |
| 18 | 设置 `settings.title` | 抽屉齿轮 | 五个分组共十余行 | — |
| 19 | 个性化 `settings.brand.title` | 设置 | 主题、字号、对话背景图、侧栏 Logo 与名称 | 带对话页实时预览 |
| 20 | 语言 `settings.language.pageTitle` | 设置 | 跟随系统 + 11 种语言 | `settings.language.systemSummary` 跟随系统 · {language} |
| 21 | 模型管理 / 渠道管理 `models.*` `settings.channels.title` | 设置 | 渠道增删、模型逐个开关、推理等级 | `models.*` 空态与获取失败重试 |
| 22 | 技能 `skills.*` / Agent 预设 `presets.*` | 设置/宿主 | 技能列表、编辑 Markdown、回收站；预设设为默认 | `skills.empty` / `misc.preset.managerEmpty` |
| 23 | 定时任务 `timers.title` | 抽屉 | 按设备分组的自动化任务、下次运行时间 | `timers.empty` / `timers.noDevice` |
| 24 | 统计 `stats.title` | 抽屉 | KPI、热力图、模型用量、会话排行 | `stats.error.title` 统计没取到 |
| 25 | 收藏夹 `bookmarks.title` | 抽屉 | 收藏的消息/内容，可搜索、打标签、导出 | `bookmarks.empty` 还没有收藏 |
| 26 | 收件箱 / 文件转发 `misc.share.inbox.title` | 分享进入 | 别的 App 分享进来的内容先落这里再转发到设备 | `misc.share.inbox.empty` 还没有分享进来的内容 |
| 27 | 运行时间线 `runTimeline.title` | 对话内 | 一轮里每一步的时序回看 | `runTimeline.empty.title` 还没有可回看的运行记录 |
| 28 | 本次产出 `artifacts.title` | 对话内 | 这一轮产出的文件清单，可打包 | `artifacts.empty` 这次还没有产出 |
| 29 | 内置浏览器 `previewBrowser.title` | 对话内链接 | 地址栏 + 网页 + 批注 | `previewBrowser.idleHint` 输入网址或端口 |
| 30 | 调试面板 `settings.debug.title` | 设置 | 手动记录 UI/网络现场并上报 | `settings.debug.idle` 还没开始记录 |
| 31 | 反馈 `feedback.title` | 设置/侧轨 | 写反馈、带附件、查看官方回复 | `feedback.listEmpty` 还没有反馈 |
| 32 | 关于 `about.title` / 应用更新 `settings.update.title` | 设置 | 作者自述；检查更新、下载、安装 | `update.history.empty` 还没有更新记录 |

### 1.3 每个屏幕的构成（复刻时按这个搭）

**抽屉（主框架左侧）**

- 顶部：设置名称与 Logo（可自定义）、主题切换（深/浅）、收起按钮；
- 三视图分段控件：会话 / 工作区 / 已归档；一行搜索框；「视图选项」按钮（分组方式、排序方式：最近更新 / 手动排序）；
- 列表上方是「关注会话」区（按需展开层级），下面是按时间分组（过去 7 天 / 更早），每组小标题为 sticky；
- 会话行：标题 + 状态点 + 工作区名 + 预览 + 相对时间；置顶行单独一组；
- 行操作：右滑归档、长按/三点菜单（置顶、重命名、标签、复制 Session ID、归档、删除）；批量多选进入选择模式；
- 底部一排圆形入口：公告、收藏、无限画布、统计、定时任务、设置（`drawer.logo.*`）。

**会话列表**

- 分组标题来自工作区名；工作区视图显示目录与「默认工作区」；
- 每行：首行标题（未命名则显示「会话」）、右侧相对时间；第二行工作区路径或预览；末尾状态点（运行中/等待阅读/失败）；
- 「关注会话」区里会写「等了 12 分钟」「停了 2 小时」这类等待/停滞提示，并可「再展开一档」；
- 空态：`drawer.empty`；搜索空态：`drawer.emptySearch`；加载：`drawer.loading`；
- 归档后弹 toast（可撤销），筛选已归档的入口在 toast 里（`sessions.archive.toastText` + `toastFilter` + `toastOr` + `toastUndo`）。

**对话页**

- 顶部：返回/抽屉按钮、会话标题（点开出会话目录）、右侧「这一页的操作」菜单（重命名、分享、搜索消息、分支等）；
- 正文：消息流按角色左/右分栏；AI 侧是满宽或近似满宽的分组卡片（内含 Markdown、代码块、工具调用行、卡片）；
- 用户消息：右对齐气泡，气泡下有小号状态行（发送中… / 已发送 / 已交给 AI / 等待网络 / 发送失败 + 立即重试）；
- 流式期间：顶部/底部有「正在处理 · 已执行 N 秒」类进度条与可点开的阶段列表；
- 输入器：附件按钮、模型选择、权限模式 chip、推理等级、计划模式 chip、麦克风、发送/停止；上方是待发队列与引用条；
- 空对话：hero 标题 + 「选择工作区」+ 输入器占位符（`chat.hero.*`、`chat.composer.placeholderHero`）。

**设置**

- 分组卡片式列表：外观 / 设备 / 提醒与输入 / 更新与维护 / 订阅；
- 行样式：左标题 + 右摘要或值；开关行右侧为 Switch；导航行右侧为 chevron；
- 数值/选项在独立 sheet 或子页里改；危险操作二次确认（Alert）。

**设备管理 · 单设备**

- 设备卡：名称、备注、在线状态、通道标签、当前线路；
- 分区：网络（线路选择与检测）、插件（版本/重连/重启/重生成配对码/吊销）、宿主设置（就地编辑）、已授权手机；
- 网络页每行是「线路名 + 摘要」，点开可填地址；底部「一键测试网络线路」。

**引导 / 配对**

- 步骤条在顶部（欢迎 / 怎么拿到配对信息 / 扫码配对 / 绑定成功）；
- 扫码页：取景框 + 「扫到就自动配对」+ 相册/全屏备选 + 正在配对动效；
- 线路探测列表：直连/局域网/中转/Cloudflare/P2P/TCP/隧道/第三方/IPv6 每行一个状态（未配置/检测中…/已连通/不通）；
- 失败页：一句人话结论 + 三种最常见原因 + 「重启 DSH」提示 + 重新扫/再试一次 + 遇到问题（微信群）。

## 2. 中英文文案（按界面分组）

下表每行是 bundle 里的一个 i18n key；中文列是该 App 在 zh-Hans 下**实际显示的字**。
`{xxx}` 是插值占位。标「—」表示该 key 没有英文（少数只在中文端存在）。

### 2.1 通用动作与状态（任何页面都会用到）

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **基础动作** | — |
| `common.all` | '全部' | 'All' |
| `common.back` | '上一步' | 'Back' |
| `common.backA11y` | '返回' | 'Back' |
| `common.cancel` | '取消' | 'Cancel' |
| `common.close` | '关闭' | 'Close' |
| `common.confirm` | '确定' | 'OK' |
| `common.copied` | '已复制' | 'Copied' |
| `common.copy` | '复制' | 'Copy' |
| `common.copyAsMarkdown` | '复制为 Markdown' | 'Copy as Markdown' |
| `common.daysAgo` | '{count} 天前' | '{count} d ago' |
| `common.delete` | '删除' | 'Delete' |
| `common.done` | '完成' | 'Done' |
| `common.edit` | '编辑' | 'Edit' |
| `common.gotIt` | '知道了' | 'Got it' |
| `common.hoursAgo` | '{count} 小时前' | '{count} h ago' |
| `common.justNow` | '刚刚' | 'Just now' |
| `common.loading` | '加载中' | 'Loading' |
| `common.minutesAgo` | '{count} 分钟前' | '{count} min ago' |
| `common.next` | '下一步' | 'Next' |
| `common.off` | '已关闭' | 'Off' |
| `common.on` | '已开启' | 'On' |
| `common.preview` | '试听' | 'Listen' |
| `common.refresh` | '刷新' | 'Refresh' |
| `common.resume.action` | '重新连接' | 'Reconnect' |
| `common.resume.recovering` | '正在恢复连接…' | 'Restoring connection…' |
| `common.resume.stalled` | '连接没有恢复' | 'Connection did not come back' |
| `common.retry` | '重试' | 'Retry' |
| `common.retryConnecting` | '已重新加载，正在连接' | 'Reloaded; connecting' |
| `common.retryDone` | '已重新加载' | 'Reloaded' |
| `common.retryDraftReady` | '已放回输入框，请点发送' | 'Restored to the composer. Tap Send.' |
| `common.retryFailed` | '重试失败，请再试一次' | 'Retry failed. Please try again.' |
| `common.retryQueueMissing` | '这条消息已不在待发队列' | 'This message is no longer pending' |
| `common.retryQueued` | '已安排重试' | 'Retry queued' |
| `common.retryRecovered` | '页面已恢复' | 'Page recovered' |
| `common.retryUploaded` | '已上传' | 'Uploaded' |
| `common.retrying` | '重试中' | 'Retrying' |
| `common.save` | '保存' | 'Save' |
| `common.unknown` | '未知' | 'Unknown' |
| `common.working` | '处理中…' | 'Working…' |

### 2.2 时间与相对时间

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **列表里的相对时间** | — |
| `sessions.time.justNow` | '刚刚' | 'Just now' |
| `sessions.time.minutes` | '{count}分钟' | '{count} min' |
| `sessions.time.hours` | '{count}小时' | '{count} h' |
| `sessions.time.days` | '{count}天' | '{count} d' |
| `sessions.time.months` | '{count}个月' | '{count} mo' |
| `sessions.time.years` | '{count}年' | '{count} y' |
| — | **「N 前」句式** | — |
| `common.justNow` | '刚刚' | 'Just now' |
| `common.minutesAgo` | '{count} 分钟前' | '{count} min ago' |
| `common.hoursAgo` | '{count} 小时前' | '{count} h ago' |
| `common.daysAgo` | '{count} 天前' | '{count} d ago' |
| — | **对话里的日期分隔** | — |
| `chat.day.otherYear` | '{year}年{month}月{day}日' | '{month}/{day}/{year}' |
| `chat.day.sameYear` | '{month}月{day}日' | '{month}/{day}' |
| `chat.day.today` | '今天' | 'Today' |
| `chat.day.yesterday` | '昨天' | 'Yesterday' |
| — | **耗时/时钟** | — |
| `chat.duration.hours` | '{count}小时' | '{count}h ' |
| `chat.duration.minutes` | '{count}分' | '{count}m ' |
| `chat.duration.seconds` | '{count}秒' | '{count}s' |

### 2.3 首次启动引导（onboarding）

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **步骤名** | — |
| `onboarding.step.welcome` | '欢迎' | 'Welcome' |
| `onboarding.step.setup` | '怎么拿到配对信息' | 'Getting the pairing info' |
| `onboarding.step.fill` | '扫码配对' | 'Scan to pair' |
| `onboarding.step.done` | '绑定成功' | 'Paired' |
| — | **欢迎页** | — |
| `onboarding.heroTitle` | 'AI-HUB' | 'AI-HUB' |
| `onboarding.heroSubtitle` | '独立的远程客户端，兼容电脑上的 DeepSeek Harness。' | 'An independent remote client compatible with DeepSeek Harness on your computer.' |
| `onboarding.highlight.stream` | '收发消息，看流式输出' | 'Send messages and watch output stream in' |
| `onboarding.highlight.local` | '对话与文件都留在你自己的电脑上' | 'Chats and files stay on your own computer' |
| `onboarding.highlight.notify` | '任务跑完给你发通知' | 'Get notified when a task finishes' |
| `onboarding.start` | '开始使用' | 'Start using' |
| `onboarding.update` | '检查更新' | 'Check for updates' |
| `onboarding.updating` | '正在检查…' | 'Checking…' |
| `onboarding.mail` | '发邮件' | 'Email' |
| `onboarding.mail.subject` | 'AI-HUB 问题反馈' | 'AI-HUB feedback' |
| `onboarding.mail.failed` | '没有可用的邮件应用' | 'No mail app available' |
| `onboarding.next` | '下一页' | 'Next' |
| — | **怎么拿到配对信息（四张步骤卡）** | — |
| `onboarding.setup.title` | '怎么拿到配对信息' | 'Getting the pairing info' |
| `onboarding.setup.subtitle` | '先在电脑上把网络配好，手机扫一下那里的二维码即可。' | 'Set up the network on your computer first; then scan the QR code there with your phone.' |
| `onboarding.setup.install.title` | '先在电脑上装移动端插件' | 'Install the mobile plugin on your computer' |
| `onboarding.setup.install.detail` | '打开 DeepSeek Harness 的插件页面，搜 {package} 并安装。' | 'Open the plugin page in DeepSeek Harness, search for {package}, and install it.' |
| `onboarding.setup.open.title` | '打开它的配置页面' | 'Open its settings page' |
| `onboarding.setup.open.detail` | '设置 →「移动端」→「打开配置页面」，并把里面的远程控制打开。' | 'Settings → “Mobile” → “Open settings page”, then turn on remote control there.' |
| `onboarding.setup.info.title` | '在电脑上把网络配好' | 'Set up the network on your computer' |
| `onboarding.setup.info.detail` | '先选好地区和服务商 —— 国内选一家服务商、国际用 Cloudflare；接好后页面会给出二维码，手机扫一下就完成配对。' | 'Choose your region and a provider — a provider in China, Cloudflare internationally. Once connected, the page shows a QR code; scan it to finish pairing.' |
| `onboarding.setup.back.title` | '回到手机扫码' | 'Scan it on your phone' |
| `onboarding.setup.back.detail` | '扫那张二维码，配对会自动完成。' | 'Scanning that QR code finishes pairing on its own.' |
| — | **绑定过程与线路探测** | — |
| `onboarding.progress.testing.title` | '正在检测线路' | 'Checking routes' |
| `onboarding.progress.testing.caption` | '正在同时试探每条线路，谁先通就用谁去配对。' | 'Testing every route at once; the first one that answers will be used to pair.' |
| `onboarding.progress.pairing.title` | '正在绑定' | 'Pairing' |
| `onboarding.progress.pairing.caption` | '正在用最先连通的那条线路把配对信息交给电脑。' | 'Sending the pairing info to your computer over the first route that answered.' |
| `onboarding.progress.done.title` | '绑定成功' | 'Paired' |
| `onboarding.progress.done.caption` | '电脑已经认出这台手机。下面是每条线路的结果：' | 'Your computer recognizes this phone. Here is the result for every route:' |
| `onboarding.progress.fail.title` | '绑定失败' | 'Pairing failed' |
| `onboarding.progress.finish` | '完成' | 'Done' |
| — | **线路名（引导与设备页共用）** | — |
| `onboarding.progress.route.direct` | '直连' | 'Direct' |
| `onboarding.progress.route.lan` | '局域网' | 'LAN' |
| `onboarding.progress.route.relay` | '中转' | 'Relay' |
| `onboarding.progress.route.cloudflare` | 'Cloudflare' | 'Cloudflare' |
| `onboarding.progress.route.p2p` | 'P2P 打洞' | 'P2P hole punching' |
| `onboarding.progress.route.tcp` | 'TCP 直连' | 'TCP direct' |
| `onboarding.progress.route.tunnel` | '隧道' | 'Tunnel' |
| `onboarding.progress.route.ipv6` | 'IPv6' | 'IPv6' |
| `onboarding.progress.route.custom` | '第三方线路' | 'Third-party routes' |
| — | **线路状态** | — |
| `onboarding.progress.status.idle` | '未配置' | 'Not configured' |
| `onboarding.progress.status.testing` | '检测中…' | 'Checking…' |
| `onboarding.progress.status.ok` | '已连通' | 'Connected' |
| `onboarding.progress.status.failed` | '不通' | 'Unreachable' |
| `onboarding.progress.configured` | '已配置' | 'Configured' |
| `onboarding.progress.ready` | '已就绪' | 'Ready' |
| — | **绑定成功** | — |
| `onboarding.done.title` | '绑定成功' | 'Paired' |
| `onboarding.done.subtitle` | '给这台电脑取个名字，以后接第二台、第三台时好分辨。留空也行。' | 'Name this computer so you can tell it apart once you add a second or third one. You can leave it blank.' |
| `onboarding.deviceName.label` | '设备名称' | 'Device name' |
| `onboarding.deviceName.placeholder` | '例如：书房的 Mac' | 'e.g. Studio Mac' |

### 2.4 配对（扫码 / 失败 / 重置）

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **扫码页** | — |
| `pair.albumBusy` | '正在识别…' | 'Reading…' |
| `pair.collapse` | '收起' | 'Collapse' |
| `pair.fail.lan` | '连不上这台电脑。多半是这三种情况之一：手机和电脑不在同一个 WiFi、路由器把两台设备隔开了、电脑的系统防火墙没放行这个程序。' | 'Can’t reach this computer. It is almost always one of three things: the phone and the computer are not on the same Wi-Fi, the router is isolating the two devices, or the computer’s firewall is not letting this program through.' |
| `pair.fail.provider` | '二维码里带着服务商线路或公网直连地址，这次走的是公网这一段，跟手机和电脑在不在同一个 WiFi 无关。常见是服务商隧道没在运行、公网直连地址已失效，或者这一段网络把它拦了。到电脑上的插件面板核对线路状态。' | 'The QR code carries provider routes or a public direct address, so this attempt went over the public internet — whether both are on the same Wi-Fi makes no difference. Usually the provider tunnel is not running, the public direct address is stale, or that leg of the network is blocking it. Open the plugin panel on the computer and check the route status.' |
| `pair.fail.relay` | '二维码里带着中转地址，这次走的是公网这一段，跟手机和电脑在不在同一个 WiFi 无关。常见是中转没在运行，或者这一段网络把它拦了。到电脑上的插件面板看一眼中转状态。' | 'The QR code carries a relay address, so this attempt went over the public internet — whether both are on the same Wi-Fi makes no difference. Usually the relay is not running, or that leg of the network is blocking it. Open the plugin panel on the computer and look at the relay status.' |
| `pair.fail.restartHint` | '如果插件是刚装上、或刚更新过，先在电脑上重启一次 DSH 再试。' | 'If the plugin was just installed or just updated, restart DSH on the computer once and try again.' |
| `pair.fail.title` | '配对没成功' | 'Pairing did not go through' |
| `pair.help` | '遇到问题' | 'Need help?' |
| `pair.help.body` | '扫码加微信群，把手机上的报错，和电脑插件面板里的连接状态一起发进来。' | 'Scan the QR code to join our WeChat group, then send in the error on your phone together with the connection status shown in the plugin panel.' |
| `pair.help.close` | '关闭' | 'Close' |
| `pair.help.title` | '遇到问题？' | 'Need help?' |
| `pair.pairing` | '正在配对…' | 'Pairing…' |
| `pair.reset.action` | '重置本机凭据' | 'Reset credentials' |
| `pair.reset.confirm` | '重置' | 'Reset' |
| `pair.reset.done` | '已清掉本机记录，重新扫一次电脑上的二维码。' | 'The records are cleared. Scan the QR code on your computer again.' |
| `pair.reset.message` | '会清掉这台手机上的配对记录，之后要重新扫一次码。聊天记录与设置不受影响。' | "This clears the pairing records on this phone, so you'll need to scan the code again. Chats and settings are not affected." |
| `pair.reset.title` | '重置本机凭据？' | "Reset this phone's credentials?" |
| `pair.retry` | '重新扫' | 'Scan again' |
| `pair.retrySame` | '再试一次' | 'Try again' |
| `pair.scanAdd` | '扫码添加' | 'Scan to add' |
| `pair.scanFromAlbum` | '从相册中选' | 'Choose from photos' |
| `pair.scanFull` | '全屏扫码' | 'Scan full screen' |
| `pair.scanHint` | '把电脑面板上的二维码放进框里，扫到就自动配对' | 'Put the QR code from the panel on your computer inside the frame; pairing starts as soon as it is read' |
| `pair.scanStart` | '扫码配对' | 'Scan to pair' |
| `pair.scanTapToStart` | '点击启动相机' | 'Tap to start camera' |
| — | **设备添加流程（设备管理内）** | — |
| `devices.add.title` | '添加新设备' | 'Add a device' |
| `devices.pair.dialog.title` | '正在添加设备' | 'Adding device' |
| `devices.pair.dialog.hint` | '正在跟电脑换取凭据，稍等一下就好' | 'Exchanging credentials with your computer — just a moment' |
| `devices.pair.cancel` | '取消' | 'Cancel' |
| `devices.scan.title` | '扫描二维码' | 'Scan QR code' |
| `devices.scan.modalHint` | '将桌面端二维码放入取景框内' | 'Put the desktop QR code inside the frame' |

### 2.5 设备管理与连接状态

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **设备页** | — |
| `devices.title` | '设备管理' | 'Devices' |
| `devices.paired.title` | '已配对设备' | 'Paired devices' |
| `devices.paired.emptyTitle` | '还没有配对设备' | 'No paired devices yet' |
| `devices.paired.emptyHint` | '扫描电脑上的二维码即可添加设备。' | 'Scan the QR code on your computer to add a device.' |
| `devices.load.hint` | '请重试读取，本机保存的配对记录不会被清除。' | 'Retry loading. Pairing records saved on this phone will be kept.' |
| — | **设备状态** | — |
| `devices.state.disabled` | '已停用' | 'Disabled' |
| `devices.state.offline` | '离线' | 'Offline' |
| `devices.state.online` | '在线' | 'Online' |
| — | **备注 / 删除** | — |
| `devices.remark.title` | '修改设备备注' | 'Device remark' |
| `devices.remark.placeholder` | '例如：办公室电脑' | 'e.g. Office computer' |
| `devices.remark.failedTitle` | '备注保存失败' | 'Could not save the remark' |
| `devices.delete.title` | '删除设备' | 'Delete device' |
| `devices.delete.failedTitle` | '删除失败' | 'Could not delete it' |
| `devices.action.a11yDelete` | '删除设备 {name}' | 'Delete device {name}' |
| — | **网络线路（选择与说明）** | — |
| `devices.network.chooseTitle` | '选择线路' | 'Choose a route' |
| `devices.network.autoTitle` | '自动' | 'Automatic' |
| `devices.network.autoSummary` | '优先用可达的线路' | 'Use any reachable route' |
| `devices.network.directTitle` | '只走直连' | 'Direct only' |
| `devices.network.directLabel` | '直连地址' | 'Direct address' |
| `devices.network.directSummary` | '一直用这个直连地址' | 'Always use this direct address' |
| `devices.network.lanTitleLan` | '只走局域网' | 'LAN only' |
| `devices.network.lanLabel` | '局域网地址（同一 Wi-Fi 内网直连）' | 'LAN address (same Wi-Fi, direct on the local network)' |
| `devices.network.lanSummaryLan` | '离开局域网后可能连不上' | 'May not connect once you leave the LAN' |
| `devices.network.wanTitle` | '只走公网' | 'Relay only' |
| `devices.network.relayLabel` | '中转地址' | 'Relay address' |
| `devices.network.wanSummary` | '只使用服务器中转' | 'Use the relay server only' |
| `devices.network.cloudflareTitle` | '只走 Cloudflare' | 'Cloudflare only' |
| `devices.network.cloudflareSummary` | '打开后只用这一条，其它线路都会停用' | 'Only this route is used; all other routes are stopped' |
| `devices.network.p2pTitle` | '只走 P2P 隧道' | 'P2P tunnel only' |
| `devices.network.p2pSummary` | '两端打洞直连' | 'Punched-through peer link' |
| `devices.network.tcpTitle` | '只走 TCP 直连' | 'Only TCP direct' |
| `devices.network.tcpSummary` | '由本机回环用裸 TCP 出站' | 'Raw TCP via local loopback' |
| `devices.network.tunnelTitle` | '只走 Tailcat 隧道' | 'Tailcat tunnel only' |
| `devices.network.tunnelSummary` | '电脑给的那条隧道' | 'The tunnel the computer handed out' |
| `devices.network.ipv6Title` | '只走 IPv6' | 'IPv6 only' |
| `devices.network.ipv6Summary` | '只使用 IPv6 直连' | 'IPv6 direct only' |
| `devices.network.customLabel` | '第三方线路' | 'Custom routes' |
| `devices.network.testTitle` | '线路检测' | 'Route test' |
| `devices.network.testA11y` | '一键测试网络线路' | 'Test all network routes' |
| `devices.network.addressesTitle` | '连接地址' | 'Connection addresses' |
| `devices.network.healthBadgeA11y` | '网络体检：有线路没走通，点开查看' | 'Network check: a route is not working, tap to inspect' |
| `devices.network.controlReportLabel` | '自动上报网络地址' | 'Auto-report network address' |
| `devices.network.controlReportHint` | '端到端加密上报网络信息，总控只存密文、看不到明文内容，用于app与设备间的线路同步' | 'Network information is reported end-to-end encrypted; Master Control stores only ciphertext and cannot see the plaintext. It is used for route synchronization between the app and the device.' |
| `devices.network.controlReportRetry` | '重试' | 'Retry' |
| — | **地址输入框占位符** | — |
| `devices.network.lanPlaceholder` | '192.168.1.5:49906' | '192.168.1.5:49906' |
| `devices.network.directPlaceholder` | 'https://你的内网穿透域名' | 'https://tunnel.example.com' |
| `devices.network.relayPlaceholder` | 'https://中转服务器地址' | 'https://relay.example.com' |
| `devices.network.tcpPlaceholder` | '主机:端口，如 1.2.3.4:18787' | 'host:port, e.g. 1.2.3.4:18787' |
| `devices.network.ipv6Placeholder` | 'http://[fd00::1]:49906' | 'http://[fd00::1]:49906' |
| — | **插件卡与危险操作** | — |
| `devices.plugin.selfTitle` | '移动端插件' | 'Mobile plugin' |
| `devices.plugin.selfEntryHint` | '版本与更新、连接与中转、运行状态、收件文件' | 'Version & updates, connection & relay, runtime status, inbox files' |
| `devices.plugin.reconnect` | '重连中转' | 'Reconnect relay' |
| `devices.plugin.restartTitle` | '重启这台电脑的后台服务？' | 'Restart the background service on this computer?' |
| `devices.plugin.regenerateTitle` | '重新生成配对码？' | 'Regenerate the pairing code?' |
| `devices.plugin.revokeTitle` | '吊销全部设备授权？' | 'Revoke all device authorisations?' |
| `devices.plugin.disableTitle` | '关闭远程控制？' | 'Turn off remote control?' |
| `devices.plugin.autoUpdateTitle` | '打开自动更新？' | 'Turn on auto-update?' |
| `devices.plugin.probeTitle` | '中转实测' | 'Relay measurement' |
| `devices.plugin.addressHint` | '改地址去设备卡上的「网络」页；端口、设备名、配对策略这些在电脑上的插件配置里改。' | 'Change the address on the Network page of the device card; port, name and pairing policy are set in the plugin config on the computer.' |
| — | **换新手机（设备迁移）** | — |
| `devices.sync.cardTitle` | '换新手机' | 'New phone' |
| `devices.sync.cardTitleNew` | '这是新手机？' | 'Is this the new phone?' |
| `devices.sync.exportTitle` | '把电脑搬到新手机' | 'Move your computers to a new phone' |
| `devices.sync.exportHint` | '在另一台手机上打开「从另一台手机导入」，对着屏幕扫这个码。\n一张码只配一台手机；下一台手机来扫之前，请先点下方按钮换一张新码。' | 'On the other phone, open “Import from another phone” and scan this code.\nOne code binds one phone; before the next phone scans, tap the button below for a new code.' |
| `devices.sync.exportToHint` | '把这台手机上的 {count} 台电脑搬过去' | 'Moves the {count} computers paired with this phone over' |
| `devices.sync.importHint` | '对着另一台手机的导出码扫描' | 'Scan the export code on the other phone' |
| `devices.sync.importFromHint` | '扫旧手机上的码，把它配过的电脑搬过来' | 'Scan the code on the old phone to bring its computers here' |
| `devices.sync.migratingHint` | '搬的时候不用一直对着码，可以先把手机放下' | 'You can put the phone down; it does not need to face the code while moving' |
| `devices.sync.reason.offline` | '电脑离线了' | 'the computer is offline' |
| — | **已授权的手机** | — |
| `trust.devices.entryTitle` | '已授权的手机' | 'Authorized phones' |
| `trust.devices.entrySummary` | '这台电脑上还连着哪些手机，可逐台撤销' | 'Which phones are still connected to this computer, revocable one by one' |
| `trust.devices.pageTitle` | '已授权的手机' | 'Authorized phones' |
| `trust.devices.empty` | '这台电脑上还没有别的已授权设备。' | 'No other device is authorized on this computer yet.' |
| `trust.devices.thisDevice` | '这台手机' | 'This phone' |
| `trust.devices.lastSeen` | '最近活跃 {time}' | 'Last active {time}' |
| `trust.devices.lastSeenNever` | '还没有连接过' | 'Never connected' |
| `trust.devices.revoke` | '撤销' | 'Revoke' |
| `trust.devices.revokeTitle` | '撤销这台设备的授权？' | 'Revoke this device?' |
| `trust.devices.revokeBody` | '撤销后 {name} 的下一次请求会要求重新扫码。' | 'After revoking, {name} will have to scan the QR code again on its next request.' |
| `trust.devices.revoked` | '已撤销 {name} 的授权' | 'Revoked {name}' |
| `trust.devices.hint` | '撤销是整台收回：同一台手机重配留下的旧凭据会一起失效。' | 'A revoke takes the whole device: older credentials left by re-pairing expire as well.' |
| `trust.devices.loadFailed` | '暂时读不到这台电脑上的设备清单' | 'The device list on this computer cannot be read right now' |
| `trust.credential.expiringSoon` | '这枚凭据还剩 {count} 天：连一次就顺延，一直没连就要重新扫码。' | 'This credential has {count} days left: one connection extends it, no connection means scanning again.' |
| `trust.credential.renewedAt` | '最近一次续期 {date}' | 'Last renewed {date}' |
| — | **网络诊断（netdiag）** | — |
| `netdiag.retry` | '重新检测' | 'Run again' |
| `netdiag.deviceHint` | '电脑未应答。确认电脑已联网、DSH 正在运行，并检查配对是否仍有效。' | 'The computer did not respond. Check its network, keep DSH running, and confirm the pairing is valid.' |
| `netdiag.offlineHint` | '无法读取电脑详情。请结合设备应答与下方线路结果检查连接。' | 'Computer details are unavailable. Check the device response and the route results below.' |
| `netdiag.portHint` | '确认电脑端已开启局域网访问；仅用远程连接时无需开启。' | 'Check that LAN access is enabled on the computer. It is optional for remote-only access.' |
| `netdiag.serviceHint` | '稍后重新检测；若仍异常，请在电脑端移动插件面板检查或重启后台服务。' | 'Run the check again shortly. If it still fails, inspect or restart the background service in the computer’s mobile plugin panel.' |
| `netdiag.tunnelHint` | '检查电脑网络与中转配置；有准入提示时按提示处理，再重新检测。' | 'Check the computer’s network and relay settings. Follow any admission message, then run the check again.' |
| `netdiag.cloudflareHint` | 'Cloudflare 兜底由电脑端开启；连不上时检查电脑上的 Cloudflare 连接状态。' | 'Cloudflare fallback is enabled on the computer; if unreachable, check the Cloudflare connection there.' |
| `netdiag.stabilityHint` | '存在探测失败。若持续卡顿，请检查网络信号，或到设备网络设置检测其他线路。' | 'Some probes failed. If delays persist, check signal strength or test other routes in device network settings.' |
| `netdiag.faultsHint` | '历史记录不代表当前仍有故障，请结合时间与本次检测判断。' | 'Past records do not mean a fault is still active. Compare their times with this check.' |
| `netdiag.disabledHint` | '未开启不代表故障；远程访问需要在电脑端移动插件中启用。' | 'Disabled is not a fault. Enable remote access in the computer’s mobile plugin if needed.' |
| `netdiag.verdict.phoneOffline` | '手机这边没有网络，先恢复网络再试。' | 'This phone has no network. Restore it and try again.' |
| `netdiag.verdict.deviceOffline` | '电脑上的插件没连上总控：插件可能没在跑、DSH 没开、电脑没出网，或者关掉了「自动上报网络地址」。' | 'The plugin on the computer is not connected to the directory service: it may not be running, DSH may be closed, the computer may be offline, or automatic address reporting is turned off.' |

### 2.6 抽屉 / 侧栏与会话列表

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **视图与排序** | — |
| `drawer.view.sessions` | '会话' | 'Sessions' |
| `drawer.view.workspaces` | '工作区' | 'Workspaces' |
| `drawer.view.archived` | '已归档' | 'Archived' |
| `drawer.viewOptions.title` | '视图选项' | 'View options' |
| `drawer.viewOptions.groupBy` | '分组方式' | 'Group by' |
| `drawer.viewOptions.orderBy` | '排序方式' | 'Sort by' |
| `drawer.viewOptions.order.updated` | '最近更新' | 'Recently updated' |
| `drawer.viewOptions.order.manual` | '手动排序' | 'Manual order' |
| — | **顶部圆形入口** | — |
| `drawer.logo.announcements` | '公告' | 'Announcements' |
| `drawer.logo.bookmarks` | '收藏的消息' | 'Saved messages' |
| `drawer.logo.canvas` | '无限画布' | 'Infinite Canvas' |
| `drawer.logo.settings` | '设置' | 'Settings' |
| `drawer.logo.stats` | '统计' | 'Stats' |
| `drawer.logo.timers` | '定时任务' | 'Timers' |
| `drawer.logo.themeToDark` | '切换到深色模式' | 'Switch to dark mode' |
| `drawer.logo.themeToLight` | '切换到浅色模式' | 'Switch to light mode' |
| `drawer.logo.toolsHide` | '收起更多入口' | 'Hide extra tools' |
| `drawer.logo.toolsShow` | '展开更多入口' | 'Show more tools' |
| — | **搜索** | — |
| `drawer.search.placeholder` | '搜索会话名称' | 'Search chat names' |
| `drawer.search.clear` | '清除搜索' | 'Clear search' |
| `drawer.searchCachedNote` | '标题和项目名可直接搜索；正文仅搜索这台手机打开过并缓存的内容。未加载的正文请打开对话后向上翻加载，或回电脑搜索。' | 'Titles and project names are searchable. Message text is limited to content opened and cached on this phone. Open the conversation and scroll up to load more, or search on the computer.' |
| `drawer.emptySearch` | '无匹配会话' | 'No matching chats' |
| — | **列表分组与空/加载态** | — |
| `drawer.attention.title` | '关注会话' | 'Needs you' |
| `drawer.agent.week` | '过去 7 天' | 'Previous 7 days' |
| `drawer.agent.earlier` | '更早' | 'Earlier' |
| `drawer.pinnedSessions` | （key 未找到） | — |
| `sessions.ungrouped` | '未分组' | 'Ungrouped' |
| `drawer.empty` | '暂无会话' | 'No chats yet' |
| `drawer.loading` | '正在加载会话' | 'Loading chats' |
| `drawer.archived.empty` | '没有已归档的会话' | 'No archived chats' |
| `drawer.refresh.hint` | '下拉以获取最新工作区和会话' | 'Pull down to get the latest workspaces and chats' |
| `drawer.newChat.title` | （key 未找到） | — |
| `drawer.newChatButtonA11y` | （key 未找到） | — |
| — | **「关注会话」层级提示** | — |
| `drawer.attention.level` | （key 未找到） | — |
| `drawer.attention.level.doneWaitingRead` | （key 未找到） | — |
| `drawer.attention.level.lastRunFailed` | （key 未找到） | — |
| `drawer.attention.level.needsAttention` | （key 未找到） | — |
| `drawer.attention.level.running` | （key 未找到） | — |
| `drawer.attention.level.scheduled` | （key 未找到） | — |
| `drawer.attention.expand` | '展开关注会话' | 'Expand' |
| `drawer.attention.collapse` | '收起关注会话' | 'Collapse' |
| — | **行内操作与批量选择** | — |
| `drawer.action.archive` | '归档会话' | 'Archive chat' |
| `drawer.action.unarchive` | '取消归档' | 'Unarchive' |
| `drawer.action.pin` | '置顶会话' | 'Pin chat' |
| `drawer.action.unpin` | '取消置顶' | 'Unpin' |
| `drawer.action.rename` | '重命名' | 'Rename' |
| `drawer.action.tags` | （key 未找到） | — |
| `drawer.action.copyId` | （key 未找到） | — |
| `drawer.action.delete` | （key 未找到） | — |
| `drawer.rename.title` | （key 未找到） | — |
| `drawer.row.hint.swipeArchive` | '向右滑动可归档此会话' | 'Swipe right to archive this chat' |
| `drawer.row.hint.menu` | '点击三个点打开会话操作菜单' | 'Tap the menu button for chat actions' |
| `drawer.select.title` | （key 未找到） | — |
| `drawer.select.all` | （key 未找到） | — |
| `drawer.select.clear` | （key 未找到） | — |
| `drawer.select.count` | （key 未找到） | — |
| `drawer.sidebar.open` | '打开侧栏' | 'Open sidebar' |
| `drawer.sidebar.show` | '显示侧栏' | 'Show sidebar' |
| `drawer.sidebar.hide` | '隐藏侧栏' | 'Hide sidebar' |
| — | **工作区** | — |
| `sessions.defaultWorkspace` | '默认工作区' | 'Default workspace' |
| `sessions.defaultDirectory` | '默认目录' | 'Default directory' |
| `drawer.deleteWorkspace` | （key 未找到） | — |
| — | **归档流程** | — |
| `sessions.archive.toastText` | '会话已归档，可' | 'Chat archived. You can' |
| `sessions.archive.toastFilter` | '筛选已归档会话' | 'show archived chats' |
| `sessions.archive.toastOr` | '或' | 'or' |
| `sessions.archive.toastUndo` | '撤销' | 'Undo' |
| `sessions.archive.toastUndoFailed` | '撤销归档失败，请稍后重试' | 'Could not undo the archive. Try again later.' |
| `sessions.archive.activeTitle` | '该会话仍在运行' | 'This chat is still running' |
| `sessions.archive.activeMessage` | '{activity}还没有结束。归档会先停止它们，未完成的内容可能丢失。' | 'Still active: {activity}. Archiving stops this work first, so unfinished content may be lost.' |
| `sessions.archive.stopAndConfirm` | '停止并归档' | 'Stop & archive' |
| `sessions.archived.readError` | '读取已归档会话失败：{message}' | 'Could not load archived chats: {message}' |
| — | **新建会话与设备不可用** | — |
| `sessions.newChat.title` | '新建会话' | 'New chat' |
| `sessions.newChat.device` | '设备' | 'Device' |
| `sessions.newChat.workspaceHint` | '归属工作区（目录）' | 'Workspace (folder)' |
| `sessions.newChat.online` | '在线' | 'Online' |
| `sessions.newChat.offline` | '离线' | 'Offline' |
| `sessions.untitled` | '会话' | 'Chat' |
| `sessions.deviceMissing` | '这台设备已不在设备列表中，请重新选择' | 'That device is no longer paired. Pick another one.' |
| `sessions.deviceUnavailable.new` | '该设备当前不可用，无法新建会话' | 'That device is unavailable, so a new conversation cannot be started.' |
| `sessions.deviceUnavailable.browse` | '该设备当前不可用，无法浏览目录' | 'That device is unavailable, so the folders cannot be browsed.' |
| `sessions.isolateUnsupported` | '这台电脑上的插件不支持隔离目录，这条会话建在了共享目录里' | 'The plugin on this computer does not support isolated directories, so this chat was created in the shared directory' |

### 2.7 对话页

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **空对话 / 首屏** | — |
| `chat.hero.headline` | '探索未至之境' | 'Explore the unknown' |
| `chat.hero.chooseWorkspace` | '选择工作区' | 'Choose workspace' |
| — | **输入器** | — |
| `chat.composer.addCamera` | '拍照' | 'Take a photo' |
| `chat.composer.addFile` | '添加文件' | 'Add file' |
| `chat.composer.addMedia` | '添加媒体' | 'Add media' |
| `chat.composer.commands` | '命令' | 'Commands' |
| `chat.composer.composingHint` | '输入法还在选字，先选上再点发送' | 'The keyboard is still choosing characters; finish the selection and tap send again' |
| `chat.composer.dangerBody` | '该模式允许智能体执行更高风险操作。' | 'This mode lets the agent perform riskier actions.' |
| `chat.composer.dangerConfirm` | '启用' | 'Enable' |
| `chat.composer.dangerTitle` | '启用完全访问' | 'Enable full access' |
| `chat.composer.inputContent` | '输入内容' | 'Enter content' |
| `chat.composer.longTextAdd` | '补充说明…' | 'Add a note…' |
| `chat.composer.longTextBlock` | '长文本 · {count} 字' | 'Long text · {count} characters' |
| `chat.composer.longTextOpen` | '编辑长文本，{count} 字' | 'Edit long text, {count} characters' |
| `chat.composer.longTextSave` | '完成' | 'Done' |
| `chat.composer.longTextTitle` | '编辑长文本' | 'Edit long text' |
| `chat.composer.mentionFile` | '引用文件 {name}' | 'Mention file {name}' |
| `chat.composer.mentionList` | '引用候选' | 'Mention suggestions' |
| `chat.composer.mentionSession` | '引用会话 {name}' | 'Mention session {name}' |
| `chat.composer.modelDefault` | '选择模型' | 'Choose model' |
| `chat.composer.noCommands` | '暂无可用命令' | 'No commands available' |
| `chat.composer.noMatchingCommands` | '没有匹配的命令' | 'No matching commands' |
| `chat.composer.permissionMode` | '权限模式' | 'Permission mode' |
| `chat.composer.permissionSwitching` | '切换中' | 'Switching…' |
| `chat.composer.placeholder` | '发消息或创建任务，/ 调用指令，@ 文件或对话' | 'Send a message or create a task, / for commands, @ for files or chats' |
| `chat.composer.placeholderHero` | '描述你想要构建的内容，/ 调用指令，@ 文件或对话' | 'Describe what you want to build, / for commands, @ for files or chats' |
| `chat.composer.queued` | '排队消息' | 'Queued message' |
| `chat.composer.queuedSend` | '上一条还在发送，这条已排队，发完立刻发出' | 'Previous message is still sending; this one is queued and goes out right after' |
| `chat.composer.removeAttachment` | '移除附件 {name}' | 'Remove attachment {name}' |
| `chat.composer.removeCommand` | '移除指令 {name}' | 'Remove command {name}' |
| `chat.composer.searching` | '正在查找…' | 'Searching…' |
| `chat.composer.send` | '发送' | 'Send' |
| `chat.composer.steer` | '引导消息' | 'Steering message' |
| `chat.composer.stop` | '停止' | 'Stop' |
| `chat.composer.stopConfirmAction` | '停止' | 'Stop' |
| `chat.composer.stopConfirmMessage` | '这一轮会被立即中断。' | 'This turn will be interrupted immediately.' |
| `chat.composer.stopConfirmTitle` | '停止这一轮？' | 'Stop this turn?' |
| `chat.composer.viewImage` | '查看图片 {name}' | 'View image {name}' |
| `chat.composer.voiceIdleStop` | '太久没说话，已结束听写' | 'No speech for a while, so dictation was stopped' |
| — | **消息状态与消息菜单** | — |
| `chat.bubble.bookmark` | '收藏' | 'Bookmark' |
| `chat.bubble.collapseLong` | '收起全文' | 'Collapse' |
| `chat.bubble.confirming` | '待确认…' | 'Confirming…' |
| `chat.bubble.confirmingA11y` | '消息待确认' | 'Message not confirmed yet' |
| `chat.bubble.copyAnswer` | '复制回答' | 'Copy answer' |
| `chat.bubble.copyMessage` | '复制消息' | 'Copy message' |
| `chat.bubble.createBranch` | '创建分支' | 'Create branch' |
| `chat.bubble.expandLong` | '展开全文' | 'Show full text' |
| `chat.bubble.expandLongA11y` | '这条消息很长（{count} 字），已折起：展开全文' | 'This message is long ({count} characters) and is folded: show full text' |
| `chat.bubble.image` | '图片' | 'Image' |
| `chat.bubble.quote` | '引用' | 'Quote' |
| `chat.bubble.resend` | '重新发送' | 'Resend' |
| `chat.bubble.resendA11y` | '重新发送这条消息' | 'Resend this message' |
| `chat.bubble.retryNow` | '立即重试' | 'Retry now' |
| `chat.bubble.retryNowA11y` | '现在重新发送这条消息' | 'Resend this message now' |
| `chat.bubble.sendFailed` | '发送失败' | 'Not sent' |
| `chat.bubble.sendFailedA11y` | '消息被电脑拒绝了，没有发出去' | 'The computer rejected this message' |
| `chat.bubble.sending` | '发送中…' | 'Sending…' |
| `chat.bubble.sendingA11y` | '消息发送中' | 'Message sending' |
| `chat.bubble.sent` | '已发送' | 'Sent' |
| `chat.bubble.sentA11y` | '消息已发送' | 'Message sent' |
| `chat.bubble.taken` | '已交给 AI' | 'Handed to AI' |
| `chat.bubble.takenA11y` | '消息已交给 AI' | 'Message handed to AI' |
| `chat.bubble.uploadWaitingA11y` | '图片上传在等网络，联网后自动继续' | 'Image upload is waiting for the network and will continue automatically' |
| `chat.bubble.waiting` | '等待网络' | 'Waiting for network' |
| `chat.bubble.waitingA11y` | '消息在等网络，联网后自动发送' | 'Queued until the network is back, then sent automatically' |
| — | **顶部菜单与页面状态** | — |
| `chat.header.backHome` | '返回首页' | 'Back to home' |
| `chat.header.menu` | '这一页的操作' | 'Page actions' |
| `chat.header.narration` | '过程播报' | 'Progress updates' |
| `chat.header.narrationFailed` | '过程播报没开成' | 'Could not change progress updates' |
| `chat.header.search` | '搜索' | 'Search' |
| `chat.header.tasks` | '定时任务' | 'Scheduled tasks' |
| — | **在对话里搜索、目录、上下文统计** | — |
| `chat.outline.title` | '会话目录' | 'Outline' |
| `chat.outline.empty` | '还没有可以跳转的内容' | 'Nothing to jump to yet' |
| `chat.search.open` | （key 未找到） | — |
| `chat.search.placeholder` | '在本文里查找' | 'Find in chat' |
| `chat.search.empty` | （key 未找到） | — |
| `chat.search.prev` | '上一条' | 'Previous' |
| `chat.search.next` | '下一条' | 'Next' |
| `chat.context.title` | （key 未找到） | — |
| `chat.context.empty` | '暂无上下文统计' | 'No context data yet' |
| `chat.screen.noModel` | '当前没有可用的模型，请先选择一个可用模型' | 'No model is available right now. Choose one first.' |
| `chat.screen.sessionNotReady` | '会话还没建好，稍等一下再试' | 'This session is still being created. Try again in a moment.' |
| `chat.screen.backToBottom` | '回到底部' | 'Back to bottom' |
| `chat.stream.loadingOlder` | '正在加载更早…' | 'Loading earlier messages…' |
| `chat.stream.olderFailed` | '更早的历史没加载出来 · 点此重试' | 'Couldn’t load earlier messages · Tap to retry' |
| — | **流式与思考过程** | — |
| `chat.deepDiving.announce.resumed` | '恢复生成' | 'Generating again' |
| `chat.deepDiving.announce.stalled` | '这一轮卡住了' | 'This turn appears stuck' |
| `chat.deepDiving.announce.started` | '开始生成' | 'Started generating' |
| `chat.deepDiving.elapsed` | '{label}，用时 {duration} ···' | '{label} · {duration} ···' |
| `chat.deepDiving.label` | '正在处理' | 'Working' |
| `chat.deepDiving.reconnect` | '点此重连' | 'Tap to reconnect' |
| `chat.deepDiving.running` | '{action}，已执行 {seconds} 秒' | '{action}, running for {seconds}s' |
| `chat.deepDiving.stalled` | '这一轮 {seconds} 秒没有新进展' | 'No progress for {seconds}s' |
| `chat.deepDiving.switching` | '正在换线路 {attempt}/{total}' | 'Switching route {attempt}/{total}' |
| `chat.deepDiving.unconfirmed` | '连接中断，无法确认是否仍在运行' | 'Connection lost — cannot confirm whether it is still running' |
| — | **阶段与完成摘要** | — |
| `chat.phase.a11y` | '阶段：共 {total} 项，当前第 {index} 项，{label}' | 'Stage {index} of {total}, {label}' |
| `chat.phase.row` | '第 {index}/{total} 项 · {label}' | '{index}/{total} · {label}' |
| `chat.phase.summary` | '阶段' | 'Stages' |
| — | **工具调用标题（chat.tool.title）** | — |
| `chat.tool.title.ask` | '提问' | 'Ask user' |
| `chat.tool.title.cordisEnv` | '查询 Cordis 环境' | 'Inspect Cordis environment' |
| `chat.tool.title.cordisPlugins` | '检查动态插件' | 'Check dynamic plugins' |
| `chat.tool.title.cordisProviders` | '检查提供方' | 'Check providers' |
| `chat.tool.title.cordisRun` | '运行 Cordis 插件' | 'Run Cordis plugin' |
| `chat.tool.title.cordisRuntime` | '查询运行时' | 'Inspect runtime' |
| `chat.tool.title.cordisStop` | '停止 Cordis 插件' | 'Stop Cordis plugin' |
| `chat.tool.title.cordisUndefine` | '移除 Cordis 插件' | 'Remove Cordis plugin' |
| `chat.tool.title.createGoal` | '创建目标' | 'Create goal' |
| `chat.tool.title.getGoal` | '查看目标' | 'View goal' |
| `chat.tool.title.interruptAgent` | '中断智能体' | 'Interrupt agent' |
| `chat.tool.title.jobKill` | '取消后台任务' | 'Kill background job' |
| `chat.tool.title.jobList` | '查看后台任务' | 'View background jobs' |
| `chat.tool.title.jobOutput` | '读取任务输出' | 'Read job output' |
| `chat.tool.title.listAgents` | '查看子智能体' | 'View subagents' |
| `chat.tool.title.listSubagentModels` | '查看可用模型' | 'View available models' |
| `chat.tool.title.lsp` | '查询代码符号' | 'Look up code symbol' |
| `chat.tool.title.ralph` | '运行循环工作流' | 'Run Ralph loop' |
| `chat.tool.title.readImage` | '读取图片' | 'Read image' |
| `chat.tool.title.scheduleCreate` | '创建定时任务' | 'Create scheduled task' |
| — | **步骤内标签** | — |
| `chat.step.args` | '参数' | 'Arguments' |
| `chat.step.batchCount` | '一次做 {count} 步' | '{count} steps at once' |
| `chat.step.empty` | '这一步没有可看的内容' | 'Nothing to show for this step' |
| `chat.step.error` | '这一步的内容取不到' | 'Couldn’t load this step' |
| `chat.step.loading` | '正在读取…' | 'Loading…' |
| `chat.step.output` | '输出' | 'Output' |
| `chat.step.retry` | '重试' | 'Retry' |
| `chat.step.translating` | '翻译中…' | 'Translating…' |
| `chat.step.translationFailed` | '翻译失败' | 'Translation failed' |
| `chat.step.translationOriginal` | '查看原文' | 'View original' |
| `chat.step.translationTranslated` | '查看译文' | 'View translation' |
| `chat.step.truncated` | '内容过长，已截断' | 'Truncated because it’s long' |
| — | **来源** | — |
| `chat.sources.collapse` | '收起' | 'Collapse' |
| `chat.sources.copied` | '来源清单已复制' | 'Source list copied' |
| `chat.sources.copy` | '复制来源清单' | 'Copy source list' |
| `chat.sources.count` | '共 {count} 条' | '{count} in all' |
| `chat.sources.kindApp` | 'App' | 'App' |
| `chat.sources.kindFile` | '文件' | 'File' |
| `chat.sources.kindPage` | '网页' | 'Page' |
| `chat.sources.kindScreenshot` | '截图' | 'Screenshot' |
| `chat.sources.kindSearch` | '搜索' | 'Search' |
| `chat.sources.loadFailed` | '来源暂时取不到' | 'Sources are unavailable' |
| `chat.sources.more` | '还有 {count} 条' | '{count} more' |
| `chat.sources.retry` | '重试' | 'Retry' |
| `chat.sources.step` | '第 {step} 步' | 'Step {step}' |
| `chat.sources.title` | '来源' | 'Sources' |
| — | **审批卡** | — |
| `chat.approval.allowOnce` | '允许一次' | 'Allow once' |
| `chat.approval.answered` | '已提交，等待继续' | 'Submitted, waiting to continue' |
| `chat.approval.deny` | '拒绝' | 'Deny' |
| `chat.approval.escalate` | '工具 {tool} 请求越权执行' | 'Tool {tool} is requesting elevated permissions' |
| `chat.approval.reasonPlaceholder` | '填一句拒绝理由（可选）' | 'Add a reason (optional)' |
| `chat.approval.submitFailed` | '提交失败，请重试' | 'Could not submit, please try again' |
| `chat.approval.unknownTool` | '未知' | 'Unknown' |
| `chat.approval.waiting` | '等待审批' | 'Waiting for approval' |
| — | **提问卡** | — |
| `chat.question.collapse` | '收起' | 'Collapse' |
| `chat.question.expand` | '展开' | 'Expand' |
| `chat.question.incomplete` | '请先完成这道问题。' | 'Answer this question first.' |
| `chat.question.next` | '下一题' | 'Next' |
| `chat.question.placeholder` | '输入你的答案' | 'Type your answer' |
| `chat.question.prev` | '上一题' | 'Previous' |
| `chat.question.recommended` | '推荐' | 'Recommended' |
| `chat.question.skip` | '跳过' | 'Skip' |
| `chat.question.submit` | '提交' | 'Submit' |
| `chat.question.submitFailed` | '提交失败，请重试' | 'Could not submit, please try again' |
| `chat.question.submitting` | '提交中…' | 'Sending…' |
| — | **计划审阅与计划模式** | — |
| `chat.planReview.approve` | '同意执行' | 'Approve' |
| `chat.planReview.approveA11y` | '同意执行计划' | 'Approve the plan' |
| `chat.planReview.noRevise` | '这份计划没有提供「要求修改」的选项' | 'This plan does not offer a “Request changes” option' |
| `chat.planReview.pending` | '计划待审' | 'Plan awaiting review' |
| `chat.planReview.revise` | '要求修改' | 'Request edits' |
| `chat.planReview.reviseA11y` | '要求修改计划' | 'Request plan changes' |
| — | **目标卡** | — |
| `chat.goal.active` | '进行中的目标' | 'Active goal' |
| `chat.goal.age.idle.days` | '停了 {count} 天' | 'Stopped {count} d' |
| `chat.goal.age.idle.hours` | '停了 {count} 小时' | 'Stopped {count} h' |
| `chat.goal.age.idle.lessThanMinute` | '停了不到 1 分钟' | 'Stopped under a minute' |
| `chat.goal.age.idle.minutes` | '停了 {count} 分钟' | 'Stopped {count} min' |
| `chat.goal.age.since.days` | '立了 {count} 天' | 'Set {count} d ago' |
| `chat.goal.age.since.hours` | '立了 {count} 小时' | 'Set {count} h ago' |
| `chat.goal.age.since.lessThanMinute` | '立了不到 1 分钟' | 'Set under a minute ago' |
| `chat.goal.age.since.minutes` | '立了 {count} 分钟' | 'Set {count} min ago' |
| `chat.goal.blocked` | '受阻的目标' | 'Blocked goal' |
| `chat.goal.cancel` | '取消' | 'Cancel' |
| `chat.goal.clear` | '清除' | 'Clear' |
| `chat.goal.edit` | '编辑' | 'Edit' |
| `chat.goal.pause` | '暂停' | 'Pause' |
| `chat.goal.paused` | '已暂停的目标' | 'Paused goal' |
| `chat.goal.placeholder` | '输入目标，智能体将持续执行' | 'Describe the goal and the agent keeps working on it' |
| `chat.goal.resume` | '恢复' | 'Resume' |
| `chat.goal.save` | '保存' | 'Save' |
| — | **任务清单** | — |
| `chat.todo.completed` | '已完成' | 'Done' |
| `chat.todo.inProgress` | '进行中' | 'In progress' |
| `chat.todo.pending` | '待处理' | 'Pending' |
| `chat.todo.title` | '任务' | 'Tasks' |
| — | **停止与收尾** | — |
| — | **离线/异常通知条** | — |
| `chat.notice.closeA11y` | '关闭：{title}' | 'Dismiss: {title}' |
| `chat.notice.collapse` | '点击收起' | 'tap to collapse' |
| `chat.notice.copied` | '已复制 ✓' | 'Copied ✓' |
| `chat.notice.copyError` | '复制错误内容' | 'Copy error details' |
| `chat.notice.count` | '{count} 条提示' | '{count} notices' |
| `chat.notice.countA11y` | '{count} 条提示，{action}' | '{count} notices, {action}' |
| `chat.notice.deviceOffline` | '这台电脑现在没连上，正在等它回来' | 'This computer is not reachable right now — waiting for it to come back' |
| `chat.notice.expand` | '点击展开全部' | 'tap to expand all' |
| `chat.notice.firstAidAuto` | '改回自动' | 'Switch to Automatic' |
| `chat.notice.firstAidNoNetBody` | '这台电脑连不上，是因为手机这边先断了。连上 Wi-Fi 或蜂窝之后会自动重连。' | 'This computer can’t be reached because your phone lost its connection first. It will reconnect on its own once you’re back on Wi-Fi or cellular.' |
| `chat.notice.firstAidNoNetTitle` | '手机现在没有网络' | 'Your phone has no network' |
| `chat.notice.firstAidOfflineBody` | '蜂窝网络：检查移动数据、漫游开关及流量或欠费状态。 Wi-Fi 可能需要网页认证或公司代理；用浏览器确认能上网，必要时换网重试。 确认电脑联网且 DSH 正在运行；实在不行，回电脑上把 DSH 关掉再打开（重启一次）。' | 'On cellular, check mobile data, roaming, data allowance and account balance. Wi-Fi may require a web login or company proxy. Check internet access in a browser, or try another network. Check that the computer is online and DSH is running; if that still does not help, quit and reopen DSH on the computer (restart it once).' |
| `chat.notice.firstAidOfflineTitle` | '电脑那边没有回应' | 'The computer isn’t responding' |
| `chat.notice.firstAidRoamBody` | '你把通道锁在了只走局域网，出了这个网就够不着这台电脑。改回自动，它会自己走中转。' | 'The channel is locked to local network only, so it can’t reach this computer from here. Switch back to Automatic and it will go through the relay.' |
| `chat.notice.firstAidRoamTitle` | '现在不在家里的网络了' | 'You’re off your home network' |
| `chat.notice.guarded` | '遇到问题（已阻止闪退）' | 'Something went wrong (crash prevented)' |
| `chat.notice.historyStale` | '内容可能不是最新的，点此重试' | 'Content may be out of date — tap to retry' |
| `chat.notice.lanPermission` | '局域网直连被系统挡住了' | 'Local network access is blocked by the system' |
| `chat.notice.lanPermissionHint` | '系统里「附近设备」这一项现在没开，局域网连不上，只能走中转。去设置里打开之后回到这里。' | '“Nearby devices” is off for this app, so it can only reach your computer through the relay. Turn it on in Settings, then come back.' |
| `chat.notice.lanSuspected` | '局域网访问疑似受限' | 'LAN access may be restricted' |
| `chat.notice.lanSuspectedHint` | '当前网络的局域网访问疑似受限；请检查「本地网络」权限，或换网重试。' | 'LAN access on this network may be restricted. Check Local Network permission or try another network.' |
| `chat.notice.modelFailed` | '模型列表加载失败' | 'Failed to load models' |
| `chat.notice.more` | '· 还有 {count} 条' | '· {count} more' |
| `chat.notice.noNetwork` | '网络已断开，正在等待网络' | 'Network is offline — waiting for it to come back' |
| `chat.notice.openSettings` | '打开设置' | 'Open settings' |
| `chat.notice.permissionFailed` | '切换权限模式失败' | 'Failed to switch permission mode' |
| `chat.notice.queueFailed` | '排队消息操作失败' | 'Failed to update the queued message' |
| `chat.notice.requestFailed` | '请求失败' | 'Request failed' |
| `chat.notice.retry` | '重试' | 'Retry' |
| `chat.notice.retrying` | '正在重试发送' | 'Retrying' |
| `chat.notice.statsFailed` | '会话统计加载失败' | 'Failed to load session stats' |
| `chat.notice.streamLost` | '实时连接中断，正在重连…' | 'Live connection lost, reconnecting…' |
| — | **权限与推理等级** | — |
| `chat.permission.readOnly` | '仅可查看' | 'Read only' |
| `chat.permission.workspaceWrite` | '工作区内修改' | 'Workspace write' |
| `chat.permission.fullAccess` | '完全权限' | 'Full access' |
| `chat.effort.title` | '推理等级' | 'Reasoning effort' |
| `chat.effort.empty` | '当前模型未提供推理等级' | 'This model has no reasoning levels' |
| `chat.planMode.label` | '计划' | 'Plan' |
| `chat.planMode.onTitle` | '计划模式已开启 — 点击关闭（/plan off）' | 'Plan mode on — tap to turn off (/plan off)' |
| `chat.planMode.onAria` | '计划模式已开启，按下关闭' | 'Plan mode on. Press to turn off.' |
| — | **Markdown 与代码块** | — |
| `chat.markdown.codeBlock` | '代码块' | 'Code block' |
| `chat.markdown.wrap` | '自动折行' | 'Toggle line wrap' |
| `chat.markdown.codeTooLong` | '只显示前 {count} 行，已关闭语法高亮' | 'First {count} lines only, syntax colors off' |
| `chat.table.exportCsv` | （key 未找到） | — |
| `chat.selection.ask` | '问这句' | 'Ask about this' |
| — | **分享 / 收藏** | — |
| `chat.share.title` | '分享' | 'Share' |
| `chat.share.image` | （key 未找到） | — |
| `chat.share.copy` | '复制文字' | 'Copy text' |
| `chat.bubble.bookmark` | '收藏' | 'Bookmark' |
| `chat.forward.title` | （key 未找到） | — |
| `chat.tail.files` | （key 未找到） | — |
| `chat.tail.plan` | （key 未找到） | — |

### 2.8 设置

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **分组与行** | — |
| `settings.title` | '设置' | 'Settings' |
| `settings.group.appearance` | '外观' | 'Appearance' |
| `settings.group.devices` | '设备' | 'Devices' |
| `settings.group.preferences` | '提醒与输入' | 'Alerts & input' |
| `settings.group.maintenance` | '更新与维护' | 'Updates & maintenance' |
| `settings.group.subscription` | '订阅' | 'Subscription' |
| `settings.devices.title` | '设备管理' | 'Devices' |
| `settings.devices.summary` | '{count} 台已配对设备 · 添加、管理与配置宿主' | '{count} paired · add, manage and configure hosts' |
| `settings.models.title` | '模型管理' | 'Models' |
| `settings.models.summary` | '按渠道、模型逐个开关；自建渠道可增删' | 'Switch channels and models on or off; custom channels can be added or removed' |
| `settings.channels.title` | '渠道管理' | 'Channels' |
| `settings.extensions.title` | '扩展' | 'Extensions' |
| `settings.extensions.summary` | '按需下载的功能包（Office 预览等），装完不占 App 包体' | 'Optional feature packs downloaded on demand (Office preview, etc.)' |
| `settings.extensions.marketTitle` | '扩展市场' | 'Extension Market' |
| `settings.update.title` | '应用更新' | 'App update' |
| `settings.update.summary` | '检查这台手机的新版本' | 'Check for a new version of this phone app' |
| `settings.subscription.title` | '订阅' | 'Subscription' |
| `settings.subscription.summaryTrial` | '试用中 · 还能用 {days} 天' | 'Free trial · {days} days left' |
| — | **语言** | — |
| `settings.language.pageTitle` | '界面语言' | 'Interface language' |
| `settings.language.system` | '跟随系统' | 'Follow system' |
| `settings.language.systemSummary` | '跟随系统 · {language}' | 'Follow system · {language}' |
| `settings.language.title` | '语言' | 'Language' |
| — | **主题 / 字号 / 背景 / Logo（个性化）** | — |
| `settings.brand.title` | '个性化' | 'Personalization' |
| `settings.brand.summary` | '界面按你的喜好来' | 'Make the app look how you like' |
| `settings.brand.group` | '侧栏顶部' | 'Sidebar' |
| `settings.brand.theme.group` | '界面主题' | 'Theme' |
| `settings.brand.theme.auto` | '自动' | 'Auto' |
| `settings.brand.theme.dark` | '深色' | 'Dark' |
| `settings.brand.theme.light` | '浅色' | 'Light' |
| `settings.brand.font.group` | '界面字号' | 'Text size' |
| `settings.brand.font.small` | '小' | 'Small' |
| `settings.brand.font.standard` | '标准' | 'Standard' |
| `settings.brand.font.large` | '大' | 'Large' |
| `settings.brand.font.xlarge` | '超大' | 'XL' |
| `settings.brand.backgroundTitle` | '对话背景图' | 'Chat background image' |
| `settings.brand.backgroundEmpty` | '点这里选一张图' | 'Tap to pick an image' |
| `settings.brand.backgroundFitLabel` | '铺图方式' | 'Scaling' |
| `settings.brand.backgroundFitCover` | '铺满裁切' | 'Fill & crop' |
| `settings.brand.backgroundFitContain` | '完整显示' | 'Full image' |
| `settings.brand.backgroundDimLabel` | '背景浓度' | 'Background intensity' |
| `settings.brand.backgroundScopeLabel` | '铺满范围' | 'Coverage' |
| `settings.brand.backgroundScopePage` | '整页铺满' | 'Whole page' |
| `settings.brand.backgroundScopeMessages` | '只铺消息区' | 'Messages only' |
| `settings.brand.logoTitle` | 'Logo 图片' | 'Logo image' |
| `settings.brand.logoTapHint` | '点击图片更换 logo' | 'Tap the image to change the logo' |
| `settings.brand.nameLabel` | '名称' | 'Name' |
| `settings.brand.nameHint` | '最多 {count} 个字符' | 'Up to {count} characters' |
| `settings.brand.previewTag` | '预览' | 'Preview' |
| `settings.brand.scopeHint` | '只改侧栏顶上这一处；桌面图标和 App 名称不受影响。' | 'Only the top of the sidebar changes; the launcher icon and app name stay as they are.' |
| `settings.brand.backgroundPreviewTitle` | '对话页预览' | 'Chat preview' |
| — | **输入与提醒** | — |
| `settings.followReplies.title` | '跟随 AI 回复' | 'Follow AI replies' |
| `settings.followReplies.summary` | '回复时自动跟随' | 'Follow replies automatically' |
| `settings.enterToSend.title` | '回车发送' | 'Send on Enter' |
| `settings.enterToSend.summary` | '按回车直接发送' | 'Enter sends right away' |
| `settings.haptic.title` | '触觉反馈' | 'Haptic feedback' |
| `settings.haptic.summary` | '操作时轻震一下' | 'Light tap on actions' |
| `settings.restoreLastChat.title` | '恢复上次的对话' | 'Resume last chat' |
| `settings.closeDrawerOnSession.title` | '点会话直接进对话' | 'Open chat on tap' |
| `settings.lockPortrait.title` | '锁定竖屏' | 'Lock portrait' |
| `settings.forceLandscape.title` | '强制横屏' | 'Force landscape' |
| `settings.notification.denied` | '系统通知权限未授予，任务完成后不会有通知提醒。' | 'Notifications are not allowed, so you will not be notified when a task finishes.' |
| `settings.notification.openSettings` | '前往系统设置开启' | 'Open system settings' |
| `settings.alert.liveActivity.title` | '锁屏实时活动' | 'Lock screen activity' |
| `settings.alert.liveActivity.unsupported` | '当前设备不支持实时活动（灵动岛 / 状态栏胶囊需 iOS 16.2+ 或 Android 16+）。' | 'This device does not support live activities (Dynamic Island / status-bar capsule need iOS 16.2+ or Android 16+).' |
| — | **隐私与存储** | — |
| `settings.privacy.title` | '数据与隐私' | 'Data & privacy' |
| `settings.privacy.summary` | '对话存在哪、中转看不看得见' | 'Where chats live, and what the relay can see' |
| `settings.privacy.group` | '隐私与信息' | 'Privacy & information' |
| `settings.privacy.link.title` | '连接加密' | 'Encrypted connection' |
| `settings.privacy.link.body` | '扫码配对时两端换一次密钥。走你配置的中转时中转只负责转发、看不到内容；在同一个 Wi-Fi 下是直连，根本不经过中转。' | 'Pairing by QR code exchanges a key once on both ends. Over the relay you configured, the relay only forwards traffic and cannot see the contents; on the same Wi-Fi the two connect directly and never touch the relay.' |
| `settings.privacy.local.title` | '对话存储' | 'Chat storage' |
| `settings.privacy.local.body` | '手机保存设备凭据、草稿、待发消息和会话缓存。对话与工作区由你配对的电脑保存；删除手机副本不会删除电脑或模型服务商持有的数据。' | 'The phone stores device credentials, drafts, pending messages and chat caches. Chats and workspaces are stored by your paired computer. Removing phone copies does not delete data held by the computer or model providers.' |
| `settings.privacy.legacy.title` | '有连接未加密' | 'Unencrypted links' |
| `settings.privacy.legacy.body` | '{names}：早版本配对来的，这些连接没有加密，走公网中转时中转看得到内容。在「设备管理」里删掉、重新扫一次码，就会换成加密连接。' | '{names}: paired on an early version, so these links are not encrypted and the relay can read them in transit. Delete them in Devices and scan the code again to switch to an encrypted link.' |
| `settings.privacy.secure.title` | '所有连接已加密' | 'All links encrypted' |
| `settings.privacy.policy` | '完整隐私政策' | 'Full privacy policy' |
| `settings.privacy.terms` | '服务条款' | 'Terms of service' |
| `settings.privacy.legalFailed` | '链接暂时无法打开，请稍后重试。' | 'The link could not be opened. Try again later.' |
| — | **清理缓存** | — |
| `settings.cleanup.title` | '清理' | 'Cleanup' |
| `settings.cleanup.summary` | '本机缓存副本 · 电脑上的文件在设备里清' | 'This phone only · files sent to your computer live under Devices' |
| `settings.cleanup.cacheTotal` | '本机缓存占用' | 'Cache on this phone' |
| `settings.cleanup.clearAll` | '清理全部缓存' | 'Clear all cache' |
| `settings.cleanup.clearing` | '正在清理…' | 'Clearing…' |
| `settings.cleanup.confirmTitle` | '清理缓存' | 'Clear cache' |
| `settings.cleanup.confirmMessage` | '对话图片、正文缓存与模型清单会被删掉，下次打开时重新拉取。设备、聊天记录与各项开关不受影响。' | 'Cached chat images, message bodies and model lists will be deleted and fetched again next time. Devices, chats and your switches are not affected.' |
| `settings.cleanup.doneTitle` | '清理完成' | 'Cleared' |
| `settings.cleanup.freed` | '释放了 {size}。' | 'Freed {size}.' |
| `settings.cleanup.nothingFreed` | '没有可清理的内容。' | 'There was nothing to clear.' |
| `settings.cleanup.cat.catalogs` | '清单与参数' | 'Catalogs' |
| `settings.cleanup.cat.conversations` | '对话正文' | 'Chat text' |
| `settings.cleanup.cat.deliverables` | '交付文件' | 'Delivered files' |
| `settings.cleanup.cat.images` | '对话图片' | 'Chat images' |
| `settings.cleanup.cat.lists` | '会话列表' | 'Session list' |
| `settings.cleanup.cat.menus` | '菜单目录' | 'Menu catalog' |
| `settings.cleanup.cat.models` | '模型目录' | 'Models' |
| `settings.cleanup.temporary` | '临时文件' | 'Temporary files' |
| `settings.cleanup.webviewTitle` | '网页缓存' | 'Web cache' |
| `settings.cleanup.inboxTitle` | '收件文件' | 'Inbox files' |
| `settings.cleanup.inbox.autoTitle` | '自动清理' | 'Auto cleanup' |
| `settings.cleanup.inbox.clearNow` | '立即清理' | 'Clear now' |
| — | **语音输入** | — |
| `settings.voiceInput.title` | '语音输入' | 'Voice input' |
| `settings.voiceInput.summary` | '在输入栏用麦克风说话，文字直接进草稿；关掉就只留键盘。' | 'Talk into the composer with the mic button; the text goes straight into your draft. Turn it off to keep the keyboard only.' |
| `settings.voiceInput.mode.title` | '识别方式' | 'Recognition mode' |
| `settings.voiceInput.mode.auto` | '自动' | 'Auto' |
| `settings.voiceInput.mode.autoSummary` | '电脑连得上就用在线识别，连不上就用手机上的离线模型' | "Use the computer's online recognition when reachable, otherwise the phone's offline model." |
| `settings.voiceInput.mode.online` | '在线' | 'Online' |
| `settings.voiceInput.mode.onlineSummary` | '只用电脑上的在线识别，电脑连不上就报错' | "Only use the computer's online recognition; error out if it can't connect." |
| `settings.voiceInput.mode.offline` | '离线' | 'Offline' |
| `settings.voiceInput.mode.offlineSummary` | '只在本机离线识别，不联网；要先装好语音识别模型' | 'Only recognize on this phone, no network. Install the speech model first.' |
| `settings.voiceInput.status.online` | '当前走：在线识别' | 'Now using: online recognition' |
| `settings.voiceInput.status.offline` | '当前走：手机离线识别' | 'Now using: on-phone offline recognition' |
| `settings.voiceInput.status.unavailable` | '这条路现在走不通，检查一下电脑或离线模型' | 'This route is unavailable right now. Check the computer or the offline model.' |
| — | **本机 Agent（本机模型渠道）** | — |
| `settings.localAgent.title` | '本机 Agent' | 'Local agent' |
| `settings.localAgent.summary` | '{channels} 个渠道 · {models} 个模型' | '{channels} channels · {models} models' |
| `settings.localAgent.overviewHint` | '配置只存在这台手机上，不进任何连着的电脑' | 'Configuration lives on this phone only — never on a connected computer' |
| `settings.localAgent.testingNotice` | '本机 Agent 还在试验阶段，功能和表现都可能随时调整。' | 'Local Agent is still experimental — features and behaviour may change at any time.' |
| `settings.localAgent.channels` | '渠道' | 'Channels' |
| `settings.localAgent.channelsEmpty` | '还没有配渠道，加一条才能用模型' | 'No channels yet — add one to use models' |
| `settings.localAgent.newChannel` | '新增渠道' | 'Add channel' |
| `settings.localAgent.name` | '名称' | 'Name' |
| `settings.localAgent.models` | '模型' | 'Models' |
| `settings.localAgent.modelsEmpty` | '还没有模型' | 'No models yet' |
| `settings.localAgent.modelsEmptyHint` | '点模型这栏的「获取模型」从端点拉一份，或在下面填一个 id' | 'Tap “Fetch models” in the Models row to pull the list, or type an id below' |
| `settings.localAgent.manualModelPlaceholder` | '手动填一个模型 id' | 'Enter a model id manually' |
| `settings.localAgent.modelKindHint` | '生图和视频还没接入，先选好留着，功能上线后自动生效。' | 'Image and video are not wired up yet — pick them now and they take effect when available.' |
| `settings.localAgent.deleteChannelTitle` | '删除渠道？' | 'Delete this channel?' |
| `settings.localAgent.learningTitle` | '学习' | 'Learning' |
| `settings.localAgent.learningPassive` | '被动学习（零模型）' | 'Passive learning (no model)' |
| `settings.localAgent.learningActive` | '主动学习（会消耗模型额度）' | 'Active learning (uses model quota)' |
| `settings.localAgent.apiKeyPlaceholder` | '只存在这台手机上' | 'Stored on this phone only' |
| — | **调试面板** | — |
| `settings.debug.title` | '调试面板' | 'Debug panel' |
| `settings.debug.summary` | '手动记录与复制问题现场，仅保留本次运行' | 'Record and copy diagnostics for this run' |
| `settings.debug.pill` | '调试' | 'Debug' |
| `settings.debug.pillRecording` | '调试 · 记录中' | 'Debug · Recording' |
| `settings.debug.idle` | '还没开始记录' | 'No recording yet' |
| `settings.debug.scope` | '采集范围（可多选）' | 'Capture areas (select any)' |
| `settings.debug.left` | '左侧栏' | 'Left sidebar' |
| `settings.debug.center` | '中间内容区' | 'Center content' |
| `settings.debug.right` | '右侧栏' | 'Right sidebar' |
| `settings.debug.start` | '开始记录' | 'Start recording' |
| `settings.debug.stop` | '停止记录' | 'Stop recording' |
| `settings.debug.copy` | '复制记录' | 'Copy recording' |
| `settings.debug.report` | '上报记录' | 'Report recording' |
| `settings.debug.reporting` | '上报中…' | 'Reporting…' |
| `settings.debug.reported` | '已上报' | 'Reported' |
| `settings.debug.reportFailed` | '上报失败，请重试' | 'Could not report. Please try again.' |
| `settings.debug.hint` | '选择要观察的区域后开始；公共线程与网络信息用于关联。仅保留本次运行，请及时复制。' | 'Choose areas to observe. Shared thread and network data provide context. Kept only for this run; copy before exiting.' |
| `settings.debug.selectHint` | '至少选择一个区域。' | 'Select at least one area.' |

### 2.9 模型、渠道与推理等级

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **模型选择与元信息** | — |
| `chat.composer.modelPicker` | （key 未找到） | — |
| `models.picker.title` | '选择模型' | 'Select models' |
| `models.picker.search` | '搜索模型' | 'Search models' |
| `models.picker.refresh` | '重新获取' | 'Refresh' |
| `models.picker.selectAll` | '全选结果（{count}）' | 'Select {count} results' |
| `models.meta.contextWindow` | （key 未找到） | — |
| `models.meta.maxOutput` | （key 未找到） | — |
| `models.meta.vision` | '能读图' | 'Reads images' |
| `models.effort.title` | （key 未找到） | — |
| `models.option.title` | （key 未找到） | — |
| — | **渠道管理** | — |
| `settings.channels.title` | '渠道管理' | 'Channels' |
| `settings.channels.backToModels` | '返回模型管理' | 'Back to models' |
| `models.channel.add` | '添加' | 'Add' |
| `models.channel.protocol` | '协议' | 'Protocol' |
| `models.channel.baseUrl` | （key 未找到） | — |
| `models.channel.apiKey` | （key 未找到） | — |
| `models.channel.fetchModels` | （key 未找到） | — |
| `models.channel.delete` | '删除' | 'Delete' |
| — | **推理等级档位** | — |
| `models.effort.extraHigh` | '很高' | 'Very high' |
| `models.effort.high` | '高' | 'High' |
| `models.effort.light` | '轻量' | 'Light' |
| `models.effort.low` | '低' | 'Low' |
| `models.effort.max` | '最高' | 'Max' |
| `models.effort.medium` | '中' | 'Medium' |
| `models.effort.minimal` | '极低' | 'Minimal' |
| `models.effort.none` | '无' | 'None' |
| `models.effort.off` | '关闭' | 'Off' |
| `models.effort.on` | '开启' | 'On' |
| `models.effort.ultra` | '极限' | 'Ultra' |
| `models.effort.xhigh` | '超高' | 'X-high' |
| — | **模型管理** | — |
| `models.manage.title` | '模型管理' | 'Models' |
| `models.manage.disabled` | （key 未找到） | — |
| `models.manage.missing` | （key 未找到） | — |
| `models.manage.empty` | （key 未找到） | — |

### 2.10 其它页面与卡片

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **定时任务** | — |
| `timers.deviceA11y` | '{device}，{note}' | '{device}, {note}' |
| `timers.deviceCount` | '{count} 条任务' | '{count} timers' |
| `timers.deviceEmpty` | '还没有任务' | 'No timers yet' |
| `timers.deviceFailed` | '没读出来' | 'Could not load' |
| `timers.deviceOffline` | '这台设备还没有连上' | 'This device is not connected yet' |
| `timers.empty` | '这条对话还没有自动化任务，在会话里让它建一个就会出现在这里' | 'This chat has no timers yet. Ask the agent in the chat to create one and it shows up here.' |
| `timers.loading` | '正在读取' | 'Loading' |
| `timers.nextRun` | '下次计划时间：{time}' | 'Next run: {time}' |
| `timers.noDevice` | '还没有添加设备' | 'No devices yet' |
| `timers.onlyThisChat` | '只看这条对话' | 'This chat only' |
| `timers.onlyThisChatDevice` | '只看这条对话 · {device}' | 'This chat only · {device}' |
| `timers.refresh` | '刷新' | 'Refresh' |
| `timers.rowA11y` | '{title}，{state}，{frequency}' | '{title}, {state}, {frequency}' |
| `timers.search` | '搜索自动化任务' | 'Search timers' |
| `timers.searchClear` | '清空搜索' | 'Clear search' |
| `timers.stateOn` | '已开启' | 'on' |
| `timers.title` | '定时任务' | 'Timers' |
| `timers.titleSession` | '定时任务 · {title}' | 'Timers · {title}' |
| `timers.unsupported` | '这台电脑上没有定时任务功能（插件版本可能偏旧）' | 'This computer has no timers (its plugin may be too old)' |
| — | **统计** | — |
| `stats.title` | '统计' | 'Usage' |
| `stats.composition.title` | '上下文构成' | 'Context composition' |
| `stats.models.title` | '模型用量' | 'Model usage' |
| `stats.heat.title` | '最近 {count} 周' | 'Last {count} weeks' |
| `stats.sessions.title` | '会话' | 'Chats' |
| `stats.sessions.empty` | '这个范围内还没有会话记录' | 'No chats in this range' |
| `stats.sessions.untitled` | '未命名会话' | 'Untitled chat' |
| `stats.error.title` | '统计没取到' | 'Could not load usage' |
| `stats.error.offline` | '设备都离线了，暂时取不到统计' | 'All devices are offline right now' |
| `stats.error.noDevice` | '还没有可用的设备' | 'No devices available yet' |
| `stats.kpi.daysSubHint` | '有量的日子' | 'days with usage' |
| `stats.range.a11y` | '统计范围 {label}' | 'Usage range: {label}' |
| — | **收藏夹** | — |
| `bookmarks.title` | '收藏夹' | 'Bookmarks' |
| `bookmarks.empty` | '还没有收藏' | 'No bookmarks yet' |
| `bookmarks.emptyHint` | '在消息或内容菜单中点收藏，就能在这里查看。' | 'Tap the bookmark action in a message or content menu to keep it here.' |
| `bookmarks.search` | '搜索标题、备注、标签或内容' | 'Search titles, notes, tags or content' |
| `bookmarks.notePlaceholder` | '添加备注' | 'Add a note' |
| `bookmarks.tagsPlaceholder` | '用逗号分隔标签' | 'Separate tags with commas' |
| `bookmarks.deleteConfirm` | '删除选中的 {count} 条收藏？此操作不可撤销。' | 'Delete {count} selected bookmarks? This cannot be undone.' |
| `bookmarks.error.delete` | '删除失败，请重试' | 'Deletion failed. Try again.' |
| `bookmarks.export.title` | '本机收藏' | 'Local bookmarks' |
| — | **技能** | — |
| `skills.count` | '共 {count} 个技能' | '{count} skills' |
| `skills.empty` | '这里还没有技能，点「新建」写一个。' | 'No skills here yet. Tap “New” to write one.' |
| `skills.new` | '新建' | 'New' |
| `skills.searchPlaceholder` | '搜索技能' | 'Search skills' |
| `skills.createTitle` | '新建技能' | 'New skill' |
| `skills.editTitle` | '编辑「{name}」' | 'Edit “{name}”' |
| `skills.content` | '正文（Markdown）' | 'Content (Markdown)' |
| `skills.namePlaceholder` | 'my-skill' | 'my-skill' |
| `skills.save` | '保存' | 'Save' |
| `skills.deleted` | '已移入回收站' | 'Moved to trash' |
| `skills.trash` | '回收站' | 'Trash' |
| `skills.errInvalidName` | '技能名只能用小写字母、数字和连字符' | 'Skill name may only use lowercase letters, digits and hyphens' |
| `skills.errFrontmatter` | '正文缺少 name / description 头（frontmatter）' | 'Content is missing the name / description frontmatter' |
| `skills.listFailed` | '读取技能列表失败' | 'Failed to load skills' |
| `skills.offline` | '这台设备还没连上宿主' | 'This device is not connected to the host yet' |
| — | **Agent 预设** | — |
| `presets.count` | '{count} 个预设' | '{count} presets' |
| `presets.hint` | '点开可以看正文；设为默认之后，新开的对话就用那一档。' | 'Tap one to read its body; set it as default and new chats will use it.' |
| `presets.identifier` | '标识符' | 'Identifier' |
| `presets.displayName` | '显示名（可选，最长 {max} 字）' | 'Display name (optional, up to {max} characters)' |
| `presets.defaultSet` | '新开的对话将使用「{name}」' | 'New chats will use "{name}"' |
| `presets.removed` | '已删除预设 {name}' | 'Deleted preset {name}' |
| `presets.listFailed` | '读取 Agent 预设名单失败' | 'Could not read the agent preset list' |
| `misc.preset.managerEmpty` | '这台宿主没有可管理的 Agent 预设' | 'This host has no agent presets to manage' |
| — | **反馈** | — |
| `feedback.addFile` | '文件' | 'File' |
| `feedback.addMedia` | '图片' | 'Photos' |
| `feedback.attachmentLimit` | '一条反馈最多 {count} 个附件' | 'At most {count} attachments per message' |
| `feedback.attachmentTooLarge` | '单个附件不能超过 {size} MB' | 'Each attachment must not exceed {size} MB' |
| `feedback.closed` | '已关闭' | 'Closed' |
| `feedback.compose` | '写反馈' | 'Write feedback' |
| `feedback.intro` | '遇到问题、或者有想加的东西，写在这里。可以带上截图、视频或文件，我们会一条条看。' | 'Hit a problem, or want something added? Write it here. Screenshots, videos and files are welcome — we read every one.' |
| `feedback.listEmpty` | '还没有反馈' | 'No feedback yet' |
| `feedback.newReplies` | '有 {count} 条新回复' | 'New replies: {count}' |
| `feedback.placeholder` | '说说遇到的问题…' | 'Describe what went wrong…' |
| `feedback.railUnread` | '反馈，有 {count} 条新回复' | 'Feedback, {count} new replies' |
| `feedback.refresh` | '刷新' | 'Refresh' |
| `feedback.sceneRecorded` | '已记录现场' | 'Scene recorded' |
| `feedback.send` | '发送' | 'Send' |
| `feedback.sendThisIssue` | '发送此问题' | 'Send this issue' |
| `feedback.sending` | '正在发送…' | 'Sending…' |
| `feedback.sent` | '已发送' | 'Sent' |
| `feedback.source` | '来源' | 'Source' |
| `feedback.staff` | '官方' | 'Support' |
| `feedback.title` | '反馈' | 'Feedback' |
| — | **更新** | — |
| `update.title` | '发现新版本' | 'New version available' |
| `update.titleWithVersion` | '发现新版本 v{version}' | 'Version v{version} is available' |
| `update.beta.title` | '检测测试版' | 'Check beta updates' |
| `update.alerts.title` | '弹窗提醒' | 'Pop-up alerts' |
| `update.busyHint` | '下载中，请勿关闭' | 'Downloading, keep the app open' |
| `update.downloadHint` | '下载中，可以切到后台，回来还能接着看进度' | 'Downloading. You can switch away and come back to watch the progress.' |
| `update.staged.hint` | '新版本已经下载好了，重启应用即可生效。' | 'The new version is already downloaded. Restart the app to apply it.' |
| `update.history.title` | '最近更新' | 'Recent updates' |
| `update.history.empty` | '还没有更新记录' | 'No updates recorded yet' |
| `update.bubble.swipeHint` | '上滑或右滑可以收起' | 'Swipe up or right to dismiss' |
| `update.retry` | '重试' | 'Retry' |
| — | **本次产出 / 运行时间线 / 内置浏览器** | — |
| `artifacts.title` | '这次的产出' | 'What this run produced' |
| `artifacts.menu` | '这次的产出' | 'What this run produced' |
| `artifacts.empty` | '这次还没有产出' | 'Nothing produced yet' |
| `artifacts.packEmpty` | '选择要打包的文件' | 'Pick files to bundle' |
| `artifacts.error.emptySelection` | '没有可打包的文件' | 'No files to bundle' |
| `runTimeline.title` | '运行时间线' | 'Run timeline' |
| `runTimeline.empty.title` | '还没有可回看的运行记录' | 'No runs to look back on yet' |
| `runTimeline.error.title` | '读取运行记录失败' | 'Couldn’t load the run record' |
| `runTimeline.axis.untitled` | '第 {turn} 轮' | 'Turn {turn}' |
| `previewBrowser.title` | '内置浏览器' | 'Built-in browser' |
| `previewBrowser.addressPlaceholder` | '输入网址或端口' | 'Enter URL or port' |
| `previewBrowser.idleHint` | '在上方地址栏输入网址或 localhost:端口（回车前往），或在对话里点一下链接，页面就会显示在这里。回到对话后，也可以从这个入口重新进来。' | 'Type a URL or localhost:port in the address bar above and press Enter, or tap a link in the chat — the page opens here. After going back to the chat you can return through this entry.' |
| `previewBrowser.commentTitle` | '批注' | 'Comment' |
| `previewBrowser.annotateHint` | '点页面上的元素，写一句要改什么' | 'Tap an element on the page, then say what should change' |
| — | **侧轨（edgeRail）** | — |
| `edgeRail.action.run` | '点按执行' | 'Tap to run' |
| `edgeRail.action.theme` | '日夜间切换' | 'Day / night' |
| `edgeRail.collapse` | '收起侧轨' | 'Collapse rail' |
| `edgeRail.expand` | '展开侧轨' | 'Expand rail' |
| `edgeRail.group.pages` | '页面' | 'Pages' |
| `edgeRail.group.quick` | '快捷开关' | 'Quick actions' |
| `edgeRail.group.settings` | '设置' | 'Settings' |
| `edgeRail.minimize` | '最小化' | 'Minimize' |
| `edgeRail.more` | '更多' | 'More' |
| `edgeRail.restore` | '还原' | 'Restore' |
| `edgeRail.settings` | '侧轨' | 'Edge rail' |
| `edgeRail.settings.add` | '添加' | 'Add' |
| `edgeRail.settings.empty` | '还没有固定的入口，点下面「添加」挑一个。' | 'No pinned entries yet. Tap “Add” below to pick one.' |
| `edgeRail.settings.entries` | '固定的入口' | 'Pinned entries' |
| `edgeRail.settings.entriesHint` | '按住一行可以上下拖动排序' | 'Press and hold a row to drag it up or down' |
| `edgeRail.settings.expand` | '默认展开' | 'Expanded by default' |
| `edgeRail.settings.expandSummary` | '收起时只留边缘那颗圆钮，点它才展开' | 'When collapsed only the round handle stays; tap it to expand' |
| `edgeRail.settings.remove` | '移除' | 'Remove' |
| `edgeRail.settings.reset` | '位置复位' | 'Reset position' |
| `edgeRail.settings.resetSummary` | '把侧轨放回屏幕纵向的正中间' | 'Put the rail back to the vertical center' |
| `edgeRail.settings.show` | '显示侧轨' | 'Show edge rail' |
| `edgeRail.settings.showSummary` | '关掉后整条侧轨隐藏' | 'Turn off to hide the whole rail' |
| `edgeRail.settings.side` | '贴边位置' | 'Position' |
| `edgeRail.settings.sideLeft` | '左侧' | 'Left' |
| `edgeRail.settings.sideRight` | '右侧' | 'Right' |
| `edgeRail.settings.sideSummary` | '侧轨贴屏幕左侧还是右侧' | 'Which side of the screen the rail sticks to' |
| `edgeRail.settings.summary` | '显示侧轨、挑放哪些入口' | 'Show the edge rail and pick its entries' |
| `edgeRail.title` | '侧轨' | 'Edge rail' |
| — | **收件箱 / 文件转发 / 目录浏览** | — |
| `misc.share.title` | '文件转发' | 'Forward files' |
| `misc.share.inbox.title` | '收件箱' | 'Inbox' |
| `misc.share.inbox.empty` | '还没有分享进来的内容' | 'Nothing shared in yet' |
| `misc.share.inbox.emptyHint` | '从其他应用分享内容进来，会先落在这里' | 'Share something from another app and it lands here first' |
| `misc.share.inbox.clear.title` | '清空收件箱？' | 'Clear the inbox?' |
| `misc.share.deviceOffline` | '这台设备现在连不上，文件传不过去' | 'This device is unreachable right now, so the file cannot be sent.' |
| `misc.share.untitled` | '未命名内容' | 'Untitled content' |
| `misc.files.title` | '目录' | 'Directory' |
| `misc.files.empty` | '这个文件夹是空的' | 'This folder is empty' |
| `misc.files.filterPlaceholder` | '输入名称筛选这一层' | 'Filter this folder by name' |
| `misc.files.pickDevice` | '选择设备' | 'Choose a device' |
| `misc.files.offline` | '没连上' | 'Not connected' |
| `misc.files.dragHint` | '按住图标拖到对话中引用' | 'Hold the icon and drag into the chat to reference' |
| — | **崩溃兜底与错误占位** | — |
| `misc.crash.title` | '界面渲染出错' | 'Something broke while drawing this screen' |
| `misc.crash.hint` | '错误已被捕获，App 未崩溃。请把上面文字发给开发者定位。' | 'The error was caught, so the app did not crash. Send the text above to the developer.' |
| `misc.structural.maxTokensHint` | '回答被截断，已有输出保留在对话中。发送“继续”可让模型接着输出。' | 'The reply was cut off; what came out is kept in the chat. Send “continue” to let the model keep going.' |
| `misc.region.title` | '这一块没画出来' | 'This part of the screen did not render' |
| `misc.region.hint` | '只影响这一块，其他页面照常可用。' | 'Only this part is affected — the rest of the app still works.' |
| `misc.subagent.dockTitle` | '子代理' | 'Subagents' |
| `misc.subagent.empty` | '这个会话没有派出过子代理' | 'This chat has not spawned any subagents' |
| `misc.contact.title` | '联系我们' | 'Contact us' |
| `misc.toast.swipeHint` | '向上滑动可以关掉这条提示' | 'Swipe up to dismiss this notice' |
| — | **关于** | — |
| `about.title` | '关于' | 'About' |
| `about.entry.summary` | '我为什么做这个 APP' | 'Why I built this app' |

## 3. 视觉设计令牌

### 3.1 色彩

从 bundle 的字符串池里取到的颜色字面量（去重后按明度归类）。App **同时支持深色与浅色，默认跟随系统**
（`settings.brand.theme.auto` = 自动），设置里可强制深色/浅色。

**深色主题（主用）**

| 角色 | 观测到的值 | 说明 |
| --- | --- | --- |
| 页面底色 | `#090a0d` `#111111` `#151517` | 最暗的一档，接近纯黑的中性色 |
| 卡片 / 输入框底 | `#222326` `#232324` `#242526` `#252528` `#2b2d31` `#2c2c2e` `#2d2d31` | 比底色亮一档，逐级抬升 |
| 抬升面 / 悬浮 | `#33353d` `#353638` `#404040` `#555555` | 弹层、被按下的行 |
| 主文字 | `#e2e2e6` `#e8eaed` `#cfd3d6` | 正文近白但压一点饱和 |
| 次文字 / 说明 | `#8b8f96` `#8b9098` `#8b93a1` `#858b94` `#9a9aa2` `#a1a1a1` `#adb2b8` | 摘要、时间、占位符 |
| 分隔线 / 描边 | `#2b2d31` `#33353d`；半透明白 `rgba(255,255,255,0.06/0.08/0.12/0.16)` | 1px 线用半透明白更常见 |
| 遮罩 | `rgba(0,0,0,0.3/0.45/0.5/0.55/0.7/0.92)` `rgba(10,10,12,0.92)` `rgba(22,23,27,0.7)` | sheet 背景、图片压暗 |

**浅色主题**

| 角色 | 观测到的值 |
| --- | --- |
| 页面底 | `#F7F8FA` 系（`#f7f7f8` `#F3F4F6`）、纯白 `#FFFFFF` |
| 分隔线 | `#E8E8E8` `#EEEEEE` `#F0F0F0` `#DDDDDD` `#CCCCCC` |
| 描边深色 | `#AAAAAA` `#6B7280` `#374151` `#1F2937` `#111827` |
| 卡片底 | `#FFFFFF` + 半透明黑描边 `rgba(17,17,17,0.10/0.12/0.14)` |

**品牌与语义色**

| 角色 | 观测到的值 |
| --- | --- |
| 主强调（蓝） | `#1868DB` `#2584e8` `#4d93f8` `#2196F3` `#0285FF` `#0b5fb8` `#0e3074` |
| 蓝的半透明填充 | `rgba(103,158,254,0.12/0.24/0.32)` `rgba(77,107,254,0.10/0.22/0.26)` `#e4edfd` |
| 成功/在线（绿） | `#34C759` `#22c55e` `#2fbf71` `#7EE787` `#1A7F37` `#2b7530` `#c5e5cc` `#1f3327` |
| 警告（橙/黄） | `#FFA657` `#ffa94d` `#ffb400` `#e3b341` `#e8a33d` `#f97316` `#FEF08A` `#ffe58f` `#8a5300` `#b45309`；填充 `rgba(245,158,11,0.16)` `rgba(180,83,9,0.12)` |
| 错误/危险（红） | `#FF453A` `#ff8f88` `#e5533d` `#c62828` `#d62728` `#E01E5A` `#FF6FA8` `#FF7B72`；填充 `rgba(242,90,90,0.12)` `rgba(255,60,55,0.12)` `rgba(198,40,40,0.10)` `#FDF2F4` |
| 紫（技能/特殊） | `#6d28d9` `#7c3aed` `#8b5cf6` `#a855f7` `#4c1d95` |
| 青（强调次色） | `#32D1C6` `rgba(19,196,249,.59)` |
| 代码/语法 | `#a626a4`（关键字紫）；代码块底与行内代码用主题面 + `#e8eaed`/`#111827` 文字 |

### 3.2 圆角、字号、字重、间距

以下是从全部样式对象里统计出的**使用频次**（括号内为出现次数），可作为鸿蒙版的取值参考：

| 令牌 | 常用值（次数） |
| --- | --- |
| `borderRadius` | 12(135) · 10(102) · 8(80) · 16(54) · 6(42) · 4(38) · 14(27) · 999(25) · 2/3/9(17) |
| `fontSize` | 12(313) · 13(280) · 11(170) · 14(152) · 15(99) · 16(46) · 10(42) · 10.5(18) · 12.5(12) · 9(11) · 18(9) · 20(8) |
| `lineHeight` | 18(188) · 20(136) · 16(73) · 15(52) · 19(48) · 17(35) · 24(33) · 22(27) · 21(27) · 14(18) → 约为字号 1.4–1.5 倍 |
| `fontWeight` | `'600'`(254) · `'700'`(77) · `'500'`(73) · `'400'`(2) · `'300'`(1) · `'900'`(1) |
| `gap` / `rowGap` / `columnGap` | 8(162) · 6(100) · 10(100) · 12(58) · 4(52) · 2(42) · 3(15) · 16(8) |
| `paddingHorizontal` | 12(140) · 10(85) · 16(75) · 8(60) · 14(51) · 4(40) · 2(34) · 6(23) |
| `paddingVertical` | 8(71) · 10(65) · 4(59) · 6(41) · 12(35) · 2(25) · 9(23) |
| `padding` / `paddingTop` / `paddingBottom` | 多为 2/4/6/8/10/12/16/24 |
| `borderWidth` | 1(58) · 2(4) · 1.5(3) · 0(2) |
| `minHeight`（可点区域） | 44(27) · 32(12) · 36(12) · 34(11) · 28(8) · 40(8) · 56(8) |
| 阴影 | `shadowOpacity` 0.18–0.34；`shadowRadius` 10/12/14/16；Android `elevation` 2/6/11/12/20 |
| 弹层宽度 | `maxWidth` 360/420/520（另有 `'100%'` 24 次、`'82%'` 3 次） |
| 透明度（禁用/次要） | 0.6(21) · 0.7(18) · 0.5(12) · 0.45(10) · 0.4(10) · 0.75/0.72/0.85 |

**字体**：正文用系统字体（RN 默认，对应鸿蒙的 HarmonyOS Sans）；等宽只出现 `monospace`(22 次) 与 `Courier`、
`sans-serif`(5 次)。数学公式用 bundle 内自带的 21 个 KaTeX 字体（`assets/fonts/KaTeX_*.ttf`，
含 AMS / Caligraphic / Fraktur / Main / Math / SansSerif / Script / Size1-4 / Typewriter）——
鸿蒙版若要支持 LaTeX 公式，需要把这批字体一起打包。

**图标的实话**：bundle 里**没有** Ionicons / MaterialIcons 字形映射表（只搜到 2 个像名字的字符串），
所以**无法给出图标名**。可复刻的信息只有：入口图标是**圆形按钮**（抽屉顶部一排、侧轨贴边圆钮）、
状态用**小圆点**、导航行右侧用 **chevron**、开关用系统 Switch。鸿蒙版建议直接用 Symbol / 自绘 SVG。

**动画**：只能确认「有」的地方——正在配对/正在检测线路的动效、流式输出的打字机式追加、
更新气泡可上滑/右滑收起、侧轨可拖动排序、背景图长按预览。具体时长与曲线**不可得**，请自定。

## 4. 对话页细节（复刻重点）

### 4.1 消息气泡

- **用户消息**右对齐、圆角气泡，宽度不铺满；气泡正下方一行 11px 次要色状态：
  `chat.bubble.sending` 发送中… → `chat.bubble.sent` 已发送 → `chat.bubble.taken` 已交给 AI；
  失败/等待另有两种：`chat.bubble.sendFailed` 发送失败（可 `chat.bubble.retryNow` 立即重试）、
  `chat.bubble.waiting` 等待网络（`chat.bubble.waitingA11y` 说明联网后自动发送）。
- **AI 消息**左对齐，通常是整宽分组卡（一个 assistant turn 一个容器），内部依次是：
  思考过程 → 工具调用行 → Markdown 正文 → 附加卡片（审批/提问/目标/任务清单/产物/图片）。
- **长消息折叠**：超过阈值折叠，尾部给 `chat.bubble.expandLong` 展开全文 / `chat.bubble.collapseLong` 收起全文；
  a11y 文案 `chat.bubble.expandLongA11y` 会带字数（`{count}` 字）。
- **消息菜单**（长按/三点）：`copyMessage` 复制消息、`copyAnswer` 复制回答、`quote` 引用、
  `bookmark` 收藏、`createBranch` 创建分支、`resend` 重新发送。
- **阅读位置标记**：`chat.readMarker.*`（上次看到这儿）。

### 4.2 Markdown / 代码块

- 支持标题、列表、表格、任务列表、引用、链接、行内代码、代码块、图片、KaTeX 公式（字体已内置）。
- 代码块：`chat.markdown.codeBlock` 标识代码块容器；有等宽字体、横向滚动与「自动折行」开关
  （`chat.markdown.wrap`）；超长代码只渲染前若干行并提示 `chat.markdown.codeTooLong`。
- 表格：`chat.table.*`，可导出 CSV（`chat.table.exportCsv`）。
- 选中文本可 `chat.selection.ask`（问这句）、`chat.selection.rewrite`（改这段）。

### 4.3 流式输出与工具调用

- 流式期间显示「正在处理」的进度条与阶段文案（`chat.deepDiving.*`）：
  `正在处理` / `已执行 {n} 秒` / `没有新进展` / `正在换线路` / `点此重连`。
- **结束时压缩成一行过去式摘要**（`chat.process.*`）：`运行了代码`、`执行了命令`、`修改了文件`、
  `已搜索代码`、`已读取文件`、`已搜索网页`、`已访问网页`、`已协调子智能体`，并带 `{count} 步` 与用时。
- **工具调用行**：可折叠的一行，标题来自 `chat.tool.title.*`（40+ 条，如「运行命令」「读取」「编辑」
  「写入」「搜索」「代码」「工具调用」「创建子智能体」「创建队友」「团队任务」「终端」「定时任务」…），
  展开后是参数/输出两段（`chat.step.*`：`参数`、`输出`、`正在读取…`、`内容过长，已截断`、`翻译中…`、`查看原文`）。
- **来源**：回答底部列来源（`chat.sources.*`：`来源: 网页/文件/搜索/截图/App`，`共 {n} 条`）。

### 4.4 卡片（都在消息流里内联）

| 卡片 | 关键文案 |
| --- | --- |
| 审批卡 | `允许一次` / `拒绝` / `等待审批` / 拒绝理由输入框 |
| 提问卡 | `下一题` / `上一题` / `跳过` / `提交` / `推荐` / `请先完成这道问题。` |
| 计划审阅 | `计划待审` / `同意执行` / `要求修改` / `改动 {n} 个文件` / `改动前` / `改动后` |
| 目标卡 | `进行中的目标` / `已暂停的目标` / `受阻的目标` + `立了/停了 {time}` + `暂停/恢复/取消/编辑` |
| 任务清单 | `任务` / `待处理` / `进行中` / `已完成` |
| 智能体团队 | `智能体团队` / `{n} 位成员` / `共享任务` / `有下级` / `打开子代理` |
| 后台任务 | `运行中` / `已完成` / `已失败` / `已取消` + `已运行 {time}` / `耗时 {time}` |
| 停止收尾 | `已停止 · 本轮交代` + `做了什么` / `看到了什么` / `没做完的部分` + `继续` |
| 交付产物 | `交付文件 {n} 个` / `计划 · Markdown` / 表格 + `导出 CSV` |
| 图片 | `图片预览` / `保存到相册` / `分享这张图片` / `工具输出图片` |

### 4.5 输入器（Composer）

- 结构：上方引用/待发队列，中间多行 TextInput（自动增高），下方一行工具条。
- 占位符：普通态 `chat.composer.placeholder`（发消息或创建任务，/ 调用指令，@ 文件或对话）；
  空对话态 `chat.composer.placeholderHero`（描述你想要构建的内容，/ 调用指令，@ 文件或对话）。
- 按钮：附件（文件/媒体/拍照/原图）、`@` 提及（引用文件、引用会话）、`/` 指令、
  模型选择（`chat.composer.modelPicker`）、权限模式 chip（仅可查看 / 工作区内修改 / 完全权限）、
  推理等级、计划模式 chip、麦克风、发送 / 停止（`chat.composer.send` / `chat.composer.stop`，
  停止需二次确认「停止这一轮？」）。
- 待发队列：断网时消息排队，行内显示 `排队消息`，可编辑/丢弃（`sessions.outbox.*`）。
- 长文本：`编辑长文本` 进入全屏编辑。

### 4.6 滚动、加载与提示

- 默认**跟随 AI 回复**自动滚到底（可在设置里关：`settings.followReplies.title`）。
- 向上翻历史时：顶部 `chat.stream.loadingOlder` 正在加载更早…；失败 `chat.stream.olderFailed`
  （更早的历史没加载出来 · 点此重试）；离开底部后右下角出现 `chat.screen.backToBottom` 回到底部。
- 离线/异常：消息流顶部插一条通知条（`chat.notice.*`）：网络已断开，正在等待网络 /
  这台电脑现在没连上，正在等它回来 / 实时连接中断，正在重连… / 内容可能不是最新的，点此重试 /
  局域网直连被系统挡住了 + 打开设置。
- 会话目录（outline）：`chat.outline.title`，空态 `chat.outline.empty` 还没有可以跳转的内容。
- 上下文统计：`chat.context.title`，含缓存命中率、输入/输出 token、首 token 平均耗时；空态 `chat.context.empty`。

## 5. 会话列表细节

### 5.1 单行布局

```text
┌──────────────────────────────────────────────┐
│ 标题（未命名→“会话”）        ●   12分钟      │  ← 15–16px/600，右侧相对时间 11px
│ 工作区名 · 最后一条预览 …                    │  ← 11–12px/次要色，单行省略
└──────────────────────────────────────────────┘
```

- 状态点（`drawer.status.*`）：运行中 / 待阅读 / 失败；置顶行在单独分组 `drawer.pinnedSessions`。
- 相对时间用 `sessions.time.*`（刚刚 / N分钟 / N小时 / N天 / N个月 / N年）。
- 「关注会话」区（`drawer.attention.title`）会额外显示等待时长与层级原因，可展开一档。
- 标签：`drawer.tags.*`，搜索框里用 `#tag` 过滤。

### 5.2 分组、排序、搜索

- 三视图：会话（默认）/ 工作区 / 已归档，分段控件在抽屉顶部（`drawer.view.*`）。
- 分组方式：按工作区（默认）或按时间（`drawer.agent.week` 过去 7 天、`drawer.agent.earlier` 更早）；
  视图选项里还可切「排序方式：最近更新 / 手动排序」（`drawer.viewOptions.*`）。
- 搜索：`drawer.search.placeholder` 搜索会话名称；**只搜标题与项目名**，正文只搜已缓存的会话
  （`drawer.searchCachedNote` 会说明这点）。
- 空态：`drawer.empty` 暂无会话 / `drawer.emptySearch` 无匹配会话 / `drawer.archived.empty` 没有已归档的会话。

### 5.3 手势与批量操作

- 右滑归档（`drawer.row.hint.swipeArchive` 向右滑动可归档此会话）；三点/长按出菜单；
  归档后 toast 可撤销（`sessions.archive.toastText` + `toastFilter` + `toastUndo`）。
- 运行中的会话归档需二次确认：`sessions.archive.activeTitle` 该会话仍在运行 /
  `sessions.archive.activeMessage` + `sessions.archive.stopAndConfirm` 停止并归档。
- 批量：进入多选（`drawer.select.title`），可全选/已读/打标签/归档/移除，计数 `{n} 条对话`。
- 工作区行可重命名、删除（`drawer.deleteWorkspace`），手动排序（长按拖动）。

## 6. 设置与配对细节

### 6.1 设置页结构

五个分组卡片，行风格统一（左标题 + 右摘要/值，导航行带 chevron，开关行带 Switch）：

| 分组 | 行 |
| --- | --- |
| 外观 `settings.group.appearance` | 个性化（主题/字号/背景/Logo）· 语言 |
| 设备 `settings.group.devices` | 设备管理（`{n} 台已配对设备 · 添加、管理与配置宿主`）|
| 提醒与输入 `settings.group.preferences` | 跟随 AI 回复 · 回车发送 · 触觉反馈 · 恢复上次的对话 · 点会话直接进对话 · 锁屏实时活动 · 语音输入 |
| 更新与维护 `settings.group.maintenance` | 模型管理 · 渠道管理 · 扩展 · 清理 · 调试面板 · 应用更新 |
| 订阅 `settings.group.subscription` | 试用/订阅/买断状态行 |

### 6.2 主题与语言切换

- 主题三项：自动 / 深色 / 浅色（`settings.brand.theme.*`），另有抽屉顶部一键切换（`drawer.logo.themeToDark`、`themeToLight`）。
- 字号四档：小 / 标准 / 大 / 超大（`settings.brand.font.*`），全局生效（影响消息正文与列表）。
- 语言：`跟随系统` + 11 种语言；当前项显示 `跟随系统 · {language}`。
- 个性化还含：对话背景图（铺图方式=完整显示/铺满裁切、背景浓度、铺满范围=整页/只铺消息区、长按预览）、
  Sidebar Logo 与名称（`只改侧栏顶上这一处`）。**这是鸿蒙版最容易被忽略但用户最在意的一页。**

### 6.3 配对流程（两端）

手机端：欢迎页 → 「怎么拿到配对信息」四步卡 → 扫码（扫到自动开始）→ 线路探测进度 → 绑定成功并命名设备。

1. `pair.scanStart` 扫码配对 / `pair.scanAdd` 扫码添加 / `pair.scanFromAlbum` 从相册中选 /
   `pair.scanFull` 全屏扫码 / `pair.scanTapToStart` 点击启动相机。
2. 取景提示：`pair.scanHint` 把电脑面板上的二维码放进框里，扫到就自动配对。
3. 进度：`pair.pairing` 正在配对…；引导页里 9 条线路并行探测，先通的先用。
4. 失败：`pair.fail.title` 配对没成功 + 按线路类型给三种归因
   （`pair.fail.lan` / `pair.fail.relay` / `pair.fail.provider`）+ `pair.fail.restartHint` 重启 DSH。
5. 兜底：`pair.retry` 重新扫 / `pair.retrySame` 再试一次 / `pair.help.title` 遇到问题？（微信群）/
   `pair.reset.title` 重置本机凭据？。

电脑端要求（引导页原话）：装移动端插件 → 打开配置页面并开远程控制 → 配好网络（国内选服务商、国际用 Cloudflare）
→ 页面给出二维码 → 手机扫。

### 6.4 连接状态显示

- 设备卡：在线/离线（`devices.state.online/offline`）、通道标签（直连/局域网/中转/P2P/公网直连/Cloudflare 兜底/Tailcat 隧道/TCP）、
  网络体检徽标（`devices.network.healthBadgeA11y` 有线路没走通，点开查看）。
- 对话页顶部断线横幅 + 输入器禁用态；重连中显示 `common.resume.recovering` 正在恢复连接…，
  失败给 `common.resume.stalled` 连接没有恢复 + `common.resume.action` 重新连接。
- 设备离线时各页面给专用文案（如 `sessions.deviceUnavailable.new`、`skills.offline`、`timers.deviceOffline`）。

## 7. 给鸿蒙版的落地建议

1. **导航**：用 `SideBarContainer`（或自绘抽屉）+ `Navigation` 栈。抽屉顶部一排圆形按钮、三视图分段控件，
   与安卓版一致；平板/宽屏时抽屉常驻（对应 `drawer.sidebar`）。不要引入底部 Tab，安卓版没有。
2. **主题**：一开始就把颜色抽成 token（本文 3.1 的两张表可以直接做成 `resources/base/element/color.json` + 深色档），
   默认跟随系统、三态切换（自动/深色/浅色），字号四档用全局字体缩放。
3. **文案**：直接把第 2 章的 key 名当资源名（`string.json` 的 name 字段就用 `chat.bubble.sending` 这种形式），
   zh-Hans 与 en 两列原文照抄，其它语言按需补。
4. **对话页**是全部工作量的大头：先做「消息流 + 输入器 + 流式」三件套，再按第 4.4 节逐张卡片加。
   卡片全部内联在消息流里，不是弹窗。
5. **圆角/间距**沿用 12/10/8 + 4/6/8/10/12/16 这套值，最小可点高度 44vp，视觉上就能对上。
6. **公式**如果要支持，得把 `assets/fonts/KaTeX_*.ttf` 一起搬进 `resources/rawfile`。
7. **不要照搬**：图标名、动画曲线、精确像素（本文拿不到）；这些在鸿蒙版里按系统规范重做即可。

