# 工作区管理（WorkspacesPage）接口与实现说明

本文记录「工作区管理」页面实际调用的宿主端点、请求/响应字段，以及页面的交互决策。
事实以插件源码为准：`dsh-mobile-plugin/lib/routes/mobile-api.js`（路由表）、
`lib/mobile/workspaces.js`、`lib/mobile/sessions.js`、`lib/mobile/directory-listing.js`。

涉及文件：

| 文件 | 职责 |
| --- | --- |
| `entry/src/main/ets/pages/WorkspacesPage.ets` | 页面 UI 与交互（struct `WorkspacesPage`，成员 `nav: NavPathStack`） |
| `entry/src/main/ets/service/ApiWorkspace.ets` | 端点的宽松解析与请求封装（`ApiWorkspace`、`parseWorkspace`） |
| `docs/api-workspace.md` | 本文 |

所有请求都走 `appState.api.raw`（即 `service/DshClient.ets` 的 `DshClient`）：
`get(path, query)` / `post(path, payload, query)`，path 形如 `/api/mobile/v1/workspaces`，
query 形如 `?fresh=1`（带 `?`）。DshClient 的 `openPayload` 会把解密后的信封内层摊平
并把外层 `revision` / `generatedAt` 合并进去，所以页面直接读 `body['items']` 之类即可。

---

## 1. 端点清单（方法 + 路径 + 关键字段）

前缀统一为 `/api/mobile/v1`。

### 1.1 `GET /workspaces` —— 工作区列表

宿主路由 → `lib/mobile/workspaces.js` `handleWorkspaces`。

查询参数：

| 参数 | 说明 |
| --- | --- |
| （无） | 读缓存 |
| `?fresh=1` | 强刷宿主真值 |

响应（插件 `buildWorkspacesBody`）：

```
{ ok: true, items: [...], generatedAt: <ms>, revision: <string>, emptyConfirmed: <bool> }
```

`items` 每条 = 宿主 `workspace.list` 条目 + 插件追加的 `git`：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `workspaceId` | string | 工作区 id（**不是** `id`） |
| `title` | string | 显示名（**不是** `name`；空表示未命名） |
| `path` | string | 绝对路径 |
| `sessionIds` | string[] | 该工作区会话 id 列表；**会话数 = `sessionIds.length`** |
| `createdAt` / `updatedAt` | number | 毫秒时间戳 |
| `git` | object | 仅带 `path` 的条目有：`{ isRepo, root, branch }` |

注意：工作区条目上**没有** `pinnedSessionIds` / `archivedSessionIds`——这两个集合只进
`revision`，不下发。手机端只能从 `/sessions` 的会话行 `pinned` 字段与 `/sessions?archived=1`
得知置顶 / 归档状态。

宿主 `workspace.list` 形状异常时，插件回 HTTP 200 + `{ ok: false, error: { code: 'host-workspace-list-degraded' } }`，
DshClient 会把它变成 `RpcError`（页面提示「电脑端工作区数据读不出来」）。

### 1.2 `POST /workspace/create` —— 新建工作区

请求：`{ path: <绝对路径> }`（**没有** name 字段；名字由宿主取目录名，需要自定义名字就再调一次 rename）。

响应：`{ ok: true, workspace: { workspaceId, path, title, sessionIds, ... }, created: <bool> }`
（`created=false` 表示该路径已登记，返回既有条目）。路径不是目录 → 400。

### 1.3 `POST /workspace/rename` —— 改名

请求：`{ workspaceId, title }`。响应：`{ ok: true, workspace: {...} }`。
重名 → 400 `workspace/name-conflict`（页面提示「这个名字已经被别的工作区占用了」）。

### 1.4 `POST /workspace/delete` —— 删除工作区

请求：`{ workspaceId }`。响应：`{ ok: true, deleted: true }`。

语义（页面二次确认里如实告知用户）：**只删工作区登记**，磁盘上的目录与各会话的日志都保留，
原本挂在它下面的会话回到「未分组」。不删文件、不删会话。

### 1.5 `POST /workspace/move` —— 工作区排序（本页用它实现「置顶工作区」）

请求：`{ workspaceId, beforeWorkspaceId? }`；不给 `beforeWorkspaceId` 就追加到末尾。
响应：`{ ok: true, workspaceIds: [排好序的 id...] }`。

页面把某行「置顶（移到最前）」实现为：以当前列表第一个工作区 id 作为 `beforeWorkspaceId`。

### 1.6 `POST /workspace/move-session` —— 会话换工作区

请求：`{ workspaceId, sessionId, beforeSessionId? }`（`workspaceId` 是**目标**工作区）。
响应：`{ ok: true, workspace: {...} }`（目标工作区的新状态）。

会话来源：`/workspaces` 各条目的 `sessionIds` + `/sessions` 拿标题。
入口在工作区行「⋯」→「移动会话到其他工作区…」。

### 1.7 `POST /workspace/pin-session` / `POST /workspace/unpin-session` —— 会话置顶

请求：`{ sessionId }`。响应：`{ ok: true, ... }`。

已归档的会话置顶会被宿主拒（400 `gateway/bad-request`），所以页面在归档视图里不提供置顶。

### 1.8 `POST /workspace/archive-session` / `POST /workspace/unarchive-session` —— 会话归档

请求：`{ sessionId }`；归档可选 `{ stopActivity: true }`（会话还在跑时先停）。

选择理由：仓库里**没有** `/session/archive` 路由；「删除会话」的唯一语义就是归档，
归档后会话从工作区列表消失、日志保留，可在「已归档」里取消归档。

### 1.9 `POST /workspace/clear-archived` —— 清空已归档

请求体**必须**是 `{ confirm: true }`，否则 400 `code=confirm-required`。
响应：`{ ok: true, deleted: <number> }`（`deleted` = 排进待删队列的条数；磁盘清理在宿主下次启动时做）。

页面二次确认文案：「已归档的会话将被永久删除（日志在电脑端下次启动时清理）。」

### 1.10 `GET /directory/roots` + `GET /directory/listing?path=…` —— 目录选择

`roots`：`{ ok: true, roots: [{ name, path, hidden }] }`，Windows 下是盘符根。

`listing`：`{ ok: true, listing: { path, home, crumbs: [{ name, path, hidden }], entries: [{ name, path, hidden, kind: 'folder'|'file', size?, modified? }], truncated } }`。
`path` 必须是绝对路径，缺省为主目录；条目按名字大小写不敏感升序。

页面只用 `kind === 'folder'` 的条目做下钻，面包屑 `crumbs` 支持层级上跳，「用这个目录」把路径回填到新建表单。
另外页面本地再校验一次绝对路径（Windows `X:\` / `X:/` 或 POSIX `/` 开头），空路径或相对路径直接拒绝，不发请求。

---

## 2. 页面交互决策

- **列表**：名称、路径、会话数、git 分支（`git.isRepo && git.branch` 时显示 `⎇ branch`）、置顶会话数。
  空态文案：「还没有工作区，先新建一个」。
- **新建**：底部弹层；路径手填 + 目录浏览器（roots → listing 下钻、面包屑上跳、「用这个目录」）；
  名称可空，非空时创建成功后再调一次 `/workspace/rename`。
- **改名 / 删除**：都在工作区行「⋯」弹层里；删除走 `AlertDialog` 二次确认并说明对会话的影响。
- **移动会话**：两步弹层——先选会话，再选目标工作区。
- **置顶/归档**：会话行「⋯」弹层；归档运行中的会话先 `AlertDialog` 确认（「停止并归档」）。
- **刷新**：每个写操作成功后 `load(false, false)` 局部刷新（不清空列表、不显示 loading）；
  失败 `toast` 报错并保留原状。下拉刷新走 `Refresh({ refreshing: $$this.refreshing })` → `load(true, false)`。
- **已归档视图**：顶栏统计行右侧切换；视图内每行「取消归档」，顶部「清空」→ 二次确认后 `clear-archived`。

---

## 3. 已知未做 / 边界

- **拖拽排序**（docs/android-ui-notes.md 提到的「拖动排序」）没做；工作区顺序只支持「置顶（移到最前）」。
  真正的任意排序需要 `POST /workspace/move` 的 `beforeWorkspaceId`，UI 侧缺一次长按拖拽交互。
- 工作区条目没有 `archived` 概念（归档是会话级），页面也没有工作区级的归档开关。
- `/workspaces` 不下发 `pinnedSessionIds`，因此「置顶会话数」是遍历 `/sessions` 统计的近似值；
  会话数上限 200×3 页，超出部分不可见（宿主 `/sessions` 单页最大 200）。
- 宿主 `X-Dsh-Params` 私密查询参数本工程未实现（明文 `?path=` 直发，宿主对它是可选的）。