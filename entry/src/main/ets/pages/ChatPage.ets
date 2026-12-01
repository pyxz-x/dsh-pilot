/**
 * 会话聊天页：历史消息 + SSE 流式增量 + 工具卡片 + 审批/提问卡 + 输入框。
 *
 * 分工：
 *  - 页面的 items 只由 ChatReducer 折叠（历史 + 一条帧），页面自身不拼消息。
 *  - 审批/提问/排队/连接状态这类「页面级瞬时状态」留在页面 @State，不进 reducer。
 *  - 顶栏自己画（父级用 NavDestination 包住并隐藏自带标题栏），返回走 nav.pop()。
 *
 * 帧形状见 docs/host-api-shapes.md §4.6 / §4.8。
 */
import { promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import {
  ApprovalCard,
  HistoryItem,
  MessagesPage,
  ModelChoice,
  Parse,
  QuestionCard,
  QuestionItem,
  SessionRow,
  SessionsPage,
  StepInfo,
  ITEM_COMMAND,
  ITEM_COMPACTION,
  ITEM_MAX_TOKENS,
  ITEM_MESSAGE,
  ITEM_QUESTION_REPLY,
  ITEM_TURN_ABORTED,
  ITEM_TURN_ERROR
} from '../model/Session';
import { ChatReducer } from '../viewmodel/ChatReducer';
import { RpcError, StreamHandle, StreamHandlers } from '../service/DshClient';
import { Permission, PermissionDenial } from '../service/Permission';
import { MessageBubble } from '../components/MessageBubble';
import { ApprovalCardView } from '../components/ApprovalCardView';
import { QuestionCardView } from '../components/QuestionCardView';
import { ChatComposer } from '../components/ChatComposer';
import { LiveStepsBar } from '../components/LiveStepsBar';

const TAG = 'ChatPage';
/** 首屏拉多少条（和安卓版对齐）。 */
const FIRST_PAGE: number = 50;
/** resync 时整份重拉的量。 */
const RESYNC_PAGE: number = 100;
/** 「加载更早」每次往前多少条。 */
const OLDER_PAGE: number = 30;
/** 心跳/连接状态的巡检间隔。 */
const BEAT_TICK: number = 15000;
/** 超过这么久没心跳就当掉线（心跳 15s 一拍）。 */
const BEAT_STALE: number = 45000;
/** 已读上报的节流间隔，别每个 chunk 都打一次。 */
const READ_GAP: number = 5000;

function toast(message: string): void {
  promptAction.showToast({ message: message, duration: 2500 });
}

function errorText(err: Object): string {
  // 403 permission-denied 的 required/granted 只在宿主的 error 对象里，
  // 原始 message 只有一句中文；这里翻成「缺哪一位、当前什么档位、去哪提权」。
  const denial: PermissionDenial | undefined = Permission.fromError(err);
  if (denial !== undefined) {
    return Permission.explain(denial);
  }
  if (err instanceof Error) {
    const text: string = err.message;
    return text.length > 0 ? text : '未知错误';
  }
  return String(err);
}

/** 审批/提问已被别处处理：409 + code='not-pending'。 */
function isNotPending(err: Object): boolean {
  return err instanceof RpcError && err.code === 'not-pending';
}

/** 从本轮分支出去的新会话：路由参数。 */
interface ChatForkParams {
  sessionId: string;
  title: string;
}

@Component
export struct ChatPage {
  nav: NavPathStack = new NavPathStack();
  sessionId: string = '';
  title: string = '';

  // ---- 页面状态（items 之外的都由页面自己维护）
  @State items: HistoryItem[] = [];
  @State approvals: ApprovalCard[] = [];
  @State questions: QuestionCard[] = [];
  @State running: boolean = false;
  @State linkState: string = 'connecting';
  @State queueCount: number = 0;
  @State hasMore: boolean = false;
  @State loadingMore: boolean = false;
  @State loaded: boolean = false;
  @State liveSteps: StepInfo[] = [];
  @State menuOpen: boolean = false;
  @State models: ModelChoice[] = [];
  @State lastBeatAt: number = 0;

  // 左侧会话抽屉（SideBarContainer.showSideBar）
  @State drawerOpen: boolean = false;
  @State drawerRows: SessionRow[] = [];
  private drawerLoading: boolean = false;
  private drawerLoaded: boolean = false;

  // ---- 非渲染态
  private handle: StreamHandle | undefined = undefined;
  private scroller: Scroller = new Scroller();
  private lastSeq: number = 0;
  private scrollTimer: number = -1;
  private beatTimer: number = -1;
  private readAt: number = 0;
  private resyncing: boolean = false;

  // ------------------------------------------------------------ 生命周期

  aboutToAppear(): void {
    this.beatTimer = setInterval(() => {
      this.checkBeat();
    }, BEAT_TICK);
    this.loadInitial();
  }

  aboutToDisappear(): void {
    if (this.beatTimer !== -1) {
      clearInterval(this.beatTimer);
      this.beatTimer = -1;
    }
    if (this.scrollTimer !== -1) {
      clearTimeout(this.scrollTimer);
      this.scrollTimer = -1;
    }
    if (this.handle !== undefined) {
      this.handle.close();
      this.handle = undefined;
    }
  }

  // ------------------------------------------------------------ 数据加载

  /** 首屏：拉历史 → 开流。历史失败也开流，让用户看到连接状态。 */
  private loadInitial(): void {
    this.loadMessages(FIRST_PAGE, 0).then((page: MessagesPage | undefined) => {
      if (page !== undefined) {
        this.applyPage(page);
      }
      this.openStream();
    });
  }

  /** 拉一页历史；失败返回 undefined（错误已 toast）。 */
  private async loadMessages(limit: number, beforeSeq: number): Promise<MessagesPage | undefined> {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      return undefined;
    }
    try {
      const page: MessagesPage = await api.messages(this.sessionId, limit, beforeSeq, 0);
      return page;
    } catch (err) {
      Logger.warn(`${TAG} 拉历史失败: ${errorText(err)}`);
      toast(`拉历史失败：${errorText(err)}`);
      return undefined;
    }
  }

  /** 整份替换（首屏与 resync 共用）。 */
  private applyPage(page: MessagesPage): void {
    this.items = ChatReducer.fromHistory(page.items);
    this.hasMore = page.hasMore;
    this.lastSeq = page.lastSeq > 0 ? page.lastSeq : ChatReducer.maxSeq(this.items);
    this.loaded = true;
    this.detectRunning();
    this.markRead();
    this.scrollToBottom();
  }

  /** 首屏猜一下是否在跑：最后一条 assistant 还挂着 running 就算。 */
  private detectRunning(): void {
    for (let i = this.items.length - 1; i >= 0; i--) {
      const item = this.items[i];
      if (item.kind !== ITEM_MESSAGE) {
        continue;
      }
      this.running = item.role === 'assistant' && item.state === 'running';
      return;
    }
    this.running = false;
  }

  /** 「加载更早」：按当前第一条的 seq 往前翻，结果插到头部，尽量保持可视位置。 */
  private loadEarlier(): void {
    if (this.loadingMore || !this.hasMore) {
      return;
    }
    const beforeSeq = ChatReducer.firstSeq(this.items);
    if (beforeSeq <= 0) {
      this.hasMore = false;
      return;
    }
    const keepKey = ChatReducer.firstKey(this.items);
    this.loadingMore = true;
    this.loadMessages(OLDER_PAGE, beforeSeq).then((page: MessagesPage | undefined) => {
      this.loadingMore = false;
      if (page === undefined) {
        return;
      }
      const merged = ChatReducer.mergeHistory(this.items, page.items);
      this.items = merged;
      this.hasMore = page.hasMore;
      const at = ChatReducer.indexOfKey(merged, keepKey);
      if (at > 0) {
        this.scroller.scrollToIndex(at);
      }
    });
  }

  /** resync：流要求重来，整份重拉，不关旧流（DshClient 自己会重连）。 */
  private resync(): void {
    if (this.resyncing) {
      return;
    }
    this.resyncing = true;
    this.loadMessages(RESYNC_PAGE, 0).then((page: MessagesPage | undefined) => {
      this.resyncing = false;
      if (page === undefined) {
        return;
      }
      this.approvals = [];
      this.questions = [];
      this.liveSteps = [];
      this.applyPage(page);
    });
  }

  private markRead(): void {
    const api = appState.api;
    if (api === undefined || this.lastSeq <= 0) {
      return;
    }
    const now = Date.now();
    if (now - this.readAt < READ_GAP) {
      return;
    }
    this.readAt = now;
    api.markRead(this.sessionId, this.lastSeq).catch((err: Error) => {
      Logger.warn(`${TAG} 标记已读失败: ${err.message}`);
    });
  }

  // ------------------------------------------------------------ 流

  private openStream(): void {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      this.linkState = 'stale';
      return;
    }
    if (this.handle !== undefined && !this.handle.closed) {
      this.handle.close();
    }
    const handlers: StreamHandlers = {
      onEvent: (payload: Record<string, Object>) => {
        this.onFrame(payload);
      },
      onState: (state: string, detail: string) => {
        this.onLinkState(state, detail);
      },
      onError: (message: string) => {
        this.linkState = 'stale';
        toast(message);
      }
    };
    try {
      this.handle = api.raw.openSessionStream(this.sessionId, this.lastSeq, handlers);
    } catch (err) {
      Logger.error(`${TAG} 开流失败: ${errorText(err)}`);
      toast(`开流失败：${errorText(err)}`);
      this.linkState = 'stale';
    }
  }

  private onLinkState(state: string, detail: string): void {
    this.linkState = state;
    if (detail.length > 0) {
      Logger.info(`${TAG} 流状态 ${state}: ${detail}`);
    }
  }

  /** 心跳巡检：久没心跳就把圆点降级成灰色。 */
  private checkBeat(): void {
    if (this.lastBeatAt <= 0) {
      return;
    }
    if (Date.now() - this.lastBeatAt > BEAT_STALE) {
      this.linkState = 'stale';
    }
  }

  /** 一帧业务数据。单帧解析失败不能把页面打崩，所以整体 try。 */
  private onFrame(payload: Record<string, Object>): void {
    try {
      const type = Parse.str(payload['type']);
      if (type === 'session/heartbeat') {
        this.lastBeatAt = Date.now();
        this.linkState = 'live';
        return;
      }
      if (type === 'session/queue') {
        this.queueCount = Parse.arr(payload['items']).length;
        return;
      }
      if (type === 'session/live-steps') {
        this.applyLiveSteps(payload);
        return;
      }
      if (type === 'session/resync-required') {
        Logger.info(`${TAG} 宿主要求 resync`);
        this.resync();
        return;
      }
      if (type === 'approval/requested') {
        this.addApproval(payload);
        return;
      }
      if (type === 'approval/resolved') {
        this.resolveApproval(Parse.str(payload['approvalId']), Parse.str(payload['outcome']));
        return;
      }
      if (type === 'question/requested') {
        this.addQuestion(payload);
        return;
      }
      if (type === 'question/resolved') {
        this.removeQuestion(Parse.str(payload['questionRpcId']));
        return;
      }
      if (type === 'session/event') {
        this.onHostEvent(Parse.obj(payload['event']));
      }
      this.applyFrame(payload);
    } catch (err) {
      Logger.warn(`${TAG} 帧处理失败: ${errorText(err)}`);
    }
  }

  /** session/event 里的宿主原始事件：先看轮边界与水位，再交给 reducer。 */
  private onHostEvent(ev: Record<string, Object>): void {
    const et = Parse.str(ev['type']);
    const seq = Parse.num(ev['seq']);
    if (seq > 0 && seq > this.lastSeq) {
      this.lastSeq = seq;
      this.markRead();
    }
    if (et === 'turn/start') {
      this.running = true;
      return;
    }
    if (et === 'turn/end') {
      this.running = false;
      this.liveSteps = [];
      return;
    }
    // 少数版本把审批/提问塞在 session/event 里（data 里才是正文），两种都兜住
    if (et === 'approval/requested') {
      const data = Parse.obj(ev['data']);
      this.addApproval(Parse.str(ev['approvalId']).length > 0 ? ev : data);
      return;
    }
    if (et === 'question/requested') {
      const data = Parse.obj(ev['data']);
      this.addQuestion(Parse.str(ev['rpcId']).length > 0 ? ev : data);
      return;
    }
  }

  private applyFrame(payload: Record<string, Object>): void {
    const next = ChatReducer.apply(this.items, payload);
    if (next !== this.items) {
      this.items = next;
      this.scrollToBottom();
    }
  }

  /** session/live-steps：full 为全量快照，否则按 key 增量替换。 */
  private applyLiveSteps(payload: Record<string, Object>): void {
    const full = Parse.bool(payload['full']);
    const raw = Parse.arr(payload['steps']);
    const incoming: StepInfo[] = [];
    for (let i = 0; i < raw.length; i++) {
      const el = Parse.obj(raw[i]);
      const inner: Record<string, Object> = el['step'] !== undefined ? Parse.obj(el['step']) : el;
      const step: StepInfo = Parse.step(inner);
      incoming.push(step);
    }
    if (full) {
      this.liveSteps = incoming;
      return;
    }
    const next: StepInfo[] = this.liveSteps.slice();
    for (let i = 0; i < incoming.length; i++) {
      const inc = incoming[i];
      let at = -1;
      for (let k = 0; k < next.length; k++) {
        if (next[k].kind === inc.kind && next[k].index === inc.index && next[k].callId === inc.callId) {
          at = k;
          break;
        }
      }
      if (at >= 0) {
        next[at] = inc;
      } else {
        next.push(inc);
      }
    }
    this.liveSteps = next;
  }

  // ------------------------------------------------------------ 审批 / 提问

  private addApproval(payload: Record<string, Object>): void {
    const approvalId = Parse.str(payload['approvalId']);
    if (approvalId.length === 0) {
      return;
    }
    let command = Parse.str(payload['command']);
    if (command.length === 0) {
      command = Parse.str(payload['fact']);
    }
    let reason = Parse.str(payload['reason']);
    if (reason.length === 0) {
      reason = Parse.str(payload['factHighlight']);
    }
    const card: ApprovalCard = {
      rpcId: Parse.str(payload['rpcId']),
      sessionId: Parse.str(payload['sessionId']),
      approvalId: approvalId,
      toolName: Parse.str(payload['toolName']),
      reason: reason,
      command: command,
      resolved: false,
      outcome: ''
    };
    const next: ApprovalCard[] = [];
    for (let i = 0; i < this.approvals.length; i++) {
      if (this.approvals[i].approvalId !== approvalId) {
        next.push(this.approvals[i]);
      }
    }
    next.push(card);
    this.approvals = next;
    this.scrollToBottom();
  }

  /** 置灰一张审批卡（不删，让用户看到结论）。 */
  private patchApproval(approvalId: string, outcome: string): void {
    const next: ApprovalCard[] = [];
    for (let i = 0; i < this.approvals.length; i++) {
      const src = this.approvals[i];
      if (src.approvalId !== approvalId) {
        next.push(src);
        continue;
      }
      const copy: ApprovalCard = {
        rpcId: src.rpcId,
        sessionId: src.sessionId,
        approvalId: src.approvalId,
        toolName: src.toolName,
        reason: src.reason,
        command: src.command,
        resolved: true,
        outcome: outcome
      };
      next.push(copy);
    }
    this.approvals = next;
  }

  private resolveApproval(approvalId: string, outcome: string): void {
    if (approvalId.length === 0) {
      return;
    }
    this.patchApproval(approvalId, outcome.length > 0 ? outcome : 'resolved');
  }

  private addQuestion(payload: Record<string, Object>): void {
    const rpcId = Parse.str(payload['rpcId']);
    if (rpcId.length === 0) {
      return;
    }
    const raw = Parse.arr(payload['questions']);
    const questions: QuestionItem[] = [];
    for (let i = 0; i < raw.length; i++) {
      questions.push(Parse.question(raw[i]));
    }
    const card: QuestionCard = {
      rpcId: rpcId,
      sessionId: Parse.str(payload['sessionId']),
      questions: questions,
      resolved: false
    };
    const next: QuestionCard[] = [];
    for (let i = 0; i < this.questions.length; i++) {
      if (this.questions[i].rpcId !== rpcId) {
        next.push(this.questions[i]);
      }
    }
    next.push(card);
    this.questions = next;
    this.scrollToBottom();
  }

  private removeQuestion(rpcId: string): void {
    const next: QuestionCard[] = [];
    for (let i = 0; i < this.questions.length; i++) {
      if (this.questions[i].rpcId !== rpcId) {
        next.push(this.questions[i]);
      }
    }
    this.questions = next;
  }

  private respondApproval(card: ApprovalCard, outcome: string): void {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      return;
    }
    api.respondApproval(card, outcome, '').then(() => {
      this.patchApproval(card.approvalId, outcome);
    }).catch((err: Error) => {
      if (isNotPending(err)) {
        this.patchApproval(card.approvalId, 'invalid');
        toast('这张卡已失效，请回电脑端处理');
        return;
      }
      toast(`审批提交失败：${errorText(err)}`);
    });
  }

  private respondQuestion(card: QuestionCard, answers: Object[]): void {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      return;
    }
    api.respondQuestion(card, answers).then(() => {
      this.removeQuestion(card.rpcId);
    }).catch((err: Error) => {
      if (isNotPending(err)) {
        this.removeQuestion(card.rpcId);
        toast('这张卡已失效，请回电脑端处理');
        return;
      }
      toast(`回答提交失败：${errorText(err)}`);
    });
  }

  // ------------------------------------------------------------ 发送 / 停止

  private send(text: string, clientMessageId: string): void {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      return;
    }
    const queued: boolean = this.running;
    this.items = ChatReducer.appendUserDraft(this.items, text, clientMessageId);
    this.running = true;
    this.scrollToBottom();
    api.sendText(this.sessionId, text, clientMessageId, queued ? 'queue' : '').catch((err: Error) => {
      this.items = ChatReducer.markFailed(this.items, clientMessageId);
      this.running = false;
      toast(`发送失败：${errorText(err)}`);
    });
  }

  private stopTurn(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    api.stop(this.sessionId).then(() => {
      this.running = false;
    }).catch((err: Error) => {
      toast(`停止失败：${errorText(err)}`);
    });
  }

  // ------------------------------------------------------------ 会话操作

  /** 从当前这一轮（lastSeq）分出分支会话。 */
  private forkHere(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.menuOpen = false;
    api.fork(this.sessionId, this.lastSeq).then((newId: string) => {
      if (newId.length === 0) {
        toast('宿主没有返回新会话');
        return;
      }
      toast('已分出分支会话');
      const params: ChatForkParams = { sessionId: newId, title: `${this.title} · 分支` };
      this.nav.pushPathByName('chat', params);
    }).catch((err: Error) => {
      toast(`分支失败：${errorText(err)}`);
    });
  }

  private pinHere(pinned: boolean): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.menuOpen = false;
    api.pinSession(this.sessionId, pinned).then(() => {
      toast(pinned ? '已置顶' : '已取消置顶');
    }).catch((err: Error) => {
      toast(`置顶失败：${errorText(err)}`);
    });
  }

  private archiveHere(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    this.menuOpen = false;
    api.archiveSession(this.sessionId, true).then(() => {
      toast('已归档');
      this.nav.pop();
    }).catch((err: Error) => {
      toast(`归档失败：${errorText(err)}`);
    });
  }

  // ------------------------------------------------------------ 模型

  private loadModels(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    api.models(this.sessionId).then((list: ModelChoice[]) => {
      this.models = list;
    }).catch((err: Error) => {
      toast(`拉模型列表失败：${errorText(err)}`);
    });
  }

  private pickModel(model: ModelChoice): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    api.selectModel(this.sessionId, model.provider, model.model, '').then(() => {
      this.menuOpen = false;
      toast(`已切到 ${model.name.length > 0 ? model.name : model.model}`);
    }).catch((err: Error) => {
      toast(`切换模型失败：${errorText(err)}`);
    });
  }

  // ------------------------------------------------------------ 小工具

  private scrollToBottom(): void {
    if (this.scrollTimer !== -1) {
      clearTimeout(this.scrollTimer);
    }
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1;
      try {
        this.scroller.scrollEdge(Edge.Bottom);
      } catch (err) {
        // 列表还没挂上 scroller 时会抛，忽略
      }
    }, 40);
  }

  private dotColor(): ResourceColor {
    if (this.linkState === 'live') {
      return Theme.success;
    }
    if (this.linkState === 'connecting' || this.linkState === 'reconnecting') {
      return Theme.warn;
    }
    return Theme.textFaint;
  }

  private linkLabel(): string {
    if (this.linkState === 'live') {
      return '已连接';
    }
    if (this.linkState === 'reconnecting') {
      return '重连中';
    }
    if (this.linkState === 'connecting') {
      return '连接中';
    }
    return '离线';
  }

  // ------------------------------------------------------------ 视图

  // ------------------------------------------------------------ 左侧会话抽屉

  private toggleDrawer(): void {
    const next: boolean = !this.drawerOpen;
    animateTo({ duration: Theme.motionBase, curve: Curve.FastOutSlowIn }, () => {
      this.drawerOpen = next;
    });
    if (next && !this.drawerLoaded) {
      this.loadDrawerRows();
    }
  }

  private closeDrawer(): void {
    if (!this.drawerOpen) {
      return;
    }
    animateTo({ duration: Theme.motionFast, curve: Curve.FastOutSlowIn }, () => {
      this.drawerOpen = false;
    });
  }

  /** 抽屉第一次展开时才拉会话列表：进来只发一条请求。 */
  private async loadDrawerRows(): Promise<void> {
    const api = appState.api;
    if (api === undefined || this.drawerLoading) {
      return;
    }
    this.drawerLoading = true;
    try {
      const page: SessionsPage = await api.sessions(false, 0, 30);
      this.drawerRows = page.items.filter((row: SessionRow): boolean => row.parentSessionId.length === 0);
      this.drawerLoaded = true;
    } catch (err) {
      Logger.warn(TAG, `抽屉里的会话列表拉取失败：${errorText(err)}`);
    } finally {
      this.drawerLoading = false;
    }
  }

  /** 换成另一个会话：整页替换，避免返回时还要一层层退。 */
  private openSession(row: SessionRow): void {
    this.closeDrawer();
    if (row.sessionId === this.sessionId) {
      return;
    }
    this.nav.replacePathByName('chat', { sessionId: row.sessionId, title: row.title });
  }

  @Builder
  drawerSessionRow(row: SessionRow) {
    Column() {
      Row() {
        if (row.running) {
          Circle()
            .width(8)
            .height(8)
            .fill(Theme.accent)
            .margin({ right: 6 })
        }
        Text(row.title.length > 0 ? row.title : '未命名会话')
          .fontSize(Theme.fontBody)
          .fontColor(row.sessionId === this.sessionId ? Theme.accent : Theme.text)
          .fontWeight(row.sessionId === this.sessionId ? FontWeight.Medium : FontWeight.Normal)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')

      if (row.previewText.length > 0) {
        Text(row.previewText)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.textFaint)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: 2 })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .stateStyles({ pressed: { .opacity(0.6) } })
    .onClick(() => {
      this.openSession(row);
    })
  }

  @Builder
  drawerPane() {
    Column() {
      Row() {
        Text('会话')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.textDim])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('收起会话列表')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.closeDrawer();
          })
      }
      .width('100%')
      .height(Theme.topBarHeight)
      .alignItems(VerticalAlign.Center)

      Text(this.drawerRows.length > 0 ? `共 ${this.drawerRows.length} 个会话` : '正在加载会话…')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.textFaint)
        .width('100%')
        .padding({ bottom: Theme.gapSm })

      Divider().color(Theme.divider).strokeWidth(0.5)

      List() {
        ForEach(this.drawerRows, (row: SessionRow) => {
          ListItem() {
            this.drawerSessionRow(row)
          }
        }, (row: SessionRow) => row.sessionId)
      }
      .layoutWeight(1)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)

      Divider().color(Theme.divider).strokeWidth(0.5)

      Row() {
        SymbolGlyph(Icons.back)
          .fontSize(Theme.iconSize)
          .fontColor([Theme.textDim])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
        Text('返回会话列表')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.text)
          .layoutWeight(1)
      }
      .width('100%')
      .height(Theme.rowHeight)
      .alignItems(VerticalAlign.Center)
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.closeDrawer();
        this.nav.pop();
      })
    }
    .width('100%')
    .height('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm })
    .backgroundColor(Theme.surface)
  }

  @Builder
  topBar() {
    Row() {
      SymbolGlyph(Icons.back)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.text])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('返回')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.nav.pop();
        })
      SymbolGlyph(Icons.menu)
        .fontSize(Theme.iconSize)
        .fontColor([this.drawerOpen ? Theme.accent : Theme.text])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText(this.drawerOpen ? '收起会话列表' : '打开会话列表')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.toggleDrawer();
        })
      Column() {
        Text(this.title.length > 0 ? this.title : '会话')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row() {
          Circle()
            .width(8)
            .height(8)
            .fill(this.dotColor())
          Text(this.linkLabel())
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.textFaint)
            .margin({ left: 4 })
          if (this.running) {
            Text('· 运行中')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.accent)
          }
        }
        .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: 4, right: 4 })

      SymbolGlyph(Icons.more)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.text])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('更多操作')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.menuOpen = !this.menuOpen;
          if (this.menuOpen) {
            this.loadModels();
          }
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .backgroundColor(Theme.surface)
    .border({ width: { bottom: 0.5 }, color: Theme.divider })
  }

  @Builder
  menuRow(icon: Resource, label: string, hot: boolean) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([hot ? Theme.danger : Theme.iconDim])
        .margin({ right: Theme.gap })
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontColor(hot ? Theme.danger : Theme.text)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: 12, bottom: 12 })
  }

  /** 顶栏「更多」：约 12 项操作 + 模型列表，内容多且有标题，用系统半模态承载。 */
  @Builder
  menuSheet() {
    Scroll() {
      Column() {
        Text('会话操作')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.text)
          .width('100%')
          .padding({ top: Theme.gapLg, bottom: Theme.gapSm })
          .textAlign(TextAlign.Start)
      Row() {
        this.menuRow(Icons.stop, '停止本轮', true)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        this.stopTurn();
      })
      Row() {
        this.menuRow(Icons.refresh, '刷新历史', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        this.resync();
      })
      Row() {
        this.menuRow(Icons.fork, '从本轮分出分支', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.forkHere();
      })
      Row() {
        this.menuRow(Icons.pin, '置顶会话', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.pinHere(true);
      })
      Row() {
        this.menuRow(Icons.pin, '取消置顶', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.pinHere(false);
      })
      Row() {
        this.menuRow(Icons.archive, '归档会话（从列表隐藏）', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.archiveHere();
      })
      Divider()
        .color(Theme.divider)
        .margin({ top: 4, bottom: 4 })
      Row() {
        this.menuRow(Icons.person, '子代理（看进度 / 打断 / 补话）', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        const sub: Record<string, string> = { 'sessionId': this.sessionId };
        this.nav.pushPathByName('subagents', sub);
      })
      Row() {
        this.menuRow(Icons.clock, '这个会话的定时任务', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        const sch: Record<string, string> = { 'sessionId': this.sessionId };
        this.nav.pushPathByName('schedules', sch);
      })
      Row() {
        this.menuRow(Icons.grid, '模型与渠道', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        const mdl: Record<string, string> = { 'sessionId': this.sessionId };
        this.nav.pushPathByName('models', mdl);
      })
      Row() {
        this.menuRow(Icons.folder, '工作区文件', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        this.nav.pushPathByName('files', '');
      })
      Row() {
        this.menuRow(Icons.git, 'Git', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        this.nav.pushPathByName('git', '');
      })
      Divider()
        .color(Theme.divider)
        .margin({ top: 4, bottom: 4 })
      Row() {
        this.menuRow(Icons.close, '关闭会话', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
      .onClick(() => {
        this.menuOpen = false;
        this.nav.pop();
      })
      if (this.models.length > 0) {
        Divider()
          .color(Theme.divider)
          .margin({ top: 4, bottom: 4 })
        Text('切换模型')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.textFaint)
          .width('100%')
          .padding({ top: Theme.gapXs, bottom: Theme.gapXs })
        ForEach(this.models, (model: ModelChoice, index: number) => {
          Row() {
            Column() {
              Text(model.name.length > 0 ? model.name : model.model)
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.text)
                .width('100%')
              Text(`${model.provider}/${model.model}`)
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.textFaint)
                .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
          .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
          .onClick(() => {
            this.pickModel(model);
          })
        }, (model: ModelChoice, index: number) => `${model.provider}/${model.model}`)
      }
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gapLg })
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  noticeLine(text: string, color: ResourceColor) {
    Row() {
      Text(text)
        .fontSize(Theme.fontTiny)
        .fontColor(color)
        .textAlign(TextAlign.Center)
        .width('100%')
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 6 })
  }

  @Builder
  errorLine(item: HistoryItem) {
    Column() {
      Text(item.errorMessage.length > 0 ? item.errorMessage : '本轮出错了')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.danger)
        .width('100%')
        .maxLines(4)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (item.errorCode.length > 0) {
        Text(item.errorCode)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.textFaint)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 2 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(Theme.surfaceAlt)
    .borderRadius(Theme.radiusSm)
    .border({ width: 1, color: Theme.danger })
    .margin({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 6 })
  }

  @Builder
  messageRow(item: HistoryItem) {
    if (item.kind === ITEM_MESSAGE) {
      MessageBubble({ item: item })
    } else if (item.kind === ITEM_COMPACTION) {
      this.noticeLine(item.summary.length > 0 ? `上下文已压缩 · ${item.summary}` : '上下文已压缩，更早的细节被收起', Theme.textFaint)
    } else if (item.kind === ITEM_COMMAND) {
      this.noticeLine(item.state === 'running' ? '命令 执行中…' : '命令 已完成', Theme.textDim)
    } else if (item.kind === ITEM_TURN_ERROR) {
      this.errorLine(item)
    } else if (item.kind === ITEM_MAX_TOKENS) {
      this.noticeLine('本轮输出达到上限，被截断了', Theme.warn)
    } else if (item.kind === ITEM_TURN_ABORTED) {
      this.noticeLine('本轮已中止', Theme.textFaint)
    } else if (item.kind === ITEM_QUESTION_REPLY) {
      this.noticeLine(item.text.length > 0 ? item.text : '已提交回答', Theme.textDim)
    }
  }

  @Builder
  messageList() {
    List({ scroller: this.scroller }) {
      if (this.hasMore) {
        ListItem() {
          Row() {
            Text(this.loadingMore ? '加载中…' : '加载更早')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.accent)
          }
          .width('100%')
          .constraintSize({ minHeight: Theme.rowHeight })
          .justifyContent(FlexAlign.Center)
          .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })
          .onClick(() => {
            this.loadEarlier();
          })
        }
      }
      ForEach(this.items, (item: HistoryItem) => {
        ListItem() {
          this.messageRow(item)
        }
      }, (item: HistoryItem) => ChatReducer.rowKey(item))
      ForEach(this.approvals, (card: ApprovalCard) => {
        ListItem() {
          ApprovalCardView({
            card: card,
            onRespond: (outcome: string) => {
              this.respondApproval(card, outcome);
            }
          })
        }
      }, (card: ApprovalCard) => `${card.approvalId}:${card.resolved ? card.outcome : 'pending'}`)
      ForEach(this.questions, (card: QuestionCard) => {
        ListItem() {
          QuestionCardView({
            card: card,
            onSubmit: (answers: Object[]) => {
              this.respondQuestion(card, answers);
            }
          })
        }
      }, (card: QuestionCard) => `${card.rpcId}:${card.resolved ? 'r' : 'p'}`)
      if (this.loaded && this.items.length === 0 && this.approvals.length === 0 && this.questions.length === 0) {
        ListItem() {
          Column() {
            Text('还没有消息')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.textDim)
            Text('在下面输入框里跟电脑上的 dsh 说点什么')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.textFaint)
              .margin({ top: 6 })
          }
          .width('100%')
          .height(160)
          .justifyContent(FlexAlign.Center)
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ top: 6, bottom: 6 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .onScrollIndex((start: number, end: number) => {
      // 滚到顶自动翻页，省一次点击
      if (start === 0 && this.hasMore && !this.loadingMore) {
        this.loadEarlier();
      }
    })
  }

  build() {
    SideBarContainer(SideBarContainerType.Overlay) {
      this.drawerPane()

      Stack() {
      // 背景层：铺满到状态栏 / 手势条下面，内容自身保持默认安全区避让。
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bg)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.topBar()
        this.messageList()
        if (this.running && this.liveSteps.length > 0) {
          LiveStepsBar({ steps: this.liveSteps })
        }
        ChatComposer({
          running: this.running,
          queueCount: this.queueCount,
          disabled: this.linkState === 'stale',
          onSend: (text: string, clientMessageId: string) => {
            this.send(text, clientMessageId);
          },
          onStop: () => {
            this.stopTurn();
          }
        })
      }
      .width('100%')
      .height('100%')

      if (this.drawerOpen) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Theme.scrim)
          .onClick(() => {
            this.closeDrawer();
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
    .bindSheet($$this.menuOpen, this.menuSheet(), {
      height: SheetSize.MEDIUM,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.surface,
      onDisappear: () => {
        this.menuOpen = false;
      }
    })
    }
    .showSideBar(this.drawerOpen)
    .sideBarPosition(SideBarPosition.Start)
    .sideBarWidth(280)
    .minSideBarWidth(240)
    .maxSideBarWidth(320)
    .autoHide(false)
    .showControlButton(false)
    .divider({ strokeWidth: 0.5, color: Theme.divider })
    .onChange((value: boolean) => {
      this.drawerOpen = value;
    })
    .width('100%')
    .height('100%')
  }
}