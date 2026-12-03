import { Http, RawResponse, StreamTask } from '../net/Http';
import { SseParser, SseEvent } from '../net/SseParser';
import { Protocol, SessionKeys, SignedHeaders } from '../protocol/Protocol';
import { Bytes } from '../protocol/Bytes';
import { Crypto } from '../protocol/Crypto';
import { HostProfile } from '../model/Host';
import { Logger } from '../common/Logger';

const TAG = 'DshClient';
const PREFIX = '/api/mobile/v1';
// 候选地址可能有好几条（局域网 / 直连 / IPv6 / 中转）：只给 3 次的话，离了局域网
// 可能还没轮到中转就把「网络失败」抛给用户了。
const MAX_BASE_SWITCH = 6;
/** 地址连不上后的冷却时长：期间先试别的地址，别每条请求都先在死地址上等一次超时。 */
const BASE_DEAD_MS: number = 60000;

/** 宿主返回的结构化错误（401 未授权、400 e2ee-* 等）。 */
export class RpcError extends Error {
  status: number;
  code: string;
  serverTime: number;
  /**
   * 宿主 `error` 对象的原始 JSON（'' = 这条错误没有结构化字段）。
   *
   * 存在的唯一理由：403 `permission-denied` 的 `required` / `granted` 两个字段是
   * 「这台手机现在被允许做什么」的唯一线索（宿主没有查询当前档位的只读接口），
   * 而 message 里只有一句中文。留着原文，UI 才能说清是缺哪一位、当前有哪些位。
   */
  details: string;

  constructor(message: string, status: number, code: string, serverTime: number, details: string = '') {
    super(message);
    this.name = 'RpcError';
    this.status = status;
    this.code = code;
    this.serverTime = serverTime;
    this.details = details;
  }
}

/** 流式回调：每个解出来的业务帧、连接状态变化、错误。 */
export interface StreamHandlers {
  onEvent: (payload: Record<string, Object>) => void;
  onState: (state: string, detail: string) => void;
  onError: (message: string) => void;
}

/** 一条打开的流：调用方随时可以关。 */
export interface StreamHandle {
  close: () => void;
  closed: boolean;
}

/**
 * 协议 v2 客户端：签名请求、解信封、SSE 解密与断线续传。
 *
 * 一个 HostProfile 一个实例；连接不上主地址会自动换下一个候选地址。
 */
export class DshClient {
  host: HostProfile;
  private keys: SessionKeys;
  private baseIndex: number = 0;
  /** 连不上的地址 → 冷却截止时刻；命中就跳过（全都在冷却时清空重来）。 */
  private deadUntil: Map<string, number> = new Map<string, number>();
  private closed: boolean = false;

  constructor(host: HostProfile) {
    this.host = host;
    this.keys = Protocol.sessionKeys(Bytes.fromB64url(host.deviceKeyB64));
  }

  /**
   * 当前出发地址：取 baseUrls 里游标指向的那条。
   *
   * 这里必须认 baseIndex——之前写死取 baseUrls[0]，switchBase() 只挪了游标，
   * 实际请求一直打在第一条上：离开局域网后每条请求都在死地址上等 30 秒，
   * 表现就是「会话等信息都拉取失败」。
   */
  get baseUrl(): string {
    const urls: string[] = this.host.baseUrls;
    if (urls.length === 0) {
      return this.host.primaryUrl();
    }
    if (this.baseIndex < 0 || this.baseIndex >= urls.length) {
      this.baseIndex = 0;
    }
    return urls[this.baseIndex];
  }

  // ------------------------------------------------------------------ RPC

  /** GET 一个业务端点，返回解出来的明文 JSON 对象。 */
  async get(path: string, query: string = ''): Promise<Record<string, Object>> {
    return this.call('GET', path, query, '');
  }

  /** POST 一个业务端点，body 为对象或已序列化字符串。 */
  async post(path: string, payload: Object | null, query: string = ''): Promise<Record<string, Object>> {
    const body: string = payload === null ? '' : JSON.stringify(payload);
    return this.call('POST', path, query, body);
  }

  /** 带签名与信封的请求主流程：换地址、校时钟、解信封。 */
  async call(method: string, path: string, query: string, bodyText: string): Promise<Record<string, Object>> {
    const signedPath = Protocol.stripPathPrefix(path);
    let skewRetried = false;
    let lastTransient = '';
    let switches = 0;
    while (switches < MAX_BASE_SWITCH) {
      const nonce = Bytes.b64url(Crypto.randomBytes(18));
      const ts = Date.now() + this.host.clockSkewMs;
      const signed: SignedHeaders = Protocol.signRequest(this.keys, this.host.keyId, method, signedPath, query,
        bodyText, ts, nonce);
      const headers = this.headers(signed);
      const base: string = this.baseUrl;
      const url = base + signedPath + query;
      let response: RawResponse;
      try {
        response = await Http.request(url, method, headers, signed.body);
      } catch (err) {
        lastTransient = err instanceof Error ? err.message : String(err);
        Logger.warn(TAG, `网络失败 ${url}：${lastTransient}`);
        this.markDead(base);
        if (this.switchBase()) {
          switches++;
          continue;
        }
        throw new RpcError(`无法连接宿主：${lastTransient}`, 0, 'network', 0);
      }
      // 真正把响应带回来的是 base 这一条：清掉坏记录并提到最前。
      // 不能按 baseIndex 去取——换过地址之后那样会把没验证过的地址顶到最前，
      // 后面每个请求就又开始在死地址上等超时。
      this.markAlive(base);
      if (this.baseIndex !== 0) {
        this.promoteBase(base);
      }
      if (response.status === 401 || response.status === 403) {
        const body = this.readError(method, signedPath, ts, nonce, response.body);
        const code = Protocol.errorCode(body) || 'unauthorized';
        if (code === 'e2ee-required' && !skewRetried) {
          skewRetried = true;
          continue;
        }
        throw new RpcError(Protocol.errorText(body), response.status, code, 0, this.refusal(body));
      }
      if (response.status === 400) {
        const body = this.readError(method, signedPath, ts, nonce, response.body);
        const code = Protocol.errorCode(body);
        const serverTime = Protocol.num(body['serverTime']);
        if (code === 'e2ee-clock-skew' && !skewRetried && serverTime > 0) {
          this.host.clockSkewMs = serverTime - Date.now();
          skewRetried = true;
          Logger.info(TAG, `校时：偏移 ${this.host.clockSkewMs} ms`);
          continue;
        }
        if (code === 'e2ee-replay' && !skewRetried) {
          skewRetried = true;
          continue;
        }
        throw new RpcError(Protocol.errorText(body), 400, code, serverTime, this.refusal(body));
      }
      if (response.status === 502 || response.status === 503 || response.status === 504) {
        // 网关的错误与宿主「业务层 5xx」要分开：宿主有时用 502 回一条业务错误
        // （例：子代理会话走 /session/messages 会得到 session/agent-busy），
        // 这种换地址重试没有意义，得把原文交给调用方。
        const errBody = this.readError(method, signedPath, ts, nonce, response.body);
        const errObject = errBody['error'];
        if (errObject !== undefined && errObject !== null && errObject instanceof Object) {
          throw new RpcError(Protocol.errorText(errBody), response.status, Protocol.errorCode(errBody),
            Protocol.num(errBody['serverTime']), this.refusal(errBody));
        }
        lastTransient = `HTTP ${response.status}`;
        if (this.switchBase()) {
          switches++;
          continue;
        }
        throw new RpcError(`宿主暂时不可用（${response.status}）`, response.status, 'unavailable', 0);
      }
      if (response.status !== 200) {
        const body = this.readError(method, signedPath, ts, nonce, response.body);
        throw new RpcError(Protocol.errorText(body), response.status, `http-${response.status}`, 0, this.refusal(body));
      }
      return this.openPayload(method, signedPath, ts, nonce, response.body);
    }
    throw new RpcError(`连接失败：${lastTransient}`, 0, 'network', 0);
  }

  /** 把 200 响应解成明文对象：信封、列表外层 + env、或已经明文三种。 */
  private openPayload(method: string, path: string, ts: number, nonce: string,
    bodyText: string): Record<string, Object> {
    const outer = this.parsePlain(bodyText);
    if (outer['c'] !== undefined && outer['n'] !== undefined) {
      const plain = Protocol.openResponse(this.keys, method, path, ts, nonce, bodyText);
      const obj = JSON.parse(plain) as Record<string, Object>;
      if (obj['ok'] === false) {
        throw new RpcError(Protocol.errorText(obj), 200, Protocol.errorCode(obj), Protocol.num(obj['serverTime']), this.refusal(obj));
      }
      return obj;
    }
    const env = outer['env'];
    if (env !== undefined && env !== null) {
      const envText = env instanceof Object ? JSON.stringify(env) : Protocol.str(env);
      const plain = Protocol.openResponse(this.keys, method, path, ts, nonce, envText);
      const inner = JSON.parse(plain) as Record<string, Object>;
      inner['revision'] = outer['revision'];
      inner['generatedAt'] = outer['generatedAt'];
      return inner;
    }
    // 没有信封：只接受错误体，正常业务响应必须加密。
    if (outer['ok'] === false) {
      throw new RpcError(Protocol.errorText(outer), 200, Protocol.errorCode(outer), 0, this.refusal(outer));
    }
    return outer;
  }

  /** 宿主 `error` 对象的原始 JSON；没有结构化 error 时给 ''。 */
  private refusal(body: Record<string, Object>): string {
    const raw: Object | undefined = body['error'];
    if (raw === undefined || raw === null || !(raw instanceof Object)) {
      return '';
    }
    return JSON.stringify(raw);
  }

  /**
   * 读错误回包：宿主连 4xx/5xx 也走 v2 信封（实测 400 是 `{v:2,n,c}`），
   * 只按明文解析会得到空对象、界面就只剩一句「请求失败」。这里先解信封再回落明文。
   */
  private readError(method: string, path: string, ts: number, nonce: string,
    bodyText: string): Record<string, Object> {
    const plain = this.parsePlain(bodyText);
    if (plain['c'] === undefined || plain['n'] === undefined) {
      return plain;
    }
    try {
      const opened = Protocol.openResponse(this.keys, method, path, ts, nonce, bodyText);
      return this.parsePlain(opened);
    } catch (err) {
      Logger.warn(TAG, `错误信封解不开：${err instanceof Error ? err.message : String(err)}`);
      return plain;
    }
  }

  private parsePlain(text: string): Record<string, Object> {
    try {
      const parsed = JSON.parse(text) as Record<string, Object>;
      return parsed === null ? {} as Record<string, Object> : parsed;
    } catch (err) {
      Logger.warn(TAG, '响应不是 JSON');
      return {} as Record<string, Object>;
    }
  }

  private headers(signed: SignedHeaders): Record<string, string> {
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'X-Dsh-Proto': '2',
      'X-Dsh-Instance': this.host.instanceId,
      'X-Dsh-Device': this.host.deviceId,
      'X-Dsh-Device-Credential': this.host.token,
      'X-Dsh-Key-Id': signed.keyId,
      'X-Dsh-Ts': signed.ts,
      'X-Dsh-Nonce': signed.nonce,
      'X-Dsh-Sig': signed.sig
    };
  }

  /**
   * 把「这次真正连上的地址」提到 baseUrls 最前面并归零游标。
   *
   * 只改内存里的顺序（host 就是 AppState 里那台宿主的同一个对象），下一次请求直接从
   * 能用那条出发；不落盘是有意的：换回局域网后探测会再把它排回来。
   */
  private promoteBase(used: string): void {
    this.baseIndex = 0;
    this.deadUntil.delete(used);
    const urls: string[] = this.host.baseUrls;
    const at: number = urls.indexOf(used);
    if (at <= 0) {
      return;
    }
    urls.splice(at, 1);
    urls.unshift(used);
    Logger.info(TAG, `把可用地址提到最前 → ${used}`);
  }

  /** 记下这条地址刚失败过，冷却期内先试别的。 */
  private markDead(url: string): void {
    this.deadUntil.set(url, Date.now() + BASE_DEAD_MS);
  }

  private markAlive(url: string): void {
    this.deadUntil.delete(url);
  }

  private isDead(url: string): boolean {
    const until: number | undefined = this.deadUntil.get(url);
    if (until === undefined) {
      return false;
    }
    if (Date.now() >= until) {
      this.deadUntil.delete(url);
      return false;
    }
    return true;
  }

  /** 换到下一条不在冷却里的地址；全都在冷却里就清空冷却按顺序轮。 */
  private switchBase(): boolean {
    const urls: string[] = this.host.baseUrls;
    if (urls.length <= 1) {
      return false;
    }
    for (let step = 1; step <= urls.length; step++) {
      const at: number = (this.baseIndex + step) % urls.length;
      if (!this.isDead(urls[at])) {
        this.baseIndex = at;
        Logger.info(TAG, `切换连接地址 → ${urls[at]}`);
        return true;
      }
    }
    this.deadUntil.clear();
    this.baseIndex = (this.baseIndex + 1) % urls.length;
    Logger.info(TAG, `切换连接地址（都在冷却，清空重来） → ${this.baseUrl}`);
    return true;
  }

  // --------------------------------------------------------------- 流式

  /**
   * 打开会话流。
   *
   * 服务端每帧一条密文，AAD 绑定了本条请求的 ts / nonce 与帧序号（从 1 起），
   * 所以帧序号必须按「本条连接收到的加密帧顺序」自己数；重连时带 Last-Event-ID
   * 让服务端回放，序号从头重新数。
   */
  openSessionStream(sessionId: string, lastSeq: number, handlers: StreamHandlers): StreamHandle {
    const path = PREFIX + '/session/stream';
    const state: StreamState = {
      closed: false,
      task: null,
      seq: 0,
      lastSeq: lastSeq,
      attempt: 0,
      watchdog: -1,
      reconnectTimer: -1
    };
    const handle: StreamHandle = {
      closed: false,
      close: () => {
        state.closed = true;
        handle.closed = true;
        this.clearTimer(state.watchdog);
        state.watchdog = -1;
        this.clearTimer(state.reconnectTimer);
        state.reconnectTimer = -1;
        const running = state.task;
        state.task = null;
        if (running !== null) {
          running.close();
        }
      }
    };
    const reconnect = (immediate: boolean): void => {
      if (state.closed || state.reconnectTimer >= 0) {
        return;
      }
      const running = state.task;
      state.task = null;
      if (running !== null) {
        running.close();
      }
      this.clearTimer(state.watchdog);
      state.watchdog = -1;
      state.attempt += 1;
      if (state.attempt > 6) {
        handlers.onError('会话流已断开，请检查网络后重试');
        return;
      }
      handlers.onState('reconnecting', '');
      const delay = immediate ? 300 : Math.min(1000 + state.attempt * 1500, 8000);
      state.reconnectTimer = setTimeout(() => {
        state.reconnectTimer = -1;
        // 重连要有新的 ts / nonce（服务端按请求绑帧 AAD），seq 也从 1 重数。
        state.ts = Date.now() + this.host.clockSkewMs;
        state.nonce = Bytes.b64url(Crypto.randomBytes(18));
        const rts: number = state.ts;
        const rnonce: string = state.nonce;
        this.connectStream(path, sessionId, rts, rnonce, state, handlers, connect, reconnect);
      }, delay) as number;
    };
    const connect = (): void => {
      if (state.closed) {
        return;
      }
      state.seq = 0;
      state.attempt = 0;
      const nonce = Bytes.b64url(Crypto.randomBytes(18));
      const ts = Date.now() + this.host.clockSkewMs;
      state.ts = ts;
      state.nonce = nonce;
      handlers.onState('connecting', '');
      this.connectStream(path, sessionId, ts, nonce, state, handlers, connect, reconnect);
    };
    connect();
    return handle;
  }

  /** 建一条到 /session/stream 的 SSE 连接（重连时复用同一套状态）。 */
  private connectStream(path: string, sessionId: string, ts: number, nonce: string, state: StreamState,
    handlers: StreamHandlers, onOpen: () => void, reconnect: (immediate: boolean) => void): void {
    if (state.closed) {
      return;
    }
    const resume = state.lastSeq > 0 ? `&lastSeq=${state.lastSeq}` : '';
    const query = `?sessionId=${encodeURIComponent(sessionId)}${resume}`;
    const signed = Protocol.signRequest(this.keys, this.host.keyId, 'GET', path, query, '', ts, nonce);
    const headers = this.headers(signed);
    if (state.lastSeq > 0) {
      headers['Last-Event-ID'] = `${sessionId}:${state.lastSeq}`;
    }
    const parser = new SseParser();
    const base: string = this.baseUrl;
    const url = base + path + query;
    state.seq = 0;
    const armWatchdog = (): void => {
      this.clearTimer(state.watchdog);
      // 心跳 15s 一拍；60s 没有任何字节就判定死链。
      state.watchdog = setTimeout(() => {
        state.watchdog = -1;
        Logger.warn(TAG, '流 60s 无数据，重连');
        reconnect(true);
      }, 60000) as number;
    };
    armWatchdog();
    state.task = Http.stream(url, 'GET', headers, '',
      (chunk: string) => {
        armWatchdog();
        const events = parser.feed(chunk);
        for (let i = 0; i < events.length; i++) {
          this.dispatchEvent(events[i], path, ts, nonce, state, handlers, reconnect);
        }
      },
      () => {
        state.task = null;
        if (!state.closed) {
          // 服务端正常收尾（session/resync-required 之后 TCP 关闭），按需重连拉齐。
          reconnect(false);
        }
      },
      (message: string) => {
        state.task = null;
        if (state.closed) {
          return;
        }
        Logger.warn(TAG, `流错误：${message}`);
        if (message.indexOf('HTTP 401') >= 0) {
          handlers.onError('设备凭据已失效，请重新扫描二维码配对');
          return;
        }
        // 流断多半也是这条地址不通：冷却它、换下一条，重连才有意义。
        this.markDead(base);
        this.switchBase();
        reconnect(false);
      });
  }

  /** 单帧：信封就解密（并推进帧序号），明文就直接用（心跳等）。 */
  private dispatchEvent(event: SseEvent, path: string, ts: number, nonce: string, state: StreamState,
    handlers: StreamHandlers, reconnect: (immediate: boolean) => void): void {
    const id = event.id;
    if (id.length > 0) {
      const colon = id.lastIndexOf(':');
      const seqText = colon >= 0 ? id.substring(colon + 1) : '';
      const parsed = parseInt(seqText, 10);
      if (!isNaN(parsed)) {
        state.lastSeq = Math.max(state.lastSeq, parsed);
      }
    }
    let payload: Record<string, Object>;
    try {
      const wire = JSON.parse(event.data) as Record<string, Object>;
      const c = Protocol.str(wire['c']);
      const n = Protocol.str(wire['n']);
      if (c.length > 0 && n.length > 0) {
        state.seq += 1;
        const aad = `v2|down|sse|${path}|${ts}|${nonce}|${state.seq}`;
        const plain = Protocol.openSse(this.keys, aad, n, c);
        payload = JSON.parse(plain) as Record<string, Object>;
        const z = Protocol.str(wire['z']);
        if (z.length > 0) {
          Logger.warn(TAG, '收到了压缩帧，当前未开启压缩协商');
        }
        state.attempt = 0;
      } else {
        payload = wire;
      }
    } catch (err) {
      // 逐帧 AAD 绑 seq，丢一帧后面全解不开 —— 只能整条重连从 lastSeq 续。
      Logger.warn(TAG, `帧解密失败，重连：${err instanceof Error ? err.message : String(err)}`);
      reconnect(true);
      return;
    }
    handlers.onEvent(payload);
  }

  private clearTimer(id: number): void {
    if (id >= 0) {
      clearTimeout(id);
    }
  }

  // ------------------------------------------------------------- 状态接口

  /** 探活（公开端点，无需签名）。 */
  async health(): Promise<Record<string, Object>> {
    for (let i = 0; i < this.host.baseUrls.length; i++) {
      const url = this.baseUrl + PREFIX + '/health';
      try {
        const response = await Http.request(url, 'GET', { 'Accept': 'application/json' }, '');
        if (response.status === 200) {
          return this.parsePlain(response.body);
        }
        this.switchBase();
      } catch (err) {
        Logger.warn(TAG, `探活失败 ${url}`);
        this.switchBase();
      }
    }
    throw new RpcError('宿主不可达', 0, 'network', 0);
  }
}

/** 一条流的可变状态：跨帧序号、断点与重连计数。 */
interface StreamState {
  closed: boolean;
  task: StreamTask | null;
  seq: number;
  lastSeq: number;
  attempt: number;
  watchdog: number;
  reconnectTimer: number;
  ts?: number;
  nonce?: string;
}
