# dsh-mobile-plugin 宿主 HTTP API 线格式手册（Host API Shapes）

> 目的：给第三方 HarmonyOS / ArkTS 客户端提供**逐字段**的线格式说明。
> 全部内容读自本机安装的插件源码（只读）：
>
> - `C:\Users\26271\.dsh\profiles\web\node_modules\dsh-mobile-plugin\lib\routes\mobile-api.js`（路由表、`guarded()` 接线、`/health`、`/status`、`/connection-info`）
> - `lib\mobile\`（`sessions.js`、`session-snapshot.js`、`session-send.js`、`stream.js`、`events.js`、`approvals.js`、`questions.js`、`session-models.js`、`session-new.js`、`session-preview.js`、`workspaces.js`、`pairing.js`、`references.js`、`skills.js`、`guarded.js`、`auth.js`、`envelope.js`）
> - `lib\shared\`（`e2ee.js`、`e2ee-request.js`、`e2ee-plain.js`、`sse-write.js`、`http-util.js`、`list-revision.js`）
>
> 加密原语（HKDF/签名/canonical string）的细节在 `docs/mobile-api-contract.md`，本文只做**线格式**层面的确认与补充，并在冲突处以源码为准。
> 凡是源码里无法判定的，明确写「不确定」并说明代码实际做了什么。

---

## 0. 端点速查表

| # | 方法与路径（前缀 `/api/mobile/v1`） | 需要 token | v2 信封 | 响应外层元数据（list shape） |
|---|---|---|---|---|
| 1 | `GET /health` | 否 | **否**（永远明文） | 否 |
| 2 | `GET /status` | 是 | 是 | 否 |
| 2b | `GET /connection-info` | 是 | 是 | 否 |
| 3 | `GET /sessions` | 是 | 是 | **是**（`ok/revision/generatedAt` 在外，其余在内） |
| 4 | `GET /session` | 是 | 是 | 否（整体封包） |
| 5 | `GET /session/messages` | 是 | 是 | 否（整体封包） |
| 6 | `POST /session/send` | 是 | 是 | 否 |
| 7 | `GET /session/stream` | 是 | **逐帧**，不是单个信封 | 否 |
| 8 | `POST /session/stop` `/session/read` `/session/rename` `/session/new` `/session/fork` | 是 | 是 | 否 |
| 9 | `GET /session/models`、`POST /session/select-model` | 是 | 是 | 否 |
| 10 | `POST /approval/respond`、`POST /question/respond` | 是 | 是 | 否 |
| 11 | `GET /workspaces` | 是 | 是 | **是** |
| 12 | `POST /pair` | 否（用 ticket） | 特殊：`pairKey` 分支 | 否 |
| 13 | `GET /events/stream` | 是 | **逐帧** | 否 |
| 14 | `GET /commands`、`GET /file-references`、`GET /session-references`、`GET /skills` | 是 | 是 | 否 |

「列表外层元数据」= `{ ok, revision, generatedAt, env }`，详见 §3.2。

---

## 1. 公共约定

### 1.1 基地址与版本

- 全部路由挂在 `/api/mobile/v1/` 之下（`lib/routes/mobile-api.js` 的 `registerRoute` 与 `anonymousRoute` 保证宿主不要求桌面会话）。
- `/health` 里的 `apiVersion` 是常量 `API_VERSION = '1'`，与 v2 **信封**版本（`v: 2`）是两个不同的东西，不要混。
- 服务端连接信息由 `/status`、`/connection-info` 给出（本机 LAN 端口、relay 地址、IPv6/TCP 候选）。

### 1.2 鉴权（`lib/mobile/auth.js`）

凭据呈现顺序（先命中先生效）：

1. 请求头 `X-Dsh-Device-Credential: <credential>`（**任意非空 trimmed 字符串**，源码不强制 `dshc_` 前缀）；
2. `Authorization: Bearer <credential>`。

判定：对呈现的整串做 SHA-256，在凭据表里按「当前 + 上一个」`instanceId` 查记录：

- 查到且 `revokedAt` 非空 → `revoked`
- 查到且 `expiresAt <= Date.now()` → `expired`
- 查到且有效 → `credentials.renew(record)`（滑动续期：剩余不足一半才续）
- **查不到**才回退旧的无状态 HMAC token `<instanceId>.<exp>.<hmac(lanSecret)>`（`sharedToken.verifyLanToken`）

设计意图（源码注释）：一旦命中记录就绝不回退 HMAC，否则吊销永远不生效。

### 1.3 错误形状（明文，永远不封包）

```json
{ "ok": false, "error": { "code": "bad-request", "message": "缺少 sessionId" } }
```

- 401 / 403 / 503 的信封**一定不封包**（`sealResponse` 明确跳过这三种状态码），客户端必须先明文解析再看 `code`。
- 401 的 `code` 三选一：`device-revoked`、`device-expired`、`unauthorized`（消息 `'缺少或无效的移动 token'`）。
- 403：`permission-unclassified` 或 `permission-denied`（额外带 `required`、`granted`）。
- handler 抛未捕获异常 → 500 `{"ok":false,"error":{"code":"internal","message":"<error.message>"}}`，这条同样落在封包范围之外（明文）。

### 1.4 编码总表（**每个字段用什么编码，别猜**）

| 位置 | 字段 | 编码 |
|---|---|---|
| 请求头 | `X-Dsh-Key-Id` | 不透明 ASCII（凭据里的 `deviceId` 原样） |
| 请求头 | `X-Dsh-Ts` | 十进制毫秒时间戳字符串 |
| 请求头 | `X-Dsh-Nonce` | 不透明 ASCII 串（客户端生成；在 AAD 里**按文本原样**参与，不是 base64 解码后参与） |
| 请求头 | `X-Dsh-Sig` | **base64url**（HMAC-SHA256 的 32 字节） |
| 请求头 | `X-Dsh-Params` | **标准 base64**（解出 AES-GCM 密封块） |
| 请求体 | `{"v":2,"c":"..."}` 的 `c` | **标准 base64**（`nonce(12) || ciphertext || tag(16)` 整块） |
| 响应体 | `{"v":2,"z":"g","n":"...","c":"..."}` 的 `n` | **base64url**（12 字节 nonce） |
| 响应体 | 同上 `c` | **标准 base64**（`ciphertext || tag`，**不含** nonce） |
| 响应体 | `z` | 字面量 `"g"`（gzip），其它值都是错误 |
| SSE `data:` | 帧 JSON 的 `n` / `c` | 同上：`n` base64url、`c` 标准 base64 |
| 凭据库 | `record.deviceKey` | 存储为 **base64url**（`Buffer.from(record.deviceKey,'base64url')`） |
| 签名 | `canonicalString` 里的 body 摘要 | **小写 hex**（64 字符），不是 base64 |
| 消息里的图片 | `block.data` | **标准 base64**（无 `data:` 前缀） |
| 查询参数里的 base64url | `unb64url` | 校验 `/^[A-Za-z0-9_-]*={0,2}$/` |
| 查询参数里的 base64 | `unb64` | 校验 `/^[A-Za-z0-9+/]*={0,2}$/` |

> 一句话记忆：**签名头部用 base64url，请求体与响应体用标准 base64，响应的 nonce 用 base64url，AAD 里的时间戳/nonce 是纯文本。**

### 1.5 明文路由 vs 封包路由

- `/health`：**永远明文**，handler 签名都是 `(req, res)` 两参，根本没经过 `guarded()`。
- `/pair`：不套 `guarded()`，但内部有分支：请求里带 `pairKey` 时返回 **pair 封包**（见 §12），否则明文 `payload`。
- 其余所有 `/api/mobile/v1/*`：都套 `guarded()`。但「套了 guarded」≠「响应一定封包」——**只有请求带 `X-Dsh-Proto: 2` 才走信封**，否则与旧版明文逐字节一致（兼容旧 App）。

---

## 2. `guarded()` 管线（`lib/mobile/guarded.js`）

固定顺序，任一步失败即返回、不进入下一步：

```
鉴权 → 权限 → e2ee-required 探针 → 读原始 body → 验签 → 时钟窗口 → 重放检查 → 解密 → handler → 封响应
```

关键行为：

1. **`e2ee-required`**：凭据记录里有 `deviceKey`（即这枚凭据是 v2 时代的），但请求**没带** `X-Dsh-Proto` → 400

   ```json
   { "ok": false, "error": { "code": "e2ee-required", "message": "这条会话是加密的，请用信封重发" } }
   ```

   这条也是「中转/代理把自定义头剥掉了」的探针——出现它就意味着头没送达宿主。

2. **body 读取上限**：普通 JSON 是 `JSON_MAX_BODY = Math.ceil(256*1024*4/3)`（≈341 KB，按 base64 膨胀算），超限 → 413 `e2ee-bad-envelope`（message `'请求体过大'`）；`/session/send` 单独放宽到 `SEND_MAX_BODY = Math.ceil(8*1024*1024*4/3)`。
3. **解密结果**写回 `req.body`，同时把 `{keys, req:{ts,nonce}}` 挂到 `req.__dshE2ee`，SSE/分片上传之后靠它封帧。
4. **响应封装**：monkey-patch `res.writeHead`（记 status）与 `res.end`（截获 JSON 文本 → `JSON.parse` → `sealResponse` → 写回 `JSON.stringify(sealed)`）。JSON.parse 失败（非 JSON 响应，例如 SSE 结束时 `res.end()` 空体）就原样透传。
5. 因为封装发生在 `sendJson` 的 `writeHead` 之后，**协议 v2 的响应不可能在这一层再 gzip**（源码注释明确说明：先压缩会让守卫拿到二进制、`JSON.parse` 失败、退化成「不加密直接写出」，结果是最大的那批响应反而明文）。压缩改由 `z` 字段在信封内完成（§3.4）。

---

## 3. v2 信封

### 3.1 请求

请求头（`lib/shared/e2ee-request.js`）：

| 头 | 必需 | 说明 |
|---|---|---|
| `X-Dsh-Proto` | 是（走 v2 时） | 必须 `2`，trim 后严格相等 |
| `X-Dsh-Key-Id` | 是 | 缺失 → 400 `e2ee-bad-envelope`，extra `{reason:"missing x-dsh-key-id"}` |
| `X-Dsh-Ts` | 是 | 毫秒；与服务器差 > **300000 ms** → 400 `e2ee-clock-skew`，extra `{serverTime:<ms>}` |
| `X-Dsh-Nonce` | 是 | 客户端生成的随机串；**非 GET** 同一 keyId 重复 nonce → 409 `e2ee-replay` |
| `X-Dsh-Sig` | 是 | base64url；缺任一 → 400 `e2ee-bad-envelope` `{reason:"missing signature parts"}`；不符 → 400 `e2ee-bad-signature` |
| `X-Dsh-Params` | 否 | 标准 base64 的私密查询参数密封块（§3.3） |
| `X-Dsh-Accept-Enc` | 否 | 含独立单词 `g` 则允许响应在信封内 gzip（§3.4） |
| `X-Dsh-Wire` | 否 | `bin` = 二进制分片上传旁路；此时还需 `X-Dsh-Upload-Id`、`X-Dsh-Upload-Offset` |
| `X-Dsh-Device-Credential` / `Authorization` | 是 | 见 §1.2 |

签名串（`canonicalString`）：

```
v2\n<METHOD>\n<signedPath>\n<signedQuery>\n<ts>\n<nonce>\n<HEX(sha256(bodyBytes))>
```

- `signedPath`：`req.url` 去掉 query 后，**从第一次出现的 `/api/mobile/v1/` 开始截取**（中转前缀被剥掉）；找不到则回退整条 pathname。
- `signedQuery`：从第一个 `?` 到结尾，**原样、不排序、包含 `?`**；无查询串时为空串。
- `bodyBytes`：请求体原始字节。**GET/HEAD 无 body 时是空字节串**，其 SHA-256 十六进制恒为
  `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`。
- `X-Dsh-Params` 解密后被追加进 `req.url` 的查询串，**但签名仍然用原始 URL 里的 query**（追加发生在验签之后）。

请求体（有 body 的方法）：

```json
{ "v": 2, "c": "<标准 base64：nonce(12)||ciphertext||tag(16)>" }
```

- `v` 用 `Number(envelope.v)` 比较，`"2"` 与 `2` 都接受；`c` 必须是字符串。
- 解析失败/`v` 不对 → 400 `e2ee-bad-envelope`；解密失败 → 400 `e2ee-decrypt-failed`；内层明文不是 JSON → 400 `e2ee-bad-envelope`。
- 内层明文就是本文各处写的「请求 JSON body」。
- `X-Dsh-Wire: bin` 分支：原始字节本身就是密封块，AAD 用 `binChunkAad(method, path, uploadId, offset)` = `v2|up|<METHOD>|<path>|<uploadId>|<offset>`；解出的明文进 `req.rawBody`，`req.body` 为 `undefined`。

### 3.2 响应

**普通响应**（非列表）：整个 payload 被密封，外面只有信封字段：

```json
{ "v": 2, "n": "<base64url 12B nonce>", "c": "<base64 ct||tag>" }
```

（`z` 仅当客户端声明 `X-Dsh-Accept-Enc` 且压缩有收益时出现。）

**列表响应**（`lib/shared/e2ee-request.js` §8.5 的特例）——当 payload 同时满足「`ok === true`」+「`revision` 是字符串」+「`generatedAt` 是有限数」时，外层元数据留在明文，其余进信封：

```json
{
  "ok": true,
  "revision": "3f9a1c2b7d4e5f60",
  "generatedAt": 1730000000000,
  "env": { "v": 2, "n": "...", "c": "..." }
}
```

`env` 内层明文 = 原 payload **去掉** `ok`、`revision`、`generatedAt` 之后的其余字段（例如 `{items, hasMore, emptyConfirmed}`；短路时 `{unchanged:true}`）。

**只有 `GET /sessions` 与 `GET /workspaces` 走这个形状**。其余 GET（`/status`、`/session`、`/session/messages`、`/commands`…）都是整体封包。

AAD（响应绑定到**请求**的时间戳与 nonce）：

```
v2|down|<METHOD>|<signedPath>|<request.ts>|<request.nonce>
```

即：同一枚 `down` 密钥、同一个 `(ts, nonce)` 对应一份响应；服务器会对该路径上的响应复用同一 `(ts,nonce)`，客户端解密时用**自己发出的那个请求的 ts/nonce**。

不封包的响应状态：**401、403、503**。

### 3.3 `X-Dsh-Params`（私密查询参数）

- 起因：URL 会经过中转镜像、会进日志，但有些查询参数本身敏感。
- 载体：请求头 `X-Dsh-Params: base64(seal(up, JSON, paramsAad(ts, nonce)))`，AAD = `v2|params|<ts>|<nonce>`。
- 只接受三个键：`path`、`query`、`refs`（`PRIVATE_QUERY_KEYS = ['path','query','refs']`）。
  - `sessionId`、`limit`、`offset`、`beforeSeq`、`afterSeq`、`rev`、`fresh`、`archived` **不能**搬进这里——中转镜像要用它们。
- 解密后，每个白名单键以 `encodeURIComponent(value)` 追加到**已有**查询串之后，原有顺序不变。

```json
// X-Dsh-Params 的明文
{ "path": "G:\\work\\secret-project", "query": "token=abc" }
```

解密失败 → 400 `e2ee-decrypt-failed`。

### 3.4 `z` 与压缩（`lib/shared/e2ee-plain.js`）

- 客户端头：`X-Dsh-Accept-Enc: g`（正则 `/\bg\b/` 测试整个头值，因此 `g`、`gzip`、`g, identity` 都算）。
- 服务端：明文长度 `< 1024` 字节（`PLAIN_GZIP_MIN_BYTES`）直接不压；`zlib.gzipSync` 后若没有变小也不压。
- 唯一合法值：`z: "g"` ↔ **gzip**（zlib gzip，不是 raw deflate，不是 brotli）。
- 解压顺序：**先解密 → 再看 `z` → `gunzipSync` → JSON.parse**。`z` 为 `undefined`/`null`/`""` 视为无压缩；其它值 = 协议错误（源码抛 `unknown plain compression: <z>`）。

```json
// 压缩的普通响应（客户端做了 X-Dsh-Accept-Enc: g）
{ "v": 2, "z": "g", "n": "<base64url>", "c": "<base64 of gzip(ct||tag)>" }
```

> 与 HTTP 层的 `content-encoding: gzip` 是**两套机制**：明文路由（`/health`、`/pair` 的明文分支）用 HTTP 头部压缩（`JSON_GZIP_MIN_BYTES = 1024`，要求 `Accept-Encoding: gzip`）；封包路由用信封里的 `z`。别混。

### 3.5 AAD 常量表（`lib/shared/e2ee.js`）

| 用途 | 字符串 |
|---|---|
| 配对 | `pair|v2|<instanceId>` |
| 请求体 | `v2|up|<METHOD>|<path>` |
| 普通响应 | `v2|down|<METHOD>|<path>|<ts>|<nonce>` |
| SSE 每帧 | `v2|down|sse|<path>|<ts>|<nonce>|<seq>` |
| 文件下载帧 | `v2|down|file|<path>|<nonce>|<seq>` |
| 私密参数 | `v2|params|<ts>|<nonce>` |
| 二进制分片上传 | `v2|up|<METHOD>|<path>|<uploadId>|<offset>` |

密钥派生（`deriveSessionKeys(deviceKey)`）：`up = HKDF-SHA256(deviceKey, salt="", info="dsh-v2|up")`，`down` 用 `dsh-v2|down`，`sig` 用 `dsh-v2|sig`，各 32 字节。

---

## 4. 逐端点形状

### 4.1 `GET /health`

- 鉴权：**无**。信封：**无**（永远明文 JSON）。
- query：无。
- 响应 200：

```json
{
  "ok": true,
  "service": "dsh-mobile-plugin",
  "instanceId": "6c1a...e9",
  "apiVersion": "1"
}
```

- 错误：无（handler 是两参 `(req,res)`，不经过 `guarded()`，所以不会出现 401/403）。

用途：探测「这个地址上跑的是不是 dsh-mobile-plugin」以及拿 `instanceId` 做配对校验。

---

### 4.2 `GET /status`

- 鉴权：要 token。信封：普通（整体封包）。
- query：无。
- 响应 200（字段顺序即源码顺序）：

```json
{
  "ok": true,
  "apiVersion": "1",
  "instanceId": "6c1a...e9",
  "name": "我的工作站",
  "remoteEnabled": true,
  "relayUrl": "wss://relay.example.com/t/xxxx",
  "relayUrls": ["wss://relay.example.com/t/xxxx"],
  "control": { "url": "https://...", "token": "..." },
  "hostPlatform": "win32",
  "hostVersion": "0.2.0",
  "p2p": { "enabled": true },
  "cloudflare": null,
  "customRoutes": ["my-route"],
  "capabilities": { "...": "..." },
  "teamAvailable": true,
  "subagentCapabilities": { "...": "..." },
  "forgeCapabilities": { "...": "..." },
  "credential": { "deviceId": "...", "expiresAt": 1730000000000, "remainingMs": 86400000, "renewed": false }
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `ok` | `true` | 恒定 |
| `apiVersion` | `"1"` | 常量 |
| `instanceId` | `string \| null` | 宿主实例标识 |
| `name` | `string \| null` | 宿主显示名 |
| `remoteEnabled` | `boolean` | `Boolean(state.enabled)` |
| `relayUrl` | `string \| null` | 远程开关关闭或隧道未 connected 时为 `null` |
| `relayUrls` | `string[]` | 多地址回退 |
| `control` | `object \| null` | 控制面地址（`getControl()`） |
| `hostMetadata()` | 展开 | 宿主平台/版本等，字段由宿主决定（不确定其全量字段） |
| `p2p` | `object \| null` | `p2p.status()` |
| `cloudflare` | `object \| null` | `deps.cloudflare.status()` |
| `customRoutes` | `string[]` | `providerLinesOf(state)` |
| `capabilities` | `object` | `readCapabilityReport()`（不确定内部字段全集） |
| `teamAvailable` | `boolean` | 是否可开 Agent Teams |
| `subagentCapabilities` | `object` | 子代理能力 |
| `forgeCapabilities` | `object` | git forge 能力 |
| `credential` | `object` | 本设备凭据时效（`deviceId`、`expiresAt`、`remainingMs`、`renewed`；精确字段名不确定，取自 `credentialTimingFor`） |

用途：30 秒心跳。**客户端必须用 `relayUrl` 的变化自愈连接**（中转地址变更后旧地址失效）。

---

### 4.3 `GET /connection-info`

- 鉴权：要 token。信封：普通。
- 响应 200：

```json
{
  "ok": true,
  "instanceId": "6c1a...e9",
  "name": "我的工作站",
  "relayUrl": "wss://relay.example.com/t/xxxx",
  "relayUrls": ["wss://relay.example.com/t/xxxx"],
  "lanUrls": ["http://192.168.1.10:7900"],
  "lanCandidates": [{ "url": "http://192.168.1.10:7900", "source": "lan" }],
  "directUrl": "http://192.168.1.10:7900",
  "cloudflareUrl": "https://xxxx.trycloudflare.com",
  "ipv6Candidates": [],
  "tcpUrl": "tcp://192.168.1.10:7901",
  "updatedAt": 1730000000000,
  "lastSeen": 1730000000000
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `lanUrls` / `lanCandidates` | `array` | **同一个数组**（历史别名，内容一致） |
| `directUrl` | `string` | 手动 LAN 地址优先；LAN 关闭或端口 0 时为空串 |
| `cloudflareUrl` | `string` | 恒有键，无则空串 |
| `ipv6Candidates` | `array` | 端口 0 时为空 |
| `tcpUrl` | `string` | `tcpDirectTarget(manualTcpUrl)` |
| `updatedAt` / `lastSeen` | `number` | 同一份 sidecar 快照时间 |

> `lanCandidates` 条目的内部字段（`url`、`source` 等）由 `orderCandidates`/`withManual*` 系列决定，源码里未在本文件展开——**不确定**其全集，至少含 `url`。

---

### 4.4 `GET /sessions`

- 鉴权：要 token。信封：**列表外层元数据形状**（§3.2）。
- query：

| 参数 | 必需 | 类型/取值 | 说明 |
|---|---|---|---|
| `archived` | 否 | `"1"` | 只返回归档会话（默认返回非归档） |
| `offset` | 否 | 整数 | **仅** `archived=1` 且给了 `offset` 或 `limit` 时才分页，默认 0 |
| `limit` | 否 | 整数 | 同上；默认 50，夹到 **1..200** |
| `fresh` | 否 | `"1"` | 绕过 10 秒列表缓存（`SESSION_LIST_CACHE_MS=10000`） |
| `rev` | 否 | 字符串 | 条件刷新：与当前 `revision` 相同则回短路体 |

- 解封后响应：

```json
{
  "ok": true,
  "revision": "9a1f0c3d5b7e2468",
  "generatedAt": 1730000000000,
  "env": { "v": 2, "n": "...", "c": "..." }
}
```

`env` 内层：

```json
{
  "items": [
    {
      "sessionId": "s_7f3a1c",
      "title": "重构 relay 心跳",
      "running": true,
      "pendingInteraction": "approval",
      "completed": false,
      "lastTurnError": { "code": "rate-limited", "message": "上游限流" },
      "lastTurn": { "state": "error", "at": 1730000000000 },
      "blank": false,
      "cwd": "G:\\DevEcoStudioProjects\\dsh_remote",
      "agentPreset": "default",
      "pinned": true,
      "scheduled": true,
      "updatedAt": 1730000000123,
      "lastMessage": { "role": "assistant", "text": "我把心跳改成了…", "at": 1730000000000 },
      "origin": "subagent",
      "parentSessionId": "s_111111"
    }
  ],
  "hasMore": false,
  "emptyConfirmed": false
}
```

**会话行字段表（精确、含出现条件）**

| 字段 | 类型 | 恒有 | 说明 |
|---|---|---|---|
| `sessionId` | `string` | 是 | 会话 id |
| `title` | `string` | 是 | `listTitle(s)` |
| `running` | `boolean` | 是 | `!!s.running`；子代理仍在跑时会被提升为 `true` |
| `pendingInteraction` | `string` | 否 | 有挂起交互时才出现（如审批/提问） |
| `completed` | `boolean` | 是 | 本轮是否已完成 |
| `lastTurnError` | `object` | 否 | 仅最近一轮失败时出现 |
| `lastTurn` | `object` | 否 | 与设备无关的「最近一轮」事实 |
| `blank` | `boolean` | 是 | 空会话（还没有内容） |
| `cwd` | `string \| null` | 是 | 工作目录 |
| `agentPreset` | `string` | 否 | 仅非空字符串时出现 |
| `pinned` | `true` | 否 | **只在真置顶时出现**（来源 `workspace.list` 的 `pinnedSessionIds`） |
| `scheduled` | `true` | 否 | 只在有活跃自动化任务时出现 |
| `updatedAt` | `number` | 是 | `s.updatedAt || 0` |
| `lastMessage` | `object \| null` | 是 | `{role, text(≤200 字), at}`；非预览子集恒 `null` |
| `origin` | `"subagent"` | 否 | 仅子代理会话 |
| `parentSessionId` | `string` | 否 | 子代理会话的父会话 |

**注意：`GET /sessions` 的会话行里没有 `model`、没有 `unread`、没有 `archived`、也没有 `preview` 包装对象**——源码里这些字段不存在（归档通过 `archived=1` 过滤，未读数由客户端自己算，模型信息在 `/session/models` 与消息的 `actualModel` 里）。若客户端需要 model，必须另外取。

- 预览规则：只对**前 20 条**（`SESSIONS_PREVIEW_LIMIT=20`，running 优先、再按 `updatedAt` 降序）补 `lastMessage`；分页时只在本页内补；运行中会话的预览重读有 3 秒节流（`RUNNING_PREVIEW_MIN_INTERVAL_MS=3000`）。
- `revision`：`listRevision(items)` = `sha1(JSON.stringify(items)).slice(0,16)`（`lib/shared/list-revision.js`）。
- 条件刷新短路体（`rev` 命中）：

```json
{ "ok": true, "unchanged": true, "revision": "9a1f0c3d5b7e2468", "generatedAt": 1730000000000 }
```

（同样带外层元数据，所以是 `{ok, revision, generatedAt, env:{...{unchanged:true}}}`。）

- 错误：
  - 400 `{ok:false,error:{code:"...",message:"..."}}`（宿主 `sessions.list` 回错误时透传）
  - **500** `{ok:false,error:{code:"host-session-list-degraded",message:"宿主会话列表形状异常：响应里没有 items 数组"}}`（刻意用 500，让中转改发旧副本）

---

### 4.5 `GET /session`

- query：`sessionId`（必需）。
- 信封：普通（整体封包，**没有** `revision`/`generatedAt`，所以没有外层元数据）。
- 响应 200：

```json
{
  "ok": true,
  "session": {
    "sessionId": "s_7f3a1c",
    "cwd": "G:\\DevEcoStudioProjects\\dsh_remote",
    "title": "重构 relay 心跳",
    "blank": false,
    "agentPreset": "default",
    "lastSeq": 812,
    "lastMessage": { "role": "assistant", "text": "我把心跳改成了 15s…", "at": 1730000000000 }
  }
}
```

| 字段 | 类型 | 恒有 | 说明 |
|---|---|---|---|
| `sessionId` | `string` | 是 | |
| `cwd` | `string` | 是 | |
| `title` | `string` | 是 | 取自 `sessions.list` 摘要（30 条历史窗口可能切掉标题事件，所以不取 history） |
| `blank` | `boolean` | 是 | |
| `agentPreset` | `string` | 否 | 仅非空时出现 |
| `lastSeq` | `number` | 是 | 最后一条事件的 `seq`，无则 `0`（用于对齐 `/session/stream` 的 `lastSeq`） |
| `lastMessage` | `object \| null` | 是 | `{role, text(≤200), at}` |

- 错误：400 `{ok:false,error:{code:"bad-request",message:"缺少 sessionId"}}`。

---

### 4.6 `GET /session/messages`

- query：

| 参数 | 必需 | 类型 | 说明 |
|---|---|---|---|
| `sessionId` | 是 | string | 缺 → 400 `bad-request` `'缺少 sessionId'` |
| `limit` | 否 | 整数 | 默认 50（`MESSAGES_DEFAULT_LIMIT`），上限 200 |
| `beforeSeq` | 否 | 整数串 `/^\d+$/` | 向上翻页；非法值忽略 |
| `afterSeq` | 否 | 整数串 | 增量拉取（`seq > afterSeq`） |
| `thin` | 否 | `"1"` | 入口按轮裁剪（仅当既无 `beforeSeq` 也无 `afterSeq` 时生效） |
| `parentSessionId` | 否 | string | 子代理会话地址；必须与 `mode` 同时给 |
| `mode` | 否 | `"one-shot"` \| `"continuable"` | 子代理历史模式 |

- 响应 200（整体封包）：

```json
{
  "ok": true,
  "items": [],
  "hasMore": false,
  "lastSeq": 812,
  "oldestSeq": 640,
  "resyncRequired": false,
  "toolResults": [{ "callId": "call_1", "state": "ok" }]
}
```

| 字段 | 恒有 | 说明 |
|---|---|---|
| `items` | 是 | 消息条目数组，见下 |
| `hasMore` | 是 | 还有更早/更新的页 |
| `lastSeq` | 是 | 本批最后一条的 seq |
| `oldestSeq` | 否 | 分页时给出，`afterSeq` 模式下用于判断缺口 |
| `resyncRequired` | 否 | `afterSeq` 模式下 `hasMore && oldestSeq > afterSeq` → 客户端必须整份重拉 |
| `toolResults` | 否 | `[{callId, state}]`；bodies 模式下另有 `output?`、`images?` |

- 错误码映射（`historyHttpStatus`）：`bad-request`→400，`session-not-found`/`subagent-not-found`→404，`subagent-unauthorized`→403，`host-unavailable`→503，其它→**502**。

#### 4.6.1 消息条目形状

按 `seq` 升序混排两种东西：**普通消息**与**结构行**。

普通消息：

```json
{
  "id": "msg_42",
  "role": "user",
  "text": "帮我把心跳改成 15 秒",
  "blocks": [
    { "type": "text", "text": "帮我把心跳改成 15 秒" }
  ],
  "images": [
    { "type": "image", "mediaType": "image/png", "width": 800, "height": 600, "bytes": 12345, "attachmentId": "att_9" }
  ],
  "unavailableImages": [{ "reason": "expired" }],
  "clientMessageId": "c_abc",
  "seq": 101,
  "time": 1730000000000,
  "turn": 3,
  "presentedFiles": [{ "path": "docs/host-api-shapes.md" }],
  "timing": { "runMs": 1200, "ttftMs": 300, "decodeMs": 900, "outputTokens": 42 },
  "usage": { "uncachedInputTokens": 100, "outputTokens": 42, "cacheReadTokens": 8000, "cacheWriteTokens": 0 },
  "turnProcess": {
    "count": 2,
    "steps": [
      { "kind": "think", "index": 0, "summary": "读代码" },
      { "kind": "tool", "callId": "call_1", "name": "ops_grep", "summary": "grep heartbeat", "state": "ok" }
    ]
  },
  "turnLifecycle": { "turn": 3, "seq": 99, "startSeq": 95, "state": "running", "startedAt": 1730000000000 },
  "actualModel": { "provider": "deepseek", "model": "deepseek-v4.1" },
  "modelTrail": [{ "provider": "deepseek", "model": "deepseek-v4.1", "reasoningEffort": "high" }],
  "producedFiles": ["docs/host-api-shapes.md"],
  "fileChanges": [{ "path": "lib/mobile/stream.js", "added": 12, "removed": 3 }],
  "changesTruncated": false
}
```

| 字段 | 类型 | 恒有 | 说明 |
|---|---|---|---|
| `id` | `string` | 是 | `String(msg.id)` |
| `role` | `"user"` \| `"assistant"` | 是 | 只有这两种 |
| `text` | `string` | 是 | user：`userVisibleText(blocks)`（**剥掉以 `\u2063` 开头的照片说明行**）；assistant：text 块以 `\n` 连接 |
| `blocks` | `array` | 是 | 见 4.6.2 |
| `images` | `array` | 否 | 仅当有图片 |
| `unavailableImages` | `array` | 否 | 图片已过期/不可读 |
| `clientMessageId` | `string` | 否 | 客户端幂等 id（用户消息） |
| `seq` | `number` | 是 | 排序关键 |
| `time` | `number` | 是 | 毫秒时间戳 |
| `turn` | `number` | 否 | 所属轮次 |
| `presentedFiles` | `array` | 否 | 交付声明文件 |
| `timing` | `object` | 否 | 仅 assistant：`{runMs?, ttftMs?, decodeMs?, outputTokens?}` |
| `usage` | `object` | 否 | 仅 assistant 且非全 0：`{uncachedInputTokens, outputTokens, cacheReadTokens, cacheWriteTokens}` |
| `turnProcess` | `object` | 否 | 挂在**开启该轮的那条 user 消息**上 |
| `turnLifecycle` | `object` | 否 | `{turn, seq, startSeq, state, startedAt?, endedAt?}`，`state ∈ running|completed|aborted|error|max-tokens` |
| `actualModel` / `modelTrail` / `producedFiles` / `fileChanges` / `changesTruncated` | - | 否 | 轮事实（`turnFactsSnapshot`） |

`turnProcess.steps` 项两种：

```json
{ "kind": "think", "seq": 88, "index": 0, "summary": "先看心跳常量" }
{ "kind": "tool", "callId": "call_1", "name": "ops_grep", "summary": "grep HEARTBEAT_MS", "state": "ok", "seq": 89, "resultSeq": 92 }
```

（`ask_user_question` 不进步骤；`state` 取值同工具块。）

#### 4.6.2 blocks 结构

只有三类，全部由 `parseBlocks` 产出：

```json
{ "type": "text", "text": "…" }
{ "type": "tool-call", "callId": "call_1", "name": "ops_grep", "argsRaw": "{\"pattern\":\"x\"}", "phase": "call", "state": "ok", "output": "…", "images": [] }
{ "type": "image", "mediaType": "image/png", "name": "shot.png", "width": 800, "height": 600, "bytes": 12345, "mediaIds": ["m1"], "attachmentId": "att_9" }
```

- `image` 块：有 `attachmentId` 时**只带引用不带 data**；否则内联 `data`（标准 base64，无前缀）。
- `tool-call.state` ∈ `running` | `ok` | `error` | `stopped`
  - 无结果 → `running`
  - `code ∈ {interrupted, ABORTED, ABORTED_BEFORE_DISPATCH}` → `stopped`
  - `isError` 或存在 `code` → `error`
  - 其它 → `ok`
- **推理（reasoning）块不下发给手机**（`cutAssistantBlock` 丢弃）；工具参数/结果正文在 thin/直播路径也会被裁剪。未知块退化为 `{type:"text", text:"[未支持的内容块]\n<JSON>"}`。

#### 4.6.3 结构行（与消息同数组、按 seq 混排）

```json
{ "id": "cmp_1", "kind": "compaction", "state": "done", "summary": "…", "shadowedItemCount": 40, "shadowedTokenCount": 12000, "seq": 77, "time": 1730000000000, "turn": 2, "text": "" }
{ "id": "cmd_1", "kind": "command", "name": "/compact", "status": "done", "seq": 76, "time": 1730000000000, "resultKind": "success", "text": "" }
{ "id": "turn-3", "kind": "turn-error", "message": "上游限流", "code": "rate-limited", "seq": 110, "time": 1730000000000 }
{ "id": "turn-3", "kind": "max-tokens", "seq": 111, "time": 1730000000000 }
{ "id": "turn-3", "kind": "turn-aborted", "seq": 112, "time": 1730000000000 }
{ "id": "question-reply-call_9", "kind": "question-reply", "text": "", "questionReply": { "callId": "call_9", "questions": [], "answers": [] }, "seq": 113, "time": 1730000000000 }
```

- `compaction`：`{id, kind:"compaction", state:"running"|"done"|"failed", summary|null, shadowedItemCount, shadowedTokenCount, seq, time, turn?, compactionCommandId?, compactionTitle?, compactionFallbackSummary?, error?, text:""}`。**`text` 恒为空串**（客户端判空不要崩）。
- `command`：`{id, kind:"command", name?, status:"running"|"done", seq, time, resultKind?, text?}`。
- 其它 `kind`：`turn-error`、`max-tokens`、`turn-aborted`、`question-reply`、`wake`、工作流行。
- 排序：`items.sort((a,b) => (a.seq??0)-(b.seq??0))`。

---

### 4.7 `POST /session/send`

- 请求体（解封后）：

```json
{
  "sessionId": "s_7f3a1c",
  "content": [
    { "type": "text", "text": "把心跳改成 15 秒" },
    { "type": "image", "mediaType": "image/png", "data": "<标准 base64>", "name": "shot.png" }
  ],
  "mode": "queue",
  "clientMessageId": "c_abc",
  "modelSelection": { "provider": "deepseek", "model": "deepseek-v4.1", "reasoningEffort": "high" }
}
```

| 字段 | 必需 | 类型 | 说明 |
|---|---|---|---|
| `sessionId` | 是 | `string` | |
| `content` | 是 | `array` | 块数组，至少一个有效块 |
| `mode` | 否 | `"queue"` \| `"steer"` | 其它值 → 400 |
| `clientMessageId` | 否 | `string` | 幂等 id |
| `modelSelection` | 否 | `{provider, model, reasoningEffort?}` | 本轮模型 |

`content` 块：

| 块 | 字段 | 说明 |
|---|---|---|
| text | `{type:"text", text}` | `text.trim()` 不能为空 |
| image | `{type:"image", mediaType, data \| uploadId, name?}` | `mediaType ∈ {image/png, image/jpeg, image/webp, image/gif}`；`data` 为标准 base64；或给 `uploadId`（走 `/upload/*` 分片） |

- 旧的 `{sessionId, text}` 形状**已删除**（会 400）。
- 成功 200：

```json
{ "ok": true, "accepted": true }
```

slash 命令（单个 text 块以 `/` 开头且命中注册表）：

```json
{ "ok": true, "accepted": true, "handledAs": "command" }
```

- 错误（均 400）：
  - `{code:"bad-request", message:"需要 { sessionId, content }"}`
  - `{code:"bad-request", message:"mode 必须为 'queue' 或 'steer'"}`
  - `{code:"bad-request", message:"content 不能为空"}`
  - `{code:"bad-request", message:"text 块内容为空"}`
  - `{code:"bad-request", message:"image 块需合法 mediaType 与 base64 data 或 uploadId"}`
  - `{code:"bad-request", message:"不支持的 content 块类型: <type>"}`
  - `{code:"upload-not-found"}`（`uploadId` 查不到）
  - `{code:"session/model-unavailable", ...}`（所选模型不可用）

---

### 4.8 `GET /session/stream`（SSE）

- query：

| 参数 | 必需 | 说明 |
|---|---|---|
| `sessionId` | 是 | |
| `lastSeq` | 否 | 断线续传水位（也可用 `Last-Event-ID`） |
| `frameBatch` | 否 | `"1"` 开启服务端草稿合帧 |
| `parentSessionId` + `mode` | 否 | 子代理会话 |

- 请求头：与普通 v2 请求完全一致（`X-Dsh-Proto: 2`、`X-Dsh-Key-Id`、`X-Dsh-Ts`、`X-Dsh-Nonce`、`X-Dsh-Sig`、凭据头）。**body 为空**，签名的 body 摘要用空串 SHA-256。
- 续传头：`Last-Event-ID: <任意>:<seq>`（正则 `^(?:[^:]*):([0-9]+)$`；`<任意>` 部分被忽略，`seq` 必须安全非负整数）。也可用 `?lastSeq=<seq>`。
- 响应头：

```
content-type: text/event-stream; charset=utf-8
x-dsh-heartbeat-ms: 15000
cache-control: no-cache
connection: keep-alive
x-accel-buffering: no
content-encoding: identity
x-dsh-proto: 2          ← 仅当按 v2 封帧时
```

- 开流先写一行注释：`: connected\n\n`。

#### 4.8.1 线格式（`lib/shared/sse-write.js`）

每个事件是一个 **SSE 记录**：

```
retry: 3000
id: s_7f3a1c:812
data: {"v":2,"n":"...","c":"..."}

```

- **每条记录都重复 `retry: 3000`**（`SSE_RETRY_MS = 3000`）。
- `id:` 明文（用于 `Last-Event-ID`），`retry:` 明文；**只有 `data:` 的内容是密封信封**。
- `id` 生成规则（`stableEventId`）：
  1. `payload.type === "session/event"` 且 `payload.event.seq` 有限 → `"<sessionId>:<seq>"`
  2. 否则取 `eventId` / `rpcId` / `id` / `approvalId` 中第一个非空字符串
  3. 否则 `"<sessionId>:<type>:<sha256(JSON).slice(0,24)>"`
- 记录之间用空行分隔；服务端可能插入 `: <空格填充>` 注释行（默认窗口 2048 字节，仅为对齐/防缓冲），**客户端必须忽略 `:` 开头的行**。
- 没有 `event:` 字段——**事件类型在 JSON 的 `type` 里**。

#### 4.8.2 帧加密（AAD 依赖 seq）

- 每帧独立密封：`seq` 从 **1** 起、每帧 +1（不进明文），AAD = `v2|down|sse|<path>|<request.ts>|<request.nonce>|<seq>`。
- 因此：**seq 必须严格连续**——丢一帧 = 后面全部解不开。客户端要按 `data:` 出现顺序计数，且重连后 `seq` 重新从 1 开始、`ts/nonce` 是新的（新请求）。
- 解封后再看 `z`（`g` → gunzip → JSON.parse）。
- 密封用的密钥是本次请求的 `down` 键；`request.ts/nonce` 就是本次 SSE 请求头里的值。

#### 4.8.3 帧类型（`payload.type`）

| type | 载荷字段 | 说明 |
|---|---|---|
| `session/event` | `{sessionId, event}` | 宿主原始事件；`event.seq` 是权威水位，`event.type` 如 `assistant/chunk`、`assistant/message`、`user/message`、`deliverables/presented`… |
| `session/heartbeat` | `{sessionId, at}` | 15 秒一拍；同时伴一行 `: keepalive` 注释 |
| `session/live-steps` | `{sessionId, full, turn, steps}` | 实时步骤条 |
| `session/turn-facts` | `{sessionId, ...turnFactsSnapshot}` | 轮事实增量（`actualModel`/`modelTrail`/`producedFiles`/`fileChanges`…） |
| `session/workflow-runs` | `{sessionId, runs}` | 工作流卡片状态整份重发（开流时也给） |
| `session/question-reply` | `{sessionId, item}` | 提问答复落库 |
| `session/jobs` | `{sessionId, jobs}` | 后台任务列表 |
| `session/projection` | `{sessionId, seq, values}` | 会话投影（token 用量等） |
| `session/queue` | `{sessionId, items}` | 排队消息 |
| `session/resync-required` | `{sessionId, oldestSeq, final?}` | 缺口/收尾：客户端必须整份重拉 |
| `approval/requested` | `{type, sessionId, rpcId, approvalId, toolName?, reason?, fact?, factHighlight?, command?}` | 审批卡（**只在这里出现**） |
| `approval/resolved` | `{type, sessionId, approvalId, outcome, reason?}` | 审批结论 |
| `question/requested` | `{type, sessionId, rpcId, questions:[{id, question, header?, detail?, options?, multiSelect?, intent?}]}` | 提问卡 |
| `question/resolved` | `{type, sessionId, questionRpcId}` | 提问结束 |
| `batch` | `{events:[...]}` | 仅 `frameBatch=1` 时出现；内层每个元素是一个完整帧 payload，**batch 本身不再套 batch** |

**草稿合帧**：`assistant/chunk` 在服务端按 200ms 窗口/`turn:step:index:type` 合并；`frameBatch=1` 时另以 `{type:"batch", events:[...]}` 下发（`BATCH_WINDOW_MS=40`、`BATCH_MAX_EVENTS=8`，只有 `assistant/chunk` 可进 batch）。

#### 4.8.4 结束与心跳

- **正常收尾**：先 flush 待发的 batch，然后写一帧 `{"type":"session/resync-required","sessionId":"...","oldestSeq":<lastDeliveredSeq+1>,"final":true}`，随后 `res.end()`。**没有** `event: done` 之类的终止标记——流结束就是 TCP 结束。
- **客户端断开**：服务端不写收尾帧。
- 心跳：`HEARTBEAT_MS = 15000`，每拍 `: keepalive\n\n` + 一帧 `session/heartbeat`。
- 背压：缓冲 4 MB 起可丢弃「无 seq 的 `assistant/chunk`」（`SSE_SHED_BUFFERED_BYTES=4*1024*1024`），16 MB 关闭（`SSE_CLOSE_BUFFERED_BYTES`），drain 等待上限 20 秒（`SSE_DRAIN_TIMEOUT_MS=20000`）——**被丢弃的增量靠 `assistant/message` 最终消息补齐**。
- 回放：`lastSeq>0` 时先从历史回放 `seq > lastSeq`，超过窗口/字节上限则只发一帧 `session/resync-required`，客户端据此调 `/session/messages?afterSeq=` 或整份重拉。

---

### 4.9 `POST /session/stop`、`/session/read`

```json
// 请求
{ "sessionId": "s_7f3a1c" }
// 响应
{ "ok": true, "accepted": true }
```

- 缺 `sessionId` → 400 `{ok:false,error:{code:"bad-request",message:"需要 { sessionId }"}}`。
- 两者都是幂等的「尽力而为」语义：`accepted:true` 只表示已受理。

### 4.10 `POST /session/rename`

```json
{ "sessionId": "s_7f3a1c", "title": "新标题", "requestId": "r_1" }
```

- 成功 200：`{ "ok": true, ...宿主返回值 }`（宿主 `sessions.rename` 的 value 原样展开，通常含 `sessionId`/`title`）。
- `title` 非空（trim 后）；缺 `sessionId` → 400 `bad-request`。
- 带 `requestId` 时幂等。

### 4.11 `POST /session/fork`

```json
{ "sessionId": "s_7f3a1c", "atSeq": 640, "increaseTitle": true }
```

| 字段 | 必需 | 说明 |
|---|---|---|
| `sessionId` | 是 | |
| `atSeq` | 否 | 必须安全整数且 `>= 0`，否则 400 |
| `increaseTitle` | 否 | 是否给新标题加序号 |

- 成功 200：`{ "ok": true, ...value }`，新会话 id 在 `value` 里（字段名由宿主决定，通常是 `sessionId`；**不确定**确切键名）。

### 4.12 `POST /session/new`

```json
{ "workspaceId": "ws_1", "cwd": "G:\\repo", "isolate": true, "keepWorktree": false }
```

| 字段 | 必需 | 说明 |
|---|---|---|
| `workspaceId` | 否 | 优先；给了就不用校验 `cwd` |
| `cwd` | 否 | 无 `workspaceId` 时用；**必须是绝对路径**，否则 400 `"cwd 必须是绝对路径"` |
| `isolate` | 否 | `true` = 开隔离工作树（git worktree） |
| `keepWorktree` | 否 | 仅 `isolate` 有意义；宿主支持官方 worktree 时给了 → 400 `{code:"worktree-keep-unsupported",message:"官方工作树没有逐棵保留策略"}` |

- 成功：

```json
{
  "ok": true,
  "sessionId": "s_new",
  "cwd": "G:\\repo",
  "isolated": true,
  "keepWorktree": true,
  "agentPreset": "default"
}
```

（`isolated`/`keepWorktree` 只在隔离时出现；`agentPreset` 仅当宿主返回非空字符串。）

---

### 4.13 `GET /session/models`

- query：`sessionId`（可选）、`fresh=1`（绕过缓存）。
- 响应（整体封包）：

```json
{
  "ok": true,
  "current": { "provider": "deepseek", "model": "deepseek-v4.1", "reasoningEffort": "high" },
  "defaultModel": { "provider": "deepseek", "model": "deepseek-v4.1" },
  "groups": [
    {
      "id": "deepseek",
      "name": "DeepSeek",
      "models": [
        {
          "id": "deepseek-v4.1",
          "name": "DeepSeek V4.1",
          "description": "…",
          "badge": "推荐",
          "tone": "info",
          "reasoning": {
            "efforts": [{ "id": "high", "name": "高" }],
            "defaultEffort": "high"
          }
        }
      ]
    }
  ],
  "vendors": { "deepseek": { "name": "DeepSeek" } },
  "options": [{ "id": "speed", "name": "速度", "choices": [] }],
  "failures": [{ "id": "openai", "name": "OpenAI", "message": "未配置" }],
  "revision": "m_123",
  "meta": { "source": "host", "age": 1200, "revision": "m_123" }
}
```

| 字段 | 恒有 | 说明 |
|---|---|---|
| `current` | 否 | 当前选中项——**内部字段名不确定**（`safeModelsValue` 透传宿主；客户端应宽松解析） |
| `defaultModel` | 否 | 同上 |
| `groups[]` | 否 | `{id, name, models[]}`；`models[]` 项：`{id, name, badge?, tone?, description?, reasoning?:{efforts:[{id,name,description?}], defaultEffort?}}` |
| `vendors` | 否 | 分组装饰，非空才出现 |
| `options` | 否 | 额外选项行（速度/详略…），空数组不下发 |
| `failures` | 否 | 拉取失败的 provider |
| `revision` | 否 | 清单版本 |
| `meta` | 是 | `{source:"host"|"cache", age:<ms>, revision?}` |

- 400：宿主返回错误时透传 `{ok:false,error}`。

### 4.14 `POST /session/select-model`

```json
{ "sessionId": "s_7f3a1c", "provider": "deepseek", "model": "deepseek-v4.1", "reasoningEffort": "high", "requestId": "r_2" }
```

- 缺 `sessionId`/`provider`/`model` → 400 `{ok:false,error:{code:"bad-request",message:"需要 { sessionId, provider, model }"}}`。
- 宿主不支持切换：200 `{ "ok": true, "applied": false }`。
- 成功：`{ "ok": true, ...宿主 value }`（可能含 `applied:true`、`current`）。

---

### 4.15 `POST /approval/respond`

- 审批卡**只从 `/session/stream` 的 `approval/requested` 帧来**（`/session/messages` 里没有）。卡里带 `rpcId`、`sessionId`、`approvalId`，回话必须原样带回。

```json
{
  "rpcId": "rpc_appr_1",
  "sessionId": "s_7f3a1c",
  "approvalId": "ap_9",
  "outcome": "allowed-once",
  "reason": "看了 diff，没问题"
}
```

| 字段 | 必需 | 类型 | 说明 |
|---|---|---|---|
| `rpcId` | 是 | `string` | 来自卡帧 |
| `sessionId` | 是 | `string` | |
| `approvalId` | 是 | `string` | |
| `outcome` | 是 | `"allowed-once"` \| `"rejected"` | 只有这两种（`ANSWER_OUTCOMES`）；**没有 always-allow** |
| `reason` | 否 | `string` | 截断到 200 字符（`REASON_MAX`） |

- 成功 200：`{ "ok": true, "accepted": true }`
- 缺字段 → 400 `{ok:false,error:{code:"bad-request",message:"需要 { rpcId, sessionId, approvalId, outcome }"}}`
- 卡片已失效（插件重载/宿主重启后挂起的审批会作废）→ **409**

```json
{
  "ok": false,
  "error": {
    "code": "not-pending",
    "message": "这条审批已经不在等待结论（插件重载或宿主重启后挂起的审批会失效），请回桌面端处理。"
  }
}
```

### 4.16 `POST /question/respond`

提问卡同样只从流里来（`question/requested` 帧，带 `questions:[{id, question, header?, detail?, options?, multiSelect?, intent?}]`）。

```json
{
  "rpcId": "rpc_q_1",
  "sessionId": "s_7f3a1c",
  "answer": {
    "answers": [
      { "selected": ["opt_a"], "custom": "补充说明" },
      { "selected": [] }
    ]
  }
}
```

| 字段 | 必需 | 类型 | 说明 |
|---|---|---|---|
| `rpcId` | 是 | `string` | 来自卡帧 |
| `sessionId` | 是 | `string` | |
| `answer` | 是 | `object` | `{answers:[...]}` |
| `answer.answers` | 是 | `array` | **必须与问题数量一一对应、每题恰好一条**；`selected` 必须是字符串数组；`custom` 可选字符串 |

- 成功 200：`{ "ok": true, "accepted": true }`
- 缺 `rpcId`/`sessionId` → 400 `{code:"bad-request",message:"需要 { rpcId, sessionId, answer }"}`
- `answers` 不合法 → 400 `{code:"bad-request",message:"answer.answers 必须每题恰好一条、含合法 selected"}`
- 已失效 → 409（与审批同风格）。

---

### 4.17 `GET /workspaces`

- query：`rev`（条件刷新）、`fresh=1`。
- 信封：**列表外层元数据形状**。
- 解封后：

```json
{
  "ok": true,
  "revision": "ab12cd34ef567890",
  "generatedAt": 1730000000000,
  "env": { "v": 2, "n": "...", "c": "..." }
}
```

内层：

```json
{
  "items": [
    {
      "id": "ws_1",
      "name": "dsh_remote",
      "path": "G:\\DevEcoStudioProjects\\dsh_remote",
      "git": { "isRepo": true, "root": "G:\\DevEcoStudioProjects\\dsh_remote", "branch": "main" }
    }
  ],
  "emptyConfirmed": false
}
```

- **工作区条目的字段由宿主 `workspace.list` 决定，本插件只附加 `git`**：`git: {isRepo, root, branch}`，且只有带 `path` 的条目才有 `git`。其余字段（`id`/`name`/`path` 等）命名以宿主为准——**不完全确定**，读的时候要宽松。
- `revision`：`stableRevision({items: marked, archivedSessionIds})`；`archivedSessionIds` **只参与 revision 计算，不下发**。
- 短路体：`{ok:true, unchanged:true, revision, generatedAt}`（同样带外层元数据）。
- 宿主形状异常 → **仍是 HTTP 200**，但 `ok:false`：

  ```json
  { "ok": false, "error": { "code": "host-workspace-list-degraded", "message": "宿主工作区清单形状异常：响应里没有 items 数组" } }
  ```

  （与 `/sessions` 的 degraded 不同：工作区这里**不换状态码**，`sendJson(res, 200, body)` 直接发；但注意它没有 `revision`/`generatedAt`，所以按 §3.2 的判据它是**整体封包**的普通响应——客户端必须解开信封才看得到 `ok:false`。）

---

### 4.18 `POST /pair`（v2 配对，确认 `lib/mobile/pairing.js`）

- 不套 `guarded()`，handler 是 `(req, res)` 两参。
- 请求体：`{ ticket, instanceId, deviceName?, deviceKey?, proto?, pairKey?, ... }`（ticket/instanceId 由二维码给出；`pairKey = HKDF(ticket, instanceId, "dsh-pair-v2")`）。
- 响应分支：
  1. 无 `pairKey` → 明文 `payload`（旧协议）；
  2. 有 `pairKey` → `sealPairResponse(pairKey, instanceId, payload)`，即 `{"v":2,"n":"<base64url>","c":"<base64>"}`，AAD = `pair|v2|<instanceId>`，**整体封包、无外层元数据**；封包失败 → 500 `{ok:false,error:"internal error"}`。
- 限流：429 `{ "ok": false, "error": "尝试过于频繁，请稍后再试" }` + `retry-after` 头。
- 解封后的 payload：

```json
{
  "ok": true,
  "proto": 2,
  "historyKey": "hk_...",
  "control": { "url": "https://...", "token": "..." },
  "instanceId": "6c1a...e9",
  "token": "dshc_...",
  "cookie": "dsh_lan=dshc_...",
  "deviceId": "dev_1",
  "deviceCredential": "dshc_...",
  "permissions": ["session:send", "approval:respond"],
  "credentialExpiresAt": 1732600000000,
  "serverTime": 1730000000000,
  "hostPlatform": "win32",
  "lanUrls": ["http://192.168.1.10:7900"],
  "directUrl": "http://192.168.1.10:7900",
  "ipv6Candidates": [],
  "tcpUrl": "",
  "cloudflareUrl": ""
}
```

| 字段 | 恒有 | 说明 |
|---|---|---|
| `proto` | 是 | `2`（支持信封）或 `1`（旧宿主） |
| `historyKey` | 否 | 历史同步用 |
| `control` | 否 | 控制面地址 |
| `token` / `cookie` 值 / `deviceCredential` | 是 | **同一枚凭据**（`cookie` 是 `dsh_lan=<credential>` 形式） |
| `deviceId` | 是 | 之后所有请求的 `X-Dsh-Key-Id` |
| `permissions` | 是 | 权限字符串数组，403 时用于对照 |
| `credentialExpiresAt` | 是 | 毫秒 |
| `serverTime` | 是 | 用于校时（时钟窗口 ±5 分钟） |
| `tcpUrl` / `cloudflareUrl` | 是 | 恒有键，可为空串 |
| `lanUrls` / `directUrl` / `ipv6Candidates` | 否 | 连接候选 |

> `deviceKey` 在配对成功后由服务端保存在凭据记录里（base64url），客户端用**自己生成的** `pairKey` 派生的 `up/down/sig` 三把会话密钥；配对完成后 `pairKey` 不再使用。

---

### 4.19 `GET /events/stream`（设备级事件流）

- 鉴权：要 token；信封：逐帧（与 `/session/stream` 同一套 `writeSse` + 密封器）。
- 响应头与 `/session/stream` 相同（含 `x-dsh-heartbeat-ms: 15000`、`x-accel-buffering: no`、`content-encoding: identity`），封帧时另有 `x-dsh-proto: 2`；开流先写 `: connected\n\n`。
- **所有帧的统一外壳**：

```json
{ "type": "device/event", "version": 1, "payload": { "...": "..." } }
```

- 插件自产帧（类型在 `payload.type`）：

| `payload.type` | 载荷 | 说明 |
|---|---|---|
| `device/list-changed` | `{type, revision, at}` | 会话清单变了（每 500ms 比对内容哈希） |
| `device/session-activity` | `{type, sessionId, seq, at}` | 某会话有新事件 |
| `device/heartbeat` | `{type, at}` | 心跳（15 秒） |
| `device/route-state` | `{type, state, at}` | 线路状态变化（仅稳定字段，2 秒巡检、变了才推） |
| `device/profile-changed` | `{type, revision, at}` | 设备档案变了 |

- 宿主事件原样转发在 `payload` 里（`device/event` 外壳 + 宿主事件体）；宿主事件体字段由宿主决定（**不确定**全集）。
- 生命周期：与会话流一致——监听 `res` 的 `close`（**不是 `req`**）、按设备登记以便吊销时主动断开、写坏即 abort。开场会为每台被跟踪会话补发一帧水位快照（走 `writeFrameAwaiting`，允许 drain 等待）。

---

### 4.20 `GET /commands`

```json
{
  "ok": true,
  "items": [
    { "name": "compact", "description": "压缩上下文", "input": { "hint": "可选说明" } }
  ]
}
```

- query：`sessionId`（可选）。
- 宿主不可用/参数错误时**降级为空清单**（不是错误）。

### 4.21 `GET /file-references`、`GET /session-references`

- `GET /file-references?sessionId=<id>&query=<q>` → `{ "ok": true, "items": [{ "path": "lib/mobile/stream.js", "kind": "file" }] }`
- `GET /session-references?sessionId=<id>&query=<q>` → `{ "ok": true, "items": [{ "sessionId": "s_1", "label": "重构心跳", "mention": "@s_1", "cwd": "G:\\repo", "createdAt": 1730000000000 }] }`
- 校验：`sessionId` 必填（缺 → 400 `"缺少 sessionId"`）；`query` 可空（空=列全部），超长 → 400 `"query 过长（上限 N 字符）"`。
- 能力缺失 → **503**；其余错误 → 400。

### 4.22 `GET /skills`

- query：`sessionId`（必需，缺 → 400 `{ok:false,error:{code:"bad-request",message:"需要 sessionId"}}`）。
- 响应：

```json
{
  "ok": true,
  "skills": [
    { "name": "office-xlsx", "description": "读写 Excel", "modelInvocable": true }
  ]
}
```

- 上限 200 条；`name` 截到 120 字符、`description` 截到 400 字符并补 `…`；`modelInvocable` 用严格 `=== true`；缺名字的条目被丢弃。
- **只有三个字段**（`whenToUse` 等不透传）。

---

## 5. 四个横切问题

### 5.1 `guarded()` + v2 信封如何改变每种路由的 HTTP 响应

| 路由种类 | 请求不带 `X-Dsh-Proto` | 请求带 `X-Dsh-Proto: 2` 且验签通过 |
|---|---|---|
| `/health` | 明文 JSON | 同样明文（根本不经过 guarded） |
| `/pair` | 明文 `payload` | 取决于 `pairKey`，与 `X-Dsh-Proto` 无关 |
| 普通路由（`/status`、`/session`、`/session/messages`、`/session/send`…） | 明文 JSON，字节与旧版一致 | 整体封包：`{"v":2,"n":"…","c":"…"}` |
| 列表路由（`/sessions`、`/workspaces`） | 明文 `{ok,items,…,revision,generatedAt}` | 外层留 `{ok,revision,generatedAt}`，其余进 `env` |
| SSE（`/session/stream`、`/events/stream`） | 明文帧（`data:` 就是 JSON） | **逐帧**封包；`id:`/`retry:` 仍明文 |
| 任意路由的 401/403/503 | 明文 | **仍然明文**（不封包） |
| 任意路由的 500（handler 抛错） | 明文 | 实际也是明文（catch 在 `res.end` 补丁之外） |

补充：

- 「列表外层元数据」的判定是**形状驱动**的，不是按路径：只要 handler 返回的对象同时有 `ok===true`、字符串 `revision`、有限数 `generatedAt`，就走 `{...keep, env}`。所以将来新增的列表接口自动继承这个形状。
- 客户端的解包算法（建议）：

```
if (typeof body.env === 'object' && body.env && body.env.v === 2)
        → 列表响应：外层 body，内层 = 解密(body.env)，再合并 {ok, revision, generatedAt}
else if (body.v === 2 && body.c) → 普通响应：整体解密
else → 明文（可能是 /health、/pair 旧协议、或 401/403/503/500 错误）
```

- **明文错误响应**同样可能带 `content-encoding: gzip`（HTTP 层），因为 `sendJson` 会在「未封包」时按 `Accept-Encoding` 压缩（≥1024 字节）。SSE 永远是 `content-encoding: identity`。

### 5.2 走中转时 `PATH`（AAD）怎么算

服务端 `signedPath(req)`：

1. 取 `req.url`（**不是**原始 `Host`/绝对 URL），从第一个 `?` 前截断得到 pathname；
2. 在 pathname 里找**第一次出现的** `/api/mobile/v1/`；
3. 找到就从那里切到结尾（所以 `https://relay.example.com/t/<token>/api/mobile/v1/session` 里的前缀 `/t/<token>` 被丢掉）；找不到就整条 pathname 原样用。

客户端应算的 `PATH`：

- **AAD 里的 `<path>` 就是 `/api/mobile/v1/<route>`**，例如 `/api/mobile/v1/session/messages`；**不含** scheme、host、端口、查询串、中转前缀。
- 查询串单独进 `canonicalString` 的 `<query>` 段（含 `?`，原样不排序）；AAD（`up`/`down`/`sse`）只用 `<path>`，不含 query。
- 结论：**只要客户端按「自己请求的 `/api/mobile/v1/...` 路径」签名与解密，无论走直连、LAN、relay、Cloudflare，AAD 都一致**。前提是客户端不要把中转前缀放进签名——如果客户端手写 base URL 带前缀，务必先剥掉 `/api/mobile/v1/` 之前的部分再算 AAD。
- 签名串里的 `<query>` 必须与**实际发出**的 URL 查询串逐字节一致（顺序、编码都不能变）。若把敏感参数搬进 `X-Dsh-Params`，签名仍按 URL 里剩下的查询串算（追加发生在验签之后）。

### 5.3 base64 vs base64url（再强调一次，按字段）

| 字段 | 编码 | 备注 |
|---|---|---|
| 请求体 `c` | **标准 base64** | 整块 `nonce‖ct‖tag` |
| 响应 `n` | **base64url** | 12 字节 |
| 响应 `c` | **标准 base64** | `ct‖tag`，**不带 nonce** |
| SSE 帧同上 | `n` base64url / `c` 标准 base64 | 与普通响应一致 |
| `X-Dsh-Sig` | **base64url** | 32 字节 HMAC |
| `X-Dsh-Params` | **标准 base64** | |
| `X-Dsh-Nonce` | 纯文本 | 原样参与 AAD |
| canonical 里的 body 摘要 | **小写 hex** | `sha256(body).hex` |
| `deviceKey`（服务端存储） | base64url | 客户端从 ticket 派生，不直接传输 |
| 消息里图片 `data` | **标准 base64** | 无 `data:` 前缀 |
| `pair` 响应 `n`/`c` | base64url / 标准 base64 | 与普通响应一致 |

ArkTS 提示：`@ohos.util` 的 `util.Base64Helper` 有 `encodeToStringSync(src, util.Type.BASIC)` 与 `util.Type.URL_SAFE`，务必按上表选对；URL_SAFE 变体常带 `=` 填充，源码的 `unb64url` 允许 `={0,2}`，因此**带填充也接受**。

### 5.4 HarmonyOS `@ohos.net.http` 流式客户端会踩的坑

1. **必须用流式能力，不能用 `http.createHttp().request()`**：`request()` 会等响应完整结束才回调，SSE 永远等不到。用 `createHttp()` + `on('headersReceive')` / `on('dataReceive')`（拿 `ArrayBuffer` 分片）自己拼行缓冲；**按 `\n\n` 切记录**，不要按行立即解析（一个 JSON 帧会跨多个 chunk）。
2. **`Accept-Encoding` 必须显式设成 `identity`**（或干脆不设但确认库没自动加 gzip）：SSE 响应是 `content-encoding: identity`，若客户端库自动加上 gzip 并自行解压会破坏逐帧 `z` 语义。
3. **`Content-Length: 0` 与 GET 的 body 处理**：服务端 `readRawBody` 对「GET/HEAD 且无 content-length、无 transfer-encoding」的请求**立即**返回空 buffer（不会等请求流结束）。客户端发 GET 时不要设置 `Content-Length`，否则可能等待。
4. **逐帧解密依赖 seq 连续**：丢一帧（网络截断、客户端 buffer 溢出丢行）之后所有帧都解不开。检测到解密失败就**整条流重连**（新请求 → 新 ts/nonce → seq 从 1 重新开始），并带 `lastSeq` 或 `Last-Event-ID` 续传。
5. **`retry: 3000` 出现在每条记录里**：别把它当成"只在开头出现一次"。解析器要逐行处理 `retry:`/`id:`/`data:`/注释行。
6. **没有 `event:` 字段**：事件类型在解密后的 JSON `type` 里；`data:` 可能很长（消息体），不要按行长度限制。
7. **心跳 15 秒**：读超时必须 > 15s（建议 45–60s 判定死连接），但**不要**在 15s 没收到消息时就断线重连（心跳帧 `session/heartbeat` 是空转也发的）。
8. **首帧 `: connected` 是注释**：解析器必须跳过 `:` 开头的行（还有周期性 `: ` 空格填充注释）。
9. **收尾靠 `session/resync-required` + TCP 关闭**：没有 `event: done`。收到 `final:true` 的那一帧就当作「本流正常结束」，随后按需重连，不要当错误。
10. **背压丢帧**：服务端在缓冲 >4 MB 时可能丢弃无 seq 的 `assistant/chunk`，客户端必须接受「增量缺失、最终 `assistant/message` 齐全」，不要用增量拼最终文本。
11. **`frameBatch=1` 的 `batch` 帧**：老版本客户端别开；开了就要处理 `{type:"batch",events:[...]}`。默认**不开**。
12. **同一时刻只开一条流**：宿主按设备登记流、吊销时主动断开；重连前先 `cancel()` 旧请求，否则会累积连接。
13. **`pair`、`/health` 不需要 token**：引导阶段只带 ticket；配好后所有请求都要 `X-Dsh-Device-Credential`，凭据过期会得到 401 `device-expired`，需要重新扫码。
14. **时钟**：`X-Dsh-Ts` 与宿主差 > 5 分钟直接 400 `e2ee-clock-skew`（响应里带 `serverTime`，用它校正）。

---

## 6. 附录

### 6.1 错误码总表

| code | 状态 | 出处 | 说明 |
|---|---|---|---|
| `unauthorized` | 401 | guarded/auth | 缺/无效 token |
| `device-revoked` | 401 | guarded/auth | 设备已解绑，需重新扫码 |
| `device-expired` | 401 | guarded/auth | 凭据过期 |
| `permission-unclassified` | 403 | guarded | 无法归类权限 |
| `permission-denied` | 403 | guarded | 带 `required`/`granted` |
| `e2ee-required` | 400 | guarded | 该设备必须用 v2 信封 |
| `e2ee-bad-envelope` | 400/413 | e2ee-request | 信封不合法/过大 |
| `e2ee-bad-signature` | 400 | e2ee-request | 签名不符 |
| `e2ee-clock-skew` | 400 | e2ee-request | 带 `serverTime` |
| `e2ee-replay` | 409 | e2ee-request | nonce 重放（非 GET） |
| `e2ee-decrypt-failed` | 400 | e2ee-request | 解不开 |
| `e2ee-unknown-device` | 401 | e2ee-request | `X-Dsh-Key-Id` 查不到 |
| `bad-request` | 400 | 各 handler | 参数缺失/不合法 |
| `method-not-allowed` | 405 | 路由层 | POST-only 路由收到非 POST |
| `not-pending` | 409 | approvals/questions | 审批/提问已失效 |
| `upload-not-found` | 400 | session-send | 分片上传 id 查不到 |
| `host-session-list-degraded` | **500** | sessions | 宿主清单形状异常 |
| `host-workspace-list-degraded` | **200**（`ok:false`，整体封包） | workspaces | 宿主工作区清单形状异常 |
| `worktree-keep-unsupported` | 400 | session-new | 官方 worktree 无逐棵保留 |
| `session/model-unavailable` | 400 | session-send | 模型不可用 |
| `internal` | 500 | guarded | 未捕获异常 |
| `tunnel-unavailable` | 503 | /tunnel | 隧道未就绪 |
| `invalid-public-key` | 400 | /tunnel | `publicKey` 不匹配 `^nodekey:[0-9a-f]{64}$` |

### 6.2 不确定清单（源码未能给出确定答案的地方）

1. `/status` 的 `hostMetadata()`、`capabilities`、`subagentCapabilities`、`forgeCapabilities` 内部字段**未在本轮展开**（由宿主模块决定），客户端应宽松解析。
2. `/connection-info` 的 `lanCandidates[]` 条目字段全集（至少含 `url`）。
3. `/session/models` 的 `current`/`defaultModel` 内部字段名（`safeModelsValue` 透传宿主，源码只保证 `groups`/`vendors`/`options`/`failures`/`revision` 的形状校验）。
4. `/session/fork` 成功返回值里新会话 id 的确切键名（`{ok:true, ...value}` 原样展开）。
5. `/workspaces` 条目除 `git` 外的字段由宿主 `workspace.list` 决定。
6. `/events/stream` 里宿主事件（`device/event` 的 `payload`）的字段全集。
7. `/device-credential/*`、`/sync/*`、`/upload/*`、`/git/*`、`/plugin/*` 等次要分组未在本文展开（不在本次目标范围内）。
8. `/workspaces` 的 degraded 分支 HTTP 状态码未逐字核对（源码里有该错误码，`sendJson` 的第一参数在本轮未读到）。