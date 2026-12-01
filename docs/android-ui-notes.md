# AI-HUB（com.dsh.mobile）安卓客户端 UI 参考

> 目标读者：要在 HarmonyOS（ArkUI）上重做同一个客户端的人。本文记录**现有安卓版长什么样、说什么话**，
> 以便鸿蒙版直接沿用信息架构与文案，不必重新设计。

| 项 | 值 |
| --- | --- |
| 应用名（界面内） | AI-HUB（`onboarding.heroTitle`） |
| 包名 / 版本 | `com.dsh.mobile` / versionName `0.5.107`，nativeBuild `523` |
| 技术栈 | React Native + Hermes（bundle 43.7 MB，bytecode v99；`runtimeVersion` 178，`embeddedOtaId` 420） |
| 配对端 | 电脑上的 DeepSeek Harness（DSH）+ 其「移动端」插件 |
| 语言 | zh-Hans / zh-Hant / en / ja / ko / de / es / fr / pt / ru / tr |

## 0. 数据来源与可信度

**来源**：`_apk/res/` 被混淆成扁平文件名，`resources.arsc` 里只有 AppCompat 等库资源，
**这个 App 没有原生 strings.xml**——所有界面文字都在 `_apk/assets/index.android.bundle` 里。
对 Hermes 字符串表与对象字面量做了解析，共得到 **4999 个 i18n key**（4810 个有 zh-Hans、4782 个有英文）。
下文 key 名即代码里的键名，可以直接当鸿蒙 `string.json` 的 name 复用。

- 第 2 章的中英文字符串是**逐字取到的原文**，不是翻译或意译。
- 第 3 章的数值（字号、圆角、间距、颜色）是从样式对象**统计出的观测值**：能说明「用了哪些值、各用多少次」，
  但无法精确归属到某个组件。
- **拿不到、也不要在意**：图标名（bundle 里没有 Ionicons/MaterialIcons 字形表）、动画时长/曲线、精确像素布局。
  这些请按鸿蒙系统规范自行定，本文不做猜测。
- 全量 4999 条无法全列，第 2 章是按界面挑选的、与可见 UI 直接相关的部分（约 480 条）。

## 1. 信息架构与屏幕清单

### 1.1 整体结构

**没有底部 Tab 栏。**主框架是**左侧抽屉 + 内容区**：抽屉内三视图（会话 / 工作区 / 已归档），
顶部一排圆形入口，宽屏可常驻成侧边栏（`drawer.sidebar.open`），另有贴屏幕边缘的「侧轨」（`edgeRail`）。

```text
首次启动 → 引导(欢迎 → 怎么拿配对信息 → 扫码配对 → 绑定成功)
   │
   ▼
主框架（抽屉 + 内容区）
 ├ 抽屉：主题切换 · 会话/工作区/已归档 · 搜索 · 视图选项(分组/排序)
 │       顶部图标：公告 · 收藏 · 无限画布 · 统计 · 定时任务 · 设置
 ├ 会话列表（工作区分组 / 时间分组，含「关注会话」区）
 ├ 对话页（核心：消息流 + 输入器 + 内联卡片）
 ├ 设备管理 → 单设备(网络/插件/宿主设置) → 已授权手机
 └ 设置 → 个性化 · 语言 · 设备 · 模型/渠道 · 扩展 · 提醒与输入 · 隐私 · 清理
            · 语音 · 本机 Agent · 调试 · 更新 · 订阅 · 关于
```

### 1.2 屏幕总表

| # | 屏幕 / 路由 | 入口 | 用途 | 空 / 加载 / 错误态 |
| --- | --- | --- | --- | --- |
| 1 | 引导·欢迎 `onboarding.step.welcome` | 首启 | 品牌页：AI-HUB 大标题 + 副标题 + 3 条卖点 + 检查更新/发邮件 | — |
| 2 | 引导·怎么拿到配对信息 `onboarding.setup.title` | 上一步 | 四张步骤卡（装插件/开配置页/配网络/回手机扫码） | — |
| 3 | 引导·扫码配对 `onboarding.fill.title` | 上一步 | 取景框 + 扫码/相册/全屏 + 9 条线路探测进度 | `scanTapToStart` 点击启动相机 |
| 4 | 引导·绑定成功 `onboarding.done.title` | 扫码成功 | 设备命名 + 完成 | `onboarding.done.subtitle` 可留空 |
| 5 | 抽屉 `drawer.*` | 左滑/按钮 | 三视图、搜索、会话列表、顶部图标 | `drawer.empty` / `drawer.emptySearch` |
| 6 | 会话列表（会话视图） | 抽屉 | 工作区分组 + 关注会话 + 时间分组 | `drawer.loading`；下拉刷新 |
| 7 | 会话列表（工作区 / 已归档） | 抽屉切换 | 工作区目录；归档会话可取消归档 | `drawer.archived.empty` |
| 8 | 对话页 `chat.*` | 点会话/新建 | 消息流、输入器、工具调用、审批/提问卡、产物 | 离线横幅、`chat.screen.sessionNotReady` |
| 9 | 新建会话 `sessions.newChat.title` | ＋ | 选设备 + 选工作区（目录） | `sessions.newChat.offline` |
| 10 | 设备管理 `devices.title` | 设置/抽屉 | 已配对设备 + 添加 | `devices.paired.emptyTitle` |
| 11 | 扫码添加 `devices.scan.title` | 设备页＋ | 扫电脑二维码 | `devices.scan.modalHint` |
| 12 | 单设备·网络 `devices.network.*` | 设备卡 | 9 种线路 + 一键测线路 + 网络体检 | `devices.state.offline` |
| 13 | 单设备·插件 `devices.plugin.*` | 设备卡 | 插件版本、重连中转、重启服务、重生配对码、吊销 | 各确认对话框 |
| 14 | 单设备·宿主设置 `devices.host.*` | 设备卡 | 宿主全部设置项（就地编辑，密钥只写不读） | `host.namespacesEmpty` |
| 15 | 已授权手机 `trust.devices.pageTitle` | 隐私/设备 | 这台电脑连过哪些手机，逐台撤销 | `trust.devices.empty` |
| 16 | 换新手机 `devices.sync.*` | 设备页 | 导出码/导入码搬设备 | `devices.sync.reason.offline` |
| 17 | 设置 `settings.title` | 抽屉齿轮 | 五个分组十余行 | — |
| 18 | 个性化 `settings.brand.title` | 设置 | 主题、字号、对话背景图、侧栏 Logo/名称 | 带对话页预览 |
| 19 | 语言 `settings.language.pageTitle` | 设置 | 跟随系统 + 11 种语言 | `systemSummary` 跟随系统 · {language} |
| 20 | 模型管理/渠道管理 `models.*` | 设置 | 渠道增删、模型开关、推理等级 | `models.picker.empty` |
| 21 | 技能 `skills.*` / 预设 `presets.*` | 设置/宿主 | 技能 Markdown 编辑、回收站；预设设为默认 | `skills.empty` / `misc.preset.managerEmpty` |
| 22 | 定时任务 `timers.title` | 抽屉 | 按设备分组、下次运行时间 | `timers.empty` / `timers.noDevice` |
| 23 | 统计 `stats.title` | 抽屉 | KPI、热力图、模型用量、会话排行 | `stats.error.title` |
| 24 | 收藏夹 `bookmarks.title` | 抽屉 | 收藏的消息，可搜索/标签/导出 | `bookmarks.empty` |
| 25 | 收件箱 `misc.share.inbox.title` | 分享进入 | 别的 App 分享进来的内容先落这里 | `misc.share.inbox.empty` |
| 26 | 运行时间线 `runTimeline.title` | 对话内 | 一轮里每一步的时序回看 | `runTimeline.empty.title` |
| 27 | 本次产出 `artifacts.title` | 对话内 | 本轮产出文件清单，可打包 | `artifacts.empty` |
| 28 | 内置浏览器 `previewBrowser.title` | 对话内链接 | 地址栏 + 网页 + 批注 | `previewBrowser.idleHint` |
| 29 | 调试面板 `settings.debug.title` | 设置 | 记录 UI/网络现场并上报 | `settings.debug.idle` |
| 30 | 反馈 `feedback.title` | 设置/侧轨 | 写反馈、带附件、看官方回复 | `feedback.listEmpty` |
| 31 | 关于 / 应用更新 | 设置 | 作者自述；检查更新、下载、安装 | `update.history.empty` |

### 1.3 每个屏幕的构成（复刻顺序）

**抽屉（主框架）**

- 顶部：可自定义名称与 Logo、深/浅主题切换、收起；三视图分段控件（会话/工作区/已归档）；搜索框；视图选项（分组方式、排序方式）。
- 列表：上方「关注会话」区（按原因分档、可再展开一档），下面时间分组（过去 7 天 / 更早），组标题 sticky；置顶单独一组。
- 会话行：标题 + 状态点 + 工作区 + 预览 + 相对时间；右滑归档、三点菜单、长按多选；底部圆形入口：公告、收藏、无限画布、统计、定时任务、设置。

**会话列表**

- 行高约 56–64vp、两行文本；状态点区分运行中/待阅读/失败。
- 空态 `drawer.empty`、搜索空态 `drawer.emptySearch`、归档空态 `drawer.archived.empty`、加载 `drawer.loading`。

**对话页**

- 顶栏：抽屉/返回、标题（点开出目录）、右侧「这一页的操作」。
- 正文：用户消息右对齐气泡 + 状态行；AI 消息左对齐整宽分组，含思考、工具调用、Markdown、卡片。
- 输入器：附件、@、/、模型、权限模式、推理等级、计划模式、麦克风、发送/停止；上方是引用条与待发队列。

**设置与设备**

- 设置：分组卡片列表，行 = 左标题 + 右摘要/值，导航行带 chevron、开关行带 Switch，危险操作二次确认。
- 设备卡：名称、备注、在线状态、通道标签、当前线路；分区为网络、插件、宿主设置、已授权手机。

**引导 / 配对**

- 顶部步骤条；扫码页取景框 + 相册/全屏备选；线路探测列表逐行显示状态。
- 失败页给一句人话结论 + 三种常见原因 + 重启 DSH 提示 + 重新扫/再试一次 + 遇到问题（微信群）。

## 2. 中英文文案（逐字原文）

`{xxx}` 为插值占位。英文列标「—」表示该 key 无英文条目。

### 2.1 通用动作与状态

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| `common.all` | 全部 | All |
| `common.back` | 上一步 | Back |
| `common.backA11y` | 返回 | Back |
| `common.cancel` | 取消 | Cancel |
| `common.close` | 关闭 | Close |
| `common.confirm` | 确定 | OK |
| `common.copied` | 已复制 | Copied |
| `common.copy` | 复制 | Copy |
| `common.copyAsMarkdown` | 复制为 Markdown | Copy as Markdown |
| `common.daysAgo` | {count} 天前 | {count} d ago |
| `common.delete` | 删除 | Delete |
| `common.done` | 完成 | Done |
| `common.edit` | 编辑 | Edit |
| `common.gotIt` | 知道了 | Got it |
| `common.hoursAgo` | {count} 小时前 | {count} h ago |
| `common.justNow` | 刚刚 | Just now |
| `common.loading` | 加载中 | Loading |
| `common.minutesAgo` | {count} 分钟前 | {count} min ago |
| `common.preview` | 试听 | Listen |
| `common.refresh` | 刷新 | Refresh |
| `common.retry` | 重试 | Retry |
| `common.retryConnecting` | 已重新加载，正在连接 | Reloaded; connecting |
| `common.retryDone` | 已重新加载 | Reloaded |
| `common.retryDraftReady` | 已放回输入框，请点发送 | Restored to the composer. Tap Send. |
| `common.retryFailed` | 重试失败，请再试一次 | Retry failed. Please try again. |
| `common.retryQueueMissing` | 这条消息已不在待发队列 | This message is no longer pending |

### 2.2 时间与相对时间

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **列表相对时间** | — |
| `sessions.time.days` | {count}天 | {count} d |
| `sessions.time.hours` | {count}小时 | {count} h |
| `sessions.time.justNow` | 刚刚 | Just now |
| `sessions.time.minutes` | {count}分钟 | {count} min |
| `sessions.time.months` | {count}个月 | {count} mo |
| `sessions.time.years` | {count}年 | {count} y |
| — | **「N 前」句式** | — |
| `common.minutesAgo` | {count} 分钟前 | {count} min ago |
| `common.hoursAgo` | {count} 小时前 | {count} h ago |
| `common.daysAgo` | {count} 天前 | {count} d ago |
| — | **对话内日期分隔** | — |
| `chat.day.otherYear` | {year}年{month}月{day}日 | {month}/{day}/{year} |
| `chat.day.sameYear` | {month}月{day}日 | {month}/{day} |
| `chat.day.today` | 今天 | Today |
| `chat.day.yesterday` | 昨天 | Yesterday |

### 2.3 首次启动引导（onboarding）

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **步骤名** | — |
| `onboarding.step.done` | 绑定成功 | Paired |
| `onboarding.step.fill` | 扫码配对 | Scan to pair |
| `onboarding.step.setup` | 怎么拿到配对信息 | Getting the pairing info |
| — | **欢迎页** | — |
| `onboarding.heroTitle` | AI-HUB | AI-HUB |
| `onboarding.heroSubtitle` | 独立的远程客户端，兼容电脑上的 DeepSeek Harness。 | An independent remote client compatible with DeepSeek Harness on your computer. |
| `onboarding.highlight.stream` | 收发消息，看流式输出 | Send messages and watch output stream in |
| `onboarding.start` | 开始使用 | Start using |
| `onboarding.update` | 检查更新 | Check for updates |
| — | **怎么拿到配对信息** | — |
| `onboarding.setup.title` | 怎么拿到配对信息 | Getting the pairing info |
| `onboarding.setup.subtitle` | 先在电脑上把网络配好，手机扫一下那里的二维码即可。 | Set up the network on your computer first; then scan the QR code there with your phone. |
| `onboarding.setup.install.title` | 先在电脑上装移动端插件 | Install the mobile plugin on your computer |
| `onboarding.setup.install.detail` | 打开 DeepSeek Harness 的插件页面，搜 {package} 并安装。 | Open the plugin page in DeepSeek Harness, search for {package}, and install it. |
| `onboarding.setup.open.title` | 打开它的配置页面 | Open its settings page |
| `onboarding.setup.open.detail` | 设置 →「移动端」→「打开配置页面」，并把里面的远程控制打开。 | Settings → “Mobile” → “Open settings page”, then turn on remote control there. |
| `onboarding.setup.info.title` | 在电脑上把网络配好 | Set up the network on your computer |
| `onboarding.setup.back.title` | 回到手机扫码 | Scan it on your phone |
| `onboarding.setup.back.detail` | 扫那张二维码，配对会自动完成。 | Scanning that QR code finishes pairing on its own. |
| — | **绑定过程** | — |
| `onboarding.progress.testing.title` | 正在检测线路 | Checking routes |
| `onboarding.progress.testing.caption` | 正在同时试探每条线路，谁先通就用谁去配对。 | Testing every route at once; the first one that answers will be used to pair. |
| `onboarding.progress.pairing.title` | 正在绑定 | Pairing |
| `onboarding.progress.pairing.caption` | 正在用最先连通的那条线路把配对信息交给电脑。 | Sending the pairing info to your computer over the first route that answered. |
| `onboarding.progress.done.title` | 绑定成功 | Paired |
| `onboarding.progress.done.caption` | 电脑已经认出这台手机。下面是每条线路的结果： | Your computer recognizes this phone. Here is the result for every route: |
| `onboarding.progress.fail.title` | 绑定失败 | Pairing failed |
| `onboarding.progress.finish` | 完成 | Done |
| — | **线路名（引导与设备页共用）** | — |
| `onboarding.progress.route.cloudflare` | Cloudflare | Cloudflare |
| `onboarding.progress.route.custom` | 第三方线路 | Third-party routes |
| `onboarding.progress.route.direct` | 直连 | Direct |
| — | **线路状态** | — |
| `onboarding.progress.status.idle` | 未配置 | Not configured |
| `onboarding.progress.status.testing` | 检测中… | Checking… |
| `onboarding.progress.status.ok` | 已连通 | Connected |
| `onboarding.progress.status.failed` | 不通 | Unreachable |
| `onboarding.progress.configured` | 已配置 | Configured |
| `onboarding.progress.ready` | 已就绪 | Ready |
| — | **绑定成功** | — |
| `onboarding.done.title` | 绑定成功 | Paired |
| `onboarding.done.subtitle` | 给这台电脑取个名字，以后接第二台、第三台时好分辨。留空也行。 | Name this computer so you can tell it apart once you add a second or third one. You can leave it blank. |
| `onboarding.deviceName.label` | 设备名称 | Device name |
| `onboarding.deviceName.placeholder` | 例如：书房的 Mac | e.g. Studio Mac |

### 2.4 配对（扫码 / 失败 / 重置）

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **扫码与失败** | — |
| `pair.albumBusy` | 正在识别… | Reading… |
| `pair.collapse` | 收起 | Collapse |
| `pair.fail.lan` | 连不上这台电脑。多半是这三种情况之一：手机和电脑不在同一个 WiFi、路由器把两台设备隔开了、电脑的系统防火墙没放行这个程序。 | Can’t reach this computer. It is almost always one of three things: the phone and the computer are not on the same Wi-Fi, the router is isolating the two devices, or the computer’s firewall is not letting this program through. |
| `pair.fail.provider` | 二维码里带着服务商线路或公网直连地址，这次走的是公网这一段，跟手机和电脑在不在同一个 WiFi 无关。常见是服务商隧道没在运行、公网直连地址已失效，或者这一段网络把它拦了。到电脑上的插件面板核对线路状态。 | The QR code carries provider routes or a public direct address, so this attempt went over the public internet — whether both are on the same Wi-Fi makes no difference. Usually the provider tunnel is not running, the public direct address is stale, or that leg of the network is blocking it. Open the plugin panel on the computer and check the route status. |
| `pair.fail.relay` | 二维码里带着中转地址，这次走的是公网这一段，跟手机和电脑在不在同一个 WiFi 无关。常见是中转没在运行，或者这一段网络把它拦了。到电脑上的插件面板看一眼中转状态。 | The QR code carries a relay address, so this attempt went over the public internet — whether both are on the same Wi-Fi makes no difference. Usually the relay is not running, or that leg of the network is blocking it. Open the plugin panel on the computer and look at the relay status. |
| `pair.fail.restartHint` | 如果插件是刚装上、或刚更新过，先在电脑上重启一次 DSH 再试。 | If the plugin was just installed or just updated, restart DSH on the computer once and try again. |
| `pair.fail.title` | 配对没成功 | Pairing did not go through |
| `pair.help` | 遇到问题 | Need help? |
| `pair.help.body` | 扫码加微信群，把手机上的报错，和电脑插件面板里的连接状态一起发进来。 | Scan the QR code to join our WeChat group, then send in the error on your phone together with the connection status shown in the plugin panel. |
| `pair.help.close` | 关闭 | Close |
| `pair.help.title` | 遇到问题？ | Need help? |
| `pair.pairing` | 正在配对… | Pairing… |
| `pair.reset.action` | 重置本机凭据 | Reset credentials |
| `pair.reset.confirm` | 重置 | Reset |
| `pair.reset.done` | 已清掉本机记录，重新扫一次电脑上的二维码。 | The records are cleared. Scan the QR code on your computer again. |
| `pair.reset.message` | 会清掉这台手机上的配对记录，之后要重新扫一次码。聊天记录与设置不受影响。 | This clears the pairing records on this phone, so you'll need to scan the code again. Chats and settings are not affected. |
| — | **设备页内的添加流程** | — |
| `devices.add.title` | 添加新设备 | Add a device |
| `devices.pair.dialog.title` | 正在添加设备 | Adding device |
| `devices.pair.dialog.hint` | 正在跟电脑换取凭据，稍等一下就好 | Exchanging credentials with your computer — just a moment |
| `devices.scan.title` | 扫描二维码 | Scan QR code |
| `devices.scan.modalHint` | 将桌面端二维码放入取景框内 | Put the desktop QR code inside the frame |

### 2.5 设备管理与连接状态

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **设备页** | — |
| `devices.title` | 设备管理 | Devices |
| `devices.paired.title` | 已配对设备 | Paired devices |
| `devices.paired.emptyTitle` | 还没有配对设备 | No paired devices yet |
| `devices.paired.emptyHint` | 扫描电脑上的二维码即可添加设备。 | Scan the QR code on your computer to add a device. |
| `devices.load.hint` | 请重试读取，本机保存的配对记录不会被清除。 | Retry loading. Pairing records saved on this phone will be kept. |
| — | **在线状态** | — |
| `devices.state.disabled` | 已停用 | Disabled |
| `devices.state.offline` | 离线 | Offline |
| `devices.state.online` | 在线 | Online |
| — | **网络线路** | — |
| `devices.network.chooseTitle` | 选择线路 | Choose a route |
| `devices.network.autoTitle` | 自动 | Automatic |
| `devices.network.autoSummary` | 优先用可达的线路 | Use any reachable route |
| `devices.network.directTitle` | 只走直连 | Direct only |
| `devices.network.directSummary` | 一直用这个直连地址 | Always use this direct address |
| `devices.network.lanTitleLan` | 只走局域网 | LAN only |
| `devices.network.lanSummaryLan` | 离开局域网后可能连不上 | May not connect once you leave the LAN |
| — | **地址输入占位符** | — |
| `devices.network.lanPlaceholder` | 192.168.1.5:49906 | 192.168.1.5:49906 |
| `devices.network.directPlaceholder` | https://你的内网穿透域名 | https://tunnel.example.com |
| `devices.network.relayPlaceholder` | https://中转服务器地址 | https://relay.example.com |
| `devices.network.tcpPlaceholder` | 主机:端口，如 1.2.3.4:18787 | host:port, e.g. 1.2.3.4:18787 |
| — | **插件卡与危险操作** | — |
| `devices.plugin.selfTitle` | 移动端插件 | Mobile plugin |
| `devices.plugin.selfEntryHint` | 版本与更新、连接与中转、运行状态、收件文件 | Version & updates, connection & relay, runtime status, inbox files |
| `devices.plugin.reconnect` | 重连中转 | Reconnect relay |
| `devices.plugin.restartTitle` | 重启这台电脑的后台服务？ | Restart the background service on this computer? |
| `devices.plugin.regenerateTitle` | 重新生成配对码？ | Regenerate the pairing code? |
| `devices.plugin.revokeTitle` | 吊销全部设备授权？ | Revoke all device authorisations? |
| — | **换新手机** | — |
| `devices.sync.cardTitle` | 换新手机 | New phone |
| `devices.sync.exportTitle` | 把电脑搬到新手机 | Move your computers to a new phone |
| `devices.sync.exportHint` | 在另一台手机上打开「从另一台手机导入」，对着屏幕扫这个码。 一张码只配一台手机；下一台手机来扫之前，请先点下方按钮换一张新码。 | On the other phone, open “Import from another phone” and scan this code. One code binds one phone; before the next phone scans, tap the button below for a new code. |
| `devices.sync.importHint` | 对着另一台手机的导出码扫描 | Scan the export code on the other phone |
| `devices.sync.reason.offline` | 电脑离线了 | the computer is offline |
| — | **已授权的手机** | — |
| `trust.devices.entryTitle` | 已授权的手机 | Authorized phones |
| `trust.devices.entrySummary` | 这台电脑上还连着哪些手机，可逐台撤销 | Which phones are still connected to this computer, revocable one by one |
| `trust.devices.empty` | 这台电脑上还没有别的已授权设备。 | No other device is authorized on this computer yet. |
| `trust.devices.thisDevice` | 这台手机 | This phone |
| `trust.devices.lastSeen` | 最近活跃 {time} | Last active {time} |
| `trust.devices.revoke` | 撤销 | Revoke |
| `trust.devices.revokeTitle` | 撤销这台设备的授权？ | Revoke this device? |
| `trust.devices.revokeBody` | 撤销后 {name} 的下一次请求会要求重新扫码。 | After revoking, {name} will have to scan the QR code again on its next request. |
| — | **网络诊断** | — |
| `netdiag.retry` | 重新检测 | Run again |
| `netdiag.deviceHint` | 电脑未应答。确认电脑已联网、DSH 正在运行，并检查配对是否仍有效。 | The computer did not respond. Check its network, keep DSH running, and confirm the pairing is valid. |
| `netdiag.offlineHint` | 无法读取电脑详情。请结合设备应答与下方线路结果检查连接。 | Computer details are unavailable. Check the device response and the route results below. |
| `netdiag.portHint` | 确认电脑端已开启局域网访问；仅用远程连接时无需开启。 | Check that LAN access is enabled on the computer. It is optional for remote-only access. |
| `netdiag.verdict.phoneOffline` | 手机这边没有网络，先恢复网络再试。 | This phone has no network. Restore it and try again. |
| `netdiag.verdict.deviceOffline` | 电脑上的插件没连上总控：插件可能没在跑、DSH 没开、电脑没出网，或者关掉了「自动上报网络地址」。 | The plugin on the computer is not connected to the directory service: it may not be running, DSH may be closed, the computer may be offline, or automatic address reporting is turned off. |

### 2.6 抽屉 / 侧栏与会话列表

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **视图与视图选项** | — |
| `drawer.view.sessions` | 会话 | Sessions |
| `drawer.view.workspaces` | 工作区 | Workspaces |
| `drawer.view.archived` | 已归档 | Archived |
| `drawer.viewOptions.title` | 视图选项 | View options |
| `drawer.viewOptions.groupBy` | 分组方式 | Group by |
| `drawer.viewOptions.orderBy` | 排序方式 | Sort by |
| — | **顶部圆形入口** | — |
| `drawer.logo.announcements` | 公告 | Announcements |
| `drawer.logo.bookmarks` | 收藏的消息 | Saved messages |
| `drawer.logo.canvas` | 无限画布 | Infinite Canvas |
| `drawer.logo.stats` | 统计 | Stats |
| `drawer.logo.timers` | 定时任务 | Timers |
| `drawer.logo.settings` | 设置 | Settings |
| `drawer.logo.themeToDark` | 切换到深色模式 | Switch to dark mode |
| — | **搜索** | — |
| `drawer.search.placeholder` | 搜索会话名称 | Search chat names |
| `drawer.search.clear` | 清除搜索 | Clear search |
| `drawer.searchCachedNote` | 标题和项目名可直接搜索；正文仅搜索这台手机打开过并缓存的内容。未加载的正文请打开对话后向上翻加载，或回电脑搜索。 | Titles and project names are searchable. Message text is limited to content opened and cached on this phone. Open the conversation and scroll up to load more, or search on the computer. |
| `drawer.emptySearch` | 无匹配会话 | No matching chats |
| — | **分组与空/加载态** | — |
| `drawer.attention.title` | 关注会话 | Needs you |
| `drawer.empty` | 暂无会话 | No chats yet |
| `drawer.loading` | 正在加载会话 | Loading chats |
| `drawer.archived.empty` | 没有已归档的会话 | No archived chats |
| `drawer.list.hint` | 在列表顶部下拉以刷新工作区和会话 | Pull down at the top of the list to refresh workspaces and chats |
| — | **会话状态与行操作** | — |
| `drawer.status.scheduled` | 已排自动化任务 | Has scheduled tasks |
| `drawer.status.pendingInteraction` | 需要人工介入 | Needs your input |
| `drawer.status.lastTurnError` | 上次运行失败 | Last run failed |
| `drawer.agent.pin` | 置顶 | Pin |
| `drawer.agent.unpin` | 取消置顶 | Unpin |
| `drawer.agent.renameTitle` | 重命名 | Rename |
| `drawer.row.hint.swipeArchive` | 向右滑动可归档此会话 | Swipe right to archive this chat |
| — | **新建会话** | — |
| `drawer.newChat` | 对话 | Chat |
| `sessions.newChat.title` | 新建会话 | New chat |
| `sessions.newChat.offline` | 离线 | Offline |
| — | **归档** | — |
| `sessions.archive.toastText` | 会话已归档，可 | Chat archived. You can |
| `sessions.archive.toastFilter` | 筛选已归档会话 | show archived chats |
| `sessions.archive.toastOr` | 或 | or |
| `sessions.archive.toastUndo` | 撤销 | Undo |
| `sessions.archive.activeTitle` | 该会话仍在运行 | This chat is still running |
| `sessions.archive.activeMessage` | {activity}还没有结束。归档会先停止它们，未完成的内容可能丢失。 | Still active: {activity}. Archiving stops this work first, so unfinished content may be lost. |
| `sessions.archive.stopAndConfirm` | 停止并归档 | Stop & archive |
| — | **工作区与设备不可用** | — |
| `sessions.defaultWorkspace` | 默认工作区 | Default workspace |
| `sessions.defaultDirectory` | 默认目录 | Default directory |
| `sessions.untitled` | 会话 | Chat |
| — | **「关注会话」区** | — |
| `drawer.attention.status.completed` | 已完成等待阅读 | Done, unread |
| `drawer.attention.status.error` | 上次运行失败 | Failed last run |
| `drawer.attention.status.pending` | 需要处理 | Waiting for you |

### 2.7 对话页

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **空对话** | — |
| `chat.hero.headline` | 探索未至之境 | Explore the unknown |
| `chat.hero.chooseWorkspace` | 选择工作区 | Choose workspace |
| `chat.composer.placeholderHero` | 描述你想要构建的内容，/ 调用指令，@ 文件或对话 | Describe what you want to build, / for commands, @ for files or chats |
| — | **输入器** | — |
| `chat.composer.placeholder` | 发消息或创建任务，/ 调用指令，@ 文件或对话 | Send a message or create a task, / for commands, @ for files or chats |
| `chat.composer.send` | 发送 | Send |
| `chat.composer.stop` | 停止 | Stop |
| `chat.composer.stopConfirmTitle` | 停止这一轮？ | Stop this turn? |
| `chat.composer.stopConfirmMessage` | 这一轮会被立即中断。 | This turn will be interrupted immediately. |
| `chat.composer.stopConfirmAction` | 停止 | Stop |
| `chat.composer.modelDefault` | 选择模型 | Choose model |
| `chat.composer.permissionMode` | 权限模式 | Permission mode |
| `chat.composer.permissionSwitching` | 切换中 | Switching… |
| `chat.composer.commands` | 命令 | Commands |
| `chat.composer.mentionFile` | 引用文件 {name} | Mention file {name} |
| `chat.composer.mentionSession` | 引用会话 {name} | Mention session {name} |
| `chat.composer.addFile` | 添加文件 | Add file |
| `chat.composer.viewImage` | 查看图片 {name} | View image {name} |
| `chat.composer.longTextTitle` | 编辑长文本 | Edit long text |
| `chat.composer.longTextOpen` | 编辑长文本，{count} 字 | Edit long text, {count} characters |
| `chat.composer.longTextSave` | 完成 | Done |
| `chat.composer.queued` | 排队消息 | Queued message |
| `chat.composer.steer` | 引导消息 | Steering message |
| — | **消息发送状态** | — |
| `chat.bubble.sending` | 发送中… | Sending… |
| `chat.bubble.sent` | 已发送 | Sent |
| `chat.bubble.taken` | 已交给 AI | Handed to AI |
| `chat.bubble.sendFailed` | 发送失败 | Not sent |
| `chat.bubble.retryNow` | 立即重试 | Retry now |
| `chat.bubble.confirming` | 待确认… | Confirming… |
| — | **消息菜单与长文** | — |
| `chat.bubble.copyMessage` | 复制消息 | Copy message |
| `chat.bubble.copyAnswer` | 复制回答 | Copy answer |
| `chat.bubble.quote` | 引用 | Quote |
| `chat.bubble.bookmark` | 收藏 | Bookmark |
| `chat.bubble.createBranch` | 创建分支 | Create branch |
| `chat.bubble.resend` | 重新发送 | Resend |
| `chat.bubble.expandLong` | 展开全文 | Show full text |
| `chat.bubble.image` | 图片 | Image |
| — | **页面菜单与状态** | — |
| `chat.header.backHome` | 返回首页 | Back to home |
| `chat.header.menu` | 这一页的操作 | Page actions |
| `chat.header.narration` | 过程播报 | Progress updates |
| `chat.header.narrationFailed` | 过程播报没开成 | Could not change progress updates |
| `chat.header.search` | 搜索 | Search |
| — | **搜索 / 目录 / 上下文** | — |
| `chat.search.placeholder` | 在本文里查找 | Find in chat |
| `chat.search.counter` | {current}/{total} | {current}/{total} |
| `chat.search.none` | 无命中 | No matches |
| `chat.outline.title` | 会话目录 | Outline |
| `chat.outline.empty` | 还没有可以跳转的内容 | Nothing to jump to yet |
| `chat.outline.subtitle` | 这条对话里你问过的每一句 | Every message you sent in this chat |
| `chat.context.used` | 上下文已用 | Context used |
| `chat.context.tools` | 工具 | Tools |
| `chat.context.empty` | 暂无上下文统计 | No context data yet |
| `chat.screen.backToBottom` | 回到底部 | Back to bottom |
| — | **流式与思考** | — |
| `chat.deepDiving.announce.resumed` | 恢复生成 | Generating again |
| `chat.deepDiving.announce.stalled` | 这一轮卡住了 | This turn appears stuck |
| `chat.deepDiving.announce.started` | 开始生成 | Started generating |
| `chat.deepDiving.elapsed` | {label}，用时 {duration} ··· | {label} · {duration} ··· |
| — | **完成摘要与阶段** | — |
| `chat.phase.a11y` | 阶段：共 {total} 项，当前第 {index} 项，{label} | Stage {index} of {total}, {label} |
| `chat.phase.row` | 第 {index}/{total} 项 · {label} | {index}/{total} · {label} |
| `chat.phase.summary` | 阶段 | Stages |
| — | **工具调用标题** | — |
| `chat.tool.title.ask` | 提问 | Ask user |
| `chat.tool.title.cordisEnv` | 查询 Cordis 环境 | Inspect Cordis environment |
| `chat.tool.title.cordisPlugins` | 检查动态插件 | Check dynamic plugins |
| `chat.tool.title.cordisProviders` | 检查提供方 | Check providers |
| `chat.tool.title.cordisRun` | 运行 Cordis 插件 | Run Cordis plugin |
| `chat.tool.title.cordisRuntime` | 查询运行时 | Inspect runtime |
| `chat.tool.title.cordisStop` | 停止 Cordis 插件 | Stop Cordis plugin |
| `chat.tool.title.cordisUndefine` | 移除 Cordis 插件 | Remove Cordis plugin |
| `chat.tool.title.createGoal` | 创建目标 | Create goal |
| `chat.tool.title.getGoal` | 查看目标 | View goal |
| `chat.tool.title.interruptAgent` | 中断智能体 | Interrupt agent |
| `chat.tool.title.jobKill` | 取消后台任务 | Kill background job |
| — | **步骤内标签** | — |
| `chat.step.args` | 参数 | Arguments |
| `chat.step.output` | 输出 | Output |
| `chat.step.loading` | 正在读取… | Loading… |
| `chat.step.error` | 这一步的内容取不到 | Couldn’t load this step |
| `chat.step.truncated` | 内容过长，已截断 | Truncated because it’s long |
| — | **来源** | — |
| `chat.sources.collapse` | 收起 | Collapse |
| `chat.sources.copied` | 来源清单已复制 | Source list copied |
| `chat.sources.copy` | 复制来源清单 | Copy source list |
| `chat.sources.count` | 共 {count} 条 | {count} in all |
| — | **审批卡** | — |
| `chat.approval.allowOnce` | 允许一次 | Allow once |
| `chat.approval.answered` | 已提交，等待继续 | Submitted, waiting to continue |
| `chat.approval.deny` | 拒绝 | Deny |
| — | **提问卡** | — |
| `chat.question.collapse` | 收起 | Collapse |
| `chat.question.expand` | 展开 | Expand |
| `chat.question.incomplete` | 请先完成这道问题。 | Answer this question first. |
| `chat.question.placeholder` | 输入你的答案 | Type your answer |
| — | **计划审阅 / 计划模式** | — |
| `chat.planMode.label` | 计划 | Plan |
| `chat.planMode.onTitle` | 计划模式已开启 — 点击关闭（/plan off） | Plan mode on — tap to turn off (/plan off) |
| `chat.permission.readOnly` | 仅可查看 | Read only |
| `chat.permission.workspaceWrite` | 工作区内修改 | Workspace write |
| `chat.permission.fullAccess` | 完全权限 | Full access |
| `chat.effort.title` | 推理等级 | Reasoning effort |
| — | **目标卡** | — |
| `chat.goal.active` | 进行中的目标 | Active goal |
| `chat.goal.age.idle.days` | 停了 {count} 天 | Stopped {count} d |
| `chat.goal.age.idle.hours` | 停了 {count} 小时 | Stopped {count} h |
| — | **任务清单** | — |
| `chat.todo.completed` | 已完成 | Done |
| `chat.todo.inProgress` | 进行中 | In progress |
| `chat.todo.pending` | 待处理 | Pending |
| `chat.todo.title` | 任务 | Tasks |
| — | **停止收尾** | — |
| `chat.stopSummary.collapseSection` | 收起 | Collapse |
| `chat.stopSummary.didTitle` | 做了什么 | What got done |
| `chat.stopSummary.expandSection` | 展开其余 {count} 条 | Show {count} more |
| `chat.stopSummary.outbound` | 对外发出 {count} 次 | Sent out {count} times |
| `chat.stopSummary.resume` | 继续 | Continue |
| `chat.stopSummary.resumeA11y` | 继续这一轮没做完的部分 | Continue the unfinished part of this turn |
| — | **流式加载与停止** | — |
| `chat.stream.loadingOlder` | 正在加载更早… | Loading earlier messages… |
| `chat.stream.olderFailed` | 更早的历史没加载出来 · 点此重试 | Couldn’t load earlier messages · Tap to retry |
| `chat.stream.stopRequested` | 已请求停止，等待确认 | Stop requested, waiting for confirmation |
| `chat.stream.stopped` | 已停止 | Stopped |
| — | **离线 / 异常通知条** | — |
| `chat.notice.closeA11y` | 关闭：{title} | Dismiss: {title} |
| `chat.notice.collapse` | 点击收起 | tap to collapse |
| `chat.notice.copied` | 已复制 ✓ | Copied ✓ |
| `chat.notice.copyError` | 复制错误内容 | Copy error details |
| — | **Markdown / 代码块 / 表格** | — |
| `chat.markdown.codeBlock` | 代码块 | Code block |
| `chat.markdown.wrap` | 自动折行 | Toggle line wrap |
| `chat.table.title` | 表格 | Table |
| `chat.table.export` | 导出 CSV | Export CSV |
| — | **分享 / 收藏** | — |
| `chat.share.title` | 分享 | Share |
| `chat.share.copy` | 复制文字 | Copy text |
| `chat.share.contents` | 图里是这一问一答的原文，可能含密钥、路径和内部代码 | The Q&A as written — may include keys, paths and internal code |
| `chat.bubble.bookmark` | 收藏 | Bookmark |
| `chat.selection.ask` | 问这句 | Ask about this |

### 2.8 设置

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **分组与主要行** | — |
| `settings.title` | 设置 | Settings |
| `settings.devices.title` | 设备管理 | Devices |
| `settings.devices.summary` | {count} 台已配对设备 · 添加、管理与配置宿主 | {count} paired · add, manage and configure hosts |
| `settings.models.title` | 模型管理 | Models |
| `settings.channels.title` | 渠道管理 | Channels |
| `settings.extensions.title` | 扩展 | Extensions |
| `settings.update.title` | 应用更新 | App update |
| — | **语言** | — |
| `settings.language.pageTitle` | 界面语言 | Interface language |
| `settings.language.system` | 跟随系统 | Follow system |
| `settings.language.systemSummary` | 跟随系统 · {language} | Follow system · {language} |
| `settings.language.title` | 语言 | Language |
| — | **个性化：主题 / 字号 / 背景 / Logo** | — |
| `settings.brand.title` | 个性化 | Personalization |
| `settings.brand.summary` | 界面按你的喜好来 | Make the app look how you like |
| `settings.brand.theme.group` | 界面主题 | Theme |
| `settings.brand.theme.auto` | 自动 | Auto |
| `settings.brand.theme.dark` | 深色 | Dark |
| `settings.brand.theme.light` | 浅色 | Light |
| `settings.brand.font.group` | 界面字号 | Text size |
| `settings.brand.font.small` | 小 | Small |
| — | **字号四档** | — |
| `settings.brand.font.small` | 小 | Small |
| `settings.brand.font.standard` | 标准 | Standard |
| `settings.brand.font.large` | 大 | Large |
| `settings.brand.font.xlarge` | 超大 | XL |
| — | **输入与提醒** | — |
| `settings.followReplies.title` | 跟随 AI 回复 | Follow AI replies |
| `settings.followReplies.summary` | 回复时自动跟随 | Follow replies automatically |
| `settings.enterToSend.title` | 回车发送 | Send on Enter |
| `settings.haptic.title` | 触觉反馈 | Haptic feedback |
| `settings.restoreLastChat.title` | 恢复上次的对话 | Resume last chat |
| `settings.closeDrawerOnSession.title` | 点会话直接进对话 | Open chat on tap |
| `settings.lockPortrait.title` | 锁定竖屏 | Lock portrait |
| `settings.forceLandscape.title` | 强制横屏 | Force landscape |
| — | **隐私与存储** | — |
| `settings.privacy.title` | 数据与隐私 | Data & privacy |
| `settings.privacy.summary` | 对话存在哪、中转看不看得见 | Where chats live, and what the relay can see |
| `settings.privacy.link.title` | 连接加密 | Encrypted connection |
| `settings.privacy.local.title` | 对话存储 | Chat storage |
| `settings.privacy.legacy.title` | 有连接未加密 | Unencrypted links |
| `settings.privacy.secure.title` | 所有连接已加密 | All links encrypted |
| — | **清理缓存** | — |
| `settings.cleanup.title` | 清理 | Cleanup |
| `settings.cleanup.summary` | 本机缓存副本 · 电脑上的文件在设备里清 | This phone only · files sent to your computer live under Devices |
| `settings.cleanup.clearAll` | 清理全部缓存 | Clear all cache |
| `settings.cleanup.confirmTitle` | 清理缓存 | Clear cache |
| `settings.cleanup.doneTitle` | 清理完成 | Cleared |
| `settings.cleanup.cat.models` | 模型目录 | Models |
| `settings.cleanup.cat.images` | 对话图片 | Chat images |
| `settings.cleanup.webviewTitle` | 网页缓存 | Web cache |
| — | **语音输入** | — |
| `settings.voiceInput.title` | 语音输入 | Voice input |
| `settings.voiceInput.mode.title` | 识别方式 | Recognition mode |
| `settings.voiceInput.mode.auto` | 自动 | Auto |
| `settings.voiceInput.mode.online` | 在线 | Online |
| `settings.voiceInput.mode.offline` | 离线 | Offline |
| `settings.voiceInput.status.online` | 当前走：在线识别 | Now using: online recognition |
| `settings.voiceInput.status.offline` | 当前走：手机离线识别 | Now using: on-phone offline recognition |
| `settings.voiceInput.status.unavailable` | 这条路现在走不通，检查一下电脑或离线模型 | This route is unavailable right now. Check the computer or the offline model. |
| — | **本机 Agent** | — |
| `settings.localAgent.title` | 本机 Agent | Local agent |
| `settings.localAgent.summary` | {channels} 个渠道 · {models} 个模型 | {channels} channels · {models} models |
| `settings.localAgent.modelsEmptyHint` | 点模型这栏的「获取模型」从端点拉一份，或在下面填一个 id | Tap “Fetch models” in the Models row to pull the list, or type an id below |
| `settings.localAgent.deleteChannelTitle` | 删除渠道？ | Delete this channel? |
| — | **调试面板** | — |
| `settings.debug.title` | 调试面板 | Debug panel |
| `settings.debug.summary` | 手动记录与复制问题现场，仅保留本次运行 | Record and copy diagnostics for this run |
| `settings.debug.start` | 开始记录 | Start recording |
| `settings.debug.stop` | 停止记录 | Stop recording |
| `settings.debug.copy` | 复制记录 | Copy recording |

### 2.9 模型、渠道与推理等级

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **模型选择** | — |
| `models.picker.title` | 选择模型 | Select models |
| `models.picker.search` | 搜索模型 | Search models |
| `models.picker.refresh` | 重新获取 | Refresh |
| `models.picker.clear` | 清除 | Clear |
| `models.picker.selectAll` | 全选结果（{count}） | Select {count} results |
| `models.picker.onlySelected` | 只看已选 | Only selected |
| `models.picker.count` | 已选 {selected} / 共 {total} | Selected {selected} of {total} |
| `models.picker.effort` | 推理等级 | Reasoning |
| — | **渠道管理** | — |
| `models.channel.add` | 添加 | Add |
| `models.channel.addTitle` | 添加渠道 | Add channel |
| `models.channel.apiKeyKeep` | 留空 = 继续用原来的 Key | Leave empty to keep the current key |
| `models.channel.apiKeyLabel` | API Key | API key |
| `models.channel.apiKeyNew` | 只存在电脑的凭据库里 | Stored only in the credential vault on your computer |
| `models.channel.baseUrlLabel` | 地址 | Address |
| `models.channel.baseUrlPlaceholder` | https://api.example.com | https://api.example.com |
| `models.channel.cancel` | 取消 | Cancel |
| — | **推理等级档位** | — |
| `models.effort.extraHigh` | 很高 | Very high |
| `models.effort.high` | 高 | High |
| `models.effort.light` | 轻量 | Light |
| `models.effort.low` | 低 | Low |
| `models.effort.max` | 最高 | Max |
| `models.effort.medium` | 中 | Medium |
| `models.effort.minimal` | 极低 | Minimal |
| `models.effort.none` | 无 | None |
| — | **模型管理** | — |
| `models.manage.allEnabled` | 全部启用 | All enabled |
| `models.manage.deviceA11y` | {name}，{summary} | {name}, {summary} |
| `models.manage.disabledCount` | 已禁用 {count} 个模型 | {count} models disabled |
| `models.manage.hint` | 开关只影响本机显示；新增或删除渠道会改电脑上的模型配置。 | These switches only affect this phone. Adding or deleting channels changes the model configuration on your computer. |
| `models.manage.loadFailed` | 这台设备的模型目录暂时读不到 | The model catalog on this device is not readable right now |
| `models.manage.noDevice` | 还没有已配对的设备。先在「设备管理」里添加一台，才能管理它的模型。 | No paired devices yet. Add one under Devices before managing its models. |
| `models.manage.noHandle` | 这台设备现在没连上，连上之后才能读到它的模型 | This device is not connected; connect it to read its models |
| `models.manage.noHandleSwitch` | 这台设备当前没有可用的连接句柄，切换开关需要先连上它。 | This device has no usable connection right now; connect it before toggling switches. |

### 2.10 其它页面与卡片

| key | 中文（zh-Hans） | English |
| --- | --- | --- |
| — | **定时任务** | — |
| `timers.deviceA11y` | {device}，{note} | {device}, {note} |
| `timers.deviceCount` | {count} 条任务 | {count} timers |
| `timers.deviceEmpty` | 还没有任务 | No timers yet |
| `timers.deviceFailed` | 没读出来 | Could not load |
| `timers.deviceOffline` | 这台设备还没有连上 | This device is not connected yet |
| — | **统计** | — |
| `stats.title` | 统计 | Usage |
| `stats.composition.title` | 上下文构成 | Context composition |
| `stats.models.title` | 模型用量 | Model usage |
| `stats.heat.title` | 最近 {count} 周 | Last {count} weeks |
| `stats.sessions.title` | 会话 | Chats |
| — | **收藏夹** | — |
| `bookmarks.title` | 收藏夹 | Bookmarks |
| `bookmarks.empty` | 还没有收藏 | No bookmarks yet |
| `bookmarks.emptyHint` | 在消息或内容菜单中点收藏，就能在这里查看。 | Tap the bookmark action in a message or content menu to keep it here. |
| `bookmarks.search` | 搜索标题、备注、标签或内容 | Search titles, notes, tags or content |
| `bookmarks.notePlaceholder` | 添加备注 | Add a note |
| — | **技能** | — |
| `skills.empty` | 这里还没有技能，点「新建」写一个。 | No skills here yet. Tap “New” to write one. |
| `skills.searchPlaceholder` | 搜索技能 | Search skills |
| `skills.deleted` | 已移入回收站 | Moved to trash |
| — | **Agent 预设** | — |
| `presets.count` | {count} 个预设 | {count} presets |
| `presets.hint` | 点开可以看正文；设为默认之后，新开的对话就用那一档。 | Tap one to read its body; set it as default and new chats will use it. |
| `presets.defaultSet` | 新开的对话将使用「{name}」 | New chats will use "{name}" |
| — | **反馈** | — |
| `feedback.addFile` | 文件 | File |
| `feedback.addMedia` | 图片 | Photos |
| `feedback.attachmentLimit` | 一条反馈最多 {count} 个附件 | At most {count} attachments per message |
| `feedback.attachmentTooLarge` | 单个附件不能超过 {size} MB | Each attachment must not exceed {size} MB |
| `feedback.closed` | 已关闭 | Closed |
| — | **更新** | — |
| `update.title` | 发现新版本 | New version available |
| `update.titleWithVersion` | 发现新版本 v{version} | Version v{version} is available |
| `update.beta.title` | 检测测试版 | Check beta updates |
| `update.busyHint` | 下载中，请勿关闭 | Downloading, keep the app open |
| `update.downloadHint` | 下载中，可以切到后台，回来还能接着看进度 | Downloading. You can switch away and come back to watch the progress. |
| `update.staged.hint` | 新版本已经下载好了，重启应用即可生效。 | The new version is already downloaded. Restart the app to apply it. |
| — | **产出 / 运行时间线 / 内置浏览器** | — |
| `artifacts.title` | 这次的产出 | What this run produced |
| `artifacts.empty` | 这次还没有产出 | Nothing produced yet |
| `runTimeline.title` | 运行时间线 | Run timeline |
| `runTimeline.empty.title` | 还没有可回看的运行记录 | No runs to look back on yet |
| `previewBrowser.title` | 内置浏览器 | Built-in browser |
| `previewBrowser.addressPlaceholder` | 输入网址或端口 | Enter URL or port |
| — | **侧轨** | — |
| `edgeRail.action.run` | 点按执行 | Tap to run |
| `edgeRail.action.theme` | 日夜间切换 | Day / night |
| `edgeRail.collapse` | 收起侧轨 | Collapse rail |
| — | **收件箱与目录浏览** | — |
| `misc.share.title` | 文件转发 | Forward files |
| `misc.share.inbox.title` | 收件箱 | Inbox |
| `misc.share.inbox.empty` | 还没有分享进来的内容 | Nothing shared in yet |
| `misc.share.inbox.emptyHint` | 从其他应用分享内容进来，会先落在这里 | Share something from another app and it lands here first |
| `misc.files.title` | 目录 | Directory |
| `misc.files.empty` | 这个文件夹是空的 | This folder is empty |
| — | **兜底与错误占位** | — |
| `misc.crash.title` | 界面渲染出错 | Something broke while drawing this screen |
| `misc.crash.hint` | 错误已被捕获，App 未崩溃。请把上面文字发给开发者定位。 | The error was caught, so the app did not crash. Send the text above to the developer. |
| `misc.region.title` | 这一块没画出来 | This part of the screen did not render |
| — | **关于** | — |
| `about.title` | 关于 | About |
| `about.entry.summary` | 我为什么做这个 APP | Why I built this app |

## 3. 视觉设计令牌

### 3.1 色彩

bundle 里取到的颜色字面量（去重归类）。App **深/浅双主题，默认跟随系统**（`settings.brand.theme.auto`）。

**深色（主用）**

| 角色 | 观测值 |
| --- | --- |
| 页面底色 | `#090a0d` `#111111` `#151517` |
| 卡片 / 输入框底 | `#222326` `#232324` `#242526` `#252528` `#2b2d31` `#2c2c2e` `#2d2d31` |
| 抬升面 / 悬浮 | `#33353d` `#353638` `#404040` `#555555` |
| 主文字 | `#e2e2e6` `#e8eaed` `#cfd3d6` |
| 次文字 | `#8b8f96` `#8b9098` `#8b93a1` `#858b94` `#9a9aa2` `#a1a1a1` `#adb2b8` |
| 分隔线 | `#2b2d31` `#33353d`；更常见是半透明白 `rgba(255,255,255,0.06/0.08/0.12/0.16)` |
| 遮罩 | `rgba(0,0,0,0.3/0.45/0.5/0.55/0.7/0.92)`、`rgba(10,10,12,0.92)`、`rgba(22,23,27,0.7)` |

**浅色**：页面底 `#F7F8FA`/`#f7f7f8`/`#F3F4F6`、白 `#FFFFFF`；分隔线 `#E8E8E8` `#EEEEEE` `#F0F0F0` `#DDDDDD`；
深字 `#111827` `#1F2937` `#374151` `#4B5563` `#6B7280`；卡片用白底 + `rgba(17,17,17,0.10/0.12/0.14)` 描边。

**品牌与语义色**

| 角色 | 观测值 |
| --- | --- |
| 主强调（蓝） | `#1868DB` `#2584e8` `#4d93f8` `#2196F3` `#0285FF` `#0b5fb8`；填充 `rgba(103,158,254,0.12/0.24/0.32)` `rgba(77,107,254,0.10/0.22/0.26)` `#e4edfd` |
| 成功 / 在线（绿） | `#34C759` `#22c55e` `#2fbf71` `#7EE787` `#1A7F37` `#2b7530` `#c5e5cc` |
| 警告（橙黄） | `#FFA657` `#ffa94d` `#ffb400` `#e3b341` `#f97316` `#FEF08A` `#8a5300` `#b45309`；填充 `rgba(245,158,11,0.16)` |
| 错误 / 危险（红） | `#FF453A` `#ff8f88` `#e5533d` `#c62828` `#E01E5A` `#FF7B72`；填充 `rgba(242,90,90,0.12)` `rgba(255,60,55,0.12)` `#FDF2F4` |
| 紫（技能/特殊） | `#6d28d9` `#7c3aed` `#8b5cf6` `#a855f7` `#4c1d95` |
| 青（次强调） | `#32D1C6` |

### 3.2 圆角、字号、字重、间距

以下为全部样式对象里各键的取值频次（括号内次数），可直接作为鸿蒙版取值参考：

| 令牌 | 常用值（次数） |
| --- | --- |
| `borderRadius` | 12(135) · 10(102) · 8(80) · 16(54) · 6(42) · 4(38) · 14(27) · 999(25) · 2/3/9(17) |
| `fontSize` | 12(313) · 13(280) · 11(170) · 14(152) · 15(99) · 16(46) · 10(42) · 10.5(18) · 12.5(12) · 18(9) · 20(8) |
| `lineHeight` | 18(188) · 20(136) · 16(73) · 15(52) · 19(48) · 17(35) · 24(33) · 22(27) → 约字号 1.4–1.5 倍 |
| `fontWeight` | `'600'`(254) · `'700'`(77) · `'500'`(73) · `'400'`(2) |
| `gap`/`rowGap`/`columnGap` | 8(162) · 6(100) · 10(100) · 12(58) · 4(52) · 2(42) · 3(15) · 16(8) |
| `paddingHorizontal` | 12(140) · 10(85) · 16(75) · 8(60) · 14(51) · 4(40) · 2(34) |
| `paddingVertical` | 8(71) · 10(65) · 4(59) · 6(41) · 12(35) · 2(25) |
| `borderWidth` | 1(58) · 2(4) · 1.5(3) |
| `minHeight`（可点区） | 44(27) · 32(12) · 36(12) · 34(11) · 28(8) · 40(8) |
| 阴影 | `shadowOpacity` 0.18–0.34、`shadowRadius` 10/12/14/16、`elevation` 2/6/11/12/20 |
| 弹层宽度 | `maxWidth` 360/420/520；`'100%'` 出现 24 次 |
| 次要态透明度 | 0.6(21) · 0.7(18) · 0.5(12) · 0.45(10) · 0.4(10) |

**字体**：正文用系统字体（鸿蒙侧对应 HarmonyOS Sans）；等宽只有 `monospace`(22 次)、`Courier`、`sans-serif`(5 次)。
数学公式自带 21 个 KaTeX 字体（`assets/fonts/KaTeX_*.ttf`：AMS / Caligraphic / Fraktur / Main / Math / SansSerif / Script / Size1-4 / Typewriter），要支持公式就得一起打包。

**图标：拿不到名字。**bundle 内没有 Ionicons/MaterialIcons 字形映射（只有 2 个疑似名字的字符串），
能确认的只有形态语言：入口是圆形按钮、状态用小圆点、导航行右侧 chevron、开关用系统 Switch。鸿蒙版用 Symbol/SVG 自绘即可。
**动画**：能确认存在的是配对/线路检测动效、流式追加、更新气泡上滑/右滑收起、侧轨拖动排序、背景图长按预览；时长与曲线不可得。

## 4. 对话页细节

### 4.1 消息气泡

- **用户消息**右对齐圆角气泡（不铺满），气泡下方 11px 次要色状态行，四态：
  `chat.bubble.sending` 发送中… → `chat.bubble.sent` 已发送 → `chat.bubble.taken` 已交给 AI；
  异常：`chat.bubble.sendFailed` 发送失败（`chat.bubble.retryNow` 立即重试）、`chat.bubble.waiting` 等待网络自动发送。
- **AI 消息**左对齐、整宽分组容器，单个 assistant turn 一个块，内部顺序：思考 → 工具调用行 → Markdown 正文 → 附加卡片。
- **长文本折叠**：尾部 `chat.bubble.expandLong` 展开全文 / `collapseLong` 收起全文，a11y 带字数（`{count}` 字）。
- **消息菜单**：复制消息 / 复制回答 / 引用 / 收藏 / 创建分支 / 重新发送。
- **已读标记** `chat.readMarker.*`（上次看到这儿）。

### 4.2 Markdown 与代码块

- 支持标题、列表、任务列表、表格、引用、链接、行内代码、代码块、图片、KaTeX 公式。
- 代码块：等宽字体、横向滚动、可切「自动折行」（`chat.markdown.wrap`）；超长代码只渲染前若干行并提示 `chat.markdown.codeTooLong`。
- 表格可导出（`chat.table.export` / `exported`）；选中文字可「问这句」「改这段」（`chat.selection.*`）。

### 4.3 流式与工具调用

- 流式中显示进度与阶段文案（`chat.deepDiving.*`：正在处理 / 已执行 {n} 秒 / 没有新进展 / 正在换线路 / 点此重连）。
- 结束后折叠成**一行过去式摘要**（`chat.process.*`：运行了代码、执行了命令、修改了文件、已搜索代码、已读取文件、
  已搜索网页、已访问网页、已协调子智能体…），带 `{count} 步` 与用时。
- 工具调用行可折叠，标题来自 `chat.tool.title.*`（40+ 条），展开是参数/输出两段（`chat.step.*`）。
- 回答底部列来源（`chat.sources.*`：网页/文件/搜索/截图/App，`共 {n} 条`）。

### 4.4 消息流内联卡片

| 卡片 | 关键文案 |
| --- | --- |
| 审批卡 | `允许一次` / `拒绝` / `等待审批` / 拒绝理由输入框 |
| 提问卡 | `下一题` / `上一题` / `跳过` / `提交` / `推荐` / `请先完成这道问题。` |
| 计划审阅 | `计划待审` / `同意执行` / `要求修改` / 改动前 / 改动后 |
| 目标卡 | `进行中的目标` / `已暂停的目标` / `受阻的目标` + `立了/停了 {time}` + 暂停/恢复/取消/编辑 |
| 任务清单 | `任务` / `待处理` / `进行中` / `已完成` |
| 智能体团队 | `智能体团队` / `{n} 位成员` / `共享任务` / `有下级` / `打开子代理` |
| 后台任务 | `运行中` / `已完成` / `已失败` / `已取消` + `已运行 {time}` / `耗时 {time}` |
| 停止收尾 | `已停止 · 本轮交代` + 做了什么 / 看到了什么 / 没做完的部分 + `继续` |
| 交付产物 | `交付文件 {n} 个` / 计划 · Markdown / 表格 + 导出 CSV |
| 图片 | 图片预览 / 保存到相册 / 分享这张图片 / 工具输出图片 |

### 4.5 输入器

- 结构：上方引用条与待发队列 → 多行输入（自动增高）→ 工具条。
- 占位符：普通 `chat.composer.placeholder`（发消息或创建任务，/ 调用指令，@ 文件或对话）；
  空对话 `chat.composer.placeholderHero`（描述你想要构建的内容，/ 调用指令，@ 文件或对话）。
- 工具条：附件（文件/媒体/拍照/原图）、`@` 提及、`/` 指令、模型选择、权限模式 chip（仅可查看/工作区内修改/完全权限）、
  推理等级、计划模式 chip、麦克风、发送/停止（停止需二次确认「停止这一轮？」）。
- 断网时消息进待发队列（`chat.outbox.*` / `chat.queue.*` 排队消息），可编辑或丢弃；长文本进全屏编辑。

### 4.6 滚动与提示

- 默认跟随 AI 回复自动滚到底（可在设置关：`settings.followReplies.title`）；离开底部后出现 `chat.screen.backToBottom` 回到底部。
- 向上翻历史：`chat.stream.loadingOlder` 正在加载更早…；失败 `chat.stream.olderFailed`（点此重试）。
- 断线横幅（`chat.notice.*`）：网络已断开，正在等待网络 / 这台电脑现在没连上，正在等它回来 /
  实时连接中断，正在重连… / 内容可能不是最新的，点此重试 / 局域网直连被系统挡住了 + 打开设置。
- 目录（outline）与上下文统计：缓存命中率、输入/输出 token、首 token 平均耗时。

## 5. 会话列表细节

```text
┌────────────────────────────────────────────┐
│ 标题（未命名→“会话”）      ●   12分钟      │  ← 15–16px/600；右侧相对时间 11px
│ 工作区名 · 最后一条预览 …                  │  ← 11–12px 次要色，单行省略
└────────────────────────────────────────────┘
```

- 状态点三态：`drawer.status.scheduled`（已排自动化任务）/ `drawer.status.pendingInteraction`（需要处理）/
  `drawer.status.lastTurnError`（上次运行失败）；置顶单独分组（`drawer.agent.pin/unpin`）。
- 相对时间 `sessions.time.*`：刚刚 / N分钟 / N小时 / N天 / N个月 / N年。
- 「关注会话」区会写等待时长和原因，可再展开一档（`drawer.attention.*`）。
- 三视图：会话 / 工作区 / 已归档；分组按工作区或按时间（过去 7 天 / 更早）；排序可切最近更新或手动。
- 搜索 `drawer.search.placeholder` 只搜标题与项目名，正文只搜已缓存会话（`drawer.searchCachedNote` 说明）。
- 手势：右滑归档、三点菜单、长按多选批量（已读/标签/归档/移除）；工作区行可重命名、删除、拖动排序。
- 归档运行中的会话要二次确认（`sessions.archive.activeTitle` + `stopAndConfirm`）。

## 6. 设置与配对

### 6.1 设置页结构

| 分组 | 行 |
| --- | --- |
| 外观 `settings.group.appearance` | 个性化（主题/字号/背景/Logo）· 语言 |
| 设备 `settings.group.devices` | 设备管理（`{n} 台已配对设备 · 添加、管理与配置宿主`）|
| 提醒与输入 `settings.group.preferences` | 跟随 AI 回复 · 回车发送 · 触觉反馈 · 恢复上次的对话 · 点会话直接进对话 · 锁屏实时活动 · 语音输入 |
| 更新与维护 `settings.group.maintenance` | 模型管理 · 渠道管理 · 扩展 · 清理 · 调试面板 · 应用更新 |
| 订阅 `settings.group.subscription` | 试用/订阅/买断状态 |

### 6.2 主题、字号、语言

- 主题三态：自动 / 深色 / 浅色；抽屉顶部也有一键切换（`drawer.logo.themeToDark/themeToLight`）。
- 字号四档：小 / 标准 / 大 / 超大（`settings.brand.font.*`），全局影响正文与列表。
- 语言：跟随系统 + 11 种语言，当前项显示 `跟随系统 · {language}`。
- 个性化还含：对话背景图（铺图方式=完整显示/铺满裁切、背景浓度、铺满范围=整页/只铺消息区、长按预览）、
  Sidebar Logo 与名称（原话：`只改侧栏顶上这一处；桌面图标和 App 名称不受影响。`）。

### 6.3 配对流程

1. 引导页给出四步：装移动端插件 → 打开配置页面并开远程控制 → 配好网络（国内选服务商、国际用 Cloudflare）→ 回手机扫码。
2. 扫码：`pair.scanStart` 扫码配对 / `pair.scanFromAlbum` 从相册中选 / `pair.scanFull` 全屏扫码；
   取景提示 `pair.scanHint`（把电脑面板上的二维码放进框里，扫到就自动配对）。
3. 进度：`pair.pairing` 正在配对…；9 条线路并行探测，先通的先用（`onboarding.progress.*`）。
4. 失败：`pair.fail.title` 配对没成功 + 按线路归因（`pair.fail.lan` / `pair.fail.relay` / `pair.fail.provider`）
   + `pair.fail.restartHint`（插件刚装/刚更新就先重启 DSH）。
5. 兜底：`pair.retry` 重新扫 / `pair.retrySame` 再试一次 / `pair.help.title` 遇到问题？（微信群）/
   `pair.reset.title` 重置本机凭据？。

### 6.4 连接状态显示

- 设备卡：在线/离线、通道标签（直连/局域网/中转/P2P/公网直连/Cloudflare 兜底/Tailcat 隧道/TCP）、网络体检徽标。
- 对话页顶栏断线横幅 + 输入器禁用；重连中 `common.resume.recovering`，失败 `common.resume.stalled` + `common.resume.action`。
- 设备离线时各页面有专用文案（`sessions.deviceUnavailable.new`、`skills.offline`、`timers.deviceOffline`）。

## 7. 给鸿蒙版的落地建议

1. **导航**：`SideBarContainer` + `Navigation` 栈；抽屉顶部圆形入口 + 三视图分段控件；宽屏常驻抽屉。不要加底部 Tab。
2. **主题**：先把 3.1 两套色做成 `color.json`（含深色档），默认跟随系统、三态切换；字号四档用全局字体缩放。
3. **文案**：直接把 key 当资源名（如 `chat_bubble_sending` 或保留点号），第 2 章中文/英文照抄，其它语言按需补。
4. **对话页**是最大工作量：先做「消息流 + 输入器 + 流式」，再按 4.4 逐张卡片加；卡片一律内联在消息流，不是弹窗。
5. **数值**沿用 12/10/8 圆角与 4/6/8/10/12/16 间距，最小可点高度 44vp。
6. 若支持数学公式，需把 `assets/fonts/KaTeX_*.ttf` 搬进 `resources/rawfile`。
7. **不要照抄**图标名、动画曲线、精确像素——本文拿不到，按鸿蒙规范重做。

