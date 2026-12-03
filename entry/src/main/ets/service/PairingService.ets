import { Http, RawResponse } from '../net/Http';
import { Protocol, PairQr, PairResult, PairRoute } from '../protocol/Protocol';
import { Bytes } from '../protocol/Bytes';
import { Crypto } from '../protocol/Crypto';
import { HostProfile } from '../model/Host';
import { Logger } from '../common/Logger';

const TAG = 'PairingService';

/** 一条待尝试的配对入口：局域网、直连、中转，按“离得近”排序。 */
export interface PairAttempt {
  baseUrl: string;
  name: string;
  transport: string;
}

export class PairingService {
  /** 生成设备主密钥：32 字节随机数，wire 上是 43 字符 base64url。 */
  static makeDeviceKey(): string {
    return Bytes.b64url(Crypto.randomBytes(32));
  }

  /** keyId = sha256(deviceKey) 前 8 字节的小写 hex（16 字符），与宿主 KEY_ID_RE 对齐。 */
  static deviceKeyId(deviceKeyB64: string): string {
    return Bytes.hex(Crypto.sha256(Bytes.fromB64url(deviceKeyB64)).slice(0, 8));
  }

  /** 把二维码里的路由摊平成待尝试列表，局域网优先。 */
  static attempts(qr: PairQr): PairAttempt[] {
    const urls = Protocol.pairCandidates(qr);
    const out: PairAttempt[] = [];
    const seen = new Set<string>();
    for (let i = 0; i < urls.length; i++) {
      const url = urls[i];
      if (!url || seen.has(url)) {
        continue;
      }
      seen.add(url);
      out.push({ baseUrl: url, name: PairingService.labelFor(qr, url), transport: PairingService.transportOf(url) });
    }
    return out;
  }

  /** 这是局域网地址吗（局域网配对走 /__lan_pair，那条路只认票据密文）。 */
  static isLan(url: string): boolean {
    return /\/\/(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|\[::1\]|\[f[cd])/i.test(url);
  }

  /**
   * 完整配对：解析二维码 → 逐个入口尝试 → 解回包 → 生成可持久化的 HostProfile。
   *
   * 任何一个入口成功就返回；全部失败时抛出带每次尝试原因的聚合错误。
   */
  static async pair(rawQr: string, deviceName: string,
    onProgress?: (message: string) => void): Promise<HostProfile> {
    const qr = Protocol.parseQr(rawQr);
    const deviceKeyB64 = PairingService.makeDeviceKey();
    const keyId = PairingService.deviceKeyId(deviceKeyB64);
    const attempts = PairingService.attempts(qr);
    if (attempts.length === 0) {
      throw new Error('二维码里没有可用的连接地址');
    }
    let lastError = '';
    for (let i = 0; i < attempts.length; i++) {
      const attempt = attempts[i];
      const text = `正在连接 ${attempt.name}（${i + 1}/${attempts.length}）`;
      Logger.info(TAG, text);
      if (onProgress) {
        onProgress(text);
      }
      try {
        const result = await PairingService.pairAt(attempt.baseUrl, qr, deviceKeyB64, keyId, deviceName);
        const host = HostProfile.fromPair(qr, result, deviceKeyB64, keyId, qr.name || attempt.name);
        Logger.info(TAG, `配对成功 instance=${host.instanceId} 入口=${attempt.baseUrl}`);
        return host;
      } catch (err) {
        const reason = err instanceof Error ? err.message : String(err);
        Logger.warn(TAG, `${attempt.baseUrl} 配对失败：${reason}`);
        lastError = reason;
        // 票据错误 / 版本不匹配属于确定性失败，换地址也没用，直接冒泡。
        if (reason.startsWith('FATAL:')) {
          throw new Error(reason.substring(6));
        }
      }
    }
    throw new Error(lastError.length > 0 ? lastError : '所有连接地址都不可达');
  }

  /** 针对单个入口做一次配对握手。 */
  private static async pairAt(baseUrl: string, qr: PairQr, deviceKeyB64: string, keyId: string,
    deviceName: string): Promise<PairResult> {
    const pairKey: Uint8Array = Protocol.pairKey(qr.ticket, qr.instanceId);
    const body: string = Protocol.buildPairBody(qr, Bytes.fromB64url(deviceKeyB64), keyId, deviceName);
    const paths = PairingService.isLan(baseUrl)
      ? ['/__lan_pair', '/api/mobile/v1/pair']
      : ['/api/mobile/v1/pair', '/__lan_pair'];
    let transient = '';
    for (let i = 0; i < paths.length; i++) {
      const url = PairingService.join(baseUrl, paths[i]);
      let response: RawResponse;
      try {
        // X-Dsh-Instance 必须带：中转上同时有多台宿主在线时，中转靠它决定把这次握手转给谁；
        // 不带的话实测直接 503「this relay has more than one host online」。
        response = await Http.request(url, 'POST',
          {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'X-Dsh-Proto': '2',
            'X-Dsh-Instance': qr.instanceId
          }, body);
      } catch (err) {
        transient = `网络不可达：${err instanceof Error ? err.message : String(err)}`;
        continue;
      }
      if (response.status === 200) {
        return Protocol.openPairResponse(response.body, pairKey, qr, baseUrl);
      }
      if (response.status === 404 || response.status === 405) {
        // 这个入口没有配对路由（比如旧版中转），换下一个路径/入口。
        transient = `HTTP ${response.status}`;
        continue;
      }
      const text: string = PairingService.errorText(response.body);
      if (response.status === 401) {
        throw new Error('FATAL:二维码已失效或已被使用，请在电脑端重新生成');
      }
      if (response.status === 400 && (text.indexOf('legacy-pairing-retired') >= 0)) {
        throw new Error('FATAL:宿主已停用配对码配对，请扫描新版二维码');
      }
      if (response.status === 429) {
        throw new Error('FATAL:配对尝试过于频繁，请稍后再试');
      }
      transient = `HTTP ${response.status} ${text}`;
    }
    throw new Error(transient.length > 0 ? transient : '配对失败');
  }

  private static labelFor(qr: PairQr, url: string): string {
    if (PairingService.isLan(url)) {
      return '局域网直连';
    }
    if (qr.relayUrl && url.indexOf(qr.relayUrl) === 0) {
      return '中转服务器';
    }
    return '直连';
  }

  private static transportOf(url: string): string {
    return url.startsWith('https://') ? 'relay' : 'lan';
  }

  private static join(baseUrl: string, path: string): string {
    let base = baseUrl;
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base + path;
  }

  /**
   * 把宿主错误响应体（文本）转成错误文案：Protocol.errorText 只接受已解析对象，
   * 所以这里先 JSON.parse；不是 JSON（网关页、空 body）时按空对象处理。
   */
  private static errorText(bodyText: string): string {
    let obj: Record<string, Object> = {} as Record<string, Object>;
    try {
      const parsed = JSON.parse(bodyText) as Record<string, Object>;
      if (parsed !== null) {
        obj = parsed;
      }
    } catch (e) {
      // 非 JSON 错误体：保持空对象，下面返回通用文案
    }
    return Protocol.errorText(obj);
  }
}