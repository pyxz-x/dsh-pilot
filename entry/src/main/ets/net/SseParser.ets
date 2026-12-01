/** SSE 事件：只有这三样是协议层需要的，其余字段都在 data 里。 */
export interface SseEvent {
  id: string;
  retry: number;
  data: string;
}

/**
 * 极简 SSE 解析器（服务端发送格式见 lib/shared/sse-write.js）。
 *
 * 服务端每帧长这样：`retry: 2000\nid: <sessionId>:<seq>\ndata: {...}\n:\n\n`，
 * 其中 `:` 开头的是窗口补齐用的注释行，必须忽略；`data` 只有一行，但按规范
 * 支持多行拼接。心跳（session/heartbeat）也是一条正常的 data 帧。
 */
export class SseParser {
  private buffer: string = '';
  private id: string = '';
  private retry: number = -1;
  private dataLines: string[] = [];

  /** 喂一段刚解出来的文本，返回本次能完整解析的事件。 */
  feed(chunk: string): SseEvent[] {
    const out: SseEvent[] = [];
    this.buffer += chunk;
    let index = this.buffer.indexOf('\n');
    while (index >= 0) {
      let line = this.buffer.substring(0, index);
      this.buffer = this.buffer.substring(index + 1);
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      this.consumeLine(line, out);
      index = this.buffer.indexOf('\n');
    }
    return out;
  }

  private consumeLine(line: string, out: SseEvent[]): void {
    if (line.length === 0) {
      this.dispatch(out);
      return;
    }
    if (line.startsWith(':')) {
      return;
    }
    const colon = line.indexOf(':');
    const field = colon < 0 ? line : line.substring(0, colon);
    let value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) {
      value = value.substring(1);
    }
    if (field === 'data') {
      this.dataLines.push(value);
    } else if (field === 'id') {
      this.id = value;
    } else if (field === 'retry') {
      const parsed = parseInt(value, 10);
      if (!isNaN(parsed)) {
        this.retry = parsed;
      }
    }
  }

  private dispatch(out: SseEvent[]): void {
    if (this.dataLines.length === 0) {
      this.id = '';
      return;
    }
    out.push({ id: this.id, retry: this.retry, data: this.dataLines.join('\n') });
    this.dataLines = [];
    this.id = '';
  }

  reset(): void {
    this.buffer = '';
    this.id = '';
    this.retry = -1;
    this.dataLines = [];
  }
}