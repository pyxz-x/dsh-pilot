/**
 * 统计页服务层：GET /stats/overview。
 *
 * 宿主一次就把六档范围全给了（overview 是当前档，ranges 里 today / yesterday /
 * 3d / 7d / 30d / all 各一份），所以页面切档不需要再发请求；只有某一档缺失时
 * 才用同一接口补一次。
 *
 * 计费 token 的口径固定为
 *   uncachedInputTokens + cacheReadTokens + cacheWriteTokens + outputTokens，
 * 页面上的「计费 token」都按这个口径算，服务层只负责解析，不重复算。
 */
import { DshClient, RpcError } from './DshClient';
import { Logger } from '../common/Logger';
import { Parse } from '../model/Session';

const TAG = 'ApiStats';
const P = '/api/mobile/v1';

/** 六个可选范围，同时就是请求参数的词表（顺序与页面标签一致）。 */
export const STATS_RANGES: string[] = ['today', 'yesterday', '3d', '7d', '30d', 'all'];

/** 一档范围的 KPI 汇总。 */
export interface StatsKpi {
  sessions: number;
  uncachedInputTokens: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
  outputTokens: number;
  turns: number;
  steps: number;
  llmMs: number;
  toolMs: number;
  activeMs: number;
  days: number;
}

/** 按天汇总：趋势图与热力图都用 daily 口径。 */
export interface StatsDay {
  day: string;
  uncachedInputTokens: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
  outputTokens: number;
  requests: number;
  turns: number;
}

/** 热力图的一个格子（一天）。 */
export interface HeatPoint {
  day: string;
  tokens: number;
}

/** 会话排行的一行。 */
export interface StatsSessionRow {
  sessionId: string;
  title: string;
  workspaceName: string;
  cwd: string;
  lastText: string;
  billedTokens: number;
  turns: number;
  lastAt: number;
  gone: boolean;
}

/** 模型 / 渠道排行的一行。 */
export interface StatsModelRow {
  provider: string;
  providerName: string;
  model: string;
  modelName: string;
  uncachedInputTokens: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
  outputTokens: number;
  billedTokens: number;
  turns: number;
  requests: number;
  lastAt: number;
}

/** 一档范围的完整摘要。 */
export interface StatsSummary {
  generatedAt: number;
  range: string;
  kpi: StatsKpi;
  days: StatsDay[];
  heatmap: HeatPoint[];
  sessions: StatsSessionRow[];
  models: StatsModelRow[];
  untrackedBilled: number;
  historyBilled: number;
}

/** 统计概览：当前档 + 六档全量。 */
export interface StatsOverview {
  overview: StatsSummary;
  ranges: Record<string, StatsSummary>;
}

/** 空摘要：页面初始化、宿主没给数据时都拿它兜底。 */
export function emptyStatsSummary(): StatsSummary {
  const kpi: StatsKpi = {
    sessions: 0,
    uncachedInputTokens: 0,
    cacheReadTokens: 0,
    cacheWriteTokens: 0,
    outputTokens: 0,
    turns: 0,
    steps: 0,
    llmMs: 0,
    toolMs: 0,
    activeMs: 0,
    days: 0
  };
  return {
    generatedAt: 0,
    range: '',
    kpi: kpi,
    days: [],
    heatmap: [],
    sessions: [],
    models: [],
    untrackedBilled: 0,
    historyBilled: 0
  };
}

function parseKpi(v: Object | undefined): StatsKpi {
  const o = Parse.obj(v);
  return {
    sessions: Parse.num(o['sessions']),
    uncachedInputTokens: Parse.num(o['uncachedInputTokens']),
    cacheReadTokens: Parse.num(o['cacheReadTokens']),
    cacheWriteTokens: Parse.num(o['cacheWriteTokens']),
    outputTokens: Parse.num(o['outputTokens']),
    turns: Parse.num(o['turns']),
    steps: Parse.num(o['steps']),
    llmMs: Parse.num(o['llmMs']),
    toolMs: Parse.num(o['toolMs']),
    activeMs: Parse.num(o['activeMs']),
    days: Parse.num(o['days'])
  };
}

function parseSummary(v: Object | undefined): StatsSummary {
  const o = Parse.obj(v);

  const days: StatsDay[] = [];
  const rawDays = Parse.arr(o['days']);
  for (let i = 0; i < rawDays.length; i++) {
    const d = Parse.obj(rawDays[i]);
    days.push({
      day: Parse.str(d['day']),
      uncachedInputTokens: Parse.num(d['uncachedInputTokens']),
      cacheReadTokens: Parse.num(d['cacheReadTokens']),
      cacheWriteTokens: Parse.num(d['cacheWriteTokens']),
      outputTokens: Parse.num(d['outputTokens']),
      requests: Parse.num(d['requests']),
      turns: Parse.num(d['turns'])
    });
  }

  const heatmap: HeatPoint[] = [];
  const rawHeat = Parse.arr(o['heatmap']);
  for (let i = 0; i < rawHeat.length; i++) {
    const h = Parse.obj(rawHeat[i]);
    heatmap.push({
      day: Parse.str(h['day']),
      tokens: Parse.num(h['tokens'])
    });
  }

  const sessions: StatsSessionRow[] = [];
  const rawSessions = Parse.arr(o['sessions']);
  for (let i = 0; i < rawSessions.length; i++) {
    const s = Parse.obj(rawSessions[i]);
    sessions.push({
      sessionId: Parse.str(s['sessionId']),
      title: Parse.str(s['title']),
      workspaceName: Parse.str(s['workspaceName']),
      cwd: Parse.str(s['cwd']),
      lastText: Parse.str(s['lastText']),
      billedTokens: Parse.num(s['billedTokens']),
      turns: Parse.num(s['turns']),
      lastAt: Parse.num(s['lastAt']),
      gone: Parse.bool(s['gone'])
    });
  }

  const models: StatsModelRow[] = [];
  const rawModels = Parse.arr(o['models']);
  for (let i = 0; i < rawModels.length; i++) {
    const m = Parse.obj(rawModels[i]);
    models.push({
      provider: Parse.str(m['provider']),
      providerName: Parse.str(m['providerName']),
      model: Parse.str(m['model']),
      modelName: Parse.str(m['modelName']),
      uncachedInputTokens: Parse.num(m['uncachedInputTokens']),
      cacheReadTokens: Parse.num(m['cacheReadTokens']),
      cacheWriteTokens: Parse.num(m['cacheWriteTokens']),
      outputTokens: Parse.num(m['outputTokens']),
      billedTokens: Parse.num(m['billedTokens']),
      turns: Parse.num(m['turns']),
      requests: Parse.num(m['requests']),
      lastAt: Parse.num(m['lastAt'])
    });
  }

  return {
    generatedAt: Parse.num(o['generatedAt']),
    range: Parse.str(o['range']),
    kpi: parseKpi(o['kpi']),
    days: days,
    heatmap: heatmap,
    sessions: sessions,
    models: models,
    untrackedBilled: Parse.num(o['untrackedBilled']),
    historyBilled: Parse.num(o['historyBilled'])
  };
}

function pickOverview(body: Record<string, Object>, ranges: Record<string, StatsSummary>,
  fallbackRange: string): StatsSummary {
  const fromRanges: StatsSummary | undefined = ranges[fallbackRange];
  if (fromRanges !== undefined) {
    return fromRanges;
  }
  const rawOverview: Object | undefined = body['overview'];
  if (rawOverview !== undefined) {
    return parseSummary(rawOverview);
  }
  Logger.warn(TAG, '回包里既没有 overview 也没有 ranges');
  return emptyStatsSummary();
}

function parseOverview(body: Record<string, Object>, fallbackRange: string): StatsOverview {
  // 六档一次给全：把 ranges 里存在的档位都解析出来，缺的档由页面单独补请求。
  const ranges: Record<string, StatsSummary> = {} as Record<string, StatsSummary>;
  const rawRanges = Parse.obj(body['ranges']);
  for (let i = 0; i < STATS_RANGES.length; i++) {
    const key = STATS_RANGES[i];
    const raw: Object | undefined = rawRanges[key];
    if (raw !== undefined) {
      ranges[key] = parseSummary(raw);
    }
  }
  const overview: StatsSummary = pickOverview(body, ranges, fallbackRange);
  return { overview: overview, ranges: ranges };
}

/**
 * 业务层：统计概览。
 *
 * 用 `new ApiStats(appState.api.raw)` 创建（页面里这么写）。鉴权、校时都在
 * DshClient 上，失败时 client 自己抛 RpcError，这里不再包一层。
 */
export class ApiStats {
  private client: DshClient;

  constructor(client: DshClient) {
    this.client = client;
  }

  get raw(): DshClient {
    return this.client;
  }

  /**
   * GET /stats/overview?range=&fresh=
   * @param range 六个范围之一（today / yesterday / 3d / 7d / 30d / all）
   * @param fresh true 时让宿主重算缓存（下拉刷新用）
   */
  async overview(range: string, fresh: boolean): Promise<StatsOverview> {
    let query = '?range=' + encodeURIComponent(range);
    if (fresh) {
      query = query + '&fresh=1';
    }
    const body = await this.client.get(P + '/stats/overview', query);
    const result = parseOverview(body, range);
    Logger.debug(TAG, `统计概览已更新 range=${range}`);
    return result;
  }
}

/** 把统计接口的失败翻成一句能给用户看的中文（宿主的中文错误原样透传）。 */
export function statsErrorText(err: Object): string {
  if (err instanceof RpcError) {
    const code = err.code;
    if (code === 'network') {
      return '连不上电脑，检查网络后再试';
    }
    if (code === 'unauthorized') {
      return '凭据失效了，请重新配对';
    }
    if (code === 'permission-denied') {
      return '这台手机没有查看统计的权限';
    }
    if (code === 'not-found' || code === 'missing') {
      return '宿主上还没有统计数据';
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
