import { DshClient, RpcError } from './DshClient';
import {
  Parse, SessionRow, SessionDetail, SessionsPage, MessagesPage, HistoryItem,
  ApprovalCard, QuestionCard, ModelChoice, ModelCatalog, StatusInfo, StepInfo
} from '../model/Session';
import { Logger } from '../common/Logger';

const TAG = 'ApiService';
const P = '/api/mobile/v1';

// 请求体一律用具名 interface（ArkTS 不允许把对象字面量直接塞进 Record<string, Object>）。

/** 消息内容块：文本。 */
interface TextBlock {
  type: string;
  text: string;
}

/** 消息内容块：图片（标准 base64，无前缀）。 */
interface ImageBlock {
  type: string;
  mediaType: string;
  data: string;
}

/** POST /session/send 的请求体。 */
interface SendPayload {
  sessionId: string;
  content: Object[];
  clientMessageId: string;
  /** 排队（queue）或插话（steer）；空串表示普通发送。 */
  mode?: string;
}

/** 只带 sessionId 的通用请求体（置顶 / 取消置顶 / 取消归档）。 */
interface SessionIdBody {
  sessionId: string;
}

/** POST /workspace/archive-session 的请求体。 */
interface ArchiveBody {
  sessionId: string;
  stopActivity?: boolean;
}

/** 只带 sessionId 的请求体（stop）。 */
interface SessionRef {
  sessionId: string;
}

/** 手机自解绑的结果：宿主侧失败时把原因带回界面，别只说一句「失败了」。 */
export interface RevokeResult {
  ok: boolean;
  reason: string;
}

/** 会话搜索的一条命中：宿主只回会话 id 与正文片段。 */
export interface SearchHit {
  sessionId: string;
  snippet: string;
}

/** 已读回执请求体。 */
interface ReadPayload {
  sessionId: string;
  seq: number;
}

/** 重命名请求体。 */
interface RenamePayload {
  sessionId: string;
  title: string;
}

/** 新建会话请求体。 */
interface NewSessionPayload {
  cwd: string;
}

/** 选模型请求体（reasoningEffort 为空时不出现在 JSON 里）。 */
interface SelectModelPayload {
  sessionId: string;
  provider: string;
  model: string;
  reasoningEffort?: string;
}

/** 审批回话请求体（reason 为空时不出现在 JSON 里）。 */
interface ApprovalPayload {
  rpcId: string;
  sessionId: string;
  approvalId: string;
  outcome: string;
  reason?: string;
}

/** 提问回话里的 answers 外层。 */
interface AnswerBody {
  answers: Object[];
}

/** 提问回话请求体。 */
interface QuestionPayload {
  rpcId: string;
  sessionId: string;
  answer: AnswerBody;
}

/**
 * 业务层：把 DshClient 的裸 RPC 包装成类型化的方法。
 *
 * 所有路径都以 /api/mobile/v1 起算，签名用的 path 与这里一致（中转前缀会被宿主剥掉）。
 */
/** 一步的过程详情（`GET /session/step`）。
 *
 * 消息清单里每步只有摘要：工具的参数/输出、思考的全文都不上手机线路（宿主 wire-cut.js 主动砍掉，
 * 理由见插件注释「App 的对话页不看过程」）。用户点开某一步时，由这条路由把**那一步**的正文
 * 单独取回来——这也是安卓版的做法，所以这里的参数是可选的按需请求，不做预取。
 */
export interface StepDetail {
  kind: string;            // tool | think
  name: string;
  state: string;           // running | ok | error | stopped
  argsRaw: string;         // 工具参数原文（JSON 字符串）
  output: string;          // 工具结果正文
  text: string;            // 思考全文（kind=think 时用这个）
  diffs: string;           // 文件改动，已渲染成文本
  truncated: boolean;      // 正文被宿主截到上限
}

export class ApiService {
  private client: DshClient;

  constructor(client: DshClient) {
    this.client = client;
  }

  get raw(): DshClient {
    return this.client;
  }

  // ------------------------------------------------------------ 状态

  /** 宿主状态（30 秒心跳用）。 */
  async status(): Promise<StatusInfo> {
    const body = await this.client.get(P + '/status');
    return Parse.statusInfo(body);
  }

  async connectionInfo(): Promise<Record<string, Object>> {
    return this.client.get(P + '/connection-info');
  }

  /**
   * 手机自解绑：让宿主把这台设备的凭据吊销掉。
   * 与本地「解绑」不同 —— 只在手机本地删记录，电脑端凭据库里还留着一条能用的记录。
   * 失败不抛：解绑流程不该因为断网或宿主侧故障而卡住，把原因回给调用方自行提示。
   *
   * 注：dsh-mobile-plugin 0.5.149 上这条端点会 500（`dropVoiceDeviceStreams is not a function`，
   * 插件 impl.js 从错误的模块里解构了这个函数），属于宿主侧缺陷；等插件修好后这里自动恢复正常。
   */
  async revokeSelf(): Promise<RevokeResult> {
    try {
      await this.client.post(P + '/device-credential/revoke', null);
      return { ok: true, reason: '' };
    } catch (err) {
      const reason: string = err instanceof Error ? err.message : String(err);
      Logger.warn(TAG, `自解绑失败：${reason}`);
      return { ok: false, reason: reason };
    }
  }

  // ------------------------------------------------------------ 会话列表

  /**
   * 会话列表。
   * @param archived true 时只取归档；归档才支持 offset/limit 分页
   */
  async sessions(archived: boolean, offset: number, limit: number): Promise<SessionsPage> {
    let query = '';
    if (archived) {
      query = `?archived=1&offset=${offset}&limit=${limit}`;
    }
    const body = await this.client.get(P + '/sessions', query);
    const items: SessionRow[] = [];
    const raw = Parse.arr(body['items']);
    for (let i = 0; i < raw.length; i++) {
      items.push(Parse.sessionRow(raw[i]));
    }
    return {
      items: items,
      hasMore: Parse.bool(body['hasMore']),
      revision: Parse.str(body['revision'])
    };
  }

  // ------------------------------------------------------------ 会话搜索

  /**
   * 搜会话正文（`GET /session/search?query=`）。
   *
   * 宿主 `session.search` 的代理**只回 sessionId 与命中片段**，标题 / 时间 / 工作区
   * 都要调用方自己用 `sessions()` 拼，所以这里只负责把 items 解析成强类型，
   * 不做二次请求（页面按需先拉列表再配标题）。
   */
  async search(query: string): Promise<SearchHit[]> {
    const body = await this.client.get(P + '/session/search', `?query=${encodeURIComponent(query)}`);
    const out: SearchHit[] = [];
    const raw = Parse.arr(body['items']);
    for (let i = 0; i < raw.length; i++) {
      const o = Parse.obj(raw[i]);
      out.push({
        sessionId: Parse.str(o['sessionId']),
        snippet: Parse.str(o['snippet'])
      });
    }
    return out;
  }

  /** 会话详情。 */
  async session(sessionId: string): Promise<SessionDetail> {
    const body = await this.client.get(P + '/session', `?sessionId=${encodeURIComponent(sessionId)}`);
    const s = Parse.obj(body['session']);
    return {
      sessionId: Parse.str(s['sessionId']),
      cwd: Parse.str(s['cwd']),
      title: Parse.str(s['title']),
      blank: Parse.bool(s['blank']),
      agentPreset: Parse.str(s['agentPreset']),
      lastSeq: Parse.num(s['lastSeq'])
    };
  }

  /** 历史消息：beforeSeq 向上翻页，afterSeq 增量补齐。 */
  async messages(sessionId: string, limit: number, beforeSeq: number, afterSeq: number): Promise<MessagesPage> {
    let query = `?sessionId=${encodeURIComponent(sessionId)}&limit=${limit}`;
    if (beforeSeq > 0) {
      query += `&beforeSeq=${beforeSeq}`;
    } else if (afterSeq > 0) {
      query += `&afterSeq=${afterSeq}`;
    }
    const body = await this.client.get(P + '/session/messages', query);
    const items: HistoryItem[] = [];
    const raw = Parse.arr(body['items']);
    for (let i = 0; i < raw.length; i++) {
      items.push(Parse.historyItem(raw[i]));
    }
    return {
      items: items,
      hasMore: Parse.bool(body['hasMore']),
      lastSeq: Parse.num(body['lastSeq']),
      oldestSeq: Parse.num(body['oldestSeq']),
      resyncRequired: Parse.bool(body['resyncRequired'])
    };
  }

  /**
   * 一步的过程详情：工具的参数/输出/diff，或思考全文。
   *
   * `seq` 是调用那条事件的位置、`resultSeq` 是结果那条；两者宿主都有才答得出来，所以清单里的
   * 位置要原样带过来。还在跑的步骤宿主有直播副本，只带 callId 也能取。
   */
  async step(sessionId: string, kind: string, callId: string, seq: number, resultSeq: number, index: number): Promise<StepDetail> {
    let query = `?sessionId=${encodeURIComponent(sessionId)}&kind=${encodeURIComponent(kind)}`;
    if (callId.length > 0) {
      query += `&callId=${encodeURIComponent(callId)}`;
    }
    if (seq > 0) {
      query += `&seq=${seq}`;
    }
    if (resultSeq > 0) {
      query += `&resultSeq=${resultSeq}`;
    }
    if (index >= 0) {
      query += `&index=${index}`;
    }
    const body = await this.client.get(P + '/session/step', query);
    const o = Parse.obj(body['step']);
    return {
      kind: Parse.str(o['kind']),
      name: Parse.str(o['name']),
      state: Parse.str(o['state']),
      argsRaw: Parse.str(o['argsRaw']),
      output: Parse.str(o['output']),
      text: Parse.str(o['text']),
      diffs: ApiService.diffText(Parse.arr(o['diffs'])),
      truncated: Parse.bool(o['truncated'])
    };
  }

  /**
   * 一整轮的步骤清单：`GET /session/turn-steps`。
   *
   * 消息里只随正文带最近 24 条步骤摘要（`turnProcess.steps`），更早的点开时没有
   * `seq` / `resultSeq`，`/session/step` 会回 400「缺少这一步的位置」。所以先按轮
   * 把这一轮的清单翻回来，按 `callId` 找到那一步的位置，再去取详情。
   *
   * 宿主按游标往前翻，一次最多 200 步；这里只取首页（最新 limit 步）就够点开用。
   */
  async turnSteps(sessionId: string, turn: number, limit: number): Promise<StepInfo[]> {
    const query = `?sessionId=${encodeURIComponent(sessionId)}&turn=${turn}&limit=${limit}`;
    const body = await this.client.get(P + '/session/turn-steps', query);
    const raw: Object[] = Parse.arr(body['steps']);
    const out: StepInfo[] = [];
    for (let i = 0; i < raw.length; i++) {
      out.push(Parse.step(raw[i]));
    }
    return out;
  }

  /** `meta.diffs` 是 `{path, oldText, newText}`：拍平成一段人能读的文本，别把 JSON 摊给用户。 */
  private static diffText(raw: Object[]): string {
    const parts: string[] = [];
    for (let i = 0; i < raw.length; i++) {
      const d = Parse.obj(raw[i]);
      const path = Parse.str(d['path']);
      if (path.length === 0) {
        continue;
      }
      parts.push(`--- ${path}`);
      const oldText = Parse.str(d['oldText']);
      if (oldText.length > 0) {
        parts.push(`- ${oldText}`);
      }
      const newText = Parse.str(d['newText']);
      if (newText.length > 0) {
        parts.push(`+ ${newText}`);
      }
    }
    return parts.join('\n');
  }

  // ------------------------------------------------------------ 发送与轮次

  /** 发一条文本消息（content 块数组是宿主唯一接受的新形状）。 */
  async sendText(sessionId: string, text: string, clientMessageId: string, mode: string = ''): Promise<Record<string, Object>> {
    const block: TextBlock = { type: 'text', text: text };
    const blocks: Object[] = [];
    blocks.push(block);
    const payload: SendPayload = {
      sessionId: sessionId,
      content: blocks,
      clientMessageId: clientMessageId
    };
    if (mode.length > 0) {
      payload.mode = mode;
    }
    return this.client.post(P + '/session/send', payload);
  }

  /** 发一条带图片的消息（标准 base64，无前缀）。 */
  async sendWithImage(sessionId: string, text: string, mediaType: string, base64: string,
    clientMessageId: string): Promise<Record<string, Object>> {
    const blocks: Object[] = [];
    if (text.length > 0) {
      const textBlock: TextBlock = { type: 'text', text: text };
      blocks.push(textBlock);
    }
    const imageBlock: ImageBlock = { type: 'image', mediaType: mediaType, data: base64 };
    blocks.push(imageBlock);
    const payload: SendPayload = {
      sessionId: sessionId,
      content: blocks,
      clientMessageId: clientMessageId
    };
    return this.client.post(P + '/session/send', payload);
  }

  async stop(sessionId: string): Promise<void> {
    const payload: SessionRef = { sessionId: sessionId };
    await this.client.post(P + '/session/stop', payload);
  }

  async markRead(sessionId: string, seq: number): Promise<void> {
    const payload: ReadPayload = { sessionId: sessionId, seq: seq };
    await this.client.post(P + '/session/read', payload);
  }

  async rename(sessionId: string, title: string): Promise<void> {
    const payload: RenamePayload = { sessionId: sessionId, title: title };
    await this.client.post(P + '/session/rename', payload);
  }

  /** 新建会话；cwd 必须是绝对路径（Windows 形如 G:\\repo）。 */
  async newSession(cwd: string): Promise<string> {
    const payload: NewSessionPayload = { cwd: cwd };
    const body = await this.client.post(P + '/session/new', payload);
    return Parse.str(body['sessionId']);
  }

  // ------------------------------------------------------------ 模型

  async models(sessionId: string): Promise<ModelChoice[]> {
    const catalog: ModelCatalog = await this.modelCatalog(sessionId);
    return catalog.choices;
  }

  /**
   * 模型清单 + 当前选中项。
   *
   * `/session/models` 的 `current` 字段内部名宿主不保证（safeModelsValue 透传），
   * 所以 provider/model 逐个用别名兜底；拿不到就让 chip 退回「选择模型」。
   */
  async modelCatalog(sessionId: string): Promise<ModelCatalog> {
    const query = sessionId.length > 0 ? `?sessionId=${encodeURIComponent(sessionId)}` : '';
    const body = await this.client.get(P + '/session/models', query);
    const out: ModelChoice[] = [];
    const groups = Parse.arr(body['groups']);
    for (let i = 0; i < groups.length; i++) {
      const group = Parse.obj(groups[i]);
      const provider = Parse.str(group['id']);
      const groupName = Parse.str(group['name']);
      const models = Parse.arr(group['models']);
      for (let j = 0; j < models.length; j++) {
        const m = Parse.obj(models[j]);
        const efforts: string[] = [];
        const effortNames: string[] = [];
        const rawEfforts = Parse.arr(Parse.at(m, ['reasoning', 'efforts']));
        for (let k = 0; k < rawEfforts.length; k++) {
          const e = Parse.obj(rawEfforts[k]);
          efforts.push(Parse.str(e['id']));
          effortNames.push(Parse.str(e['name']) || Parse.str(e['id']));
        }
        out.push({
          provider: provider,
          providerName: groupName.length > 0 ? groupName : provider,
          model: Parse.str(m['id']),
          name: Parse.str(m['name']) || Parse.str(m['id']),
          efforts: efforts,
          effortNames: effortNames
        });
      }
      if (groupName.length === 0) {
        Logger.debug(TAG, `provider ${provider} 没有名字`);
      }
    }
    const cur = Parse.obj(body['current']);
    const curProvider = Parse.str(cur['provider']) || Parse.str(cur['vendor']);
    const curModel = Parse.str(cur['model']) || Parse.str(cur['id']);
    let curName = '';
    for (let n = 0; n < out.length; n++) {
      if (out[n].provider === curProvider && out[n].model === curModel) {
        curName = out[n].name;
        break;
      }
    }
    return {
      choices: out,
      currentProvider: curProvider,
      currentModel: curModel,
      currentModelName: curModel.length > 0 ? curName : '',
      currentEffort: Parse.str(cur['reasoningEffort']) || Parse.str(cur['effort'])
    };
  }

  async selectModel(sessionId: string, provider: string, model: string,
    reasoningEffort: string): Promise<void> {
    const payload: SelectModelPayload = {
      sessionId: sessionId,
      provider: provider,
      model: model
    };
    if (reasoningEffort.length > 0) {
      payload.reasoningEffort = reasoningEffort;
    }
    await this.client.post(P + '/session/select-model', payload);
  }

  // ------------------------------------------------------------ 人工决策

  /** 审批回话：outcome 只有 allowed-once / rejected 两种。 */
  async respondApproval(card: ApprovalCard, outcome: string, reason: string): Promise<void> {
    const payload: ApprovalPayload = {
      rpcId: card.rpcId,
      sessionId: card.sessionId,
      approvalId: card.approvalId,
      outcome: outcome
    };
    if (reason.length > 0) {
      payload.reason = reason;
    }
    await this.client.post(P + '/approval/respond', payload);
  }

  /** 提问回话：answers 必须与问题一一对应。 */
  async respondQuestion(card: QuestionCard, answers: Object[]): Promise<void> {
    const answer: AnswerBody = { answers: answers };
    const payload: QuestionPayload = {
      rpcId: card.rpcId,
      sessionId: card.sessionId,
      answer: answer
    };
    await this.client.post(P + '/question/respond', payload);
  }

  // ------------------------------------------------------------ 工作区

  async workspaces(): Promise<Record<string, Object>> {
    return this.client.get(P + '/workspaces');
  }

  /** 宿主可用命令表（/ 开头的 slash 命令）。 */
  /** 会话可用的斜杠命令（宿主强制要求 sessionId，缺了直接 400 缺参）。 */
  async commands(sessionId: string): Promise<Record<string, Object>> {
    return this.client.get(P + '/commands', '?sessionId=' + encodeURIComponent(sessionId));
  }

  // ------------------------------------------------------------ 分支

  /** 从某一轮（atSeq）分叉出一个新会话；返回新会话 id。 */
  async fork(sessionId: string, atSeq: number): Promise<string> {
    const payload: ForkBody = { sessionId: sessionId };
    if (atSeq > 0) {
      payload.atSeq = atSeq;
    }
    const raw = await this.client.post(P + '/session/fork', payload);
    return Parse.str(raw['sessionId']);
  }

  // ------------------------------------------------------------ 归档与置顶

  /** 归档会话（移动端唯一的「删除会话」语义）。 */
  async archiveSession(sessionId: string, stopActivity: boolean): Promise<void> {
    const payload: ArchiveBody = { sessionId: sessionId };
    if (stopActivity) {
      payload.stopActivity = true;
    }
    await this.client.post(P + '/workspace/archive-session', payload);
  }

  async unarchiveSession(sessionId: string): Promise<void> {
    const payload: SessionIdBody = { sessionId: sessionId };
    await this.client.post(P + '/workspace/unarchive-session', payload);
  }

  async pinSession(sessionId: string, pinned: boolean): Promise<void> {
    const payload: SessionIdBody = { sessionId: sessionId };
    await this.client.post(P + (pinned ? '/workspace/pin-session' : '/workspace/unpin-session'), payload);
  }
}

/** POST /session/fork 的请求体。 */
interface ForkBody {
  sessionId: string;
  atSeq?: number;
}