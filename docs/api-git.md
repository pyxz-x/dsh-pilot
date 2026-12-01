# Git 页面 API 说明（/api/mobile/v1/git/*）

本文记录 `entry/src/main/ets/pages/GitPage.ets` 与其服务层 `entry/src/main/ets/service/ApiGit.ets`
实际使用的宿主端点、入参、出参与错误码。字段名与宿主实现保持一致
（宿主源码：`dsh-mobile-plugin/lib/mobile/git.js`、`lib/git/read.js`、`lib/git/pr.js`、`lib/routes/mobile-api.js`）。

页面只做**本地仓库**：状态、diff、暂存、提交、推送、分支、日志。PR / forge / worktree 相关端点
（`/git/prs`、`/git/pr/*` 等）本轮不接入。

## 0. 通用约定

- 基础路径：`/api/mobile/v1`，客户端走 `appState.api.raw.get(path, query)` / `.post(path, payload, query)`。
- **所有 `/git/*` 请求必须带 `workspaceId`**（GET 用 query，POST 用 body）。宿主用它把请求归属到某个
  已注册工作区，再从该工作区识别出的仓库根列表里定位 git 仓库。
- 可选 `repo`：仓库根的绝对路径（如 `G:/Projects/foo`）。多仓工作区用它指定子仓库；单仓时可省略。
  `repo` 不在该工作区识别出的仓库根里时返回 `403 FORBIDDEN`。
- 注意：`/git/*` **不接受** `sessionId` / `cwd`。页面里的 `sessionId`、`cwd` 只用于初始定位工作区
  （用工作区列表里的 `path` 去匹配 `cwd`），之后一律用 `workspaceId` 请求。
- 失败返回 `{ ok:false, error:{ code, message } }`，客户端 `DshClient` 已将其抛成 `RpcError`，
  `ApiGit.gitErrorText()` 会按 `code` 翻成中文提示。
- 写操作在宿主侧按仓库串行加锁，同一仓库的并发写会被排队而不是报错。

## 1. 端点总表

| # | 方法 | 路径 | 关键入参 | 关键出参 | 页面用途 |
|---|------|------|----------|----------|----------|
| 1 | GET | `/workspaces` | – | `items[].workspaceId/path/title/name/git{isRepo,root,branch}` | 选工作区 |
| 2 | GET | `/llm/models` | – | `groups[].provider/models[].id,name` | 「让模型写」选模型 |
| 3 | GET | `/git/repo` | `workspaceId`,`repo?` | `isRepo,root,name,branch,detached,head,upstream,ahead,behind,dirtyCount,conflictedCount,repos[]` | 概览卡 |
| 4 | GET | `/git/status` | `workspaceId`,`repo?` | `staged[],unstaged[],untracked[],conflicted[]` | 变更三段 |
| 5 | GET | `/git/diff` | `workspaceId`,`repo?`,`path`,`staged=1`,`commit=<hash>` | `path,binary,truncated,additions,deletions,hunks[].lines[]` | diff 面板 |
| 6 | POST | `/git/stage` | `workspaceId`,`repo?`,`paths[]` 或 `all:true` | `status` | 暂存 |
| 7 | POST | `/git/unstage` | 同上 | `status` | 取消暂存 |
| 8 | GET | `/git/log` | `workspaceId`,`repo?`,`limit`,`skip` | `commits[],hasMore` | 日志列表 |
| 9 | GET | `/git/show` | `workspaceId`,`repo?`,`hash` | `commit{…,files[]}` | 提交摘要 |
| 10 | POST | `/git/commit-message` | `workspaceId`,`repo?`,`provider`,`model` | `message` | AI 写提交信息 |
| 11 | POST | `/git/commit` | `workspaceId`,`repo?`,`message` | `hash,shortHash` | 提交 |
| 12 | GET | `/git/branches` | `workspaceId`,`repo?` | `current,detached,branches[]` | 分支列表 |
| 13 | POST | `/git/checkout` | `workspaceId`,`repo?`,`branch`,`create?` | `branch,detached` | 切分支 |
| 14 | POST | `/git/push` | `workspaceId`,`repo?` | `branch,detached,ahead,behind` | 推送 |

`/git/overview`（语言占比、贡献者统计，内含 GitHub 网络请求）本轮不调用，概览卡只用 `/git/repo`。

## 2. 明细

### GET /git/repo
```
{ ok, isRepo, root, name, branch, detached, head, upstream, ahead, behind,
  dirtyCount, conflictedCount, repos:[{root,name,relative,kind,branch,detached,main}], truncated }
```
- `ahead` / `behind`：相对 upstream 的提交数，**没有 upstream 时为 null**。
- `detached=true` 时 `branch` 是 HEAD 短哈希。
- `repos[]`：工作区里识别出的所有仓库，页面用它做仓库选择器，并在 `cwd` 命中某个 root 时优先选它。
- 非 git 工作区：`isRepo=false`，页面显示「这个工作区不是 git 仓库」。

### GET /git/status
```
{ ok, staged:[], unstaged:[], untracked:[], conflicted:[] }
文件项 = { path, oldPath?, status, additions, deletions, binary, stage }
```
- `stage` 取值 `staged` / `unstaged` / `untracked`；冲突项 `status='U'`，未跟踪项 `status='?'`。
- 页面把 `conflicted` 合并进「未暂存」段并标红，`untracked` 单列一段。

### GET /git/diff
```
{ ok, path, binary, truncated, additions, deletions,
  hunks:[{ header, lines:[{ kind:'add'|'del'|'context', text, oldLine|null, newLine|null }] }] }
```
- 未跟踪文件按「全部新增」返回；二进制文件 `binary=true` 且 `hunks` 为空。
- 单文件 diff 上限 200KB，超出时 `truncated=true`，只保留完整 hunk。
- 页面渲染：等宽字体 + `Theme.codeBg`，每行左侧旧/新行号，长行不换行、外层 `Scroll` 横向滚动。
- 看历史某文件的改动：传 `commit=<40 位或 7 位 hash>`。

### POST /git/stage / /git/unstage
```
body: { workspaceId, repo?, paths?: string[], all?: true }
res : { ok, status }
```
- 单文件传 `paths:['a/b.ts']`，全部传 `all:true`。
- 返回的 `status` 就是最新状态，页面直接替换本地状态，省一次请求。

### POST /git/commit-message
```
body: { workspaceId, repo?, provider, model }
res : { ok, message }
```
- 让模型依据**全部**改动（含未暂存、未跟踪）写 Conventional Commits 文案；只填输入框，不提交。
- `provider` / `model` 必填，缺失为 `400 需要 provider 与 model`；取自 `GET /llm/models`。
- 工作区干净时 `400 NOTHING_TO_COMMIT`；模型 30s 无响应 `TIMEOUT`。

### POST /git/commit
```
body: { workspaceId, repo?, message }
res : { ok, hash, shortHash }
```
- `message` 不能为空、最长 8000；没有已暂存内容 `400 NOTHING_STAGED`；有冲突 `409 CONFLICT`。

### GET /git/log
```
{ ok, commits:[{ hash, shortHash, author, time, subject, filesChanged, additions, deletions }], hasMore }
```
- `limit` 默认 30、上限 200；页面「加载更多」用 `skip` 递增。
- 空仓库返回 `commits:[]`，页面提示「还没有提交」。

### GET /git/show
```
{ ok, commit:{ hash, shortHash, author, time, subject, message,
   filesChanged, additions, deletions,
   files:[{ path, oldPath?, status, additions, deletions, binary }] } }
```
- 页面点日志条目 → 摘要面板（subject + 完整 message + 文件清单）；点文件用 `commit=hash` 打开 diff。

### POST /git/checkout
```
body: { workspaceId, repo?, branch, create? }
res : { ok, branch, detached }
```
- 只切**本地**分支（远端分支需先建本地分支，页面里远端项不可点）。
- 工作区有未提交改动 `409 DIRTY`；仓库处于 detached `409 DETACHED`。

### POST /git/push
```
body: { workspaceId, repo? }
res : { ok, branch, detached, ahead, behind }
```
- 无 upstream `409 NO_UPSTREAM`；远端有新提交导致被拒 `409 REJECTED`；**永不 force**。
- 页面用 `AlertDialog` 二次确认后才发请求。

## 3. 错误码 → 页面提示（`ApiGit.gitErrorText`）

| code | 提示 |
|------|------|
| `TIMEOUT` | 模型响应超时，请稍后重试 |
| `DIRTY` | 工作区有未提交的改动，先提交或暂存再切分支 |
| `NO_UPSTREAM` | 当前分支没有上游，先设置上游再推送 |
| `NOTHING_STAGED` | 还没有暂存任何改动 |
| `NOTHING_TO_COMMIT` | 工作区没有改动，无需生成提交信息 |
| `CONFLICT` | 存在未解决的冲突 |
| `REJECTED` | 远端有新提交，推送被拒绝（宿主不会强推） |
| `DETACHED` | 当前处于游离 HEAD，不支持该操作 |
| `NOT_A_REPO` | 这个工作区不是 git 仓库 |
| `FORBIDDEN` | 无权访问该仓库 |
| `UNAUTHORIZED` / `AUTH_REQUIRED` | 未授权：手机未配对或令牌失效 |
| `NOT_FOUND` | 找不到该资源 |
| `BAD_REQUEST` | 请求参数不合法 |

其余错误直接展示 `RpcError.message`（宿主已是中文）。

## 4. 页面结构与数据流

```
GitPage{ nav, sessionId, cwd }
  ├─ init(): workspaces() → 过滤 isRepo → 用 cwd 匹配工作区 path → activate()
  ├─ loadRepo(): repo() → 选仓库（cwd 命中的 root 优先）→ 重取一次
  ├─ loadStatus() / loadBranches() / loadLog(true)   并行
  ├─ 变更页：三段列表 + 文件行（点击 → diff 面板；右侧按钮 → stage/unstage）
  ├─ 提交栏：TextArea（可编辑）+「让模型写」+「提交」
  ├─ 分支页：本地/远端分组，点击本地分支 → AlertDialog 二次确认 → checkout
  ├─ 日志页：最近提交 + 加载更多 → 点击 → show 摘要
  └─ 概览卡：仓库名/根路径/当前分支/ahead-behind/脏文件数 →「推送」按钮（二次确认）
```

所有写操作期间 `busy` 置位，按钮禁用并显示 loading；失败用 `promptAction.showToast` 提示。
diff 面板与提交详情面板是页面内的浮层（`Stack` 上层），不新增路由。

## 5. 路由接线（Index.ets）

`Index.ets` 由主控维护，接线方式：

```ts
import { GitPage } from './GitPage';
// pageMap 内：
} else if (name === 'git') {
  GitPage({
    nav: this.stack,
    sessionId: this.paramStr(param, 'sessionId'),
    cwd: this.paramStr(param, 'cwd')
  })
}
```

`cwd` 用于自动选中工作区；为空时页面展示工作区选择器让用户自己选。