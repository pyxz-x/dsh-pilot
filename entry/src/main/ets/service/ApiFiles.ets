import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { DshClient, RpcError } from './DshClient';
import { Logger } from '../common/Logger';
import { Parse } from '../model/Session';
import { Permission, PermissionDenial } from './Permission';

const TAG = 'ApiFiles';
const P = '/api/mobile/v1';
/** 宿主 upload/begin 的默认切片（uploads.js: CHUNK_BYTES = 256 KiB）。 */
const DEFAULT_CHUNK: number = 256 * 1024;

// ---------------------------------------------------------------------------
// 数据模型：字段名照抄宿主（lib/mobile/directory-listing.js、file-read.js、uploads.js）。
// ArkTS 不允许把对象字面量塞进 Record<string, Object>，所以请求体一律具名 interface。
// ---------------------------------------------------------------------------

/** 盘符 / 挂载卷（GET /directory/roots 的 roots[i]，drive-roots.js 的盘符形状）。 */
export interface DirRootRow {
  name: string;
  path: string;
}

/** 面包屑的一跳（/directory/listing 的 listing.crumbs[i]）。 */
export interface DirCrumb {
  name: string;
  path: string;
}

/** 目录里的一条（listing.entries[i]：kind 为 'folder' | 'file'，file 才带 size/modified）。 */
export interface FileEntry {
  name: string;
  path: string;
  isDir: boolean;
  /** 目录为 0；断链 / 权限不足时宿主也不给，同样落 0。 */
  size: number;
  /** mtime 毫秒；宿主缺省时 0。 */
  modified: number;
  hidden: boolean;
}

/** GET /directory/listing 的结果。 */
export interface DirListing {
  path: string;
  home: string;
  crumbs: DirCrumb[];
  entries: FileEntry[];
  truncated: boolean;
}

/** POST /file/stat 的结果（只回 { ok, size }）。 */
export interface FileStatResult {
  path: string;
  size: number;
}

/** 文本读取结果。宿主目前回的是**字节流**，见 readText 的注释。 */
export interface FileText {
  content: string;
  truncated: boolean;
  bytes: number;
  binary: boolean;
}

/** POST /upload/begin 的结果。 */
export interface UploadStarted {
  uploadId: string;
  chunkSize: number;
  maxChunkSize: number;
}

/** POST /upload/finish 的结果。 */
export interface UploadFinished {
  path: string;
  name: string;
  bytes: number;
}

/** 上传进度回调：已发字节 / 总字节（总字节未知时是 0）。 */
export type UploadProgress = (sent: number, total: number) => void;

// ------------------------------------------------------------------ 请求体

interface PathBody {
  path: string;
}

interface CreateFileBody {
  path: string;
  content: string;
}

/** 改名用 { path, name }（file-ops.js handleFileRename 读的是 body.name）。 */
interface RenameFileBody {
  path: string;
  name: string;
}

/** upload/begin 的请求体；destPath 缺省 = 电脑收件目录（~/.dsh/mobile-inbox/日期）。 */
interface UploadBeginBody {
  name: string;
  size?: number;
  destPath?: string;
}

interface UploadChunkBody {
  uploadId: string;
  index: number;
  data: string;
}

interface UploadIdBody {
  uploadId: string;
}

/** 把失败翻成一句能给用户看的中文（宿主的中文错误原样透传）。 */
export function filesErrorText(err: Object): string {
  if (err instanceof RpcError) {
    const denial: PermissionDenial | undefined = Permission.fromError(err);
    if (denial !== undefined) {
      return Permission.explain(denial);
    }
    const code = err.code;
    if (code === 'network') {
      return '连不上电脑，检查网络后再试';
    }
    if (code === 'unauthorized') {
      return '凭据失效了，请重新配对';
    }
    if (code === 'outside-allowed' || code === 'outside-zone') {
      return '这个位置不在电脑允许访问的范围里';
    }
    if (code === 'missing' || code === 'not-found') {
      return '这个文件已经不在这台电脑上了';
    }
    const text = err.message;
    return text.length > 0 ? text : `宿主返回 ${code}`;
  }
  if (err instanceof Error) {
    const text = err.message;
    return text.length > 0 ? text : '未知错误';
  }
  return '未知错误';
}

/**
 * 业务层：手机侧的文件浏览 / 编辑 / 上传。
 *
 * 用 `new ApiFiles(appState.api.raw)` 创建（页面里这么写），与 ApiWorkspace 一致：
 * 构造器只收 DshClient，宿主的地址、密钥、校时都留在这一个 client 上。
 */
export class ApiFiles {
  private client: DshClient;

  constructor(client: DshClient) {
    this.client = client;
  }

  get raw(): DshClient {
    return this.client;
  }

  /** GET /directory/roots：盘符 / 挂载卷（Windows 回真实存在的盘符）。 */
  async roots(): Promise<DirRootRow[]> {
    const raw = await this.client.get(P + '/directory/roots');
    const out: DirRootRow[] = [];
    const list = Parse.arr(raw['roots']);
    for (let i = 0; i < list.length; i++) {
      const o = Parse.obj(list[i]);
      const path = Parse.str(o['path']);
      if (path.length > 0) {
        out.push({ name: Parse.str(o['name']), path: path });
      }
    }
    return out;
  }

  /**
   * GET /directory/listing?path=…：文件与文件夹都列、带类型 / 大小 / 修改时间。
   *
   * 这里**没有**用 /directory/list：那条只列「进得去」的目录、字段形状跟着宿主 browse 后端
   * 变，文件浏览器需要的是 directory-listing.js 这份稳定形状（kind / size / modified）。
   */
  async listDir(path: string): Promise<DirListing> {
    const query = path.trim().length > 0 ? '?path=' + encodeURIComponent(path.trim()) : '';
    const raw = await this.client.get(P + '/directory/listing', query);
    const listing = Parse.obj(raw['listing']);
    const entries: FileEntry[] = [];
    const rows = Parse.arr(listing['entries']);
    for (let i = 0; i < rows.length; i++) {
      const o = Parse.obj(rows[i]);
      const p = Parse.str(o['path']);
      if (p.length === 0) {
        continue;
      }
      entries.push({
        name: Parse.str(o['name']),
        path: p,
        isDir: Parse.str(o['kind']) === 'folder',
        size: Parse.num(o['size']),
        modified: Parse.num(o['modified']),
        hidden: Parse.bool(o['hidden'])
      });
    }
    const crumbs: DirCrumb[] = [];
    const rawCrumbs = Parse.arr(listing['crumbs']);
    for (let i = 0; i < rawCrumbs.length; i++) {
      const c = Parse.obj(rawCrumbs[i]);
      crumbs.push({ name: Parse.str(c['name']), path: Parse.str(c['path']) });
    }
    return {
      path: Parse.str(listing['path']),
      home: Parse.str(listing['home']),
      crumbs: crumbs,
      entries: entries,
      truncated: Parse.bool(listing['truncated'])
    };
  }

  /** POST /file/stat { path } → { ok, size }。只问大小，不取字节。 */
  async stat(path: string): Promise<FileStatResult> {
    const payload: PathBody = { path: path };
    const raw = await this.client.post(P + '/file/stat', payload);
    return { path: path, size: Parse.num(raw['size']) };
  }

  /**
   * 读文本。
   *
   * 宿主 `/file/read` 是 **POST { path }**，而且 200 回来的是**文件原始字节**（协议 v2 下还是
   * `x-dsh-proto: 2` 的加密分块信封，见 mobile/session-file.js 的 sendFileBytes）——不是 JSON
   * 信封。DshClient 只能解 JSON，所以这条目前只能兼容「宿主将来加一层 JSON 文本包装」的形状：
   * 没有 `content` 字段就抛一句人话，页面降级成「只看大小」。
   */
  async readText(path: string): Promise<FileText> {
    const payload: PathBody = { path: path };
    const raw = await this.client.post(P + '/file/read', payload);
    const content = raw['content'];
    if (content === undefined || content === null) {
      Logger.warn(TAG, '/file/read 回的不是 JSON 文本包装');
      throw new Error('宿主这次回的是文件原始字节（加密分块），App 当前只能解 JSON，文本预览暂不可用');
    }
    return {
      content: Parse.str(content),
      truncated: Parse.bool(raw['truncated']),
      bytes: Parse.num(raw['bytes']),
      binary: Parse.bool(raw['binary'])
    };
  }

  /** POST /file/create { path, content }：新建（或整份写入）一个文件。 */
  async createFile(path: string, content: string): Promise<string> {
    const payload: CreateFileBody = { path: path, content: content };
    const raw = await this.client.post(P + '/file/create', payload);
    const saved = Parse.str(raw['path']);
    return saved.length > 0 ? saved : path;
  }

  /** POST /file/delete { path }：删一个文件（目录宿主会拒）。 */
  async deleteFile(path: string): Promise<void> {
    const payload: PathBody = { path: path };
    await this.client.post(P + '/file/delete', payload);
  }

  /**
   * POST /file/rename { path, name }：`name` 必须是**单个文件名**（不含分隔符）。
   * 返回新路径（宿主回的 path 就是改名后的绝对路径）。
   */
  async rename(path: string, name: string): Promise<string> {
    const payload: RenameFileBody = { path: path, name: name };
    const raw = await this.client.post(P + '/file/rename', payload);
    const saved = Parse.str(raw['path']);
    return saved.length > 0 ? saved : path;
  }

  // ---------------------------------------------------------------- 上传

  /**
   * 手机上选中的文件 → 电脑。
   *
   * 协议（lib/mobile/uploads.js，json wire）：
   *  begin  POST /upload/begin  { name, size?, destPath? } → { uploadId, chunkSize, maxChunkSize }
   *  chunk  POST /upload/chunk  { uploadId, index, data(base64) }，index 必须从 0 顺序递增
   *  finish POST /upload/finish { uploadId } → { path, name, bytes }
   *  abort  POST /upload/abort  { uploadId }（失败时尽力调用）
   *
   * destPath 为空 = 电脑固定收件目录（~/.dsh/mobile-inbox/<日期>/）；给了就必须是绝对路径
   * 且落在宿主允许写的范围（工作区 / 会话项目目录），否则 begin 直接 403 outside-allowed。
   */
  async upload(localUri: string, fileName: string, destDir: string, onProgress: UploadProgress): Promise<UploadFinished> {
    const file = fileIo.openSync(localUri, fileIo.OpenMode.READ_ONLY);
    let uploadId = '';
    try {
      let total = 0;
      try {
        total = fileIo.statSync(localUri).size;
      } catch (e) {
        total = 0;
      }
      const started = await this.uploadBegin(fileName, total, destDir);
      uploadId = started.uploadId;
      const chunkSize = started.chunkSize > 0 ? started.chunkSize : DEFAULT_CHUNK;
      const helper = new util.Base64Helper();
      const buffer = new ArrayBuffer(chunkSize);
      let index = 0;
      let sent = 0;
      for (;;) {
        const read = fileIo.readSync(file.fd, buffer);
        if (read <= 0) {
          break;
        }
        const bytes = new Uint8Array(buffer.slice(0, read));
        const data = helper.encodeToStringSync(bytes);
        await this.uploadChunk(uploadId, index, data);
        index++;
        sent += read;
        onProgress(sent, total);
      }
      return await this.uploadFinish(uploadId);
    } catch (err) {
      if (uploadId.length > 0) {
        await this.uploadAbort(uploadId);
      }
      throw new Error(err instanceof Error ? err.message : String(err));
    } finally {
      fileIo.closeSync(file);
    }
  }

  /** POST /upload/begin：拿到 uploadId 与分片大小。 */
  async uploadBegin(name: string, size: number, destDir: string): Promise<UploadStarted> {
    const payload: UploadBeginBody = { name: name };
    if (size > 0) {
      payload.size = size;
    }
    const dir = destDir.trim();
    if (dir.length > 0) {
      payload.destPath = dir;
    }
    const raw = await this.client.post(P + '/upload/begin', payload);
    const uploadId = Parse.str(raw['uploadId']);
    if (uploadId.length === 0) {
      throw new Error('宿主没有返回 uploadId');
    }
    return {
      uploadId: uploadId,
      chunkSize: Parse.num(raw['chunkSize']),
      maxChunkSize: Parse.num(raw['maxChunkSize'])
    };
  }

  /** POST /upload/chunk：一片 base64，index 从 0 起必须严格顺序。 */
  async uploadChunk(uploadId: string, index: number, base64: string): Promise<void> {
    const payload: UploadChunkBody = { uploadId: uploadId, index: index, data: base64 };
    await this.client.post(P + '/upload/chunk', payload);
  }

  /** POST /upload/finish：收口落盘，返回最终远端路径。 */
  async uploadFinish(uploadId: string): Promise<UploadFinished> {
    const payload: UploadIdBody = { uploadId: uploadId };
    const raw = await this.client.post(P + '/upload/finish', payload);
    return {
      path: Parse.str(raw['path']),
      name: Parse.str(raw['name']),
      bytes: Parse.num(raw['bytes'])
    };
  }

  /** POST /upload/abort：放弃这次上传（尽力而为，失败不抛）。 */
  async uploadAbort(uploadId: string): Promise<void> {
    const payload: UploadIdBody = { uploadId: uploadId };
    try {
      await this.client.post(P + '/upload/abort', payload);
    } catch (err) {
      Logger.warn(TAG, `abort 失败：${filesErrorText(err instanceof Error ? err as Object : err as Object)}`);
    }
  }
}