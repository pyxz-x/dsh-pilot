import { DshClient, RpcError } from './DshClient';
import { Logger } from '../common/Logger';
import { ApiFiles, DirListing, DirRootRow } from './ApiFiles';
import { Permission, PermissionDenial } from './Permission';

const TAG = 'ApiBrowse';
const P = '/api/mobile/v1';

// ---------------------------------------------------------------------------
// 目录选择器的数据层。
//
// 宿主回包沿用 ApiFiles 已经解析过的那份契约，这里不重复实现：
//   GET  /directory/roots              → { ok, roots: [{ name, path, hidden }] }
//   GET  /directory/listing?path=…     → { ok, listing: { path, home, crumbs, entries, truncated } }
//   POST /directory/create { path }    → { ok }（新建目录）
// 注意 roots 的字段叫 name（不是 label），listing 整块嵌在 `listing` 键下，
// entries[i].kind === 'folder' 才是目录。
// ---------------------------------------------------------------------------

/**
 * 目录选择器的根入口（盘符 / 主目录等顶层位置）。
 *
 * 与 ApiFiles.DirRootRow 同源，只是把宿主的 `name` 改叫 UI 用的 `label`
 * （name 缺省时退回 path，避免列表里出现空标题）。
 */
export interface BrowseRoot {
  path: string;
  label: string;
}

/** POST /directory/create 的请求体；宿主读 body.path（要创建的完整路径）。 */
interface CreateDirBody {
  path: string;
}

/**
 * 把目录操作的失败翻成一句能给用户看的中文。
 *
 * 口径照抄 ApiFiles.filesErrorText（同一套宿主错误码 + Permission 解释），
 * 只有 missing/not-found 换成「目录」的说法——文件浏览器那句「这个文件已经不在
 * 这台电脑上了」在选目录的场景里是错的。
 */
export function browseErrorText(err: Object): string {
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
      return '这个目录已经不在这台电脑上了';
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
 * 目录选择器的服务层。
 *
 * 用组合而不是继承 ApiFiles：roots / listing 的解析（尤其 listing 嵌在 `listing`
 * 键下、kind === 'folder' 才算目录）已经在 ApiFiles 里写死了，重复实现只会漂移。
 * 这里只补两件事：roots 的 name → label 映射、/directory/create。
 *
 * 构造方式与 ApiFiles 一致：`new ApiBrowse(appState.api.raw)`。
 */
export class ApiBrowse {
  private client: DshClient;
  private files: ApiFiles;

  constructor(client: DshClient) {
    this.client = client;
    this.files = new ApiFiles(client);
  }

  /** 底层 client，调用方还要发别的请求时用。 */
  get raw(): DshClient {
    return this.client;
  }

  /**
   * GET /directory/roots：Windows 上是各盘符，其余平台是主目录等入口。
   * 真实回包 `{ ok, roots: [{ name, path, hidden }] }`，ApiFiles.roots 已解成 DirRootRow。
   */
  async roots(): Promise<BrowseRoot[]> {
    const rows: DirRootRow[] = await this.files.roots();
    const out: BrowseRoot[] = [];
    for (let i = 0; i < rows.length; i++) {
      const row: DirRootRow = rows[i];
      const label = row.name.length > 0 ? row.name : row.path;
      out.push({ path: row.path, label: label });
    }
    Logger.debug(`${TAG} roots 命中 ${out.length} 个入口`);
    return out;
  }

  /**
   * GET /directory/listing?path=…：回包 `{ ok, listing: {...} }`，
   * 形状直接复用 ApiFiles.DirListing（path / home / crumbs / entries / truncated）。
   * path 传空串时宿主回主目录。
   */
  async listing(path: string): Promise<DirListing> {
    return await this.files.listDir(path);
  }

  /**
   * POST /directory/create { path }：在宿主上新建一个目录。
   *
   * 回包没有可用的新路径，调用方用自己拼的 path 重新列一遍即可。
   */
  async createDir(path: string): Promise<void> {
    const target = path.trim();
    if (target.length === 0) {
      throw new Error('目录路径不能为空');
    }
    const payload: CreateDirBody = { path: target };
    await this.client.post(P + '/directory/create', payload);
    Logger.info(`${TAG} 新建目录成功：${target}`);
  }
}
