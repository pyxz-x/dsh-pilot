import { promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { ToastHub } from '../common/ToastHub';
import { Icons } from '../common/Icons';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import { SessionRow, SessionsPage } from '../model/Session';
import { HostProfile } from '../model/Host';
import { SessionTile } from '../components/SessionTile';
import { Permission, PermissionDenial } from '../service/Permission';
import { HostPickerSheet } from '../components/HostPickerSheet';

const TAG = 'HomePage';

/**
 * 跳转聊天页的路由参数。
 * ArkTS 禁止把对象字面量赋给 Record 这类索引签名类型（arkts-no-untyped-obj-literals），
 * 所以这里必须声明一个具名 interface 再标注。
 */
interface ChatRouteParams {
  sessionId: string;
  title: string;
}
/** 新建会话时 cwd 的兜底值（宿主是 Windows，形如 G:\\repo）。 */
const FALLBACK_CWD: string = 'G:\\';
/** 列表最长 50 条，和 API 的 limit 对齐。 */
const PAGE_SIZE: number = 50;
/** 自动轮询间隔（毫秒）：不打扰、又能从聊天页返回后刷出状态。 */
const POLL_INTERVAL: number = 1500;
/** 网络刷新最小间隔（毫秒），避免轮询把宿主打爆。 */
const MIN_REFRESH_GAP: number = 12000;

function toast(message: string): void {
  ToastHub.push(message);
}

function errorText(err: Object): string {
  const denial: PermissionDenial | undefined = Permission.fromError(err);
  if (denial !== undefined) {
    return Permission.explain(denial);
  }
  if (err instanceof Error) {
    const text: string = err.message;
    return text.length > 0 ? text : '未知错误';
  }
  return String(err);
}

function startOfDay(ms: number): number {
  const d: Date = new Date(ms);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
}

/** 相对时间：刚刚 / x 分钟前 / x 小时前 / 昨天 / M月d日。 */
function relativeTime(at: number, now: number): string {
  if (at <= 0) {
    return '';
  }
  const diff: number = now - at;
  if (diff < 0) {
    return '刚刚';
  }
  const minute: number = 60000;
  const hour: number = 60 * minute;
  const day: number = 24 * hour;
  if (diff < minute) {
    return '刚刚';
  }
  if (diff < hour) {
    return `${Math.floor(diff / minute)} 分钟前`;
  }
  if (diff < day) {
    return `${Math.floor(diff / hour)} 小时前`;
  }
  const d: Date = new Date(at);
  const calendarDays: number = Math.floor((startOfDay(now) - startOfDay(at)) / day);
  if (calendarDays === 1) {
    return '昨天';
  }
  const nd: Date = new Date(now);
  if (d.getFullYear() === nd.getFullYear()) {
    return `${d.getMonth() + 1}月${d.getDate()}日`;
  }
  return `${d.getFullYear()}/${d.getMonth() + 1}/${d.getDate()}`;
}

/**
 * 首页：会话列表。
 *
 * 由主控的 NavDestination 包裹（隐藏标题栏、背景 Theme.bgBase），所以这里自己画顶部栏。
 * 路由：'chat'（{sessionId, title}）、'pair'、'settings'。
 */
@Component
export struct HomePage {
  nav: NavPathStack = new NavPathStack();

  /** appState.init() 是否已经跑完（它不在状态管理里，只能自己等）。 */
  @State booted: boolean = false;
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State rows: SessionRow[] = [];
  @State archived: boolean = false;
  @State error: string = '';

  // 宿主信息（appState 不是 @State，所以要抄一份到本地状态里才能触发刷新）
  @State hostCount: number = 0;
  @State hostName: string = '';
  @State activeInstanceId: string = '';
  @State hostTitles: string[] = [];
  @State hostIds: string[] = [];
  @State hostSheetVisible: boolean = false;
  /**
   * 页面级半模态分发：一个组件只能挂一个 bindSheet，所以用 sheetKind 决定显示哪份内容，
   * sheetOpen 只负责开/关（关闭时保留 sheetKind，避免退场动画中途内容变空）。
   */
  @State sheetOpen: boolean = false;
  @State sheetKind: string = '';
  /** 左侧会话抽屉是否展开（SideBarContainer.showSideBar） */
  @State drawerOpen: boolean = false;

  // 新建会话
  @State cwdInput: string = FALLBACK_CWD;
  @State creating: boolean = false;

  // 会话操作面板
  @State sheetId: string = '';
  @State sheetTitle: string = '';
  @State sheetPinned: boolean = false;
  @State busyAction: boolean = false;
  @State renameInput: string = '';

  @State nowMs: number = Date.now();

  private timer: number = -1;
  private bootTries: number = 0;
  private lastLoadAt: number = 0;
  private inFlight: boolean = false;
  private cwdDefault: string = FALLBACK_CWD;

  // ------------------------------------------------------------ 生命周期

  aboutToAppear(): void {
    this.waitBoot();
    this.timer = setInterval(() => {
      this.tick();
    }, POLL_INTERVAL);
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  /** 轮询 appState.loaded：它由 EntryAbility 异步填充，页面可能先于它 build。 */
  private waitBoot(): void {
    if (appState.loaded) {
      this.booted = true;
      this.syncHost();
      this.load(false);
      return;
    }
    if (this.bootTries >= 60) {
      this.booted = true;
      this.syncHost();
      this.loading = false;
      return;
    }
    this.bootTries++;
    setTimeout(() => {
      this.waitBoot();
    }, 100);
  }

  /** 每 1.5 秒一次：刷相对时间、同步宿主、按需拉列表。 */
  private tick(): void {
    const now: number = Date.now();
    if (Math.floor(now / 60000) !== Math.floor(this.nowMs / 60000)) {
      this.nowMs = now;
    }
    this.syncHost();
    if (!this.booted || this.inFlight || this.hostCount === 0) {
      return;
    }
    if (this.lastLoadAt !== 0 && now - this.lastLoadAt < MIN_REFRESH_GAP) {
      return;
    }
    this.load(true);
  }

  // ------------------------------------------------------------ 数据

  /** 把 appState 里的宿主信息抄进本地 @State（宿主变化时同时重拉列表）。 */
  private syncHost(): void {
    const titles: string[] = [];
    const ids: string[] = [];
    const list: HostProfile[] = appState.hosts;
    for (let i = 0; i < list.length; i++) {
      titles.push(list[i].name.length > 0 ? list[i].name : '未命名宿主');
      ids.push(list[i].instanceId);
    }
    const changed: boolean = titles.join('\u0001') !== this.hostTitles.join('\u0001');
    if (changed) {
      this.hostTitles = titles;
      this.hostIds = ids;
    }
    const host: HostProfile | undefined = appState.activeHost();
    this.hostCount = list.length;
    this.activeInstanceId = appState.activeInstanceId;
    this.hostName = host === undefined ? '' : host.name;
    if (changed) {
      // 换过宿主列表（新增/解绑/切换）就立刻重拉，不必等轮询间隔。
      this.lastLoadAt = 0;
      if (this.booted && !this.inFlight) {
        this.load(true);
      }
    }
  }

  private async load(silent: boolean): Promise<void> {
    if (this.inFlight) {
      this.refreshing = false;
      return;
    }
    const api = appState.api;
    if (api === undefined) {
      this.rows = [];
      this.loading = false;
      this.refreshing = false;
      return;
    }
    this.inFlight = true;
    if (!silent && this.rows.length === 0) {
      this.loading = true;
    }
    try {
      const page: SessionsPage = await api.sessions(this.archived, 0, PAGE_SIZE);
      // 子代理会话（parentSessionId 非空）不进列表：它们的历史/消息接口在宿主侧要求
      // 走「子代理投递」，手机端点进去只会拿到 session/agent-busy 的 502。
      const visible: SessionRow[] = page.items.filter((row: SessionRow): boolean => row.parentSessionId.length === 0);
      this.rows = HomePage.sortRows(visible);
      this.error = '';
      this.syncCwdDefault();
    } catch (err) {
      // 失败时保留上一次的数据，只在顶部提示。
      this.error = errorText(err);
      Logger.warn(`${TAG} 拉取会话列表失败：${this.error}`);
      if (!silent) {
        toast(`加载失败：${this.error}`);
      }
    } finally {
      this.lastLoadAt = Date.now();
      this.loading = false;
      this.refreshing = false;
      this.inFlight = false;
    }
  }

  /** 置顶的排前面，其余保持宿主给的顺序。 */
  private static sortRows(rows: SessionRow[]): SessionRow[] {
    const pinned: SessionRow[] = [];
    const rest: SessionRow[] = [];
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].pinned) {
        pinned.push(rows[i]);
      } else {
        rest.push(rows[i]);
      }
    }
    return pinned.concat(rest);
  }

  /** 新建会话时默认用最近一次会话的 cwd。 */
  private syncCwdDefault(): void {
    for (let i = 0; i < this.rows.length; i++) {
      const cwd: string = this.rows[i].cwd;
      if (cwd.length > 0) {
        this.cwdDefault = cwd;
        return;
      }
    }
    this.cwdDefault = FALLBACK_CWD;
  }

  // ------------------------------------------------------------ 交互

  /** 打开某个半模态（kind：'actions' / 'menu' / 'rename' / 'new'）。 */
  /** 开合左侧会话抽屉（带动效） */
  private toggleDrawer(): void {
    animateTo({ duration: Theme.motionBase, curve: Curve.FastOutSlowIn }, () => {
      this.drawerOpen = !this.drawerOpen;
    });
  }

  /** 收起抽屉：抽屉里点任意一条都先收起来 */
  private closeDrawer(): void {
    if (!this.drawerOpen) {
      return;
    }
    animateTo({ duration: Theme.motionFast, curve: Curve.FastOutSlowIn }, () => {
      this.drawerOpen = false;
    });
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  /** 关闭半模态；sheetKind 保留到下次打开，退场动画期间内容不会塌掉。 */
  private closeSheet(): void {
    this.sheetOpen = false;
  }

  private openChat(sessionId: string): void {
    let title: string = '';
    for (let i = 0; i < this.rows.length; i++) {
      if (this.rows[i].sessionId === sessionId) {
        title = this.rows[i].title;
        break;
      }
    }
    const params: ChatRouteParams = { sessionId: sessionId, title: title };
    this.nav.pushPathByName('chat', params);
  }

  private openPair(): void {
    this.nav.pushPathByName('pair', '');
  }

  private openSettings(): void {
    this.nav.pushPathByName('settings', '');
  }

  private toggleArchived(): void {
    this.archived = !this.archived;
    this.rows = [];
    this.load(false);
  }

  private openNewSheet(): void {
    this.cwdInput = this.cwdDefault;
    this.openSheet('new');
  }

  private async createSession(): Promise<void> {
    if (this.creating) {
      return;
    }
    const cwd: string = this.cwdInput.trim();
    if (cwd.length === 0) {
      toast('请填写电脑上的绝对路径，例如 G:\\repo');
      return;
    }
    const api = appState.api;
    if (api === undefined) {
      toast('当前没有可用的宿主，请先配对');
      return;
    }
    this.creating = true;
    try {
      const sessionId: string = await api.newSession(cwd);
      if (sessionId.length === 0) {
        toast('宿主没有返回会话 id');
        return;
      }
      this.closeSheet();
      toast('会话已创建');
      const params: ChatRouteParams = { sessionId: sessionId, title: '' };
      this.nav.pushPathByName('chat', params);
      this.lastLoadAt = 0;
      this.load(true);
    } catch (err) {
      toast(`创建失败：${errorText(err)}`);
    } finally {
      this.creating = false;
    }
  }

  // ------------------------------------------------------------ 会话操作

  private openActions(row: SessionRow): void {
    if (this.busyAction) {
      return;
    }
    this.sheetId = row.sessionId;
    this.sheetTitle = row.title;
    this.sheetPinned = row.pinned;
    this.openSheet('actions');
  }

  private closeActions(): void {
    this.closeSheet();
    this.busyAction = false;
  }

  private reloadAfterMutation(): void {
    this.lastLoadAt = 0;
    this.load(true);
  }

  private doRename(): void {
    const title = this.renameInput.trim();
    const api = appState.api;
    if (api === undefined || this.sheetId.length === 0) {
      return;
    }
    if (title.length === 0) {
      toast('标题不能为空');
      return;
    }
    this.busyAction = true;
    api.rename(this.sheetId, title).then(() => {
      this.closeSheet();
      this.busyAction = false;
      this.reloadAfterMutation();
      toast('已改名');
    }).catch((err: Error) => {
      this.busyAction = false;
      toast(`改名失败：${err.message}`);
    });
  }

  private doFork(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.busyAction = true;
    api.fork(this.sheetId, 0).then((newId: string) => {
      this.busyAction = false;
      this.closeSheet();
      this.reloadAfterMutation();
      if (newId.length > 0) {
        toast('已分出分支会话');
      }
    }).catch((err: Error) => {
      this.busyAction = false;
      toast(`分支失败：${err.message}`);
    });
  }

  private doPin(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    const next = !this.sheetPinned;
    this.busyAction = true;
    api.pinSession(this.sheetId, next).then(() => {
      this.busyAction = false;
      this.closeSheet();
      this.reloadAfterMutation();
      toast(next ? '已置顶' : '已取消置顶');
    }).catch((err: Error) => {
      this.busyAction = false;
      toast(`置顶失败：${err.message}`);
    });
  }

  private doArchive(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.busyAction = true;
    api.archiveSession(this.sheetId, true).then(() => {
      this.busyAction = false;
      this.closeSheet();
      this.reloadAfterMutation();
      toast('已归档，可在「归档」里找回');
    }).catch((err: Error) => {
      this.busyAction = false;
      toast(`归档失败：${err.message}`);
    });
  }

  private doUnarchive(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.busyAction = true;
    api.unarchiveSession(this.sheetId).then(() => {
      this.busyAction = false;
      this.closeSheet();
      this.reloadAfterMutation();
      toast('已取消归档');
    }).catch((err: Error) => {
      this.busyAction = false;
      toast(`取消归档失败：${err.message}`);
    });
  }

  private pickHost(instanceId: string): void {
    this.hostSheetVisible = false;
    if (instanceId.length === 0 || instanceId === appState.activeInstanceId) {
      return;
    }
    appState.selectHost(instanceId).then(() => {
      this.syncHost();
      this.rows = [];
      this.load(false);
    }).catch((err: Error) => {
      toast(`切换失败：${err.message}`);
    });
  }

  // ------------------------------------------------------------ 视图

  @Builder
  topBar() {
    Row() {
      // 现在首页是「全部会话」页（工作台是根页面），所以左上角有返回。
      SymbolGlyph(Icons.back)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelPrimary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('返回')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.nav.pop();
        })
      Column() {
        Text('DSH Pilot')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.hostCount > 0) {
          Row() {
            Circle()
              .width(8)
              .height(8)
              .fill(Theme.stateSuccessPrimary)
            Text(this.hostName.length > 0 ? this.hostName : '未命名宿主')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .margin({ left: Theme.gapXs })
            if (this.hostCount > 1) {
              SymbolGlyph(Icons.chevronDown)
                .fontSize(Theme.iconSizeSm)
                .fontColor([Theme.labelTertiary])
                .margin({ left: Theme.gapXs })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .margin({ top: Theme.gapXs })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
      .constraintSize({ minHeight: Theme.touchTarget })
      .layoutWeight(1)
      .enabled(this.hostCount > 0)
      .onClick(() => {
        if (this.hostCount > 1) {
          this.hostSheetVisible = true;
        } else {
          this.openSettings();
        }
      })
      .stateStyles({ pressed: { .opacity(0.6) } })

      SymbolGlyph(Icons.menu)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText(this.drawerOpen ? '收起侧边栏' : '打开侧边栏')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.toggleDrawer();
        })
      SymbolGlyph(Icons.settings)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('设置')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.openSettings();
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  /** 当前要渲染的行：就是会话列表。 */
  private displayRows(): SessionRow[] {
    return this.rows;
  }

  @Builder
  statsBar() {
    Row() {
      Text(this.archived ? `${this.rows.length} 个归档会话` : `${this.rows.length} 个会话`)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
      Blank()
      Text(this.archived ? '返回会话' : '归档')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .constraintSize({ minHeight: Theme.touchTarget })
        .textAlign(TextAlign.Center)
        .padding({ left: Theme.gapSm, right: Theme.gapSm })
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.toggleArchived();
        })
      SymbolGlyph(Icons.add)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.brandPrimary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('新建会话')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.openNewSheet();
        })
      SymbolGlyph(Icons.refresh)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('刷新会话列表')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.lastLoadAt = 0;
          this.load(false);
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gapXs })
  }

  @Builder
  loadingView() {
    Column() {
      LoadingProgress()
        .width(30)
        .height(30)
        .color(Theme.brandPrimary)
      Text('正在加载…')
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
      Column() {
        SymbolGlyph(Icons.tools)
          .fontSize(Theme.iconSize * 2)
          .fontColor([Theme.labelTertiary])
        Text('还没有配对电脑')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .margin({ top: Theme.gap })
        Text('在电脑上打开 DSH Pilot 的配对二维码，然后用手机扫一扫，就能把电脑上的会话搬到手机上。')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .textAlign(TextAlign.Center)
          .margin({ top: 8 })
        Button('扫描二维码配对')
          .type(ButtonType.Capsule)
          .width('100%')
          .height(44)
          .backgroundColor(Theme.brandPrimary)
          .fontColor(Theme.labelOnColor)
          .margin({ top: 18 })
          .onClick(() => {
            this.openPair();
          })
        Text('已经配对过？点右上角齿轮可以查看设置')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: 10 })
      }
      .width('100%')
      .padding(20)
      .backgroundColor(Theme.bgLayer1)
      .borderRadius(Theme.radiusLg)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 40 })
  }

  @Builder
  emptyView() {
    Column() {
      SymbolGlyph(Icons.message)
        .fontSize(Theme.iconSize * 2)
        .fontColor([Theme.labelTertiary])
      Text(this.archived ? '还没有归档的会话' : '还没有会话，去电脑上开一个吧')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .margin({ top: 10 })
      Text(this.archived ? '归档的会话会收在这里，随时可以返回会话列表。'
        : '可以在电脑上开一个会话，也可以直接在这里新建。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .textAlign(TextAlign.Center)
        .margin({ top: Theme.gapXs })
      if (!this.archived) {
        Button('新建会话')
          .type(ButtonType.Capsule)
          .height(44)
          .backgroundColor(Theme.brandPrimary)
          .fontColor(Theme.labelOnColor)
          .margin({ top: Theme.gapLg })
          .onClick(() => {
            this.openNewSheet();
          })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  listView() {
    Refresh({ refreshing: $$this.refreshing }) {
      Column() {
        if (this.displayRows().length === 0) {
          this.emptyView()
        } else {
          List({ space: Theme.gapSm }) {
            ForEach(this.displayRows(), (row: SessionRow) => {
              ListItem() {
                Column() {
                  SessionTile({
                  sessionId: row.sessionId,
                  title: row.title,
                  previewRole: row.previewRole,
                  previewText: row.previewText,
                  timeText: relativeTime(row.previewAt > 0 ? row.previewAt : row.updatedAt, this.nowMs),
                  running: row.running,
                  pendingText: row.pendingInteraction,
                  pinned: row.pinned,
                  lastError: row.lastError,
                    onSelect: (sessionId: string) => {
                      this.openChat(sessionId);
                    }
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: Theme.rowHeight })
                .gesture(LongPressGesture({ repeat: false }).onAction(() => {
                  this.openActions(row);
                }))
              }
            }, (row: SessionRow) => `${row.sessionId}|${row.updatedAt}|${row.title}|${row.running}|${row.pendingInteraction}|${row.lastError}`)
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapXs, bottom: Theme.gap })
        }
      }
      .width('100%')
      .height('100%')
    }
    .onRefreshing(() => {
      this.load(true);
    })
    .layoutWeight(1)
  }

  /** 一个组件只能挂一个 bindSheet：按 sheetKind 分发到四份半模态内容。 */
  @Builder
  sheetContent() {
    if (this.sheetKind === 'actions') {
      this.actionsSheetBody()
    } else if (this.sheetKind === 'rename') {
      this.renameSheetBody()
    } else if (this.sheetKind === 'new') {
      this.newSheetBody()
    }
  }

  /** 会话操作半模态：遮罩 / 圆角 / 拖拽条 / 下滑关闭都交给系统 bindSheet。 */
  @Builder
  actionsSheetBody() {
    Column() {
      Text(this.sheetTitle.length > 0 ? this.sheetTitle : '会话操作')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      Text(this.sheetId)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: Theme.gapXs })

      this.actionRow(Icons.edit, '改名', () => {
        this.renameInput = this.sheetTitle;
        this.sheetKind = 'rename';
      })
      this.actionRow(Icons.fork, '分出分支会话', () => {
        this.doFork();
      })
      this.actionRow(Icons.pin, this.sheetPinned ? '取消置顶' : '置顶', () => {
        this.doPin();
      })
      if (this.archived) {
        this.actionRow(Icons.archive, '取消归档', () => {
          this.doUnarchive();
        })
      } else {
        this.actionRow(Icons.archive, '归档（从列表隐藏）', () => {
          this.doArchive();
        })
      }
      Button('取消')
        .width('100%')
        .type(ButtonType.Capsule)
        .backgroundColor(Theme.bgLayer3)
        .fontColor(Theme.labelSecondary)
        .margin({ top: Theme.gap })
        .onClick(() => {
          this.closeActions();
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  /** 半模态里的一行：热区 ≥ Theme.rowHeight，行首配语义图标，按下有背景反馈。 */
  @Builder
  actionRow(icon: Resource, label: string, action: () => void) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.menuIcon])
        .margin({ right: Theme.gap })
      Text(label)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (!this.busyAction) {
        action();
      }
    })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
  }

  /** 左侧抽屉：宿主信息、工具入口、会话列表（点一条直接进聊天）。 */
  @Builder
  drawerPane() {
    Column() {
      Row() {
        Column() {
          Text(this.hostName.length > 0 ? this.hostName : '未连接电脑')
            .fontSize(Theme.fontTitle)
            .fontColor(Theme.labelPrimary)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`共 ${this.rows.length} 个会话`)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelSecondary)
            .margin({ top: Theme.gapXs })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSize)
          .fontColor([Theme.labelSecondary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('收起侧边栏')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.closeDrawer();
          })
      }
      .width('100%')
      .height(Theme.topBarHeight)
      .alignItems(VerticalAlign.Center)
      .padding({ left: Theme.gutter, right: Theme.gapSm })

      Divider().color(Theme.borderL2)

      Scroll() {
        Column() {
          this.drawerEntry(Icons.folder, '工作区与项目', () => {
            this.nav.pushPathByName('workspaces', '');
          })
          this.drawerEntry(Icons.grid, '模型与渠道', () => {
            this.nav.pushPathByName('models', '');
          })
          this.drawerEntry(Icons.clock, '定时任务', () => {
            this.nav.pushPathByName('schedules', '');
          })
          this.drawerEntry(Icons.git, 'Git', () => {
            this.nav.pushPathByName('git', '');
          })
          this.drawerEntry(Icons.settings, '连接线路与设置', () => {
            this.openSettings();
          })

          Divider().color(Theme.borderL2).margin({ top: Theme.gapSm, bottom: Theme.gapSm })

          Row() {
            Text('会话')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelSecondary)
              .layoutWeight(1)
            Row() {
              SymbolGlyph(Icons.add)
                .fontSize(Theme.iconSizeSm)
                .fontColor([Theme.brandPrimary])
              Text('新建')
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.brandPrimary)
                .margin({ left: Theme.gapXs })
            }
            .constraintSize({ minHeight: Theme.touchTarget })
            .alignItems(VerticalAlign.Center)
            .accessibilityText('新建会话')
            .onClick(() => {
              this.closeDrawer();
              this.openNewSheet();
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          ForEach(this.rows, (row: SessionRow) => {
            this.drawerSessionRow(row)
          }, (row: SessionRow) => `drawer|${row.sessionId}|${row.updatedAt}|${row.title}|${row.running}`)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gapLg })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgLayer2)
  }

  /** 抽屉里的一行工具入口 */
  @Builder
  drawerEntry(icon: Resource, label: string, action: () => void) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.menuIcon])
        .margin({ right: Theme.gap })
      Text(label)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      SymbolGlyph(Icons.chevronRight)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelTertiary])
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.touchTarget })
    .alignItems(VerticalAlign.Center)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.closeDrawer();
      action();
    })
  }

  /** 抽屉里的会话行：点一下直接进这个会话 */
  @Builder
  drawerSessionRow(row: SessionRow) {
    Column() {
      Row() {
        if (row.running) {
          Circle()
            .width(6)
            .height(6)
            .fill(Theme.brandPrimary)
            .margin({ right: Theme.gapXs })
        }
        Text(row.title.length > 0 ? row.title : '未命名会话')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(relativeTime(row.previewAt > 0 ? row.previewAt : row.updatedAt, this.nowMs))
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ left: Theme.gapSm })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (row.previewText.length > 0) {
        Text(row.previewText)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: 2 })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .justifyContent(FlexAlign.Center)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.closeDrawer();
      this.openChat(row.sessionId);
    })
  }

  /** 改会话名半模态（带输入框，键盘避让走 SheetKeyboardAvoidMode.RESIZE_ONLY）。 */
  @Builder
  renameSheetBody() {
    Column() {
      Text('改会话名')
        .fontSize(Theme.fontTitle)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
      TextInput({ text: this.renameInput, placeholder: '新的标题' })
        .height(44)
        .margin({ top: Theme.gap })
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
            this.closeSheet();
          })
        Button(this.busyAction ? '保存中…' : '保存')
          .layoutWeight(1)
          .type(ButtonType.Capsule)
          .backgroundColor(Theme.brandPrimary)
          .fontColor(Theme.labelOnColor)
          .margin({ left: Theme.gapSm })
          .enabled(!this.busyAction)
          .onClick(() => {
            this.doRename();
          })
      }
      .width('100%')
      .margin({ top: Theme.gapLg })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  /** 新建会话半模态（带输入框，键盘避让走 SheetKeyboardAvoidMode.RESIZE_ONLY）。 */
  @Builder
  newSheetBody() {
      Column() {
        Text('新建会话')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
        Text('填写电脑上的绝对路径（cwd），会话会在这个目录下创建。默认填最近一次会话的目录。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .margin({ top: Theme.gapSm })
        TextInput({ text: this.cwdInput, placeholder: 'G:\\repo' })
          .height(44)
          .margin({ top: Theme.gap })
          .backgroundColor(Theme.bgLayer3)
          .fontColor(Theme.labelPrimary)
          .placeholderColor(Theme.labelTertiary)
          .borderRadius(Theme.radiusMd)
          .onChange((value: string) => {
            this.cwdInput = value;
          })
        Row() {
          Button('取消')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.bgLayer3)
            .fontColor(Theme.labelSecondary)
            .onClick(() => {
              this.closeSheet();
            })
          Button(this.creating ? '创建中…' : '创建')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.brandPrimary)
            .fontColor(Theme.labelOnColor)
            .margin({ left: Theme.gapSm })
            .enabled(!this.creating)
            .onClick(() => {
              this.createSession();
            })
        }
        .width('100%')
        .margin({ top: Theme.gapLg })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  build() {
    // 左侧抽屉走系统 SideBarContainer（Overlay：抽屉压在内容上，不改内容宽度）
    SideBarContainer(SideBarContainerType.Overlay) {
      this.drawerPane()

      Stack() {
      // 背景层：铺到状态栏 / 手势条下面；真正的内容保持默认安全区避让。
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
          this.listView()
        }
      }
      .width('100%')
      .height('100%')

      if (this.drawerOpen) {
        // 抽屉展开时给内容区压一层遮罩：点一下收起（和系统侧边栏一致）
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Theme.bgMask3)
          .onClick(() => {
            this.closeDrawer();
          })
      }

      HostPickerSheet({
        visible: this.hostSheetVisible,
        titles: this.hostTitles,
        ids: this.hostIds,
        activeId: this.activeInstanceId,
        onPick: (instanceId: string) => {
          this.pickHost(instanceId);
        },
        onClose: () => {
          this.hostSheetVisible = false;
        }
      })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Theme.bgBase)
      // 一个页面根容器只挂一个 bindSheet，内容由 sheetKind 分发。
      .bindSheet($$this.sheetOpen, this.sheetContent(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: Theme.bgLayer1,
        keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
        onDisappear: () => {
          this.closeSheet();
        }
      })
    }
    .showSideBar(this.drawerOpen)
    .sideBarPosition(SideBarPosition.Start)
    .sideBarWidth(280)
    .minSideBarWidth(240)
    .maxSideBarWidth(320)
    .autoHide(false)
    .showControlButton(false)
    .divider({ strokeWidth: 0.5, color: Theme.borderL2 })
    .onChange((value: boolean) => {
      this.drawerOpen = value;
    })
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
  }
}
