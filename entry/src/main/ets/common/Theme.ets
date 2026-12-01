/**
 * 视觉令牌 —— 取色方式与数值都对齐 HarmonyOS Design。
 * 官方通用设计原则是四条：差异性 / 一致性 / 灵活性 / 兼容性（OpenHarmony UX 设计 app-ux-design.md）。
 *
 * 1) 颜色不再是硬编码的 #RRGGBB，而是资源引用 app.color.dsh_*：
 *    - 浅色值在 resources/base/element/color.json
 *    - 深色值在 resources/dark/element/color.json
 *    系统切深浅色时由资源框架自动替换，页面不需要任何重建逻辑；
 *    App 也不再钉死深色（见 EntryAbility：跟随系统，用户可在设置里覆盖）。
 * 2) 间距走 4 / 8 / 12 / 16 四档（官方基础网格 8vp、小控件 4vp；官方把 <16vp 的间距列为
 *    「过于拥挤」项）。其中 gap(12) 属于「4 的倍数例外」，只用于卡片内部元素间距，
 *    页面边距一律 gutter(16)、区块之间 gapLg(16)。
 *    圆角按「容器 16 / 小组件 12 / 控件 8」分档、字号走 12 / 14 / 16 / 18 / 20 / 24 fp 的梯度、
 *    触控热区不小于 40vp —— 都做成常量，页面只引用这里。
 */
export class Theme {
  // ---------------- 颜色 ----------------
  // 背景层次
  static readonly bg: Resource = $r('app.color.dsh_bg');
  /** 侧栏 / 抽屉底色（DSH：浅 #F9FAFB，深 #1B1B1C） */
  static readonly sidebar: Resource = $r('app.color.dsh_sidebar');
  static readonly surface: Resource = $r('app.color.dsh_surface');
  static readonly surfaceAlt: Resource = $r('app.color.dsh_surface_alt');
  static readonly surfaceHi: Resource = $r('app.color.dsh_surface_hi');
  /** 比背景更暗的一层（代码块、输入框底），用于「下沉」语义。 */
  static readonly surfaceSunken: Resource = $r('app.color.dsh_surface_sunken');
  static readonly divider: Resource = $r('app.color.dsh_divider');
  /** 描边：卡片/输入框在浅色下需要一条细边才站得住。 */
  static readonly stroke: Resource = $r('app.color.dsh_stroke');
  /** 半模态之外的遮罩（尽量用 bindSheet，它自带遮罩）。 */
  static readonly scrim: Resource = $r('app.color.dsh_scrim');
  /** 抽屉遮罩：比普通遮罩更实，避免底层文字透过抽屉边缘看起来像「字压字」 */
  static readonly scrimStrong: Resource = $r('app.color.dsh_scrim_strong');

  // 文字
  static readonly text: Resource = $r('app.color.dsh_text');
  static readonly textDim: Resource = $r('app.color.dsh_text_dim');
  static readonly textFaint: Resource = $r('app.color.dsh_text_faint');

  // 品牌与语义色
  static readonly accent: Resource = $r('app.color.dsh_accent');
  static readonly accentDim: Resource = $r('app.color.dsh_accent_dim');
  static readonly accentText: Resource = $r('app.color.dsh_accent_text');
  static readonly success: Resource = $r('app.color.dsh_success');
  static readonly successDim: Resource = $r('app.color.dsh_success_dim');
  static readonly warn: Resource = $r('app.color.dsh_warn');
  static readonly warnDim: Resource = $r('app.color.dsh_warn_dim');
  static readonly danger: Resource = $r('app.color.dsh_danger');
  static readonly dangerDim: Resource = $r('app.color.dsh_danger_dim');

  // 图标
  static readonly icon: Resource = $r('app.color.dsh_icon');
  static readonly iconDim: Resource = $r('app.color.dsh_icon_dim');

  // 气泡（浅色下用户气泡也要够浅，深色文字才读得清）
  static readonly bubbleUser: Resource = $r('app.color.dsh_bubble_user');
  static readonly bubbleAssistant: Resource = $r('app.color.dsh_bubble_assistant');
  static readonly bubbleTool: Resource = $r('app.color.dsh_bubble_tool');

  // 代码块
  static readonly codeBg: Resource = $r('app.color.dsh_code_bg');
  static readonly codeText: Resource = $r('app.color.dsh_code_text');

  // ---------------- 圆角（vp）----------------
  /** 容器 / 卡片 / 半模态内块 */
  static readonly radius: number = 16;
  /** 小组件：列表项、输入框、次级卡片 */
  static readonly radiusSm: number = 12;
  /** 控件：chip、标签、小按钮 */
  static readonly radiusXs: number = 8;
  /** 大容器：整页底部面板 */
  static readonly radiusLg: number = 24;
  /** 胶囊：主按钮、搜索框、标签 */
  static readonly radiusPill: number = 999;
  /** 卡片/面板圆角：DSH 的 --dsw-radius-panel 是 28。 */
  static readonly radiusPanel: number = 28;
  /** 小控件高度：DSH 的 chip / 圆钮都是 28。 */
  static readonly controlSm: number = 28;
  /** 主按钮（发送圆钮）直径：DSH 的 .primary 是 34。 */
  static readonly controlLg: number = 34;

  // ---------------- 间距（vp，8 的倍数）----------------
  static readonly gapXs: number = 4;
  static readonly gapSm: number = 8;
  static readonly gap: number = 12;
  static readonly gapLg: number = 16;
  /** 页面左右安全边距 */
  static readonly gutter: number = 16;

  // ---------------- 字号（fp）----------------
  // 对齐 DSH Harness 前端的实测层级（侧栏基底 14px）：行标题 14 / 副标题 12 / 时间 10。
  // 这是个信息密度很高的列表 / 聊天 / 日志类应用，一屏要放下的行数多，字号越大越难用。
  /** 时间戳 / 极小的角标（对齐 DSH 的 10px 时间档） */
  static readonly fontMicro: number = 10;
  /** 辅助信息 / 角标 */
  static readonly fontTiny: number = 11;
  /** 次要文字、列表副标题（13fp：唯一一个非偶数档，用来和 12/14 拉开层级） */
  static readonly fontSmall: number = 12;
  /** 正文 */
  static readonly fontBody: number = 14;
  /** 区块标题 / 小标题 */
  static readonly fontTitle: number = 15;
  /** 页面主标题 */
  static readonly fontLarge: number = 17;
  /** 大标题 / 空态主文案 / 大数字 */
  static readonly fontH2: number = 19;

  // ---------------- 触控与尺寸（vp）----------------
  /** 最小可点热区（HarmonyOS 规范：不小于 40vp） */
  static readonly touchTarget: number = 40;
  /** 单行列表项最小高度 */
  static readonly rowHeight: number = 56;
  /** 顶部栏高度 */
  static readonly topBarHeight: number = 56;
  /** 图标尺寸（HarmonyOS：绘制区 22vp + 安全边，取 24vp） */
  static readonly iconSize: number = 24;
  /** 小图标：列表内联、角标、状态点旁的辅助图标 */
  static readonly iconSizeSm: number = 20;
  /** 正文行高倍数 */
  static readonly lineHeightBody: number = 1.5;

  // ---------------- 动效（ms）----------------
  /** 常规状态切换 / 展开收起 */
  static readonly motionFast: number = 150;
  /** 页面与半模态的进出场 */
  static readonly motionBase: number = 250;
  static readonly motionSlow: number = 350;
}
