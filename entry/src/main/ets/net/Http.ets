import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

export interface RawResponse {
  status: number;
  body: string;
  contentType: string;
}

export interface StreamTask {
  /** 关闭流（SSE 停止） */
  close: () => void;
}

/**
 * 裸 HTTP 传输：只负责把字节发出去、把文本收回来。
 * 加密/签名在 Client 层，流式 SSE 单独走 requestInStream。
 */
export class Http {
  /** 建连超时：候选地址要能快速轮换，死地址不该拖满 30 秒。 */
  private static readonly CONNECT_TIMEOUT_MS: number = 6000;
  /** 读超时：宿主处理慢（拉历史、建会话）时留足时间。 */
  private static readonly READ_TIMEOUT_MS: number = 30000;

  static async request(url: string, method: string, headers: Record<string, string>, body: string): Promise<RawResponse> {
    const req: http.HttpRequest = http.createHttp();
    const options: http.HttpRequestOptions = {
      method: Http.methodOf(method),
      header: Http.withIdentity(headers),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: Http.CONNECT_TIMEOUT_MS,
      readTimeout: Http.READ_TIMEOUT_MS,
      usingCache: false
    };
    if (body.length > 0) {
      options.extraData = body;
    }
    try {
      const resp: http.HttpResponse = await req.request(url, options);
      const text: string = typeof resp.result === 'string' ? resp.result as string : JSON.stringify(resp.result);
      const contentType: string = Http.headerOf(resp, 'content-type');
      return { status: resp.responseCode as number, body: text, contentType: contentType };
    } finally {
      req.destroy();
    }
  }

  /**
   * SSE 流：每收到一段文本回调 onChunk（可能半行），流结束回调 onDone，出错回调 onError。
   * 返回句柄供调用方主动关闭。
   */
  static stream(url: string, method: string, headers: Record<string, string>, body: string,
    onChunk: (text: string) => void, onDone: () => void, onError: (msg: string) => void): StreamTask {
    const req: http.HttpRequest = http.createHttp();
    let closed: boolean = false;
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });

    req.on('dataReceive', (data: ArrayBuffer) => {
      if (closed) {
        return;
      }
      try {
        onChunk(decoder.decodeToString(new Uint8Array(data), { stream: true }));
      } catch (e) {
        Logger.warn('sse decode failed: ' + JSON.stringify(e));
      }
    });
    req.on('dataEnd', () => {
      if (closed) {
        return;
      }
      onDone();
    });

    const options: http.HttpRequestOptions = {
      method: Http.methodOf(method),
      header: Http.withIdentity(headers),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: Http.CONNECT_TIMEOUT_MS,
      readTimeout: 0,
      usingCache: false
    };
    if (body.length > 0) {
      options.extraData = body;
    }
    req.requestInStream(url, options, (err: BusinessError, code: number) => {
      if (closed) {
        return;
      }
      if (err) {
        onError(err.message);
        return;
      }
      if (code >= 400) {
        onError('HTTP ' + code.toString());
      }
    });
    return {
      close: () => {
        closed = true;
        try {
          req.off('dataReceive');
          req.off('dataEnd');
          req.destroy();
        } catch (e) {
          Logger.warn('stream close failed: ' + JSON.stringify(e));
        }
      }
    };
  }

  /** 服务端 SSE 走 content-encoding: identity，禁止传输层再压一层。 */
  private static withIdentity(headers: Record<string, string>): Record<string, string> {
    const merged: Record<string, string> = {};
    const keys: string[] = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      merged[keys[i]] = headers[keys[i]];
    }
    merged['Accept-Encoding'] = 'identity';
    return merged;
  }

  private static methodOf(m: string): http.RequestMethod {
    switch (m.toUpperCase()) {
      case 'GET':
        return http.RequestMethod.GET;
      case 'POST':
        return http.RequestMethod.POST;
      case 'PUT':
        return http.RequestMethod.PUT;
      case 'DELETE':
        return http.RequestMethod.DELETE;
      case 'PATCH':
        return http.RequestMethod.PATCH;
      default:
        return http.RequestMethod.POST;
    }
  }

  private static headerOf(resp: http.HttpResponse, name: string): string {
    const h: Record<string, string> = resp.header as Record<string, string>;
    if (h === undefined || h === null) {
      return '';
    }
    const want: string = name.toLowerCase();
    const keys: string[] = Object.keys(h);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === want) {
        return String(h[keys[i]]);
      }
    }
    return '';
  }
}