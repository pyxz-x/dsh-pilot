import { promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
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
  promptAction.showToast({ message: message, duration: 2500 });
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
 * 由主控的 NavDestination 包裹（隐藏标题栏、背景 Theme.bg），所以这里自己画顶部栏。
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
  /** 首页一级菜单：工作区 / 模型 / 定时任务 / 连接。 */
  @State homeMenu: boolean = false;

  // 新建会话
  @State showNew: boolean = false;
  @State cwdInput: string = FALLBACK_CWD;
  @State creating: boolean = false;

  // 搜索（宿主 /session/search）
  @State searchMode: boolean = false;
  @State query: string = '';
  @State searchRows: SessionRow[] = [];
  @State searchBusy: boolean = false;

  // 会话操作面板
  @State actionSheet: boolean = false;
  @State sheetId: string = '';
  @State sheetTitle: string = '';
  @State sheetPinned: boolean = false;
  @State busyAction: boolean = false;
  @State renameMode: boolean = false;
  @State renameInput: string = '';

  @State nowMs: number = Date.now();

  private timer: number = -1;
  private bootTries: number = 0;
  private lastLoadAt: number = 0;
  private inFlight: boolean = false;
  private cwdDefault: string = FALLBACK_CWD;
  private searchTimer: number = -1;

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
    this.showNew = true;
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
      this.showNew = false;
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

  // ------------------------------------------------------------ 搜索

  private toggleSearch(): void {
    this.searchMode = !this.searchMode;
    if (!this.searchMode) {
      this.query = '';
      this.searchRows = [];
      this.searchBusy = false;
      if (this.searchTimer !== -1) {
        clearTimeout(this.searchTimer);
        this.searchTimer = -1;
      }
    }
  }

  private onQueryChange(value: string): void {
    this.query = value;
    if (this.searchTimer !== -1) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
    this.searchTimer = setTimeout(() => {
      this.runSearch();
    }, 320);
  }

  private async runSearch(): Promise<void> {
    const keyword = this.query.trim();
    if (keyword.length === 0) {
      this.searchRows = [];
      this.searchBusy = false;
      return;
    }
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.searchBusy = true;
    try {
      const page = await api.search(keyword);
      if (this.query.trim() === keyword) {
        this.searchRows = page.items;
      }
    } catch (err) {
      this.error = `搜索失败：${err instanceof Error ? err.message : String(err)}`;
    } finally {
      this.searchBusy = false;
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
    this.actionSheet = true;
  }

  private closeActions(): void {
    this.actionSheet = false;
    this.busyAction = false;
  }

  private reloadAfterMutation(): void {
    this.lastLoadAt = 0;
    this.load(true);
    if (this.searchMode && this.query.trim().length > 0) {
      this.runSearch();
    }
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
      this.renameMode = false;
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
      this.actionSheet = false;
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
      this.actionSheet = false;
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
      this.actionSheet = false;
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
      this.actionSheet = false;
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
      Column() {
        Text('DSH 遥控')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Bold)
        if (this.hostCount > 0) {
          Row() {
            Text('●')
              .fontSize(8)
              .fontColor(Theme.success)
            Text(this.hostName.length > 0 ? this.hostName : '未命名宿主')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.textDim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ left: 4 })
            if (this.hostCount > 1) {
              Text('▾')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.textFaint)
                .margin({ left: 4 })
            }
          }
          .margin({ top: 2 })
          .onClick(() => {
            if (this.hostCount > 1) {
              this.hostSheetVisible = true;
            } else {
              this.openSettings();
            }
          })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('☰')
        .fontSize(20)
        .fontColor(Theme.textDim)
        .padding(8)
        .onClick(() => {
          this.homeMenu = true;
        })
      Text('🔍')
        .fontSize(18)
        .fontColor(this.searchMode ? Theme.accent : Theme.textDim)
        .padding(8)
        .onClick(() => {
          this.toggleSearch();
        })
      Text('⚙')
        .fontSize(22)
        .fontColor(Theme.textDim)
        .padding(8)
        .onClick(() => {
          this.openSettings();
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 10, bottom: 6 })
  }

  /** 当前要渲染的行：搜索态用搜索结果，否则用会话列表。 */
  private displayRows(): SessionRow[] {
    if (this.searchMode && this.query.trim().length > 0) {
      return this.searchRows;
    }
    return this.rows;
  }

  @Builder
  searchBar() {
    Row() {
      TextInput({ text: this.query, placeholder: '搜索会话标题与正文' })
        .layoutWeight(1)
        .height(40)
        .backgroundColor(Theme.surfaceHi)
        .fontColor(Theme.text)
        .placeholderColor(Theme.textFaint)
        .borderRadius(18)
        .padding({ left: 14, right: 14 })
        .onChange((value: string) => {
          this.onQueryChange(value);
        })
      if (this.searchBusy) {
        LoadingProgress()
          .width(18)
          .height(18)
          .color(Theme.accent)
          .margin({ left: 8 })
      }
      Text('取消')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.accent)
        .padding({ left: 10, right: 2, top: 8, bottom: 8 })
        .onClick(() => {
          this.toggleSearch();
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 6 })
  }

  @Builder
  statsBar() {
    Row() {
      Text(this.archived ? `${this.rows.length} 个归档会话` : `${this.rows.length} 个会话`)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.textDim)
      Blank()
      Text(this.archived ? '返回会话' : '归档')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.accent)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          this.toggleArchived();
        })
      Text('＋')
        .fontSize(22)
        .fontColor(Theme.accent)
        .padding({ left: 10, right: 10, top: 2, bottom: 2 })
        .onClick(() => {
          this.openNewSheet();
        })
      Text('⟳')
        .fontSize(17)
        .fontColor(Theme.textDim)
        .padding({ left: 6, right: 2, top: 4, bottom: 4 })
        .onClick(() => {
          this.lastLoadAt = 0;
          this.load(false);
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
        .color(Theme.accent)
      Text('正在加载…')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.textDim)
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
        Text('💻')
          .fontSize(40)
        Text('还没有配对电脑')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Medium)
          .margin({ top: 12 })
        Text('在电脑上打开 DSH 遥控的配对二维码，然后用手机扫一扫，就能把电脑上的会话搬到手机上。')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.textDim)
          .textAlign(TextAlign.Center)
          .margin({ top: 8 })
        Button('扫描二维码配对')
          .type(ButtonType.Capsule)
          .width('100%')
          .height(44)
          .backgroundColor(Theme.accent)
          .fontColor(Theme.accentText)
          .margin({ top: 18 })
          .onClick(() => {
            this.openPair();
          })
        Text('已经配对过？点右上角齿轮可以查看设置')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.textFaint)
          .margin({ top: 10 })
      }
      .width('100%')
      .padding(20)
      .backgroundColor(Theme.surface)
      .borderRadius(Theme.radius)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 40 })
  }

  @Builder
  emptyView() {
    Column() {
      Text('🗂')
        .fontSize(36)
      Text(this.searchMode && this.query.trim().length > 0
        ? '没有匹配的会话'
        : (this.archived ? '还没有归档的会话' : '还没有会话，去电脑上开一个吧'))
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.textDim)
        .margin({ top: 10 })
    }
    .width('100%')
    .height('100%')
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
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 4, bottom: 12 })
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

  @Builder
  actionSheetView() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#B3000000')
        .onClick(() => {
          this.closeActions();
        })

      Column() {
        Text(this.sheetTitle.length > 0 ? this.sheetTitle : '会话操作')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.sheetId)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.textFaint)
          .maxLines(1)
          .width('100%')
          .margin({ top: 4 })

        this.actionRow('改名', () => {
          this.renameInput = this.sheetTitle;
          this.actionSheet = false;
          this.renameMode = true;
        })
        this.actionRow('分出分支会话', () => {
          this.doFork();
        })
        this.actionRow(this.sheetPinned ? '取消置顶' : '置顶', () => {
          this.doPin();
        })
        if (this.archived) {
          this.actionRow('取消归档', () => {
            this.doUnarchive();
          })
        } else {
          this.actionRow('归档（从列表隐藏）', () => {
            this.doArchive();
          })
        }
        Row() {
          Button('取消')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.surfaceHi)
            .fontColor(Theme.textDim)
            .onClick(() => {
              this.closeActions();
            })
        }
        .width('100%')
        .margin({ top: 14 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: 18, bottom: 24 })
      .backgroundColor(Theme.surfaceAlt)
      .borderRadius({ topLeft: Theme.radius, topRight: Theme.radius })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  actionRow(label: string, action: () => void) {
    Text(label)
      .fontSize(Theme.fontBody)
      .fontColor(Theme.text)
      .width('100%')
      .padding({ top: 14, bottom: 14 })
      .onClick(() => {
        if (!this.busyAction) {
          action();
        }
      })
  }

  @Builder
  homeMenuSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#B3000000')
        .onClick(() => {
          this.homeMenu = false;
        })

      Column() {
        Text('工具')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Medium)
        Text('这些能力在电脑端也要开着，手机这边才有数据。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.textFaint)
          .margin({ top: 4, bottom: 6 })
        Divider().color(Theme.divider)
        this.actionRow('工作区', () => {
          this.homeMenu = false;
          this.nav.pushPathByName('workspaces', '');
        })
        Divider().color(Theme.divider)
        this.actionRow('模型与渠道', () => {
          this.homeMenu = false;
          this.nav.pushPathByName('models', '');
        })
        Divider().color(Theme.divider)
        this.actionRow('定时任务', () => {
          this.homeMenu = false;
          this.nav.pushPathByName('schedules', '');
        })
        Divider().color(Theme.divider)
        this.actionRow('Git', () => {
          this.homeMenu = false;
          this.nav.pushPathByName('git', '');
        })
        Divider().color(Theme.divider)
        this.actionRow('连接线路与设置', () => {
          this.homeMenu = false;
          this.openSettings();
        })
        Divider().color(Theme.divider)
        Button('取消')
          .width('100%')
          .type(ButtonType.Capsule)
          .backgroundColor(Theme.surfaceHi)
          .fontColor(Theme.textDim)
          .margin({ top: 14 })
          .onClick(() => {
            this.homeMenu = false;
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: 18, bottom: 28 })
      .backgroundColor(Theme.surfaceAlt)
      .borderRadius({ topLeft: Theme.radius, topRight: Theme.radius })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  renameSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#B3000000')
        .onClick(() => {
          this.renameMode = false;
        })

      Column() {
        Text('改会话名')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Medium)
        TextInput({ text: this.renameInput, placeholder: '新的标题' })
          .height(44)
          .margin({ top: 12 })
          .backgroundColor(Theme.surfaceHi)
          .fontColor(Theme.text)
          .placeholderColor(Theme.textFaint)
          .borderRadius(Theme.radiusSm)
          .onChange((value: string) => {
            this.renameInput = value;
          })
        Row() {
          Button('取消')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.surfaceHi)
            .fontColor(Theme.textDim)
            .onClick(() => {
              this.renameMode = false;
            })
          Button(this.busyAction ? '保存中…' : '保存')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.accent)
            .fontColor(Theme.accentText)
            .margin({ left: 10 })
            .enabled(!this.busyAction)
            .onClick(() => {
              this.doRename();
            })
        }
        .width('100%')
        .margin({ top: 16 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: 18, bottom: 28 })
      .backgroundColor(Theme.surfaceAlt)
      .borderRadius({ topLeft: Theme.radius, topRight: Theme.radius })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  newSessionSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#B3000000')
        .onClick(() => {
          this.showNew = false;
        })

      Column() {
        Text('新建会话')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Medium)
        Text('填写电脑上的绝对路径（cwd），会话会在这个目录下创建。默认填最近一次会话的目录。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.textDim)
          .margin({ top: 6 })
        TextInput({ text: this.cwdInput, placeholder: 'G:\\repo' })
          .height(44)
          .margin({ top: 12 })
          .backgroundColor(Theme.surfaceHi)
          .fontColor(Theme.text)
          .placeholderColor(Theme.textFaint)
          .borderRadius(Theme.radiusSm)
          .onChange((value: string) => {
            this.cwdInput = value;
          })
        Row() {
          Button('取消')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.surfaceHi)
            .fontColor(Theme.textDim)
            .onClick(() => {
              this.showNew = false;
            })
          Button(this.creating ? '创建中…' : '创建')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.accent)
            .fontColor(Theme.accentText)
            .margin({ left: 10 })
            .enabled(!this.creating)
            .onClick(() => {
              this.createSession();
            })
        }
        .width('100%')
        .margin({ top: 16 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gutter, right: Theme.gutter, top: 18, bottom: 28 })
      .backgroundColor(Theme.surfaceAlt)
      .borderRadius({ topLeft: Theme.radius, topRight: Theme.radius })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      Column() {
        this.topBar()
        if (this.searchMode) {
          this.searchBar()
        }
        this.statsBar()
        if (this.error.length > 0) {
          Text(this.error)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.danger)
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

      if (this.showNew) {
        this.newSessionSheet()
      }

      if (this.actionSheet) {
        this.actionSheetView()
      }

      if (this.renameMode) {
        this.renameSheet()
      }

      if (this.homeMenu) {
        this.homeMenuSheet()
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
    .backgroundColor(Theme.bg)
  }
}