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
import { curves, LengthMetrics, promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { ToastHub } from '../common/ToastHub';
import { Onboarding } from '../common/Onboarding';
import { Icons } from '../common/Icons';
import { ReadMark } from '../common/ReadMark';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import {
  ApprovalCard,
  HistoryItem,
  MessagesPage,
  ModelCatalog,
  ModelChoice,
  Parse,
  QuestionCard,
  QuestionItem,
  Block,
  SessionDetail,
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
import { StepDetail } from '../service/ApiService';
import { MessageBubble } from '../components/MessageBubble';
import { ApprovalCardView } from '../components/ApprovalCardView';
import { QuestionCardView } from '../components/QuestionCardView';
import { ChatComposer } from '../components/ChatComposer';
import { SkeletonBubbles, ShimmerLine } from '../components/Skeleton';
import { LiveStepsBar } from '../components/LiveStepsBar';
import { WorkbenchDrawer } from '../components/WorkbenchDrawer';
import { apiExtras, SubagentCatalog, SubagentRow } from '../service/ApiExtras';
import { ApiComposer, GoalSnapshot } from '../service/ApiComposer';
import { LastSession } from '../common/LastSession';

const TAG = 'ChatPage';
/** 首屏拉多少条（和安卓版对齐）。 */
const FIRST_PAGE: number = 50;
/** resync 时整份重拉的量。 */
const RESYNC_PAGE: number = 100;
/** 「加载更早」每次往前多少条。 */
const OLDER_PAGE: number = 30;
/** 心跳/连接状态的巡检间隔。 */
const BEAT_TICK: number = 15000;
/** 左侧抽屉宽度（对齐安卓版的 drawerWidth）。 */
const DRAWER_WIDTH: number = 300;
/** 左边缘跟手展开的感应带宽度（安卓版 EdgeRail 同款做法）。 */
const EDGE_RAIL: number = 20;
/** 导轨上那颗「凸耳」（安卓 EDGE_RAIL_LOBE_RADIUS 的直径版）：齿轮按钮 + 环形进度的载体。 */
const RAIL_LOBE: number = 30;
/** 凸耳在导轨上的纵向位置（距顶），让它可以被拇指够到。 */
const RAIL_LOBE_TOP: number = 240;
/** 导轨中心线的 x（vp）：凸耳圆心也放这里，视觉上像一颗挂在导轨上的扣。 */
const RAIL_CENTER: number = 15;
/** 扇形菜单的展开半径（安卓 FAN_RADIUS 的鸿蒙版）。 */
const FAN_RADIUS: number = 108;
/** 扇形每一项的占位宽度（圆形钮 44 + 左右各 22 的点击留白）。 */
const FAN_ITEM: number = 88;
// 会话头几何照 DSH ConversationRoot：76 = 10 上内距 + 30 标题行 + 10 页签间距 + 25 视图行
const HEADER_H: number = 76;
const HEADER_PAD_TOP: number = 10;
const TITLE_ROW_H: number = 30;
const TABS_GAP_TOP: number = 10;
const VIEW_TAB_H: number = 25;
// DSH 只有「对话」是一个频道；统计、轨迹那些在电脑上是面板，不塞进手机页签
const VIEWS: string[] = ['对话'];
/** 扇形菜单各项的角度（度，从 +x 轴量起）：-62° ~ +62° 摊在右侧。 */
const FAN_ANGLES: number[] = [-47, -16, 16, 47];
/** 宿主指纹的轮询周期（毫秒）：appState 不是 @State，只能靠轮询发现变化。 */
const HOST_TICK: number = 1000;
/** 右侧轮次横杠：热区 16×16、2vp 间距，和 DSH 的 TURN_SPACING 一个量级。 */
const RAIL_HIT: number = 24;
const RAIL_MARK_H: number = 16;
const RAIL_MARK_GAP: number = 2;
/** 按住横杠时弹出的指令提示卡（DSH 是 `.preview`：宽 min(300, 100cqw-120)、高 ≤100）。 */
const RAIL_CARD_W: number = 260;
const RAIL_CARD_GAP: number = 10;
/** 轨道顶边距（和顶栏留出呼吸位）。 */
const RAIL_TOP: number = 20;
/** 轨道多高之内整条铺开，超了就在框内滚动（DSH `max-height: min(band - 64, 420)`）。 */
const RAIL_MAX_H: number = 420;
const RAIL_BAND_GAP: number = 64;
/** 轨道上下留白（DSH `RAIL_INSET_PX = 6`）与两端渐隐带（DSH `FADE_PX = 24`）。 */
const RAIL_INSET: number = 6;
const RAIL_FADE: number = 24;
/** 相邻两根横杠的节距：16 高的热区 + 2 的缝（DSH 是固定 10px 一节）。 */
const RAIL_PITCH: number = RAIL_MARK_H + RAIL_MARK_GAP;
/** 超过这么久没心跳就当掉线（心跳 15s 一拍）。 */
const BEAT_STALE: number = 45000;
/** 已读上报的节流间隔，别每个 chunk 都打一次。 */
const READ_GAP: number = 5000;

function toast(message: string): void {
  // 走全局提示栈（对齐安卓版 ToastStack）：同一时刻可叠几条、样式与界面统一。
  ToastHub.push(message);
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

/** 宿主 `session/jobs` 帧里的一条后台任务（宿主 jobs.js 收敛后的形状）。 */
interface JobRow {
  id: string;
  kind: string;
  label: string;
  status: string;
  startedAt: number;
  detail: string;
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
  /** 半模态：整页只有一个 bindSheet（嵌套挂多个会留下残留遮罩），用 sheetKind 分发内容。 */
  @State sheetOpen: boolean = false;
  @State sheetKind: string = '';
  @State models: ModelChoice[] = [];
  @State currentModel: string = '';
  /** 当前模型的 provider/model/推理档位（安卓版把档位放在模型面板里做滑块）。 */
  @State currentProvider: string = '';
  @State currentModelId: string = '';
  @State currentEffort: string = '';
  @State currentEfforts: string[] = [];
  @State currentEffortNames: string[] = [];
  @State lastBeatAt: number = 0;

  // 一步的过程详情（参数 / 输出 / 思考全文）。手机线路上这些正文被宿主的 wire-cut 砍掉了，
  // 安卓版也是「点开某一步才打 /session/step」；所以这里是按需取，不在消息里预取。
  @State stepLoading: boolean = false;
  @State stepError: string = '';
  @State stepKind: string = '';
  @State stepTitle: string = '';
  @State stepState: string = '';
  @State stepArgs: string = '';
  @State stepOutput: string = '';
  @State stepDiff: string = '';
  @State stepTruncated: boolean = false;

  /** 宿主集合变化的广播（AppState 在配对 / 切换设备 / 解绑后 +1）：订阅它让工作台跟着刷新。 */
  @StorageLink('hostTick') @Watch('onHostTick') hostTick: number = 0;

  // 左侧工作台抽屉：进度 0..1 由手势/动画驱动，遮罩透明度与面板位移都读它
  // （安卓版的做法是 DrawerDimLayer 跟着手势 interpolate，而不是一次性开关）
  @State drawerOpen: boolean = false;
  @State drawerProgress: number = 0;

  // 新手引导（安卓版 SwipeHintOverlay）：第一次进工作台时告诉用户「从左边缘往右滑」。
  // 拉开一次抽屉或点「知道了」就记进 preferences，之后不再出现。
  /** 扇形快捷菜单是否展开（安卓 FanLauncherMenu）。 */
  @State fanOpen: boolean = false;
  @State viewIndex: number = 0;
  /** 0..1 展开进度：位移、缩放、透明度都读它。 */
  @State fanProgress: number = 0;
  @State hintVisible: boolean = false;
  @State hintPulse: boolean = false;
  private hintTimer: number = -1;
  /** 抽屉自己的刷新计数：会话被新建 / 改名 / 归档后 +1，让它重新拉一次。 */
  @State drawerTick: number = 0;
  /** 当前会话：工作台在原地切换，不再压路由栈。 */
  @State activeId: string = '';
  @State activeTitle: string = '';
  /** 当前会话的工作目录（宿主 /session 里给的 cwd）：右上角「⋯」里的 Git 要用它定位仓库。 */
  @State activeCwd: string = '';
  /** 本次进来时「上次读到」的位置（seq），0 表示没记过。 */
  @State readMarkSeq: number = 0;
  /** 「上次看到这儿」分隔条插在 items 里的下标；-1 表示不显示。 */
  @State markIndex: number = -1;
  /** 每条用户提问在 List 里的下标（右侧轮次导航用；已算上「加载更早」那一项）。 */
  @State turnAnchors: number[] = [];
  /** 当前停在第一屏的那一轮（下标指向 turnAnchors）。 */
  @State activeTurn: number = 0;
  /** 手指按住 / 鼠标悬停的那一根横杠（下标指向 turnAnchors）；-1 表示不出提示卡。 */
  @State railPreview: number = -1;
  /** 消息区实测高度与提示卡实测高度：用来把提示卡夹在可视区，别顶出上下边。 */
  @State railAreaH: number = 0;
  /** 消息区宽度（vp）：宽屏时内容列按 760 居中，不让一行长到 1200。 */
  @State railAreaW: number = 0;
  @State railCardH: number = 0;
  /** 轨道框内已经滚掉多少（框内滚动时提示卡要跟着横杠一起走）。 */
  @State railScrollY: number = 0;
  // 新建会话：工作区行尾的「＋」直接在那个目录建，不再弹路径面板
  @State creating: boolean = false;
  // 输入卡上方那一行：子代理 + 后台任务
  @State jobs: JobRow[] = [];
  @State subagents: SubagentRow[] = [];
  @State tasksLoading: boolean = false;
  // 目标条（DSH 的 GoalBar）：dock 在输入卡上方，目标不存在 / 已完成时整条不画
  @State goal: GoalSnapshot | undefined = undefined;
  @State goalBusy: boolean = false;
  @State goalError: string = '';
  @State goalEditing: boolean = false;
  @State goalDraft: string = '';

  // ---- 非渲染态
  private handle: StreamHandle | undefined = undefined;
  private scroller: Scroller = new Scroller();
  /** 轮次轨道的内部滚动器：横杠多到超过可视带时框内滚，不往上下溢出。 */
  private railScroller: Scroller = new Scroller();
  private lastSeq: number = 0;
  private scrollTimer: number = -1;
  private beatTimer: number = -1;
  private readAt: number = 0;
  private resyncing: boolean = false;
  /** 上一次算出的宿主指纹（''=没有配对任何电脑）；@State 让欢迎页跟着重算。 */
  @State hostSig: string = '';
  /** 是否已经配对过：welcomeView 的按钮分支必须挂在 @State 上才会跟着换（appState 不是状态）。 */
  @State hostReady: boolean = false;
  private hostTimer: number = -1;
  /** 当前宿主的 instanceId：变了说明切了设备，旧会话 id 不再属于这台电脑。 */
  private activeInstance: string = '';

  // ------------------------------------------------------------ 生命周期

  aboutToAppear(): void {
    this.beatTimer = setInterval(() => {
      this.checkBeat();
    }, BEAT_TICK);
    // 宿主的增删改都写在 appState 里（普通对象，改了不会重绘）：
    // 轮询指纹，配对成功回到工作台时立刻变成设备名与新建 / 选择按钮。
    this.hostSig = this.hostSignature();
    this.hostReady = appState.hasHost();
    this.activeInstance = this.activeInstanceId();
    this.hostTimer = setInterval(() => {
      this.watchHost();
    }, HOST_TICK);
    // 带 sessionId 进来（从「全部会话」里点开的）就用它；
    // 工作台根页面不带参数，那就恢复上次那条，没有就停在欢迎页。
    if (this.sessionId.length > 0) {
      this.activeId = this.sessionId;
      this.activeTitle = this.title;
      LastSession.set(this.activeId);
      this.loadInitial();
    } else {
      const last: string = LastSession.get();
      if (last.length > 0) {
        this.activeId = last;
        this.refreshActiveTitle();
        this.loadInitial();
      }
    }
    // 新手引导只在工作台根页面（不带 sessionId）弹一次
    this.hintVisible = this.sessionId.length === 0 && !Onboarding.hintSeen('drawer');
    if (this.hintVisible) {
      this.hintTimer = setInterval(() => {
        this.hintPulse = !this.hintPulse;
      }, 700);
    }
  }

  aboutToDisappear(): void {
    this.saveReadMark();
    if (this.beatTimer !== -1) {
      clearInterval(this.beatTimer);
      this.beatTimer = -1;
    }
    if (this.hostTimer !== -1) {
      clearInterval(this.hostTimer);
      this.hostTimer = -1;
    }
    if (this.hintTimer !== -1) {
      clearInterval(this.hintTimer);
      this.hintTimer = -1;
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
    this.loadCwd();
    // 冷启动恢复上次会话时也要读一次模型清单（switchToSession 只在换会话时走）
    this.loadModels();
    // 冷启动恢复上次会话时也要读一次目标投影（switchToSession 只在换会话时走）
    this.loadGoal();
    this.loadMessages(FIRST_PAGE, 0).then((page: MessagesPage | undefined) => {
      if (this.activeId.length === 0) {
        // 会话在宿主侧已经没了：不再开流，停在欢迎页。
        return;
      }
      if (page !== undefined) {
        this.applyPage(page);
      }
      this.openStream();
    });
  }

  /**
   * 上次读到的那条之后的第一条，用来插「上次看到这儿」分隔条；没记过或已经读到最新就返回 -1。
   *
   * 安卓版在会话里画一条「上次看到这儿 · 点一下跳过去」，位置就是这么算出来的：
   * 记的是宿主给的全局 seq，所以翻页、补拉、重进会话都对得上。
   */
  private markIndexOf(markSeq: number): number {
    if (markSeq <= 0) {
      return -1;
    }
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].seq > markSeq) {
        return i;
      }
    }
    return -1;
  }

  /** 记住这个会话读到哪儿了（离开会话时写，下次进来才知道分隔条插在哪）。 */
  private saveReadMark(): void {
    if (this.activeId.length > 0 && this.lastSeq > 0) {
      ReadMark.set(this.activeId, this.lastSeq);
    }
  }

  /**
   * 取当前会话的工作目录。
   *
   * 会话列表里的 SessionRow 也带 cwd，但工作台根页是「恢复上次会话」进来的、手里只有 id，
   * 所以统一走一次 GET /session 拿权威的 cwd；拉不到就把 activeCwd 清空，菜单里的 Git 会退化成「自己选目录」。
   */
  /**
   * 输入卡上方那行统计（对齐 DSH 的 StatsPills / ContextMeter）：
   * 取最近一条助手消息的用量（`↑入 ↓出 · 缓存命中 N%`），没有就空着占位。
   */
  private composerStats(): string {
    for (let i = this.items.length - 1; i >= 0; i--) {
      const item: HistoryItem = this.items[i];
      if (item.kind === ITEM_MESSAGE && item.role === 'assistant' && item.usageText.length > 0) {
        return item.usageText;
      }
    }
    return '';
  }

  /**
   * 重算右侧轮次导航的锚点：每条 user 消息一根小横杠。
   * 下标是 List 里的真实位置（`hasMore` 时开头多一条「加载更早」）。
   */
  private rebuildTurns(): void {
    this.railPreview = -1;
    const offset: number = this.hasMore ? 1 : 0;
    const list: number[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const item: HistoryItem = this.items[i];
      if (item.kind === ITEM_MESSAGE && item.role === 'user') {
        list.push(i + offset);
      }
    }
    this.turnAnchors = list;
    this.activeTurn = list.length > 0 ? list.length - 1 : 0;
  }

  /** 点右侧小横杠：滚到那一轮提问，并把高亮挪过去。 */
  private jumpToTurn(index: number): void {
    if (index < 0 || index >= this.turnAnchors.length) {
      return;
    }
    this.activeTurn = index;
    this.scroller.scrollToIndex(this.turnAnchors[index]);
    this.railFollow(index);
  }

  /** 抬起手指后让提示卡再留一会儿，够看清一行指令 + 三行回复。 */
  private laterRailPreviewOff(index: number): void {
    setTimeout(() => {
      if (this.railPreview === index) {
        this.railPreview = -1;
      }
    }, 1200);
  }

  /** 横杠下标 → 那一轮的用户指令（提示卡第一行，照 DSH 的 previewPrompt）。 */
  private turnPrompt(index: number): string {
    if (index < 0 || index >= this.turnAnchors.length) {
      return '';
    }
    const at: number = this.turnAnchors[index] - (this.hasMore ? 1 : 0);
    if (at < 0 || at >= this.items.length) {
      return '';
    }
    const item: HistoryItem = this.items[at];
    const flat: string = item.text.split('\r').join(' ').split('\n').join(' ').trim();
    if (flat.length > 0) {
      return flat;
    }
    if (item.images.length > 0) {
      return '[图片]';
    }
    return `第 ${index + 1} 轮提问`;
  }

  /** 那一轮的回复首段（提示卡第二块，照 DSH 的 previewResponse）。 */
  private turnReply(index: number): string {
    if (index < 0 || index >= this.turnAnchors.length) {
      return '';
    }
    const offset: number = this.hasMore ? 1 : 0;
    const start: number = this.turnAnchors[index] - offset + 1;
    const end: number = index + 1 < this.turnAnchors.length
      ? this.turnAnchors[index + 1] - offset : this.items.length;
    for (let i = start; i < end; i++) {
      if (i < 0 || i >= this.items.length) {
        continue;
      }
      const item: HistoryItem = this.items[i];
      if (item.kind === ITEM_MESSAGE && item.role === 'assistant') {
        const flat: string = item.text.split('\r').join(' ').split('\n').join(' ').trim();
        if (flat.length > 0) {
          return flat;
        }
      }
    }
    return '';
  }

  /** 轨道可见带的高度：DSH 的 `max-height: min(max(0, band - 64px), 420px)`。 */
  private railBandH(): number {
    const band: number = this.railAreaH - RAIL_BAND_GAP;
    if (band <= 0) {
      return 0;
    }
    return band > RAIL_MAX_H ? RAIL_MAX_H : band;
  }

  /** 轨道的完整内容高（横杠 + 上下留白）。 */
  private railContentH(): number {
    const n: number = this.turnAnchors.length;
    if (n === 0) {
      return 0;
    }
    return n * RAIL_PITCH - RAIL_MARK_GAP + RAIL_INSET * 2;
  }

  /** 轨道框的实际高度：装得下就铺满，装不下就取带宽上限（之后框内滚）。 */
  private railViewH(): number {
    const content: number = this.railContentH();
    const cap: number = this.railBandH();
    if (cap <= 0) {
      return content;
    }
    return content > cap ? cap : content;
  }

  /** 横杠是不是已经多到要框内滚动。 */
  private railOverflow(): boolean {
    const cap: number = this.railBandH();
    return cap > 0 && this.railContentH() > cap;
  }

  /**
   * 让某一根横杠落在两端渐隐带之间：已经看得见就不动，
   * 被挤出去才把它滚到框中央（DSH 的 `scrollToIndex(..., 'if-needed')` + scrollPadding 24）。
   */
  private railFollow(index: number): void {
    if (index < 0 || !this.railOverflow()) {
      return;
    }
    const cap: number = this.railViewH();
    const center: number = RAIL_INSET + index * RAIL_PITCH + RAIL_MARK_H / 2;
    const current: number = this.railScrollY;
    if (center >= current + RAIL_FADE && center <= current + cap - RAIL_FADE) {
      return;
    }
    let target: number = center - cap / 2;
    const max: number = this.railContentH() - cap;
    if (target < 0) {
      target = 0;
    }
    if (target > max) {
      target = max;
    }
    this.railScroller.scrollTo({ xOffset: 0, yOffset: target, animation: { duration: 200, curve: Curve.EaseOut } });
  }

  /** 提示卡要跟的那一根横杠现在还在框里吗（框内滚动后可能已经滚出去）。 */
  private previewMarkVisible(): boolean {
    if (this.railPreview < 0) {
      return false;
    }
    const view: number = this.railViewH();
    const center: number = RAIL_INSET + this.railPreview * RAIL_PITCH + RAIL_MARK_H / 2;
    return center > this.railScrollY && center < this.railScrollY + view;
  }

  /**
   * 提示卡顶边：竖直居中到那一根横杠（横杠高 16 + 间距 2，起于 padding-top 20），
   * 再夹进可视区——DSH 的 `.preview` 用 clamp(0, center - h/2, 100% - h) 也是这个意思。
   * 轨道框内滚动时横杠的位置要减掉已滚掉的量。
   */
  private previewTop(): number {
    const cardH: number = this.railCardH > 0 ? this.railCardH : 64;
    const markCenter: number = RAIL_TOP + RAIL_INSET + this.railPreview * RAIL_PITCH
      + RAIL_MARK_H / 2 - this.railScrollY;
    let y: number = markCenter - cardH / 2;
    const bottomLimit: number = this.railAreaH - cardH - Theme.gapSm;
    if (bottomLimit > Theme.gapSm && y > bottomLimit) {
      y = bottomLimit;
    }
    return y < Theme.gapSm ? Theme.gapSm : y;
  }

  private loadCwd(): void {
    const api = appState.api;
    if (api === undefined || this.activeId.length === 0) {
      this.activeCwd = '';
      return;
    }
    const want: string = this.activeId;
    api.session(want).then((detail: SessionDetail) => {
      if (this.activeId === want) {
        this.activeCwd = detail.cwd;
      }
    }).catch((err: Object) => {
      Logger.warn(TAG, `拉取会话工作目录失败：${errorText(err)}`);
      if (this.activeId === want) {
        this.activeCwd = '';
      }
    });
  }

  /** 当前宿主的 instanceId（没配对就是空串）。 */
  private activeInstanceId(): string {
    const host = appState.activeHost();
    return host === undefined ? '' : host.instanceId;
  }

  /**
   * 宿主已经不认识这条会话了（被删 / 同步到别的电脑）。
   * 继续拿着这个 id 轮询只会满屏「拉取失败」，所以清掉指针退回欢迎页。
   */
  private isSessionGone(text: string): boolean {
    const lower: string = text.toLowerCase();
    return lower.indexOf('session') >= 0 && lower.indexOf('not found') >= 0;
  }

  private dropSession(reason: string): void {
    Logger.warn(TAG, `会话已不可用（${reason}），回到欢迎页`);
    this.saveReadMark();
    if (this.handle !== undefined) {
      this.handle.close();
      this.handle = undefined;
    }
    this.activeId = '';
    this.activeTitle = '';
    this.activeCwd = '';
    this.items = [];
    this.approvals = [];
    this.questions = [];
    this.liveSteps = [];
    this.hasMore = false;
    this.loadingMore = false;
    this.loaded = false;
    this.lastSeq = 0;
    this.queueCount = 0;
    this.running = false;
    this.turnAnchors = [];
    this.railPreview = -1;
    LastSession.set('');
    toast(reason);
  }

  /** 宿主换了（切换设备 / 解绑）：旧会话 id 属于旧电脑，清掉。 */
  private syncActiveHost(): void {
    const instance: string = this.activeInstanceId();
    if (instance === this.activeInstance) {
      return;
    }
    this.activeInstance = instance;
    if (this.activeId.length > 0) {
      this.dropSession('已切到另一台电脑');
    }
  }

  /** 拉一页历史；失败返回 undefined（错误已 toast）。 */
  private async loadMessages(limit: number, beforeSeq: number): Promise<MessagesPage | undefined> {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      return undefined;
    }
    try {
      const page: MessagesPage = await api.messages(this.activeId, limit, beforeSeq, 0);
      return page;
    } catch (err) {
      const text: string = errorText(err);
      Logger.warn(`${TAG} 拉历史失败: ${text}`);
      if (this.isSessionGone(text)) {
        this.dropSession('这条会话在电脑上已经没了');
        return undefined;
      }
      toast(`拉历史失败：${text}`);
      return undefined;
    }
  }

  /** 整份替换（首屏与 resync 共用）。 */
  private applyPage(page: MessagesPage): void {
    this.items = ChatReducer.fromHistory(page.items);
    this.hasMore = page.hasMore;
    this.readMarkSeq = ReadMark.get(this.activeId);
    this.markIndex = this.markIndexOf(this.readMarkSeq);
    this.rebuildTurns();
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
    api.markRead(this.activeId, this.lastSeq).catch((err: Error) => {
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
      this.handle = api.raw.openSessionStream(this.activeId, this.lastSeq, handlers);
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
      if (type === 'session/jobs') {
        this.applyJobs(payload);
        return;
      }
      if (type === 'session/live-steps') {
        this.applyLiveSteps(payload);
        return;
      }
      if (type === 'session/projection') {
        this.applyProjection(payload);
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
    api.sendText(this.activeId, text, clientMessageId, queued ? 'queue' : '').catch((err: Error) => {
      this.items = ChatReducer.markFailed(this.items, clientMessageId);
      this.running = false;
      toast(`发送失败：${errorText(err)}`);
    });
  }

  /** 发一条带图片的消息：不加乐观条目，等宿主回显（图片块渲染目前只到占位）。 */
  private sendImage(text: string, mediaType: string, base64: string, clientMessageId: string): void {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      return;
    }
    this.running = true;
    api.sendWithImage(this.activeId, text, mediaType, base64, clientMessageId).catch((err: Error) => {
      this.running = false;
      toast(`图片发送失败：${errorText(err)}`);
    });
  }

  private stopTurn(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    api.stop(this.activeId).then(() => {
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
    this.closeSheet();
    api.fork(this.activeId, this.lastSeq).then((newId: string) => {
      if (newId.length === 0) {
        toast('宿主没有返回新会话');
        return;
      }
      toast('已分出分支会话');
      const params: ChatForkParams = { sessionId: newId, title: `${this.activeTitle} · 分支` };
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
    this.closeSheet();
    api.pinSession(this.activeId, pinned).then(() => {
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
    this.closeSheet();
    api.archiveSession(this.activeId, true).then(() => {
      toast('已归档');
      this.nav.pop();
    }).catch((err: Error) => {
      toast(`归档失败：${errorText(err)}`);
    });
  }

  // ------------------------------------------------------------ 模型

  private loadModels(): void {
    const api = appState.api;
    if (api === undefined || this.activeId.length === 0) {
      return;
    }
    api.modelCatalog(this.activeId).then((catalog: ModelCatalog) => {
      this.models = catalog.choices;
      this.currentModel = catalog.currentModelName;
      this.currentProvider = catalog.currentProvider;
      this.currentModelId = catalog.currentModel;
      this.currentEffort = catalog.currentEffort;
      this.currentEfforts = [];
      this.currentEffortNames = [];
      for (let i = 0; i < catalog.choices.length; i++) {
        const c = catalog.choices[i];
        if (c.provider === catalog.currentProvider && c.model === catalog.currentModel) {
          this.currentEfforts = c.efforts;
          this.currentEffortNames = c.effortNames;
          break;
        }
      }
    }).catch((err: Error) => {
      toast(`拉模型列表失败：${errorText(err)}`);
    });
  }

  /** 只改推理档位（安卓版 ReasoningEffortSlider 的行为：模型不变，换 effort）。 */
  private pickEffort(effort: string, label: string): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    api.selectModel(this.activeId, this.currentProvider, this.currentModelId, effort).then(() => {
      this.currentEffort = effort;
      toast(`推理档位：${label}`);
    }).catch((err: Error) => {
      toast(`切换档位失败：${errorText(err)}`);
    });
  }

  private effortLabel(effort: string): string {
    for (let i = 0; i < this.currentEfforts.length; i++) {
      if (this.currentEfforts[i] === effort) {
        return this.currentEffortNames[i];
      }
    }
    return effort;
  }

  /** 输入卡内联下拉选了某个模型：按 provider/model 找到清单项，复用 pickModel。 */
  private pickModelAt(provider: string, model: string): void {
    for (let i = 0; i < this.models.length; i++) {
      const choice: ModelChoice = this.models[i];
      if (choice.provider === provider && choice.model === model) {
        this.pickModel(choice);
        return;
      }
    }
  }

  private pickModel(model: ModelChoice): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    api.selectModel(this.activeId, model.provider, model.model, '').then(() => {
      // 模型面板已并入输入卡上方的浮层菜单，这里不再需要关 sheet。
      this.currentModel = model.name.length > 0 ? model.name : model.model;
      this.currentProvider = model.provider;
      this.currentModelId = model.model;
      this.currentEfforts = model.efforts;
      this.currentEffortNames = model.effortNames;
      this.currentEffort = '';
      toast(`已切到 ${this.currentModel}`);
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

  /** 面包屑：DSH 标题行左边是「工作区 / 会话」，没有工作区时只显示会话名。 */
  private crumbLabel(): string {
    if (this.activeTitle.length > 0) {
      return this.activeTitle;
    }
    return this.activeId.length > 0 ? '会话' : 'DSH Pilot';
  }

  private dotColor(): ResourceColor {
    if (this.linkState === 'live') {
      return Theme.stateSuccessPrimary;
    }
    if (this.linkState === 'connecting' || this.linkState === 'reconnecting') {
      return Theme.stateWarnPrimary;
    }
    return Theme.labelTertiary;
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
    this.snapDrawer(this.drawerProgress < 0.5);
  }

  private closeDrawer(): void {
    if (this.drawerProgress < 0.001) {
      return;
    }
    this.snapDrawer(false);
  }

  /**
   * 抽屉吸附：面板位移与遮罩都读 drawerProgress，所以一次赋值两层一起动。
   * 曲线用弹簧（安卓版 SpringMotion），比匀速更像「手放上去被吸住」。
   */
  /** 收起新手引导；mark=true 时记进 preferences，以后不再弹。 */
  private dismissHint(mark: boolean): void {
    if (this.hintTimer !== -1) {
      clearInterval(this.hintTimer);
      this.hintTimer = -1;
    }
    if (this.hintVisible) {
      this.hintVisible = false;
      if (mark) {
        Onboarding.markHintSeen('drawer');
      }
    }
  }

  private snapDrawer(open: boolean): void {
    if (open && this.hintVisible) {
      // 用户已经自己找到手势了，引导不用再看
      this.dismissHint(true);
    }
    this.drawerOpen = open;
    animateTo({
      duration: open ? Theme.motionBase : Theme.motionFast,
      curve: curves.springMotion(0.42, 0.92)
    }, () => {
      this.drawerProgress = open ? 1 : 0;
    });
  }

  /** 左边缘横向拖拽：进度跟手，松手按位置与速度决定吸附方向。 */
  private onEdgeDrag(offsetX: number): void {
    let next: number = offsetX / DRAWER_WIDTH;
    if (next < 0) {
      next = 0;
    }
    if (next > 1) {
      next = 1;
    }
    this.drawerProgress = next;
    this.drawerOpen = next > 0.5;
  }

  /**
   * 冷启动恢复上次会话时只有 id、没有标题：
   * 去会话列表里把标题找回来（归档里的也找一遍），找不到就继续显示「会话」。
   */
  private refreshActiveTitle(): void {
    const api = appState.api;
    if (api === undefined) {
      return;
    }
    api.sessions(false, 0, 50).then((page: SessionsPage) => {
      this.applyTitleFrom(page);
      if (this.activeTitle.length === 0) {
        api.sessions(true, 0, 50).then((archived: SessionsPage) => {
          this.applyTitleFrom(archived);
        }).catch(() => {
          // 归档列表拉不到就算了
        });
      }
    }).catch(() => {
      // 拉不到就保持「会话」
    });
  }

  private applyTitleFrom(page: SessionsPage): void {
    for (let i = 0; i < page.items.length; i++) {
      const row: SessionRow = page.items[i];
      if (row.sessionId === this.activeId && row.title.length > 0) {
        this.activeTitle = row.title;
        return;
      }
    }
  }

  /** 切到某个会话：原地换数据，不压路由栈。 */
  private switchToSession(sessionId: string, title: string): void {
    if (sessionId.length === 0) {
      return;
    }
    this.saveReadMark();
    if (this.handle !== undefined) {
      this.handle.close();
      this.handle = undefined;
    }
    this.activeId = sessionId;
    this.activeTitle = title;
    this.activeCwd = '';
    this.items = [];
    this.approvals = [];
    this.questions = [];
    this.liveSteps = [];
    this.hasMore = false;
    this.loadingMore = false;
    this.loaded = false;
    this.lastSeq = 0;
    this.queueCount = 0;
    this.running = false;
    this.jobs = [];
    this.subagents = [];
    this.goal = undefined;
    this.goalError = '';
    this.goalEditing = false;
    this.goalDraft = '';
    LastSession.set(sessionId);
    this.models = [];
    this.currentModel = '';
    // 模型清单与目标都由 loadInitial() 统一读，这里不要再各读一次（否则每次切会话多发两个请求）
    this.closeDrawer();
    this.loadInitial();
  }

  /**
   * 新建会话入口（扇形菜单 / 抽屉里的「新建」）。
   *
   * 有当前工作目录就直接在那里建；没有就把抽屉打开让人挑工作区——
   * 新建会话按钮本来就在工作目录那一行，不需要再弹一个路径输入面板。
   */
  private newSessionNow(): void {
    const cwd: string = this.activeCwd.trim();
    if (cwd.length > 0) {
      this.createSessionAt(cwd);
      return;
    }
    this.toggleFan(false);
    this.openDrawerByTap();
  }

  /** 没有当前目录时，点一下把抽屉拉开（带一点动画，和边缘手势同一条路径）。 */
  private openDrawerByTap(): void {
    this.snapDrawer(true);
    toast('选一个工作区，点它右边的「＋」就在那个目录新建会话');
  }

  /** 在指定目录开一条新会话（工作区行尾的「＋」走这里）。 */
  private async createSessionAt(rawCwd: string): Promise<void> {
    if (this.creating) {
      return;
    }
    const cwd: string = rawCwd.trim();
    if (cwd.length === 0) {
      toast('这个工作区没有报出目录，换一个试试');
      return;
    }
    const api = appState.api;
    if (api === undefined) {
      toast('当前没有可用的宿主，请先配对');
      return;
    }
    this.creating = true;
    try {
      const newId: string = await api.newSession(cwd);
      if (newId.length === 0) {
        toast('宿主没有返回会话 id');
        return;
      }
      this.closeSheet();
      this.drawerTick = this.drawerTick + 1;
      toast('会话已创建');
      this.switchToSession(newId, '');
    } catch (err) {
      toast(`创建失败：${errorText(err)}`);
    } finally {
      this.creating = false;
    }
  }

  /** 宿主列表变了（配对 / 切换设备 / 解绑）：抽屉重拉数据，顶栏标题也跟着重算。 */
  private onHostTick(): void {
    this.syncActiveHost();
    this.hostSig = this.hostSignature();
    this.hostReady = appState.hasHost();
    this.drawerTick = this.drawerTick + 1;
    if (this.activeId.length > 0) {
      this.refreshActiveTitle();
    }
  }

  /** 宿主集合的指纹：配对 / 切换 / 解绑都会让它变；没有配对时是空串。 */
  private hostSignature(): string {
    const host = appState.activeHost();
    if (host === undefined) {
      return '';
    }
    return `${appState.hosts.length}|${host.instanceId}|${host.name}`;
  }

  /** 每 HOST_TICK 比一次指纹，变了就把 @State 推一下，触发重绘。 */
  private watchHost(): void {
    this.syncActiveHost();
    const sig: string = this.hostSignature();
    if (sig !== this.hostSig) {
      this.hostSig = sig;
      this.hostReady = appState.hasHost();
      this.drawerTick = this.drawerTick + 1;
      if (this.activeId.length > 0) {
        this.refreshActiveTitle();
      }
    }
  }

  /** 顶栏与欢迎页上的设备名。 */
  private hostLabel(): string {
    // 先读一下指纹：hostSig 是 @State，宿主变化时这个 @Builder 会跟着重算
    if (this.hostSig.length === 0) {
      return '还没有连接电脑';
    }
    const host = appState.activeHost();
    if (host === undefined) {
      return '还没有连接电脑';
    }
    return `${host.name} · ${this.linkLabel()}`;
  }

  /** 没选会话时的欢迎页：设备状态 + 两条去路。 */
  @Builder
  welcomeView() {
    Column() {
      SymbolGlyph(Icons.message)
        .fontSize(Theme.iconSizeLg)
        .fontColor([Theme.stateBusinessTertiary])
      Text('DSH Pilot')
        .fontSize(Theme.fontH2)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .margin({ top: Theme.gapLg })
      Text(this.hostLabel())
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .margin({ top: Theme.gapSm })

      if (this.hostReady) {
        // 新建会话长在工作区那一行上：这里只负责把人送到那儿（抽屉）。
        Button('打开工作区')
          .type(ButtonType.Capsule)
          .width(220)
          .height(44)
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelOnColor)
          .backgroundColor(Theme.brandPrimary)
          .stateStyles({ pressed: { .opacity(0.7) } })
          .margin({ top: Theme.gapLg })
          .onClick(() => {
            this.snapDrawer(true);
          })
      } else {
        Button('扫描二维码配对')
          .type(ButtonType.Capsule)
          .width(220)
          .height(44)
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelOnColor)
          .backgroundColor(Theme.brandPrimary)
          .stateStyles({ pressed: { .opacity(0.7) } })
          .margin({ top: Theme.gapLg })
          .onClick(() => {
            this.nav.pushPathByName('pair', '');
          })
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  // ------------------------------------------------------------ 子代理 / 后台任务

  /** 发一条 slash 命令（计划模式开关走这里）：宿主按命令执行，不产生用户消息。 */
  private sendCommand(line: string): void {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对宿主机');
      return;
    }
    if (this.activeId.length === 0) {
      toast('先打开一条会话');
      return;
    }
    const id: string = `cmd_${Date.now()}_${Math.floor(Math.random() * 100000)}`;
    api.sendText(this.activeId, line, id, '').catch((err: Error) => {
      toast(`命令没执行成功：${errorText(err)}`);
    });
  }

  /** 宿主流上的整帧后台任务：空数组就是「都结束了」。 */
  /** 当前可用的 ApiComposer（没连上宿主时返回 undefined）。 */
  private composerApi(): ApiComposer | undefined {
    const api = appState.api;
    return api === undefined ? undefined : new ApiComposer(api.raw);
  }

  /** 读一次目标投影。失败只记日志，不弹 toast（切会话时会调用，弹了就刷屏）。 */
  private loadGoal(): void {
    const composer = this.composerApi();
    if (composer === undefined || this.activeId.length === 0) {
      this.goal = undefined;
      return;
    }
    const want: string = this.activeId;
    composer.goalState(want).then((state: GoalSnapshot | undefined) => {
      if (this.activeId !== want) {
        return;
      }
      this.goal = state;
      if (state !== undefined && state.objective.length > 0 && !this.goalEditing) {
        this.goalDraft = state.objective;
      }
    }).catch((err: Object) => {
      Logger.warn(TAG, `读目标失败：${errorText(err)}`);
    });
  }

  /**
   * 目标动作。动作成功后宿主 revision 会变，所以立刻回读一次；
   * 失败把宿主原文（含 code）写在目标条上，和 DSH 的 `${message} (${code})` 一致。
   */
  private runGoalAction(action: string, objective: string): void {
    const composer = this.composerApi();
    if (composer === undefined || this.activeId.length === 0 || this.goal === undefined || this.goalBusy) {
      return;
    }
    const ref: GoalSnapshot = this.goal;
    const want: string = this.activeId;
    this.goalBusy = true;
    this.goalError = '';
    composer.goalAction(want, action, ref, objective).then(async () => {
      this.goalBusy = false;
      if (action === 'clear' && this.activeId === want) {
        // 清空后立刻收起，不等投影回来（DSH 用 clearedGoalId 达到同样效果）
        this.goal = undefined;
        this.goalEditing = false;
      }
      this.loadGoal();
    }).catch((err: Object) => {
      if (this.activeId !== want) {
        return;
      }
      this.goalBusy = false;
      this.goalError = `${errorText(err)}`;
      this.loadGoal();
    });
  }

  /** 目标条上那一小段阶段词（对应 DSH 的 PHASE_LABELS）。 */
  private goalPhaseLabel(): string {
    const phase: string = this.goal === undefined ? '' : this.goal.phase;
    if (phase === 'paused') {
      return '已暂停';
    }
    if (phase === 'blocked') {
      return '被阻断';
    }
    return '进行中';
  }

  /** 目标正文：被阻断且宿主给了原因时优先显示原因。 */
  private goalLine(): string {
    if (this.goalError.length > 0) {
      return this.goalError;
    }
    const g = this.goal;
    if (g === undefined) {
      return '';
    }
    if (g.phase === 'blocked' && g.blockedMessage.length > 0) {
      return g.blockedMessage;
    }
    return g.objective;
  }

  /** 目标条要不要画：没目标、已完成、没连上都整条不画。 */
  private goalVisible(): boolean {
    const g = this.goal;
    if (g === undefined || g.phase === 'complete') {
      return false;
    }
    return this.activeId.length > 0;
  }

  /**
   * 把宿主给的 goal 原始值解成快照。
   * 宿主下发的其实是 `{ goal: <快照>, roundsStarted, createdAt, updatedAt }` 这层包装
   * （`lib/mobile/session-goal.js` 的 readGoal），所以先剥一层；没有包装就直接当快照。
   */
  private parseGoal(raw: Object | null | undefined): GoalSnapshot | undefined {
    if (raw === undefined || raw === null || typeof raw !== 'object') {
      return undefined;
    }
    let g = Parse.obj(raw);
    const inner = Parse.obj(g['goal']);
    if (inner['id'] !== undefined) {
      g = inner;
    }
    const id = Parse.str(g['id']);
    if (id.length === 0) {
      return undefined;
    }
    const reason = Parse.obj(g['blockedReason']);
    return {
      id: id,
      revision: Parse.num(g['revision']),
      objective: Parse.str(g['objective']),
      phase: Parse.str(g['phase']),
      blockedCode: Parse.str(reason['code']),
      blockedMessage: Parse.str(reason['message']),
      maxGoalRounds: Parse.num(g['maxGoalRounds'])
    };
  }

  /** session/projection 整帧投影：values.goal 覆盖本地快照（null = 目标没了）。 */
  private applyProjection(payload: Record<string, Object>): void {
    const sid = Parse.str(payload['sessionId']);
    if (sid.length > 0 && sid !== this.activeId) {
      return;
    }
    const values = Parse.obj(payload['values']);
    if (values['goal'] === undefined) {
      return;
    }
    const raw = values['goal'];
    const next = this.parseGoal(raw);
    if (next === undefined) {
      this.goal = undefined;
      this.goalEditing = false;
      return;
    }
    this.goal = next;
    if (!this.goalEditing && next.objective.length > 0) {
      this.goalDraft = next.objective;
    }
  }

  private applyJobs(payload: Record<string, Object>): void {
    const raw = Parse.arr(payload['jobs']);
    const rows: JobRow[] = [];
    for (let i = 0; i < raw.length; i++) {
      const obj = Parse.obj(raw[i]);
      const id: string = Parse.str(obj['id']);
      if (id.length === 0) {
        continue;
      }
      rows.push({
        id: id,
        kind: Parse.str(obj['kind']),
        label: Parse.str(obj['label']),
        status: Parse.str(obj['status']),
        startedAt: Parse.num(obj['startedAt']),
        detail: Parse.str(obj['detail'])
      });
    }
    this.jobs = rows;
  }

  private runningJobs(): number {
    let n: number = 0;
    for (let i = 0; i < this.jobs.length; i++) {
      const st: string = this.jobs[i].status;
      if (st === 'running' || st === 'stopping') {
        n = n + 1;
      }
    }
    return n;
  }

  private jobStatusText(job: JobRow): string {
    const st: string = job.status;
    let head: string = st;
    if (st === 'running') {
      head = '正在跑';
    } else if (st === 'stopping') {
      head = '正在停';
    } else if (st === 'completed') {
      head = '已完成';
    } else if (st === 'killed') {
      head = '已取消';
    } else if (st === 'failed') {
      head = '失败';
    }
    return job.detail.length > 0 ? `${head} · ${job.detail}` : head;
  }

  private openTasks(): void {
    this.openSheet('tasks');
    this.loadSubagents();
  }

  private loadSubagents(): void {
    if (this.activeId.length === 0) {
      return;
    }
    this.tasksLoading = true;
    apiExtras.subagents(this.activeId).then((catalog: SubagentCatalog) => {
      this.subagents = catalog.entries;
      this.tasksLoading = false;
    }).catch((err: Error) => {
      this.tasksLoading = false;
      Logger.warn(`${TAG} 拉子代理失败: ${err.message}`);
    });
  }

  private cancelJob(job: JobRow): void {
    apiExtras.cancelJob(this.activeId, job.id).then(() => {
      toast('已请求取消');
      this.jobs = this.jobs.filter((item: JobRow) => item.id !== job.id);
    }).catch((err: Error) => {
      toast(`取消失败：${errorText(err)}`);
    });
  }

  /** 输入卡上方那一行小入口：子代理 / 后台任务（安卓版也把它们放在输入框上面）。 */
  @Builder
  taskBar() {
    Row({ space: Theme.gapSm }) {
      this.taskChip(Icons.person, '子代理', this.subagents.length, () => {
        const sub: Record<string, string> = { 'sessionId': this.activeId };
        this.nav.pushPathByName('subagents', sub);
      })
      this.taskChip(Icons.bolt, '后台任务', this.runningJobs(), () => {
        this.openTasks();
      })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 2 })
    .justifyContent(FlexAlign.Start)
  }

  @Builder
  taskChip(icon: Resource, label: string, count: number, onTap: () => void) {
    Row({ space: 4 }) {
      SymbolGlyph(icon)
        .fontSize(Theme.fontSmall)
        .fontColor([count > 0 ? Theme.brandPrimary : Theme.labelTertiary])
      Text(count > 0 ? `${label} ${count}` : label)
        .fontSize(Theme.fontTiny)
        .fontColor(count > 0 ? Theme.brandPrimary : Theme.labelSecondary)
        .maxLines(1)
    }
    .height(22)
    .padding({ left: Theme.gapSm, right: Theme.gapSm })
    .borderRadius(Theme.radiusSm)
    .backgroundColor(count > 0 ? Theme.stateBusinessTertiary : Color.Transparent)
    .stateStyles({ pressed: { .opacity(0.6) } })
    .accessibilityText(label)
    .onClick(onTap)
  }

  /** 后台任务 / 子代理面板：宿主只允许看与取消，启动被明确拒绝（501）。 */
  @Builder
  tasksSheet() {
    Column() {
      Text('后台任务与子代理')
        .fontSize(Theme.fontTitle)
        .fontColor(Theme.labelPrimary)
        .width('100%')
        .padding({ top: Theme.gapLg, bottom: 2 })
      Text('任务从这里只能看和停，不能起新的（宿主不开放）。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .margin({ bottom: Theme.gapSm })
      Scroll() {
        Column() {
          Text(this.runningJobs() > 0 ? `后台任务 · ${this.runningJobs()} 个在跑` : '后台任务')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .width('100%')
            .padding({ top: Theme.gapSm, bottom: Theme.gapXs })
          if (this.jobs.length === 0) {
            Text('这个会话没有后台任务')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelTertiary)
              .width('100%')
              .padding({ top: Theme.gapXs, bottom: Theme.gap })
          }
          ForEach(this.jobs, (job: JobRow) => {
            this.jobRow(job)
          }, (job: JobRow) => `job|${job.id}|${job.status}`)

          Text(this.tasksLoading ? '子代理 · 读取中…' : `子代理 · ${this.subagents.length} 个`)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .width('100%')
            .padding({ top: Theme.gap, bottom: Theme.gapXs })
          if (!this.tasksLoading && this.subagents.length === 0) {
            Text('这个会话没有子代理')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelTertiary)
              .width('100%')
              .padding({ top: Theme.gapXs, bottom: Theme.gap })
          }
          ForEach(this.subagents, (sub: SubagentRow) => {
            Row() {
              Column() {
                Text(sub.label.length > 0 ? sub.label : (sub.name.length > 0 ? sub.name : sub.id))
                  .fontSize(Theme.fontSmall)
                  .fontColor(Theme.labelPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(sub.activity.length > 0 ? sub.activity : sub.kind)
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.labelTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .margin({ top: 2 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph(Icons.chevronRight)
                .fontSize(Theme.fontSmall)
                .fontColor([Theme.labelTertiary])
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
            .onClick(() => {
              this.closeSheet();
              const sub2: Record<string, string> = { 'sessionId': this.activeId };
              this.nav.pushPathByName('subagents', sub2);
            })
          }, (sub: SubagentRow) => `sub|${sub.id}|${sub.activity}`)
        }
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gapLg })
  }

  @Builder
  jobRow(job: JobRow) {
    Row() {
      Column() {
        Text(job.label.length > 0 ? job.label : job.kind)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.jobStatusText(job))
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (job.status === 'running' || job.status === 'stopping') {
        Text('取消')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.stateErrorPrimary)
          .padding({ left: Theme.gapSm, right: Theme.gapSm, top: 4, bottom: 4 })
          .borderRadius(Theme.radiusSm)
          .backgroundColor(Theme.bgLayer3)
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.cancelJob(job);
          })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
  }

  /**
   * 目标条：照 DSH 的 GoalBar —— dock 在输入卡上方，36 高、圆角 12、左侧目标图标 +
   * 阶段词 + 单行省略的目标正文，右侧三个 28 圆钮（编辑 / 清空 / 暂停或恢复）。
   * 只有 phase ∈ {active, paused, blocked} 才画；编辑态在同一横条里换成输入框。
   */
  @Builder
  goalBar() {
    if (this.goalVisible()) {
      Row({ space: 10 }) {
        SymbolGlyph(Icons.bolt)
          .fontSize(Theme.fontTitle)
          .fontColor([Theme.labelTertiary])
        Text(this.goalPhaseLabel())
          .fontSize(Theme.fontChip)
          .lineHeight(24)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .flexShrink(1)
        if (this.goalEditing) {
          TextArea({
            text: this.goalDraft,
            placeholder: '这个目标要做什么'
          })
            .fontSize(Theme.fontChip)
            .fontColor(Theme.labelPrimary)
            .placeholderColor(Theme.labelTertiary)
            .backgroundColor(Color.Transparent)
            .height(36)
            .layoutWeight(1)
            .padding({ left: 0, right: 0, top: 8, bottom: 8 })
            .onChange((value: string) => {
              this.goalDraft = value;
            })
        } else {
          Text(this.goalLine())
            .fontSize(Theme.fontChip)
            .lineHeight(20)
            .fontColor(this.goalError.length > 0 ? Theme.stateErrorPrimary : Theme.labelSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        Row({ space: Theme.gapSm }) {
          if (this.goalEditing) {
            this.goalIconButton(Icons.check, '保存目标', () => {
              const text: string = this.goalDraft.trim();
              if (text.length === 0) {
                this.goalError = '目标不能为空';
                return;
              }
              this.goalEditing = false;
              this.runGoalAction('edit', text);
            })
            this.goalIconButton(Icons.close, '放弃修改', () => {
              this.goalEditing = false;
              this.goalError = '';
              this.goalDraft = this.goal === undefined ? '' : this.goal.objective;
            })
          } else {
            this.goalIconButton(Icons.edit, '编辑目标', () => {
              this.goalDraft = this.goal === undefined ? '' : this.goal.objective;
              this.goalError = '';
              this.goalEditing = true;
            })
            this.goalIconButton(Icons.trash, '清空目标', () => {
              this.runGoalAction('clear', '');
            })
            this.goalIconButton(this.goal === undefined ? Icons.pause : (this.goal.phase === 'active' ? Icons.pause : Icons.play),
              this.goal !== undefined && this.goal.phase === 'active' ? '暂停目标' : '恢复目标',
              () => {
                const resume: boolean = this.goal !== undefined && this.goal.phase !== 'active';
                this.runGoalAction(resume ? 'resume' : 'pause', '');
              })
          }
        }
        .flexShrink(0)
        .opacity(this.goalBusy ? 0.4 : 1)
        .enabled(!this.goalBusy)
      }
      .width('100%')
      .constraintSize({ minHeight: 36 })
      .padding({ top: 4, bottom: 4, left: 12, right: 5 })
      .borderRadius(Theme.radiusMd)
      .backgroundColor(Theme.bgLayer1)
      .shadow({ radius: 16, color: Theme.shadowSoft, offsetX: 0, offsetY: 4 })
      .margin({ left: Theme.gutter, right: Theme.gutter, bottom: 2 })
    }
  }

  /** 目标条上的 28 圆图标钮（DSH `.iconBtn`：28×28、圆形、透明底）。 */
  @Builder
  goalIconButton(icon: Resource, label: string, onTap: () => void) {
    Stack() {
      SymbolGlyph(icon)
        .fontSize(Theme.fontTitle)
        .fontColor([Theme.labelTertiary])
    }
    .width(28)
    .height(28)
    .borderRadius(Theme.radiusPill)
    .accessibilityText(label)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(onTap)
  }

  @Builder
  topBar() {
    Column() {
      // 标题行（30 高）：☰ ＋ 面包屑 ＋ 链路状态点 ＋ ⋯，对应 DSH 的 .titleRow
      Row() {
        SymbolGlyph(Icons.menu)
          .fontSize(Theme.iconSizeSm)
          .fontColor([this.drawerOpen ? Theme.brandPrimary : Theme.labelSecondary])
          .width(28)
          .height(28)
          .accessibilityText(this.drawerOpen ? '收起会话列表' : '打开会话列表')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.toggleDrawer();
          })
          .margin({ right: 8 })
        // 面包屑：超长时右侧渐隐，和 DSH 的 titleCluster + mask 一致
        Stack({ alignContent: Alignment.End }) {
          Text(this.crumbLabel())
            .fontSize(Theme.fontBody)
            .lineHeight(20)
            .fontColor(Theme.labelPrimary)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.activeId.length > 0) {
            Circle()
              .width(6)
              .height(6)
              .fill(this.dotColor())
              .margin({ right: 2 })
          }
        }
        .layoutWeight(1)
        .height(TITLE_ROW_H)
        .margin({ right: 8 })
        if (this.running) {
          Text('运行中')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.brandPrimary)
            .margin({ right: 8 })
        }
        if (this.activeId.length > 0) {
          SymbolGlyph(Icons.more)
            .fontSize(Theme.iconSizeSm)
            .fontColor([Theme.labelSecondary])
            .width(28)
            .height(28)
            .accessibilityText('更多操作')
            .stateStyles({ pressed: { .opacity(0.6) } })
            .onClick(() => {
              if (this.sheetOpen && this.sheetKind === 'menu') {
                this.closeSheet();
              } else {
                this.loadModels();
                this.openSheet('menu');
              }
            })
        }
      }
      .width('100%')
      .height(TITLE_ROW_H)
      .alignItems(VerticalAlign.Center)

      // 视图页签（25 高）：13/16/500，选中态主色 + 2vp 下划线，对应 DSH 的 .tabs / .viewTabs
      if (this.activeId.length > 0) {
        Row({ space: 32 }) {
          ForEach(VIEWS, (label: string) => {
            // 页签本体就是文字 + 2vp 下划线：宽度跟着文字走，别让 Row 把 Column 拉满
            Text(label)
              .fontSize(Theme.fontSmall)
              .lineHeight(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(VIEWS[this.viewIndex] === label ? Theme.labelPrimary : Theme.labelTertiary)
              .padding({ left: 10, right: 10, top: 10, bottom: 7 })
              .border({
                width: { bottom: 2 },
                color: VIEWS[this.viewIndex] === label ? Theme.brandPrimary : Color.Transparent
              })
              .accessibilityText(label)
              .stateStyles({ pressed: { .opacity(0.6) } })
              .onClick(() => {
                this.viewIndex = VIEWS.indexOf(label);
              })
          }, (label: string) => label)
        }
        .width('100%')
        .height(VIEW_TAB_H)
        .padding({ left: 8 })
        .alignItems(VerticalAlign.Top)
        .margin({ top: TABS_GAP_TOP })
      }
    }
    .width('100%')
    // 没有会话时不显示视图页签，高度按 DSH 的无页签变体收掉（10 + 30 + 10）
    .height(this.activeId.length > 0 ? HEADER_H : 50)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 20, right: 16, top: HEADER_PAD_TOP })
    .backgroundColor(Theme.bgLayer1)
    .border({ width: { bottom: 0.5 }, color: Theme.borderL3 })
  }

  @Builder
  menuRow(icon: Resource, label: string, hot: boolean) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([hot ? Theme.stateErrorPrimary : Theme.menuIcon])
        .margin({ right: Theme.gap })
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontColor(hot ? Theme.stateErrorPrimary : Theme.labelPrimary)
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
          .fontColor(Theme.labelPrimary)
          .width('100%')
          .padding({ top: Theme.gapLg, bottom: Theme.gapSm })
          .textAlign(TextAlign.Start)
      // 「关闭会话」放第一项：原来在 13 项的最后，半模态一屏放不下，得滚到底才看得见
      Row() {
        this.menuRow(Icons.close, '关闭会话', true)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        this.nav.pop();
      })
      Row() {
        this.menuRow(Icons.stop, '停止本轮', true)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        this.stopTurn();
      })
      Row() {
        this.menuRow(Icons.refresh, '刷新历史', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        this.resync();
      })
      Row() {
        this.menuRow(Icons.fork, '从本轮分出分支', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.forkHere();
      })
      Row() {
        this.menuRow(Icons.pin, '置顶会话', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.pinHere(true);
      })
      Row() {
        this.menuRow(Icons.pin, '取消置顶', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.pinHere(false);
      })
      Row() {
        this.menuRow(Icons.archive, '会话归档（从列表隐藏）', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.archiveHere();
      })
      Divider()
        .color(Theme.borderL2)
        .margin({ top: 4, bottom: 4 })
      Row() {
        this.menuRow(Icons.person, '子代理（看进度 / 打断 / 补话）', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        const sub: Record<string, string> = { 'sessionId': this.activeId };
        this.nav.pushPathByName('subagents', sub);
      })
      Row() {
        this.menuRow(Icons.clock, '这个会话的定时任务', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        const sch: Record<string, string> = { 'sessionId': this.activeId };
        this.nav.pushPathByName('schedules', sch);
      })
      Row() {
        this.menuRow(Icons.git, this.activeCwd.length > 0 ? '当前工作目录的 Git' : 'Git（先选工作目录）', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        // 带上当前会话的 cwd：Git 页会直接定位到那个仓库，不用再选一遍工作区
        const gitParams: Record<string, string> = { 'cwd': this.activeCwd, 'sessionId': this.activeId };
        this.nav.pushPathByName('git', gitParams);
      })
      Row() {
        this.menuRow(Icons.folder, '工作区文件', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        this.nav.pushPathByName('files', '');
      })
      Row() {
        this.menuRow(Icons.settings, '连接线路与设置', false)
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.closeSheet();
        this.nav.pushPathByName('settings', '');
      })
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gapLg })
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  /** 当前模型判定：chip 与清单都按显示名比较。 */
  private isCurrentModel(model: ModelChoice): boolean {
    const label = model.name.length > 0 ? model.name : model.model;
    return this.currentModel.length > 0 && label === this.currentModel;
  }

  /**
   * 模型选择面板：从对话框的模型 chip 打开。
   *
   * 会话语义上只影响本会话（POST /session/select-model 带 sessionId）；
   * 渠道与密钥仍在左侧抽屉的「全部会话」页右上角「模型与渠道」里配置。
   */
  /** 在已加载的消息与直播步骤里按 callId 找回这一步的位置（seq / resultSeq 只有清单里带）。 */
  private findToolStep(callId: string): StepInfo | undefined {
    for (let i = 0; i < this.items.length; i++) {
      const steps: StepInfo[] = this.items[i].steps;
      for (let j = 0; j < steps.length; j++) {
        if (steps[j].callId.length > 0 && steps[j].callId === callId) {
          return steps[j];
        }
      }
    }
    for (let k = 0; k < this.liveSteps.length; k++) {
      if (this.liveSteps[k].callId === callId) {
        return this.liveSteps[k];
      }
    }
    return undefined;
  }

  /**
   * 工具块的「窗口上界」：调用所在消息之后那一条的 seq。
   *
   * 消息清单只随正文带最近 24 条步骤摘要，更老的块没有 seq / resultSeq，而
   * `/session/step` 必须有位置才取。宿主是按 `beforeSeq = seq + 1` 开区间回拉一小窗
   * 历史再在里面找调用块与结果事件：只传调用那条消息的 seq 时窗口把它截在调用处，
   * 回来的是 state=running、没有输出（实测）；传下一条消息的 seq，结果事件同时落在
   * 窗口里，state=ok、参数与输出都齐（实测 argsLen=854 / outputLen=957）。
   */
  private blockWindow(callId: string): number {
    for (let i = this.items.length - 1; i >= 0; i--) {
      const blocks: Block[] = this.items[i].blocks;
      for (let j = 0; j < blocks.length; j++) {
        if (blocks[j].type === 'tool-call' && blocks[j].callId.length > 0 && blocks[j].callId === callId) {
          if (i + 1 < this.items.length && this.items[i + 1].seq > 0) {
            return this.items[i + 1].seq;
          }
          return this.items[i].seq;
        }
      }
    }
    return 0;
  }

  /** 点开一个工具块：先摊开骨架，再去电脑取那一步的参数与输出。 */
  private openToolStep(callId: string): void {
    const step: StepInfo | undefined = this.findToolStep(callId);
    const name: string = step !== undefined && step.name.length > 0 ? step.name : '工具';
    // 清单里有位置就用清单的（精确到 resultSeq，输出也能一起取回）；
    // 清单没带就退回这条消息自己的 seq：够宿主回拉窗口，参数照样取得到。
    const seq: number = step !== undefined && step.seq > 0 ? step.seq : this.blockWindow(callId);
    const resultSeq: number = step !== undefined ? step.resultSeq : 0;
    this.loadStep('tool', callId, seq, resultSeq, -1, name);
  }

  /** 点开轨迹条里的某一步：思考取全文，工具取参数与输出。 */
  private openStepRow(step: StepInfo): void {
    const isThink: boolean = step.kind === 'think';
    const name: string = step.name.length > 0 ? step.name : (isThink ? '思考' : '步骤');
    this.loadStep(isThink ? 'think' : 'tool', step.callId, step.seq, step.resultSeq, step.index, name);
  }

  /** 取一步的详情。取不到不是致命错误：如实把宿主的话摆在半模态里，用户可以再点一次。 */
  private async loadStep(kind: string, callId: string, seq: number, resultSeq: number, index: number, label: string): Promise<void> {
    this.stepKind = kind;
    this.stepTitle = label;
    this.stepState = '';
    this.stepArgs = '';
    this.stepOutput = '';
    this.stepDiff = '';
    this.stepError = '';
    this.stepTruncated = false;
    this.openSheet('step');
    this.stepLoading = true;
    const api = appState.api;
    if (api === undefined) {
      this.stepLoading = false;
      this.stepError = '还没有连上电脑';
      return;
    }
    try {
      const detail: StepDetail = await api.step(this.activeId, kind, callId, seq, resultSeq, index);
      this.stepState = detail.state;
      this.stepArgs = detail.argsRaw;
      this.stepOutput = detail.kind === 'think' ? detail.text : detail.output;
      this.stepDiff = detail.diffs;
      this.stepTruncated = detail.truncated;
      if (detail.name.length > 0) {
        this.stepTitle = detail.name;
      }
    } catch (err) {
      this.stepError = errorText(err);
    } finally {
      this.stepLoading = false;
    }
  }

  private stepStateLabel(): string {
    if (this.stepState === 'running') {
      return '运行中';
    }
    if (this.stepState === 'error') {
      return '失败';
    }
    if (this.stepState === 'stopped') {
      return '已停止';
    }
    return this.stepState.length > 0 ? '完成' : '';
  }

  @Builder
  stepBlock(label: string, body: string) {
    Column() {
      Text(label)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ bottom: Theme.gapXs })
      Text(body)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .fontFamily('monospace')
        .width('100%')
        .textAlign(TextAlign.Start)
        .copyOption(CopyOptions.LocalDevice)
        .padding(Theme.gapSm)
        .backgroundColor(Theme.markdownCodeBlock)
        .borderRadius(Theme.radiusMd)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ bottom: Theme.gap })
  }

  /** 一步的明细：参数 / 输出 / 改动，正文都可能很长，所以整块可滚。 */
  @Builder
  stepSheet() {
    Column() {
      Row() {
        Text(this.stepTitle.length > 0 ? this.stepTitle : '这一步')
          .fontSize(Theme.fontTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.stepStateLabel().length > 0) {
          Text(this.stepStateLabel())
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .margin({ left: Theme.gapSm })
        }
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gap })

      if (this.stepLoading) {
        Column() {
          ShimmerLine({ lineWidth: '70%' })
          ShimmerLine({ lineWidth: '52%' })
        }
        .width('100%')
        .padding({ left: Theme.gutter, right: Theme.gutter })
      } else if (this.stepError.length > 0) {
        Text(this.stepError)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.stateErrorPrimary)
          .width('100%')
          .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gutter })
      } else {
        Scroll() {
          Column() {
            if (this.stepTitle.length > 0) {
              this.stepBlock(this.stepKind === 'think' ? '思考' : '工具名称', this.stepTitle)
            }
            if (this.stepArgs.length > 0) {
              this.stepBlock('工具参数', this.stepArgs)
            }
            if (this.stepOutput.length > 0) {
              this.stepBlock('工具结果', this.stepOutput)
            }
            if (this.stepDiff.length > 0) {
              this.stepBlock('文件改动', this.stepDiff)
            }
            if (this.stepTruncated) {
              Text('正文太长，电脑只回了前一段')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelTertiary)
                .width('100%')
                .margin({ bottom: Theme.gap })
            }
            if (this.stepArgs.length === 0 && this.stepOutput.length === 0 && this.stepDiff.length === 0) {
              Text('这一步没有留在电脑上的正文')
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.labelTertiary)
                .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gutter })
        }
        .width('100%')
        .scrollBar(BarState.Auto)
        .constraintSize({ maxHeight: '60%' })
        .align(Alignment.TopStart)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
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
        .fontColor(Theme.stateErrorPrimary)
        .width('100%')
        .maxLines(4)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (item.errorCode.length > 0) {
        Text(item.errorCode)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 2 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(Theme.bgLayer2)
    .borderRadius(Theme.radiusMd)
    .border({ width: 1, color: Theme.stateErrorPrimary })
    .margin({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 6 })
  }

  /** 压缩行的文案：安卓版是「上下文已压缩 N 条历史记录（约 M tokens）」。 */
  private compactionText(item: HistoryItem): string {
    if (item.shadowedItems > 0) {
      const tail = item.shadowedTokens > 0 ? `（约 ${Parse.compact(item.shadowedTokens)} tokens）` : '';
      return `上下文已压缩 ${item.shadowedItems} 条历史记录${tail}`;
    }
    if (item.summary.length > 0) {
      return `上下文已压缩 · ${item.summary}`;
    }
    return '上下文已压缩，更早的细节被收起';
  }

  @Builder
  messageRow(item: HistoryItem) {
    if (item.kind === ITEM_MESSAGE) {
      MessageBubble({
        item: item,
        onOpenStep: (callId: string) => {
          this.openToolStep(callId);
        },
        onOpenStepRow: (step: StepInfo) => {
          this.openStepRow(step);
        }
      })
    } else if (item.kind === ITEM_COMPACTION) {
      this.noticeLine(this.compactionText(item), Theme.labelTertiary)
    } else if (item.kind === ITEM_COMMAND) {
      this.noticeLine(item.state === 'running' ? '命令 执行中…' : '命令 已完成', Theme.labelSecondary)
    } else if (item.kind === ITEM_TURN_ERROR) {
      this.errorLine(item)
    } else if (item.kind === ITEM_MAX_TOKENS) {
      this.noticeLine('本轮输出达到上限，被截断了', Theme.stateWarnPrimary)
    } else if (item.kind === ITEM_TURN_ABORTED) {
      this.noticeLine('上次回复已中断，已保存收到的内容，可重新生成。', Theme.labelTertiary)
    } else if (item.kind === ITEM_QUESTION_REPLY) {
      this.noticeLine(item.text.length > 0 ? item.text : '已提交回答', Theme.labelSecondary)
    }
  }

  /**
   * 「上次看到这儿 · 点一下跳过去」分隔条（安卓版同款）。
   *
   * 点一下把这一条滚到视野里，然后收起分隔条——它只用来指路，留着会一直占一行。
   */
  @Builder
  readMarkDivider() {
    Row() {
      Divider()
        .layoutWeight(1)
        .color(Theme.borderL2)
        .strokeWidth(0.5)
      Text('上次看到这儿 · 点一下跳过去')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.brandPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ left: Theme.gapSm, right: Theme.gapSm })
      Divider()
        .layoutWeight(1)
        .color(Theme.borderL2)
        .strokeWidth(0.5)
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.touchTarget })
    .accessibilityText('上次看到这儿，点一下跳到这一条')
    .onClick(() => {
      const at: number = this.markIndex + (this.hasMore ? 1 : 0);
      if (at >= 0) {
        this.scroller.scrollToIndex(at);
      }
      this.markIndex = -1;
    })
  }

  /**
   * 右侧轮次导航：每条用户提问一根小横杠（对齐 DSH 会话右侧的轮次条）。
   * 当前停的那一根最长、用主色；手按住或鼠标悬停一根，左边浮出那一轮的指令；
   * 点一根直接滚到那一轮。
   */
  @Builder
  turnRail() {
    Column() {
      // 横杠多到超出一屏时只在这个框里滚（DSH 的 `.scroller`），两端留 24vp 渐隐
      Scroll(this.railScroller) {
        Column({ space: RAIL_MARK_GAP }) {
          ForEach(this.turnAnchors, (anchor: number, index: number) => {
            // 2vp 的横杠本身点不着，外面套一层 20×16 的热区
            // 长度照 DSH：静止 scaleX(0.6)、按住预览 0.9、当前 1.0（基准 20vp）
            Column() {
              Row()
                .width(index === this.activeTurn ? 20 : (index === this.railPreview ? 18 : 12))
                .height(2)
                .borderRadius(2)
                .backgroundColor(index === this.activeTurn ? Theme.labelPrimary
                  : (index === this.railPreview ? Theme.labelTertiary : Theme.borderL4))
            }
            .width(20)
            .height(16)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.End)
            .accessibilityText(`跳到第 ${index + 1} 轮提问`)
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                // 手一放上去就出提示卡，不用等长按判定
                this.railPreview = index;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                setTimeout(() => {
                  if (this.railPreview === index) {
                    this.railPreview = -1;
                  }
                }, 1200);
              }
            })
            .onHover((isHover: boolean) => {
              if (isHover) {
                this.railPreview = index;
              } else if (this.railPreview === index) {
                this.railPreview = -1;
              }
            })
            .onClick(() => {
              this.jumpToTurn(index);
            })
          }, (anchor: number, index: number) => `t|${anchor}|${index}`)
        }
        .width(RAIL_HIT)
        .alignItems(HorizontalAlign.End)
        .padding({ top: RAIL_INSET, bottom: RAIL_INSET })
      }
      .width(RAIL_HIT)
      .height(this.railViewH())
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(RAIL_FADE) })
      .onDidScroll((xOffset: number, yOffset: number, state: ScrollState) => {
        const y: number = this.railScroller.currentOffset().yOffset;
        if (Math.abs(y - this.railScrollY) > 0.5) {
          this.railScrollY = y;
        }
      })
    }
    .width(RAIL_HIT)
    .alignItems(HorizontalAlign.End)
    .padding({ top: RAIL_TOP, right: 4 })
  }

  /**
   * 轮次提示卡：手指按住 / 鼠标悬停在某根横杠上时，把那一轮的用户指令显示出来
   * （对齐 DSH `TurnNavigator` 的 `.preview`：第一行是提问，下面最多三行回复）。
   * 触屏没有 hover，所以按住即出；松手后停 1.2s 再收，够看清一行。
   */
  @Builder
  railPreviewCard() {
    if (this.railPreview >= 0 && this.railPreview < this.turnAnchors.length) {
      Column() {
        Text(this.turnPrompt(this.railPreview))
          .fontSize(Theme.fontChip)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.turnReply(this.railPreview).length > 0) {
          Text(this.turnReply(this.railPreview))
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelTertiary)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .margin({ top: Theme.gapXs })
        }
      }
      .width(RAIL_CARD_W)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gap, right: Theme.gap, top: 10, bottom: 10 })
      .borderRadius(Theme.radiusLg)
      .backgroundColor(Theme.bgLayer1)
      .shadow({ radius: 16, color: Theme.shadowSoft, offsetY: 4 })
      .constraintSize({ maxHeight: 100 })
      .hitTestBehavior(HitTestMode.None)
      .transition(TransitionEffect.OPACITY.animation({ duration: 120, curve: Curve.EaseOut }))
      .onAreaChange((oldValue: Area, newValue: Area) => {
        const h: number = Number(newValue.height);
        if (h > 0 && Math.abs(h - this.railCardH) > 1) {
          this.railCardH = h;
        }
      })
    }
  }

  /** 内容列宽：窄屏铺满；宽屏（平板 / 折叠展开）按 DSH 的 760vp 居中。 */
  private columnW(): string | number {
    if (this.railAreaW < 840) {
      return '100%';
    }
    return 760;
  }

  @Builder
  messageList() {
    List({ scroller: this.scroller }) {
      if (this.hasMore) {
        ListItem() {
          Row() {
            Text(this.loadingMore ? '加载中…' : '加载更早')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.brandPrimary)
          }
          .width('100%')
          .constraintSize({ minHeight: Theme.rowHeight })
          .justifyContent(FlexAlign.Center)
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.loadEarlier();
          })
        }
      }
      ForEach(this.items, (item: HistoryItem, index: number) => {
        ListItem() {
          Column() {
            if (index === this.markIndex) {
              this.readMarkDivider()
            }
            this.messageRow(item)
          }
          .width('100%')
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
      if (!this.loaded && this.items.length === 0) {
        // 历史还没回来：先铺骨架气泡，别让用户先看到「还没有消息」再变成消息
        ListItem() {
          SkeletonBubbles({ count: 3 })
        }
      }
      if (this.loaded && this.items.length === 0 && this.approvals.length === 0 && this.questions.length === 0) {
        ListItem() {
          Column() {
            Text('空会话')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelSecondary)
            Text('在下面输入框里发第一条消息')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .margin({ top: 6 })
          }
          .width('100%')
          .height(160)
          .justifyContent(FlexAlign.Center)
        }
      }
    }
    .width(this.columnW())
    .height('100%')
    .padding({ top: 16, bottom: 4, left: Theme.gap, right: Theme.gap })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .onScrollIndex((start: number, end: number) => {
      // 滚到顶自动翻页，省一次点击
      if (start === 0 && this.hasMore && !this.loadingMore) {
        this.loadEarlier();
      }
      // 高亮跟着视口走：取「已经滚过去的那一轮」
      let at: number = 0;
      for (let i = 0; i < this.turnAnchors.length; i++) {
        if (this.turnAnchors[i] <= start) {
          at = i;
        }
      }
      if (at !== this.activeTurn) {
        this.activeTurn = at;
      }
      if (this.railPreview < 0) {
        this.railFollow(at);
      }
    })
  }

  /** 扇形菜单开关：弹簧曲线，和抽屉同一套手感。 */
  private toggleFan(open: boolean): void {
    if (this.fanOpen === open && this.fanProgress > 0.002) {
      return;
    }
    this.fanOpen = open;
    animateTo({ duration: open ? Theme.motionBase : Theme.motionFast, curve: curves.springMotion(0.42, 0.92) }, () => {
      this.fanProgress = open ? 1 : 0;
    });
  }

  /** 扇形里的一项：圆钮 + 图标 + 文案，随进度从凸耳中心放射出去。 */
  @Builder
  fanItem(index: number, icon: Resource, label: string, action: () => void) {
    Column() {
      Stack() {
        Circle()
          .width(44)
          .height(44)
          .fill(Theme.bgLayer1)
          .shadow({ radius: 12, color: Theme.shadowScrim, offsetY: 3 })
        SymbolGlyph(icon)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelPrimary])
      }
      .width(44)
      .height(44)

      Text(label)
        .fontSize(Theme.fontMicro)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
        .margin({ top: 2 })
    }
    .width(FAN_ITEM)
    .alignItems(HorizontalAlign.Center)
    .position({ x: this.fanX(index), y: this.fanY(index) })
    .scale({ x: 0.6 + 0.4 * this.fanProgress, y: 0.6 + 0.4 * this.fanProgress })
    .opacity(this.fanProgress)
    .accessibilityText(label)
    .onClick(() => {
      this.toggleFan(false);
      action();
    })
  }

  /**
   * 扇形快捷菜单（对齐安卓 `FanLauncherMenu`）：
   * 长按导轨凸耳展开，五个常用入口从凸耳往右摊开，点空白处收起。
   */
  /** 扇形第 index 项相对凸耳圆心的位置（已完成进度换算）。 */
  private fanX(index: number): number {
    return RAIL_CENTER + Math.cos(FAN_ANGLES[index] * Math.PI / 180) * FAN_RADIUS * this.fanProgress - FAN_ITEM / 2;
  }

  private fanY(index: number): number {
    return RAIL_LOBE_TOP + RAIL_LOBE / 2 + Math.sin(FAN_ANGLES[index] * Math.PI / 180) * FAN_RADIUS * this.fanProgress - FAN_ITEM / 2;
  }

  /**
   * 扇形快捷菜单（对齐安卓 `FanLauncherMenu`）：
   * 长按导轨凸耳展开，四个常用入口从凸耳往右摊开，点空白处收起。
   * 每一项都是绝对定位——用 Row + 负 margin 试过，20vp 宽的容器会把 88vp 的项挤没。
   */
  @Builder
  fanMenu() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 只做「点空白处收起」的点击层，不铺黑色：长按误触时不会把整屏压黑一下
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Transparent)

      this.fanItem(0, Icons.add, '新会话', () => {
        this.newSessionNow();
      })
      this.fanItem(1, Icons.grid, '模型', () => {
        const modelParams: Record<string, string> = { 'sessionId': this.activeId };
        this.nav.pushPathByName('models', modelParams);
      })
      this.fanItem(2, Icons.clock, '定时', () => {
        const schParams: Record<string, string> = { 'sessionId': this.activeId };
        this.nav.pushPathByName('schedules', schParams);
      })
      this.fanItem(3, Icons.settings, '设置', () => {
        this.nav.pushPathByName('settings', '');
      })
    }
    .width('100%')
    .height('100%')
    .onClick(() => {
      this.toggleFan(false);
    })
  }

  @Builder
  swipeHint() {
    // 安卓版 SwipeHintOverlay 的鸿蒙版：一张贴左边的提示卡，箭头来回呼吸
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        Row() {
          SymbolGlyph(Icons.chevronRight)
            .fontSize(Theme.iconSizeSm)
            .fontColor([Theme.brandPrimary])
            .translate({ x: this.hintPulse ? 10 : 0 })
            .animation({ duration: 700, curve: Curve.EaseInOut })
          Text('从左边缘往右滑')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelPrimary)
            .margin({ left: Theme.gapSm })
        }
        .alignItems(VerticalAlign.Center)

        Text('拉出会话列表、工作区与设备切换；收起时往左滑或点空白处')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .margin({ top: 4 })

        Text('知道了')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.brandPrimary)
          .constraintSize({ minHeight: Theme.touchTarget })
          .onClick(() => {
            this.dismissHint(true);
          })
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
      .backgroundColor(Theme.bgLayer3)
      .borderRadius(Theme.radiusLg)
      .shadow({ radius: 16, color: Theme.shadowSoft, offsetY: 4 })
      .width(248)
      .margin({ left: Theme.gutter, top: 150 })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  /**
   * 打开半模态：整页只有一个 bindSheet，靠 sheetKind 决定内容。
   * 之前四个 bindSheet 分别挂在背景层 / 内容 Column / 输入器 Column / 内层 Stack 上，
   * 嵌套挂载时 ArkUI 偶尔会留下没有回收的遮罩层（表现为「点一下之后屏幕上多一层黑」）。
   */
  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  private closeSheet(): void {
    this.sheetOpen = false;
  }

  /** 半模态内容分发。 */
  @Builder
  sheetContent() {
    if (this.sheetKind === 'step') {
      this.stepSheet()
    } else if (this.sheetKind === 'tasks') {
      this.tasksSheet()
    } else {
      this.menuSheet()
    }
  }

  build() {
    // 外层 Stack：内容层 → 遮罩层 → 抽屉面板 → 边缘热区，自下而上叠
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() {
      // 背景层：铺满到状态栏 / 手势条下面，内容自身保持默认安全区避让。
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgLayer1)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.topBar()
        if (this.activeId.length > 0) {
          Stack({ alignContent: Alignment.TopEnd }) {
            // 宽屏时消息列居中（窄屏 columnW 返回 100%，行为不变）
            Column() {
              this.messageList()
            }
            .width('100%')
            .height('100%')
            .alignItems(HorizontalAlign.Center)
            if (this.turnAnchors.length > 1) {
              this.turnRail()
            }
            if (this.turnAnchors.length > 1 && this.previewMarkVisible()) {
              Column() {
                this.railPreviewCard()
              }
              .width('100%')
              .height('100%')
              .alignItems(HorizontalAlign.End)
              .justifyContent(FlexAlign.Start)
              .padding({ top: this.previewTop(), right: RAIL_HIT + RAIL_CARD_GAP })
              .hitTestBehavior(HitTestMode.None)
              .accessibilityLevel('no')
            }
          }
          .width('100%')
          .layoutWeight(1)
          .onAreaChange((oldValue: Area, newValue: Area) => {
            const h: number = Number(newValue.height);
            if (h > 0 && Math.abs(h - this.railAreaH) > 1) {
              this.railAreaH = h;
            }
            const w: number = Number(newValue.width);
            if (w > 0 && Math.abs(w - this.railAreaW) > 1) {
              this.railAreaW = w;
            }
          })
          if (this.running && this.liveSteps.length > 0) {
            LiveStepsBar({
              steps: this.liveSteps,
              onOpenStep: (step: StepInfo) => {
                this.openStepRow(step);
              }
            })
          } else if (this.running) {
            // 模型还没吐出第一个 live-step：安卓版这里写「正在思考中」，我们给呼吸条 + 状态词
            Row() {
              ShimmerLine({ lineWidth: '42%' })
              Text('正在思考中')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelTertiary)
                .margin({ left: Theme.gapSm })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapSm })
          }
          // 任务条、目标条、输入卡共用同一个居中列：宽屏（平板/折叠）时三者同宽才对得齐
          Column() {
            this.taskBar()
            this.goalBar()
            ChatComposer({
              running: this.running,
              queueCount: this.queueCount,
              disabled: this.linkState === 'stale',
              modelLabel: this.currentModel,
              modelKey: `${this.currentProvider}/${this.currentModelId}`,
              effortLabel: this.currentEffort.length > 0 ? this.effortLabel(this.currentEffort) : '',
              currentEffort: this.currentEffort,
              efforts: this.currentEfforts,
              effortNames: this.currentEffortNames,
              models: this.models,
              sessionId: this.activeId,
              statsLine: this.composerStats(),
              onSend: (text: string, clientMessageId: string) => {
                this.send(text, clientMessageId);
              },
              onSendImage: (text: string, mediaType: string, base64: string, clientMessageId: string) => {
                this.sendImage(text, mediaType, base64, clientMessageId);
              },
              onStop: () => {
                this.stopTurn();
              },
              onCommand: (line: string) => {
                this.sendCommand(line);
              },
              onPickModelAt: (provider: string, model: string) => {
                this.pickModelAt(provider, model);
              },
              onPickEffort: (effort: string, label: string) => {
                this.pickEffort(effort, label);
              },
              onRequestModels: () => {
                this.loadModels();
              }
            })
          }
          .width(this.columnW())
          .constraintSize({ maxWidth: 792 })
        } else {
          this.welcomeView()
        }
      }
      .width('100%')
      .height('100%')

    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
    .bindSheet($$this.sheetOpen, this.sheetContent(), {
      // 会话操作有 13 行，MEDIUM 高度装不下、底部那几项既看不到也滚不到，
      // 所以菜单用 LARGE；步骤详情 / 任务清单内容少，保持 MEDIUM。
      height: this.sheetKind === 'menu' ? SheetSize.LARGE : SheetSize.MEDIUM,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      onDisappear: () => {
        this.sheetOpen = false;
        this.sheetKind = '';
      }
    })
      // 遮罩：透明度跟手（0 时整层不渲染，避免吃掉点击）
      if (this.drawerProgress > 0.002) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Theme.bgMask3)
          .opacity(this.drawerProgress)
          .onClick(() => {
            this.closeDrawer();
          })
      }

      // 抽屉面板：位移跟手，右侧投影只在拉开时出现
      WorkbenchDrawer({
        nav: this.nav,
        activeSessionId: this.activeId,
        refreshTick: this.drawerTick,
        reveal: 0.55 + 0.45 * this.drawerProgress,
        onPickSession: (sessionId: string, title: string) => {
          this.snapDrawer(false);
          this.switchToSession(sessionId, title);
        },
        onNewSession: () => {
          this.newSessionNow();
        },
        onNewSessionAt: (cwd: string) => {
          // 工作区行尾的「＋」：直接在那个目录里建，不再弹路径面板
          this.closeDrawer();
          this.createSessionAt(cwd);
        },
        onClose: () => {
          this.closeDrawer();
        },
        onOpenSearch: () => {
          this.snapDrawer(false);
          this.nav.pushPathByName('search', '');
        },
        onSessionChanged: () => {
          this.drawerTick = this.drawerTick + 1;
          this.refreshActiveTitle();
        },
        onAddDevice: () => {
          this.closeDrawer();
          this.nav.pushPathByName('pair', '');
        },
        onHostChanged: () => {
          this.drawerTick = this.drawerTick + 1;
        }
      })
      .width(DRAWER_WIDTH)
      .height('100%')
      .translate({ x: -DRAWER_WIDTH + DRAWER_WIDTH * this.drawerProgress })
      .shadow({
        radius: 24,
        color: Theme.shadowSoft,
        offsetX: 2,
        offsetY: 0
      })

      // 边缘感应带（安卓版的 EdgeRail）：收起时左边缘有一条 3vp 细轨，
      // 点细轨或从边缘往右拖都能拉开（跟手进度见 onEdgeDrag）。
      // 带宽 20vp：再宽会盖住对话框左侧的模型 chip（模拟器 density=4，
      // 20vp 只占 0..80px）。x<40px 的横向滑动仍会先被系统返回手势吃掉，
      // 所以自动化测试请从 x≈50px 起拖。
      if (this.drawerProgress < 0.002) {
        Stack({ alignContent: Alignment.TopStart }) {
          // 感应带：只有这 20vp 宽的透明层接管手势，其余区域点击照常穿透
          Column()
            .width(EDGE_RAIL)
            .height('100%')
            .onClick(() => {
              this.snapDrawer(true);
            })
            .gesture(
              // 长按 → 扇形菜单；横拖 → 跟手拉抽屉。用 Exclusive 让两者互斥，
              // 否则长按时手指轻微横移会被 PanGesture 抢走。
              GestureGroup(GestureMode.Exclusive,
                LongPressGesture({ repeat: false, duration: 380 })
                  .onAction(() => {
                    this.toggleFan(true);
                  }),
                PanGesture({ direction: PanDirection.Horizontal, distance: 8 })
                  .onActionUpdate((event: GestureEvent) => {
                    this.onEdgeDrag(event.offsetX);
                  })
                  .onActionEnd(() => {
                    this.snapDrawer(this.drawerProgress > 0.35);
                  })
                  .onActionCancel(() => {
                    this.snapDrawer(false);
                  })
              )
            )
        }
        .width(EDGE_RAIL)
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // 扇形快捷菜单：长按导轨凸耳展开（安卓 FanLauncherMenu）
      if (this.fanProgress > 0.002) {
        this.fanMenu()
      }

      // 新手引导：第一次进工作台，且在欢迎页（还没有选中会话）时提示一次
      if (this.hintVisible && this.hostReady) {
        this.swipeHint()
      }
    }
    .width('100%')
    .height('100%')
  }
}