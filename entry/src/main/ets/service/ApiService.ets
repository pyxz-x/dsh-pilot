import { DshClient, RpcError } from './DshClient';
import {
  Parse, SessionRow, SessionDetail, SessionsPage, MessagesPage, HistoryItem,
  ApprovalCard, QuestionCard, ModelChoice, StatusInfo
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
}

/** 只带 sessionId 的请求体（stop）。 */
interface SessionRef {
  sessionId: string;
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

  // ------------------------------------------------------------ 发送与轮次

  /** 发一条文本消息（content 块数组是宿主唯一接受的新形状）。 */
  async sendText(sessionId: string, text: string, clientMessageId: string): Promise<Record<string, Object>> {
    const block: TextBlock = { type: 'text', text: text };
    const blocks: Object[] = [];
    blocks.push(block);
    const payload: SendPayload = {
      sessionId: sessionId,
      content: blocks,
      clientMessageId: clientMessageId
    };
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
    return out;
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
}