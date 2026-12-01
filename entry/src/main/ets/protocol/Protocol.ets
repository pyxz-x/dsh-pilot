import { Bytes } from './Bytes';
import { Crypto } from './Crypto';

/**
 * DSH 移动端协议 v2（加密信封 + 设备密钥 + HMAC 签名）。
 * 规则来源：docs/mobile-api-contract.md。
 */

export interface PairRoute {
  url: string;
  name?: string;
  transport?: string;
}

/** 二维码里 dshpair://v1?data=<json> 的载荷 */
export interface PairQr {
  type: string;
  version: number;
  name: string;
  instanceId: string;
  code: string;
  proto: number;
  ticket: string;
  relayUrl?: string;
  relayUrls?: string[];
  lanUrls?: string[];
  directUrl?: string;
  tcpUrl?: string;
  ipv6Candidates?: string[];
  routes?: PairRoute[];
}

/** 配对成功后要落盘的凭据 */
export interface PairResult {
  instanceId: string;
  token: string;
  cookie: string;
  deviceId: string;
  deviceCredential: string;
  credentialExpiresAt: number;
  serverTime: number;
  hostPlatform: string;
  lanUrls: string[];
  ipv6Candidates: string[];
  proto: number;
  /** 实际配对成功的候选地址（业务请求的默认入口） */
  baseUrl: string;
}

export interface SessionKeys {
  up: Uint8Array;
  down: Uint8Array;
  sig: Uint8Array;
}

interface PairRequestPlain {
  deviceKey: string;
  keyId: string;
  device: PairDeviceInfo;
}

interface PairDeviceInfo {
  name: string;
  platform: string;
}

interface PairRequestBody {
  instanceId: string;
  sealed: string;
}

export interface SignedHeaders {
  keyId: string;
  ts: string;
  nonce: string;
  sig: string;
  body: string;
  sha256Hex: string;
}

const PAIR_AAD_PREFIX: string = 'pair|v2|';
const PROTO_INFO_PAIR: string = 'dsh-pair-v2';
const PROTO_INFO_UP: string = 'dsh-v2|up';
const PROTO_INFO_DOWN: string = 'dsh-v2|down';
const PROTO_INFO_SIG: string = 'dsh-v2|sig';

export class Protocol {
  /** 解析扫码得到的 dshpair://v1?data=... 或裸 JSON */
  static parseQr(raw: string): PairQr {
    const text: string = raw.trim();
    let json: string = '';
    const marker: number = text.indexOf('data=');
    if (text.startsWith('dshpair://') && marker >= 0) {
      json = decodeURIComponent(text.substring(marker + 5));
    } else if (text.startsWith('{')) {
      json = text;
    } else {
      throw new Error('不是 DSH 配对二维码');
    }
    const obj: Record<string, Object> = JSON.parse(json) as Record<string, Object>;
    if (Protocol.str(obj['type']) !== 'dsh-pair') {
      throw new Error('不是 DSH 配对二维码');
    }
    const qr: PairQr = {
      type: Protocol.str(obj['type']),
      version: Protocol.num(obj['version']),
      name: Protocol.str(obj['name']),
      instanceId: Protocol.str(obj['instanceId']),
      code: Protocol.str(obj['code']),
      proto: Protocol.num(obj['proto']),
      ticket: Protocol.str(obj['ticket']),
      relayUrl: Protocol.optStr(obj['relayUrl']),
      relayUrls: Protocol.strArray(obj['relayUrls']),
      lanUrls: Protocol.strArray(obj['lanUrls']),
      directUrl: Protocol.optStr(obj['directUrl']),
      tcpUrl: Protocol.optStr(obj['tcpUrl']),
      ipv6Candidates: Protocol.strArray(obj['ipv6Candidates']),
      routes: Protocol.routes(obj['routes'])
    };
    if (qr.instanceId.length === 0) {
      throw new Error('二维码缺少 instanceId');
    }
    return qr;
  }

  /** 扫码后可用于发配对请求的候选基地址（去重、保序） */
  static pairCandidates(qr: PairQr): string[] {
    const out: string[] = [];
    const push = (u?: string): void => {
      if (u === undefined) {
        return;
      }
      const t: string = Protocol.trimSlash(u.trim());
      if (t.length > 0 && !out.includes(t)) {
        out.push(t);
      }
    };
    if (qr.lanUrls !== undefined) {
      qr.lanUrls.forEach((u: string) => push(u));
    }
    push(qr.directUrl);
    push(qr.relayUrl);
    if (qr.relayUrls !== undefined) {
      qr.relayUrls.forEach((u: string) => push(u));
    }
    if (qr.ipv6Candidates !== undefined) {
      qr.ipv6Candidates.forEach((u: string) => push(u));
    }
    if (qr.routes !== undefined) {
      qr.routes.forEach((r: PairRoute) => {
        if (r.transport === undefined || r.transport === 'http') {
          push(r.url);
        }
      });
    }
    return out;
  }

  /** pairKey = HKDF-SHA256(ticket, salt=instanceId, info="dsh-pair-v2", 32) */
  static pairKey(ticketB64Url: string, instanceId: string): Uint8Array {
    const ticket: Uint8Array = Bytes.fromB64url(ticketB64Url);
    return Crypto.hkdf(ticket, Bytes.utf8(instanceId), Bytes.utf8(PROTO_INFO_PAIR), 32);
  }

  /** 生成配对请求（明文 + 加密封装后的完整 HTTP body JSON） */
  static buildPairBody(qr: PairQr, deviceKey: Uint8Array, keyId: string, deviceName: string): string {
    const plain: PairRequestPlain = {
      deviceKey: Bytes.b64url(deviceKey),
      keyId: keyId,
      device: { name: deviceName, platform: 'harmonyos' }
    };
    const aad: string = PAIR_AAD_PREFIX + qr.instanceId;
    const pairKey: Uint8Array = Protocol.pairKey(qr.ticket, qr.instanceId);
    const sealed: string = Bytes.b64(
      Crypto.seal(pairKey, Bytes.utf8(JSON.stringify(plain)), Bytes.utf8(aad))
    );
    const body: PairRequestBody = { instanceId: qr.instanceId, sealed: sealed };
    return JSON.stringify(body);
  }

  /** 解配对回包；认证失败直接抛错，绝不回退明文 */
  static openPairResponse(responseJson: string, pairKey: Uint8Array, qr: PairQr, baseUrl: string): PairResult {
    const outer: Record<string, Object> = JSON.parse(responseJson) as Record<string, Object>;
    if (outer['ok'] !== true) {
      throw new Error(Protocol.errorText(outer));
    }
    const sealedText: string = Protocol.str(outer['sealed']);
    if (sealedText.length === 0) {
      throw new Error('配对回包缺少密文');
    }
    const aad: string = PAIR_AAD_PREFIX + qr.instanceId;
    const plain: Uint8Array = Crypto.open(pairKey, Bytes.fromB64(sealedText), Bytes.utf8(aad));
    const inner: Record<string, Object> = JSON.parse(Bytes.str(plain)) as Record<string, Object>;
    if (inner['ok'] !== true) {
      throw new Error(Protocol.errorText(inner));
    }
    const token: string = Protocol.str(inner['token']);
    if (token.length === 0) {
      throw new Error('配对回包缺少 token');
    }
    return {
      instanceId: Protocol.str(inner['instanceId']) || qr.instanceId,
      token: token,
      cookie: Protocol.str(inner['cookie']),
      deviceId: Protocol.str(inner['deviceId']),
      deviceCredential: Protocol.str(inner['deviceCredential']) || token,
      credentialExpiresAt: Protocol.num(inner['credentialExpiresAt']),
      serverTime: Protocol.num(inner['serverTime']),
      hostPlatform: Protocol.str(inner['hostPlatform']),
      lanUrls: Protocol.strArray(inner['lanUrls']),
      ipv6Candidates: Protocol.strArray(inner['ipv6Candidates']),
      proto: Protocol.num(inner['proto']),
      baseUrl: baseUrl
    };
  }

  /** 会话三把密钥：up/down/sig，均 HKDF-SHA256(deviceKey, salt 空, 对应 info) */
  static sessionKeys(deviceKey: Uint8Array): SessionKeys {
    const empty: Uint8Array = new Uint8Array(0);
    return {
      up: Crypto.hkdf(deviceKey, empty, Bytes.utf8(PROTO_INFO_UP), 32),
      down: Crypto.hkdf(deviceKey, empty, Bytes.utf8(PROTO_INFO_DOWN), 32),
      sig: Crypto.hkdf(deviceKey, empty, Bytes.utf8(PROTO_INFO_SIG), 32)
    };
  }

  /**
   * 构造一条加密请求的签名与信封体。
   * canonical = "v2\n" METHOD "\n" PATH "\n" QUERY "\n" TS "\n" NONCE "\n" hex(sha256(body))
   */
  static signRequest(keys: SessionKeys, keyId: string, method: string, path: string, query: string,
    plainBody: string, ts: number, nonce: string): SignedHeaders {
    // 注意：canonical 里哈希的对象是「最终发出去的请求体字符串」，不是明文。
    // 明文先被封装成 {"v":2,"c":base64(nonce||密文||tag)}，签名必须与信封体对齐
    // （已用 docs/e2ee-vectors.json 的签名向量逐字节复核）。
    let body: string = '';
    if (plainBody.length > 0) {
      const sealed: Uint8Array = Crypto.seal(keys.up, Bytes.utf8(plainBody), Bytes.utf8('v2|up|' + method + '|' + path));
      body = JSON.stringify({ v: 2, c: Bytes.b64(sealed) } as RequestEnvelope);
    }
    const bodyBytes: Uint8Array = Bytes.utf8(body);
    const canonical: string = 'v2\n' + method + '\n' + path + '\n' + query + '\n' + ts.toString() + '\n' +
      nonce + '\n' + Bytes.hex(Crypto.sha256(bodyBytes));
    const sig: string = Bytes.b64url(Crypto.hmacSha256(keys.sig, Bytes.utf8(canonical)));
    return { keyId: keyId, ts: ts.toString(), nonce: nonce, sig: sig, body: body, sha256Hex: Bytes.hex(Crypto.sha256(bodyBytes)) };
  }

  /** 解响应信封 */
  static openResponse(keys: SessionKeys, method: string, path: string, requestTs: number, requestNonce: string,
    envelopeJson: string): string {
    const obj: Record<string, Object> = JSON.parse(envelopeJson) as Record<string, Object>;
    const c: string = Protocol.str(obj['c']);
    const n: string = Protocol.str(obj['n']);
    if (c.length === 0 || n.length === 0) {
      throw new Error('响应不是合法信封');
    }
    const aad: string = 'v2|down|' + method + '|' + path + '|' + requestTs.toString() + '|' + requestNonce;
    const plain: Uint8Array = Crypto.openWithNonce(keys.down, Bytes.fromB64url(n), Bytes.fromB64(c), Bytes.utf8(aad));
    return Bytes.str(plain);
  }

  /** SSE 解密：data 事件里每条 {"v":2,"n":..,"c":..} 的 AAD 见契约 §5.4（由 Client 传入） */
  static openSse(keys: SessionKeys, aad: string, n: string, c: string): string {
    const plain: Uint8Array = Crypto.openWithNonce(keys.down, Bytes.fromB64url(n), Bytes.fromB64(c), Bytes.utf8(aad));
    return Bytes.str(plain);
  }

  /**
   * 错误码：宿主有两种错误体 —— 协议层是扁平的 `{ok:false, code, error}`，
   * 业务层是嵌套的 `{ok:false, error:{code, message, details}}`，两种都要认。
   */
  static errorCode(obj: Record<string, Object>): string {
    const flat: string = Protocol.str(obj['code']);
    if (flat.length > 0) {
      return flat;
    }
    const err: Object | undefined = obj['error'];
    if (err !== undefined && err !== null && err instanceof Object) {
      return Protocol.str((err as Record<string, Object>)['code']);
    }
    return '';
  }

  static errorText(obj: Record<string, Object>): string {
    const raw: Object | undefined = obj['error'];
    if (raw !== undefined && raw !== null && raw instanceof Object) {
      const err: Record<string, Object> = raw as Record<string, Object>;
      const message: string = Protocol.str(err['message']);
      if (message.length > 0) {
        return message;
      }
      const nested: string = Protocol.str(err['code']);
      if (nested.length > 0) {
        return nested;
      }
    }
    const text: string = Protocol.str(obj['error']);
    if (text.length > 0) {
      return text;
    }
    const code: string = Protocol.str(obj['code']);
    if (code.length > 0) {
      return code;
    }
    return '请求失败';
  }

  static stripPathPrefix(p: string): string {
    // 业务路径一律从 /api/mobile/v1/ 起算，中转会剥掉部署前缀
    const i: number = p.indexOf('/api/mobile/v1/');
    return i >= 0 ? p.substring(i) : p;
  }

  private static trimSlash(s: string): string {
    let t: string = s;
    while (t.length > 1 && t.endsWith('/')) {
      t = t.substring(0, t.length - 1);
    }
    return t;
  }

  static str(o?: Object): string {
    return typeof o === 'string' ? o as string : '';
  }

  static optStr(o?: Object): string | undefined {
    return typeof o === 'string' ? o as string : undefined;
  }

  static num(o?: Object): number {
    return typeof o === 'number' ? o as number : 0;
  }

  static strArray(o?: Object): string[] {
    const out: string[] = [];
    if (Array.isArray(o)) {
      (o as Object[]).forEach((v: Object) => {
        if (typeof v === 'string') {
          out.push(v as string);
        }
      });
    }
    return out;
  }

  private static routes(o?: Object): PairRoute[] {
    const out: PairRoute[] = [];
    if (Array.isArray(o)) {
      (o as Object[]).forEach((v: Object) => {
        const row: Record<string, Object> = v as Record<string, Object>;
        const url: string = Protocol.str(row['url']);
        if (url.length > 0) {
          out.push({ url: url, name: Protocol.optStr(row['name']), transport: Protocol.optStr(row['transport']) });
        }
      });
    }
    return out;
  }
}

interface RequestEnvelope {
  v: number;
  c: string;
}