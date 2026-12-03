/**
 * 宿主返回的业务对象模型（形状见 docs/host-api-shapes.md）。
 *
 * 宿主字段很多且随版本增减，所以这里一律「宽松解析」：认得的字段转成强类型，
 * 认不得的直接丢掉；缺少的给默认值，绝不让 UI 因为undefined崩掉。
 */

/** 工具/思考块与正文块。 */
export interface Block {
  type: string;            // text | tool-call | image
  text: string;
  callId: string;
  name: string;
  state: string;           // running | ok | error | stopped
  output: string;
  argsRaw: string;
  mediaType: string;
  data: string;
  attachmentId: string;
  width: number;
  height: number;
  bytes: number;
}

/** 消息里的图片引用（可能只有 attachmentId）。 */
export interface ImageRef {
  mediaType: string;
  attachmentId: string;
  data: string;
  width: number;
  height: number;
  bytes: number;
}

/** 步骤（turnProcess.steps）。 */
export interface StepInfo {
  kind: string;            // think | tool
  index: number;
  seq: number;
  resultSeq: number;       // 结果事件的位置（只有工具步有）：/session/step 回落历史要用
  summary: string;
  callId: string;
  name: string;
  state: string;
}

/** 会话列表行。 */
export interface SessionRow {
  sessionId: string;
  title: string;
  running: boolean;
  completed: boolean;
  blank: boolean;
  pendingInteraction: string;
  cwd: string;
  agentPreset: string;
  pinned: boolean;
  scheduled: boolean;
  updatedAt: number;
  previewRole: string;
  previewText: string;
  previewAt: number;
  lastError: string;
  parentSessionId: string;
  origin: string;
}

export const ITEM_MESSAGE = 'message';
export const ITEM_COMPACTION = 'compaction';
export const ITEM_COMMAND = 'command';
export const ITEM_TURN_ERROR = 'turn-error';
export const ITEM_MAX_TOKENS = 'max-tokens';
export const ITEM_TURN_ABORTED = 'turn-aborted';
export const ITEM_QUESTION_REPLY = 'question-reply';

/** 历史里的一条：普通消息或结构行。 */
export interface HistoryItem {
  key: string;             // 列表 key（去重用）
  kind: string;            // message | compaction | command | turn-error ...
  id: string;
  role: string;            // user | assistant（kind=message 时有意义）
  text: string;
  seq: number;
  time: number;
  turn: number;
  blocks: Block[];
  images: ImageRef[];
  steps: StepInfo[];
  state: string;           // 步骤条 / 生命周期状态
  errorMessage: string;
  errorCode: string;
  summary: string;
  /** compaction 行：被压缩掉的历史条数与大致 token 数（宿主给了才有）。 */
  shadowedItems: number;
  shadowedTokens: number;
  presentedFiles: string[];
  actualModel: string;
  usageText: string;
  timingText: string;
  streaming: boolean;      // 本条正在被增量刷新
}

/** 会话列表一页。 */
export interface SessionsPage {
  items: SessionRow[];
  hasMore: boolean;
  revision: string;
}

/** 历史消息一页。 */
export interface MessagesPage {
  items: HistoryItem[];
  hasMore: boolean;
  lastSeq: number;
  oldestSeq: number;
  resyncRequired: boolean;
}

/** 会话详情。 */
export interface SessionDetail {
  sessionId: string;
  cwd: string;
  title: string;
  blank: boolean;
  agentPreset: string;
  lastSeq: number;
}

/** 审批卡（只从流里来）。 */
export interface ApprovalCard {
  rpcId: string;
  sessionId: string;
  approvalId: string;
  toolName: string;
  reason: string;
  command: string;
  resolved: boolean;
  outcome: string;
}

/** 提问卡里的一道题。 */
export interface QuestionOption {
  id: string;
  label: string;
}

export interface QuestionItem {
  id: string;
  question: string;
  header: string;
  detail: string;
  multiSelect: boolean;
  options: QuestionOption[];
}

/** 提问卡（只从流里来）。 */
export interface QuestionCard {
  rpcId: string;
  sessionId: string;
  questions: QuestionItem[];
  resolved: boolean;
}

/** 模型清单（只取 UI 需要用到的部分）。 */
export interface ModelChoice {
  provider: string;
  /** 渠道显示名（菜单分组标题用；宿主没报就回退成 provider id）。 */
  providerName: string;
  model: string;
  name: string;
  efforts: string[];
  effortNames: string[];
}

/**
 * 模型清单 + 当前选中项（`GET /session/models`）。
 *
 * 宿主对 `current` 的内部字段名不作保证（safeModelsValue 透传），所以客户端只做
 * 宽松解析：provider/model 用别名兜底，解析不到就回空串，UI 退回「选择模型」。
 */
export interface ModelCatalog {
  choices: ModelChoice[];
  currentProvider: string;
  currentModel: string;
  currentModelName: string;
  currentEffort: string;
}

/** 宿主状态快照。 */
export interface StatusInfo {
  name: string;
  instanceId: string;
  hostPlatform: string;
  relayUrl: string;
  remoteEnabled: boolean;
  credentialExpiresAt: number;
  credentialRemainingMs: number;
  teamAvailable: boolean;
}

export class Parse {
  static str(v: Object | undefined): string {
    return typeof v === 'string' ? v as string : '';
  }

  static num(v: Object | undefined): number {
    return typeof v === 'number' ? v as number : 0;
  }

  static bool(v: Object | undefined): boolean {
    return v === true;
  }

  static obj(v: Object | undefined): Record<string, Object> {
    if (v === undefined || v === null || typeof v !== 'object') {
      return {} as Record<string, Object>;
    }
    return v as Record<string, Object>;
  }

  static arr(v: Object | undefined): Object[] {
    if (v === undefined || v === null || !Array.isArray(v)) {
      return [];
    }
    return v as Object[];
  }

  /** 逐层取字段：Path('a','b')。 */
  static at(root: Record<string, Object>, keys: string[]): Object | undefined {
    let cur: Object | undefined = root;
    for (let i = 0; i < keys.length; i++) {
      if (cur === undefined || cur === null) {
        return undefined;
      }
      const rec: Record<string, Object> = cur as Record<string, Object>;
      cur = rec[keys[i]];
    }
    return cur;
  }

  static sessionRow(v: Object): SessionRow {
    const o = Parse.obj(v);
    const last = Parse.obj(o['lastMessage']);
    const err = Parse.obj(o['lastTurnError']);
    return {
      sessionId: Parse.str(o['sessionId']),
      title: Parse.str(o['title']),
      running: Parse.bool(o['running']),
      completed: Parse.bool(o['completed']),
      blank: Parse.bool(o['blank']),
      pendingInteraction: Parse.str(o['pendingInteraction']),
      cwd: Parse.str(o['cwd']),
      agentPreset: Parse.str(o['agentPreset']),
      pinned: Parse.bool(o['pinned']),
      scheduled: Parse.bool(o['scheduled']),
      updatedAt: Parse.num(o['updatedAt']),
      previewRole: Parse.str(last['role']),
      previewText: Parse.str(last['text']),
      previewAt: Parse.num(last['at']),
      lastError: Parse.str(err['message']),
      parentSessionId: Parse.str(o['parentSessionId']),
      origin: Parse.str(o['origin'])
    };
  }

  static block(v: Object): Block {
    const o = Parse.obj(v);
    return {
      type: Parse.str(o['type']),
      text: Parse.str(o['text']),
      callId: Parse.str(o['callId']),
      name: Parse.str(o['name']),
      state: Parse.str(o['state']),
      output: Parse.str(o['output']),
      argsRaw: Parse.str(o['argsRaw']),
      mediaType: Parse.str(o['mediaType']),
      data: Parse.str(o['data']),
      attachmentId: Parse.str(o['attachmentId']),
      width: Parse.num(o['width']),
      height: Parse.num(o['height']),
      bytes: Parse.num(o['bytes'])
    };
  }

  static image(v: Object): ImageRef {
    const o = Parse.obj(v);
    return {
      mediaType: Parse.str(o['mediaType']),
      attachmentId: Parse.str(o['attachmentId']),
      data: Parse.str(o['data']),
      width: Parse.num(o['width']),
      height: Parse.num(o['height']),
      bytes: Parse.num(o['bytes'])
    };
  }

  static step(v: Object): StepInfo {
    const o = Parse.obj(v);
    return {
      kind: Parse.str(o['kind']),
      index: Parse.num(o['index']),
      seq: Parse.num(o['seq']),
      resultSeq: Parse.num(o['resultSeq']),
      summary: Parse.str(o['summary']),
      callId: Parse.str(o['callId']),
      name: Parse.str(o['name']),
      state: Parse.str(o['state'])
    };
  }

  /** 普通消息 → HistoryItem。 */
  static historyItem(v: Object): HistoryItem {
    const o = Parse.obj(v);
    const kind = Parse.str(o['kind']);
    const blocks: Block[] = [];
    const rawBlocks = Parse.arr(o['blocks']);
    for (let i = 0; i < rawBlocks.length; i++) {
      blocks.push(Parse.block(rawBlocks[i]));
    }
    const images: ImageRef[] = [];
    const rawImages = Parse.arr(o['images']);
    for (let i = 0; i < rawImages.length; i++) {
      images.push(Parse.image(rawImages[i]));
    }
    const steps: StepInfo[] = [];
    const rawSteps = Parse.arr(Parse.at(o, ['turnProcess', 'steps']));
    for (let i = 0; i < rawSteps.length; i++) {
      steps.push(Parse.step(rawSteps[i]));
    }
    const model = Parse.obj(o['actualModel']);
    const timing = Parse.obj(o['timing']);
    const usage = Parse.obj(o['usage']);
    const files: string[] = [];
    const rawFiles = Parse.arr(o['producedFiles']);
    for (let i = 0; i < rawFiles.length; i++) {
      if (typeof rawFiles[i] === 'string') {
        files.push(rawFiles[i] as string);
      }
    }
    const seq = Parse.num(o['seq']);
    const id = Parse.str(o['id']);
    const isMessage = kind.length === 0;
    let key = id;
    if (key.length === 0) {
      key = `${Parse.str(o['kind'])}:${seq}`;
    }
    const errObj = Parse.obj(o['error']);
    return {
      key: key,
      kind: isMessage ? ITEM_MESSAGE : kind,
      id: id,
      role: Parse.str(o['role']),
      text: Parse.str(o['text']),
      seq: seq,
      time: Parse.num(o['time']),
      turn: Parse.num(o['turn']),
      blocks: blocks,
      images: images,
      steps: steps,
      state: Parse.str(o['state']) || Parse.str(Parse.at(o, ['turnLifecycle', 'state'])),
      errorMessage: Parse.str(o['message']) || Parse.str(errObj['message']),
      errorCode: Parse.str(o['code']),
      summary: Parse.str(o['summary']),
      shadowedItems: Parse.num(o['shadowedItemCount']),
      shadowedTokens: Parse.num(o['shadowedTokenCount']),
      presentedFiles: files,
      actualModel: Parse.str(model['model']),
      usageText: Parse.usageText(usage),
      timingText: Parse.timingText(timing),
      streaming: false
    };
  }

  private static usageText(u: Record<string, Object>): string {
    const out = Parse.num(u['outputTokens']);
    if (out <= 0) {
      return '';
    }
    const inTokens = Parse.num(u['uncachedInputTokens']);
    const cacheRead = Parse.num(u['cacheReadTokens']);
    let total = inTokens + out;
    if (cacheRead > 0) {
      total += cacheRead;
    }
    // 安卓版口径：输入里命中缓存的比例单独给一个百分数，比裸数字好读。
    let cache = '';
    if (cacheRead > 0) {
      const denom = cacheRead + inTokens;
      const pct = denom > 0 ? Math.round((cacheRead * 100) / denom) : 0;
      cache = ` · 缓存命中 ${pct}% · 缓存读 ${Parse.compact(cacheRead)}`;
    }
    return `↑${Parse.compact(inTokens)} ↓${Parse.compact(out)}${cache} · ${Parse.compact(total)}`;
  }

  private static timingText(t: Record<string, Object>): string {
    const runMs = Parse.num(t['runMs']);
    if (runMs <= 0) {
      return '';
    }
    return `${(runMs / 1000).toFixed(1)}s`;
  }

  static compact(n: number): string {
    if (n >= 1000000) {
      return `${(n / 1000000).toFixed(1)}M`;
    }
    if (n >= 1000) {
      return `${(n / 1000).toFixed(1)}k`;
    }
    return n.toString();
  }

  static question(v: Object): QuestionItem {
    const o = Parse.obj(v);
    const options: QuestionOption[] = [];
    const rawOptions = Parse.arr(o['options']);
    for (let i = 0; i < rawOptions.length; i++) {
      const opt = rawOptions[i];
      if (typeof opt === 'string') {
        options.push({ id: opt as string, label: opt as string });
      } else {
        const rec = Parse.obj(opt);
        const id = Parse.str(rec['id']) || Parse.str(rec['value']);
        options.push({ id: id, label: Parse.str(rec['label']) || Parse.str(rec['name']) || id });
      }
    }
    return {
      id: Parse.str(o['id']),
      question: Parse.str(o['question']),
      header: Parse.str(o['header']),
      detail: Parse.str(o['detail']),
      multiSelect: Parse.bool(o['multiSelect']),
      options: options
    };
  }

  static statusInfo(v: Record<string, Object>): StatusInfo {
    const credential = Parse.obj(v['credential']);
    return {
      name: Parse.str(v['name']),
      instanceId: Parse.str(v['instanceId']),
      hostPlatform: Parse.str(v['hostPlatform']),
      relayUrl: Parse.str(v['relayUrl']),
      remoteEnabled: Parse.bool(v['remoteEnabled']),
      credentialExpiresAt: Parse.num(credential['expiresAt']),
      credentialRemainingMs: Parse.num(credential['remainingMs']),
      teamAvailable: Parse.bool(v['teamAvailable'])
    };
  }
}