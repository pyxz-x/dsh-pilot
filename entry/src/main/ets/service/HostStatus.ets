/**
 * 已配对电脑的「拨得通吗」状态。
 *
 * 这三档只回答一个问题：**这台手机现在能不能拨通这台电脑**——
 *   online=true  → 已经有一条线路探通了（url 就是那条，latencyMs 是它的往返耗时）
 *   online=false → 所有候选线路都探不通（url 为空、latencyMs 为 -1）
 *   还没探测过   → 调用方拿不到 HostState（describe(undefined) 显示「未探测」）
 *
 * 它和权限档位（只读 / 可写 / 审批）没有任何关系：权限是「连上之后能做什么」，
 * 这里是「连不连得上」。抽屉里的设备区用它区分「已配对」与「真的在线」。
 *
 * 探测口是免鉴权的 GET {url}/api/mobile/v1/health，3 秒超时，不需要设备凭据、
 * 也不需要信封签名，所以**不能用工程的 net/Http 封装**（那个会加签名）——
 * 直接用 @kit.NetworkKit 的 http。回包 ok !== false 即算在线，空 body 也算通
 * （有的宿主 /health 只回 200）。
 */
import { http } from '@kit.NetworkKit';
import { Logger } from '../common/Logger';
import { HostProfile } from '../model/Host';

const TAG = 'HostStatus';
const HEALTH_PATH = '/api/mobile/v1/health';
/** 单条线路的探测上限：够局域网回包，也不会让整轮探测拖太久。 */
const PROBE_TIMEOUT_MS: number = 3000;

/** 一台已配对电脑的当前状态（只给界面用，不含任何密钥字段）。 */
export interface HostState {
  instanceId: string;
  name: string;
  platform: string;
  /** 探通的那条地址；不通时空串 */
  url: string;
  /** 'lan' | 'direct' | 'ipv6' | 'relay' | 'tcp' | 'none' */
  transport: string;
  /** 探通线路的往返耗时；不通时为 -1 */
  latencyMs: number;
  online: boolean;
  /** 是否当前选中的设备 */
  active: boolean;
}

/** /health 的回包（宽松解析：认不得的字段丢，缺字段不影响判断）。 */
interface HealthBody {
  ok?: boolean;
  service?: string;
  instanceId?: string;
  apiVersion?: string;
}

/** 单条候选线路的探测结果。 */
interface ProbeOutcome {
  url: string;
  ok: boolean;
  latencyMs: number;
}

export class HostStatus {
  /**
   * 并发探所有已配对设备：每台按 baseUrls[] → directUrl → relayUrl 的顺序试，
   * 第一条探通的即为它的 url（同一台内部的顺序必须保留，所以台内串行、台间并发）。
   *
   * 任何一台探测失败都不会影响其它台：probeOne 自己把异常吃掉了，
   * 所以这里的 Promise.all 不会 reject，返回顺序与入参一致。
   */
  static async probeAll(hosts: HostProfile[], activeInstanceId: string): Promise<HostState[]> {
    const tasks: Promise<HostState>[] = [];
    for (let i = 0; i < hosts.length; i++) {
      tasks.push(HostStatus.probeOne(hosts[i], hosts[i].instanceId === activeInstanceId));
    }
    // Promise.all 保序：返回顺序与入参 hosts 一一对应，抽屉可以照序渲染。
    return await Promise.all(tasks);
  }

  /** 人话：'局域网 · 8 ms' / '直连 · 23 ms' / 'IPv6 · 40 ms' / '中转 · 130 ms' / '离线' / '未探测'。 */
  static describe(state: HostState | undefined): string {
    if (state === undefined) {
      return '未探测';
    }
    if (!state.online) {
      return '离线';
    }
    const label: string = HostStatus.transportLabel(state.transport);
    if (state.latencyMs < 0) {
      return label;
    }
    return `${label} · ${state.latencyMs} ms`;
  }

  /**
   * 由 URL 推线路类型：
   *   http://[ 开头        → ipv6
   *   https:// 开头        → relay（中转走的是 https）
   *   其它非 http(s)       → tcp（tcp:// 这类客户端还没实现）
   *   其余（http://host:port）→ lan
   *  空串 → none
   *
   * 注意：本方法**不会**返回 'direct'——直连是「这条是从 host.directUrl 探通的」
   * 这个事实推出来的，只有 probeOne 知道，见下面的判定。
   */
  static transportOf(url: string): string {
    const u: string = url.trim();
    if (u.length === 0) {
      return 'none';
    }
    if (u.indexOf('http://[') === 0) {
      return 'ipv6';
    }
    if (u.indexOf('https://') === 0) {
      return 'relay';
    }
    if (u.indexOf('http://') < 0 && u.indexOf('https://') < 0) {
      return 'tcp';
    }
    return 'lan';
  }

  /** 线路中文名。 */
  static transportLabel(transport: string): string {
    if (transport === 'lan') {
      return '局域网';
    }
    if (transport === 'direct') {
      return '直连';
    }
    if (transport === 'ipv6') {
      return 'IPv6';
    }
    if (transport === 'relay') {
      return '中转';
    }
    if (transport === 'tcp') {
      return 'TCP（未实现）';
    }
    return '无';
  }

  // ------------------------------------------------------------ 内部实现

  /** 探一台设备：按 baseUrls → directUrl → relayUrl 顺序，第一条通的胜出。 */
  private static async probeOne(host: HostProfile, active: boolean): Promise<HostState> {
    // 候选地址：去重、按优先级；baseUrls 的原始集合另存一份，用来判定「direct」。
    const candidates: string[] = [];
    const baseUrls: string[] = [];
    const push = (list: string[], raw: string): void => {
      const t: string = HostStatus.trimSlash(raw);
      if (t.length > 0 && !list.includes(t)) {
        list.push(t);
      }
    };
    for (let i = 0; i < host.baseUrls.length; i++) {
      push(baseUrls, host.baseUrls[i]);
      push(candidates, host.baseUrls[i]);
    }
    push(candidates, host.directUrl);
    push(candidates, host.relayUrl);
    // 判定「直连」用：只有从 host.directUrl 探通的那条才叫直连。
    const direct: string = HostStatus.trimSlash(host.directUrl);

    const state: HostState = {
      instanceId: host.instanceId,
      name: host.name,
      platform: host.hostPlatform,
      url: '',
      transport: 'none',
      latencyMs: -1,
      online: false,
      active: active
    };

    for (let i = 0; i < candidates.length; i++) {
      const outcome: ProbeOutcome = await HostStatus.ping(candidates[i]);
      if (!outcome.ok) {
        continue;
      }
      state.url = candidates[i];
      state.transport = HostStatus.transportOf(candidates[i]);
      // 直连 = 「这条是从 host.directUrl 探通的」：既不在 baseUrls 里，也不是没实现的 tcp。
      // 只升级 lan（普通 http://host:port）这一档：ipv6 / relay 的标签比「直连」更具体，
      // 不能被覆盖掉（一条 http://[...] 的 directUrl 仍然显示 IPv6，中转线路仍然显示中转）。
      if (state.transport === 'lan' && direct.length > 0 && candidates[i] === direct
        && !baseUrls.includes(candidates[i])) {
        state.transport = 'direct';
      }
      state.latencyMs = outcome.latencyMs;
      state.online = true;
      // 抽屉一打开就探测，探通的那条顺手提到 baseUrls 最前：等于给整个 App 定好出发地址。
      // 不做这一步的话，「离了局域网要等每条请求超时再换到中转」会一直存在。
      HostStatus.promote(host, candidates[i]);
      return state;
    }
    return state;
  }

  /** 把一条可用地址放到 baseUrls 最前（只改内存顺序，DshClient 下次就从这儿出发）。 */
  private static promote(host: HostProfile, url: string): void {
    const u: string = HostStatus.trimSlash(url);
    if (u.length === 0) {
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
  }

  /** 打一条候选地址：3 秒超时，任何异常都吞掉并返回 ok=false。 */
  private static async ping(url: string): Promise<ProbeOutcome> {
    const started: number = Date.now();
    const outcome: ProbeOutcome = { url: url, ok: false, latencyMs: -1 };
    const req: http.HttpRequest = http.createHttp();
    const probe: Promise<string> = (async (): Promise<string> => {
      const resp = await req.request(url + HEALTH_PATH, {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'application/json', 'Accept-Encoding': 'identity' },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: PROBE_TIMEOUT_MS,
        readTimeout: PROBE_TIMEOUT_MS,
        usingCache: false
      });
      return typeof resp.result === 'string' ? resp.result as string : '';
    })();
    // 双保险：http 自己的 connect/read 超时之外再压一层闸，避免个别平台卡住整轮探测。
    let timer: number = -1;
    const gate: Promise<string> = new Promise<string>((resolve: (v: string) => void,
      reject: (e: Error) => void) => {
      timer = setTimeout(() => {
        reject(new Error('探测超时'));
      }, PROBE_TIMEOUT_MS);
    });
    try {
      const text: string = await Promise.race([probe, gate]);
      outcome.latencyMs = Date.now() - started;
      outcome.ok = HostStatus.bodyOk(text);
    } catch (err) {
      outcome.ok = false;
      outcome.latencyMs = -1;
      Logger.warn(TAG, `探测 ${url} 失败：${err instanceof Error ? err.message : String(err)}`);
    } finally {
      if (timer >= 0) {
        clearTimeout(timer);
      }
      req.destroy();
    }
    return outcome;
  }

  /** 回包判定：空 body 也算通；能解析出 ok=false 才算不通；解析不动的按「有回包」算通。 */
  private static bodyOk(text: string): boolean {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      return true;
    }
    try {
      const body = JSON.parse(trimmed) as HealthBody;
      return body.ok !== false;
    } catch (err) {
      Logger.warn(TAG, `health 回包不是 JSON，按在线处理：${err instanceof Error ? err.message : String(err)}`);
      return true;
    }
  }

  /** 去掉末尾斜杠（HostProfile.trimSlash 是私有的，这里自己来一份）。 */
  private static trimSlash(s: string): string {
    let t: string = s.trim();
    while (t.length > 1 && t.endsWith('/')) {
      t = t.substring(0, t.length - 1);
    }
    return t;
  }
}
