# DSH Pilot · HarmonyOS

把安卓版「AI-HUB / DSH 遥控」（`com.dsh.mobile`）搬到鸿蒙的原生 ArkTS 客户端，取名 **DSH Pilot**。手机扫码配对电脑上的
`dsh-mobile-plugin` 宿主，之后就能在手机上浏览会话列表、和智能体连续对话、审批工具调用、回答提问，
所有请求与推送都走 E2EE 协议 v2（端到端加密 + 签名），中途的局域网/中转服务器看不到明文。

> **这不是官方客户端。** 电脑端的宿主是开源插件 [dsh-mobile-plugin](https://github.com/WNLUO/dsh-mobile-plugin)
> （作者 WNLUO，MIT 许可），协议、端点、权限档位都以它和它的 `docs/mobile-api-contract.md` 为准。
> 本仓库只实现手机这一端；两边怎么配合着装、怎么配对、各自负责什么，见下面第 2 节。

> 目标机型/工具链：DevEco Studio，`targetSdkVersion 26.0.0`（HarmonyOS SDK），`compatibleSdkVersion 6.1.1(24)`。

---

## 1. 功能

| 页面 | 能力 |
| --- | --- |
| 配对 `pages/PairingPage` | 扫二维码（ScanKit）或粘贴 `dshpair://` 链接、多入口自动尝试（局域网直连 → 直连地址 → 中转）、配对进度日志、失败原因归类 |
| 工作台（会话页）`pages/ChatPage` | **根页面**，形态对齐 DSH Harness：左侧抽屉是**文件夹树**——一台电脑一个文件夹（含 `当前` 芯片 / 线路延迟 / 平台，点别的设备即切换），下面每个工作区一个文件夹（行尾 Git 图标直接进那个目录的仓库页），再下面才是会话；底部只有 `新建会话 / 定时任务 / 统计`。每个会话行尾有一个「⋯」：置顶 / 重命名 / 分叉 / 归档（触屏上常显，不再是 hover 才出）。主区是消息流（历史分页、SSE 实时流式增量、工具调用卡片、审批卡、提问卡、自动滚底、断线重连与缺口重同步、**「上次看到这儿 · 点一下跳过去」断点续读**）；底部是输入卡，工具行照 DSH 的 `.row` 排（左：`＋` / 权限 / 计划，右：模型触发件 + 发送）：选模型和选权限都不是整块面板，而是**锚在按钮上方弹出的浮层菜单**（照 DSH 的 `MenuSurface`：菜单底边 = 按钮顶边 + 8、右边缘对齐、`padding 4`、行高 34）——模型是两级（根菜单「模型 / 推理档位」→ 清单，按渠道分组、当前项行尾打勾），权限是一级清单（当前档打勾、行里不带描述），点空白处收起；「＋」展开四项（发图片 / 上传文件并引用 / 插入 `@` 引用 / `/` 命令与技能）；计划 `/plan` 与权限三档（read-only / workspace-write / danger-full-access）都在工具行上一键切；运行中发送自动改用 `mode=queue` 排队；**点开工具卡或轨迹条里的某一步会按需拉 `/session/step` 取回参数 / 输出 / diff**（宿主的 wire-cut 不把过程正文发到手机线路上，安卓版同样按需取）；右上角「⋯」是 停止本轮 / 刷新历史 / 分叉 / 置顶 / 会话归档 / 子代理 / 该会话的定时任务 / **当前工作目录的 Git**。消息正文按 Markdown 渲染（标题、列表、代码块、引用、表格、粗斜体/删除线/行内码/链接）；消息区右侧一列小横杠是**轮次导航**（照 DSH `TurnNavigator`：静止 12 / 按住预览 18 / 当前 20，颜色 `borderL4` → `labelTertiary` → `labelPrimary`）：点一根跳到那一轮提问，**手按住（或鼠标悬停）一根就在它左边浮出那一轮的指令**——第一行是提问、下面最多三行回复，松手 1.2s 后收起；轮次多到超出一屏时横杠只在轨道框里滚（上限 `min(区高-64, 420)`），两端 24vp 渐隐提示还能滚，当前那根自动滚回可视带里；对话框上方常驻一条 22vp 的用量统计（DSH `StatsPills` 那条），计划模式打开时下方多一条提示条 |
| 设置 `pages/SettingsPage` | 宿主信息与凭据有效期、**连接线路探测**（局域网 / 直连 / IPv6 / 中转逐条测速并标出当前在用的一条）、连接测试、宿主切换/解绑、**外观（跟随系统 / 浅色 / 深色）**、清除数据、关于 |
| 工作区 `pages/WorkspacesPage` | 宿主侧工作区列表与文件树、目录下新建会话、工作区级 Git 状态入口 |
| 文件 `pages/FilesPage` | 工作区文件浏览、读取预览（`path`/`refs` 走 `X-Dsh-Params` 信封，不进 URL） |
| Git `pages/GitPage` | 仓库状态 / 分支 / 改动 diff / 最近提交；提交、切换分支等写操作按权限档位提示 |
| 模型与渠道 `pages/ModelsPage` | 模型目录分组、当前模型、渠道（provider）列表与失败原因、思考档位（effort）选择、增删渠道 |
| 定时任务 `pages/SchedulesPage` | 七种触发方式（`at` 绝对时刻 / `after` 相对延时 / `every` 固定间隔 / `daily` / `weekly` / `cron` / `rrule`）、启停、改期（CAS 带 `expectedUpdatedAt`）、立即执行、删除、运行历史（最近 50 次） |
| 子代理 `pages/SubagentsPage` | 子代理树（名字、状态、进度）、`steer` 补话（宿主不支持时自动降级为 `queue`）、打断；父会话由路由参数传入 |
| 搜索 `pages/SearchPage` | 抽屉头部的放大镜：按关键词搜会话正文（宿主 `/session/search`），结果按会话去重并带命中片段；这台电脑没开正文检索时如实说明原因 |
| 统计 `pages/StatsPage` | `GET /stats/overview` 为底，范围条八个胶囊：今天 / 昨天 / 3 天 / 7 天 / 10 天 / 30 天 / 全部 / **选日期**（系统日历选一天）。前六档直接吃宿主；后两档宿主没有，客户端拿 `ranges['all'].days` 按天累加，只算 token 与轮数并注明口径。内容：会话数 / 计费 token / 轮数 / 步数 / 缓存命中率 / 活跃时长、8 周热力、7 天柱、模型用量 top5、最近会话 |
| 自检 `pages/SelfTestPage` | 用宿主同款测试向量逐字节校验 HKDF/GCM/HMAC/base64url/二维码解析，**不连电脑**也能证明加密层正确 |


---

## 2. 和电脑端插件一起用

这个仓库只是**手机这一端**。真正干活的是电脑上的 DeepSeek Harness 和它加载的插件
[`dsh-mobile-plugin`](https://github.com/WNLUO/dsh-mobile-plugin)：插件在电脑侧开出 `/api/mobile/v1`
接口，管着设备凭据、权限档位和中转连接；鸿蒙 App 通过它读会话、发消息、点审批、看文件。
两边缺一不可 —— 只装 App 而没有插件，扫码会一直停在「找不到宿主」。

| | 电脑端（宿主） | 手机端（本项目） |
| --- | --- | --- |
| 是什么 | DeepSeek Harness + `dsh-mobile-plugin` | 鸿蒙原生 ArkTS App |
| 负责 | 跑模型与工具、存会话和文件、发配对二维码、鉴权与权限档位、向中转注册 | 扫码配对、端到端加解密、界面与交互 |
| 怎么装 | DSH 的 **设置 → 插件** 里搜索安装 `dsh-mobile-plugin`（本项目验证过的版本：`0.5.149`） | 用 DevEco Studio 编译本工程，或用本仓库产出的 HAP（见第 5 节） |
| 从哪开始 | **设置 → 移动端 → 打开配置页面**：二维码、当前监听地址、中转状态都在这一页 | 首页的「扫码配对」，或设置页里的配对入口 |

### 第一次接通

1. 电脑上装好 DeepSeek Harness，在 **设置 → 插件** 里安装 `dsh-mobile-plugin`，按提示重启（插件后续自动更新，通常不用重启）。
2. 打开 **设置 → 移动端 → 打开配置页面**，那一页会显示配对二维码、当前监听地址和中转状态。
3. 手机上把这个工程编译装好（见第 5 节），首页点「扫码配对」扫那个二维码；不方便扫时也可以复制页面上的
   `dshpair://` 链接，走「粘贴链接」入口。
4. **在电脑侧选权限档位** —— 这一步只能在插件那一页做，手机上改不了：
   - **完整（full）**：能装插件、读写登记过的工作区路径、改模型与渠道配置。文件、Git、定时任务、模型渠道
     这几个页面要有它才真正可写。
   - **审批（approve）**：能看会话和文件、能替你点审批和提问，但不直接写文件、不改配置。
   - **只读（readonly）**：只能看。App 里的发送、审批、上传会拿到 403，界面会明确告诉你缺哪一位、
     当前是什么档位、要去哪里提权。
5. 通了以后回首页就能看到会话列表。手机与电脑在同一 Wi-Fi 时优先局域网直连；不在同一网络时插件会主动
   往中转注册，手机顺着中转回来（不要求公网 IP，不用在路由器上开端口、配 DDNS）。

### 上面那些页面，分别是插件的哪部分

逐项对照在 [`docs/对齐矩阵.md`](docs/对齐矩阵.md)，四个页面级的端点手册在 `docs/api-*.md`。一句话概括：
会话、消息、发送、审批、提问、模型走 `ApiService`；工作区与文件树走 `ApiWorkspace`；读写文件走 `ApiFiles`；
Git 走 `ApiGit`；模型渠道、定时任务、子代理走 `ApiExtras`。这些文件里的字段名都以宿主实现为准 ——
插件升级后如果响应形状变了，先改它们。

权限位的权威定义在插件的 `lib/mobile/permissions.js`；三档是手写枚举而不是算出来的，写操作里
`/upload/*` 要的是 `transfer` 位、不是 `files.write`，这类细节记在 [`docs/api-files.md`](docs/api-files.md)。

### 连不上时先看哪

- **扫码一直「找不到宿主」**：确认插件在运行、手机和电脑在同一 Wi-Fi。设置页的「连接线路」会逐条列出
  局域网 / 直连 / IPv6 / 中转的探测结果和耗时，哪条通、哪条不通一眼能看到。
- **某个操作提示权限不足**：App 会把宿主 403 里的 `required` / `granted` 翻译成中文
  （「当前档位『只读』不含『写文件』，请在电脑端提权」），照着去插件那一页调档位即可。
- **插件自身的缺陷**：目前有一条，见第 9 节第一条 —— `0.5.149` 上 `POST /device-credential/revoke` 会 500。

---

## 3. 目录结构

```
entry/src/main/ets/
├── entryability/EntryAbility.ets   应用入口：注入 appContext、初始化全局状态、跟随系统深浅色与系统栏、回前台恢复线路探测
├── pages/                          Index(路由容器) / HomePage / ChatPage / PairingPage / SettingsPage / SelfTestPage
│                                   + WorkspacesPage / FilesPage / GitPage / ModelsPage / SchedulesPage / SubagentsPage
├── components/                     SessionTile / MessageBubble / ToolCallCard / ApprovalCardView / QuestionCardView / ChatComposer / LiveStepsBar …
├── viewmodel/ChatReducer.ets       纯函数 reducer：历史消息 + 流帧 → 新消息数组
├── protocol/
│   ├── Bytes.ets                   UTF-8 / hex / 标准 base64 / **无填充 base64url**（手写）
│   ├── Crypto.ets                  SHA-256 / HKDF-SHA256 / HMAC-SHA256(手写) / AES-256-GCM / 常量时间比较
│   └── Protocol.ets                配对 QR 解析、配对信封、会话密钥、请求签名、响应/SSE 解密
├── net/
│   ├── Http.ets                    @ohos.net.http 封装（含 requestInStream 流式回调）
│   └── SseParser.ets               增量 SSE 解析（data 累积、注释行忽略、心跳不计事件）
├── service/
│   ├── PairingService.ets          QR → 多候选地址握手 → HostProfile
│   ├── DshClient.ets               签名请求 + 信封 + 地址故障切换 + SSE 解密/重连 + RpcError(含 details)
│   ├── ApiService.ets              业务接口（会话/消息/发送/审批/提问/模型/分叉/置顶/归档…）
│   ├── ApiWorkspace.ets            工作区与文件树
│   ├── ApiFiles.ets                文件读取 / 预览 / 引用
│   ├── ApiGit.ets                  Git 状态 / diff / 提交
│   ├── ApiExtras.ets               模型与渠道目录、定时任务、子代理
│   ├── Permission.ets              权限位与档位（readonly / approve / full）：403 的 required+granted → 中文解释
│   ├── ConnectionService.ets       多线路并发探测与排序（局域网 → 直连 → IPv6 → 中转），45s 自动复探
│   └── Scanner.ets                 ScanKit 扫码
├── model/                          Host / Session（含 Parse 容错取值工具）
├── store/HostStore.ets             preferences 持久化（宿主列表 + 当前宿主）
└── common/                         Theme（视觉令牌，颜色走资源）/ Appearance（跟随系统深浅色 + 系统栏）/ Logger / AppState（全局单例）
```

`docs/` 下是移植时用到的资料：`mobile-api-contract.md`（协议契约）、`host-api-shapes.md`（宿主逐字段响应手册）、
`e2ee-vectors.json`（测试向量，与 `resources/rawfile/` 里的是同一份）、**`对齐矩阵.md`（插件 README 里每一项能力
在鸿蒙这边的状态、落点与缺口，附已知宿主缺陷）**、`验证记录.md`（六轮验证的原始输出与结论，含真机与模拟器联调）、
以及四个页面级端点手册：`api-workspace.md`、`api-files.md`、`api-git.md`、`api-connection.md`
（每个文件记录该页真正用到的端点、入参出参、权限位与错误码，字段名与宿主源码对齐）；
模拟器实测截图 20 张在 `docs/screenshots/`（见第 7 节末）；安卓原型的 UI 手法取证在 [`docs/android-ui-forensics.md`](docs/android-ui-forensics.md)；
界面规范两份：`harmony-ui-conventions.md`（本仓库的落地写法与自查清单）、`harmony-design-checklist.md`
（官方条文、数值与抓取来源，附本工程的「不符合项」清单）。

---

## 4. 协议 v2 速查

```
配对：ticket(32B) 印在二维码里
  pairKey = HKDF-SHA256(ikm=ticket, salt=instanceId, info="dsh-pair-v2")        → 32B
  信封    = nonce(12) || AES-256-GCM(plain, aad="pair|v2|<instanceId>")         → base64 塞进 sealed

会话（配对响应里下发 token + deviceCredential）：
  up   = HKDF-SHA256(deviceKey, salt="", info="dsh-v2|up")
  down = HKDF-SHA256(deviceKey, salt="", info="dsh-v2|down")
  sig  = HKDF-SHA256(deviceKey, salt="", info="dsh-v2|sig")

请求：body = {"v":2,"c": base64(nonce||ct||tag)}     aad = "v2|up|<METHOD>|<PATH>"
      canonical = "v2\n<METHOD>\n<PATH>\n<QUERY>\n<TS>\n<NONCE>\n<hex(sha256(body))>"
      X-Dsh-Sig = base64url(HMAC-SHA256(sig, canonical))      X-Dsh-Ts 允许 ±5 分钟
响应：{"v":2,"n":nonce,"c":ct||tag}  aad = "v2|down|<METHOD>|<PATH>|<请求 ts>|<请求 nonce>"
列表：外层明文 {ok,revision,generatedAt} + 内层 env 信封
SSE ：data 里是同一个信封，aad = "v2|down|sse|<PATH>|<请求 ts>|<请求 nonce>|<帧序号>"
      （帧序号按本连接收到的**加密帧**从 1 递增；断线必须带 Last-Event-ID 重连，不能跳帧）
```

要点：`QUERY` 是原始子串（含 `?`），**不做归一化**；`nonce` 线上是 base64url，测试向量里的 nonce 是 hex
（`SelfTestPage` 两种都算了一遍）；路径从 `/api/mobile/v1/` 起算；私有查询参数（`path`/`query`/`refs`）
必须塞进 `X-Dsh-Params` 信封而不是 URL。

---

## 5. 编译 / 运行

```bash
# 工程根目录
export JAVA_HOME="D:/app/DevEco Studio/jbr"
export DEVECO_SDK_HOME="D:/app/DevEco Studio/sdk"
export NODE_HOME="D:/app/DevEco Studio/tools/node"
export PATH="$JAVA_HOME/bin:$NODE_HOME:$PATH"

node "D:/app/DevEco Studio/tools/hvigor/bin/hvigorw.js" \
  --mode module -p product=default assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`。真机安装前需要在 DevEco Studio 里
配置签名（自动签名即可）。电脑侧不需要额外设置：打开插件「移动端」页的配对二维码，手机「扫码配对」即可；
同一 Wi-Fi 时优先局域网直连，离开局域网自动落到中转（**不用手动切**：`ConnectionService` 探通哪条就把
哪条提到 `baseUrls` 最前，`DshClient` 换地址成功一次也会把它固定到最前，见 §9 第一条）。换过的地址是**真的**换来发请求：
`DshClient.baseUrl` 认游标，连不上的地址进 60 秒冷却，建连超时 6 秒（读仍 30 秒）——这三条一起保证「离开局域网」时
最多几秒就落到中转，而不是每条请求都先在死掉的局域网地址上等满 30 秒。

---

## 6. 验证方式

验证分六层，结论见 [`docs/验证记录.md`](docs/验证记录.md)：

1. **协议向量（不连电脑）**：设置 → 协议自检。逐字节比对 `docs/e2ee-vectors.json`（HKDF / GCM / HMAC /
   canonical 拼接 / base64url / 二维码解析，14 项）；失败会列出「期望 vs 实际」。
   同一份向量还有 Node 版回归脚本：`node scripts/verify-vectors.cjs` → `ALL VECTORS MATCH`。
2. **编译**：见上一节的 hvigor 命令，`BUILD SUCCESSFUL`，产物 `entry-default-unsigned.hap`。
3. **活体联调（真宿主）**：`node scripts/e2e-live-check.cjs` —— 用与 App 相同的字节逻辑直连本机 DSH 宿主，
   配对 → `/status` → `/sessions` → `/session/messages` → `/session/models` → `/session/stream`（SSE 逐帧解 AAD）
   → `POST /device-credential/revoke`，跑完自动吊销测试设备。当前结果：**7 PASS + 1 WARN**，
   那条 WARN 是宿主自己的缺陷（见 [`docs/对齐矩阵.md`](docs/对齐矩阵.md) 第 4 节），不是客户端问题。
4. **进包确认**：`grep` 编译产物里的 `sourceMaps.map`，确认新页面和服务真的进了编译单元 ——
   没被 `Index.ets` 引入的 `.ets` 不会被编译，"构建成功"并不代表文件可用。
5. **真机手工**：扫码配对 → 首页出现会话 → 进会话看历史与流式输出 → 触发一次工具调用并点「允许一次」→
   设置里「测试连接」。本机没有鸿蒙设备（`hdc list targets` 为空），这一层未执行。
6. **界面规范核对（用 grep + 脚本，不靠肉眼）**：硬编码色、自绘底部弹层、写死的字号、Unicode 图标字形必须为 0；
   半模态/按压反馈/无障碍文案要有实际命中；`node scripts/check-contrast.cjs` 要求 28 个颜色令牌 × 54 对全部 ≥ 4.5:1。
   口径与复现命令见第 7 节。

---

## 7. 界面与鸿蒙设计规范

界面按 HarmonyOS Design 重做过四轮。**第一轮**：颜色全部走资源（跟随系统深浅色）、弹层全部交给系统半模态、
分段控件用系统 `Tabs`。**第二轮**：图标全部换成系统符号（`SymbolGlyph` + `sys.symbol.*`）、字号收成一套
偏小的梯度、颜色对比度按 WCAG 逐对校验、每个页面的背景层统一铺满安全区。**第三轮**：照安卓客户端的交互
手法补跟手抽屉、扇形菜单、骨架屏、提示栈（见本节「照安卓版的交互手法」）。**第四轮**：颜色令牌改名成
DSH 前端的语义键名（`labelPrimary` / `bgLayer1` / `borderL2` / `stateWarnPrimary` …），对着 DSH 的
`design-platform.css` 能一行对一行。落地写法与自查清单在
[`docs/harmony-ui-conventions.md`](docs/harmony-ui-conventions.md)，官方条文、数值与抓取来源在
[`docs/harmony-design-checklist.md`](docs/harmony-design-checklist.md)。

| 规范点 | 之前 | 现在 |
| --- | --- | --- |
| 颜色 | 8 个文件共 27 处硬编码 `#RRGGBB` | 全部 `$r('app.color.dsw_*')`；`resources/base` 与 `resources/dark` 两份 `color.json` 一一对应（各 29 个 `dsw_*` + 1 个 `start_window_background`），系统切深浅色时资源框架自动替换 |
| 令牌命名 | 自拟的 `Theme.text` / `surface` / `accent` / `radiusSm` | 照搬 DSH 语义层：`labelPrimary/secondary/tertiary`、`bgBase/bgLayer1..3`、`borderL2/L4`、`brandPrimary`、`stateXxxPrimary/Tertiary`、`markdownCodeBlock/InlineCode`、`menuIcon`，产品特定项进 `Specific.sidebarFill` / `Specific.bubble`；圆角按 `--dsw-radius-*` 改 `radiusSm/Md/Lg/Xl`，动效按 `--ds-transition-duration-*` 改 100/200/300ms |
| 深浅色 | 启动即钉死深色 | `common/Appearance.ets` 默认跟随系统，设置页「外观」可切**跟随系统 / 浅色 / 深色**，偏好存 preferences，系统栏颜色跟着主题变 |
| 图标 | 27 个 Unicode 字形（`Text('←')`、`Text('✕')`、`Text('📁')`…）与 `Text('●')` 状态点 | 115 处 `SymbolGlyph(Icons.*)`，符号名集中在 `common/Icons.ets`，**逐个在 SDK 符号表（4042 个）里核对过**；状态点改成 `Circle()` 形状；只剩纯文本分隔符（`—`、`·`）与文案里的方向语义（`↑2 ↓1`）保留为文字 |
| 字号 | 11fp 起、取值随意，另有 20 处写死数字 | 八档令牌 `fontMicro 10 / fontTiny 10 / fontSmall 11 / fontChip 12（行高 18）/ fontBody 13 / fontTitle 14 / fontLarge 16 / fontH2 18`（第二十四轮整体再收一档）（对齐 DSH 前端实测层级：行标题 14 / 副标题 12 / 行内时间 10），裸数字 0 处，长文本统一 `maxLines` + 省略号 |
| 对比度 | 次要文字与状态色部分低于 4.5:1 | 30 个令牌 × 119 对全部 ≥ 4.5:1，最低一对浅 4.69 / 深 8.20（`scripts/check-contrast.cjs` 可复算） |
| 弹层 | 19 处自绘 `Stack` 底对齐 + `#B3000000` 遮罩，无进出场动画 | 9 处 `bindSheet`（系统给遮罩、转场与下滑关闭）；**一个页面只挂一个 `bindSheet`**，多弹层用 `sheetKind` 分发（会话页原来在四个嵌套节点各挂一个，会留下没回收的遮罩，表现为「点一下屏幕上多一层黑」）；另有 **3 处 `bindPopup`**（模型 / 权限 / Git 页操作菜单）：模型 / 权限菜单锚在工具行按钮**上方**弹出（`Placement.Top`、`enableArrow:false`、`backgroundBlurStyle: NONE`、`targetSpace: 8`），不是整块半模态；确认框用 `getUIContext().showAlertDialog` |
| 分段/标签 | 自绘 `Row` + `@State` | 0 处 `Tabs`：Git（变更/分支/历史）、模型（可用模型/渠道）、定时任务（全部/本会话）三页统一改自绘切换条（`Row` + `Text` + 2vp 下划线）——`SubTabBarStyle` 在中文标签 + 48vp 栏高下会把字裁掉/压住 |
| 安全区 | 只有文件页 `expandSafeArea` | 12 个页面统一「`Stack` + 背景层 `.expandSafeArea([SYSTEM], [TOP, BOTTOM])`」：背景铺满到状态栏/导航栏，内容保持默认避让 |
| 触控热区 | 图标按钮 24~30vp | 「惯例」≥40vp（`Theme.touchTarget`）；列表行 `Theme.rowHeight`(56)，密集行 48 |
| 按压与动效 | 零动效 | `stateStyles` 167 处按压/禁用反馈，`animateTo` 13 处展开收起与切页 |
| 无障碍 | 无 | `accessibilityText` 81 处（图标按钮、进度、选中态） |
| 列表 | 每行用 `border` 画分隔线 | `Divider` 0.5vp + `edgeEffect(EdgeEffect.Spring)` 20 处 + `ForEach` 三参 key |

统计口径可复现：

```bash
grep -rnoE "'#[00-9A-Fa-f]{6}'" entry/src/main/ets --include=*.ets | wc -l   # 0：没有硬编码色
grep -rn 'alignContent: Alignment.Bottom' entry/src/main/ets --include=*.ets | wc -l   # 2：都在抽屉内部（会话动作面板 + 抽屉壳），不是页面级弹层
grep -rnE '\.fontSize\([00-9]' entry/src/main/ets --include=*.ets | wc -l   # 0：没有写死的字号
grep -rn 'SymbolGlyph' entry/src/main/ets --include=*.ets | wc -l           # 115（含 Icons.ets 的说明行）
grep -rc 'bindSheet(' entry/src/main/ets --include=*.ets | awk -F: '{s+=$2} END {print s}'   # 9
grep -rc 'bindPopup(' entry/src/main/ets --include=*.ets | awk -F: '{s+=$2} END {print s}'   # 3：模型 / 权限 / Git 操作的上弹浮层
grep -rc 'stateStyles' entry/src/main/ets --include=*.ets | awk -F: '{s+=$2} END {print s}'  # 167
grep -rc 'expandSafeArea' entry/src/main/ets/pages --include=*.ets | grep -c ':1$'           # 12：每个页面恰好一处（Index 是路由页，0 处）
node scripts/check-contrast.cjs                                             # 30 令牌 / 119 对全部 ≥ 4.5:1
grep -rc 'app\.color\.dsw_' entry/src/main/ets/common/Theme.ets --include=*.ets   # 29：颜色全部走 dsw_* 资源
```

**还没做的（如实列）**

- 各页仍是自绘标题栏（`NavDestination.hideTitleBar(true)`），没有收敛到系统的 `.title()`：标题里要放宿主名、
  连接状态点与 2~3 个动作，系统标题栏放不下这些；已按 `docs/harmony-ui-conventions.md` §13.3 统一了规格
  （高 56、`gutter` 16、返回键一律 `Icons.back`、标题 `fontTitle` + Medium、右侧图标 ≤3）。
- 系统符号图标、半模态手势、深浅色切换、键盘避让已在模拟器上随截图逐页确认；真机只验过会话显示与左侧抽屉，
  **其余仍没有真机回归**；真机清单见 [`docs/验证记录.md`](docs/验证记录.md) 最后一节。
- `docs/harmony-design-checklist.md` 里标「惯例」的数值（40vp 热区、正文 14fp、4.5:1 对比度）官方 Markdown
  没有给数，本工程按惯例执行，取舍理由写在该文件里。
### 界面的实测截图

在 HarmonyOS 模拟器上**卸载重装、重新配对后**逐页截图（1280×2832，`hdc shell snapshot_display`），所以是干净初装状态。
这些图同时是「界面符合鸿蒙设计规范」的直观依据（本节上半部分的数值都能用 `grep` 复算）：

| 截图 | 看点 |
| --- | --- |
| [01-工作台-欢迎](docs/screenshots/01-工作台-欢迎.jpeg) | 根页面就是会话页：设备名 + 连接状态 + 「新建会话 / 选择会话」两条去路 |
| [02-抽屉-设备与工作区](docs/screenshots/02-抽屉-设备与工作区.jpeg) | 左侧抽屉改成文件夹树：一台电脑一个文件夹（含 `当前` 芯片、`局域网 · N ms`），下面每个工作区一个文件夹（行尾只留分支名，不再显示会话数；文件夹图标本身带 Git 入口），底部只剩 `新建会话 / 定时任务 / 统计` |
| [03-抽屉-展开工作区](docs/screenshots/03-抽屉-展开工作区.jpeg) | 点开 `dsh_remote` 工作区文件夹：会话按缩进挂在它下面，和电脑上的目录层级一致 |
| [04-会话操作菜单](docs/screenshots/04-会话操作菜单.jpeg) | 右上角「⋯」弹出的会话操作：停止本轮 / 刷新历史 / 分叉 / 置顶 / `会话归档（从列表隐藏）` / 子代理 / 这个会话的定时任务 / `当前工作目录的 Git` |
| [05-模型与渠道](docs/screenshots/05-模型与渠道.jpeg) | 模型目录分组、当前模型、渠道与失败原因、思考档位 |
| [06-定时任务](docs/screenshots/06-定时任务.jpeg) | 空态文案与 `新建任务` |
| [07-Git](docs/screenshots/07-Git.jpeg) | 分支、与 `origin/main` 的同步状态、暂存统计 |
| [08-工作区文件](docs/screenshots/08-工作区文件.jpeg) | 目录树与「返回上一级」 |
| [09-设置](docs/screenshots/09-设置.jpeg) | 当前宿主 / instanceId / 平台、连接线路、外观三选一 |
| [10-工作台-会话](docs/screenshots/10-工作台-会话.jpeg) | 会话页：消息流、工具调用卡片、用量行（含 `缓存命中 N% · 缓存读`）；底部就是输入卡（截图是第十九轮前的版本，模型选择当时还在左下当 chip；第二十一轮起选择器改成点开就在按钮上方弹两级菜单） |
| [11-对话框里的模型选择](docs/screenshots/11-对话框里的模型选择.jpeg) | **已废弃的形态**：第二十一轮前的半模态模型面板（清单打勾 + 上方「推理档位」分段）。现在同一个入口点一下就在按钮上方弹两级浮层，面板本身已删，截图留作历史 |
| [12-推理档位-已切到High](docs/screenshots/12-推理档位-已切到High.jpeg) | 点 `High` 后档位落库（`POST /session/select-model` 带 `reasoningEffort`），chip 与档位标签同步 |
| [13-扇形快捷菜单](docs/screenshots/13-扇形快捷菜单.jpeg) | 长按左边缘摊开的四个圆钮：新会话 / 模型 / 定时 / 设置 |
| [14-步骤详情-参数与输出](docs/screenshots/14-步骤详情-参数与输出.jpeg) | 点开一张工具卡后按需取回的正文：参数与输出（宿主的 wire-cut 不上线路，点开才打 `/session/step`） |
| [15-统计](docs/screenshots/15-统计.jpeg) | 范围条八个胶囊（含 10 天与选日期）：KPI 六格、8 周热力、7 天柱、模型用量、最近会话 |
| [16-输入器更多](docs/screenshots/16-输入器更多.jpeg) | 「＋」展开的菜单（截图是改版前：当时含计划模式/权限模式两行，现在这两项移到工具行上，只剩图片 / 文件 / 引用文件 / 命令） |
| [17-目标条](docs/screenshots/17-goal-bar.jpeg) | 输入卡上方三行：子代理 / 后台任务 chip → 目标条（`进行中` + 目标正文 + 编辑/清空/暂停）→ 统计行；字号再收一档后 366vp 宽也放得下 |
| [18-会话操作菜单](docs/screenshots/18-session-menu.jpeg) | 顶栏「⋯」改成 `SheetSize.LARGE` 后一屏铺满：第一项就是红色的「关闭会话」，往下 13 项全部可见可点（MEDIUM 时底部几项既看不到也滚不到） |
| [19-Git-源代码管理](docs/screenshots/19-git-scm.jpeg) | Git 页照 VSCode SCM：分支行 → 提交框 → 「更改 N」分组 → 文件行右侧 `+8 -8 M`，点开带行号的红绿 diff；没有 Tabs、没有对话内容 |
| [20-平板宽屏](docs/screenshots/20-tablet-wide.jpeg) | 同一份包在 MatePad Pro 13（2880×1920）上：`deviceTypes` 加了 `tablet/2in1` 后不再跑兼容模式，内容列按 760vp 居中、输入卡同宽 |
> 新建会话不再弹路径面板：点工作区行尾的「＋」直接在那个目录建（第二十四轮），`DirectoryPicker` 已删除，17 号目录选择器截图随之作废。

> 10 / 11 / 16 三张是第十九轮之前的：那一版模型选择是「chip → 半模态面板」、`＋` 菜单里还有计划/权限两行；其中 11 那张的半模态面板在第二十一轮已整个删除（改成按钮上方的两级浮层菜单），这张只作历史留档。
> 改成 DSH 的 `.row` 后这三处界面变了，等设备回来重拍；数值与 DSH 源码的对照见 `docs/验证记录.md` §11.25。

复现：`hdc -t 127.0.0.1:10005 install -r entry/build/default/outputs/default/entry-default-signed.hap`，
首页「扫描二维码配对」→「手动粘贴配对链接」→ 贴 `dshpair://` 串 →「解析链接」→「开始配对」。

### 照安卓版的交互手法（第三轮）

安卓客户端（React Native + Hermes）里，侧栏不是一个开关，而是一组跟手组件：
`EdgeRail` + `EdgeRailPanelShape` + `DrawerDimLayer`。本轮把这套手法搬到了会话页：

| 安卓组件 | 鸿蒙落点 | 说明 |
| --- | --- | --- |
| `EdgeRail` / `EdgeRailRing` | `ChatPage.ets` 的 `EDGE_RAIL`(20vp) + 左边缘 3vp 细轨 | 收起时左边缘有细轨，点一下拉开，从带状区往右拖跟手展开（`PanGesture` → `onEdgeDrag`） |
| `FanLauncherMenu` | ChatPage 的 `@Builder fanMenu()` | 长按导轨凸耳摊开五个圆钮（新会话 / 全部会话 / 模型 / 定时 / 设置），按 `FAN_ANGLES` 角度表从凸耳中心放射，半径/缩放/透明度都由 `fanProgress` 驱动 |
| `EdgeRailPanelShape` | `WorkbenchDrawer` 的 `translate({ x: -300 + 300 * drawerProgress })` | 面板位移由进度驱动，中途松手按 35% 阈值决定吸附到开/关 |
| `DrawerDimLayer` | `.opacity(this.drawerProgress)` 的遮罩 Column | 遮罩透明度跟着手指走，不再是「一键变黑」 |
| `SpringMotion` | `curves.springMotion(0.42, 0.92)` | 松手后的吸附用弹簧曲线，不是线性 |
| `PageSlideLayer` / `ScreenLayer` | `Index.ets` 的 `slideTransition()` | 二级页面从右侧 26% 位移滑入并淡入，返回反向滑出；用组件级 `TransitionEffect.asymmetric` 挂在 `pageMap` 的 `NavDestination` 内容上，一处生效于全部二级页 |
| `DrawerBody`（跟手揭示） | `WorkbenchDrawer` 的 `@Prop reveal` | 抽屉内容随 `drawerProgress` 从 55% 透明度渐显到 100%：拖到一半时内容还是半透明的，滑到位才完全显形，而不是「面板就位、内容啪地出现」 |
| `ReasoningEffortSlider` | 模型面板里的「推理档位」等宽分段 | `Off / Low / Medium / High`，点击即 `POST /session/select-model` 带 `reasoningEffort`，只对本会话生效 |
| `SwipeHintOverlay` | `common/Onboarding.ets` + `ChatPage` 的 `@Builder swipeHint()` | 配对后的第一次进入，左边缘会贴一张「从左边缘往右滑 / 拉出会话列表、工作区与设备切换 / 知道了」的卡片，箭头 700ms 呼吸平移；点「知道了」或直接拉抽屉都算学会，落盘到 preferences（`hint_drawer`），之后不再出现 |
| `EdgeRail` / `EdgeRailRing` | ChatPage 的 `@Builder edgeRailLobe()` | 抽屉收起时左边缘是一条 3vp 导轨，`RAIL_LOBE_TOP` 处挂一颗 30vp 凸耳（齿轮图标 + `Progress(ProgressType.Ring)` 环形进度）；有待审批/待回答/排队时环变告警色，否则是主色空环 |
| `DrawerAttentionArea` / `CountUpText` | `WorkbenchDrawer` 的 `@Builder attentionArea()` + `components/CountUp.ets` | 有待处理/报错的会话时，抽屉顶部露一条「需要注意 N」窄带，点开才铺开会话行；计数按安卓 `1-(1+8t)e^(-8t)` 缓动滚出来；没有这类会话时整块不出现 |
| `ToastStack` | `common/ToastHub.ets` + `components/ToastStack.ets` | 页面里 `promptAction.showToast` 换成 `ToastHub.push()`，提示由根 `Stack` 最上层的 `ToastStack()` 统一画成胶囊（语义图标 + 最多叠 3 条 + 2.4s 自动消失 + 进出位移淡入淡出）；提示层 `hitTestBehavior(HitTestMode.Transparent)` 不吃点击 |
| `StatsSkeleton` / `ShimmerText` | `components/Skeleton.ets` 的 `SkeletonRows` / `SkeletonBubbles` / `ShimmerLine` | 加载中不再是「正在加载会话…」一行字，而是会呼吸的灰条行；历史没回来时铺骨架气泡。它是 **<300ms 的过渡态**，静态截图抓不到，靠源码 grep 与冷启动 dump 证明 |

**实测坑（写进代码注释了）**：模拟器 density=4，`EDGE_RAIL` 是 vp、命中区是 px，
所以 96vp 会盖住对话框左侧的「＋」（点它变成开抽屉）——现在是 20vp；
另外 x<40px 的横向滑动会先被系统左边缘返回手势吃掉，自动化测试从 x≈70px 起拖才稳。

### 按 DSH 源码数值对齐（第五轮）

没有截图可比的时候，数值就是唯一标准。本轮直接解包 `app.asar` 读 DSH 前端的
`ConversationRoot / ChatView / InputBar / Rows / SidebarRoot` 五个 `*.module.css`，把尺度抄过来：

| 环节 | DSH 数值 | 本仓库 |
| --- | --- | --- |
| 会话头 | `min-height:76px`、`padding:10px 28px 0 20px`、底部 0.5px `border-l3` | `HEADER_H=76`，标题行 30 + 页签 25 + 间距 10 |
| 视图页签 | 13/16/500、选中态主色 + 2px 下划线、`gap:32px` | 页签 `Text` 自带 2vp 下划线，「对话」单页签 |
| 主区底色 | `bg-base` 浅 `#FFFFFF` / 深 `#151517` | `dsw_alias_bg_base` 同值 |
| 消息留白 | 上下 16、左右 `side-clearance + 16`（窄屏 24） | 列表 16/12 + 消息组件 24 |
| 输入卡 | `gap:12px`、`radius 28`、`input-major` 底、`elevation-soft` | 外层左右 8、卡片 `space:12`、新令牌 `Specific.inputMajor` |
| 工具行 | `.row{padding:2px 8px 6px;gap:12px;justify-content:space-between}`，左 `+`/Plan/Read-only、右 model+send | 同数值；左 `＋`（28 圆、`Specific.selector`）+ 权限 + 计划 chip，右模型触发件（点开在它上方弹两级菜单）+ 发送 |
| 侧栏行 | `padding-inline-start:9px`、`radius 12`、hover/选中 `interactive-bg-hover` | 行 `left:9/right:8`，选中态加底色 |
| 助手消息 | `AssistantMarkdown` 无气泡底，只有 14/24 正文 | 助手气泡整块删除 |

细节与像素级证据见 `docs/验证记录.md` §11.14。

### 输入框工具行照 DSH 的 `.row` 重排（第十九轮）

之前工具行是照**安卓版**做的：模型选择是「chip + 半模态面板」，位置也在「＋」后面（左下）。
DSH 桌面上不是这样 —— `InputBar.module.css` 的注释写得很直白：

```
Toolbar: attach + Plan + Read-only on the left; model + send on the right
.row      { padding:2px 8px 6px; gap:12px; justify-content:space-between }
.trailing { flex:none; margin-left:auto; gap:12px }   /* model + send */
.select   { max-width:220px; height:28px; padding:0 20px 0 8px; border:none;
            border-radius:var(--dsw-radius-sm); background:transparent;
            color:var(--dsw-alias-label-secondary);
            font-size:13px; line-height:20px; font-weight:500 }
.add      { width:28px; height:28px; border-radius:999px;
            background:var(--dsw-specific-selector) }
```

于是本轮把三条一起改掉：

| 位置 | 原来（安卓版的做法） | 现在（DSH 的做法） |
| --- | --- | --- |
| 左侧 | `＋` + 模型 chip；计划/权限藏在「＋」面板里 | `＋`（28 圆 `Specific.selector`）+ 权限 chip + 计划 chip，顺序同 DSH 的 permission/plan 槽 |
| 右侧 | 只有发送圆钮 | 模型下拉 + 发送圆钮，`SpaceBetween` 把右侧推到 `margin-left:auto` 的效果 |
| 模型选择 | chip → 半模态面板（拉一次清单再弹） | 本轮先换成原生 `Select`（13/20/500、高 28、圆角 8、透明底、尾部 12px chevron），**第二十一轮又改成锚在按钮上方的两级浮层菜单**，见下一节 |
| 行内距 | `left/right:gap, top:10` | `2px 8px 6px`、组内 gap 12（`@container (max-width:560px)` 时收到 8） |

「＋」面板里的「计划模式」「权限模式」两行同时删掉了 —— 两个入口做同一件事，只会让人猜哪个才是真的。
新增令牌 `dsw_specific_selector`（浅 `#F5F6F7` / 深 `#353638`，即 DSH 的 `--dsw-static-neutral-bluish-60` / `-800`）。

一处必要的偏离：DSH 桌面把 `.select` 限到 `max-width:220px`，手机上一行还要同时放下权限/计划 chip 和两个
圆钮，实测 220 会把这行挤到换行，所以收到 150。

### 模型 / 权限的选择器改成上弹浮层（第二十一轮）

第十九轮把模型选择换成了 ArkUI 原生 `Select`、权限还是半模态面板。对照 DSH 源码，这两处都不是「整块面板」：

```
/* ModelSelect.module.css 的 .menu —— 菜单用 CSS anchor 锚在触发器上 */
position: fixed; position-anchor: var(--dsh-model-anchor);
right: anchor(right);                    /* 右边缘对齐触发器右边缘 */
bottom: calc(anchor(top) + 8px);         /* 底边 = 触发器顶边 + 8px，也就是往上弹 */
min-width: min(240px, 100vw - 24px); max-width: min(420px, 100vw - 24px);
max-height: min(360px, 100dvh - 96px); padding: 4px; z-index: 1100;
```

`PermissionSelect.tsx` 更直接：`<Menu side="top" portal anchor={<button className={trigger}/>}>`——`side="top"` 就是从上方弹。
`ModelSelect.tsx` 是**两级**：根菜单两行 cell（「模型」/「推理档位」，右侧显示当前值 + `›`），点进去才是清单
（按渠道分组、行尾 14px 勾）；模型超过 4 个才出搜索框；没选过模型时直接进清单。
另外 `PlanModeControl` 并不是菜单：它只在计划模式**开启时**才渲染，点一下就是关掉（hover 时图标从「计划」换成「关闭圈」）。

这轮落地：

| | 之前 | 现在 |
| --- | --- | --- |
| 模型 | 原生 `Select` 下拉 | 触发件（当前模型 13/`labelSecondary` + 推理档位 13/`labelTertiary` + 12 的 chevron，展开时旋转 180°）+ `bindPopup` 浮层：根菜单「模型 / 推理档位」→ 清单，按渠道分组、当前项尾部勾、清单限高 320 内部滚动 |
| 权限 | 半模态 sheet（带 description） | 同一个按钮上弹一级清单（`shortLabel` + 勾），行里不带描述——DSH 的行也只有 label |
| 计划 | 常显 chip + 一键切 | 行为不变（DSH 里它本来也不是菜单） |

浮层参数：`placement: Placement.Top`（上方）、`enableArrow: false`、`targetSpace: 8`（对应 DSH 的 8px 间距）、
`popupColor: Theme.bgLayer1`、`backgroundBlurStyle: BlurStyle.NONE`（不显式关掉会带上系统毛玻璃）、
`radius: Theme.radiusMd`、卡片 `padding 4`、宽 300（模型）/ 240（权限）、`autoCancel: true`，
`onStateChange` 里把 `@State` 同步回 false（否则下一次点不开）。
模型清单靠 `providerName` 分组——这个字段是这轮给 `ModelChoice` 加的，宿主没报渠道名就回退成 provider id。

顺带删掉了 `ChatPage` 的 `modelSheet()`（约 100 行）和 `ChatComposer` 的 `permissionSheet()`、`modelSelect()`。

### 十条现场问题（第二十四轮）

这一轮全部来自真机/模拟器上的现场观察，逐条改完后用 `scripts/regress-ui.sh` 做界面回归（点按钮 + dump 断言，可反复跑）：

| 现场问题 | 根因 | 改法 |
| --- | --- | --- |
| 新建会话要先选路径 | 三个入口都指向 `newSheet` 的路径输入框 | 点工作区行尾「＋」直接 `createSessionAt(row.path)`；欢迎页与扇形菜单的「新会话」有当前工作目录就直接建，没有就开抽屉；删掉 `newSheet` / `DirectoryPicker` / `newCwd` |
| 点另一台电脑要先点它的文件夹 | 抽屉里对非当前设备只显示一句提示 | 删提示；点设备行直接 `pickHost`，工作区树不分当前/非当前都渲染 |
| 右上「关闭会话」点不到 | 13 行 × 48vp 塞在 `SheetSize.MEDIUM` 里，底部几项看不到、`Scroll` 也滑不动 | 菜单改 `SheetSize.LARGE`；「关闭会话」提到标题下第一项并标红 |
| 键盘把输入框顶没 | 全工程没有键盘避让配置（默认 `OFFSET` 只把页面整体上推） | `EntryAbility` 里 `setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE)`，页面压缩而不是整体上移 |
| 选了模型后档位被发送键压住 | 工具行左右两组都没有 `layoutWeight`/`flexShrink`，右侧溢出 | 右侧组 `layoutWeight(1) + FlexAlign.End`；模型名 `layoutWeight(1)` 省略，档位与 chevron `flexShrink(0)`；字号整体收一档 |
| 会话里的传输显示和 DSH 不一致 | 工具卡是自绘卡片 + 平铺统计行 | 按 DSH `ToolRow` 重做：24vp 单行（图标 + 工具名 + `·` + 摘要 + 右侧状态）+ 点开 `ioCard` 参数/输出；助手消息去气泡；LiveStepsBar 改成「状态点 + 思考 N 步 · 工具 M 次 + 当前动作 + chevron」 |
| Git 页不像 VSCode | 三页 Tabs + 对话式摘要卡 | 单列 SCM：分支行 → 提交框 → 更改/暂存分组 → 文件行（`M/A/D/R/U` + `+n -n`）→ 点开 diff；删掉「让模型写」这类对话内容 |
| 子代理/后台任务入口藏在「⋯」里 | 只在会话操作菜单里 | 输入卡上方加一排 chip：「子代理」进子代理页，「后台任务」开任务清单（`session/jobs` 整帧 + `POST /jobs/cancel`） |
| 计划/目标在会话里留 `/plan` 气泡 | 开关走的是普通发送路径 | 计划改成输入框内的本地开关：`onCommand('/plan' | '/plan off')` 只发命令不插气泡，回读带 14×700ms 重试窗口（宿主执行命令是排队的）；目标条读 `projections.goal`、写 `POST /session/goal`（`ref` 做 CAS） |
| 只有手机一种形态 | `module.json5` 的 `deviceTypes` 只有 `phone` | 加 `tablet` / `2in1`；内容列在 ≥840vp 时按 760vp 居中（手机不变） |

配套：`scripts/regress-ui.sh`（28 项断言，跑完打印 `全部通过` 并 `exit 0`）；阴影色收进 `Theme.shadowSoft/shadowCard/shadowScrim`，
现在全仓硬编码色 0 处、裸字号 0 处。

宽屏这一条落地时又补了两处：任务条、目标条与输入卡放进**同一个居中列**（原来这两个条挂在列外，
平板上贴左边缘，与 760vp 的输入卡对不齐）；冷启动恢复上次会话时补读模型清单与计划/权限状态
（`loadInitial()` 里加 `loadModels()`，`ChatComposer` 用 `@Watch(sessionId)` 重读 plan/权限——原来只有切会话才读，
冷启动时工具行显示占位的「选择模型」、计划 chip 也一律显示“关”）。平板实测（MatePad Pro 13，2880×1920、
density 320 → 1440vp 宽）内容列 760vp 居中、三块同宽，截图见 `docs/screenshots/20-tablet-wide.jpeg`。

### 令牌键名照搬 DSH（第四轮）

安卓客户端之所以"看着像 DSH"，取证发现最直接的一条是**它连键名都照搬**（bundle 里能直接搜到
`labelPrimary` / `labelSecondary` / `bgBase` / `bgLayer1` / `borderL1` / `sidebarFill` 这些键）。
本仓库现在也这么做：`Theme` 的每个字段都能在 DSH 的 `design-platform.css` 里找到同名语义层。

| DSH CSS 变量 | 本仓库资源 | `Theme` 字段 |
| --- | --- | --- |
| `--dsw-alias-label-primary/-secondary/-tertiary` | `dsw_alias_label_primary` … | `labelPrimary` / `labelSecondary` / `labelTertiary` |
| `--dsw-alias-label-on-color` | `dsw_alias_label_on_color` | `labelOnColor` |
| `--dsw-alias-bg-base` / `bg-layer-1/2/3` | `dsw_alias_bg_base` / `dsw_alias_bg_layer_1` … | `bgBase` / `bgLayer1` / `bgLayer2` / `bgLayer3` |
| `--dsw-alias-bg-mask-1/-3` | `dsw_alias_bg_mask_1/3` | `bgMask1` / `bgMask3` |
| `--dsw-alias-border-l2/-l4` | `dsw_alias_border_l2/l4` | `borderL2` / `borderL4` |
| `--dsw-alias-brand-primary` | `dsw_alias_brand_primary` | `brandPrimary` |
| `--dsw-alias-state-success/-warn/-error` + `-tertiary` | `dsw_alias_state_*_primary/tertiary` | `stateSuccessPrimary` 等 |
| `--dsw-alias-markdown-code-block` / `-inline-code` | `dsw_alias_markdown_code_block/inline_code` | `markdownCodeBlock` / `markdownInlineCode` |
| `--dsw-specific-sidebar-fill` / `--dsw-specific-bubble` | `dsw_specific_sidebar_fill/bubble` | `Specific.sidebarFill` / `Specific.bubble` |
| `--dsw-radius-sm/md/lg/xl/panel` | —（TS 常量） | `radiusSm 8` / `radiusMd 12` / `radiusLg 16` / `radiusXl 20` / `radiusPanel 28` |
| `--ds-transition-duration-fast/-/-slow` | —（TS 常量） | `motionFast 100` / `motionBase 200` / `motionSlow 300` |

两条换值的取舍（都写进 `docs/验证记录.md`）：

- DSH 的 `--dsw-alias-brand-primary` 是**近黑**、蓝色挂在 `--dsw-alias-state-business-primary`；本工程把
  `brandPrimary` 保留为品牌蓝（鸿蒙系统色系 #0A59F7 浅 / #6694FF 深），否则主要按钮会变成纯黑块。
- HarmonyOS 颜色资源名只允许标识符，所以 `label-primary` 只能落成 `dsw_alias_label_primary`，
  `--dsw-` 前缀进不了资源名；这也是唯一一处与 DSH 拼写不同的地方。

## 8. 与安卓版的差异

逐项对照表在 [`docs/对齐矩阵.md`](docs/对齐矩阵.md)（按插件 README 的「功能」一节组织，每项标注状态与落点）。
概要：

- **只做遥控客户端**：安卓包里的本地模型（sherpa-onnx / ONNX Runtime，约 70MB 原生库）、
  Reanimated/Skia 动效、宠物与语音唤醒等本机能力没有移植。
- **没有移植的域**：插件市场（搜索/安装/更新/卸载/自升级）、手机扩展页、侧边栏展开状态同步、
  鸿蒙离线推送。
- **线路少两条**：TCP 直连与点对点直连（安卓用 libp2p）需要原生库，鸿蒙这边只走
  「局域网直连 / 直连地址 / IPv6 / 中转 HTTP」，由 `ConnectionService` 并发探测挑最快的一条。
- 语音、本地 TTS、拍照上传图片等依赖原生重库的功能未实现（界面里保留入口或直接省略）。
- 动画与细节样式按鸿蒙组件重画，颜色与信息层级对齐安卓暗色主题（`common/Theme.ets`）。

### 它是怎么做到「像 DSH」的（附取证）

安卓包（`com.dsh.mobile` 0.5.107）是 **React Native + Hermes**，**不是** WebView 套壳；
资源里没有任何 HTML/CSS 包，HTML 只出现 1 处且是渲染 markdown/代码块用的模板。
它靠三件事达到「高度相似」，每一条都能在 `assets/index.android.bundle`（43,699,272 B）的原始字节里复核：

1. **照搬 DSH 的语义令牌键名**：`labelPrimary` / `labelSecondary` / `labelTertiary` / `labelCaption`、
   `bgBase` / `bgLayer1..3`、`borderL1..3`、`sidebarFill` / `sidebarBackground`、`scrim`、
   `drawerWidth` / `drawerType` / `drawerState` / `drawerShown`、`composerCardWidth` /
   `composerBottomInset` / `composerStatsReservedHeight` —— 正是 DSH `design-platform.css` 的
   `--dsw-alias-*` 与组件变量（去掉 CSS 变量前缀变成 JS 对象键）。
2. **调色板逐值移植**：`#4176e6`（DSH deepseek-500）、`#e4edfd`（deepseek-100）、`#151517` / `#232324` /
   `#2C2C2E` / `#353638`（bluish-950/875/850/800）、`#ADB2B8` / `#CFD3D6` / `#F9FAFB`（bluish-400/300/50）
   等，全部与 DSH 设计令牌同值；但 `bluish` 这个词 0 命中 —— 只搬色值、不搬命名。
3. **按 DSH 的信息架构重写组件树**：60 个 `*Tsx` 组件里，侧边栏/抽屉（`HomeDrawerShell`、`DrawerBody`、
   `DrawerDimLayer`、`DrawerWorkspaceGroup`、`EdgeRail`）、会话行（`SessionDragRow`、`AgentChatRow`、
   `RowTransition`）、会话页（`ChatScreenBody`、`ChatMessageRegion`、`ChatInputBarInner`、`ChatStreamFooter`、
   `ComposerPopoverHost`、`ModelPicker`）、骨架与过渡（`PageFrame`、`PageSlideLayer`、`SegmentedTabs`、
   `ShimmerText`、`SpringMotion`）都是照 DSH 的分区职责拆的；动效用 RN Reanimated 的
   `interpolateColor` / spring 复刻，不是 CSS 过渡。

本仓库据此做了三项对齐：**抽屉会话行补 10fp 行内时间 + 12fp 副标题 + 圆角 12/行内距 8**（对齐 DSH
`Rows.module.css`）、**主区纯白 + 侧栏 #F9FAFB/#1B1B1C**、**模型选择只在对话框里**。
**故意没照做**的是品牌色：DSH 的 `#4176E6`（浅）/`#5686FE`（深）上白字对比度只有 4.23 / 3.37，
达不到本仓库 `scripts/check-contrast.cjs` 的 4.5:1 门槛，改用同色系更深的 `#0A59F7` / `#5B8CFF`（4.83）。

完整证据、复现命令与「还能继续对齐的 5 项」见 [`docs/android-ui-forensics.md`](docs/android-ui-forensics.md)。

---

## 9. 已知限制

- **宿主缺陷**：`dsh-mobile-plugin@0.5.149` 的 `lib/impl.js:42` 从 `lib/routes/mobile-api.js` 解构
  `dropVoiceDeviceStreams`，而它实际导出在 `lib/mobile/voice/routes.js:247`。结果是
  `POST /device-credential/revoke` 与面板「全部撤销」都 500。鸿蒙侧的「解绑」因此只能做到
  「本机解绑 + 明确提示电脑端还有一条可用记录」。细节见 [`docs/对齐矩阵.md`](docs/对齐矩阵.md) 第 4 节。
- SSE 压缩协商（`X-Dsh-Accept-Enc: g` 的 `z` 字段）目前不主动开启，收到压缩帧会告警而非解压。
- 图片消息只渲染占位（未做鉴权下载 `/session/attachment`）。
- 首页过滤掉子代理会话（`parentSessionId` 非空）：它们的 `/session/messages` 在宿主侧要求「子代理投递」，
  手机端点进去只能拿到 `502 session/agent-busy`；要看子代理改用聊天页菜单里的「子代理」页。
- 列表分页只做了「归档模式带 offset/limit」，非归档一次取 50 条；会话很多时需要补分页。
- `promptAction.showToast` / `AlertDialog.show` 在 target 26 已 deprecated（仅告警），后续可换
  `UIContext.getPromptAction()` / `openCustomDialog`。
- 没有连接真机测试环境时只能做到「编译通过 + 自检向量通过 + 活体联调通过」，交互层面以代码审查为准。

---

## 10. 致谢

这个客户端能跑起来，是因为有人先把宿主那一端做完了。

- **[dsh-mobile-plugin](https://github.com/WNLUO/dsh-mobile-plugin)** —— 感谢作者 **WNLUO**。电脑侧的
  `/api/mobile/v1` 接口、E2EE 协议 v2 的信封与签名规则、设备凭据与权限档位、中转与局域网发现，
  全是这个插件实现的；本仓库一行宿主代码都没有，只是照着它的行为写了一个鸿蒙客户端。
  它的 [`docs/mobile-api-contract.md`](https://github.com/WNLUO/dsh-mobile-plugin/blob/main/docs/mobile-api-contract.md)
  是「自己实现一个客户端」的入口文档，这个工程的协议层基本是对着它写的，也是靠它才敢说向量对得上。
  插件以 MIT 许可开源，仓库地址：https://github.com/WNLUO/dsh-mobile-plugin
- **安卓版「AI-HUB / DSH 遥控」（`com.dsh.mobile`）** —— 本项目的界面层级、功能取舍和交互习惯都仿照它，
  相当于把它的形态在鸿蒙上重画了一遍；对齐情况逐项记在 [`docs/对齐矩阵.md`](docs/对齐矩阵.md)。
- **DeepSeek Harness** —— 插件跑在它上面，本 App 说到底只是它的一个遥控端。
- 还要感谢插件作者把手记进了错误码和文档里：没有那些明确的 `code`、`required` / `granted` 字段，
  客户端这边不可能把 403 翻译成「当前档位『只读』不含『写文件』」这种能直接照做的提示。

需要说明的是：**本仓库是第三方客户端，与插件作者、与深度求索都没有隶属或背书关系**；
插件本身的问题请提到[它的仓库](https://github.com/WNLUO/dsh-mobile-plugin/issues)，客户端这边的问题提到
[本仓库](https://github.com/pyxz-x/dsh-harmony/issues)。
