/**
 * 线路选择与保活：把「手机该拨哪个地址」这件事从 DshClient 里单独拎出来。
 *
 * README 承诺的连接形态有六种：中转 v2 隧道、局域网直连（默认 51887，被占用时宿主
 * 换端口并存盘）、自建穿透直连、IPv6、TCP、点对点。客户端这一版能真跑通的是前四种里
 * 走 HTTP 的那几条，TCP 与 P2P 需要额外的传输实现，这里**明确标记为不可用**而不是
 * 假装成功（候选列表里会以 ok=false + 原因的方式露出来）。
 *
 * 探测用的是 `/api/mobile/v1/health`：它是免鉴权的探活口，因此不需要信封、不需要
 * 设备凭据，适合在「还没确定拨哪条线」的时候打。每个候选独立 4 秒超时，谁先回谁赢。
 *
 * `/connection-info` 是唯一的「地址热更新」来源：宿主换端口、换中转、加 IPv6 之后，
 * 这里拉到的新地址集合与当前候选不同就重新探测一次，并把结果回调出去。
 * 宿主 45 秒一次的心跳（/status）与这里 45 秒一次的 /connection-info 是两条独立的
 * 线，前者管凭据续期，后者管地址，别混。
 */
import { http } from '@kit.NetworkKit';
import { Logger } from '../common/Logger';
import { HostProfile } from '../model/Host';
import { DshClient } from './DshClient';
import { Parse } from '../model/Session';

const TAG = 'ConnectionService';
const P = '/api/mobile/v1';
/** 单个候选的探测超时：够局域网回，也不至于让整体探测拖过一轮心跳。 */
const PROBE_TIMEOUT_MS: number = 4000;
/** 地址热更新轮询间隔（与宿主 /status 的 45 秒心跳同量级）。 */
const POLL_INTERVAL_MS: number = 45000;

/** 一条候选线路的探测结果。 */
export interface RouteCandidate {
  url: string;
  /** lan | direct | relay | ipv6 | tcp | p2p —— 与配对二维码里的 transport 口径一致。 */
  transport: string;
  /** 这条是从哪来的：baseUrls | connection-info | relayUrl | directUrl。 */
  source: string;
  ok: boolean;
  latencyMs: number;
  error: string;
}

/** 一次探测的完整快照。 */
export interface ConnectionSnapshot {
  candidates: RouteCandidate[];
  /** 最快成功的那条；全部失败时是空串。 */
  bestUrl: string;
  updatedAt: number;
  probing: boolean;
}

/** /connection-info 的响应（只取地址相关字段）。 */
interface ConnectionInfo {
  ok?: boolean;
  lanUrls?: string[];
  ipv6Candidates?: string[];
  directUrl?: string;
  tcpUrl?: string;
  relayUrl?: string;
  relayUrls?: string[];
}

/** /health 的响应。 */
interface HealthInfo {
  ok?: boolean;
  name?: string;
  instanceId?: string;
  proto?: number;
}

export class ConnectionService {
  private candidates: RouteCandidate[] = [];
  private best: string = '';
  private updatedAt: number = 0;
  private probing: boolean = false;
  private timer: number = -1;
  private host: HostProfile | undefined = undefined;
  private onChanged: ((snap: ConnectionSnapshot) => void) | undefined = undefined;

  snapshot(): ConnectionSnapshot {
    return {
      candidates: this.candidates,
      bestUrl: this.best,
      updatedAt: this.updatedAt,
      probing: this.probing
    };
  }

  /** 探一条线路：免鉴权的 /health，4 秒超时；中转还要再验一次「隧道通没通」。 */
  private async ping(url: string, transport: string, source: string,
    instanceId: string = ''): Promise<RouteCandidate> {
    const started: number = Date.now();
    const result: RouteCandidate = {
      url: url,
      transport: transport,
      source: source,
      ok: false,
      latencyMs: 0,
      error: ''
    };
    const probe: Promise<string> = (async (): Promise<string> => {
      const resp = await http.createHttp().request(url + P + '/health', {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'application/json', 'Accept-Encoding': 'identity' },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: PROBE_TIMEOUT_MS,
        readTimeout: PROBE_TIMEOUT_MS,
        usingCache: false
      });
      return typeof resp.result === 'string' ? resp.result as string : '';
    })();
    let timer: number = -1;
    const gate: Promise<string> = new Promise<string>((resolve: (v: string) => void,
      reject: (e: Error) => void) => {
      timer = setTimeout(() => {
        reject(new Error('探测超时'));
      }, PROBE_TIMEOUT_MS);
    });
    try {
      const text: string = await Promise.race([probe, gate]);
      result.latencyMs = Date.now() - started;
      const obj: HealthInfo = text.length > 0 ? JSON.parse(text) as HealthInfo : {} as HealthInfo;
      result.ok = obj.ok !== false;
      if (!result.ok) {
        result.error = '宿主返回 ok=false';
      } else if (Parse.str((obj as Record<string, Object>)['service']) === 'dsh-mobile-relay') {
        // 中转的 /health 是中转自己答的：隧道断着它照样回 200。必须再验一次转发。
        await this.verifyRelayRoute(url, instanceId, result, started);
      }
    } catch (err) {
      result.latencyMs = Date.now() - started;
      result.error = err instanceof Error ? err.message : String(err);
    } finally {
      if (timer >= 0) {
        clearTimeout(timer);
      }
    }
    return result;
  }

  /**
   * 按优先级探测全部候选并选出最快的一条。
   *
   * 顺序刻意是「局域网 → 直连 → IPv6 → 中转」：局域网最省电也最快，中转是兜底。
   * 并发打（不是串行），慢的候选不会拖住整轮；每条的耗时都留在 latencyMs 里。
   */
  async probe(host: HostProfile): Promise<ConnectionSnapshot> {
    this.probing = true;
    const list: string[][] = [];
    const add = (url: string, transport: string, source: string): void => {
      const u: string = ConnectionService.trimSlash(url);
      if (u.length === 0) {
        return;
      }
      for (let i = 0; i < list.length; i++) {
        if (list[i][0] === u) {
          return;
        }
      }
      list.push([u, transport, source]);
    };
    const bases: string[] = host.baseUrls;
    for (let i = 0; i < bases.length; i++) {
      add(bases[i], ConnectionService.transportOf(bases[i]), 'baseUrls');
    }
    add(host.directUrl, 'direct', 'directUrl');
    add(host.relayUrl, 'relay', 'relayUrl');

    const tasks: Promise<RouteCandidate>[] = [];
    for (let i = 0; i < list.length; i++) {
      tasks.push(this.ping(list[i][0], list[i][1], list[i][2], host.instanceId));
    }
    const results: RouteCandidate[] = await Promise.all(tasks);
    // tcp / p2p 通道客户端还没实现：如实列出来并写清原因，别让用户以为"没这条线"。
    const declared: string[] = ConnectionService.declaredTransports(host);
    for (let i = 0; i < declared.length; i++) {
      results.push({
        url: declared[i],
        transport: declared[i],
        source: '客户端未实现',
        ok: false,
        latencyMs: 0,
        error: declared[i] === 'tcp' ? 'TCP 通道客户端暂未实现' : '点对点通道客户端暂未实现'
      });
    }
    const bestUrl: string = ConnectionService.pickBest(results);
    this.candidates = results;
    this.best = bestUrl;
    // 探出来的「最快」必须落到宿主地址表上，否则它只是设置页里的一行字：
    // DshClient 仍然从 baseUrls[0] 出发，离了局域网就会一条条超时。
    ConnectionService.promote(host, bestUrl);
    this.updatedAt = Date.now();
    this.probing = false;
    Logger.info(TAG, `探测 ${results.length} 条线路，选中 ${bestUrl.length > 0 ? bestUrl : '（无）'}`);
    return this.snapshot();
  }

  /**
   * 验证「中转是否真的把这台电脑接上了」。
   *
   * 中转发给自己的 /health 由中转回答，隧道断着也照样 200；而一条**不带凭据**的
   * `/status` 只有被转发到那台电脑时才会回 401（宿主自己的 unauthorized）。
   * 所以拿 401 当「路由通」的证据，别的状态码都算这条中转线现在不可用。
   */
  private async verifyRelayRoute(url: string, instanceId: string, result: RouteCandidate,
    started: number): Promise<void> {
    try {
      const resp = await http.createHttp().request(url + P + '/status', {
        method: http.RequestMethod.GET,
        header: {
          'Accept': 'application/json',
          'Accept-Encoding': 'identity',
          'X-Dsh-Instance': instanceId
        },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: PROBE_TIMEOUT_MS,
        readTimeout: PROBE_TIMEOUT_MS,
        usingCache: false
      });
      if (resp.responseCode === 401) {
        result.latencyMs = Date.now() - started;
        return;
      }
      const text: string = typeof resp.result === 'string' ? resp.result as string : '';
      result.ok = false;
      result.error = `中转在线，但电脑那边的隧道没通（HTTP ${resp.responseCode}${text.length > 0 ? '：' + text.slice(0, 60) : ''}）`;
    } catch (err) {
      result.ok = false;
      result.error = '中转在线，但转发到电脑失败：' + (err instanceof Error ? err.message : String(err));
    }
  }

  /**
   * 从候选里挑最快的一条可用线路（都不通返回空串）。
   *
   * 单独抽出来是因为两条路径都要用它：`probe()` 全量探完后，以及 `refreshInfo()` 合并
   * 新地址后 —— 两边算法必须一致，否则「当前最快」的判定会随调用顺序变。
   */
  private static pickBest(list: RouteCandidate[]): string {
    let bestUrl: string = '';
    let bestMs: number = -1;
    for (let i = 0; i < list.length; i++) {
      if (list[i].ok && (bestMs < 0 || list[i].latencyMs < bestMs)) {
        bestMs = list[i].latencyMs;
        bestUrl = list[i].url;
      }
    }
    return bestUrl;
  }

  private static transportOf(url: string): string {
    if (url.indexOf('http://[') >= 0) {
      return 'ipv6';
    }
    if (url.indexOf('https://') < 0 && url.indexOf('http://') < 0) {
      return 'relay';
    }
    return 'lan';
  }

  /** 配对二维码里声明过、但客户端还没实现的通道类型。 */
  private static declaredTransports(host: HostProfile): string[] {
    const out: string[] = [];
    if (host.directUrl.length > 0 && host.directUrl.indexOf('tcp://') === 0) {
      out.push('tcp');
    }
    return out;
  }

  /**
   * 拉 /connection-info，把宿主当时认为可用的地址集合并进来。
   *
   * 走的还是 DshClient（需要信封与设备凭据），所以这里只做「取数据 + 合并候选」，
   * 真正发请求的事留给调用方传进来的 client。
   */
  async refreshInfo(client: DshClient): Promise<ConnectionSnapshot> {
    try {
      const body: Record<string, Object> = await client.get(P + '/connection-info');
      const info: ConnectionInfo = ConnectionService.parseInfo(body);
      const extra: string[][] = [];
      const pushAll = (arr: string[] | undefined, transport: string, source: string): void => {
        if (arr === undefined || arr === null) {
          return;
        }
        for (let i = 0; i < arr.length; i++) {
          const u: string = ConnectionService.trimSlash(arr[i]);
          if (u.length > 0) {
            extra.push([u, transport, source]);
          }
        }
      };
      pushAll(info.lanUrls, 'lan', 'connection-info');
      pushAll(info.ipv6Candidates, 'ipv6', 'connection-info');
      pushAll(info.relayUrls, 'relay', 'connection-info');
      if (info.directUrl !== undefined) {
        pushAll([info.directUrl], 'direct', 'connection-info');
      }
      const known: string[] = [];
      for (let i = 0; i < this.candidates.length; i++) {
        known.push(this.candidates[i].url);
      }
      let added: boolean = false;
      for (let i = 0; i < extra.length; i++) {
        if (known.indexOf(extra[i][0]) < 0) {
          known.push(extra[i][0]);
          added = true;
        }
      }
      if (added) {
        const tasks: Promise<RouteCandidate>[] = [];
        for (let i = 0; i < extra.length; i++) {
          tasks.push(this.ping(extra[i][0], extra[i][1], extra[i][2], client.host.instanceId));
        }
        const fresh: RouteCandidate[] = await Promise.all(tasks);
        for (let i = 0; i < fresh.length; i++) {
          this.candidates.push(fresh[i]);
        }
        // 新线路也要参与择优：否则「当前最快」会一直停在上一轮 probe() 的结论上，
        // 用户看到一条 5ms 的线路排在列表里、而顶上还写着旧的 200ms 地址。
        this.best = ConnectionService.pickBest(this.candidates);
        this.updatedAt = Date.now();
      }
    } catch (err) {
      Logger.warn(TAG, '拉取 connection-info 失败：' + (err instanceof Error ? err.message : String(err)));
    }
    // 不管这一轮有没有发现新地址，都按当前结论把可用线路提到最前：这正是「换了网络之后
    // 自动走中转」的那一步。
    ConnectionService.promote(client.host, this.best);
    return this.snapshot();
  }

  /**
   * 把一条可用线路放到 `host.baseUrls` 的最前面（必要时补进去）。
   *
   * `baseUrls` 就是 DshClient 的出发顺序，所以这一步等于「告诉客户端下次从这儿走」。
   * 只改内存对象，不落盘：下次探测会把顺序重新算一遍。
   */
  private static promote(host: HostProfile | undefined, url: string): void {
    const u: string = ConnectionService.trimSlash(url);
    if (host === undefined || u.length === 0) {
      return;
    }
    const urls: string[] = host.baseUrls;
    const at: number = urls.indexOf(u);
    if (at === 0) {
      return;
    }
    if (at > 0) {
      urls.splice(at, 1);
    }
    urls.unshift(u);
    Logger.info(TAG, `可用线路提到最前 → ${u}`);
  }

  private static parseInfo(body: Record<string, Object>): ConnectionInfo {
    const info: ConnectionInfo = {
      ok: body['ok'] === true,
      lanUrls: ConnectionService.strings(body['lanUrls']),
      ipv6Candidates: ConnectionService.strings(body['ipv6Candidates']),
      relayUrls: ConnectionService.strings(body['relayUrls']),
      directUrl: Parse.str(body['directUrl']),
      tcpUrl: Parse.str(body['tcpUrl']),
      relayUrl: Parse.str(body['relayUrl'])
    };
    return info;
  }

  /**
   * 45 秒一次轮询 /connection-info；地址集合变了就重新探测并回调。
   * 返回停止函数，调用方（设置页）在 aboutToDisappear 里调它。
   */
  startAuto(host: HostProfile, client: DshClient,
    onChanged: (snap: ConnectionSnapshot) => void): () => void {
    this.host = host;
    this.onChanged = onChanged;
    this.stop();
    this.timer = setInterval(() => {
      this.tick(client);
    }, POLL_INTERVAL_MS);
    return (): void => {
      this.stop();
    };
  }

  private tick(client: DshClient): void {
    this.refreshInfo(client).then((snap: ConnectionSnapshot) => {
      if (this.onChanged !== undefined) {
        this.onChanged(snap);
      }
    }).catch((err: Error) => {
      Logger.warn(TAG, '自动刷新线路失败：' + err.message);
    });
  }

  /** 回到前台时补一次（README：回前台与目录重连时要补取最新快照）。 */
  onForeground(client: DshClient): void {
    this.tick(client);
  }

  stop(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  /** 把 unknown 数组读成 string[]（缺字段给空数组）。 */
  private static strings(v: Object | undefined): string[] {
    const out: string[] = [];
    if (v === undefined || v === null || !Array.isArray(v)) {
      return out;
    }
    const raw: Object[] = v as Object[];
    for (let i = 0; i < raw.length; i++) {
      const item: Object = raw[i];
      if (typeof item === 'string') {
        out.push(item as string);
      }
    }
    return out;
  }

  private static trimSlash(url: string): string {
    let u: string = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }
}

export const connectionService: ConnectionService = new ConnectionService();
