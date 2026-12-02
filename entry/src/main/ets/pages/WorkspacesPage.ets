import { promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import {
  ApiWorkspace, CreatedWorkspace, DirCrumb, DirEntry, DirRoot, ListingResult,
  SessionBrief, WorkspaceListResult, WorkspaceRow, isAbsolutePath, workspaceErrorText
} from '../service/ApiWorkspace';

const TAG = 'WorkspacesPage';
/** appState.init() 最多等 6 秒（60 × 100ms）。 */
const MAX_BOOT_TRIES: number = 60;
/** 已归档视图里提示用的删除语，与宿主 archive-clean.js 的行为一致。 */

/**
 * 跳转聊天页的路由参数。
 * Index 的 pageMap 用 paramStr(param, 'sessionId' | 'title') 取值，所以字段名必须一致。
 */
export interface ChatRouteParam {
  sessionId: string;
  title: string;
}

/** 底部动作弹层里的一行（@Builder 只收一个参数，所以打包成具名接口）。 */
interface ActionRowParam {
  label: string;
  color: ResourceColor;
  onTap: () => void;
}

function toast(message: string): void {
  promptAction.showToast({ message: message, duration: 2500 });
}

/** 取路径最后一段（没有 title 的工作区用它兜底显示名字）。 */
function basenameOf(path: string): string {
  const text = path.trim();
  if (text.length === 0) {
    return '';
  }
  let end = text.length;
  while (end > 0) {
    const ch = text.charAt(end - 1);
    if (ch === '/' || ch === '\\') {
      end--;
    } else {
      break;
    }
  }
  let start = end;
  while (start > 0) {
    const ch = text.charAt(start - 1);
    if (ch === '/' || ch === '\\') {
      break;
    }
    start--;
  }
  return text.substring(start, end);
}

/** 相对时间：刚刚 / N 分钟前 / N 小时前 / N 天前 / N 个月前 / N 年前。 */
function relativeTime(at: number, now: number): string {
  if (at <= 0) {
    return '';
  }
  const diff: number = now - at;
  if (diff < 60000) {
    return '刚刚';
  }
  const minute: number = Math.floor(diff / 60000);
  if (minute < 60) {
    return `${minute} 分钟前`;
  }
  const hour: number = Math.floor(minute / 60);
  if (hour < 24) {
    return `${hour} 小时前`;
  }
  const day: number = Math.floor(hour / 24);
  if (day < 30) {
    return `${day} 天前`;
  }
  const month: number = Math.floor(day / 30);
  if (month < 12) {
    return `${month} 个月前`;
  }
  return `${Math.floor(month / 12)} 年前`;
}

/**
 * 工作区管理页。
 *
 * 由 Index 的 NavDestination 包裹（隐藏标题栏、背景 Theme.bgBase），页面自己画顶部栏。
 * 数据源：GET /workspaces（工作区） + GET /sessions（会话标题/置顶/运行中）。
 * 路由：'chat'（{ sessionId, title }）。
 */
@Component
export struct WorkspacesPage {
  nav: NavPathStack = new NavPathStack();

  // ------------------------------------------------------------ 页面状态
  @State booted: boolean = false;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State error: string = '';
  @State hostCount: number = 0;

  @State workspaces: WorkspaceRow[] = [];
  @State sessions: SessionBrief[] = [];
  @State archivedSessions: SessionBrief[] = [];
  /** true = 已归档视图（清空已归档 / 取消归档在这里）。 */
  @State archivedView: boolean = false;
  @State expandedIds: string[] = [];
  @State nowMs: number = Date.now();
  /** 有写操作在飞：防重复点击。 */
  @State busy: boolean = false;
  /** 正在处理的那一行（工作区 id 或会话 id），用来局部显示「处理中」。 */
  @State busyId: string = '';

  // ------------------------------------------------------------ 新建弹层
  @State showNew: boolean = false;
  @State newPath: string = '';
  @State newName: string = '';
  @State creating: boolean = false;
  @State browseOpen: boolean = false;
  @State dirPath: string = '';
  @State dirHome: string = '';
  @State dirCrumbs: DirCrumb[] = [];
  @State dirEntries: DirEntry[] = [];
  @State dirRoots: DirRoot[] = [];
  @State dirLoading: boolean = false;
  @State dirError: string = '';

  // ------------------------------------------------------------ 改名弹层
  @State showRename: boolean = false;
  @State renameId: string = '';
  @State renameInput: string = '';
  @State renaming: boolean = false;

  // ------------------------------------------------------------ 动作弹层
  /** 打开「⋯」菜单的工作区 id，空串 = 关闭。 */
  @State wsActionId: string = '';
  /** 打开动作菜单的会话 id，空串 = 关闭。 */
  @State sessionActionId: string = '';

  // ------------------------------------------------------------ 半模态（六个弹层共用一个 bindSheet）
  /** 半模态开关：一个组件只能挂一个 bindSheet，所以六个弹层共用这一对状态。 */
  @State sheetOpen: boolean = false;
  /** 内容分发：'' 关闭 / 'new' / 'rename' / 'wsAction' / 'sessionAction' / 'moveSession' / 'moveTarget'。 */
  @State sheetKind: string = '';

  /** 移动会话流程：'' 关闭 / 'session' 选会话 / 'target' 选目标工作区。 */
  @State moveStep: string = '';
  @State moveSourceWsId: string = '';
  @State moveSessionId: string = '';

  private bootTries: number = 0;
  private loadingNow: boolean = false;

  aboutToAppear(): void {
    this.waitBoot(0);
  }

  // ------------------------------------------------------------ 启动与加载

  /** appState 不在状态管理里，只能自己轮询等它初始化完。 */
  private waitBoot(attempt: number): void {
    if (appState.loaded) {
      this.booted = true;
      this.hostCount = appState.hosts.length;
      this.load(false, false);
      return;
    }
    if (attempt >= MAX_BOOT_TRIES) {
      Logger.warn(`${TAG} 等 appState.init 超时`);
      this.booted = true;
      this.loading = false;
      this.error = '应用状态没初始化完，下拉刷新再试';
      return;
    }
    setTimeout(() => {
      this.waitBoot(attempt + 1);
    }, 100);
  }

  private client(): ApiWorkspace | undefined {
    const api = appState.api;
    if (api === undefined) {
      return undefined;
    }
    return new ApiWorkspace(api.raw);
  }

  /**
   * 拉工作区 + 会话。
   * fresh=true 跳过宿主侧缓存（写后刷新 / 下拉刷新）；失败保留旧数据只提示。
   */
  private async load(fresh: boolean, announce: boolean): Promise<void> {
    if (this.loadingNow) {
      this.refreshing = false;
      return;
    }
    const api = this.client();
    if (api === undefined) {
      this.booted = true;
      this.loading = false;
      this.hostCount = 0;
      return;
    }
    this.loadingNow = true;
    this.hostCount = appState.hosts.length;
    if (fresh) {
      this.refreshing = true;
    } else if (this.workspaces.length === 0) {
      this.loading = true;
    }
    try {
      const listResult: WorkspaceListResult = await api.list(fresh);
      const active: SessionBrief[] = await api.sessions(false, fresh);
      const archived: SessionBrief[] = await api.sessions(true, fresh);
      // 全部算完再一次性赋值，避免列表在中间态里闪。
      this.workspaces = listResult.items;
      this.sessions = active;
      this.archivedSessions = archived;
      this.nowMs = Date.now();
      this.error = '';
      // 已经不存在的工作区从展开集合里剔掉。
      const kept: string[] = [];
      for (let i = 0; i < this.workspaces.length; i++) {
        if (this.isExpanded(this.workspaces[i].workspaceId)) {
          kept.push(this.workspaces[i].workspaceId);
        }
      }
      this.expandedIds = kept;
    } catch (err) {
      this.error = workspaceErrorText(err);
      Logger.warn(`${TAG} 拉取工作区失败：${this.error}`);
      if (announce) {
        toast(`加载失败：${this.error}`);
      }
    } finally {
      this.loadingNow = false;
      this.loading = false;
      this.refreshing = false;
    }
  }

  // ------------------------------------------------------------ 查表工具

  private isExpanded(workspaceId: string): boolean {
    for (let i = 0; i < this.expandedIds.length; i++) {
      if (this.expandedIds[i] === workspaceId) {
        return true;
      }
    }
    return false;
  }

  private toggleExpand(workspaceId: string): void {
    const next: string[] = [];
    let found = false;
    for (let i = 0; i < this.expandedIds.length; i++) {
      if (this.expandedIds[i] === workspaceId) {
        found = true;
      } else {
        next.push(this.expandedIds[i]);
      }
    }
    if (!found) {
      next.push(workspaceId);
    }
    animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
      this.expandedIds = next;
    });
  }

  private workspaceTitle(ws: WorkspaceRow): string {
    if (ws.title.length > 0) {
      return ws.title;
    }
    const base = basenameOf(ws.path);
    return base.length > 0 ? base : '未命名工作区';
  }

  private activeBriefOf(sessionId: string): SessionBrief | undefined {
    for (let i = 0; i < this.sessions.length; i++) {
      if (this.sessions[i].sessionId === sessionId) {
        return this.sessions[i];
      }
    }
    return undefined;
  }

  private archivedBriefOf(sessionId: string): SessionBrief | undefined {
    for (let i = 0; i < this.archivedSessions.length; i++) {
      if (this.archivedSessions[i].sessionId === sessionId) {
        return this.archivedSessions[i];
      }
    }
    return undefined;
  }

  /** 该工作区里的活跃会话（顺序照宿主 sessionIds）。 */
  private sessionsOf(ws: WorkspaceRow): SessionBrief[] {
    const out: SessionBrief[] = [];
    for (let i = 0; i < ws.sessionIds.length; i++) {
      const brief = this.activeBriefOf(ws.sessionIds[i]);
      if (brief !== undefined) {
        out.push(brief);
      }
    }
    return out;
  }

  private pinnedCountOf(ws: WorkspaceRow): number {
    let count = 0;
    for (let i = 0; i < ws.sessionIds.length; i++) {
      const brief = this.activeBriefOf(ws.sessionIds[i]);
      if (brief !== undefined && brief.pinned) {
        count++;
      }
    }
    return count;
  }

  private wsOfSession(sessionId: string): string {
    for (let i = 0; i < this.workspaces.length; i++) {
      const ids: string[] = this.workspaces[i].sessionIds;
      for (let k = 0; k < ids.length; k++) {
        if (ids[k] === sessionId) {
          return this.workspaces[i].workspaceId;
        }
      }
    }
    return '';
  }

  private sessionLabel(s: SessionBrief): string {
    if (s.title.length > 0) {
      return s.title;
    }
    return s.blank ? '空白会话' : '未命名会话';
  }

  private sessionMeta(s: SessionBrief, now: number): string {
    const parts: string[] = [];
    if (s.running) {
      parts.push('运行中');
    }
    if (s.pendingInteraction.length > 0) {
      parts.push('需要处理');
    }
    if (s.pinned) {
      parts.push('已置顶');
    }
    const where = basenameOf(s.cwd);
    if (where.length > 0) {
      parts.push(where);
    }
    const time = relativeTime(s.updatedAt, now);
    if (time.length > 0) {
      parts.push(time);
    }
    let text = '';
    for (let i = 0; i < parts.length; i++) {
      text = i === 0 ? parts[i] : `${text} · ${parts[i]}`;
    }
    return text;
  }

  private emptyWorkspace(): WorkspaceRow {
    return {
      workspaceId: '',
      title: '',
      path: '',
      sessionIds: [],
      sessionCount: 0,
      updatedAt: 0,
      gitIsRepo: false,
      gitRoot: '',
      gitBranch: '',
      gitDetached: false
    };
  }

  private workspaceById(id: string): WorkspaceRow {
    for (let i = 0; i < this.workspaces.length; i++) {
      if (this.workspaces[i].workspaceId === id) {
        return this.workspaces[i];
      }
    }
    return this.emptyWorkspace();
  }

  private emptySession(): SessionBrief {
    return {
      sessionId: '',
      title: '',
      cwd: '',
      pinned: false,
      running: false,
      blank: false,
      pendingInteraction: '',
      updatedAt: 0,
      archived: false
    };
  }

  private sessionById(id: string): SessionBrief {
    const active = this.activeBriefOf(id);
    if (active !== undefined) {
      return active;
    }
    const archived = this.archivedBriefOf(id);
    if (archived !== undefined) {
      return archived;
    }
    return this.emptySession();
  }

  // ------------------------------------------------------------ 新建工作区

  private openNew(): void {
    this.newPath = '';
    this.newName = '';
    this.dirError = '';
    this.dirEntries = [];
    this.dirCrumbs = [];
    this.dirPath = '';
    this.showNew = true;
    this.browseOpen = true;
    this.openSheet('new');
    this.refreshRootsAndBrowse();
  }

  private closeNew(): void {
    if (this.creating) {
      return;
    }
    this.showNew = false;
    this.closeSheet();
  }

  /** 打开目录浏览器：先拿盘符，再列电脑主目录。 */
  private async refreshRootsAndBrowse(): Promise<void> {
    if (this.dirLoading) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      this.dirError = '还没有配对电脑';
      return;
    }
    this.dirLoading = true;
    this.dirError = '';
    try {
      const roots: DirRoot[] = await api.roots();
      const listing: ListingResult = await api.listing('');
      const folders: DirEntry[] = [];
      for (let i = 0; i < listing.entries.length; i++) {
        if (listing.entries[i].isFolder) {
          folders.push(listing.entries[i]);
        }
      }
      this.dirRoots = roots;
      this.dirPath = listing.path;
      this.dirHome = listing.home;
      this.dirCrumbs = listing.crumbs;
      this.dirEntries = folders;
      // 落点就是电脑主目录，直接点「创建」也能用。
      if (this.newPath.trim().length === 0) {
        this.newPath = listing.path;
      }
    } catch (err) {
      this.dirError = workspaceErrorText(err);
      Logger.warn(`${TAG} 目录浏览失败：${this.dirError}`);
    } finally {
      this.dirLoading = false;
    }
  }

  private async browse(path: string): Promise<void> {
    if (this.dirLoading) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      this.dirError = '还没有配对电脑';
      return;
    }
    this.dirLoading = true;
    this.dirError = '';
    try {
      const listing: ListingResult = await api.listing(path);
      const folders: DirEntry[] = [];
      for (let i = 0; i < listing.entries.length; i++) {
        if (listing.entries[i].isFolder) {
          folders.push(listing.entries[i]);
        }
      }
      this.dirPath = listing.path;
      this.dirHome = listing.home;
      this.dirCrumbs = listing.crumbs;
      this.dirEntries = folders;
      this.newPath = listing.path;
    } catch (err) {
      this.dirError = workspaceErrorText(err);
    } finally {
      this.dirLoading = false;
    }
  }

  private goUp(): void {
    if (this.dirCrumbs.length >= 2) {
      this.browse(this.dirCrumbs[this.dirCrumbs.length - 2].path);
      return;
    }
    if (this.dirRoots.length > 0) {
      this.browse(this.dirRoots[0].path);
      return;
    }
    toast('已经到最上层了');
  }

  private useCurrentDir(): void {
    if (this.dirPath.length === 0) {
      return;
    }
    this.newPath = this.dirPath;
    toast('已填入这个目录');
  }

  private async createWorkspace(): Promise<void> {
    if (this.creating) {
      return;
    }
    const path = this.newPath.trim();
    if (path.length === 0) {
      toast('先填电脑上的目录，或者从下面的列表里点一个');
      return;
    }
    if (!isAbsolutePath(path)) {
      toast('要填电脑上的绝对路径，例如 G:\\repo');
      return;
    }
    const api = this.client();
    if (api === undefined) {
      toast('还没有配对电脑');
      return;
    }
    const name = this.newName.trim();
    this.creating = true;
    try {
      const created: CreatedWorkspace = await api.createWorkspace(path);
      if (created.workspace.workspaceId.length > 0 && name.length > 0) {
        try {
          await api.renameWorkspace(created.workspace.workspaceId, name);
        } catch (err) {
          toast(`工作区建好了，但改名失败：${workspaceErrorText(err)}`);
        }
      }
      this.showNew = false;
      this.closeSheet();
      await this.load(true, false);
      const label = name.length > 0 ? name : basenameOf(path);
      toast(created.created ? `已新建工作区「${label}」` : '这个目录已经在工作区列表里了');
    } catch (err) {
      toast(`新建失败：${workspaceErrorText(err)}`);
      Logger.warn(`${TAG} 新建工作区失败：${workspaceErrorText(err)}`);
    } finally {
      this.creating = false;
    }
  }

  // ------------------------------------------------------------ 改名 / 删除 / 置顶

  private openRename(ws: WorkspaceRow): void {
    this.wsActionId = '';
    this.renameId = ws.workspaceId;
    this.renameInput = this.workspaceTitle(ws);
    this.showRename = true;
    this.openSheet('rename');
  }

  private closeRename(): void {
    if (this.renaming) {
      return;
    }
    this.showRename = false;
    this.closeSheet();
  }

  private async submitRename(): Promise<void> {
    if (this.renaming) {
      return;
    }
    const title = this.renameInput.trim();
    if (title.length === 0) {
      toast('名字不能为空');
      return;
    }
    const id = this.renameId;
    if (id.length === 0) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    this.renaming = true;
    try {
      await api.renameWorkspace(id, title);
      this.showRename = false;
      this.closeSheet();
      await this.load(true, false);
      toast('已改名');
    } catch (err) {
      toast(`改名失败：${workspaceErrorText(err)}`);
    } finally {
      this.renaming = false;
    }
  }

  private confirmDelete(ws: WorkspaceRow): void {
    const name = this.workspaceTitle(ws);
    const count = ws.sessionCount;
    AlertDialog.show({
      title: '删除工作区',
      message: `删除「${name}」只是移除工作区登记：电脑上的文件夹不动，${count} 个会话的日志也都保留，` +
        `它们会回到「未分组」，仍能在会话列表里找到。确定删除吗？`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: Theme.stateErrorPrimary,
        action: () => {
          this.deleteWorkspace(ws.workspaceId);
        }
      }
    });
  }

  private async deleteWorkspace(workspaceId: string): Promise<void> {
    if (this.busy || workspaceId.length === 0) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    this.busy = true;
    this.busyId = workspaceId;
    try {
      await api.deleteWorkspace(workspaceId);
      this.wsActionId = '';
      this.closeSheet();
      await this.load(true, false);
      toast('已删除工作区');
    } catch (err) {
      toast(`删除失败：${workspaceErrorText(err)}`);
    } finally {
      this.busy = false;
      this.busyId = '';
    }
  }

  /** 「置顶」= 用 POST /workspace/move 把这条排到清单最前面（工作区排序就是宿主清单顺序）。 */
  private async pinWorkspaceToTop(ws: WorkspaceRow): Promise<void> {
    if (this.busy || this.workspaces.length === 0) {
      return;
    }
    const firstId = this.workspaces[0].workspaceId;
    if (firstId === ws.workspaceId) {
      toast('已经在最前面了');
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    this.busy = true;
    this.busyId = ws.workspaceId;
    try {
      await api.moveWorkspace(ws.workspaceId, firstId);
      this.wsActionId = '';
      this.closeSheet();
      await this.load(true, false);
      toast('已置顶到最前');
    } catch (err) {
      toast(`置顶失败：${workspaceErrorText(err)}`);
    } finally {
      this.busy = false;
      this.busyId = '';
    }
  }

  // ------------------------------------------------------------ 会话动作

  private openChat(s: SessionBrief): void {
    const params: ChatRouteParam = { sessionId: s.sessionId, title: this.sessionLabel(s) };
    this.nav.pushPathByName('chat', params);
  }

  private async togglePin(s: SessionBrief): Promise<void> {
    if (this.busy || s.sessionId.length === 0) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    const nextPinned = !s.pinned;
    this.busy = true;
    this.busyId = s.sessionId;
    try {
      await api.setPinned(s.sessionId, nextPinned);
      this.sessionActionId = '';
      this.closeSheet();
      await this.load(true, false);
      toast(nextPinned ? '已置顶' : '已取消置顶');
    } catch (err) {
      toast(`操作失败：${workspaceErrorText(err)}`);
    } finally {
      this.busy = false;
      this.busyId = '';
    }
  }

  /** 归档前：运行中的会话必须二次确认（宿主侧会停掉当前这一轮）。 */
  private archiveSession(s: SessionBrief): void {
    if (s.sessionId.length === 0) {
      return;
    }
    if (s.running) {
      AlertDialog.show({
        title: '会话还在运行',
        message: `「${this.sessionLabel(s)}」正在跑，归档会先停掉它，还没结束的这一轮会丢失。继续吗？`,
        autoCancel: true,
        primaryButton: {
          value: '取消',
          action: () => {
          }
        },
        secondaryButton: {
          value: '停止并归档',
          fontColor: Theme.stateErrorPrimary,
          action: () => {
            this.doArchive(s.sessionId, true);
          }
        }
      });
      return;
    }
    this.doArchive(s.sessionId, false);
  }

  private async doArchive(sessionId: string, stopActivity: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    this.busy = true;
    this.busyId = sessionId;
    try {
      await api.archiveSession(sessionId, stopActivity);
      this.sessionActionId = '';
      this.wsActionId = '';
      this.closeSheet();
      await this.load(true, false);
      toast('已归档');
    } catch (err) {
      toast(`归档失败：${workspaceErrorText(err)}`);
    } finally {
      this.busy = false;
      this.busyId = '';
    }
  }

  private async unarchive(sessionId: string): Promise<void> {
    if (this.busy || sessionId.length === 0) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    this.busy = true;
    this.busyId = sessionId;
    try {
      await api.unarchiveSession(sessionId);
      this.sessionActionId = '';
      this.closeSheet();
      await this.load(true, false);
      toast('已取消归档');
    } catch (err) {
      toast(`取消归档失败：${workspaceErrorText(err)}`);
    } finally {
      this.busy = false;
      this.busyId = '';
    }
  }

  /** 清空已归档：不可恢复，必须二次确认。 */
  private confirmClearArchived(): void {
    const count = this.archivedSessions.length;
    if (count === 0) {
      toast('没有已归档的会话');
      return;
    }
    this.wsActionId = '';
    this.closeSheet();
    AlertDialog.show({
      title: '清空已归档',
      message: `会删除 ${count} 个已归档会话的日志，不可恢复（电脑端下次启动 DSH 时才真正从磁盘删掉）。` +
        '确定全部删除吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '全部删除',
        fontColor: Theme.stateErrorPrimary,
        action: () => {
          this.clearArchived();
        }
      }
    });
  }

  private async clearArchived(): Promise<void> {
    if (this.busy) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    this.busy = true;
    this.busyId = 'clear-archived';
    try {
      const deleted: number = await api.clearArchived();
      this.archivedView = false;
      await this.load(true, false);
      toast(`已清理 ${deleted} 个已归档会话`);
    } catch (err) {
      toast(`清理失败：${workspaceErrorText(err)}`);
    } finally {
      this.busy = false;
      this.busyId = '';
    }
  }

  // ------------------------------------------------------------ 移动会话

  private startMoveFromWorkspace(ws: WorkspaceRow): void {
    this.wsActionId = '';
    if (this.workspaces.length < 2) {
      this.closeSheet();
      toast('只有一个工作区，先新建一个再移动');
      return;
    }
    this.moveSourceWsId = ws.workspaceId;
    this.moveSessionId = '';
    this.moveStep = 'session';
    this.openSheet('moveSession');
  }

  private startMoveFromSession(s: SessionBrief): void {
    this.sessionActionId = '';
    if (this.workspaces.length < 2) {
      this.closeSheet();
      toast('只有一个工作区，先新建一个再移动');
      return;
    }
    this.moveSessionId = s.sessionId;
    this.moveSourceWsId = this.wsOfSession(s.sessionId);
    this.moveStep = 'target';
    this.openSheet('moveTarget');
  }

  private chooseMoveSession(s: SessionBrief): void {
    this.moveSessionId = s.sessionId;
    this.moveStep = 'target';
    this.openSheet('moveTarget');
  }

  private async moveSessionTo(targetId: string): Promise<void> {
    if (this.busy || this.moveSessionId.length === 0 || targetId.length === 0) {
      return;
    }
    const api = this.client();
    if (api === undefined) {
      return;
    }
    const sessionId = this.moveSessionId;
    this.busy = true;
    this.busyId = sessionId;
    try {
      await api.moveSession(targetId, sessionId, '');
      this.moveStep = '';
      this.closeSheet();
      this.moveSessionId = '';
      await this.load(true, false);
      toast('已移动会话');
    } catch (err) {
      toast(`移动失败：${workspaceErrorText(err)}`);
    } finally {
      this.busy = false;
      this.busyId = '';
    }
  }

  private currentMoveWorkspace(): string {
    if (this.moveSessionId.length === 0) {
      return '';
    }
    return this.wsOfSession(this.moveSessionId);
  }

  // ------------------------------------------------------------ 顶部栏 / 统计

  @Builder
  topBar() {
    Row() {
      SymbolGlyph(Icons.back)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('返回')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.nav.pop();
        })
      Column() {
        Text('工作区')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
        Text(`${this.workspaces.length} 个工作区 · ${this.sessions.length} 个会话`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: Theme.gapXs })

      SymbolGlyph(Icons.refresh)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('刷新')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.load(true, true);
        })
      SymbolGlyph(Icons.add)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.brandPrimary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('新建工作区')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.openNew();
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  @Builder
  statsBar() {
    Row() {
      Text(this.archivedView ? `${this.archivedSessions.length} 个已归档会话`
        : '工作区排序会同步回电脑')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
      Blank()
      if (this.archivedView && this.archivedSessions.length > 0) {
        Text('清空')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.stateErrorPrimary)
          .constraintSize({ minHeight: Theme.touchTarget })
          .padding({ left: 8, right: 8 })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.confirmClearArchived();
          })
      }
      Text(this.archivedView ? '返回工作区' : `已归档 (${this.archivedSessions.length})`)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .constraintSize({ minHeight: Theme.touchTarget })
        .padding({ left: 8, right: 2 })
        .accessibilityText(this.archivedView ? '返回工作区列表' : '查看已归档会话')
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        .onClick(() => {
          animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
            this.archivedView = !this.archivedView;
          });
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 4 })
  }

  @Builder
  loadingView() {
    Column() {
      LoadingProgress()
        .width(30)
        .height(30)
        .color(Theme.brandPrimary)
      Text('正在读电脑上的工作区…')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .margin({ top: 10 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  guideView() {
    Column() {
      SymbolGlyph(Icons.lock)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
      Text('还没有配对电脑')
        .fontSize(Theme.fontTitle)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .margin({ top: 12 })
      Text('工作区在电脑上，先扫码配对一台宿主才能管理。')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .textAlign(TextAlign.Center)
        .margin({ top: 6 })
      Button('去配对')
        .type(ButtonType.Capsule)
        .backgroundColor(Theme.brandPrimary)
        .fontColor(Theme.labelOnColor)
        .margin({ top: 18 })
        .onClick(() => {
          this.nav.pushPathByName('pair', '');
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 32, right: 32 })
  }

  @Builder
  emptyView() {
    Column() {
      SymbolGlyph(Icons.folder)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
      Text('还没有工作区，先新建一个')
        .fontSize(Theme.fontTitle)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .margin({ top: 12 })
      Text('工作区就是电脑上的一个文件夹：新建后能在这里改名、排序、归档，这些改动会同步回电脑。')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .textAlign(TextAlign.Center)
        .margin({ top: 6 })
      Button('新建工作区')
        .type(ButtonType.Capsule)
        .backgroundColor(Theme.brandPrimary)
        .fontColor(Theme.labelOnColor)
        .margin({ top: 18 })
        .onClick(() => {
          this.openNew();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 32, right: 32 })
  }

  // ------------------------------------------------------------ 列表

  @Builder
  contentView() {
    Refresh({ refreshing: $$this.refreshing }) {
      Column() {
        if (this.archivedView) {
          this.archivedListView()
        } else if (this.workspaces.length === 0) {
          this.emptyView()
        } else {
          List({ space: Theme.gapSm }) {
            ForEach(this.workspaces, (ws: WorkspaceRow) => {
              ListItem() {
                Column() {
                  Row() {
                    Column() {
                      Row() {
                        if (this.pinnedCountOf(ws) > 0) {
                          SymbolGlyph(Icons.pin)
                            .fontSize(Theme.iconSizeSm)
                            .fontColor([Theme.labelSecondary])
                            .margin({ right: Theme.gapXs })
                        }
                        Text(this.workspaceTitle(ws))
                          .fontSize(Theme.fontBody)
                          .fontColor(Theme.labelPrimary)
                          .fontWeight(FontWeight.Medium)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                        if (ws.gitIsRepo) {
                          Row() {
                            SymbolGlyph(Icons.fork)
                              .fontSize(Theme.iconSizeSm)
                              .fontColor([Theme.stateSuccessPrimary])
                            Text(ws.gitBranch.length > 0 ? ws.gitBranch
                              : (ws.gitDetached ? '游离 HEAD' : 'git'))
                              .fontSize(Theme.fontTiny)
                              .fontColor(Theme.stateSuccessPrimary)
                              .margin({ left: Theme.gapXs })
                              .maxLines(1)
                          }
                          .margin({ left: 6 })
                          .alignItems(VerticalAlign.Center)
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Text(ws.path.length > 0 ? ws.path : '（宿主没给路径）')
                        .fontSize(Theme.fontTiny)
                        .fontColor(Theme.labelSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .margin({ top: 4 })
                        .width('100%')

                      Row() {
                        Text(`${ws.sessionCount} 个会话`)
                          .fontSize(Theme.fontTiny)
                          .fontColor(Theme.labelTertiary)
                        if (this.pinnedCountOf(ws) > 0) {
                          Text(` · 置顶 ${this.pinnedCountOf(ws)}`)
                            .fontSize(Theme.fontTiny)
                            .fontColor(Theme.labelTertiary)
                        }
                        if (this.busyId === ws.workspaceId) {
                          Text(' · 处理中…')
                            .fontSize(Theme.fontTiny)
                            .fontColor(Theme.stateWarnPrimary)
                        }
                      }
                      .margin({ top: 6 })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    .borderRadius(Theme.radiusMd)
                    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                    .onClick(() => {
                      this.toggleExpand(ws.workspaceId);
                    })

                    SymbolGlyph(this.isExpanded(ws.workspaceId) ? Icons.chevronDown : Icons.more)
                      .fontSize(Theme.iconSize)
                      .fontColor([Theme.labelSecondary])
                      .width(Theme.touchTarget)
                      .height(Theme.touchTarget)
                      .accessibilityText('工作区操作')
                      .stateStyles({ pressed: { .opacity(0.6) } })
                      .onClick(() => {
                        this.wsActionId = ws.workspaceId;
                        this.openSheet('wsAction');
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.isExpanded(ws.workspaceId)) {
                    Column() {
                      if (this.sessionsOf(ws).length === 0) {
                        Column() {
                          Text('这个工作区里还没有会话')
                            .fontSize(Theme.fontTiny)
                            .fontColor(Theme.labelTertiary)
                            .width('100%')
                          Text('在电脑上开一个会话后，它会出现在这里。')
                            .fontSize(Theme.fontTiny)
                            .fontColor(Theme.labelTertiary)
                            .width('100%')
                            .margin({ top: 4 })
                        }
                        .width('100%')
                        .alignItems(HorizontalAlign.Start)
                        .padding({ top: 10, bottom: 2 })
                      } else {
                        ForEach(this.sessionsOf(ws), (s: SessionBrief, index: number) => {
                          Column() {
                            if (index > 0) {
                              Divider()
                                .color(Theme.borderL2)
                                .strokeWidth(0.5)
                                .margin({ left: Theme.gutter })
                            }
                            Row() {
                              if (s.running) {
                                Circle()
                                  .width(Theme.gapSm)
                                  .height(Theme.gapSm)
                                  .fill(Theme.stateSuccessPrimary)
                                  .margin({ right: Theme.gapSm })
                              } else if (s.pinned) {
                                SymbolGlyph(Icons.pin)
                                  .fontSize(Theme.iconSizeSm)
                                  .fontColor([Theme.labelTertiary])
                                  .margin({ right: Theme.gapSm })
                              } else {
                                SymbolGlyph(Icons.message)
                                  .fontSize(Theme.iconSizeSm)
                                  .fontColor([Theme.labelTertiary])
                                  .margin({ right: Theme.gapSm })
                              }
                              Column() {
                                Text(this.sessionLabel(s))
                                  .fontSize(Theme.fontSmall)
                                  .fontColor(Theme.labelPrimary)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  .width('100%')
                                Text(this.sessionMeta(s, this.nowMs))
                                  .fontSize(Theme.fontTiny)
                                  .fontColor(Theme.labelSecondary)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  .width('100%')
                                  .margin({ top: 2 })
                              }
                              .alignItems(HorizontalAlign.Start)
                              .layoutWeight(1)
                              .borderRadius(Theme.radiusMd)
                              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                              .onClick(() => {
                                this.openChat(s);
                              })
                              SymbolGlyph(Icons.more)
                                .fontSize(Theme.iconSize)
                                .fontColor([Theme.labelSecondary])
                                .width(Theme.touchTarget)
                                .height(Theme.touchTarget)
                                .accessibilityText('会话操作')
                                .stateStyles({ pressed: { .opacity(0.6) } })
                                .onClick(() => {
                                  this.sessionActionId = s.sessionId;
                                  this.openSheet('sessionAction');
                                })
                            }
                            .width('100%')
                            .constraintSize({ minHeight: Theme.rowHeight })
                            .padding({ left: Theme.gapSm, right: Theme.gapSm })
                            .alignItems(VerticalAlign.Center)
                          }
                          .width('100%')
                        }, (s: SessionBrief) => `${s.sessionId}|${s.title}|${s.pinned}|${s.running}|${s.pendingInteraction}|${s.updatedAt}`)
                      }
                    }
                    .width('100%')
                    .margin({ top: 6 })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .constraintSize({ minHeight: Theme.rowHeight })
                .padding(12)
                .backgroundColor(Theme.bgLayer1)
                .borderRadius(Theme.radiusLg)
              }
            }, (ws: WorkspaceRow) => `${ws.workspaceId}|${ws.title}|${ws.path}|${ws.sessionCount}|${ws.gitBranch}|${ws.gitIsRepo}|${this.isExpanded(ws.workspaceId) ? 1 : 0}|${this.pinnedCountOf(ws)}`)
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 4, bottom: 12 })
        }
      }
      .width('100%')
      .height('100%')
    }
    .onRefreshing(() => {
      this.load(true, true);
    })
    .layoutWeight(1)
  }

  @Builder
  archivedListView() {
    Column() {
      if (this.archivedSessions.length === 0) {
        Column() {
          SymbolGlyph(Icons.archive)
            .fontSize(Theme.iconSize)
            .fontColor([Theme.labelSecondary])
          Text('没有已归档的会话')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.labelSecondary)
            .margin({ top: 10 })
          Text('在会话的「⋯」里归档后，会出现在这里，可以取消归档。')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .textAlign(TextAlign.Center)
            .margin({ top: 6 })
          Button('返回工作区')
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.brandPrimary)
            .fontColor(Theme.labelOnColor)
            .margin({ top: 18 })
            .onClick(() => {
              animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
                this.archivedView = false;
              });
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding({ left: 32, right: 32 })
      } else {
        List({ space: Theme.gapSm }) {
          ForEach(this.archivedSessions, (s: SessionBrief) => {
            ListItem() {
              Row() {
                Column() {
                  Text(this.sessionLabel(s))
                    .fontSize(Theme.fontBody)
                    .fontColor(Theme.labelPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(this.sessionMeta(s, this.nowMs))
                    .fontSize(Theme.fontTiny)
                    .fontColor(Theme.labelSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .borderRadius(Theme.radiusMd)
                .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                .onClick(() => {
                  this.openChat(s);
                })
                Text('取消归档')
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.brandPrimary)
                  .constraintSize({ minHeight: Theme.touchTarget })
                  .padding({ left: 10, right: 2 })
                  .accessibilityText('取消归档')
                  .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                  .onClick(() => {
                    this.unarchive(s.sessionId);
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .constraintSize({ minHeight: Theme.rowHeight })
              .padding(12)
              .backgroundColor(Theme.bgLayer1)
              .borderRadius(Theme.radiusLg)
            }
          }, (s: SessionBrief) => `archived|${s.sessionId}|${s.title}|${s.updatedAt}|${s.pinned}`)
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .padding({ left: Theme.gutter, right: Theme.gutter, top: 4, bottom: 12 })
      }
    }
    .width('100%')
    .height('100%')
  }

  // ------------------------------------------------------------ 新建工作区弹层

  @Builder
  newSheet() {
      Column() {
        Row() {
          Text('新建工作区')
            .fontSize(Theme.fontTitle)
            .fontColor(Theme.labelPrimary)
            .fontWeight(FontWeight.Medium)
          Blank()
          SymbolGlyph(Icons.close)
            .fontSize(Theme.iconSize)
            .fontColor([Theme.labelSecondary])
            .width(Theme.touchTarget)
            .height(Theme.touchTarget)
            .accessibilityText('关闭')
            .stateStyles({ pressed: { .opacity(0.6) } })
            .onClick(() => {
              this.closeNew();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('选电脑上的一个文件夹，宿主会把它采纳成工作区；名字留空就用目录名。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .margin({ top: 6 })

        Row() {
          TextInput({ text: this.newPath, placeholder: 'G:\\repo' })
            .layoutWeight(1)
            .height(44)
            .backgroundColor(Theme.bgLayer3)
            .fontColor(Theme.labelPrimary)
            .placeholderColor(Theme.labelTertiary)
            .borderRadius(Theme.radiusMd)
            .onChange((value: string) => {
              this.newPath = value;
            })
          Text('打开')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.brandPrimary)
            .constraintSize({ minHeight: Theme.touchTarget })
            .padding({ left: 12, right: 2 })
            .accessibilityText('打开这个路径')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.browse(this.newPath.trim());
            })
        }
        .width('100%')
        .margin({ top: 12 })
        .alignItems(VerticalAlign.Center)

        if (this.browseOpen) {
          if (this.dirRoots.length > 1) {
            Scroll() {
              Row() {
                ForEach(this.dirRoots, (root: DirRoot) => {
                  Text(root.name)
                    .fontSize(Theme.fontTiny)
                    .fontColor(Theme.labelSecondary)
                    .constraintSize({ minHeight: Theme.touchTarget })
                    .padding({ left: 10, right: 10 })
                    .backgroundColor(Theme.bgLayer3)
                    .borderRadius(Theme.radiusMd)
                    .margin({ right: 6 })
                    .accessibilityText(`切换到 ${root.name}`)
                    .stateStyles({ pressed: { .opacity(0.6) } })
                    .onClick(() => {
                      this.browse(root.path);
                    })
                }, (root: DirRoot) => `root|${root.path}`)
              }
              .padding({ top: 2, bottom: 2 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
            .margin({ top: 10 })
          }

          Scroll() {
            Row() {
              ForEach(this.dirCrumbs, (crumb: DirCrumb) => {
                Text(crumb.name.length > 0 ? crumb.name : '/')
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.brandPrimary)
                  .constraintSize({ minHeight: Theme.touchTarget })
                  .padding({ left: 4, right: 4 })
                  .maxLines(1)
                  .stateStyles({ pressed: { .opacity(0.6) } })
                  .onClick(() => {
                    this.browse(crumb.path);
                  })
                Text('/')
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.labelTertiary)
              }, (crumb: DirCrumb) => `crumb|${crumb.path}`)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .margin({ top: 6 })

          if (this.dirLoading) {
            Row() {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(Theme.brandPrimary)
              Text('正在读目录…')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelSecondary)
                .margin({ left: 8 })
            }
            .width('100%')
            .height(150)
            .justifyContent(FlexAlign.Center)
          } else if (this.dirError.length > 0) {
            Column() {
              Text(this.dirError)
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.stateErrorPrimary)
                .textAlign(TextAlign.Center)
                .maxLines(3)
              Text('重试')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.brandPrimary)
                .constraintSize({ minHeight: Theme.touchTarget })
                .padding({ left: 12, right: 12 })
                .accessibilityText('重试')
                .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                .onClick(() => {
                  this.browse(this.dirPath.length > 0 ? this.dirPath : '');
                })
            }
            .width('100%')
            .height(150)
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 2 }) {
              ForEach(this.dirEntries, (entry: DirEntry) => {
                ListItem() {
                  Row() {
                    SymbolGlyph(Icons.folder)
                      .fontSize(Theme.iconSizeSm)
                      .fontColor([Theme.labelSecondary])
                    Text(entry.name)
                      .fontSize(Theme.fontSmall)
                      .fontColor(entry.hidden ? Theme.labelTertiary : Theme.labelPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .margin({ left: 8 })
                  }
                  .width('100%')
                  .constraintSize({ minHeight: Theme.rowHeight })
                  .padding({ left: 8, right: 8 })
                  .borderRadius(Theme.radiusSm)
                  .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
                  .onClick(() => {
                    this.browse(entry.path);
                  })
                }
              }, (entry: DirEntry) => `dir|${entry.path}`)
            }
            .width('100%')
            .height(170)
            .backgroundColor(Theme.bgLayer3)
            .borderRadius(Theme.radiusMd)
            .edgeEffect(EdgeEffect.Spring)
            .scrollBar(BarState.Auto)
          }

          Row() {
            Text('上一级')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.brandPrimary)
              .constraintSize({ minHeight: Theme.touchTarget })
              .padding({ left: 2, right: 10 })
              .accessibilityText('上一级目录')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.goUp();
              })
            Blank()
            Text('用这个目录')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.brandPrimary)
              .constraintSize({ minHeight: Theme.touchTarget })
              .padding({ left: 10, right: 2 })
              .accessibilityText('用这个目录')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.useCurrentDir();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        } else {
          Text('浏览电脑上的目录')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.brandPrimary)
            .constraintSize({ minHeight: Theme.touchTarget })
            .padding({ left: 2, right: 2 })
            .accessibilityText('浏览电脑上的目录')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
                this.browseOpen = true;
              });
              if (this.dirEntries.length === 0) {
                this.refreshRootsAndBrowse();
              }
            })
        }

        TextInput({ text: this.newName, placeholder: '名称（可空，默认用目录名）' })
          .height(44)
          .margin({ top: 10 })
          .backgroundColor(Theme.bgLayer3)
          .fontColor(Theme.labelPrimary)
          .placeholderColor(Theme.labelTertiary)
          .borderRadius(Theme.radiusMd)
          .onChange((value: string) => {
            this.newName = value;
          })

        Row() {
          Button('取消')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.bgLayer3)
            .fontColor(Theme.labelSecondary)
            .onClick(() => {
              this.closeNew();
            })
          Button(this.creating ? '创建中…' : '创建')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.brandPrimary)
            .fontColor(Theme.labelOnColor)
            .margin({ left: 10 })
            .enabled(!this.creating)
            .onClick(() => {
              this.createWorkspace();
            })
        }
        .width('100%')
        .margin({ top: 16 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  // ------------------------------------------------------------ 改名弹层

  @Builder
  renameSheet() {
      Column() {
        Text('重命名工作区')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
        Text('只改手机和电脑上显示的名字，不碰目录。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .margin({ top: 6 })
        TextInput({ text: this.renameInput, placeholder: '工作区名称' })
          .height(44)
          .margin({ top: 12 })
          .backgroundColor(Theme.bgLayer3)
          .fontColor(Theme.labelPrimary)
          .placeholderColor(Theme.labelTertiary)
          .borderRadius(Theme.radiusMd)
          .onChange((value: string) => {
            this.renameInput = value;
          })
        Row() {
          Button('取消')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.bgLayer3)
            .fontColor(Theme.labelSecondary)
            .onClick(() => {
              this.closeRename();
            })
          Button(this.renaming ? '保存中…' : '保存')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.brandPrimary)
            .fontColor(Theme.labelOnColor)
            .margin({ left: 10 })
            .enabled(!this.renaming)
            .onClick(() => {
              this.submitRename();
            })
        }
        .width('100%')
        .margin({ top: 16 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  // ------------------------------------------------------------ 工作区「⋯」菜单

  @Builder
  wsActionSheet() {
      Column() {
        Text(this.workspaceTitle(this.workspaceById(this.wsActionId)))
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.workspaceById(this.wsActionId).path)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })

        this.actionRow({
          label: '置顶（移到最前）',
          color: Theme.labelPrimary,
          onTap: () => {
            this.pinWorkspaceToTop(this.workspaceById(this.wsActionId));
          }
        })
        this.actionRow({
          label: '重命名',
          color: Theme.labelPrimary,
          onTap: () => {
            this.openRename(this.workspaceById(this.wsActionId));
          }
        })
        this.actionRow({
          label: '移动会话到其他工作区…',
          color: Theme.labelPrimary,
          onTap: () => {
            this.startMoveFromWorkspace(this.workspaceById(this.wsActionId));
          }
        })
        if (this.archivedSessions.length > 0) {
          this.actionRow({
            label: `清空已归档（${this.archivedSessions.length}）`,
            color: Theme.stateWarnPrimary,
            onTap: () => {
              this.confirmClearArchived();
            }
          })
        }
        this.actionRow({
          label: '删除工作区',
          color: Theme.stateErrorPrimary,
          onTap: () => {
            this.confirmDelete(this.workspaceById(this.wsActionId));
          }
        })

        Button('取消')
          .type(ButtonType.Capsule)
          .width('100%')
          .margin({ top: 14 })
          .backgroundColor(Theme.bgLayer3)
          .fontColor(Theme.labelSecondary)
          .onClick(() => {
            this.wsActionId = '';
            this.closeSheet();
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  @Builder
  actionRow(param: ActionRowParam) {
    Row() {
      Text(param.label)
        .fontSize(Theme.fontBody)
        .fontColor(param.color)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .padding({ left: Theme.gapSm, right: Theme.gapSm })
    .alignItems(VerticalAlign.Center)
    .border({ width: { top: 0.5 }, color: Theme.borderL2 })
    .borderRadius(Theme.radiusSm)
    .accessibilityText(param.label)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(param.onTap)
  }

  // ------------------------------------------------------------ 会话「⋯」菜单

  @Builder
  sessionActionSheet() {
      Column() {
        Text(this.sessionLabel(this.sessionById(this.sessionActionId)))
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.sessionMeta(this.sessionById(this.sessionActionId), this.nowMs))
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })

        if (this.sessionById(this.sessionActionId).archived) {
          this.actionRow({
            label: '打开会话',
            color: Theme.labelPrimary,
            onTap: () => {
              const target = this.sessionById(this.sessionActionId);
              this.sessionActionId = '';
              this.closeSheet();
              this.openChat(target);
            }
          })
          this.actionRow({
            label: '取消归档',
            color: Theme.labelPrimary,
            onTap: () => {
              this.unarchive(this.sessionActionId);
            }
          })
        } else {
          this.actionRow({
            label: '打开会话',
            color: Theme.labelPrimary,
            onTap: () => {
              const target = this.sessionById(this.sessionActionId);
              this.sessionActionId = '';
              this.closeSheet();
              this.openChat(target);
            }
          })
          this.actionRow({
            label: this.sessionById(this.sessionActionId).pinned ? '取消置顶' : '置顶',
            color: Theme.labelPrimary,
            onTap: () => {
              this.togglePin(this.sessionById(this.sessionActionId));
            }
          })
          this.actionRow({
            label: '移动到其他工作区…',
            color: Theme.labelPrimary,
            onTap: () => {
              this.startMoveFromSession(this.sessionById(this.sessionActionId));
            }
          })
          this.actionRow({
            label: '归档会话',
            color: Theme.stateWarnPrimary,
            onTap: () => {
              this.archiveSession(this.sessionById(this.sessionActionId));
            }
          })
        }

        Button('取消')
          .type(ButtonType.Capsule)
          .width('100%')
          .margin({ top: 14 })
          .backgroundColor(Theme.bgLayer3)
          .fontColor(Theme.labelSecondary)
          .onClick(() => {
            this.sessionActionId = '';
            this.closeSheet();
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  // ------------------------------------------------------------ 移动会话：选会话

  @Builder
  moveSessionSheet() {
      Column() {
        Text('选择要移动的会话')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
        Text(`来自工作区「${this.workspaceTitle(this.workspaceById(this.moveSourceWsId))}」`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .margin({ top: 4 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.sessionsOf(this.workspaceById(this.moveSourceWsId)).length === 0) {
          Column() {
            Text('这个工作区里还没有会话可以移动')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelTertiary)
              .width('100%')
            Text('先在电脑上开一个会话，再回来移动。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .width('100%')
              .margin({ top: 6 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ top: 20, bottom: 20 })
        } else {
          List({ space: 2 }) {
            ForEach(this.sessionsOf(this.workspaceById(this.moveSourceWsId)), (s: SessionBrief) => {
              ListItem() {
                Row() {
                  if (s.running) {
                    Circle()
                      .width(Theme.gapSm)
                      .height(Theme.gapSm)
                      .fill(Theme.stateSuccessPrimary)
                  } else {
                    SymbolGlyph(Icons.message)
                      .fontSize(Theme.iconSizeSm)
                      .fontColor([Theme.labelTertiary])
                  }
                  Column() {
                    Text(this.sessionLabel(s))
                      .fontSize(Theme.fontSmall)
                      .fontColor(Theme.labelPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(this.sessionMeta(s, this.nowMs))
                      .fontSize(Theme.fontTiny)
                      .fontColor(Theme.labelSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                      .margin({ top: 2 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  .margin({ left: 8 })
                }
                .width('100%')
                .constraintSize({ minHeight: Theme.rowHeight })
                .padding({ left: Theme.gapSm, right: Theme.gapSm })
                .borderRadius(Theme.radiusSm)
                .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                .onClick(() => {
                  this.chooseMoveSession(s);
                })
              }
            }, (s: SessionBrief) => `move-pick|${s.sessionId}|${s.title}|${s.updatedAt}`)
          }
          .width('100%')
          .height(220)
          .edgeEffect(EdgeEffect.Spring)
          .scrollBar(BarState.Auto)
        }

        Button('取消')
          .type(ButtonType.Capsule)
          .width('100%')
          .margin({ top: 14 })
          .backgroundColor(Theme.bgLayer3)
          .fontColor(Theme.labelSecondary)
          .onClick(() => {
            this.moveStep = '';
            this.closeSheet();
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  // ------------------------------------------------------------ 移动会话：选目标工作区

  @Builder
  moveTargetSheet() {
      Column() {
        Text('移到哪个工作区')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
        Text(`会话「${this.sessionLabel(this.sessionById(this.moveSessionId))}」`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .margin({ top: 4 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        List({ space: 2 }) {
          ForEach(this.workspaces, (ws: WorkspaceRow) => {
            ListItem() {
              Row() {
                Text(this.workspaceTitle(ws))
                  .fontSize(Theme.fontSmall)
                  .fontColor(ws.workspaceId === this.currentMoveWorkspace() ? Theme.labelTertiary : Theme.labelPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(ws.workspaceId === this.currentMoveWorkspace() ? '当前' : '选中')
                  .fontSize(Theme.fontTiny)
                  .fontColor(ws.workspaceId === this.currentMoveWorkspace() ? Theme.labelTertiary : Theme.brandPrimary)
                  .margin({ left: 8 })
              }
              .width('100%')
              .constraintSize({ minHeight: Theme.rowHeight })
              .padding({ left: Theme.gapSm, right: Theme.gapSm })
              .borderRadius(Theme.radiusSm)
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                if (ws.workspaceId === this.currentMoveWorkspace()) {
                  toast('会话已经在这个工作区里了');
                  return;
                }
                this.moveSessionTo(ws.workspaceId);
              })
            }
          }, (ws: WorkspaceRow) => `move-target|${ws.workspaceId}|${ws.title}`)
        }
        .width('100%')
        .height(240)
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Auto)

        Button('取消')
          .type(ButtonType.Capsule)
          .width('100%')
          .margin({ top: 14 })
          .backgroundColor(Theme.bgLayer3)
          .fontColor(Theme.labelSecondary)
          .onClick(() => {
            this.moveStep = '';
            this.closeSheet();
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  // ------------------------------------------------------------ 半模态分发

  /** 打开半模态：同一个 bindSheet 已经开着时只换内容，不再重建。 */
  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  /** 关闭半模态；业务状态（showNew/wsActionId/moveStep…）由 onDisappear 统一收尾。 */
  private closeSheet(): void {
    this.sheetOpen = false;
    this.sheetKind = '';
  }

  /**
   * 六个弹层共用一个 bindSheet（一个组件只能挂一个），用 sheetKind 分发内容。
   * 只换外壳：各分支里的文案、回调、错误提示与原来完全一致。
   */
  @Builder
  sheetBody() {
    if (this.sheetKind === 'new') {
      this.newSheet()
    } else if (this.sheetKind === 'rename') {
      this.renameSheet()
    } else if (this.sheetKind === 'wsAction') {
      this.wsActionSheet()
    } else if (this.sheetKind === 'sessionAction') {
      this.sessionActionSheet()
    } else if (this.sheetKind === 'moveSession') {
      this.moveSessionSheet()
    } else if (this.sheetKind === 'moveTarget') {
      this.moveTargetSheet()
    }
  }

  // ------------------------------------------------------------ build

  build() {
    Stack() {
      // 背景层：铺到状态栏 / 手势条下；内容列保持默认安全区避让
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.topBar()
        this.statsBar()
        if (this.error.length > 0) {
          Text(this.error)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.stateErrorPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 4 })
        }
        if (!this.booted) {
          this.loadingView()
        } else if (this.hostCount === 0) {
          this.guideView()
        } else if (this.loading) {
          this.loadingView()
        } else {
          this.contentView()
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
    .bindSheet($$this.sheetOpen, this.sheetBody(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onDisappear: () => {
        this.sheetOpen = false;
        this.sheetKind = '';
        this.showNew = false;
        this.showRename = false;
        this.wsActionId = '';
        this.sessionActionId = '';
        this.moveStep = '';
      }
    })
  }
}