# DSH 遥控 · HarmonyOS

把安卓版「AI-HUB / DSH 遥控」（`com.dsh.mobile`）搬到鸿蒙的原生 ArkTS 客户端。手机扫码配对电脑上的
`dsh-mobile-plugin` 宿主，之后就能在手机上浏览会话列表、和智能体连续对话、审批工具调用、回答提问，
所有请求与推送都走 E2EE 协议 v2（端到端加密 + 签名），中途的局域网/中转服务器看不到明文。

> 目标机型/工具链：DevEco Studio，`targetSdkVersion 26.0.0`（HarmonyOS SDK），`compatibleSdkVersion 6.1.1(24)`。

---

## 1. 功能

| 页面 | 能力 |
| --- | --- |
| 首页 `pages/HomePage` | 会话列表（标题、最后发言预览、相对时间、运行中/待审批徽标、置顶、错误提示）、下拉刷新、归档切换、新建会话（填绝对路径）、搜索（`/session/search`）、长按操作面板（改名 / 分叉 / 置顶 / 归档）、左上角 **☰ 工具菜单**（工作区 / 模型与渠道 / 定时任务 / Git / 连接线路与设置） |
| 配对 `pages/PairingPage` | 扫二维码（ScanKit）或粘贴 `dshpair://` 链接、多入口自动尝试（局域网直连 → 直连地址 → 中转）、配对进度日志、失败原因归类 |
| 聊天 `pages/ChatPage` | 历史消息分页、SSE 实时流式增量、工具调用卡片、审批卡、提问卡、停止/发送（运行中自动改用 `mode=queue` 排队）、模型切换、自动滚底、断线重连与缺口重同步；右上角菜单可进 **子代理 / 该会话的定时任务 / 模型与渠道 / 工作区文件 / Git** |
| 设置 `pages/SettingsPage` | 宿主信息与凭据有效期、**连接线路探测**（局域网 / 直连 / IPv6 / 中转逐条测速并标出当前在用的一条）、连接测试、宿主切换/解绑、清除数据、关于 |
| 工作区 `pages/WorkspacesPage` | 宿主侧工作区列表与文件树、目录下新建会话、工作区级 Git 状态入口 |
| 文件 `pages/FilesPage` | 工作区文件浏览、读取预览（`path`/`refs` 走 `X-Dsh-Params` 信封，不进 URL） |
| Git `pages/GitPage` | 仓库状态 / 分支 / 改动 diff / 最近提交；提交、切换分支等写操作按权限档位提示 |
| 模型与渠道 `pages/ModelsPage` | 模型目录分组、当前模型、渠道（provider）列表与失败原因、思考档位（effort）选择、增删渠道 |
| 定时任务 `pages/SchedulesPage` | 七种触发方式（`at` 绝对时刻 / `after` 相对延时 / `every` 固定间隔 / `daily` / `weekly` / `cron` / `rrule`）、启停、改期（CAS 带 `expectedUpdatedAt`）、立即执行、删除、运行历史（最近 50 次） |
| 子代理 `pages/SubagentsPage` | 子代理树（名字、状态、进度）、`steer` 补话（宿主不支持时自动降级为 `queue`）、打断；父会话由路由参数传入 |
| 自检 `pages/SelfTestPage` | 用宿主同款测试向量逐字节校验 HKDF/GCM/HMAC/base64url/二维码解析，**不连电脑**也能证明加密层正确 |


---

## 2. 目录结构

```
entry/src/main/ets/
├── entryability/EntryAbility.ets   应用入口：注入 appContext、初始化全局状态、深色主题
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
│   ├── ApiService.ets              业务接口（会话/消息/发送/审批/提问/模型/搜索/分叉/置顶/归档…）
│   ├── ApiWorkspace.ets            工作区与文件树
│   ├── ApiFiles.ets                文件读取 / 预览 / 引用
│   ├── ApiGit.ets                  Git 状态 / diff / 提交
│   ├── ApiExtras.ets               模型与渠道目录、定时任务、子代理
│   ├── Permission.ets              权限位与档位（readonly / approve / full）：403 的 required+granted → 中文解释
│   ├── ConnectionService.ets       多线路并发探测与排序（局域网 → 直连 → IPv6 → 中转），45s 自动复探
│   └── Scanner.ets                 ScanKit 扫码
├── model/                          Host / Session（含 Parse 容错取值工具）
├── store/HostStore.ets             preferences 持久化（宿主列表 + 当前宿主）
└── common/                         Theme（暗色设计令牌）/ Logger / AppState（全局单例）
```

`docs/` 下是移植时用到的资料：`mobile-api-contract.md`（协议契约）、`host-api-shapes.md`（宿主逐字段响应手册）、
`e2ee-vectors.json`（测试向量，与 `resources/rawfile/` 里的是同一份）、**`对齐矩阵.md`（插件 README 里每一项能力
在鸿蒙这边的状态、落点与缺口，附已知宿主缺陷）**、`验证记录.md`（三轮验证的原始输出与结论）、
以及四个页面级端点手册：`api-workspace.md`、`api-files.md`、`api-git.md`、`api-connection.md`
（每个文件记录该页真正用到的端点、入参出参、权限位与错误码，字段名与宿主源码对齐）。

---

## 3. 协议 v2 速查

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

## 4. 编译 / 运行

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
配置签名（自动签名即可）。电脑侧不需要额外设置：打开 DSH 遥控配对二维码，手机「扫码配对」即可；
同一 Wi-Fi 时优先局域网直连，否则走中转。

---

## 5. 验证方式

三层验证，结论见 [`docs/验证记录.md`](docs/验证记录.md)：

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

---

## 6. 与安卓版的差异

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

---

## 7. 已知限制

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