import { util } from '@kit.ArkTS';

/**
 * 字节、编码工具。
 *
 * 协议里对编码的要求非常严格（见 docs/mobile-api-contract.md §3）：
 *  - 线上 `sealed` / 响应 `c` 用**标准 base64**
 *  - 票据、nonce、签名用 **base64url（无填充，43 字符 = 32 字节）**
 *  - 测试向量里用 **hex**，仅为了可读，绝不等于线上编码
 *
 * base64url 这里自己按 "标准 base64 去填充 + 换字符表" 实现，
 * 不依赖 SDK 枚举里是否存在 NO_PADDING 变体。
 */
export class Bytes {
  private static encoder: util.TextEncoder = new util.TextEncoder();
  private static decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  private static helper: util.Base64Helper = new util.Base64Helper();
  private static hexChars: string = '0123456789abcdef';

  static utf8(text: string): Uint8Array {
    // 真机实测（2025-12-01，HarmonyOS 6.1.1）：util.TextEncoder.encodeInto('') 返回 undefined，
    // 不是长度为 0 的数组。空 body 的 GET 请求会把这个 undefined 一路带到
    // md.updateSync，宿主日志里只看到 `invalid parameters.`（code 401）。
    let out: Object = Bytes.encoder.encodeInto(text) as Object;
    if (out === undefined || out === null) {
      return new Uint8Array(0);
    }
    return out as Uint8Array;
  }

  static str(data: Uint8Array): string {
    return Bytes.decoder.decodeToString(data);
  }

  static concat(parts: Uint8Array[]): Uint8Array {
    let total: number = 0;
    for (let i = 0; i < parts.length; i++) {
      total += parts[i].length;
    }
    let out: Uint8Array = new Uint8Array(total);
    let offset: number = 0;
    for (let i = 0; i < parts.length; i++) {
      out.set(parts[i], offset);
      offset += parts[i].length;
    }
    return out;
  }

  static slice(data: Uint8Array, start: number, end?: number): Uint8Array {
    let stop: number = end === undefined ? data.length : end;
    return data.slice(start, stop);
  }

  static hex(data: Uint8Array): string {
    let out: string = '';
    for (let i = 0; i < data.length; i++) {
      let v: number = data[i];
      out += Bytes.hexChars.charAt((v >> 4) & 0x0f);
      out += Bytes.hexChars.charAt(v & 0x0f);
    }
    return out;
  }

  static fromHex(text: string): Uint8Array {
    let clean: string = text.replace(new RegExp('[^0-9a-fA-F]', 'g'), '');
    let len: number = Math.floor(clean.length / 2);
    let out: Uint8Array = new Uint8Array(len);
    for (let i = 0; i < len; i++) {
      out[i] = parseInt(clean.substring(i * 2, i * 2 + 2), 16);
    }
    return out;
  }

  static b64(data: Uint8Array): string {
    return Bytes.helper.encodeToStringSync(data, util.Type.BASIC);
  }

  static fromB64(text: string): Uint8Array {
    return Bytes.helper.decodeSync(Bytes.normalizeB64(text), util.Type.BASIC);
  }

  static b64url(data: Uint8Array): string {
    let basic: string = Bytes.helper.encodeToStringSync(data, util.Type.BASIC);
    let out: string = '';
    for (let i = 0; i < basic.length; i++) {
      let ch: string = basic.charAt(i);
      if (ch === '=') {
        break;
      }
      if (ch === '+') {
        out += '-';
      } else if (ch === '/') {
        out += '_';
      } else {
        out += ch;
      }
    }
    return out;
  }

  static fromB64url(text: string): Uint8Array {
    let std: string = '';
    for (let i = 0; i < text.length; i++) {
      let ch: string = text.charAt(i);
      if (ch === '-') {
        std += '+';
      } else if (ch === '_') {
        std += '/';
      } else {
        std += ch;
      }
    }
    return Bytes.helper.decodeSync(Bytes.normalizeB64(std), util.Type.BASIC);
  }

  /** 补齐 base64 的 '=' 填充，并去掉 URL 安全字符，使 SDK 一定解得开 */
  private static normalizeB64(text: string): string {
    let out: string = '';
    for (let i = 0; i < text.length; i++) {
      let ch: string = text.charAt(i);
      if (ch === '\r' || ch === '\n' || ch === ' ' || ch === '\t') {
        continue;
      }
      if (ch === '-') {
        out += '+';
      } else if (ch === '_') {
        out += '/';
      } else if (ch !== '=') {
        out += ch;
      }
    }
    let pad: number = out.length % 4;
    if (pad === 1) {
      // 长度为 4n+1 的 base64 非法，交给 SDK 报错
      return out;
    }
    if (pad === 2) {
      return out + '==';
    }
    if (pad === 3) {
      return out + '=';
    }
    return out;
  }

  static equal(a: Uint8Array, b: Uint8Array): boolean {
    if (a.length !== b.length) {
      return false;
    }
    let diff: number = 0;
    for (let i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff === 0;
  }

  static toArrayBuffer(data: Uint8Array): ArrayBuffer {
    let buf: ArrayBuffer = new ArrayBuffer(data.length);
    new Uint8Array(buf).set(data);
    return buf;
  }
}