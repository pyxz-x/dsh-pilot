/**
 * 工作台左侧抽屉（DSH Pilot 主页的左拉栏）。
 *
 * 布局对齐「电脑端 DSH 侧边栏 + 安卓版 AI-HUB 抽屉」：
 *   顶部  设备区 —— 已配对电脑与「实际拨得通吗」的区分（HostStatus），可展开切换设备；
 *   中间  Tabs   —— 会话 / 工作区 / 已归档 三个视图，各自惰性加载；
 *   底部  工具区 —— 模型、定时、Git、文件、设置，常驻不随 Tabs 滚动。
 *
 * 对外只暴露一组回调（onPickSession / onNewSession / ...），数据自己从 appState 取；
 * 换设备后三个视图的数据全部作废重拉（api 是绑在 HostProfile 上的，换了电脑就换了一套数据）。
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
/** 设备列表展开后的最大高度，超了内部滚动，别把底部工具区顶出去。 */
const DEVICE_LIST_MAX_HEIGHT: number = 240;
/** 会话视图一次拉多少条。 */
const SESSION_LIMIT: number = 30;
/** 归档视图一次拉多少条。 */
const ARCHIVED_LIMIT: number = 50;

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

@Component
export struct WorkbenchDrawer {
  nav: NavPathStack = new NavPathStack();
  @Prop activeSessionId: string = '';
  /** 父组件 +1 时重新探测设备并重拉三个视图的数据。 */
  @Prop @Watch('onRefreshTick') refreshTick: number = 0;
  /**
   * 抽屉内容的显示程度 0..1（父组件用 drawerProgress 喂进来）。
   * 跟手拖动时内容跟着淡入，而不是滑到位才突然出现——对齐安卓 `DrawerBody` 的揭示感。
   */
  @Prop reveal: number = 1;

  onPickSession: (sessionId: string, title: string) => void = (sessionId: string, title: string): void => {};
  onNewSession: () => void = (): void => {};
  onClose: () => void = (): void => {};
  /** 「全部会话」→ 打开会话管理页（重命名 / 分叉 / 归档）。 */
  onOpenAllSessions: () => void = (): void => {};
  /** 「添加设备」→ 配对向导。 */
  onAddDevice: () => void = (): void => {};
  /** 切换设备后通知父组件。 */
  onHostChanged: () => void = (): void => {};

  // ---------------- 设备区 ----------------
  @State hostStates: HostState[] = [];
  @State probing: boolean = false;
  @State deviceExpanded: boolean = false;

  // ---------------- 三个视图（惰性加载）----------------
  @State paneIndex: number = 0;
  @State sessions: SessionRow[] = [];
  @State sessionsLoading: boolean = false;
  @State workspaces: WorkspaceRow[] = [];
  @State workspacesLoading: boolean = false;
  @State archived: SessionRow[] = [];
  @State archivedLoading: boolean = false;
  /** 「需要注意」区域是否展开（安卓 DrawerAttentionArea 的展开态）。 */
  @State attentionOpen: boolean = false;

  aboutToAppear(): void {
    this.probe();
    this.loadSessions();
  }

  /** 父组件把 refreshTick +1：重探设备 + 重拉数据。 */
  private onRefreshTick(): void {
    this.probe();
    this.loadSessions();
    if (this.paneIndex === 1) {
      this.loadWorkspaces();
    }
    if (this.paneIndex === 2) {
      this.loadArchived();
    }
  }

  private onTabChange(index: number): void {
    this.paneIndex = index;
    if (index === 1) {
      this.loadWorkspaces();
    }
    if (index === 2) {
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
      // 子代理会话（parentSessionId 非空）不进抽屉：宿主侧要求走「子代理投递」，点进去只会报错。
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

  /** 换设备：重建 client / api，三个视图的数据全部作废重拉。 */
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
    await this.probe();
    this.onHostChanged();
    await this.loadSessions();
    if (this.paneIndex === 1) {
      await this.loadWorkspaces();
    }
    if (this.paneIndex === 2) {
      await this.loadArchived();
    }
  }

  // ------------------------------------------------------------ 取值辅助

  private activeState(): HostState | undefined {
    for (let i = 0; i < this.hostStates.length; i++) {
      if (this.hostStates[i].instanceId === appState.activeInstanceId) {
        return this.hostStates[i];
      }
    }
    return undefined;
  }

  private activeDotColor(): ResourceColor {
    const state: HostState | undefined = this.activeState();
    return state !== undefined && state.online ? Theme.stateSuccessPrimary : Theme.labelTertiary;
  }

  private activeName(): string {
    const state: HostState | undefined = this.activeState();
    if (state !== undefined && state.name.length > 0) {
      return state.name;
    }
    const host = appState.activeHost();
    if (host !== undefined && host.name.length > 0) {
      return host.name;
    }
    return '未连接电脑';
  }

  /** 设备名下面那行小字：平台 + instanceId 前 8 位。 */
  private activeMeta(): string {
    const state: HostState | undefined = this.activeState();
    const host = appState.activeHost();
    let platform: string = state !== undefined ? state.platform : '';
    if (platform.length === 0 && host !== undefined) {
      platform = host.hostPlatform;
    }
    let id: string = host !== undefined ? host.instanceId : '';
    if (id.length === 0 && state !== undefined) {
      id = state.instanceId;
    }
    const short: string = id.length > 8 ? id.substring(0, 8) : id;
    if (platform.length === 0 && short.length === 0) {
      return '未连接电脑';
    }
    if (platform.length === 0) {
      return short;
    }
    if (short.length === 0) {
      return platform;
    }
    return `${platform} · ${short}`;
  }

  private hostListHeight(): number {
    const wanted: number = this.hostStates.length * Theme.rowHeight;
    return wanted > DEVICE_LIST_MAX_HEIGHT ? DEVICE_LIST_MAX_HEIGHT : wanted;
  }

  private workspaceTitle(row: WorkspaceRow): string {
    if (row.title.length > 0) {
      return row.title;
    }
    const base: string = baseName(row.path);
    return base.length > 0 ? base : '未命名工作区';
  }

  private workspaceMeta(row: WorkspaceRow): string {
    const path: string = row.path.length > 0 ? row.path : '无路径';
    return `${row.sessionCount} 个会话 · ${path}`;
  }

  private openModels(): void {
    const params: Record<string, string> = { 'sessionId': this.activeSessionId };
    this.nav.pushPathByName('models', params);
  }

  // ------------------------------------------------------------ 视图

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

  private toggleAttention(): void {
    animateTo({ duration: Theme.motionBase, curve: Curve.FastOutSlowIn }, () => {
      this.attentionOpen = !this.attentionOpen;
    });
  }

  /**
   * 需要注意的会话（对齐安卓 `DrawerAttentionArea`）：
   * 有就露一条窄带，点开才铺开会话行——不占常驻空间，但不会被列表淹掉。
   */
  @Builder
  attentionArea() {
    Column() {
      Row() {
        SymbolGlyph(Icons.warning)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.stateWarnPrimary])
        Text('需要注意')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .margin({ left: Theme.gapSm })
        CountUpText({ target: this.attentionRows().length })
          .margin({ left: Theme.gapSm })
        Blank()
        SymbolGlyph(this.attentionOpen ? Icons.chevronUp : Icons.chevronDown)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelSecondary])
      }
      .width('100%')
      .constraintSize({ minHeight: Theme.touchTarget })
      .alignItems(VerticalAlign.Center)
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.toggleAttention();
      })

      if (this.attentionOpen) {
        Column() {
          ForEach(this.attentionRows(), (row: SessionRow) => {
            Row() {
              Circle()
                .width(6)
                .height(6)
                .fill(Theme.stateWarnPrimary)
              Column() {
                Text(row.title.length > 0 ? row.title : '未命名会话')
                  .fontSize(Theme.fontSmall)
                  .fontColor(Theme.labelPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(this.attentionReason(row))
                  .fontSize(Theme.fontMicro)
                  .fontColor(Theme.labelTertiary)
                  .maxLines(1)
                  .margin({ top: 2 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .margin({ left: Theme.gapSm })
            }
            .width('100%')
            .constraintSize({ minHeight: Theme.touchTarget })
            .alignItems(VerticalAlign.Center)
            .padding({ left: Theme.gapSm, right: Theme.gapSm })
            .borderRadius(Theme.radiusMd)
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.onPickSession(row.sessionId, row.title);
            })
          }, (row: SessionRow) => `a|${row.sessionId}|${row.pendingInteraction}|${row.lastError}`)
        }
        .width('100%')
        .padding({ left: Theme.gapXs, right: Theme.gapXs, bottom: Theme.gapSm })
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 })),
          TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 }))
        ))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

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
      SymbolGlyph(Icons.close)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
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

  /** 设备区：当前设备 + 状态，点整行展开/收起已配对设备列表。 */
  @Builder
  deviceSection() {
    Column() {
      Row() {
        Circle()
          .width(8)
          .height(8)
          .fill(this.activeDotColor())
        Column() {
          Text(this.activeName())
            .fontSize(Theme.fontTitle)
            .fontColor(Theme.labelPrimary)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(HostStatus.describe(this.activeState()))
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: Theme.gapXs })
          Text(this.activeMeta())
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: Theme.gapXs })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: Theme.gapSm })

        SymbolGlyph(this.deviceExpanded ? Icons.chevronUp : Icons.chevronDown)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelSecondary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
      }
      .width('100%')
      .constraintSize({ minHeight: Theme.rowHeight })
      .alignItems(VerticalAlign.Center)
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        animateTo({ duration: Theme.motionFast, curve: Curve.FastOutSlowIn }, () => {
          this.deviceExpanded = !this.deviceExpanded;
        });
      })

      if (this.deviceExpanded) {
        if (this.hostStates.length === 0) {
          Text('还没有配对任何电脑，先用「添加设备」扫码配对。')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .width('100%')
            .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
        } else {
          List() {
            ForEach(this.hostStates, (item: HostState) => {
              ListItem() {
                this.hostRow(item)
              }
            }, (item: HostState) => item.instanceId)
          }
          .width('100%')
          .height(this.hostListHeight())
          .edgeEffect(EdgeEffect.Spring)
          .scrollBar(BarState.Off)
          .divider({ strokeWidth: 0.5, color: Theme.borderL2 })
        }
      }

      Row() {
        this.deviceAction(Icons.add, '添加设备', () => {
          this.onAddDevice();
        })
        this.deviceAction(Icons.refresh, this.probing ? '探测中…' : '刷新', () => {
          this.probe();
        })
      }
      .width('100%')
      .margin({ top: Theme.gapXs, bottom: Theme.gapSm })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  deviceAction(icon: Resource, label: string, action: () => void) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.brandPrimary])
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ left: Theme.gapXs })
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: Theme.touchTarget })
    .alignItems(VerticalAlign.Center)
    .borderRadius(Theme.radiusSm)
    .stateStyles({ pressed: { .opacity(0.6) } })
    .onClick(action)
  }

  /** 一台已配对电脑：状态点 + 名称 + 状态文案；右侧单独一个重探按钮。 */
  @Builder
  hostRow(item: HostState) {
    Row() {
      Row() {
        Circle()
          .width(8)
          .height(8)
          .fill(item.online ? Theme.stateSuccessPrimary : Theme.labelTertiary)
        Column() {
          Text(item.name.length > 0 ? item.name : '未命名电脑')
            .fontSize(Theme.fontBody)
            .fontColor(item.active ? Theme.brandPrimary : Theme.labelPrimary)
            .fontWeight(item.active ? FontWeight.Medium : FontWeight.Normal)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(HostStatus.describe(item))
            .fontSize(Theme.fontTiny)
            .fontColor(item.online ? Theme.labelSecondary : Theme.labelTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: Theme.gapXs })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: Theme.gapSm })

        if (item.active) {
          Text('当前')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.brandPrimary)
            .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapXs, bottom: Theme.gapXs })
            .borderRadius(Theme.radiusMd)
            .backgroundColor(Theme.stateBusinessTertiary)
            .margin({ left: Theme.gapXs })
        }
      }
      .layoutWeight(1)
      .constraintSize({ minHeight: Theme.rowHeight })
      .alignItems(VerticalAlign.Center)
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.pickHost(item);
      })

      SymbolGlyph(Icons.refresh)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelTertiary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('重新探测设备')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.probe();
        })
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .alignItems(VerticalAlign.Center)
  }

  // ---------------- 会话视图 ----------------

  @Builder
  sessionsView() {
    Column() {
      this.groupHeadActions('会话', Icons.add, '新建会话', () => {
        this.onNewSession();
      }, Icons.list, '全部会话（重命名 / 分叉 / 归档）', () => {
        this.onOpenAllSessions();
      })

      if (this.sessions.length === 0 && this.sessionsLoading) {
        // 骨架屏：安卓版用 StatsSkeleton，这里换成会呼吸的灰条，避免一行字闪一下再变列表
        SkeletonRows({ count: 6 })
      } else if (this.sessions.length === 0) {
        this.hint('还没有会话，点上面「新建会话」开一个')
      } else {
        List() {
          ForEach(this.sessions, (row: SessionRow) => {
            ListItem() {
              this.sessionRow(row)
            }
          }, (row: SessionRow) => `s|${row.sessionId}|${row.updatedAt}|${row.title}|${row.running}|${row.pendingInteraction}`)
        }
        .layoutWeight(1)
        .width('100%')
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * 行内时间：对齐 DSH `Rows.module.css` 的 10px 三级色时间档。
   * 只在抽屉重建时算一次，不需要秒级刷新。
   */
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

  @Builder
  sessionRow(row: SessionRow) {
    Column() {
      Row() {
        if (row.running) {
          Circle()
            .width(8)
            .height(8)
            .fill(Theme.brandPrimary)
            .margin({ right: Theme.gapXs + 2 })
        }
        Text(row.title.length > 0 ? row.title : '未命名会话')
          .fontSize(Theme.fontBody)
          .fontColor(row.sessionId === this.activeSessionId ? Theme.brandPrimary : Theme.labelPrimary)
          .fontWeight(row.sessionId === this.activeSessionId ? FontWeight.Medium : FontWeight.Normal)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (row.pendingInteraction.length > 0) {
          Text('待处理')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.stateWarnPrimary)
            .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapXs, bottom: Theme.gapXs })
            .borderRadius(Theme.radiusMd)
            .backgroundColor(Theme.stateWarnTertiary)
            .margin({ left: Theme.gapXs })
        }
        Text(this.stamp(row))
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .margin({ left: Theme.gapSm })
      }
      .width('100%')

      if (row.previewText.length > 0) {
        Text(row.previewText)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: Theme.gapXs })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 9, right: 8 })
    .borderRadius(Theme.radiusMd)
    .backgroundColor(row.sessionId === this.activeSessionId ? Theme.interactiveBgHover : Color.Transparent)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(() => {
      this.onPickSession(row.sessionId, row.title);
    })
  }

  // ---------------- 工作区视图 ----------------

  @Builder
  workspacesView() {
    Column() {
      this.groupHead('工作区')
      if (this.workspaces.length === 0 && this.workspacesLoading) {
        SkeletonRows({ count: 4 })
      } else if (this.workspaces.length === 0) {
        this.hint('还没有工作区')
      } else {
        List() {
          ForEach(this.workspaces, (row: WorkspaceRow) => {
            ListItem() {
              this.workspaceRow(row)
            }
          }, (row: WorkspaceRow) => `w|${row.workspaceId}|${row.sessionCount}|${row.title}`)
        }
        .layoutWeight(1)
        .width('100%')
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  workspaceRow(row: WorkspaceRow) {
    Column() {
      Row() {
        SymbolGlyph(Icons.folder)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.menuIcon])
          .margin({ right: Theme.gapSm })
        Text(this.workspaceTitle(row))
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')

      Text(this.workspaceMeta(row))
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ left: Theme.iconSizeSm + Theme.gapSm })
        .margin({ top: Theme.gapXs })
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 9, right: 8 })
    .borderRadius(Theme.radiusMd)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(() => {
      this.nav.pushPathByName('workspaces', '');
    })
  }

  // ---------------- 已归档视图 ----------------

  @Builder
  archivedView() {
    Column() {
      this.groupHead('已归档')
      if (this.archived.length === 0 && this.archivedLoading) {
        SkeletonRows({ count: 4 })
      } else if (this.archived.length === 0) {
        this.hint('没有归档的会话')
      } else {
        List() {
          ForEach(this.archived, (row: SessionRow) => {
            ListItem() {
              this.archivedRow(row)
            }
          }, (row: SessionRow) => `a|${row.sessionId}|${row.updatedAt}|${row.title}`)
        }
        .layoutWeight(1)
        .width('100%')
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  archivedRow(row: SessionRow) {
    Column() {
      Row() {
        Text(row.title.length > 0 ? row.title : '未命名会话')
          .fontSize(Theme.fontBody)
          .fontColor(row.sessionId === this.activeSessionId ? Theme.brandPrimary : Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('归档')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ left: Theme.gapXs })
        Text(this.stamp(row))
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .margin({ left: Theme.gapSm })
      }
      .width('100%')

      if (row.previewText.length > 0) {
        Text(row.previewText)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: Theme.gapXs })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 9, right: 8 })
    .borderRadius(Theme.radiusMd)
    .backgroundColor(row.sessionId === this.activeSessionId ? Theme.interactiveBgHover : Color.Transparent)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(() => {
      this.onPickSession(row.sessionId, row.title);
    })
  }

  // ---------------- 通用行 ----------------

  /** 侧栏动作行：照 DSH 的 .sessionRow / .projectRow（14 号字、深色文字、6px 图标间距、按下用 interactive-bg-hover）。 */
  @Builder
  actionRow(icon: Resource, label: string, action: () => void) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.menuIcon])
        .margin({ right: 6 })
      Text(label)
        .fontSize(Theme.fontBody)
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

  /** 分组标题行：DSH 侧栏的分区头是 12/500 三级色，右侧挂图标按钮，行高 28。 */
  @Builder
  groupHead(label: string) {
    Row() {
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelTertiary)
        .layoutWeight(1)
    }
    .width('100%')
    .height(28)
    .padding({ left: 9, right: 8 })
    .alignItems(VerticalAlign.Center)
  }

  /** 带图标按钮的分组头：会话区用它放「全部会话」「新建会话」。 */
  @Builder
  groupHeadActions(label: string, primaryIcon: Resource, primaryHint: string, onPrimary: () => void,
                   secondaryIcon: Resource, secondaryHint: string, onSecondary: () => void) {
    Row() {
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelTertiary)
        .layoutWeight(1)
      SymbolGlyph(secondaryIcon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .width(28)
        .height(28)
        .accessibilityText(secondaryHint)
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          onSecondary();
        })
      SymbolGlyph(primaryIcon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .width(28)
        .height(28)
        .accessibilityText(primaryHint)
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          onPrimary();
        })
    }
    .width('100%')
    .height(28)
    .padding({ left: 9, right: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  hint(text: string) {
    Text(text)
      .fontSize(Theme.fontSmall)
      .fontColor(Theme.labelSecondary)
      .width('100%')
      .padding({ top: Theme.gapLg, bottom: Theme.gapLg })
  }

  @Builder
  toolsSection() {
    Column() {
      this.toolRow(Icons.grid, '模型与渠道', () => {
        this.openModels();
      })
      this.toolRow(Icons.clock, '定时任务', () => {
        this.nav.pushPathByName('schedules', '');
      })
      this.toolRow(Icons.git, 'Git', () => {
        this.nav.pushPathByName('git', '');
      })
      this.toolRow(Icons.folder, '工作区文件', () => {
        this.nav.pushPathByName('files', '');
      })
      this.toolRow(Icons.settings, '连接线路与设置', () => {
        this.nav.pushPathByName('settings', '');
      })
    }
    .width('100%')
    .padding({ top: Theme.gapXs, bottom: Theme.gapSm })
  }

  @Builder
  toolRow(icon: Resource, label: string, action: () => void) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.menuIcon])
        .margin({ right: Theme.gap })
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      SymbolGlyph(Icons.chevronRight)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelTertiary])
    }
    .width('100%')
    .height(Theme.rowHeight)
    .alignItems(VerticalAlign.Center)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(action)
  }

  build() {
    Column() {
      this.headerBar()
      this.deviceSection()

      if (this.attentionRows().length > 0) {
        this.attentionArea()
        Divider().color(Theme.borderL2).strokeWidth(0.5)
      }

      Tabs({ barPosition: BarPosition.Start, index: this.paneIndex }) {
        TabContent() {
          this.sessionsView()
        }
        .tabBar(new SubTabBarStyle('会话'))

        TabContent() {
          this.workspacesView()
        }
        .tabBar(new SubTabBarStyle('工作区'))

        TabContent() {
          this.archivedView()
        }
        .tabBar(new SubTabBarStyle('已归档'))
      }
      .barMode(BarMode.Fixed)
      .barHeight(48)
      .animationDuration(Theme.motionBase)
      .width('100%')
      .layoutWeight(1)
      .onChange((index: number) => {
        this.onTabChange(index);
      })

      Divider().color(Theme.borderL2).strokeWidth(0.5)

      this.toolsSection()
    }
    .width(DRAWER_WIDTH)
    .height('100%')
    .backgroundColor(Specific.sidebarFill)
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .opacity(this.reveal)
  }
}
