# 文件与目录 API 说明（/api/mobile/v1/directory/*、/file/*、/upload/*）

本文记录 `entry/src/main/ets/pages/FilesPage.ets` 与其服务层 `entry/src/main/ets/service/ApiFiles.ets`
实际使用的宿主端点、入参、出参与错误码。字段名与宿主实现保持一致
（宿主源码：`dsh-mobile-plugin/lib/mobile/directory-listing.js`、`file-read.js`、`file-stat.js`、
`file-ops.js`、`uploads.js`、`drive-roots.js`，路由在 `lib/routes/mobile-api.js`）。

打开文件页的入口有两处：首页 ☰ 工具菜单（无参数，落在默认根），以及聊天页菜单（无参数）。
`FilesPage` 只依赖 `appState.api.raw`，不依赖 sessionId。

## 0. 通用约定

- 基础路径：`/api/mobile/v1`，客户端走 `appState.api.raw.get(path, query)` / `.post(path, payload, query)`。
- **私有路径不进 URL**：涉及具体文件路径的请求一律走 POST body，或走 `X-Dsh-Params` 信封
  （`DshClient` 已封好）。只有 `/directory/listing` 用 `?path=` 查询串 —— 它列的是目录名，
  不泄漏文件内容。
- 失败返回 `{ ok:false, error:{ code, message } }`，`DshClient` 抛成 `RpcError`；
  `ApiFiles.filesErrorText()` 按 `code` 翻成中文。
- **权限拒绝优先解释**：`filesErrorText()` 第一件事就是 `Permission.fromError(err)`，命中
  403 `permission-denied` 时返回 `Permission.explain()` 的整句，例如
  `当前档位「只读」不含「写文件」，请在电脑端提权。`（`Permission.bitName('files.write')`
  给的是中文名「写文件」）。`GitPage` / `WorkspacesPage` 走各自的 `gitErrorText()` /
  `workspaceErrorText()`，同样在最前面接了这一段。

## 1. 端点总表

| # | 方法 | 路径 | 关键入参 | 关键出参 | 页面用途 |
|---|------|------|----------|----------|----------|
| 1 | GET | `/directory/roots` | – | `roots[].name/path` | 起始位置：盘符 / 挂载卷 |
| 2 | GET | `/directory/listing` | `path?`（query） | `listing.path/home/crumbs[]/entries[]/truncated` | 主列表 + 面包屑 |
| 3 | POST | `/file/stat` | `path` | `size` | 只看大小，不取字节 |
| 4 | POST | `/file/read` | `path` | `content`（见 §3） | 文本预览 |
| 5 | POST | `/file/create` | `path`,`content` | `path` | 新建文件 |
| 6 | POST | `/file/delete` | `path` | – | 删除文件 |
| 7 | POST | `/file/rename` | `path`,`name` | `path` | 改名 |
| 8 | POST | `/upload/begin` | `name`,`size`,`destDir` | `uploadId`,`chunkSize` | 分片上传开始 |
| 9 | POST | `/upload/chunk` | `uploadId`,`index`,`base64` | – | 分片 |
| 10 | POST | `/upload/finish` | `uploadId` | `path`,`size` | 收尾，落在收件目录 |
| 11 | POST | `/upload/abort` | `uploadId` | – | 取消，清理临时分片 |

## 2. 列目录为什么用 `directory/listing` 而不是 `directory/list`

`/directory/list` 只列「进得去」的目录，字段形状跟着宿主 browse 后端变。文件浏览器要的是
`directory-listing.js` 这份稳定形状：每条都带 `kind`（`folder` / `file`）、`size`、`modified`、
`hidden`。所以 `ApiFiles.listDir` 固定打 `/directory/listing`。

`kind === 'folder'` 映射成 `FileEntry.isDir`；`crumbs` 是绝对路径数组，直接驱动面包屑，
不需要客户端自己拼路径分隔符（宿主是 Windows，但客户端的 `isAbsolutePath` 同时认 `\` 与 `/`）。

## 3. `/file/read` 的真实形状（重要）

宿主 `/file/read` 是 **POST `{ path }`**，而且 200 回来的是**文件原始字节** —— 协议 v2 下是
`x-dsh-proto: 2` 的加密分块信封（见 `lib/mobile/session-file.js` 的 `sendFileBytes`），不是 JSON 信封。
`DshClient` 只会解 JSON，所以这条目前只能兼容「宿主将来加一层 JSON 文本包装」的形状：

- 回包里有 `content` → 正常渲染。
- 没有 `content` → `ApiFiles.readText` 抛一句人话，`FilesPage` 降级成「只看大小」。

这是**已知缺口**，不是可以糊过去的地方；补它需要在 `net/Http.ets` 里加一条「不做信封解析、
直接收字节」的通路，并按 `v2|down|file|<path>|<ts>|<nonce>|<序号>` 逐块解 AAD。

## 4. 分片上传

手机侧的文件由 `@kit.CoreFileKit` 的 `picker.DocumentViewPicker` 选，拿到的是 `file://` URI；
`ApiFiles.upload` 读成 base64 后按 `chunkSize` 切块。

- `begin` 拿 `uploadId`，**必须**把 `destDir` 带上去 —— 宿主把文件落在指定目录，不是随便找个地方。
- 分片顺序即 `index`，从 0 递增；`chunk` 不返回内容，只在失败时抛错。
- 任意一步失败都要 `abort`，否则宿主的临时分片会留在收件目录里。
- 页面上传进度由 `UploadProgress` 回调驱动（已传字节 / 总字节）。

## 5. 权限：哪些操作会被 403

宿主按 `mobile/permissions.js` 的「路由 → 权限位」表逐一判定，**给出的位不在凭据的 permissions
数组里就是 403 `permission-denied`**，不做事后补齐。与文件页相关的：

| 端点 | 需要的位 |
| --- | --- |
| `/directory/roots`、`/directory/listing`、`/file/stat`、`/file/read` | `files.read` |
| `/file/create`、`/file/delete`、`/file/rename` | `files.write` |
| `/upload/begin`、`/upload/chunk`、`/upload/finish`、`/upload/abort` | `transfer` |

三档展开（`TIERS` 是手写枚举，不是按依赖算出来的）：`readonly` = `[view, files.read]`、
`approve` = `[view, files.read, approve]`、`full` = 全部十位。
所以**只读档下浏览与预览可用**，新建 / 删除 / 改名（缺 `files.write`）与上传（缺 `transfer`）
都是 403；可审批档同样没有 `files.write` / `transfer`，只有 `full` 档能写。
声明层面的依赖是 `files.write → files.read`、`transfer → files.write`，运行时按位独立判定。

403 回包里的 `error.required` / `error.granted` 才是判断依据（message 只有一句中文）；
`DshClient` 把整个 error 对象原文留在 `RpcError.details`，`Permission.fromError()` 解析它，
`Permission.explain()` 给出整句，例如 `当前档位「只读」不含「写文件」，请在电脑端提权。`

## 6. 错误码对照

`filesErrorText()` 现在只认这几个 `code`，其余一律透传 `err.message`（宿主消息本身多数已是中文）：

| code | 含义 | 界面提示 |
| --- | --- | --- |
| `permission-denied` / `permission-unclassified` | 档位不够 | `Permission.explain()` 那句（见 §5） |
| `network` | 连不上宿主 | `连不上电脑，检查网络后再试` |
| `unauthorized` | 凭据失效 / 已吊销 | `凭据失效了，请重新配对` |
| `outside-allowed` / `outside-zone` | 路径不在允许区 | `这个位置不在电脑允许访问的范围里` |
| `missing` / `not-found` | 路径不存在或已被删 | `这个文件已经不在这台电脑上了` |
| 其它 | 未登记 | `err.message`，为空时 `宿主返回 <code>` |

`is-a-directory` / `not-a-directory` / `too-large` / `path-outside-roots` / `upload-not-found`
这些码在**客户端没有单独分支**，靠宿主 message 展示。要单独措辞就在这里加分支，
不要假定它们已经被翻译过。
