# 连接线路 API 说明（/health、/connection-info）

本文记录 `entry/src/main/ets/service/ConnectionService.ets` 与展示它的
`entry/src/main/ets/pages/SettingsPage.ets`「连接线路」卡片实际使用的宿主端点、字段来源与判定规则。
字段名与宿主实现保持一致（宿主源码：`dsh-mobile-plugin/lib/routes/mobile-api.js`、
`lib/mobile/candidates.js`、`lib/mobile/relay-client.js`）。

## 0. 两条线路，两种性质

| 端点 | 需要设备凭据 | v2 信封 | 用途 |
| --- | --- | --- | --- |
| `GET /api/mobile/v1/health` | **否** | **否**（永远明文） | 探活：这条线路通不通、多快 |
| `GET /api/mobile/v1/connection-info` | 是 | 是 | 取数据：宿主自己认为有哪些可用地址 |

这个分工是刻意的：探活要能在**尚未配对、或凭据已失效**的线路上跑，否则探活本身就需要一条
能用的线路，成了循环依赖。`ConnectionService.ping()` 因此绕开 `DshClient`，直接用
`@kit.NetworkKit` 的 `http.createHttp().request()` 打 `/health`，加 4 秒超时门
（`Promise.race` + `setTimeout`）—— 局域网里挂掉的 IP 会让 connect 悬挂几十秒，
不设门整个探测就被一条死线路拖住。

## 1. `GET /health`

免鉴权、永远明文 JSON（宿主 `mobile-api.js:437`，handler 是 `(req, res)` 两参、没经过 `guarded()`）：

```json
{ "ok": true, "service": "dsh-mobile-plugin", "instanceId": "…", "apiVersion": "1" }
```

`apiVersion` 是常量 `'1'`，与 v2 **信封**版本（`v: 2`）是两个不同的东西，不要混。

客户端只用 `ok` 判定线路可用。`ConnectionService` 里的 `interface HealthInfo` 还声明了
`name` 与 `proto` 两个字段并做了类型断言，但**宿主这条端点根本不返回它们**
（`name` 在 `/status` 里，`proto` 不在任何一条上），所以永远读到 `undefined`；无害，
只是接口定义比实际回包宽。

`ConnectionService.ping(url, transport, source)` 的返回填进

```ts
export interface RouteCandidate {
  url: string; transport: string; source: string;
  ok: boolean; latencyMs: number; error: string;
}
```

判定规则（`ok` 的判定是**宽松**的：只有明确说不行才算不行）：

- 请求成功（未抛异常）且回包里 **`ok !== false`** → `ok: true`，`latencyMs` 取实测往返毫秒。
  注意这包含了「body 为空 / 不是合法 JSON」的情况——`text.length === 0` 时按 `{}` 处理，
  `obj.ok` 是 `undefined`，仍然判定为通。
- 抛异常（超时、连不上、DNS 失败等）→ `ok: false`，`error` 填异常 message（`探测超时`、
  连接被拒、证书错误等）。
- body 里 `ok === false` → `ok: false`，`error` 固定为 `宿主返回 ok=false`。

**客户端不校验响应方身份**：`HealthInfo` 里的 `name` / `instanceId` / `proto` 只被解析、没有拿
配对记录里的名字去比对。同一 Wi-Fi 下另一台也开着插件的电脑，只要地址探得通就会被算作
这条线路可用。这是当前实现的实际行为，不是疏漏被忽略——地址来自配对握手与
`/connection-info`，两者都由这台宿主给出，所以误判面很小；真要做身份核对需要把
`instanceId` 与 `HostProfile` 里的记录比一遍，属于后续增强。

## 2. `GET /connection-info`

需要设备凭据 + v2 信封，走正常的 `DshClient.get()`。字段：

```json
{
  "relayUrl": "wss://relay.example.com/t/xxxx",
  "relayUrls": ["wss://relay.example.com/t/xxxx"],
  "lanUrls": ["http://192.168.1.10:7900"],
  "lanCandidates": ["http://192.168.1.10:7900"],
  "directUrl": "http://192.168.1.10:7900",
  "ipv6Candidates": [],
  "tcpUrl": "tcp://192.168.1.10:7901"
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `relayUrl` / `relayUrls` | `string` / `array` | 中转地址；单数与数组并存，客户端只读数组 |
| `lanUrls` / `lanCandidates` | `array` | **同一个数组**（历史别名，内容一致），客户端两个都读、按 URL 去重 |
| `directUrl` | `string` | 手动指定的 LAN 地址；LAN 关闭或端口 0 时是**空串** |
| `ipv6Candidates` | `array` | IPv6 直连候选；端口 0 时为空 |
| `tcpUrl` | `string` | `tcpDirectTarget(manualTcpUrl)`。**鸿蒙版不接入**（见 §5） |

不确定项：`lanCandidates[]` 条目的内部字段由宿主 `orderCandidates` / `withManual*` 系列决定，
源码未展开，**至少含 `url`**，全集不确定。客户端只取能当字符串用的那个，不做字段假设。

## 3. 候选从哪来、按什么顺序探

`ConnectionService.probe(host)` 把三类来源合成一张候选表：

1. `host.baseUrls[]` —— 配对这个宿主时握手拿到的地址（可能多个）。
2. `host.directUrl` —— 用户在配对页手填的直连地址。
3. `host.relayUrl` —— 中转地址。

随后 `refreshInfo(client)` 再把 `/connection-info` 的 `lanUrls` / `ipv6Candidates` / `relayUrls` /
`directUrl` 合并进来，**按 URL 去重**（用列表线性查找，已存在的条目跳过）。

候选入表顺序 = `baseUrls[]` → `directUrl` → `relayUrl` →（`refreshInfo` 追加的）→
最后由 `declaredTransports(host)` 追加「声明过但客户端没实现」的通道。这个顺序同时是
展示顺序，也是「局域网优先、中转兜底」的直观排序（`baseUrls` 里通常先是局域网地址）。

探测是**一次 `Promise.all` 全并发**，不按类别分批——慢的候选不会拖住整轮，每条的耗时都留在
`latencyMs` 里。`this.candidates` 保持上面那个入表顺序，**不做重排**；`bestUrl` 单独在
结果里挑：遍历所有 `ok === true` 的候选，取 `latencyMs` 最小的一条，全都不通则 `''`。

`transportOf(url)` 由 scheme 与地址形状判定：`http://[` 开头 → `ipv6`；
既非 `https://` 也非 `http://`（即 `tcp://`、`wss://` 等）→ `relay`；其余 → `lan`。
即 `wss://` 与 `tcp://` 都归到 `relay` 名下，只是用于展示标签，不参与 bestUrl 之外的逻辑。

## 4. 什么时候探

| 触发 | 行为 |
| --- | --- |
| 打开设置页 | `aboutToAppear()` → `probeRoutes()`：`probe(host)` 全量探一次，成功后紧接 `refreshInfo(client)` 合并新地址 |
| 设置页可见期间 | `startRouteWatch()` → `connectionService.startAuto(host, client, cb)`，每 **45000 ms**（`POLL_INTERVAL_MS`）跑一次 `tick(client)`，结果经回调写回页面 |
| 应用回到前台 | `EntryAbility.onForeground()` → `connectionService.onForeground(client)`，补一次 `tick` |
| 离开设置页 | `aboutToDisappear()` → `connectionService.stop()`，清掉定时器 |
| 点标题行「重新探测」 | 再跑一次 `probeRoutes()` |

`startRouteWatch()` 只在 `appState.activeHost()` 与 `appState.api?.raw` 都有值时启动，没配对就
直接返回（不弹配对）。页面**不持有 timer**：`startAuto` 内部先 `stop()` 再 `setInterval`，
返回的停止函数和 `aboutToDisappear` 里的 `stop()` 是同一件事，定时器由服务单点管理，
这样即使页面被销毁、回调也不会往不可见的 `@State` 上写。

`refreshInfo(client)` **只探新地址**：拿 `/connection-info` 的字段与现有候选按 URL 比对，
只有出现了没见过的地址才发 `ping`；全部见过就只更新 `updatedAt`。新候选 `push` 到已有的
`candidates` 后面（不重排），但会调 `pickBest()` 重算 `best` —— 否则一条刚出现的 5ms 线路
会排在列表里、而顶上「当前最快」还写着上一轮的旧地址。`pickBest()` 是 `probe()` 与
`refreshInfo()` 共用的同一份择优逻辑，避免两条路径给出不同结论。

## 5. 鸿蒙版没接入的两条线路

插件的连接能力里有四条线路，鸿蒙版只做两条：

- **TCP 直连（`tcp://`）**：要走裸 TCP + 自定义分帧，ArkTS 侧得自己用 `@ohos.net.socket`
  写一套与宿主对齐的帧协议。当前收益（比 HTTP 直连快一点）不抵复杂度，**未接入**。
  实现方式是「如实列出来并写清原因」：`declaredTransports(host)` 检查配对记录里的
  `directUrl` 是否以 `tcp://` 开头，是就追加一条候选，`source: '客户端未实现'`、
  `ok: false`、`error: 'TCP 通道客户端暂未实现'` —— 让用户看到「这条线存在但本版没做」，
  而不是以为配对信息里少了东西。注意这条错误文案里还留着一个 `点对点通道客户端暂未实现`
  的分支，但 `declaredTransports` 目前只产出 `tcp` 一种，那个分支取不到。
- **P2P / 打洞**：宿主侧依赖桌面端的 NAT 穿透组件，手机上只能作为对端跟随，没有可独立实现的部分，
  所以既不探测也不列行。

少了这两条不影响「同一局域网 → 中转」的降级链：局域网探不通会自动落到中转，用户看到的是
卡片上 `bestUrl` 变了，而不是一个报错。

## 6. 界面怎么呈现

SettingsPage 的 `routeCard()`（SettingsPage.ets:640）只读 `connectionService.snapshot()` 的结果：

- 标题行「连接线路」右侧：探测中显示 `LoadingProgress` 转圈，空闲时显示可点的「重新探测」，
  点了调 `probeRoutes()` 再探一轮。
- 标题下一行固定文案：「按『局域网 → 直连 → IPv6 → 中转』的顺序并发探测 /health，取最快的一条。」
- 探到最快线路时加一行绿字 `当前最快：<url>`（对应 `bestRoute`，即快照的 `bestUrl`）。
- 兜底提示：一条都不通时显示 `所有线路都探测失败：确认电脑侧插件在运行、且手机与电脑在同一网络。`
- 候选为 0 且不在探测中：显示 `点右上角「重新探测」看看手机能拨通哪条线。`
- 其余情况用 `ForEach(..., (route) => route.url)` 逐行渲染 `routeRow()`：`●`/`○` 圆点标志通断，
  第一行是 URL（超长省略），第二行 `ok` 时是 `transport · 12 ms · source`，不通时是
  `transport · <error>`。**每行不加「当前」标记**，「最快」只由上面那行绿字表达。

状态字段：`@State routes: RouteCandidate[]`、`@State bestRoute: string`、`@State probing: boolean`、
`@State routeNote: string`。探测期间不清空 `routes`，避免列表闪烁；失败只写 `routeNote`，
不把旧结果抹掉。
