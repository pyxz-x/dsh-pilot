import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Bytes } from './Bytes';

/**
 * 加密原语：HKDF-SHA256、AES-256-GCM、HMAC-SHA256、SHA-256、随机数。
 *
 * 全部走 HarmonyOS Crypto Architecture Kit 的同步接口：
 *  - 数据量都很小（密钥 32B、请求体几 KB），同步接口换来的是代码可读性；
 *  - HMAC 用 SHA-256 手工拼（ipad/opad），避免依赖不同版本 SDK 里 Mac 的算法名字符串差异。
 */
export class Crypto {
  private static readonly GCM_TAG_LEN: number = 16;
  private static readonly GCM_NONCE_LEN: number = 12;

  static randomBytes(len: number): Uint8Array {
    let random: cryptoFramework.Random = cryptoFramework.createRandom();
    let blob: cryptoFramework.DataBlob = random.generateRandomSync(len);
    return blob.data;
  }

  static sha256(data: Uint8Array): Uint8Array {
    let md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
    let input: cryptoFramework.DataBlob = { data: data };
    md.updateSync(input);
    return md.digestSync().data;
  }

  /**
   * HKDF-SHA256（EXTRACT_AND_EXPAND）。
   * 协议里三处用法：配对密钥 pairKey、会话密钥 up/down/sig。
   */
  static hkdf(ikm: Uint8Array, salt: Uint8Array, info: Uint8Array, len: number): Uint8Array {
    let kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('HKDF|SHA256');
    let spec: cryptoFramework.HKDFSpec = {
      algName: 'HKDF',
      key: ikm,
      salt: salt,
      info: info,
      keySize: len
    };
    return kdf.generateSecretSync(spec).data;
  }

  static hmacSha256(key: Uint8Array, message: Uint8Array): Uint8Array {
    let blockSize: number = 64;
    let normalized: Uint8Array = key.length > blockSize ? Crypto.sha256(key) : key;
    let ipad: Uint8Array = new Uint8Array(blockSize);
    let opad: Uint8Array = new Uint8Array(blockSize);
    for (let i = 0; i < blockSize; i++) {
      let b: number = i < normalized.length ? normalized[i] : 0;
      ipad[i] = b ^ 0x36;
      opad[i] = b ^ 0x5c;
    }
    let inner: Uint8Array = Crypto.sha256(Bytes.concat([ipad, message]));
    return Crypto.sha256(Bytes.concat([opad, inner]));
  }

  private static aesKey(raw: Uint8Array): cryptoFramework.SymKey {
    let generator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
    let blob: cryptoFramework.DataBlob = { data: raw };
    return generator.convertKeySync(blob);
  }

  /** AES-256-GCM 加密，返回 密文||tag(16B)；nonce 由调用方给（12B） */
  static aesGcmEncrypt(key: Uint8Array, nonce: Uint8Array, plain: Uint8Array,
    aad: Uint8Array): Uint8Array {
    if (nonce.length !== Crypto.GCM_NONCE_LEN) {
      throw new Error('GCM nonce must be 12 bytes');
    }
    let cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    let params: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: nonce },
      aad: { data: aad },
      authTag: { data: new Uint8Array(Crypto.GCM_TAG_LEN) }
    };
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, Crypto.aesKey(key), params);
    let out: cryptoFramework.DataBlob = cipher.doFinalSync({ data: plain });
    return out.data;
  }

  /** AES-256-GCM 解密；sealed = 密文||tag(16B)，认证失败直接抛错，绝不返回半截明文 */
  static aesGcmDecrypt(key: Uint8Array, nonce: Uint8Array, sealed: Uint8Array,
    aad: Uint8Array): Uint8Array {
    if (sealed.length < Crypto.GCM_TAG_LEN) {
      throw new Error('ciphertext too short');
    }
    let body: Uint8Array = sealed.slice(0, sealed.length - Crypto.GCM_TAG_LEN);
    let tag: Uint8Array = sealed.slice(sealed.length - Crypto.GCM_TAG_LEN);
    let cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    let params: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: nonce },
      aad: { data: aad },
      authTag: { data: tag }
    };
    cipher.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, Crypto.aesKey(key), params);
    let out: cryptoFramework.DataBlob = cipher.doFinalSync({ data: body });
    return out.data;
  }

  /** 封装：nonce(12)||密文||tag(16)，调用方只管整段 base64 */
  static seal(key: Uint8Array, plain: Uint8Array, aad: Uint8Array): Uint8Array {
    let nonce: Uint8Array = Crypto.randomBytes(Crypto.GCM_NONCE_LEN);
    return Bytes.concat([nonce, Crypto.aesGcmEncrypt(key, nonce, plain, aad)]);
  }

  /** 解封：整段 nonce(12)||密文||tag(16) */
  static open(key: Uint8Array, sealed: Uint8Array, aad: Uint8Array): Uint8Array {
    if (sealed.length < Crypto.GCM_NONCE_LEN + Crypto.GCM_TAG_LEN) {
      throw new Error('ciphertext too short');
    }
    let nonce: Uint8Array = sealed.slice(0, Crypto.GCM_NONCE_LEN);
    return Crypto.aesGcmDecrypt(key, nonce, sealed.slice(Crypto.GCM_NONCE_LEN), aad);
  }

  /** 解封：nonce 单独给出（响应信封 / SSE 事件里 n 与 c 分开） */
  static openWithNonce(key: Uint8Array, nonce: Uint8Array, body: Uint8Array, aad: Uint8Array): Uint8Array {
    return Crypto.aesGcmDecrypt(key, nonce, body, aad);
  }

  /** 常量时间比较，用于校验签名/密钥一致 */
  static constantTimeEqual(a: Uint8Array, b: Uint8Array): boolean {
    return Bytes.equal(a, b);
  }
}