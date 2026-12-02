/**
 * 会话页的纯函数状态折叠：历史 items + 一条流帧 → 新的 items。
 *
 * 约束（为了 @State 能感知）：
 *  - 永远返回新数组，绝不原地改入参；被改动的条目先浅拷贝再改字段。
 *  - 正式消息（seq > 0）按 seq 升序；未落定的东西（乐观用户消息、流式草稿）永远排最后。
 *  - 去重键：正式消息用 `id`（HistoryItem.key），流式草稿固定 key='draft'，
 *    乐观用户消息的 key 先用 clientMessageId，回执到达后换成正式 id。
 *
 * 帧形状见 docs/host-api-shapes.md §4.6 / §4.8，内层事件字段以宿主插件
 * lib/mobile/wire-cut.js、history-derive.js 为准。
 */
import { HistoryItem, Block, ImageRef, StepInfo, Parse, ITEM_MESSAGE } from '../model/Session';

/** 正在流式追加的 assistant 草稿的固定 key（同一条会话只可能有一条）。 */
const DRAFT_KEY: string = 'draft';

export class ChatReducer {
  // ------------------------------------------------------------ 空对象/克隆

  /** 一个所有字段都有默认值的空条目（组件参数默认值、构造新条目时用）。 */
  static emptyItem(): HistoryItem {
    return {
      key: '',
      kind: '',
      id: '',
      role: '',
      text: '',
      seq: 0,
      time: 0,
      turn: 0,
      blocks: [],
      images: [],
      steps: [],
      state: '',
      errorMessage: '',
      errorCode: '',
      summary: '',
      shadowedItems: 0,
      shadowedTokens: 0,
      presentedFiles: [],
      actualModel: '',
      usageText: '',
      timingText: '',
      streaming: false
    };
  }

  static emptyBlock(): Block {
    return {
      type: '',
      text: '',
      callId: '',
      name: '',
      state: '',
      output: '',
      argsRaw: '',
      mediaType: '',
      data: '',
      attachmentId: '',
      width: 0,
      height: 0,
      bytes: 0
    };
  }

  /** 浅拷贝一个条目（数组字段共享引用，只有需要改的时候再单独换数组）。 */
  static clone(src: HistoryItem): HistoryItem {
    return {
      key: src.key,
      kind: src.kind,
      id: src.id,
      role: src.role,
      text: src.text,
      seq: src.seq,
      time: src.time,
      turn: src.turn,
      blocks: src.blocks,
      images: src.images,
      steps: src.steps,
      state: src.state,
      errorMessage: src.errorMessage,
      errorCode: src.errorCode,
      summary: src.summary,
      shadowedItems: src.shadowedItems,
      shadowedTokens: src.shadowedTokens,
      presentedFiles: src.presentedFiles,
      actualModel: src.actualModel,
      usageText: src.usageText,
      timingText: src.timingText,
      streaming: src.streaming
    };
  }

  private static cloneBlock(src: Block): Block {
    return {
      type: src.type,
      text: src.text,
      callId: src.callId,
      name: src.name,
      state: src.state,
      output: src.output,
      argsRaw: src.argsRaw,
      mediaType: src.mediaType,
      data: src.data,
      attachmentId: src.attachmentId,
      width: src.width,
      height: src.height,
      bytes: src.bytes
    };
  }

  // ------------------------------------------------------------ 块构造

  static textBlock(text: string): Block {
    const b = ChatReducer.emptyBlock();
    b.type = 'text';
    b.text = text;
    return b;
  }

  private static imageBlock(raw: Record<string, Object>): Block {
    const b = ChatReducer.emptyBlock();
    b.type = 'image';
    b.mediaType = Parse.str(raw['mediaType']);
    b.attachmentId = Parse.str(raw['attachmentId']);
    b.data = Parse.str(raw['data']);
    b.width = Parse.num(raw['width']);
    b.height = Parse.num(raw['height']);
    b.bytes = Parse.num(raw['bytes']);
    return b;
  }

  private static toolBlock(raw: Record<string, Object>): Block {
    const b = ChatReducer.emptyBlock();
    b.type = 'tool-call';
    b.callId = Parse.str(raw['callId']);
    if (b.callId.length === 0) {
      b.callId = Parse.str(raw['id']);
    }
    b.name = Parse.str(raw['name']);
    b.state = Parse.str(raw['state']);
    if (b.state.length === 0) {
      b.state = 'ok';
    }
    b.output = Parse.str(raw['output']);
    b.argsRaw = Parse.str(raw['argsRaw']);
    if (b.argsRaw.length === 0) {
      b.argsRaw = Parse.str(raw['argumentsRaw']);
    }
    if (b.argsRaw.length === 0) {
      const args: Object | undefined = raw['arguments'];
      if (typeof args === 'string') {
        b.argsRaw = args as string;
      } else if (args !== undefined && args !== null && typeof args === 'object') {
        try {
          b.argsRaw = JSON.stringify(args);
        } catch (err) {
          b.argsRaw = '';
        }
      }
    }
    return b;
  }

  // ------------------------------------------------------------ 历史

  /** 历史列表 → items：清掉残留的草稿标记、补 key、去重、排序。 */
  static fromHistory(list: HistoryItem[]): HistoryItem[] {
    const cleaned: HistoryItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const item = ChatReducer.clone(list[i]);
      item.streaming = false;
      if (item.key.length === 0) {
        item.key = `${item.kind}:${item.seq}`;
      }
      if (item.key === DRAFT_KEY) {
        continue;
      }
      cleaned.push(item);
    }
    return ChatReducer.normalize(ChatReducer.dedupe(cleaned));
  }

  /** 翻页：把更早的一页并到现有 items 前面（保留未落定的草稿）。 */
  static mergeHistory(items: HistoryItem[], older: HistoryItem[]): HistoryItem[] {
    const combined: HistoryItem[] = [];
    for (let i = 0; i < items.length; i++) {
      combined.push(items[i]);
    }
    for (let j = 0; j < older.length; j++) {
      const item = ChatReducer.clone(older[j]);
      item.streaming = false;
      if (item.key.length === 0) {
        item.key = `${item.kind}:${item.seq}`;
      }
      if (item.key === DRAFT_KEY) {
        continue;
      }
      combined.push(item);
    }
    return ChatReducer.normalize(ChatReducer.dedupe(combined));
  }

  /** 所有条目里的最大 seq（历史接口没给 lastSeq 时兜底）。 */
  static maxSeq(items: HistoryItem[]): number {
    let max = 0;
    for (let i = 0; i < items.length; i++) {
      if (items[i].seq > max) {
        max = items[i].seq;
      }
    }
    return max;
  }

  /** 第一条正式消息的 seq（「加载更早」的 beforeSeq）。 */
  static firstSeq(items: HistoryItem[]): number {
    let min = 0;
    for (let i = 0; i < items.length; i++) {
      const seq = items[i].seq;
      if (seq > 0 && (min === 0 || seq < min)) {
        min = seq;
      }
    }
    return min;
  }

  /** 第一条正式消息的 key（翻页后用它把视口钉回原处）。 */
  static firstKey(items: HistoryItem[]): string {
    for (let i = 0; i < items.length; i++) {
      if (items[i].seq > 0) {
        return items[i].key;
      }
    }
    return '';
  }

  /** key → 下标；找不到返回 -1。 */
  static indexOfKey(items: HistoryItem[], key: string): number {
    for (let i = 0; i < items.length; i++) {
      if (items[i].key === key) {
        return i;
      }
    }
    return -1;
  }

  // ------------------------------------------------------------ 列表 key

  /**
   * ForEach 的 key：既要有身份，又要把「内容版本」带上。
   *
   * ArkUI 的 ForEach 遇到 key 不变会复用旧组件且**不会**重新执行 itemGenerator，
   * 而流式增量改的是同一条草稿的正文 —— 所以把内容特征拼进 key，内容一变就重建这一行。
   */
  static rowKey(item: HistoryItem): string {
    let sig = item.key;
    sig += '|' + item.seq;
    sig += '|' + item.text.length;
    sig += '|' + (item.streaming ? '1' : '0');
    sig += '|' + item.state;
    sig += '|' + item.errorMessage.length;
    sig += '|' + item.summary.length;
    sig += '|' + item.actualModel.length;
    sig += '|' + item.timingText.length;
    sig += '|' + item.usageText.length;
    sig += '|' + item.presentedFiles.length;
    for (let i = 0; i < item.blocks.length; i++) {
      const b = item.blocks[i];
      sig += '|' + b.type + ':' + b.state + ':' + b.name + ':' + b.text.length + ':' +
        b.output.length + ':' + b.argsRaw.length;
    }
    for (let i = 0; i < item.steps.length; i++) {
      sig += '|s' + item.steps[i].kind + item.steps[i].state + item.steps[i].summary.length;
    }
    for (let i = 0; i < item.images.length; i++) {
      sig += '|i' + item.images[i].attachmentId + item.images[i].width + 'x' + item.images[i].height;
    }
    return sig;
  }

  // ------------------------------------------------------------ 发送侧

  /** 乐观插入一条用户消息（key 先用 clientMessageId，回执来了再换成正式 id）。 */
  static appendUserDraft(items: HistoryItem[], text: string, clientMessageId: string): HistoryItem[] {
    const item = ChatReducer.emptyItem();
    item.kind = ITEM_MESSAGE;
    item.role = 'user';
    item.text = text;
    item.time = Date.now();
    item.blocks = [ChatReducer.textBlock(text)];
    item.key = clientMessageId.length > 0 ? clientMessageId : `local:${item.time}`;
    const out: HistoryItem[] = [];
    for (let i = 0; i < items.length; i++) {
      if (items[i].key === item.key) {
        continue;
      }
      out.push(items[i]);
    }
    out.push(item);
    return ChatReducer.normalize(out);
  }

  /** 发送失败：把那条乐观消息标红（不删，用户还能看到自己发了什么）。 */
  static markFailed(items: HistoryItem[], clientMessageId: string): HistoryItem[] {
    const out: HistoryItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const src = items[i];
      if (src.key === clientMessageId) {
        const copy = ChatReducer.clone(src);
        copy.errorMessage = '发送失败';
        copy.state = 'failed';
        out.push(copy);
      } else {
        out.push(src);
      }
    }
    return out;
  }

  // ------------------------------------------------------------ 合并入口

  /** 流帧 → 新 items。不认识的帧原样返回（同一个数组引用，页面据此跳过一次刷新）。 */
  static apply(items: HistoryItem[], payload: Record<string, Object>): HistoryItem[] {
    const type = Parse.str(payload['type']);
    if (type === 'session/event') {
      return ChatReducer.applyEvent(items, Parse.obj(payload['event']));
    }
    if (type === 'batch') {
      let out = items;
      const events = Parse.arr(payload['events']);
      for (let i = 0; i < events.length; i++) {
        out = ChatReducer.apply(out, Parse.obj(events[i]));
      }
      return out;
    }
    if (type === 'session/turn-facts') {
      return ChatReducer.applyTurnFacts(items, payload);
    }
    if (type === 'session/question-reply') {
      return ChatReducer.applyQuestionReply(items, payload);
    }
    return items;
  }

  // ------------------------------------------------------------ 事件

  private static applyEvent(items: HistoryItem[], ev: Record<string, Object>): HistoryItem[] {
    const evType = Parse.str(ev['type']);
    const seq = Parse.num(ev['seq']);
    const time = Parse.num(ev['time']);
    const data = Parse.obj(ev['data']);
    if (evType === 'assistant/chunk') {
      const chunk = Parse.obj(data['chunk']);
      const chunkType = Parse.str(chunk['type']);
      if (chunkType === 'text-delta') {
        const text = Parse.str(chunk['text']);
        if (text.length === 0) {
          return items;
        }
        return ChatReducer.appendDraftText(items, text, seq, time);
      }
      if (chunkType === 'tool-call-delta') {
        const name = Parse.str(chunk['name']);
        let callId = Parse.str(chunk['id']);
        if (callId.length === 0 && name.length === 0) {
          return items;
        }
        if (callId.length === 0) {
          callId = name;
        }
        return ChatReducer.appendDraftTool(items, callId, name, seq, time);
      }
      // 块边界（block-start/end）对手机没有可画的语义，忽略。
      return items;
    }
    if (evType === 'assistant/message') {
      const msg = Parse.obj(data['message']);
      const hasContent = Parse.arr(msg['content']).length > 0;
      const hasText = Parse.str(msg['text']).length > 0;
      const hasId = Parse.str(msg['id']).length > 0;
      if (!hasContent && !hasText && !hasId) {
        // 事件里没有完整消息体：把草稿固化，别把已经流出来的字丢了。
        return ChatReducer.solidifyDraft(items, ev);
      }
      const role = Parse.str(msg['role']);
      const item = ChatReducer.messageItem(msg, seq, time, false);
      if (role.length === 0) {
        item.role = 'assistant';
      }
      return ChatReducer.upsert(items, item, DRAFT_KEY);
    }
    if (evType === 'user/message') {
      // user 事件的 data 就是消息本体（见 history-derive.js 的 pushMessage）。
      const srcKind = Parse.str(Parse.obj(data['source'])['kind']);
      if (srcKind.length > 0 && srcKind !== 'user') {
        // 压缩检查点 / 定时唤醒：不能画成用户气泡。
        return items;
      }
      const item = ChatReducer.messageItem(data, seq, time, false);
      item.role = 'user';
      item.kind = ITEM_MESSAGE;
      const clientId = Parse.str(data['clientMessageId']);
      return ChatReducer.upsert(items, item, clientId);
    }
    // turn/start、turn/end、tool/call、deliverables/presented… 不改 items。
    return items;
  }

  /** 追加流式正文到 'draft'；没有草稿就新建一条。 */
  private static appendDraftText(items: HistoryItem[], text: string, seq: number, time: number): HistoryItem[] {
    const idx = ChatReducer.indexOfKey(items, DRAFT_KEY);
    if (idx < 0) {
      const draft = ChatReducer.emptyItem();
      draft.key = DRAFT_KEY;
      draft.kind = ITEM_MESSAGE;
      draft.role = 'assistant';
      draft.streaming = true;
      draft.seq = seq;
      draft.time = time > 0 ? time : Date.now();
      draft.text = text;
      draft.blocks = [ChatReducer.textBlock(text)];
      const out: HistoryItem[] = [];
      for (let i = 0; i < items.length; i++) {
        out.push(items[i]);
      }
      out.push(draft);
      return ChatReducer.normalize(out);
    }
    const prev = items[idx];
    const next = ChatReducer.clone(prev);
    next.text = prev.text + text;
    const blocks: Block[] = [];
    let appended = false;
    for (let i = 0; i < prev.blocks.length; i++) {
      const b = prev.blocks[i];
      const isLast = i === prev.blocks.length - 1;
      if (isLast && b.type === 'text' && !appended) {
        const nb = ChatReducer.cloneBlock(b);
        nb.text = b.text + text;
        blocks.push(nb);
        appended = true;
      } else {
        blocks.push(b);
      }
    }
    if (!appended) {
      blocks.push(ChatReducer.textBlock(text));
    }
    next.blocks = blocks;
    next.streaming = true;
    if (seq > 0) {
      next.seq = seq;
    }
    if (next.time <= 0 && time > 0) {
      next.time = time;
    }
    const out: HistoryItem[] = [];
    for (let i = 0; i < items.length; i++) {
      out.push(i === idx ? next : items[i]);
    }
    return ChatReducer.normalize(out);
  }

  /** 草稿里出现一个新工具调用（参数正文不上线路，只有身份）。 */
  private static appendDraftTool(items: HistoryItem[], callId: string, name: string,
    seq: number, time: number): HistoryItem[] {
    const idx = ChatReducer.indexOfKey(items, DRAFT_KEY);
    const base = idx >= 0 ? items[idx] : undefined;
    const draft = base === undefined ? ChatReducer.emptyItem() : ChatReducer.clone(base);
    if (base === undefined) {
      draft.key = DRAFT_KEY;
      draft.kind = ITEM_MESSAGE;
      draft.role = 'assistant';
      draft.streaming = true;
      draft.time = time > 0 ? time : Date.now();
    }
    const blocks: Block[] = [];
    for (let i = 0; i < draft.blocks.length; i++) {
      blocks.push(draft.blocks[i]);
    }
    let found = false;
    for (let i = 0; i < blocks.length; i++) {
      const b = blocks[i];
      if (b.type === 'tool-call' && b.callId === callId) {
        if (name.length > 0 && b.name.length === 0) {
          const nb = ChatReducer.cloneBlock(b);
          nb.name = name;
          blocks[i] = nb;
        }
        found = true;
        break;
      }
    }
    if (!found) {
      const tb = ChatReducer.emptyBlock();
      tb.type = 'tool-call';
      tb.callId = callId;
      tb.name = name;
      tb.state = 'running';
      blocks.push(tb);
    }
    draft.blocks = blocks;
    draft.streaming = true;
    if (seq > 0) {
      draft.seq = seq;
    }
    const out: HistoryItem[] = [];
    if (idx < 0) {
      for (let i = 0; i < items.length; i++) {
        out.push(items[i]);
      }
      out.push(draft);
    } else {
      for (let i = 0; i < items.length; i++) {
        out.push(i === idx ? draft : items[i]);
      }
    }
    return ChatReducer.normalize(out);
  }

  /** 事件里没有完整消息体：把草稿转成正式条目。 */
  private static solidifyDraft(items: HistoryItem[], ev: Record<string, Object>): HistoryItem[] {
    const idx = ChatReducer.indexOfKey(items, DRAFT_KEY);
    if (idx < 0) {
      return items;
    }
    const seq = Parse.num(ev['seq']);
    const item = ChatReducer.clone(items[idx]);
    item.streaming = false;
    item.seq = seq;
    let id = Parse.str(ev['id']);
    if (id.length === 0) {
      id = seq > 0 ? `assistant:${seq}` : `assistant:${Date.now()}`;
    }
    item.id = id;
    item.key = id;
    const out: HistoryItem[] = [];
    for (let i = 0; i < items.length; i++) {
      if (i === idx) {
        out.push(item);
      } else {
        out.push(items[i]);
      }
    }
    return ChatReducer.normalize(out);
  }

  /**
   * 正式条目落位：同 key 或同 (kind, role, seq) 的旧条目被顶替；
   * replaceKeys 里的条目被删掉（'draft' 草稿 / 乐观用户消息）。
   */
  private static upsert(items: HistoryItem[], item: HistoryItem, replaceKey: string): HistoryItem[] {
    const out: HistoryItem[] = [];
    let placed = false;
    for (let i = 0; i < items.length; i++) {
      const cur = items[i];
      if (cur.key === item.key) {
        if (!placed) {
          out.push(item);
          placed = true;
        }
        continue;
      }
      if (replaceKey.length > 0 && cur.key === replaceKey) {
        continue;
      }
      if (item.seq > 0 && cur.seq === item.seq && cur.kind === item.kind && cur.role === item.role) {
        if (!placed) {
          out.push(item);
          placed = true;
        }
        continue;
      }
      out.push(cur);
    }
    if (!placed) {
      out.push(item);
    }
    return ChatReducer.normalize(out);
  }

  // ------------------------------------------------------------ 各种帧

  private static applyTurnFacts(items: HistoryItem[], payload: Record<string, Object>): HistoryItem[] {
    const model = Parse.str(Parse.at(payload, ['actualModel', 'model']));
    const produced: string[] = [];
    const rawFiles = Parse.arr(payload['producedFiles']);
    for (let i = 0; i < rawFiles.length; i++) {
      const f = rawFiles[i];
      if (typeof f === 'string') {
        produced.push(f as string);
      }
    }
    if (model.length === 0 && produced.length === 0) {
      return items;
    }
    let target = -1;
    for (let i = items.length - 1; i >= 0; i--) {
      if (items[i].role === 'assistant') {
        target = i;
        break;
      }
    }
    if (target < 0) {
      return items;
    }
    const out: HistoryItem[] = [];
    for (let i = 0; i < items.length; i++) {
      if (i !== target) {
        out.push(items[i]);
        continue;
      }
      const copy = ChatReducer.clone(items[i]);
      if (model.length > 0) {
        copy.actualModel = model;
      }
      if (produced.length > 0) {
        copy.presentedFiles = produced;
      }
      out.push(copy);
    }
    return out;
  }

  private static applyQuestionReply(items: HistoryItem[], payload: Record<string, Object>): HistoryItem[] {
    const raw = Parse.obj(payload['item']);
    if (raw['kind'] === undefined) {
      return items;
    }
    const item = Parse.historyItem(raw);
    if (item.key.length === 0) {
      item.key = `question-reply:${item.seq}`;
    }
    return ChatReducer.upsert(items, item, '');
  }

  // ------------------------------------------------------------ 消息 → 条目

  /**
   * 宿主原始消息（`assistant/message` 的 data.message、`user/message` 的 data）→ HistoryItem。
   *
   * 注意宿主给的是 `content` 块数组，不是历史接口里的 `blocks`，所以这里自己折。
   */
  private static messageItem(msg: Record<string, Object>, seq: number, time: number,
    streaming: boolean): HistoryItem {
    const item = ChatReducer.emptyItem();
    item.kind = ITEM_MESSAGE;
    item.role = Parse.str(msg['role']);
    item.id = Parse.str(msg['id']);
    item.seq = seq;
    item.time = time > 0 ? time : Date.now();
    item.turn = Parse.num(msg['turn']);
    item.streaming = streaming;

    const content = Parse.arr(msg['content']);
    const blocks: Block[] = [];
    const images: ImageRef[] = [];
    const texts: string[] = [];
    for (let i = 0; i < content.length; i++) {
      const raw = Parse.obj(content[i]);
      const blockType = Parse.str(raw['type']);
      if (blockType === 'text') {
        const text = Parse.str(raw['text']);
        blocks.push(ChatReducer.textBlock(text));
        texts.push(text);
      } else if (blockType === 'tool-call') {
        blocks.push(ChatReducer.toolBlock(raw));
      } else if (blockType === 'image') {
        blocks.push(ChatReducer.imageBlock(raw));
        const ref: ImageRef = {
          mediaType: Parse.str(raw['mediaType']),
          attachmentId: Parse.str(raw['attachmentId']),
          data: Parse.str(raw['data']),
          width: Parse.num(raw['width']),
          height: Parse.num(raw['height']),
          bytes: Parse.num(raw['bytes'])
        };
        images.push(ref);
      } else {
        // 未知块：退化成一行占位文本，别让整条消息渲染不出来。
        blocks.push(ChatReducer.textBlock('[未支持的内容块]'));
      }
    }
    if (blocks.length === 0) {
      const plain = Parse.str(msg['text']);
      if (plain.length > 0) {
        blocks.push(ChatReducer.textBlock(plain));
        texts.push(plain);
      }
    }
    item.blocks = blocks;
    item.images = images;
    item.text = texts.join('\n');

    const steps: StepInfo[] = [];
    const rawSteps = Parse.arr(Parse.at(msg, ['turnProcess', 'steps']));
    for (let i = 0; i < rawSteps.length; i++) {
      steps.push(Parse.step(rawSteps[i]));
    }
    item.steps = steps;

    const model = Parse.obj(msg['actualModel']);
    item.actualModel = Parse.str(model['model']);
    item.usageText = ChatReducer.usageTextOf(Parse.obj(msg['usage']));
    item.timingText = ChatReducer.timingTextOf(Parse.obj(msg['timing']));

    let key = item.id;
    if (key.length === 0) {
      const clientId = Parse.str(msg['clientMessageId']);
      if (clientId.length > 0) {
        key = clientId;
      } else {
        key = `${item.role.length > 0 ? item.role : 'msg'}:${seq}`;
      }
    }
    item.key = key;
    return item;
  }

  private static usageTextOf(u: Record<string, Object>): string {
    const out = Parse.num(u['outputTokens']);
    if (out <= 0) {
      return '';
    }
    const inTokens = Parse.num(u['uncachedInputTokens']);
    const cacheRead = Parse.num(u['cacheReadTokens']);
    const total = inTokens + out + cacheRead;
    let text = `↑${Parse.compact(inTokens)} ↓${Parse.compact(out)}`;
    if (cacheRead > 0) {
      const denom = cacheRead + inTokens;
      const pct = denom > 0 ? Math.round((cacheRead * 100) / denom) : 0;
      text += ` · 缓存命中 ${pct}% · 缓存读 ${Parse.compact(cacheRead)}`;
    }
    return `${text} · ${Parse.compact(total)}`;
  }

  private static timingTextOf(t: Record<string, Object>): string {
    const runMs = Parse.num(t['runMs']);
    if (runMs <= 0) {
      return '';
    }
    return `${(runMs / 1000).toFixed(1)}s`;
  }

  // ------------------------------------------------------------ 排序/去重

  private static dedupe(list: HistoryItem[]): HistoryItem[] {
    const lastIndex: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < list.length; i++) {
      lastIndex.set(list[i].key, i);
    }
    const out: HistoryItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const idx = lastIndex.get(list[i].key);
      if (idx !== undefined && idx === i) {
        out.push(list[i]);
      }
    }
    return out;
  }

  private static normalize(list: HistoryItem[]): HistoryItem[] {
    const confirmed: HistoryItem[] = [];
    const provisional: HistoryItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const item = list[i];
      if (item.streaming || item.seq <= 0) {
        provisional.push(item);
      } else {
        confirmed.push(item);
      }
    }
    confirmed.sort((a: HistoryItem, b: HistoryItem): number => {
      const diff = a.seq - b.seq;
      if (diff !== 0) {
        return diff;
      }
      return a.time - b.time;
    });
    const out: HistoryItem[] = [];
    for (let i = 0; i < confirmed.length; i++) {
      out.push(confirmed[i]);
    }
    for (let i = 0; i < provisional.length; i++) {
      out.push(provisional[i]);
    }
    return out;
  }
}