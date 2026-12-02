/**
 * 统计页：范围条（今天 / 昨天 / 3 天 / 7 天 / 10 天 / 30 天 / 全部 / 选日期）看 token 用量。
 *
 * 信息层级照安卓版统计页：
 *   KPI（会话数 / 计费 token / 轮数 / 步数 / 缓存命中率 / 活跃时长）→
 *   8 周热力图 → 最近 7 天柱状 → 模型用量 top5 → 最近会话 top12。
 *
 * 数据口径：/stats/overview 一次回六档，切档只换 overview，不缺档不发请求；
 * 只有某个 range 缺失时才用同一接口补一次。刷新（下拉 / 失败重试）带 fresh=1。
 */
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import { appState } from '../common/AppState';
import { Parse } from '../model/Session';
import {
  ApiStats, HeatPoint, StatsDay, StatsKpi, StatsModelRow, StatsOverview,
  StatsSessionRow, StatsSummary, emptyStatsSummary, statsErrorText
} from '../service/ApiStats';

const TAG = 'StatsPage';

/** 宿主真正认的六档（顺序与 ranges 的键一一对应）。 */
const RANGE_KEYS: string[] = ['today', 'yesterday', '3d', '7d', '30d', 'all'];
const RANGE_LABELS: string[] = ['今天', '昨天', '3 天', '7 天', '30 天', '全部'];

/**
 * 范围条的八个格子。10 天与「选日期」宿主不支持（它只认上面六档），
 * 所以这两档由客户端拿 ranges['all'].days（按天明细）自己累加，
 * 只能算 token 与轮数，会话数 / 步数 / 时长没有按天数据。
 */
const CHIP_KEYS: string[] = ['today', 'yesterday', '3d', '7d', '10d', '30d', 'all', 'date'];
const CHIP_LABELS: string[] = ['今天', '昨天', '3 天', '7 天', '10 天', '30 天', '全部', '选日期'];

/** 热力图：8 列（周）× 7 行（周一在上），颜色分 5 档。 */
const HEAT_WEEKS: number = 8;
const HEAT_DAYS: number = 7;
const HEAT_OPACITY: number[] = [1, 0.25, 0.45, 0.7, 1];

/** 骨架屏 3 行；柱状图几何：柱宽 12、最高 60。 */
const SKELETON_ROWS: number[] = [0, 1, 2];
const SKELETON_H: number = 64;
const TAB_BAR_H: number = 48;
const TREND_BAR_W: number = 12;
const TREND_MAX_H: number = 60;
const TREND_DAYS: number = 7;
const MODEL_LIMIT: number = 5;
const SESSION_LIMIT: number = 12;

/** 热力图的一个格子。 */
interface HeatCell {
  key: string;
  level: number;
}

/** 趋势图的一根柱子。 */
interface TrendBar {
  day: string;
  label: string;
  height: number;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

/** Date → YYYY-MM-DD（本地时区，和宿主 daily 口径一致）。 */
function dayKey(d: Date): string {
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

/** YYYY-MM-DD → Date；格式不对返回 undefined。 */
function parseDay(text: string): Date | undefined {
  const parts: string[] = text.split('-');
  if (parts.length !== 3) {
    return undefined;
  }
  const year = parseInt(parts[0], 10);
  const month = parseInt(parts[1], 10);
  const day = parseInt(parts[2], 10);
  if (year <= 0 || month <= 0 || day <= 0) {
    return undefined;
  }
  return new Date(year, month - 1, day);
}

/** 一天的量 → 5 档（0 是空，1..4 由相对最大值决定）。 */
function heatLevel(tokens: number, max: number): number {
  if (tokens <= 0 || max <= 0) {
    return 0;
  }
  const ratio = tokens / max;
  if (ratio <= 0.25) {
    return 1;
  }
  if (ratio <= 0.5) {
    return 2;
  }
  if (ratio <= 0.75) {
    return 3;
  }
  return 4;
}

@Component
export struct StatsPage {
  nav: NavPathStack = new NavPathStack();

  @State current: StatsSummary = emptyStatsSummary();
  @State loading: boolean = true;
  @State refreshing: boolean = false;
  @State error: string = '';
  @State hasData: boolean = false;
  /** 当前范围条的键（见 CHIP_KEYS），不是宿主档位。 */
  @State activeKey: string = 'today';
  /** 「选日期」选中的那一天（YYYY-MM-DD）；空串表示还没选。 */
  @State customDay: string = '';

  /** 六档全量缓存（不是 @State：渲染只依赖 current，缓存改完手动同步 current）。 */
  private cache: StatsOverview | undefined = undefined;
  private busy: boolean = false;
  private heat: HeatCell[][] = [];
  private trend: TrendBar[] = [];

  aboutToAppear(): void {
    this.load(false);
  }

  // ------------------------------------------------------------ 数据

  private clientApi(): ApiStats | undefined {
    const api = appState.api;
    if (api === undefined) {
      return undefined;
    }
    return new ApiStats(api.raw);
  }

  /** 拉一次概览：fresh=true 时让宿主重算（下拉刷新 / 重试）。 */
  private async load(fresh: boolean): Promise<void> {
    const api = this.clientApi();
    if (api === undefined) {
      this.loading = false;
      this.refreshing = false;
      this.error = '还没有配对电脑';
      return;
    }
    if (this.busy) {
      this.refreshing = false;
      return;
    }
    this.busy = true;
    this.error = '';
    if (!this.hasData) {
      this.loading = true;
    }
    const range = this.hostKeyOf(this.activeKey);
    try {
      const result = await api.overview(range, fresh);
      this.cache = result;
      this.refreshView();
    } catch (err) {
      this.error = statsErrorText(err as Object);
      Logger.warn(TAG, '拉取统计失败：' + this.error);
    } finally {
      this.busy = false;
      this.loading = false;
      this.refreshing = false;
    }
  }

  /** 客户端档位 → 宿主档位：10 天与选日期都借用 all 明细。 */
  private hostKeyOf(key: string): string {
    if (key === '10d' || key === 'date') {
      return 'all';
    }
    return key;
  }

  /** 点范围条上的某一格。 */
  private switchChip(key: string): void {
    if (key === 'date') {
      this.openDatePicker();
      return;
    }
    if (key === this.activeKey) {
      return;
    }
    this.activeKey = key;
    this.error = '';
    if (this.cache === undefined) {
      this.load(false);
      return;
    }
    this.refreshView();
  }

  /** 按当前 activeKey 从缓存里算出要显示的概览。 */
  private refreshView(): void {
    const cached = this.cache;
    if (cached === undefined) {
      return;
    }
    if (this.activeKey === '10d') {
      this.setCurrent(this.deriveWindow(cached, 10, ''));
      return;
    }
    if (this.activeKey === 'date') {
      if (this.customDay.length === 0) {
        return;
      }
      this.setCurrent(this.deriveWindow(cached, 0, this.customDay));
      return;
    }
    const hit: StatsSummary | undefined = cached.ranges[this.activeKey];
    this.setCurrent(hit !== undefined ? hit : cached.overview);
  }

  /** 弹系统日历，选一天看那一天的用量。 */
  private openDatePicker(): void {
    const cached = this.cache;
    if (cached === undefined) {
      return;
    }
    const all: StatsSummary = cached.ranges['all'] !== undefined ? cached.ranges['all'] : cached.overview;
    const days: StatsDay[] = all.days;
    const lastText = days.length > 0 ? days[days.length - 1].day : dayKey(new Date());
    const parsed = parseDay(lastText);
    const initial: Date = parsed !== undefined ? parsed : new Date();
    CalendarPickerDialog.show({
      selected: initial,
      onAccept: (date: Date) => {
        this.customDay = dayKey(date);
        this.activeKey = 'date';
        this.error = '';
        this.refreshView();
      }
    });
  }

  /** 用 all 的按天明细累加出一个自定义窗口；span>0 取最近 N 天，span=0 取单日。 */
  private deriveWindow(cached: StatsOverview, span: number, day: string): StatsSummary {
    const all: StatsSummary = cached.ranges['all'] !== undefined ? cached.ranges['all'] : cached.overview;
    const days: StatsDay[] = all.days;
    const picked: StatsDay[] = [];
    if (span > 0) {
      const lastText = days.length > 0 ? days[days.length - 1].day : dayKey(new Date());
      const parsed = parseDay(lastText);
      const last: Date = parsed !== undefined ? parsed : new Date();
      const from = new Date(last.getFullYear(), last.getMonth(), last.getDate() - (span - 1));
      const fromKey = dayKey(from);
      for (let i = 0; i < days.length; i++) {
        if (days[i].day >= fromKey) {
          picked.push(days[i]);
        }
      }
    } else {
      for (let i = 0; i < days.length; i++) {
        if (days[i].day === day) {
          picked.push(days[i]);
        }
      }
    }
    return this.syntheticSummary(all, picked, span > 0 ? `近 ${span} 天` : day);
  }

  /** 把按天明细拼成一个 StatsSummary；没有按天数据的 KPI 用 -1 表示「算不出来」。 */
  private syntheticSummary(all: StatsSummary, picked: StatsDay[], rangeLabel: string): StatsSummary {
    const out: StatsSummary = emptyStatsSummary();
    const kpi: StatsKpi = out.kpi;
    let uncached = 0;
    let cacheRead = 0;
    let cacheWrite = 0;
    let output = 0;
    let turns = 0;
    for (let i = 0; i < picked.length; i++) {
      const day = picked[i];
      uncached += day.uncachedInputTokens;
      cacheRead += day.cacheReadTokens;
      cacheWrite += day.cacheWriteTokens;
      output += day.outputTokens;
      turns += day.turns;
    }
    kpi.sessions = -1;
    kpi.steps = -1;
    kpi.llmMs = -1;
    kpi.toolMs = -1;
    kpi.activeMs = -1;
    kpi.uncachedInputTokens = uncached;
    kpi.cacheReadTokens = cacheRead;
    kpi.cacheWriteTokens = cacheWrite;
    kpi.outputTokens = output;
    kpi.turns = turns;
    kpi.days = picked.length;
    out.kpi = kpi;
    out.range = rangeLabel;
    out.generatedAt = all.generatedAt;
    out.days = picked;
    out.heatmap = all.heatmap;
    out.sessions = [];
    out.models = [];
    return out;
  }

  private setCurrent(summary: StatsSummary): void {
    this.current = summary;
    this.hasData = true;
    this.heat = this.buildHeat(summary.heatmap);
    this.trend = this.buildTrend(summary.days);
  }

  // ------------------------------------------------------------ 派生数据

  /** 热力图：最后一档 day 所在周往前 8 周，7 行（周一在上）× 8 列。 */
  private buildHeat(points: HeatPoint[]): HeatCell[][] {
    const tokensByDay: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < points.length; i++) {
      const point = points[i];
      tokensByDay.set(point.day, point.tokens);
    }
    let last: Date = new Date();
    if (points.length > 0) {
      const parsed = parseDay(points[points.length - 1].day);
      if (parsed !== undefined) {
        last = parsed;
      }
    }
    const weekIndex = (last.getDay() + 6) % 7;
    const monday = new Date(last.getFullYear(), last.getMonth(), last.getDate() - weekIndex);
    const start = new Date(monday.getFullYear(), monday.getMonth(),
      monday.getDate() - (HEAT_WEEKS - 1) * HEAT_DAYS);
    // max 只在本窗口内取：前面几百天的峰值不会把最近 8 周压成一片浅色。
    const keys: string[] = [];
    const values: number[] = [];
    let max = 0;
    for (let col = 0; col < HEAT_WEEKS; col++) {
      for (let row = 0; row < HEAT_DAYS; row++) {
        const date = new Date(start.getFullYear(), start.getMonth(), start.getDate() + col * HEAT_DAYS + row);
        const key = dayKey(date);
        const tokens = tokensByDay.get(key);
        const value = tokens === undefined ? 0 : tokens;
        keys.push(key);
        values.push(value);
        if (value > max) {
          max = value;
        }
      }
    }
    const rows: HeatCell[][] = [];
    for (let row = 0; row < HEAT_DAYS; row++) {
      const cells: HeatCell[] = [];
      for (let col = 0; col < HEAT_WEEKS; col++) {
        const at = col * HEAT_DAYS + row;
        cells.push({ key: keys[at], level: heatLevel(values[at], max) });
      }
      rows.push(cells);
    }
    return rows;
  }

  /** 最近 7 天柱状：按区间最大值归一化到 60vp 内。 */
  private buildTrend(days: StatsDay[]): TrendBar[] {
    const out: TrendBar[] = [];
    if (days.length === 0) {
      return out;
    }
    const start = days.length > TREND_DAYS ? days.length - TREND_DAYS : 0;
    let max = 0;
    for (let i = start; i < days.length; i++) {
      const tokens = this.dayTokens(days[i]);
      if (tokens > max) {
        max = tokens;
      }
    }
    for (let i = start; i < days.length; i++) {
      const day = days[i];
      const tokens = this.dayTokens(day);
      let height = Theme.gapXs;
      if (max > 0) {
        height = Math.max(Theme.gapXs, Math.round(TREND_MAX_H * tokens / max));
      }
      out.push({
        day: day.day,
        label: day.day.length > 5 ? day.day.substring(5) : day.day,
        height: height
      });
    }
    return out;
  }

  private heatCells(row: number): HeatCell[] {
    if (row < 0 || row >= this.heat.length) {
      return [];
    }
    return this.heat[row];
  }

  private topModels(): StatsModelRow[] {
    const list = this.current.models;
    if (list.length <= MODEL_LIMIT) {
      return list;
    }
    return list.slice(0, MODEL_LIMIT);
  }

  private topSessions(): StatsSessionRow[] {
    const list = this.current.sessions;
    if (list.length <= SESSION_LIMIT) {
      return list;
    }
    return list.slice(0, SESSION_LIMIT);
  }

  // ------------------------------------------------------------ 格式化

  private billedOfKpi(kpi: StatsKpi): number {
    return kpi.uncachedInputTokens + kpi.cacheReadTokens + kpi.cacheWriteTokens + kpi.outputTokens;
  }

  private dayTokens(day: StatsDay): number {
    return day.uncachedInputTokens + day.cacheReadTokens + day.cacheWriteTokens + day.outputTokens;
  }

  /** 缓存命中率 = cacheRead / (cacheRead + uncachedInput)，取整百分比。 */
  private hitRate(kpi: StatsKpi): string {
    const denom = kpi.cacheReadTokens + kpi.uncachedInputTokens;
    if (denom <= 0) {
      return '0%';
    }
    return `${Math.round(kpi.cacheReadTokens * 100 / denom)}%`;
  }

  /** 活跃时长 = llmMs + toolMs，按「Xh Ym」。 */
  private activeText(kpi: StatsKpi): string {
    const totalMin = Math.round((kpi.llmMs + kpi.toolMs) / 60000);
    const hours = Math.floor(totalMin / 60);
    const minutes = totalMin % 60;
    return `${hours}h ${minutes}m`;
  }

  private modelTitle(m: StatsModelRow): string {
    if (m.modelName.length > 0) {
      return m.modelName;
    }
    if (m.model.length > 0) {
      return m.model;
    }
    return '未知模型';
  }

  private modelProvider(m: StatsModelRow): string {
    if (m.providerName.length > 0) {
      return m.providerName;
    }
    if (m.provider.length > 0) {
      return m.provider;
    }
    return '未知渠道';
  }

  /** 首字母徽标：宿主给了 vendor 的 SVG 也不渲染，只用首字母。 */
  private modelInitial(m: StatsModelRow): string {
    const name = this.modelTitle(m);
    if (name.length === 0) {
      return '?';
    }
    return name.substring(0, 1).toUpperCase();
  }

  private sessionTitle(row: StatsSessionRow): string {
    if (row.title.length > 0) {
      return row.title;
    }
    if (row.lastText.length > 0) {
      return row.lastText;
    }
    return '(无标题会话)';
  }

  private sessionSub(row: StatsSessionRow): string {
    if (row.workspaceName.length > 0) {
      return row.workspaceName;
    }
    if (row.cwd.length > 0) {
      return row.cwd;
    }
    if (row.lastText.length > 0) {
      return row.lastText;
    }
    return `${row.turns} 轮`;
  }

  private openSession(row: StatsSessionRow): void {
    if (row.sessionId.length === 0) {
      return;
    }
    const params: Record<string, string> = { 'sessionId': row.sessionId, 'title': row.title };
    this.nav.pushPathByName('chat', params);
  }

  // ------------------------------------------------------------ 视图：顶栏 / 结构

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
      Column() {
        Text('统计')
          .fontSize(Theme.fontTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
        Text('token 用量与分布')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: Theme.gapXs })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: Theme.gapXs, right: Theme.gap })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: Theme.borderL2 })
  }

  @Builder
  body() {
    Column() {
      this.rangeBar()
      this.tabBody()
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  /** 范围条：一排可横向滑动的胶囊，只有这一套切换 UI（原来 Tabs 的下划线会和文字叠在一起）。 */
  @Builder
  rangeBar() {
    Scroll() {
      Row({ space: Theme.gapSm }) {
        ForEach(CHIP_LABELS, (label: string, index: number) => {
          Text(this.chipLabel(label, index))
            .fontSize(Theme.fontSmall)
            .fontColor(this.activeKey === CHIP_KEYS[index] ? Theme.labelOnColor : Theme.labelSecondary)
            .backgroundColor(this.activeKey === CHIP_KEYS[index] ? Theme.brandPrimary : Theme.bgLayer2)
            .padding({ left: Theme.gap, right: Theme.gap, top: 6, bottom: 6 })
            .borderRadius(Theme.radiusPill)
            .maxLines(1)
            .stateStyles({ pressed: { .opacity(0.7) } })
            .onClick(() => {
              this.switchChip(CHIP_KEYS[index]);
            })
        }, (label: string, index: number) => `${CHIP_KEYS[index]}|${this.chipLabel(label, index)}`)
      }
      .padding({ left: Theme.gutter, right: Theme.gutter })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .margin({ top: Theme.gapSm, bottom: Theme.gapSm })
  }

  /** 「选日期」选中后，把胶囊文字换成那一天的日期。 */
  private chipLabel(label: string, index: number): string {
    if (CHIP_KEYS[index] === 'date' && this.customDay.length > 0) {
      return `${this.activeKey === 'date' ? '✓ ' : ''}${this.customDay}`;
    }
    return label;
  }

  /** 六个标签页共用一块：下拉刷新 + 骨架 / 错误 / 空态 / 内容。 */
  @Builder
  tabBody() {
    Refresh({ refreshing: $$this.refreshing }) {
      Scroll() {
        Column() {
          if (this.loading) {
            this.skeletonView()
          } else if (!this.hasData && this.error.length > 0) {
            this.errorView()
          } else if (!this.hasData) {
            this.emptyView()
          } else {
            this.contentView()
          }
        }
        .width('100%')
        .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gap, bottom: Theme.gapLg })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .onRefreshing(() => {
      this.load(true);
    })
    .width('100%')
    .layoutWeight(1)
  }

  // ------------------------------------------------------------ 视图：加载 / 错误 / 空态

  @Builder
  skeletonView() {
    Column({ space: Theme.gap }) {
      ForEach(SKELETON_ROWS, (key: number) => {
        Column()
          .width('100%')
          .height(SKELETON_H)
          .backgroundColor(Theme.bgLayer2)
          .borderRadius(Theme.radiusLg)
      }, (key: number) => `${key}`)
    }
    .width('100%')
  }

  @Builder
  errorView() {
    Column() {
      SymbolGlyph(Icons.warning)
        .fontSize(Theme.iconSizeLg)
        .fontColor([Theme.stateWarnPrimary])
      Text(this.error)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .textAlign(TextAlign.Center)
        .margin({ top: Theme.gapSm })
      Button('重试')
        .type(ButtonType.Capsule)
        .height(Theme.touchTarget)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelOnColor)
        .backgroundColor(Theme.brandPrimary)
        .padding({ left: Theme.gapLg, right: Theme.gapLg })
        .margin({ top: Theme.gap })
        .stateStyles({ pressed: { .opacity(0.7) } })
        .accessibilityText('重试')
        .onClick(() => {
          this.load(true);
        })
    }
    .width('100%')
    .padding({ top: Theme.gapLg * 2, bottom: Theme.gapLg * 2 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  emptyView() {
    Column() {
      SymbolGlyph(Icons.grid)
        .fontSize(Theme.iconSizeLg)
        .fontColor([Theme.labelTertiary])
      Text('还没有统计数据')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelSecondary)
        .margin({ top: Theme.gapSm })
      Text('先在电脑上跑几轮对话，这里会显示 token 用量与分布。')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelTertiary)
        .textAlign(TextAlign.Center)
        .margin({ top: Theme.gapXs })
      Button('重新加载')
        .type(ButtonType.Capsule)
        .height(Theme.touchTarget)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelOnColor)
        .backgroundColor(Theme.brandPrimary)
        .padding({ left: Theme.gapLg, right: Theme.gapLg })
        .margin({ top: Theme.gap })
        .stateStyles({ pressed: { .opacity(0.7) } })
        .accessibilityText('重新加载')
        .onClick(() => {
          this.load(true);
        })
    }
    .width('100%')
    .padding({ top: Theme.gapLg * 2, bottom: Theme.gapLg * 2 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  errorBanner() {
    Text(this.error)
      .fontSize(Theme.fontTiny)
      .fontColor(Theme.stateErrorPrimary)
      .width('100%')
      .padding(Theme.gapSm)
      .backgroundColor(Theme.stateErrorTertiary)
      .borderRadius(Theme.radiusSm)
      .margin({ bottom: Theme.gap })
  }

  // ------------------------------------------------------------ 视图：内容

  @Builder
  contentView() {
    Column() {
      if (this.error.length > 0) {
        this.errorBanner()
      }
      this.kpiGrid()
      this.heatCard()
      this.trendCard()
      if (this.current.models.length > 0) {
        this.modelCard()
      }
      if (this.current.kpi.sessions >= 0) {
        this.sessionCard()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sectionTitle(title: string) {
    Text(title)
      .fontSize(Theme.fontTitle)
      .fontWeight(FontWeight.Medium)
      .fontColor(Theme.labelPrimary)
      .width('100%')
  }

  // ------------------------------------------------------------ 视图：KPI

  @Builder
  kpiGrid() {
    Column() {
      if (this.current.kpi.sessions < 0) {
        // 10 天 / 选日期：只有按天明细能累加的指标
        this.kpiRow('计费 token', Parse.compact(this.billedOfKpi(this.current.kpi)),
          '轮数', `${this.current.kpi.turns}`)
        this.derivedNote()
      } else {
        this.kpiRow('会话数', `${this.current.kpi.sessions}`, '计费 token',
          Parse.compact(this.billedOfKpi(this.current.kpi)))
        this.kpiRow('轮数', `${this.current.kpi.turns}`, '步数', `${this.current.kpi.steps}`)
        this.kpiRow('缓存命中率', this.hitRate(this.current.kpi), '活跃时长', this.activeText(this.current.kpi))
      }
    }
    .width('100%')
  }

  /** 派生档位的口径说明：别让人以为会话数被算成 0 了。 */
  @Builder
  derivedNote() {
    Text(`${this.current.range}这一档是按天明细累加的：电脑只给 6 个固定档位，会话数 / 步数 / 时长没有按天的数，所以这里只算 token 与轮数。`)
      .fontSize(Theme.fontTiny)
      .fontColor(Theme.labelTertiary)
      .width('100%')
      .padding(Theme.gapSm)
      .backgroundColor(Theme.interactiveBgHover)
      .borderRadius(Theme.radiusSm)
      .margin({ top: Theme.gap })
  }

  @Builder
  kpiRow(labelA: string, valueA: string, labelB: string, valueB: string) {
    Row({ space: Theme.gap }) {
      this.kpiCard(labelA, valueA)
      this.kpiCard(labelB, valueB)
    }
    .width('100%')
    .margin({ top: Theme.gap })
  }

  @Builder
  kpiCard(label: string, value: string) {
    Column() {
      Text(value)
        .fontSize(Theme.fontH2)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(label)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .margin({ top: Theme.gapXs })
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding(Theme.gutter)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  // ------------------------------------------------------------ 视图：热力图

  @Builder
  heatCard() {
    Column() {
      this.sectionTitle('活跃热力')
      Column({ space: Theme.gapXs }) {
        this.heatRow(0)
        this.heatRow(1)
        this.heatRow(2)
        this.heatRow(3)
        this.heatRow(4)
        this.heatRow(5)
        this.heatRow(6)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .margin({ top: Theme.gapSm })
      Text('最近 8 周 · 每天用量')
        .fontSize(Theme.fontMicro)
        .fontColor(Theme.labelTertiary)
        .margin({ top: Theme.gapSm })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Theme.gutter)
    .margin({ top: Theme.gap })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  @Builder
  heatRow(row: number) {
    Row({ space: Theme.gapXs }) {
      ForEach(this.heatCells(row), (cell: HeatCell) => {
        Column()
          .width(Theme.iconSize)
          .height(Theme.iconSize)
          .borderRadius(Theme.radiusSm)
          .backgroundColor(cell.level === 0 ? Theme.borderL2 : Theme.brandPrimary)
          .opacity(HEAT_OPACITY[cell.level])
      }, (cell: HeatCell) => cell.key)
    }
    .justifyContent(FlexAlign.Center)
  }

  // ------------------------------------------------------------ 视图：最近 7 天

  @Builder
  trendCard() {
    Column() {
      this.sectionTitle('最近 7 天')
      if (this.trend.length === 0) {
        Text('最近 7 天还没有用量')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .margin({ top: Theme.gapSm })
      } else {
        Row() {
          ForEach(this.trend, (bar: TrendBar) => {
            Column() {
              Column() {
                Column()
                  .width(TREND_BAR_W)
                  .height(bar.height)
                  .backgroundColor(Theme.brandPrimary)
                  .borderRadius(Theme.radiusSm)
              }
              .width('100%')
              .height(TREND_MAX_H)
              .justifyContent(FlexAlign.End)
              .alignItems(HorizontalAlign.Center)
              Text(bar.label)
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.labelTertiary)
                .maxLines(1)
                .margin({ top: Theme.gapXs })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
          }, (bar: TrendBar) => bar.day)
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
        .margin({ top: Theme.gap })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Theme.gutter)
    .margin({ top: Theme.gap })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  // ------------------------------------------------------------ 视图：模型

  @Builder
  modelCard() {
    Column() {
      this.sectionTitle('模型用量')
      ForEach(this.topModels(), (m: StatsModelRow) => {
        Row() {
          Column() {
            Text(this.modelTitle(m))
              .fontSize(Theme.fontBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Theme.labelPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.modelProvider(m))
              .fontSize(Theme.fontMicro)
              .fontColor(Theme.labelTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: Theme.gapXs })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Column() {
            Text(Parse.compact(m.billedTokens))
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelSecondary)
              .maxLines(1)
            Text(`${m.turns} 轮`)
              .fontSize(Theme.fontMicro)
              .fontColor(Theme.labelTertiary)
              .margin({ top: Theme.gapXs })
          }
          .alignItems(HorizontalAlign.End)
          .margin({ left: Theme.gapSm })
          // 右侧小徽标：宿主给了 vendor 的 SVG 也不渲染，只用一个 Circle 装首字母。
          Stack() {
            Circle()
              .width(Theme.iconSizeSm)
              .height(Theme.iconSizeSm)
              .fill(Theme.bgLayer3)
            Text(this.modelInitial(m))
              .fontSize(Theme.fontMicro)
              .fontColor(Theme.labelSecondary)
              .maxLines(1)
          }
          .width(Theme.iconSizeSm)
          .height(Theme.iconSizeSm)
          .margin({ left: Theme.gapSm })
          .accessibilityText(this.modelProvider(m))
        }
        .width('100%')
        .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
        .border({ width: { bottom: 1 }, color: Theme.borderL2 })
      }, (m: StatsModelRow) => `${m.provider}/${m.model}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Theme.gutter)
    .margin({ top: Theme.gap })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  // ------------------------------------------------------------ 视图：会话

  @Builder
  sessionCard() {
    Column() {
      this.sectionTitle('最近会话')
      if (this.current.sessions.length === 0) {
        Text('这段时间还没有会话')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .margin({ top: Theme.gapSm })
      } else {
        ForEach(this.topSessions(), (row: StatsSessionRow) => {
          Row() {
            Column() {
              Text(this.sessionTitle(row))
                .fontSize(Theme.fontBody)
                .fontColor(Theme.labelPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.sessionSub(row))
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.labelTertiary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: Theme.gapXs })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Text(Parse.compact(row.billedTokens))
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelSecondary)
              .margin({ left: Theme.gapSm })
          }
          .width('100%')
          .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
          .border({ width: { bottom: 1 }, color: Theme.borderL2 })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.openSession(row);
          })
        }, (row: StatsSessionRow) => row.sessionId)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Theme.gutter)
    .margin({ top: Theme.gap })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  // ------------------------------------------------------------ 页面

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景层：铺到状态栏 / 手势条下面；内容保持默认安全区避让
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
      .backgroundColor(Theme.bgBase)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
  }
}
