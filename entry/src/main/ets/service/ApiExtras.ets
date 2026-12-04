import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import { Parse } from '../model/Session';

const TAG = 'ApiExtras';
const P = '/api/mobile/v1';

// =====================================================================
// 模型 / 渠道
// =====================================================================

/** 一个推理强度选项（模型目录里的 reasoning.efforts 项）。 */
export interface ModelEffort {
  id: string;
  name: string;
  description: string;
}

/** 模型列表的一行（已按渠道分组展开，efforts 摊平成两个数组方便 UI）。 */
export interface ModelRow {
  provider: string;
  providerName: string;
  id: string;
  name: string;
  badge: string;
  badgeTone: string;
  description: string;
  effortIds: string[];
  effortNames: string[];
  defaultEffort: string;
}

/** 模型目录：当前选择 + 默认选择 + 分组后的模型。 */
export interface ModelCatalog {
  currentProvider: string;
  currentModel: string;
  currentEffort: string;
  defaultProvider: string;
  defaultModel: string;
  defaultEffort: string;
  routable: boolean;
  sessionScoped: boolean;
  items: ModelRow[];
  failures: string[];
}

/** 渠道里的一条模型。 */
export interface ChannelModelRow {
  id: string;
  name: string;
}

/** 渠道（外部渠道或本机自建渠道）。 */
export interface ChannelRow {
  id: string;
  name: string;
  source: string;
  active: boolean;
  protocol: string;
  baseUrl: string;
  importable: boolean;
  models: ChannelModelRow[];
}

/** /llm/providers 的一行。 */
export interface ProviderRow {
  provider: string;
  displayName: string;
  active: boolean;
}

export interface SelectModelBody {
  sessionId: string;
  provider: string;
  model: string;
  reasoningEffort?: string;
}

export interface ChannelSaveBody {
  id?: string;
  name: string;
  protocol: string;
  baseUrl: string;
  models: ChannelModelRow[];
}

export interface ChannelIdBody {
  id: string;
}

export interface ChannelDiscoverBody {
  id?: string;
  protocol: string;
  baseUrl: string;
}

// =====================================================================
// 日程
// =====================================================================

/** timing.daily。 */
export interface TimingDaily {
  time: string;
  time_zone: string;
}

/** timing.weekly。 */
export interface TimingWeekly {
  time: string;
  time_zone: string;
  weekdays: number[];
}

/** timing.cron。 */
export interface TimingCron {
  expression: string;
  time_zone: string;
}

/** timing.at 的对象形式。 */
export interface TimingAt {
  date: string;
  time: string;
  time_zone: string;
}

/** 伪装成宿主 normalizeTiming 认的 snake_case 结构。 */
export interface TimingBody {
  kind: string;
  after_seconds?: number;
  every_seconds?: number;
  at?: TimingAt;
  rrule?: string;
  daily?: TimingDaily;
  weekly?: TimingWeekly;
  cron?: TimingCron;
}

/** 一条定时任务（字段按宿主 schedule 记录摊平）。 */
export interface ScheduleEntry {
  id: string;
  sessionId: string;
  kind: string;
  title: string;
  prompt: string;
  state: string;
  status: string;
  targetKind: string;
  targetSessionId: string;
  involvedSessionIds: string[];
  scheduledAt: string;
  afterSeconds: number;
  everySeconds: number;
  rrule: string;
  time: string;
  timeZone: string;
  weekdays: number[];
  expression: string;
  updatedAt: string;
  executionActive: boolean;
  hasLastDelivery: boolean;
  lastScheduledAt: string;
  lastDeliveredAt: string;
  lastMessageId: string;
}

/** 日程目录：全部任务 + 宿主当前时间。 */
export interface ScheduleCatalog {
  records: ScheduleEntry[];
  serverNow: number;
}

/** 一次投递记录（/schedule/history）。 */
export interface DeliveryRecord {
  messageId: string;
  scheduledAt: string;
  deliveredAt: string;
  prompt: string;
  targetSessionId: string;
}

/** 投递历史页。 */
export interface ScheduleHistory {
  id: string;
  records: DeliveryRecord[];
  earlierUnavailable: boolean;
  earlierPruned: boolean;
  retentionDays: number;
  retentionRecords: number;
}

export interface ScheduleCreateBody {
  sessionId: string;
  title: string;
  prompt: string;
  timing: TimingBody;
}

export interface SchedulePatch {
  title?: string;
  prompt?: string;
  timing?: TimingBody;
  active?: boolean;
}

export interface ScheduleUpdateBody {
  id: string;
  patch: SchedulePatch;
  expectedUpdatedAt?: string;
}

export interface ScheduleIdBody {
  id: string;
  expectedUpdatedAt?: string;
}

export interface ScheduleDeleteBody {
  sessionId: string;
  id: string;
  expectedUpdatedAt?: string;
}

// =====================================================================
// 子代理
// =====================================================================

/** 一个子代理（child 或 diagnostic 条目都收进这一行）。 */
export interface SubagentRow {
  id: string;
  kind: string;
  mode: string;
  activity: string;
  hasChildren: boolean;
  name: string;
  label: string;
  description: string;
  parentSessionId: string;
  parentId: string;
  path: string;
  depth: number;
  reason: string;
  targetAvailable: boolean;
  targetKnown: boolean;
}

/** 宿主对子代理续话的能力声明。 */
export interface SubagentCapabilities {
  steer: boolean;
  delivery: boolean;
  images: boolean;
}

/** 某个父会话的子代理目录。 */
export interface SubagentCatalog {
  entries: SubagentRow[];
  parentAvailable: boolean;
  rootSessionId: string;
  capabilities: SubagentCapabilities;
}

export interface JobCancelBody {
  sessionId: string;
  jobId: string;
}

export interface SubagentPromptBody {
  parentSessionId: string;
  childSessionId: string;
  text: string;
  delivery: string;
}

export interface SubagentInterruptBody {
  parentSessionId: string;
  childSessionId: string;
}

// =====================================================================
// 解析
// =====================================================================

function parseEffort(v: Object): ModelEffort {
  const o = Parse.obj(v);
  return {
    id: Parse.str(o['id']),
    name: Parse.str(o['name']),
    description: Parse.str(o['description'])
  };
}

/** /session/models 的 groups[].models[] → ModelRow。 */
function parseSessionModel(v: Object, provider: string, providerName: string): ModelRow {
  const o = Parse.obj(v);
  const reasoning = Parse.obj(o['reasoning']);
  const effortIds: string[] = [];
  const effortNames: string[] = [];
  const rawEfforts = Parse.arr(reasoning['efforts']);
  for (let i = 0; i < rawEfforts.length; i++) {
    const effort = parseEffort(rawEfforts[i]);
    if (effort.id.length === 0) {
      continue;
    }
    effortIds.push(effort.id);
    effortNames.push(effort.name.length > 0 ? effort.name : effort.id);
  }
  return {
    provider: provider,
    providerName: providerName,
    id: Parse.str(o['id']),
    name: Parse.str(o['name']),
    badge: Parse.str(o['badge']),
    badgeTone: Parse.str(o['badgeTone']),
    description: Parse.str(o['description']),
    effortIds: effortIds,
    effortNames: effortNames,
    defaultEffort: Parse.str(reasoning['defaultEffort'])
  };
}

/** /llm/models 的 groups[].models[] → ModelRow（没有 badge，推理强度只有 id）。 */
function parseLlmModel(v: Object, provider: string, providerName: string): ModelRow {
  const o = Parse.obj(v);
  const effortIds: string[] = [];
  const effortNames: string[] = [];
  const rawEfforts = Parse.arr(o['reasoningEfforts']);
  for (let i = 0; i < rawEfforts.length; i++) {
    const id = Parse.str(rawEfforts[i]);
    if (id.length === 0) {
      continue;
    }
    effortIds.push(id);
    effortNames.push(id);
  }
  return {
    provider: provider,
    providerName: providerName,
    id: Parse.str(o['id']),
    name: Parse.str(o['name']),
    badge: '',
    badgeTone: '',
    description: '',
    effortIds: effortIds,
    effortNames: effortNames,
    defaultEffort: ''
  };
}

function parseCatalog(body: Record<string, Object>, sessionScoped: boolean): ModelCatalog {
  const current = Parse.obj(body['current']);
  const currentDefault = Parse.obj(body['defaultModel']);
  const items: ModelRow[] = [];
  const groups = Parse.arr(body['groups']);
  for (let i = 0; i < groups.length; i++) {
    const group = Parse.obj(groups[i]);
    const provider = Parse.str(sessionScoped ? group['id'] : group['provider']);
    const providerName = Parse.str(sessionScoped ? group['name'] : group['displayName']);
    const models = Parse.arr(group['models']);
    for (let k = 0; k < models.length; k++) {
      const row = sessionScoped
        ? parseSessionModel(models[k], provider, providerName)
        : parseLlmModel(models[k], provider, providerName);
      if (row.id.length > 0) {
        items.push(row);
      }
    }
  }
  const failures: string[] = [];
  const rawFailures = Parse.arr(body['failures']);
  for (let i = 0; i < rawFailures.length; i++) {
    const f = Parse.obj(rawFailures[i]);
    const name = Parse.str(f['name']);
    const id = Parse.str(f['id']);
    const message = Parse.str(f['message']);
    failures.push(`${name.length > 0 ? name : id}：${message.length > 0 ? message : '不可用'}`);
  }
  return {
    currentProvider: Parse.str(current['provider']),
    currentModel: Parse.str(current['model']),
    currentEffort: Parse.str(current['reasoningEffort']),
    defaultProvider: Parse.str(currentDefault['provider']),
    defaultModel: Parse.str(currentDefault['model']),
    defaultEffort: Parse.str(currentDefault['reasoningEffort']),
    routable: Parse.bool(body['routable']),
    sessionScoped: sessionScoped,
    items: items,
    failures: failures
  };
}

function parseChannel(v: Object): ChannelRow {
  const o = Parse.obj(v);
  const models: ChannelModelRow[] = [];
  const rawModels = Parse.arr(o['models']);
  for (let i = 0; i < rawModels.length; i++) {
    const m = Parse.obj(rawModels[i]);
    const id = Parse.str(m['id']);
    if (id.length === 0) {
      continue;
    }
    const name = Parse.str(m['name']);
    models.push({ id: id, name: name.length > 0 ? name : id });
  }
  return {
    id: Parse.str(o['id']),
    name: Parse.str(o['name']),
    source: Parse.str(o['source']),
    active: Parse.bool(o['active']),
    protocol: Parse.str(o['protocol']),
    baseUrl: Parse.str(o['baseUrl']),
    importable: Parse.bool(o['importable']),
    models: models
  };
}

function parseProvider(v: Object): ProviderRow {
  const o = Parse.obj(v);
  return {
    provider: Parse.str(o['provider']),
    displayName: Parse.str(o['displayName']),
    active: Parse.bool(o['active'])
  };
}

function parseWeekdays(v: Object): number[] {
  const out: number[] = [];
  const raw = Parse.arr(v);
  for (let i = 0; i < raw.length; i++) {
    const n = Parse.num(raw[i]);
    if (n >= 1 && n <= 7) {
      out.push(n);
    }
  }
  return out;
}

/** 一条 schedule 记录 → ScheduleEntry。 */
function parseScheduleEntry(v: Object): ScheduleEntry {
  const o = Parse.obj(v);
  const target = Parse.obj(o['target']);
  const delivery = Parse.obj(o['lastDelivery']);
  const involved: string[] = [];
  const rawInvolved = Parse.arr(o['involvedSessionIds']);
  for (let i = 0; i < rawInvolved.length; i++) {
    const id = Parse.str(rawInvolved[i]);
    if (id.length > 0) {
      involved.push(id);
    }
  }
  const targetSessionId = Parse.str(o['targetSessionId']);
  const targetKind = Parse.str(target['kind']);
  const targetId = Parse.str(target['sessionId']);
  return {
    id: Parse.str(o['id']),
    sessionId: Parse.str(o['sessionId']),
    kind: Parse.str(o['kind']),
    title: Parse.str(o['title']),
    prompt: Parse.str(o['prompt']),
    state: Parse.str(o['state']),
    status: Parse.str(o['status']),
    targetKind: targetKind,
    targetSessionId: targetId.length > 0 ? targetId : targetSessionId,
    involvedSessionIds: involved,
    scheduledAt: Parse.str(o['scheduledAt']),
    afterSeconds: Parse.num(o['afterSeconds']),
    everySeconds: Parse.num(o['everySeconds']),
    rrule: Parse.str(o['rrule']),
    time: Parse.str(o['time']),
    timeZone: Parse.str(o['timeZone']),
    weekdays: parseWeekdays(o['weekdays']),
    expression: Parse.str(o['expression']),
    updatedAt: Parse.str(o['updatedAt']),
    executionActive: Parse.bool(o['executionActive']),
    hasLastDelivery: Parse.at(delivery, ['scheduledAt']) !== undefined
      || Parse.at(delivery, ['deliveredAt']) !== undefined
      || Parse.at(delivery, ['messageId']) !== undefined,
    lastScheduledAt: Parse.str(delivery['scheduledAt']),
    lastDeliveredAt: Parse.str(delivery['deliveredAt']),
    lastMessageId: Parse.str(delivery['messageId'])
  };
}

function parseDelivery(v: Object): DeliveryRecord {
  const o = Parse.obj(v);
  return {
    messageId: Parse.str(o['messageId']),
    scheduledAt: Parse.str(o['scheduledAt']),
    deliveredAt: Parse.str(o['deliveredAt']),
    prompt: Parse.str(o['prompt']),
    targetSessionId: Parse.str(o['targetSessionId'])
  };
}

function parseSubagentCaps(v: Object): SubagentCapabilities {
  const o = Parse.obj(v);
  return {
    steer: Parse.bool(o['steer']),
    delivery: Parse.bool(o['delivery']),
    images: Parse.bool(o['images'])
  };
}

function parseSubagent(v: Object): SubagentRow {
  const o = Parse.obj(v);
  const targetAvailable = Parse.at(o, ['targetAvailable']);
  const targetKnown = targetAvailable !== undefined && targetAvailable !== null;
  return {
    id: Parse.str(o['id']),
    kind: Parse.str(o['kind']),
    mode: Parse.str(o['mode']),
    activity: Parse.str(o['activity']),
    hasChildren: Parse.bool(o['hasChildren']),
    name: Parse.str(o['name']),
    label: Parse.str(o['label']),
    description: Parse.str(o['description']),
    parentSessionId: Parse.str(o['parentSessionId']),
    parentId: Parse.str(o['parentId']),
    path: Parse.str(o['path']),
    depth: Parse.num(o['depth']),
    reason: Parse.str(o['reason']),
    targetAvailable: Parse.bool(targetAvailable),
    targetKnown: targetKnown
  };
}

// =====================================================================
// 展示辅助
// =====================================================================

export class Fmt {
  /** 两位补零。 */
  static pad(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  /** 毫秒时间戳 → 本地 "MM-DD HH:mm"（0 返回空串）。 */
  static clock(ms: number): string {
    if (ms <= 0) {
      return '';
    }
    const d = new Date(ms);
    return `${Fmt.pad(d.getMonth() + 1)}-${Fmt.pad(d.getDate())} ${Fmt.pad(d.getHours())}:${Fmt.pad(d.getMinutes())}`;
  }

  /** 解析宿主时间字符串：RFC3339 或纯 "HH:mm:ss.SSS"；失败返回 0。 */
  static parseWhen(value: string): number {
    if (value.length === 0) {
      return 0;
    }
    if (value.indexOf('T') > 0 || value.indexOf('-') > 0) {
      const ms = Date.parse(value);
      // Date.parse 失败返回 NaN，NaN > 0 为 false，正好当 0 用。
      return ms > 0 ? ms : 0;
    }
    return 0;
  }

  /** 相对时间提示：3 分钟后 / 已逾期 2 小时 / 空串。 */
  static relative(when: string, nowMs: number): string {
    const ms = Fmt.parseWhen(when);
    if (ms <= 0) {
      return '';
    }
    const diff = ms - nowMs;
    const abs = Math.abs(diff);
    const minute = 60000;
    const hour = 3600000;
    const day = 86400000;
    let text: string = '';
    if (abs < minute) {
      text = '不到 1 分钟';
    } else if (abs < hour) {
      text = `${Math.round(abs / minute)} 分钟`;
    } else if (abs < day) {
      text = `${Math.round(abs / hour)} 小时`;
    } else {
      text = `${Math.round(abs / day)} 天`;
    }
    return diff >= 0 ? `${text}后` : `已逾期 ${text}`;
  }

  /** 日程触发时间的完整展示。 */
  static when(value: string, nowMs: number): string {
    if (value.length === 0) {
      return '未排期';
    }
    if (value.indexOf('T') < 0 && value.indexOf('-') < 0) {
      return value;
    }
    const ms = Fmt.parseWhen(value);
    if (ms <= 0) {
      return value;
    }
    const rel = Fmt.relative(value, nowMs);
    return rel.length > 0 ? `${Fmt.clock(ms)}（${rel}）` : Fmt.clock(ms);
  }

  /** 短 id 展示：后 6 位。 */
  static shortId(id: string): string {
    if (id.length <= 8) {
      return id;
    }
    return `…${id.substring(id.length - 6)}`;
  }
}

// =====================================================================
// 服务
// =====================================================================

/**
 * 模型 / 渠道 / 日程 / 子代理的只读基础设施封装。
 *
 * 全部走 appState.api.raw（已配对宿主），不复制 ApiService 里已有的方法。
 */
export class ApiExtras {
  private async get(path: string, query: string = ''): Promise<Record<string, Object>> {
    const api = appState.api;
    if (api === undefined) {
      throw new Error('还没有配对任何电脑');
    }
    return api.raw.get(P + path, query);
  }

  private async post(path: string, payload: Object): Promise<Record<string, Object>> {
    const api = appState.api;
    if (api === undefined) {
      throw new Error('还没有配对任何电脑');
    }
    return api.raw.post(P + path, payload);
  }

  // ---------------------------------------------------------------- 模型

  /**
   * 模型目录。sessionId 非空走 /session/models（带当前/默认选择与徽标），
   * 为空时退回 /llm/models（只能看有哪些模型，没有当前选择）。
   */
  async modelCatalog(sessionId: string, fresh: boolean = false): Promise<ModelCatalog> {
    if (sessionId.length === 0) {
      const body = await this.get('/llm/models');
      return parseCatalog(body, false);
    }
    let query = `?sessionId=${encodeURIComponent(sessionId)}`;
    if (fresh) {
      query += '&fresh=1';
    }
    const body = await this.get('/session/models', query);
    return parseCatalog(body, true);
  }

  /** 会话级切换模型。reasoningEffort 为空时不发该字段。 */
  async selectModel(sessionId: string, provider: string, model: string, reasoningEffort: string): Promise<void> {
    const body: SelectModelBody = reasoningEffort.length > 0
      ? { sessionId: sessionId, provider: provider, model: model, reasoningEffort: reasoningEffort }
      : { sessionId: sessionId, provider: provider, model: model };
    await this.post('/session/select-model', body);
    Logger.info(TAG, `切换模型 ${provider}/${model}${reasoningEffort.length > 0 ? '/' + reasoningEffort : ''}`);
  }

  /** 渠道列表（外部 + 本机自建）。 */
  async channels(): Promise<ChannelRow[]> {
    const body = await this.get('/channels');
    const out: ChannelRow[] = [];
    const raw = Parse.arr(body['channels']);
    for (let i = 0; i < raw.length; i++) {
      const row = parseChannel(raw[i]);
      if (row.id.length > 0) {
        out.push(row);
      }
    }
    return out;
  }

  /** 宿主认识哪些 provider 以及是否启用。 */
  async providers(): Promise<ProviderRow[]> {
    const body = await this.get('/llm/providers');
    const out: ProviderRow[] = [];
    const raw = Parse.arr(body['providers']);
    for (let i = 0; i < raw.length; i++) {
      const row = parseProvider(raw[i]);
      if (row.provider.length > 0) {
        out.push(row);
      }
    }
    return out;
  }

  /** 保存自建渠道（id 为空表示新建），返回渠道 id。 */
  async saveChannel(id: string, name: string, protocol: string, baseUrl: string,
    models: ChannelModelRow[]): Promise<string> {
    const body: ChannelSaveBody = id.length > 0
      ? { id: id, name: name, protocol: protocol, baseUrl: baseUrl, models: models }
      : { name: name, protocol: protocol, baseUrl: baseUrl, models: models };
    const raw = await this.post('/channels/save', body);
    const saved = Parse.obj(raw['channel']);
    const savedId = Parse.str(saved['id']);
    Logger.info(TAG, `保存渠道 ${name}（${models.length} 个模型）`);
    return savedId.length > 0 ? savedId : id;
  }

  /** 删除自建渠道。 */
  async deleteChannel(id: string): Promise<void> {
    const body: ChannelIdBody = { id: id };
    await this.post('/channels/delete', body);
    Logger.info(TAG, `删除渠道 ${id}`);
  }

  /** 用 baseUrl 问宿主能拉出哪些模型（新建渠道时填模型用）。 */
  async discoverModels(id: string, protocol: string, baseUrl: string): Promise<ChannelModelRow[]> {
    const body: ChannelDiscoverBody = id.length > 0
      ? { id: id, protocol: protocol, baseUrl: baseUrl }
      : { protocol: protocol, baseUrl: baseUrl };
    const raw = await this.post('/channels/discover', body);
    const out: ChannelModelRow[] = [];
    const rawModels = Parse.arr(raw['models']);
    for (let i = 0; i < rawModels.length; i++) {
      const m = Parse.obj(rawModels[i]);
      const mid = Parse.str(m['id']);
      if (mid.length === 0) {
        continue;
      }
      const name = Parse.str(m['name']);
      out.push({ id: mid, name: name.length > 0 ? name : mid });
    }
    return out;
  }

  // ---------------------------------------------------------------- 日程

  /** 全部定时任务（不分会话）。 */
  async scheduleCatalog(): Promise<ScheduleCatalog> {
    const body = await this.get('/schedule/catalog');
    const records: ScheduleEntry[] = [];
    const raw = Parse.arr(body['records']);
    for (let i = 0; i < raw.length; i++) {
      const row = parseScheduleEntry(raw[i]);
      if (row.id.length > 0) {
        records.push(row);
      }
    }
    return { records: records, serverNow: Parse.num(body['serverNow']) };
  }

  /** 新建任务。timing 已按宿主 snake_case 结构组装。 */
  async scheduleCreate(sessionId: string, title: string, prompt: string,
    timing: TimingBody): Promise<ScheduleEntry> {
    const body: ScheduleCreateBody = sessionId.length > 0
      ? { sessionId: sessionId, title: title, prompt: prompt, timing: timing }
      : { sessionId: '', title: title, prompt: prompt, timing: timing };
    const raw = await this.post('/schedule/create', body);
    Logger.info(TAG, `新建日程「${title}」`);
    return parseScheduleEntry(raw['record']);
  }

  /** 改任务：先用最新的 updatedAt 做 CAS，冲突时宿主回 409。 */
  async scheduleUpdate(id: string, patch: SchedulePatch, expectedUpdatedAt: string): Promise<ScheduleEntry> {
    const body: ScheduleUpdateBody = expectedUpdatedAt.length > 0
      ? { id: id, patch: patch, expectedUpdatedAt: expectedUpdatedAt }
      : { id: id, patch: patch };
    const raw = await this.post('/schedule/update', body);
    Logger.info(TAG, `更新日程 ${id}`);
    return parseScheduleEntry(raw['record']);
  }

  /** 暂停/恢复（宿主只有 pause / resume 两个动作）。 */
  async scheduleSetActive(id: string, active: boolean, expectedUpdatedAt: string): Promise<ScheduleEntry> {
    const body: ScheduleIdBody = expectedUpdatedAt.length > 0
      ? { id: id, expectedUpdatedAt: expectedUpdatedAt }
      : { id: id };
    const path = active ? '/schedule/resume' : '/schedule/pause';
    const raw = await this.post(path, body);
    Logger.info(TAG, `${active ? '恢复' : '暂停'}日程 ${id}`);
    return parseScheduleEntry(raw['record']);
  }

  /** 立刻跑一次；返回 false 表示宿主正在执行、本次排队（code=schedule_execution_pending）。 */
  async scheduleRun(id: string): Promise<boolean> {
    const body: ScheduleIdBody = { id: id };
    const raw = await this.post('/schedule/run', body);
    const ran = raw['ran'] !== false;
    Logger.info(TAG, `立刻运行日程 ${id}：ran=${ran}`);
    return ran;
  }

  /** 删除任务。旧宿主必须带 sessionId。 */
  async scheduleDelete(sessionId: string, id: string, expectedUpdatedAt: string): Promise<void> {
    const body: ScheduleDeleteBody = expectedUpdatedAt.length > 0
      ? { sessionId: sessionId, id: id, expectedUpdatedAt: expectedUpdatedAt }
      : { sessionId: sessionId, id: id };
    await this.post('/schedule/delete', body);
    Logger.info(TAG, `删除日程 ${id}`);
  }

  /** 最近几次投递。 */
  async scheduleHistory(id: string, limit: number): Promise<ScheduleHistory> {
    const query = `?id=${encodeURIComponent(id)}&limit=${limit}`;
    const body = await this.get('/schedule/history', query);
    const records: DeliveryRecord[] = [];
    const raw = Parse.arr(body['records']);
    for (let i = 0; i < raw.length; i++) {
      records.push(parseDelivery(raw[i]));
    }
    const retention = Parse.obj(body['retention']);
    return {
      id: Parse.str(body['id']),
      records: records,
      earlierUnavailable: Parse.bool(body['earlierRecordsUnavailable']),
      earlierPruned: Parse.bool(body['earlierRecordsPruned']),
      retentionDays: Parse.num(retention['days']),
      retentionRecords: Parse.num(retention['records'])
    };
  }

  // -------------------------------------------------------------- 子代理

  /** 某个父会话的子代理目录。 */
  async subagents(sessionId: string): Promise<SubagentCatalog> {
    const body = await this.get('/subagents', `?sessionId=${encodeURIComponent(sessionId)}`);
    const entries: SubagentRow[] = [];
    const raw = Parse.arr(body['entries']);
    for (let i = 0; i < raw.length; i++) {
      const row = parseSubagent(raw[i]);
      if (row.id.length > 0) {
        entries.push(row);
      }
    }
    return {
      entries: entries,
      parentAvailable: Parse.bool(body['parentAvailable']),
      rootSessionId: Parse.str(body['rootSessionId']),
      capabilities: parseSubagentCaps(body['capabilities'])
    };
  }

  /** 给子代理补一句话。delivery: 'queue'（排到当前步之后）或 'steer'（打断当前步）。 */
  async subagentPrompt(parentSessionId: string, childSessionId: string, text: string,
    delivery: string): Promise<void> {
    const body: SubagentPromptBody = {
      parentSessionId: parentSessionId,
      childSessionId: childSessionId,
      text: text,
      delivery: delivery
    };
    await this.post('/subagents/prompt', body);
    Logger.info(TAG, `给子代理 ${childSessionId} 补话（${delivery}）`);
  }

  /** 打断子代理。 */
  async subagentInterrupt(parentSessionId: string, childSessionId: string): Promise<void> {
    const body: SubagentInterruptBody = {
      parentSessionId: parentSessionId,
      childSessionId: childSessionId
    };
    await this.post('/subagents/interrupt', body);
    Logger.info(TAG, `打断子代理 ${childSessionId}`);
  }

  // -------------------------------------------------------------- 后台任务

  /**
   * 取消一条后台任务。
   *
   * 宿主的移动 API 只支持「取消」，不支持「从这里启动」（`/jobs/start` 恒 501：
   * 那等于让手机跑任意命令）。所以这个面板是「看 + 停」，不是任务管理器。
   */
  async cancelJob(sessionId: string, jobId: string): Promise<void> {
    const body: JobCancelBody = {
      sessionId: sessionId,
      jobId: jobId
    };
    await this.post('/jobs/cancel', body);
    Logger.info(TAG, `取消后台任务 ${jobId}`);
  }
}

/** 全局单例：页面直接用 apiExtras。 */
export const apiExtras: ApiExtras = new ApiExtras();