import { DshClient, RpcError } from './DshClient';
import { Logger } from '../common/Logger';
import { Parse, SessionRow } from '../model/Session';
import { Permission, PermissionDenial } from './Permission';

const TAG = 'ApiWorkspace';
const P = '/api/mobile/v1';

// ---------------------------------------------------------------------------
// 数据模型：字段名全部照抄宿主（详见 docs/api-workspace.md 的对照表）。
// ArkTS 不允许把对象字面量赋给 Record<string, Object>，所以请求体一律用具名 interface。
// ---------------------------------------------------------------------------

/** 工作区行的 Git 标记（workspaces.js 的 attachGitMarkers 附加，只有带 path 的条目才有）。 */
export interface GitMarker {
  isRepo: boolean;
  root: string;
  branch: string;
  detached: boolean;
}

/** 一个工作区（宿主 workspace.list 条目 + 插件附加 git）。 */
export interface WorkspaceRow {
  workspaceId: string;
  /** 宿主字段叫 title（旧宿主/文档里也可能叫 name，解析时两者都认）。 */
  title: string;
  /** 绝对路径；没有路径的条目是空串。 */
  path: string;
  sessionIds: string[];
  /** = sessionIds.length。 */
  sessionCount: number;
  updatedAt: number;
  gitIsRepo: boolean;
  gitRoot: string;
  gitBranch: string;
  gitDetached: boolean;
}

/** GET /workspaces 的结果。 */
export interface WorkspaceListResult {
  items: WorkspaceRow[];
  revision: string;
  generatedAt: number;
  emptyConfirmed: boolean;
  /** 条件刷新命中（没带 items）时为 true。 */
  unchanged: boolean;
}

/** 会话行里页面关心的那几格（/sessions 的解封结果）。 */
export interface SessionBrief {
  sessionId: string;
  title: string;
  cwd: string;
  pinned: boolean;
  running: boolean;
  blank: boolean;
  pendingInteraction: string;
  updatedAt: number;
  /** 来自请求参数：这次是查的归档列表还是活跃列表。 */
  archived: boolean;
}

/** 目录浏览器的一条。 */
export interface DirEntry {
  name: string;
  path: string;
  hidden: boolean;
  isFolder: boolean;
}

/** 面包屑的一跳。 */
export interface DirCrumb {
  name: string;
  path: string;
}

/** 盘符 / 挂载卷。 */
export interface DirRoot {
  name: string;
  path: string;
}

/** GET /directory/listing 的结果。 */
export interface ListingResult {
  path: string;
  home: string;
  crumbs: DirCrumb[];
  entries: DirEntry[];
  truncated: boolean;
}

/** POST /workspace/create 的结果。 */
export interface CreatedWorkspace {
  workspace: WorkspaceRow;
  /** 宿主说这条是这次新建的（目录早就被采纳过时为 false）。 */
  created: boolean;
}

// --------------------------------------------------------------- 请求体

interface CreateWorkspaceBody {
  path: string;
}

interface WorkspaceIdBody {
  workspaceId: string;
}

interface RenameWorkspaceBody {
  workspaceId: string;
  title: string;
}

interface MoveWorkspaceBody {
  workspaceId: string;
  beforeWorkspaceId?: string;
}

interface MoveSessionBody {
  workspaceId: string;
  sessionId: string;
  beforeSessionId?: string;
}

interface SessionIdBody {
  sessionId: string;
}

interface ArchiveSessionBody {
  sessionId: string;
  stopActivity?: boolean;
}

interface ConfirmBody {
  confirm: boolean;
}

// --------------------------------------------------------------- 解析

function toStrList(v: Object | undefined): string[] {
  const out: string[] = [];
  const list = Parse.arr(v);
  for (let i = 0; i < list.length; i++) {
    const id = Parse.str(list[i]);
    if (id.length > 0) {
      out.push(id);
    }
  }
  return out;
}

/** 宽松解析一条工作区：宿主 workspace.create/rename 只回 { workspaceId, path, title }。 */
export function parseWorkspace(v: Object | undefined): WorkspaceRow {
  const o = Parse.obj(v);
  const git = Parse.obj(o['git']);
  const sessionIds: string[] = toStrList(o['sessionIds']);
  const titleText = Parse.str(o['title']);
  const nameText = Parse.str(o['name']);
  return {
    workspaceId: Parse.str(o['workspaceId']),
    title: titleText.length > 0 ? titleText : nameText,
    path: Parse.str(o['path']),
    sessionIds: sessionIds,
    sessionCount: sessionIds.length,
    updatedAt: Parse.num(o['updatedAt']),
    gitIsRepo: Parse.bool(git['isRepo']),
    gitRoot: Parse.str(git['root']),
    gitBranch: Parse.str(git['branch']),
    gitDetached: Parse.bool(git['detached'])
  };
}

function parseWorkspaceList(raw: Record<string, Object>): WorkspaceListResult {
  const items: WorkspaceRow[] = [];
  const list = Parse.arr(raw['items']);
  for (let i = 0; i < list.length; i++) {
    const row = parseWorkspace(list[i]);
    // 没有 id 的行无法操作（改名/删除/移动都要 workspaceId），直接丢弃。
    if (row.workspaceId.length > 0) {
      items.push(row);
    }
  }
  return {
    items: items,
    revision: Parse.str(raw['revision']),
    generatedAt: Parse.num(raw['generatedAt']),
    emptyConfirmed: Parse.bool(raw['emptyConfirmed']),
    unchanged: Parse.bool(raw['unchanged'])
  };
}

function parseSessionBrief(v: Object, archived: boolean): SessionBrief {
  const row: SessionRow = Parse.sessionRow(v);
  return {
    sessionId: row.sessionId,
    title: row.title,
    cwd: row.cwd,
    pinned: row.pinned,
    running: row.running,
    blank: row.blank,
    pendingInteraction: row.pendingInteraction,
    updatedAt: row.updatedAt,
    archived: archived
  };
}

function parseCrumbs(v: Object | undefined): DirCrumb[] {
  const out: DirCrumb[] = [];
  const list = Parse.arr(v);
  for (let i = 0; i < list.length; i++) {
    const o = Parse.obj(list[i]);
    out.push({ name: Parse.str(o['name']), path: Parse.str(o['path']) });
  }
  return out;
}

function parseEntries(v: Object | undefined): DirEntry[] {
  const out: DirEntry[] = [];
  const list = Parse.arr(v);
  for (let i = 0; i < list.length; i++) {
    const o = Parse.obj(list[i]);
    out.push({
      name: Parse.str(o['name']),
      path: Parse.str(o['path']),
      hidden: Parse.bool(o['hidden']),
      isFolder: Parse.str(o['kind']) === 'folder'
    });
  }
  return out;
}

// --------------------------------------------------------------- 工具

/**
 * 绝对路径判定：Windows 盘符（C:\ / C:/）或 POSIX 根（/）。
 * 宿主 workspace.create 只接受被控端的绝对路径，相对路径会落到它的进程 cwd 上。
 */
export function isAbsolutePath(path: string): boolean {
  const text = path.trim();
  if (text.length === 0) {
    return false;
  }
  if (text.charAt(0) === '/' || text.charAt(0) === '\\') {
    return true;
  }
  if (text.length >= 3 && text.charAt(1) === ':') {
    const ch = text.charAt(0).toLowerCase();
    const sep = text.charAt(2);
    if (ch >= 'a' && ch <= 'z' && (sep === '\\' || sep === '/')) {
      return true;
    }
  }
  return false;
}

/** 错误 → 手机上看得懂的一句话。 */
export function workspaceErrorText(err: Object): string {
  if (err instanceof RpcError) {
    const denial: PermissionDenial | undefined = Permission.fromError(err);
    if (denial !== undefined) {
      return Permission.explain(denial);
    }
    const code = err.code;
    if (code === 'workspace/name-conflict') {
      return '这个名字已经被别的工作区占用了';
    }
    if (code === 'confirm-required') {
      return '这个操作必须二次确认';
    }
    if (code === 'host-workspace-list-degraded') {
      return '宿主没给出工作区清单，请稍后重试';
    }
    if (code === 'network') {
      return '连不上电脑，检查网络后再试';
    }
    if (code === 'unauthorized') {
      return '凭据失效了，请重新配对';
    }
    if (code === 'not-directory') {
      return '这个路径不是文件夹';
    }
    if (code === 'not-found') {
      return '这个路径在电脑上不存在';
    }
    const text = err.message;
    return text.length > 0 ? text : `宿主返回 ${code}`;
  }
  if (err instanceof Error) {
    const text = err.message;
    return text.length > 0 ? text : '未知错误';
  }
  return String(err);
}

/**
 * 工作区 API 封装。
 *
 * 全部走 appState.api.raw（DshClient）；列表响应已被客户端拆过信封，直接读 items。
 */
export class ApiWorkspace {
  private client: DshClient;

  constructor(client: DshClient) {
    this.client = client;
  }

  /** GET /workspaces（fresh=true 时跳过宿主的仓库识别缓存）。 */
  async list(fresh: boolean): Promise<WorkspaceListResult> {
    const query = fresh ? '?fresh=1' : '';
    const raw = await this.client.get(P + '/workspaces', query);
    return parseWorkspaceList(raw);
  }

  /**
   * GET /sessions：会话标题/置顶/运行中都在这里。
   * 宿主单页上限 200，页面最多翻 3 页（600 个会话足够本地侧栏用）。
   */
  async sessions(archived: boolean, fresh: boolean): Promise<SessionBrief[]> {
    const out: SessionBrief[] = [];
    let offset = 0;
    for (let page = 0; page < 3; page++) {
      let query = '?limit=200&offset=' + offset;
      if (archived) {
        query = query + '&archived=1';
      }
      if (fresh) {
        query = query + '&fresh=1';
      }
      const raw = await this.client.get(P + '/sessions', query);
      const items = Parse.arr(raw['items']);
      for (let i = 0; i < items.length; i++) {
        const brief = parseSessionBrief(items[i], archived);
        if (brief.sessionId.length > 0) {
          out.push(brief);
        }
      }
      if (!Parse.bool(raw['hasMore']) || items.length === 0) {
        break;
      }
      offset = offset + items.length;
    }
    Logger.info(TAG, `拉取${archived ? '归档' : '活跃'}会话 ${out.length} 条`);
    return out;
  }

  /** POST /workspace/create { path }：把电脑上的目录采纳为工作区（已存在则返回现有项）。 */
  async createWorkspace(path: string): Promise<CreatedWorkspace> {
    const payload: CreateWorkspaceBody = { path: path };
    const raw = await this.client.post(P + '/workspace/create', payload);
    const result: CreatedWorkspace = {
      workspace: parseWorkspace(raw['workspace']),
      created: Parse.bool(raw['created'])
    };
    return result;
  }

  /** POST /workspace/rename { workspaceId, title }：重名会 400 workspace/name-conflict。 */
  async renameWorkspace(workspaceId: string, title: string): Promise<WorkspaceRow> {
    const payload: RenameWorkspaceBody = { workspaceId: workspaceId, title: title };
    const raw = await this.client.post(P + '/workspace/rename', payload);
    return parseWorkspace(raw['workspace']);
  }

  /** POST /workspace/delete { workspaceId }：只删登记，目录与会话日志都保留。 */
  async deleteWorkspace(workspaceId: string): Promise<void> {
    const payload: WorkspaceIdBody = { workspaceId: workspaceId };
    await this.client.post(P + '/workspace/delete', payload);
  }

  /**
   * POST /workspace/move { workspaceId, beforeWorkspaceId? }：工作区排序。
   * 传当前第一项的 id 就是「置顶」；不传则追加到末尾。
   */
  async moveWorkspace(workspaceId: string, beforeWorkspaceId: string): Promise<void> {
    const payload: MoveWorkspaceBody = { workspaceId: workspaceId };
    if (beforeWorkspaceId.length > 0 && beforeWorkspaceId !== workspaceId) {
      payload.beforeWorkspaceId = beforeWorkspaceId;
    }
    await this.client.post(P + '/workspace/move', payload);
  }

  /** POST /workspace/move-session { workspaceId, sessionId, beforeSessionId? }：会话换工作区。 */
  async moveSession(workspaceId: string, sessionId: string, beforeSessionId: string): Promise<WorkspaceRow> {
    const payload: MoveSessionBody = { workspaceId: workspaceId, sessionId: sessionId };
    if (beforeSessionId.length > 0 && beforeSessionId !== sessionId) {
      payload.beforeSessionId = beforeSessionId;
    }
    const raw = await this.client.post(P + '/workspace/move-session', payload);
    return parseWorkspace(raw['workspace']);
  }

  /** 置顶 / 取消置顶（归档会话不能置顶，宿主会 400 gateway/bad-request）。 */
  async setPinned(sessionId: string, pinned: boolean): Promise<void> {
    const payload: SessionIdBody = { sessionId: sessionId };
    await this.client.post(P + (pinned ? '/workspace/pin-session' : '/workspace/unpin-session'), payload);
  }

  /** 归档会话：移动端唯一的「删除会话」语义，日志保留。running 的会话要带 stopActivity。 */
  async archiveSession(sessionId: string, stopActivity: boolean): Promise<void> {
    const payload: ArchiveSessionBody = { sessionId: sessionId };
    if (stopActivity) {
      payload.stopActivity = true;
    }
    await this.client.post(P + '/workspace/archive-session', payload);
  }

  async unarchiveSession(sessionId: string): Promise<void> {
    const payload: SessionIdBody = { sessionId: sessionId };
    await this.client.post(P + '/workspace/unarchive-session', payload);
  }

  /** POST /workspace/clear-archived { confirm: true } → deleted=N（磁盘上等宿主下次启动才删）。 */
  async clearArchived(): Promise<number> {
    const payload: ConfirmBody = { confirm: true };
    const raw = await this.client.post(P + '/workspace/clear-archived', payload);
    return Parse.num(raw['deleted']);
  }

  /** GET /directory/roots：盘符 / 挂载卷（只有一项时页面不显示这一层）。 */
  async roots(): Promise<DirRoot[]> {
    const raw = await this.client.get(P + '/directory/roots');
    const out: DirRoot[] = [];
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

  /** GET /directory/listing?path=…：path 必须是绝对路径，空串落在电脑主目录。 */
  async listing(path: string): Promise<ListingResult> {
    const query = path.length > 0 ? '?path=' + encodeURIComponent(path) : '';
    const raw = await this.client.get(P + '/directory/listing', query);
    const listing = Parse.obj(raw['listing']);
    const result: ListingResult = {
      path: Parse.str(listing['path']),
      home: Parse.str(listing['home']),
      crumbs: parseCrumbs(listing['crumbs']),
      entries: parseEntries(listing['entries']),
      truncated: Parse.bool(listing['truncated'])
    };
    return result;
  }
}