import { PairResult, PairQr } from '../protocol/Protocol';

/** HostProfile 落盘时的 JSON 形状（preferences 里 JSON.stringify 用）。 */
export interface HostJson {
  instanceId: string;
  name: string;
  token: string;
  deviceId: string;
  deviceKeyB64: string;
  keyId: string;
  proto: number;
  baseUrls: string[];
  relayUrl: string;
  directUrl: string;
  hostPlatform: string;
  credentialExpiresAt: number;
  clockSkewMs: number;
  pairedAt: number;
}

/**
 * 一台已配对宿主。字段大多来自配对回包，key 材料随设备凭据一起落盘（等同密码）。
 */
export class HostProfile {
  instanceId: string = '';
  name: string = '';
  token: string = '';
  deviceId: string = '';
  deviceKeyB64: string = '';
  keyId: string = '';
  proto: number = 2;
  /** 业务请求候选（按优先级） */
  baseUrls: string[] = [];
  relayUrl: string = '';
  directUrl: string = '';
  hostPlatform: string = '';
  credentialExpiresAt: number = 0;
  /** 与宿主时钟的差值：本地时间 + skew = 宿主时间 */
  clockSkewMs: number = 0;
  pairedAt: number = 0;

  static fromPair(qr: PairQr, result: PairResult, deviceKeyB64: string, keyId: string, name: string): HostProfile {
    const host: HostProfile = new HostProfile();
    host.instanceId = result.instanceId;
    host.name = name.length > 0 ? name : qr.name;
    host.token = result.token;
    host.deviceId = result.deviceId;
    host.deviceKeyB64 = deviceKeyB64;
    host.keyId = keyId;
    host.proto = result.proto > 0 ? result.proto : 2;
    host.hostPlatform = result.hostPlatform;
    host.credentialExpiresAt = result.credentialExpiresAt;
    host.clockSkewMs = result.serverTime > 0 ? result.serverTime - Date.now() : 0;
    host.pairedAt = Date.now();
    const urls: string[] = [];
    const push = (u: string): void => {
      const t: string = HostProfile.trimSlash(u);
      if (t.length > 0 && !urls.includes(t)) {
        urls.push(t);
      }
    };
    push(result.baseUrl);
    result.lanUrls.forEach((u: string) => push(u));
    push(qr.directUrl ?? '');
    push(result.ipv6Candidates.length > 0 ? result.ipv6Candidates[0] : '');
    push(qr.relayUrl ?? '');
    host.baseUrls = urls;
    host.relayUrl = qr.relayUrl ?? '';
    host.directUrl = qr.directUrl ?? '';
    return host;
  }

  primaryUrl(): string {
    return this.baseUrls.length > 0 ? this.baseUrls[0] : '';
  }

  expired(): boolean {
    return this.credentialExpiresAt > 0 && Date.now() > this.credentialExpiresAt;
  }

  toJson(): HostJson {
    return {
      instanceId: this.instanceId,
      name: this.name,
      token: this.token,
      deviceId: this.deviceId,
      deviceKeyB64: this.deviceKeyB64,
      keyId: this.keyId,
      proto: this.proto,
      baseUrls: this.baseUrls,
      relayUrl: this.relayUrl,
      directUrl: this.directUrl,
      hostPlatform: this.hostPlatform,
      credentialExpiresAt: this.credentialExpiresAt,
      clockSkewMs: this.clockSkewMs,
      pairedAt: this.pairedAt
    };
  }

  static fromJson(obj: Record<string, Object>): HostProfile {
    const host: HostProfile = new HostProfile();
    host.instanceId = HostProfile.str(obj['instanceId']);
    host.name = HostProfile.str(obj['name']);
    host.token = HostProfile.str(obj['token']);
    host.deviceId = HostProfile.str(obj['deviceId']);
    host.deviceKeyB64 = HostProfile.str(obj['deviceKeyB64']);
    host.keyId = HostProfile.str(obj['keyId']);
    host.proto = typeof obj['proto'] === 'number' ? obj['proto'] as number : 2;
    host.baseUrls = HostProfile.strArray(obj['baseUrls']);
    host.relayUrl = HostProfile.str(obj['relayUrl']);
    host.directUrl = HostProfile.str(obj['directUrl']);
    host.hostPlatform = HostProfile.str(obj['hostPlatform']);
    host.credentialExpiresAt = typeof obj['credentialExpiresAt'] === 'number' ? obj['credentialExpiresAt'] as number : 0;
    host.clockSkewMs = typeof obj['clockSkewMs'] === 'number' ? obj['clockSkewMs'] as number : 0;
    host.pairedAt = typeof obj['pairedAt'] === 'number' ? obj['pairedAt'] as number : 0;
    return host;
  }

  private static trimSlash(s: string): string {
    let t: string = s.trim();
    while (t.length > 1 && t.endsWith('/')) {
      t = t.substring(0, t.length - 1);
    }
    return t;
  }

  private static str(o?: Object): string {
    return typeof o === 'string' ? o as string : '';
  }

  private static strArray(o?: Object): string[] {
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
}