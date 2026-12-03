/**
 * 工作台左侧抽屉（DSH Pilot 主页的左拉栏）。
 *
 * 布局对齐「电脑端 DSH 侧边栏 + 安卓版 AI-HUB 抽屉」，并且按用户的改造要求改成
 * **一棵文件夹树**（不再有「会话 / 工作区 / 已归档」三个页签）：
 *
 *   设备文件夹（一台已配对电脑 = 一个文件夹，点开才展开）
 *     └─ 工作区文件夹（工作目录 = 一个文件夹，点开才展开；行尾的 Git 图标直接进该目录的 Git 页）
 *          └─ 会话行（点一下就在工作台里换过去）
 *     └─ 未归入工作区（没有登记成工作区的会话）
 *     └─ 已归档（归档会话，默认收起、点开才拉数据）
 *
 * 底部不再放「模型与渠道 / 工作区文件 / 连接线路与设置」：
 *   - 模型选择已经挪进输入框（对话里的模型 chip），
 *   - Git 跟着工作目录走（工作区行尾）和聊天页右上角「⋯」（当前工作目录的 Git），
 *   - 设置留在聊天页右上角「⋯」里。
 * 只保留「新建会话 / 定时任务 / 统计」三个入口；重命名、置顶、归档放在每个会话行尾的「⋯」里。
 *
 * 对外只暴露一组回调（onPickSession / onNewSession / ...），数据自己从 appState 取；
 * 换设备后所有数据全部作废重拉（api 是绑在 HostProfile 上的，换了电脑就换了一套数据）。
 */
import { Specific, Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import { appState } from '../common/AppState';
import { SessionRow, SessionsPage } from '../model/Session';
import { ApiWorkspace, WorkspaceListResult, WorkspaceRow } from '../service/ApiWorkspace';
import { HostState, HostStatus } from '../service/HostStatus';
import { SkeletonRows } from './Skeleton';
import { CountUpText } from './CountUp';

const TAG = 'WorkbenchDrawer';
/** 抽屉整块宽度（vp）。 */
const DRAWER_WIDTH: number = 300;
/** 会话一次拉多少条。 */
const SESSION_LIMIT: number = 60;
/** 归档一次拉多少条。 */
const ARCHIVED_LIMIT: number = 50;
/** 树的每一级缩进（vp）。 */
const INDENT_STEP: number = 14;

/** 统一的错误文案：权限类错误已经被更上层的页面处理，这里只要一句人话。 */
function errorText(err: Object): string {
  if (err instanceof Error) {
    const text: string = err.message;
    return text.length > 0 ? text : '未知错误';
  }
  return String(err);
}

/** 路径最后一段（Windows / POSIX 都认），工作区没有 title 时当名字用。 */
function baseName(path: string): string {
  const text: string = path.trim();
  if (text.length === 0) {
    return '';
  }
  let end: number = text.length;
  while (end > 0) {
    const ch: string = text.charAt(end - 1);
    if (ch !== '/' && ch !== '\\') {
      break;
    }
    end--;
  }
  let start: number = end;
  while (start > 0) {
    const ch: string = text.charAt(start - 1);
    if (ch === '/' || ch === '\\') {
      break;
    }
    start--;
  }
  return text.substring(start, end);
}

/** cwd 是否在工作区目录 path 之下（按路径边界比较，'/a/b' 不算 '/a/bc' 的子目录）。 */
function isUnder(cwd: string, path: string): boolean {
  if (cwd.length === 0 || path.length === 0) {
    return false;
  }
  if (cwd === path) {
    return true;
  }
  if (!cwd.startsWith(path)) {
    return false;
  }
  const next: string = cwd.charAt(path.length);
  return next === '/' || next === '\\';
}

@Component
export struct WorkbenchDrawer {
  nav: NavPathStack = new NavPathStack();
  @Prop activeSessionId: string = '';
  /** 父组件 +1 时重新探测设备并重拉数据。 */
  @Prop @Watch('onRefreshTick') refreshTick: number = 0;
  /**
   * 抽屉内容的显示程度 0..1（父组件用 drawerProgress 喂进来）。
   * 跟手拖动时内容跟着淡入，而不是滑到位才突然出现——对齐安卓 `DrawerBody` 的揭示感。
   */
  @Prop reveal: number = 1;

  onPickSession: (sessionId: string, title: string) => void = (sessionId: string, title: string): void => {};
  onNewSession: () => void = (): void => {};
  /** 在工作区文件夹里直接新建会话（DSH 的做法）：带该工作区的路径当 cwd。 */
  onNewSessionAt: (cwd: string) => void = (): void => {};
  onClose: () => void = (): void => {};
  /** 会话被改名 / 置顶 / 归档后通知父组件（父组件用它同步标题与刷新）。 */
  onSessionChanged: () => void = (): void => {};
  /** 「添加设备」→ 配对向导。 */
  onAddDevice: () => void = (): void => {};
  /** 打开会话搜索页。 */
  onOpenSearch: () => void = (): void => {};
  /** 切换设备后通知父组件。 */
  onHostChanged: () => void = (): void => {};

  // ---------------- 设备 ----------------
  @State hostStates: HostState[] = [];
  @State probing: boolean = false;

  // ---------------- 树的数据 ----------------
  @State sessions: SessionRow[] = [];
  @State sessionsLoading: boolean = false;
  @State workspaces: WorkspaceRow[] = [];
  @State workspacesLoading: boolean = false;
  @State archived: SessionRow[] = [];
  @State archivedLoading: boolean = false;
  @State archivedOpen: boolean = false;

  // ---------------- 展开状态 ----------------
  /** 展开的设备（instanceId 列表；一般只有当前设备一个）。 */
  @State openDeviceIds: string[] = [];
  /** 展开的工作区（workspaceId 列表）。 */
  @State openWorkspaceIds: string[] = [];
  /** 「未归入工作区」是否展开。 */
  @State looseOpen: boolean = false;
  /** 「需要注意」区域是否展开（安卓 DrawerAttentionArea 的展开态）。 */
  @State attentionOpen: boolean = false;
  /** 正在行内重命名的会话 id（空串=没有）。 */
  /** 会话行尾「⋯」的兜底面板（bindMenu 在抽屉这种被 translate 的容器里会显示不全）。 */
  @State actionOpen: boolean = false;
  private actionTarget: SessionRow | undefined = undefined;
  private actionArchived: boolean = false;
  @State renamingId: string = '';
  /** 行内重命名的草稿标题。 */
  @State renameText: string = '';

  aboutToAppear(): void {
    this.probe();
    this.loadSessions();
    this.loadWorkspaces();
  }

  /** 父组件把 refreshTick +1：重探设备 + 重拉数据。 */
  private onRefreshTick(): void {
    this.probe();
    this.loadSessions();
    this.loadWorkspaces();
    if (this.archivedOpen) {
      this.loadArchived();
    }
  }

  // ------------------------------------------------------------ 数据

  /** 并发探所有已配对设备；HostStatus 内部不抛，失败也只是 offline。 */
  private async probe(): Promise<void> {
    if (this.probing) {
      return;
    }
    this.probing = true;
    try {
      this.hostStates = await HostStatus.probeAll(appState.hosts, appState.activeInstanceId);
      // 默认把「当前设备」的文件夹展开：进来就能看到工作区，而不是一个收起的根。
      const active: string = appState.activeInstanceId;
      if (active.length > 0 && this.openDeviceIds.indexOf(active) < 0 && this.openDeviceIds.length === 0) {
        this.openDeviceIds = [active];
      }
    } catch (err) {
      Logger.warn(TAG, `探测设备失败：${errorText(err)}`);
    } finally {
      this.probing = false;
    }
  }

  private async loadSessions(): Promise<void> {
    const api = appState.api;
    if (api === undefined || this.sessionsLoading) {
      return;
    }
    this.sessionsLoading = true;
    try {
      const page: SessionsPage = await api.sessions(false, 0, SESSION_LIMIT);
      // 子代理会话（parentSessionId 非空）不进树：宿主侧要求走「子代理投递」，点进去只会报错。
      this.sessions = page.items.filter((row: SessionRow): boolean => row.parentSessionId.length === 0);
    } catch (err) {
      Logger.warn(TAG, `拉取会话失败：${errorText(err)}`);
    } finally {
      this.sessionsLoading = false;
    }
  }

  private async loadWorkspaces(): Promise<void> {
    if (this.workspacesLoading) {
      return;
    }
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.workspacesLoading = true;
    try {
      const workspace: ApiWorkspace = new ApiWorkspace(api.raw);
      const result: WorkspaceListResult = await workspace.list(false);
      this.workspaces = result.items;
    } catch (err) {
      Logger.warn(TAG, `拉取工作区失败：${errorText(err)}`);
    } finally {
      this.workspacesLoading = false;
    }
  }

  private async loadArchived(): Promise<void> {
    const api = appState.api;
    if (api === undefined || this.archivedLoading) {
      return;
    }
    this.archivedLoading = true;
    try {
      const page: SessionsPage = await api.sessions(true, 0, ARCHIVED_LIMIT);
      this.archived = page.items.filter((row: SessionRow): boolean => row.parentSessionId.length === 0);
    } catch (err) {
      Logger.warn(TAG, `拉取归档会话失败：${errorText(err)}`);
    } finally {
      this.archivedLoading = false;
    }
  }

  /** 换设备：重建 client / api，树的数据全部作废重拉。 */
  private async pickHost(item: HostState): Promise<void> {
    if (item.active) {
      return;
    }
    try {
      await appState.selectHost(item.instanceId);
    } catch (err) {
      Logger.warn(TAG, `切换设备失败：${errorText(err)}`);
      return;
    }
    this.sessions = [];
    this.workspaces = [];
    this.archived = [];
    this.openWorkspaceIds = [];
    this.openDeviceIds = [item.instanceId];
    this.archivedOpen = false;
    await this.probe();
    this.onHostChanged();
    await this.loadSessions();
    await this.loadWorkspaces();
  }

  // ------------------------------------------------------------ 取值辅助

  private isDeviceOpen(instanceId: string): boolean {
    return this.openDeviceIds.indexOf(instanceId) >= 0;
  }

  private isWorkspaceOpen(workspaceId: string): boolean {
    return this.openWorkspaceIds.indexOf(workspaceId) >= 0;
  }

  private toggleDevice(instanceId: string): void {
    animateTo({ duration: Theme.motionFast, curve: Curve.FastOutSlowIn }, () => {
      const index: number = this.openDeviceIds.indexOf(instanceId);
      if (index >= 0) {
        this.openDeviceIds = this.openDeviceIds.filter((id: string): boolean => id !== instanceId);
      } else {
        this.openDeviceIds = [instanceId];
      }
    });
  }

  private toggleWorkspace(workspaceId: string): void {
    animateTo({ duration: Theme.motionFast, curve: Curve.FastOutSlowIn }, () => {
      const index: number = this.openWorkspaceIds.indexOf(workspaceId);
      if (index >= 0) {
        this.openWorkspaceIds = this.openWorkspaceIds.filter((id: string): boolean => id !== workspaceId);
      } else {
        this.openWorkspaceIds = this.openWorkspaceIds.concat([workspaceId]);
      }
    });
  }

  private toggleArchived(): void {
    animateTo({ duration: Theme.motionFast, curve: Curve.FastOutSlowIn }, () => {
      this.archivedOpen = !this.archivedOpen;
    });
    if (this.archivedOpen && this.archived.length === 0) {
      this.loadArchived();
    }
  }

  private toggleLoose(): void {
    animateTo({ duration: Theme.motionFast, curve: Curve.FastOutSlowIn }, () => {
      this.looseOpen = !this.looseOpen;
    });
  }

  private toggleAttention(): void {
    animateTo({ duration: Theme.motionBase, curve: Curve.FastOutSlowIn }, () => {
      this.attentionOpen = !this.attentionOpen;
    });
  }

  private workspaceTitle(row: WorkspaceRow): string {
    if (row.title.length > 0) {
      return row.title;
    }
    const base: string = baseName(row.path);
    return base.length > 0 ? base : '未命名工作区';
  }

  /** 工作区行尾的小字：只留当前分支（用户要求不再显示「N 个会话」）。 */
  private workspaceMeta(row: WorkspaceRow): string {
    if (row.gitIsRepo && row.gitBranch.length > 0) {
      return row.gitBranch;
    }
    return '';
  }

  /**
   * 一条会话归到哪个工作区：
   *   1) 工作区的 sessionIds 里明确列了它（宿主登记过），直接用；
   *   2) 否则按 cwd 落在哪个工作区目录下（取最长的那个前缀，避免父子目录抢）；
   *   3) 都不匹配 → 空串，进「未归入工作区」。
   */
  private workspaceIdOf(row: SessionRow): string {
    let best: string = '';
    let bestLength: number = -1;
    for (let i = 0; i < this.workspaces.length; i++) {
      const ws: WorkspaceRow = this.workspaces[i];
      if (ws.sessionIds.indexOf(row.sessionId) >= 0) {
        return ws.workspaceId;
      }
      if (isUnder(row.cwd, ws.path) && ws.path.length > bestLength) {
        best = ws.workspaceId;
        bestLength = ws.path.length;
      }
    }
    return best;
  }

  private sessionsOfWorkspace(workspaceId: string): SessionRow[] {
    return this.sessions.filter((row: SessionRow): boolean => this.workspaceIdOf(row) === workspaceId);
  }

  private looseSessions(): SessionRow[] {
    return this.sessions.filter((row: SessionRow): boolean => this.workspaceIdOf(row).length === 0);
  }

  /** 打开某个目录的 Git 页（工作区文件夹行尾的 Git 图标、以及聊天页的菜单都走这里）。 */
  private openGit(cwd: string): void {
    const params: Record<string, string> = { 'cwd': cwd, 'sessionId': this.activeSessionId };
    this.nav.pushPathByName('git', params);
  }

  /**
   * 行内时间：对齐 DSH `Rows.module.css` 的 10px 三级色时间档。
   * 只在抽屉重建时算一次，不需要秒级刷新。
   */
  /** 置顶 / 取消置顶，成功后重拉会话树。 */
  private async togglePin(row: SessionRow): Promise<void> {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    try {
      await api.pinSession(row.sessionId, !row.pinned);
      await this.loadSessions();
      this.onSessionChanged();
    } catch (err) {
      Logger.warn(TAG, `置顶失败：${errorText(err)}`);
    }
  }

  /** 进入行内重命名（对齐 DSH 的 renameInput：就地替换标题，不弹窗）。 */
  private startRename(row: SessionRow): void {
    this.renamingId = row.sessionId;
    this.renameText = row.title;
  }

  /** 提交行内重命名；先清状态再发请求，避免 onSubmit 与 onBlur 各发一次。 */
  private async submitRename(row: SessionRow): Promise<void> {
    if (this.renamingId !== row.sessionId) {
      return;
    }
    const text: string = this.renameText.trim();
    this.renamingId = '';
    if (text.length === 0 || text === row.title) {
      return;
    }
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    try {
      await api.rename(row.sessionId, text);
      await this.loadSessions();
      this.onSessionChanged();
    } catch (err) {
      Logger.warn(TAG, `重命名失败：${errorText(err)}`);
    }
  }

  /** 从这一条分叉出新会话，并直接切过去。 */
  private async forkSession(row: SessionRow): Promise<void> {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    try {
      const id: string = await api.fork(row.sessionId, 0);
      if (id.length > 0) {
        await this.loadSessions();
        this.onSessionChanged();
        this.onPickSession(id, `${row.title} 的分支`);
      }
    } catch (err) {
      Logger.warn(TAG, `分叉失败：${errorText(err)}`);
    }
  }

  /** 归档 / 取消归档。 */
  private async setArchived(row: SessionRow, archived: boolean): Promise<void> {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    try {
      if (archived) {
        await api.archiveSession(row.sessionId, false);
      } else {
        await api.unarchiveSession(row.sessionId);
      }
      await this.loadSessions();
      if (this.archivedOpen) {
        await this.loadArchived();
      }
      this.onSessionChanged();
    } catch (err) {
      Logger.warn(TAG, `归档失败：${errorText(err)}`);
    }
  }

  private stamp(row: SessionRow): string {
    const at: number = row.updatedAt > 0 ? row.updatedAt : row.previewAt;
    if (at <= 0) {
      return '';
    }
    const diff: number = Date.now() - at;
    if (diff < 60000) {
      return '刚刚';
    }
    if (diff < 3600000) {
      return `${Math.floor(diff / 60000)} 分钟前`;
    }
    if (diff < 86400000) {
      return `${Math.floor(diff / 3600000)} 小时前`;
    }
    const d: Date = new Date(at);
    return `${d.getMonth() + 1}月${d.getDate()}日`;
  }

  /** 「需要注意」的会话：有待处理交互或上次报错的，最多 5 条。 */
  private attentionRows(): SessionRow[] {
    const hits: SessionRow[] = [];
    for (let i: number = 0; i < this.sessions.length && hits.length < 5; i++) {
      const row: SessionRow = this.sessions[i];
      if (row.pendingInteraction.length > 0 || row.lastError.length > 0) {
        hits.push(row);
      }
    }
    return hits;
  }

  private attentionReason(row: SessionRow): string {
    if (row.pendingInteraction.length > 0) {
      return '等你处理';
    }
    return '上次出错';
  }

  // ------------------------------------------------------------ 顶栏与底部

  @Builder
  headerBar() {
    Row() {
      Text('工作台')
        .fontSize(Theme.fontTitle)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      SymbolGlyph(Icons.search)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .width(32)
        .height(Theme.touchTarget)
        .accessibilityText('搜索会话')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.onOpenSearch();
        })
      SymbolGlyph(Icons.add)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .width(32)
        .height(Theme.touchTarget)
        .accessibilityText('配对新电脑')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.onAddDevice();
        })
      SymbolGlyph(Icons.refresh)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .width(32)
        .height(Theme.touchTarget)
        .accessibilityText(this.probing ? '正在探测设备' : '刷新设备与列表')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.probe();
          this.loadSessions();
          this.loadWorkspaces();
          if (this.archivedOpen) {
            this.loadArchived();
          }
        })
      SymbolGlyph(Icons.close)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(32)
        .height(Theme.touchTarget)
        .accessibilityText('收起侧边栏')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.onClose();
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .alignItems(VerticalAlign.Center)
  }

  // ------------------------------------------------------------ 树

  /** 一台设备 = 一个文件夹：点一下展开它的工作区；点别的设备就切过去再展开。 */
  @Builder
  deviceFolder(item: HostState) {
    Column() {
      Row() {
        SymbolGlyph(this.isDeviceOpen(item.instanceId) ? Icons.folder : Icons.folder)
          .fontSize(Theme.iconSizeXs)
          .fontColor([item.active ? Theme.brandPrimary : Theme.menuIcon])
        Column() {
          Row() {
            Text(item.name.length > 0 ? item.name : '未命名电脑')
              .fontSize(Theme.fontSmall)
              .fontColor(item.active ? Theme.brandPrimary : Theme.labelPrimary)
              .fontWeight(item.active ? FontWeight.Medium : FontWeight.Normal)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (item.active) {
              Text('当前')
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.brandPrimary)
                .padding({ left: Theme.gapSm, right: Theme.gapSm, top: 1, bottom: 1 })
                .borderRadius(Theme.radiusMd)
                .backgroundColor(Theme.stateBusinessTertiary)
                .margin({ left: Theme.gapXs })
            }
          }
          .width('100%')

          Row() {
            Circle()
              .width(6)
              .height(6)
              .fill(item.online ? Theme.stateSuccessPrimary : Theme.labelTertiary)
              .margin({ right: Theme.gapXs })
            Text(HostStatus.describe(item))
              .fontSize(Theme.fontMicro)
              .fontColor(item.online ? Theme.labelSecondary : Theme.labelTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: Theme.gapSm })

        SymbolGlyph(this.isDeviceOpen(item.instanceId) ? Icons.chevronDown : Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
          .width(24)
          .height(24)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 9, right: 8 })
      .borderRadius(Theme.radiusMd)
      .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
      .onClick(() => {
        if (item.active) {
          this.toggleDevice(item.instanceId);
        } else {
          // 一次点击就切过去：先把它的树展开（立刻有视觉反馈），再换宿主重拉数据
          this.openDeviceIds = [item.instanceId];
          this.pickHost(item);
        }
      })

      if (this.isDeviceOpen(item.instanceId)) {
        if (!item.active) {
          this.hint('点这台电脑的文件夹切过去，才能看它的工作区和会话。')
        } else {
          if (this.workspacesLoading && this.workspaces.length === 0) {
            SkeletonRows({ count: 4 })
          }
          ForEach(this.workspaces, (ws: WorkspaceRow) => {
            this.workspaceFolder(ws)
          }, (ws: WorkspaceRow) => `w|${ws.workspaceId}|${ws.sessionCount}|${ws.title}|${this.isWorkspaceOpen(ws.workspaceId)}`)

          if (this.looseSessions().length > 0) {
            this.looseFolder()
          }
          this.archivedFolder()
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ bottom: Theme.gapXs })
  }

  /** 工作区 = 一个文件夹：点一下展开它下面的会话；行尾「＋」在这个目录里新建会话。 */
  @Builder
  workspaceFolder(row: WorkspaceRow) {
    Column() {
      Row() {
        SymbolGlyph(this.isWorkspaceOpen(row.workspaceId) ? Icons.chevronDown : Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
          .width(20)
          .height(20)
        SymbolGlyph(Icons.folder)
          .fontSize(Theme.iconSizeXs)
          .fontColor([Theme.menuIcon])
          .margin({ left: Theme.gapXs })
        Text(this.workspaceTitle(row))
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: 6 })
        Text(this.workspaceMeta(row))
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .margin({ left: Theme.gapXs })
        SymbolGlyph(Icons.add)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelSecondary])
          .width(32)
          .height(32)
          .accessibilityText(`在「${this.workspaceTitle(row)}」里新建会话`)
          .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
          .onClick(() => {
            this.onNewSessionAt(row.path);
          })
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 9, right: 4 })
      .borderRadius(Theme.radiusMd)
      .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
      .onClick(() => {
        this.toggleWorkspace(row.workspaceId);
      })

      if (this.isWorkspaceOpen(row.workspaceId)) {
        if (this.sessionsOfWorkspace(row.workspaceId).length === 0) {
          this.hint('这个工作区还没有会话')
        } else {
          ForEach(this.sessionsOfWorkspace(row.workspaceId), (child: SessionRow) => {
            this.sessionRow(child, 2)
          }, (child: SessionRow) => `ws|${row.workspaceId}|${child.sessionId}|${child.updatedAt}|${child.title}|${child.running}|${child.pendingInteraction}`)
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 「未归入工作区」：宿主没登记成工作区的会话，仍然要能在树里找到。 */
  @Builder
  looseFolder() {
    Column() {
      Row() {
        SymbolGlyph(this.looseOpen ? Icons.chevronDown : Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
          .width(20)
          .height(20)
        SymbolGlyph(Icons.folder)
          .fontSize(Theme.iconSizeXs)
          .fontColor([Theme.menuIcon])
          .margin({ left: Theme.gapXs })
        Text('未归入工作区')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: 6 })
        Text(`${this.looseSessions().length}`)
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 9, right: 8 })
      .borderRadius(Theme.radiusMd)
      .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
      .onClick(() => {
        this.toggleLoose();
      })

      if (this.looseOpen) {
        ForEach(this.looseSessions(), (row: SessionRow) => {
          this.sessionRow(row, 2)
        }, (row: SessionRow) => `lo|${row.sessionId}|${row.updatedAt}|${row.title}|${row.running}|${row.pendingInteraction}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 「已归档」：默认收起，点开才去拉（和 DSH 侧栏的归档区一样，不占常驻请求）。 */
  @Builder
  archivedFolder() {
    Column() {
      Row() {
        SymbolGlyph(this.archivedOpen ? Icons.chevronDown : Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
          .width(20)
          .height(20)
        SymbolGlyph(Icons.archive)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.menuIcon])
          .margin({ left: Theme.gapXs })
        Text('已归档')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: 6 })
        if (this.archived.length > 0) {
          Text(`${this.archived.length}`)
            .fontSize(Theme.fontMicro)
            .fontColor(Theme.labelTertiary)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 9, right: 8 })
      .borderRadius(Theme.radiusMd)
      .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
      .onClick(() => {
        this.toggleArchived();
      })

      if (this.archivedOpen) {
        if (this.archived.length === 0 && this.archivedLoading) {
          SkeletonRows({ count: 3 })
        } else if (this.archived.length === 0) {
          this.hint('没有归档的会话')
        } else {
          ForEach(this.archived, (row: SessionRow) => {
            this.sessionRow(row, 2, true)
          }, (row: SessionRow) => `ar|${row.sessionId}|${row.updatedAt}|${row.title}`)
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * 会话行：照 DSH `Rows.module.css` 的 `.sessionRow`（单行、标题 14/20、行尾 10 号时间、行尾操作区）。
   * 手机上按 DSH 的 `hover: none` 分支：时间与「⋯」常显，点「⋯」出置顶 / 重命名 / 分叉 / 归档。
   */
  @Builder
  sessionRow(row: SessionRow, indent: number, archived: boolean = false) {
    Row() {
      if (row.running) {
        Circle()
          .width(6)
          .height(6)
          .fill(Theme.brandPrimary)
          .margin({ right: Theme.gapXs })
      }
      if (this.renamingId === row.sessionId) {
        TextInput({ text: this.renameText })
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .height(28)
          .layoutWeight(1)
          .backgroundColor(Theme.bgLayer1)
          .borderRadius(Theme.radiusSm)
          .border({ width: 0.5, color: Theme.borderL4 })
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.renameText = value;
          })
          .onSubmit(() => {
            this.submitRename(row);
          })
          .onBlur(() => {
            this.submitRename(row);
          })
      } else {
        Text(row.title.length > 0 ? row.title : '未命名会话')
          .fontSize(Theme.fontBody)
          .fontColor(row.sessionId === this.activeSessionId ? Theme.brandPrimary : Theme.labelPrimary)
          .fontWeight(row.sessionId === this.activeSessionId ? FontWeight.Medium : FontWeight.Normal)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      if (row.pinned && this.renamingId !== row.sessionId) {
        SymbolGlyph(Icons.pin)
          .fontSize(Theme.iconSizeXs)
          .fontColor([Theme.labelTertiary])
          .margin({ left: Theme.gapXs })
      }
      if (row.pendingInteraction.length > 0 && this.renamingId !== row.sessionId) {
        Text('待处理')
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.stateWarnPrimary)
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .borderRadius(Theme.radiusMd)
          .backgroundColor(Theme.stateWarnTertiary)
          .margin({ left: Theme.gapXs })
      }
      if (this.renamingId !== row.sessionId) {
        Text(this.stamp(row))
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .margin({ left: Theme.gapSm })
        SymbolGlyph(Icons.more)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
          .width(28)
          .height(28)
          .accessibilityText('会话操作')
          .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
          .onClick(() => {
            this.actionTarget = row;
            this.actionArchived = archived;
            this.actionOpen = true;
          })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 40 })
    .alignItems(VerticalAlign.Center)
    .padding({ left: 9 + INDENT_STEP * indent, right: 4 })
    .borderRadius(Theme.radiusMd)
    .backgroundColor(row.sessionId === this.activeSessionId ? Theme.interactiveBgHover : Color.Transparent)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(() => {
      if (this.renamingId.length > 0) {
        return;
      }
      this.onPickSession(row.sessionId, row.title);
    })
  }

  /**
   * 会话操作面板：置顶 / 重命名 / 分叉 / 归档。
   * 原来用 bindMenu 挂在行尾图标上，但抽屉整体带 translate，弹出的菜单会被裁掉一半，
   * 所以改成抽屉内部自绘的一块底部面板（宽度就是抽屉宽度，四个选项一定都在屏幕里）。
   */
  @Builder
  sessionActionPanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgMask1)
        .onClick(() => {
          this.actionOpen = false;
        })
      Column({ space: Theme.gapXs }) {
        Row() {
          Text(this.actionTarget !== undefined && this.actionTarget.title.length > 0 ? this.actionTarget.title : '未命名会话')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 9, right: 8, top: Theme.gapSm, bottom: Theme.gapSm })

        this.panelItem(this.actionTarget !== undefined && this.actionTarget.pinned ? '取消置顶' : '置顶会话', () => {
          const target = this.actionTarget;
          this.actionOpen = false;
          if (target !== undefined) {
            this.togglePin(target);
          }
        })
        this.panelItem('重命名会话', () => {
          const target = this.actionTarget;
          this.actionOpen = false;
          if (target !== undefined) {
            this.startRename(target);
          }
        })
        this.panelItem('分叉成新会话', () => {
          const target = this.actionTarget;
          this.actionOpen = false;
          if (target !== undefined) {
            this.forkSession(target);
          }
        })
        this.panelItem(this.actionArchived ? '取消归档' : '归档会话', () => {
          const target = this.actionTarget;
          const archived = this.actionArchived;
          this.actionOpen = false;
          if (target !== undefined) {
            this.setArchived(target, !archived);
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapSm, bottom: Theme.gap })
      .backgroundColor(Specific.sidebarFill)
      .borderRadius({ topLeft: Theme.radiusLg, topRight: Theme.radiusLg })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  panelItem(label: string, action: () => void) {
    Text(label)
      .fontSize(Theme.fontBody)
      .fontColor(Theme.labelPrimary)
      .width('100%')
      .constraintSize({ minHeight: 46 })
      .padding({ left: 9, right: 8 })
      .textAlign(TextAlign.Start)
      .borderRadius(Theme.radiusMd)
      .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
      .onClick(action)
  }

  /** 需要注意的会话（对齐安卓 `DrawerAttentionArea`）：有就露一条窄带，点开才铺开。 */
  @Builder
  attentionArea() {
    Column() {
      Row() {
        SymbolGlyph(Icons.warning)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.stateWarnPrimary])
        Text('需要注意')
          .fontSize(Theme.fontTiny)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.stateWarnPrimary)
          .margin({ left: Theme.gapXs })
        CountUpText({ target: this.attentionRows().length })
        Blank()
        SymbolGlyph(this.attentionOpen ? Icons.chevronUp : Icons.chevronDown)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.stateWarnPrimary])
      }
      .width('100%')
      .constraintSize({ minHeight: Theme.touchTarget })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 9, right: 8 })
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.toggleAttention();
      })

      if (this.attentionOpen) {
        ForEach(this.attentionRows(), (row: SessionRow) => {
          Row() {
            Circle()
              .width(6)
              .height(6)
              .fill(Theme.stateWarnPrimary)
              .margin({ right: Theme.gapSm })
            Column() {
              Text(row.title.length > 0 ? row.title : '未命名会话')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.attentionReason(row))
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.stateWarnPrimary)
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .alignItems(VerticalAlign.Center)
          .padding({ left: 9 + INDENT_STEP, right: 8 })
          .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
          .onClick(() => {
            this.onPickSession(row.sessionId, row.title);
          })
        }, (row: SessionRow) => `a|${row.sessionId}|${row.pendingInteraction}|${row.lastError}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ------------------------------------------------------------ 通用行

  /** 侧栏动作行：照 DSH 的 .sessionRow / .projectRow（14 号字、深色文字、6px 图标间距、按下用 interactive-bg-hover）。 */
  @Builder
  actionRow(icon: Resource, label: string, action: () => void) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.menuIcon])
        .margin({ right: 6 })
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
    .alignItems(VerticalAlign.Center)
    .padding({ left: 9, right: 8 })
    .borderRadius(Theme.radiusMd)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(action)
  }

  @Builder
  hint(text: string) {
    Text(text)
      .fontSize(Theme.fontTiny)
      .fontColor(Theme.labelSecondary)
      .width('100%')
      .padding({ left: 9 + INDENT_STEP, right: 8, top: Theme.gapSm, bottom: Theme.gapSm })
  }

  /** 底部常驻入口：只留新建会话 / 定时任务 / 全部会话。 */
  @Builder
  toolsSection() {
    Column() {
      this.actionRow(Icons.clock, '定时任务', () => {
        this.nav.pushPathByName('schedules', '');
      })
      this.actionRow(Icons.grid, '统计（token 用量）', () => {
        this.nav.pushPathByName('stats', '');
      })
    }
    .width('100%')
    .padding({ top: Theme.gapXs, bottom: Theme.gapSm })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
    Column() {
      this.headerBar()

      if (this.attentionRows().length > 0) {
        this.attentionArea()
        Divider().color(Theme.borderL2).strokeWidth(0.5)
      }

      Scroll() {
        Column() {
          if (this.hostStates.length === 0) {
            this.hint(this.probing ? '正在探测已配对的电脑…' : '还没有配对任何电脑，点右上角「＋」扫码配对。')
          }
          ForEach(this.hostStates, (item: HostState) => {
            this.deviceFolder(item)
          }, (item: HostState) => `d|${item.instanceId}|${item.online}|${item.active}|${this.isDeviceOpen(item.instanceId)}`)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        // 内容比视口矮时也要从顶部往下排（Scroll 默认会把子内容竖向居中，设备少的时候
        // 第一台电脑会掉到屏幕中间去）；minHeight 撑满视口只是为了让 justifyContent 生效
        .justifyContent(FlexAlign.Start)
        .constraintSize({ minHeight: '100%' })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Divider().color(Theme.borderL2).strokeWidth(0.5)

      this.toolsSection()
    }
    .width(DRAWER_WIDTH)
    .height('100%')
    .backgroundColor(Specific.sidebarFill)
    // 底部手势条那块安全区也要画上抽屉底色，否则抽屉下缘会露出一条底色（深色模式下像一条黑边）
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .opacity(this.reveal)

      if (this.actionOpen) {
        this.sessionActionPanel()
      }
    }
    .width(DRAWER_WIDTH)
    .height('100%')
    .opacity(this.reveal)
  }
}