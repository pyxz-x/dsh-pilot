/**
 * 会话搜索页：按关键词搜宿主上的**会话正文**，结果按会话聚合展示。
 *
 * 宿主接口 `GET /api/mobile/v1/session/search?query=` 只回 `{ sessionId, snippet }`，
 * 标题与时间要自己用 `sessions(false, 0, 60)` 拉最近 60 条拼。列表里没有的会话
 * 仍可点进去，标题显示「（不在最近 60 条里）」，进会话页后再由会话详情补标题。
 *
 * 交互：输入停 400ms 才发请求（防抖）；晚回来的旧请求用序号丢掉，避免后发先至
 * 把新结果盖掉。
 */
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import { appState } from '../common/AppState';
import { SessionRow, SessionsPage } from '../model/Session';
import { SearchHit } from '../service/ApiService';

const TAG = 'SearchPage';
/** 输入停顿多久后真正发请求（毫秒）。 */
const DEBOUNCE_MS: number = 400;
/** 会话列表取最近多少条，用来给命中结果配标题 / 时间。 */
const LIST_LIMIT: number = 60;
/** 命中会话不在最近列表里时的占位标题（仍可点进去）。 */
const UNKNOWN_TITLE: string = '（不在最近 60 条里）';

/** id → 标题与时间：搜索接口只回 sessionId + 片段，其余字段要自己拼。 */
interface SessionBrief {
  title: string;
  updatedAt: number;
}

/** 当天 0 点（算「昨天」用）。 */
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
  const nd: Date = new Date(now);
  if (Math.floor((startOfDay(now) - startOfDay(at)) / day) === 1) {
    return '昨天';
  }
  if (d.getFullYear() === nd.getFullYear()) {
    return `${d.getMonth() + 1}月${d.getDate()}日`;
  }
  return `${d.getFullYear()}/${d.getMonth() + 1}/${d.getDate()}`;
}

/** 错误转人话（catch 里不要 throw）。 */
function errorText(err: Object): string {
  const text: string = err instanceof Error ? (err.message.length > 0 ? err.message : '未知错误') : String(err);
  // 宿主的原文是这个样子：session search failed: SessionQueryError: session search is disabled:
  // this deployment configures the session-query index with openAt "never"
  if (text.indexOf('session search is disabled') >= 0) {
    return '这台电脑没开启会话正文检索（session-query 索引被设成 never），所以搜不了正文。在电脑端的宿主配置里把索引改成按需打开即可。';
  }
  return text;
}

@Component
export struct SearchPage {
  nav: NavPathStack = new NavPathStack();

  @State query: string = '';
  @State results: SearchHit[] = [];
  @State loading: boolean = false;
  @State error: string = '';
  @State searched: boolean = false;
  @State nowMs: number = Date.now();

  /** 防抖定时器（-1 = 没有待触发的搜索）。 */
  private timer: number = -1;
  /** 请求序号：晚回来的旧请求直接丢掉。 */
  private seq: number = 0;
  /** 最近 60 条会话的标题 / 时间。只在给 results 赋值前填好，不参与状态观察。 */
  private briefs: Map<string, SessionBrief> = new Map<string, SessionBrief>();
  /** 骨架屏行号。 */
  private skeletonKeys: number[] = [0, 1, 2];

  aboutToDisappear(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  // ------------------------------------------------------------ 数据

  /** 输入变化：空串立即回到初始态，其余停 400ms 再搜。 */
  private scheduleSearch(value: string): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    const keyword: string = value.trim();
    if (keyword.length === 0) {
      this.seq++;
      this.results = [];
      this.error = '';
      this.loading = false;
      this.searched = false;
      return;
    }
    this.timer = setTimeout(() => {
      this.timer = -1;
      this.run(keyword);
    }, DEBOUNCE_MS);
  }

  /** 真正发请求：先拿会话列表拼标题，再拿命中结果。 */
  private async run(keyword: string): Promise<void> {
    const api = appState.api;
    this.seq++;
    const mine: number = this.seq;
    this.loading = true;
    this.error = '';
    this.searched = true;
    if (api === undefined) {
      this.loading = false;
      this.error = '还没有连上电脑';
      return;
    }
    try {
      const page: SessionsPage = await api.sessions(false, 0, LIST_LIMIT);
      if (mine !== this.seq) {
        return;
      }
      const briefs: Map<string, SessionBrief> = new Map<string, SessionBrief>();
      const rows: SessionRow[] = page.items;
      for (let i = 0; i < rows.length; i++) {
        const brief: SessionBrief = {
          title: rows[i].title,
          updatedAt: rows[i].previewAt > 0 ? rows[i].previewAt : rows[i].updatedAt
        };
        briefs.set(rows[i].sessionId, brief);
      }
      this.briefs = briefs;
      const hits: SearchHit[] = await api.search(keyword);
      if (mine !== this.seq || this.query.trim() !== keyword) {
        return;
      }
      this.results = SearchPage.dedupe(hits);
      this.nowMs = Date.now();
      this.loading = false;
    } catch (err) {
      if (mine !== this.seq) {
        return;
      }
      this.loading = false;
      this.error = errorText(err);
      Logger.warn(TAG, '会话搜索失败：' + this.error);
    }
  }

  /** 同一会话可能命中多条：按 sessionId 去重，保留第一条片段。 */
  private static dedupe(hits: SearchHit[]): SearchHit[] {
    const out: SearchHit[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < hits.length; i++) {
      const hit: SearchHit = hits[i];
      if (hit.sessionId.length === 0 || seen.has(hit.sessionId)) {
        continue;
      }
      seen.add(hit.sessionId);
      out.push(hit);
    }
    return out;
  }

  private retry(): void {
    const keyword: string = this.query.trim();
    if (keyword.length === 0) {
      return;
    }
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.run(keyword);
  }

  // ------------------------------------------------------------ 取字段

  private briefOf(sessionId: string): SessionBrief | undefined {
    return this.briefs.get(sessionId);
  }

  private titleOf(sessionId: string): string {
    const brief: SessionBrief | undefined = this.briefOf(sessionId);
    if (brief === undefined) {
      return UNKNOWN_TITLE;
    }
    return brief.title.length > 0 ? brief.title : '未命名会话';
  }

  /** 跳会话页时的标题：最近列表里没有就传空串，让会话页自己补。 */
  private routeTitle(sessionId: string): string {
    const brief: SessionBrief | undefined = this.briefOf(sessionId);
    return brief === undefined ? '' : brief.title;
  }

  private timeOf(sessionId: string): string {
    const brief: SessionBrief | undefined = this.briefOf(sessionId);
    return brief === undefined ? '' : relativeTime(brief.updatedAt, this.nowMs);
  }

  /** 片段是正文原文，换行压成空格才能单段多行展示。 */
  private snippetText(raw: string): string {
    return raw.split('\r').join(' ').split('\n').join(' ');
  }

  private openChat(hit: SearchHit): void {
    const params: Record<string, string> = {
      'sessionId': hit.sessionId,
      'title': this.routeTitle(hit.sessionId)
    };
    this.nav.pushPathByName('chat', params);
  }

  // ------------------------------------------------------------ 视图

  @Builder
  topBar() {
    Row() {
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
      Search({ value: $$this.query, placeholder: '搜索会话内容' })
        .height(Theme.touchTarget)
        .layoutWeight(1)
        .backgroundColor(Theme.bgLayer2)
        .borderRadius(Theme.radiusPill)
        .textFont({ size: Theme.fontBody })
        .placeholderColor(Theme.labelTertiary)
        .margin({ left: Theme.gapXs })
        .onChange((value: string) => {
          this.query = value;
          this.scheduleSearch(value);
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: Theme.gapXs, right: Theme.gutter })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: Theme.borderL2 })
  }

  @Builder
  body() {
    if (this.loading) {
      this.skeletonView()
    } else if (this.error.length > 0) {
      this.errorView()
    } else if (!this.searched) {
      this.hintView()
    } else if (this.results.length === 0) {
      this.emptyView()
    } else {
      this.listView()
    }
  }

  @Builder
  listView() {
    List({ space: Theme.gapSm }) {
      ForEach(this.results, (hit: SearchHit) => {
        ListItem() {
          this.hitRow(hit)
        }
      }, (hit: SearchHit) => `${hit.sessionId}|${hit.snippet.length}`)
    }
    .width('100%')
    .layoutWeight(1)
    .edgeEffect(EdgeEffect.Spring)
    .scrollBar(BarState.Off)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapXs, bottom: Theme.gap })
  }

  @Builder
  hitRow(hit: SearchHit) {
    Column() {
      Row() {
        Text(this.titleOf(hit.sessionId))
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.timeOf(hit.sessionId).length > 0) {
          Text(this.timeOf(hit.sessionId))
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .margin({ left: Theme.gapSm })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('命中')
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.brandPrimary)
          .backgroundColor(Theme.stateBusinessTertiary)
          .borderRadius(Theme.radiusSm)
          .padding({ left: Theme.gapXs, right: Theme.gapXs })
          .margin({ right: Theme.gapSm })
        Text(this.snippetText(hit.snippet))
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .margin({ top: Theme.gapXs })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.openChat(hit);
    })
  }

  @Builder
  skeletonView() {
    Column({ space: Theme.gapSm }) {
      ForEach(this.skeletonKeys, (key: number) => {
        Column()
          .width('100%')
          .height(Theme.rowHeight + Theme.gapSm)
          .backgroundColor(Theme.bgLayer2)
          .borderRadius(Theme.radiusLg)
      }, (key: number) => `${key}`)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gap })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  hintView() {
    Column() {
      SymbolGlyph(Icons.search)
        .fontSize(Theme.iconSizeLg)
        .fontColor([Theme.labelTertiary])
      Text('输入关键词，搜的是会话正文')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .margin({ top: Theme.gap })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  @Builder
  emptyView() {
    Column() {
      Text('没有匹配的会话')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelSecondary)
      Text('换个关键词试试，搜的是会话正文。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ top: Theme.gapXs })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  @Builder
  errorView() {
    Column() {
      SymbolGlyph(Icons.warning)
        .fontSize(Theme.iconSizeLg)
        .fontColor([Theme.stateErrorPrimary])
      Text(this.error)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.stateErrorPrimary)
        .textAlign(TextAlign.Center)
        .margin({ top: Theme.gap })
      Row() {
        Text('重试')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.brandPrimary)
          .accessibilityText('重试')
      }
      .height(Theme.touchTarget)
      .padding({ left: Theme.gap, right: Theme.gap })
      .margin({ top: Theme.gapXs })
      .justifyContent(FlexAlign.Center)
      .backgroundColor(Theme.bgLayer2)
      .borderRadius(Theme.radiusSm)
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.retry();
      })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      Column() {
        this.topBar()
        this.body()
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}
