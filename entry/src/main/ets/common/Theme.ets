/**
 * 视觉令牌 —— 键名**照搬 DSH Harness 前端的设计令牌**，不再自拟一套。
 *
 * DSH 前端（`@deepseek-ai/dsh-client-ui-theme/src/styles/design-platform.css` 与 `base.css`）
 * 把颜色分成三层 CSS 变量；本工程按同一套键名落成 ArkUI 的颜色资源，只把变量名里的
 * 连字符换成下划线（HarmonyOS 资源名不允许 `-`），所以对着 DSH 源码能一行对一行：
 *
 *   DSH 变量名                     →  本工程 `app.color.*`             →  TS 侧
 *   --dsw-alias-label-primary      →  dsw_alias_label_primary         →  Theme.labelPrimary
 *   --dsw-alias-bg-layer-1         →  dsw_alias_bg_layer_1            →  Theme.bgLayer1
 *   --dsw-specific-sidebar-fill    →  dsw_specific_sidebar_fill       →  Specific.sidebarFill
 *   --dsw-specific-bubble          →  dsw_specific_bubble             →  Specific.bubble
 *
 * 三层含义（照 DSH 原意）：
 *   --dsw-static-*    调色板原值（bluish / deepseek / green / amber / red …）
 *   --dsw-alias-*     语义层：label-*（文字）、bg-*（底色）、border-*（描边）、state-*（状态）
 *   --dsw-specific-*  产品特定层：sidebar-fill、bubble、input-major、menu …
 *
 * 颜色**值**的来源与偏差：DSH 的十六进制原值写在括号里；凡是为了满足 4.5:1 正文对比度
 * 而改过的都标了「对比度调整」。颜色都放资源文件（浅色 resources/base/element/color.json、
 * 深色 resources/dark/element/color.json），系统切深浅色时自动替换，页面不需要重建逻辑。
 *
 * 圆角与动效同样取 DSH 的 `--dsw-radius-*` / `--ds-transition-duration-*`；
 * 间距与字号 DSH 是写在组件 CSS 里的，没有令牌，这里的刻度是本工程自定的（标注了）。
 */
export class Theme {
  // ================= 颜色：--dsw-alias-bg-* =================
  /** 页面底色。DSH 的 bg-base 浅色是纯白 #FFFFFF、深色 #151517；这里浅色用 #F1F3F5
   *  （灰画布 + 白卡片的分层更适合本应用的长列表），深色用 #000000。对比度调整。 */
  static readonly bgBase: Resource = $r('app.color.dsw_alias_bg_base');
  /** 卡片 / 内容层（DSH 浅色 #FFFFFF、深色 bluish-875 #232324）。 */
  static readonly bgLayer1: Resource = $r('app.color.dsw_alias_bg_layer_1');
  /** 次级容器：列表块、设置行（DSH 浅色 #FFFFFF、深色 bluish-850 #2C2C2E）。 */
  static readonly bgLayer2: Resource = $r('app.color.dsw_alias_bg_layer_2');
  /** 三级容器：chip 底、hover 行、骨架条（DSH 深色 bluish-800 #353638）。 */
  static readonly bgLayer3: Resource = $r('app.color.dsw_alias_bg_layer_3');
  /** 遮罩层 24%（深色 50%）。 */
  static readonly bgMask1: Resource = $r('app.color.dsw_alias_bg_mask_1');
  /** 重遮罩 48%：抽屉拉开时盖住正文，避免「字压字」。 */
  static readonly bgMask3: Resource = $r('app.color.dsw_alias_bg_mask_3');

  // ================= 颜色：--dsw-alias-border-* =================
  /** 分隔线（DSH border-l2 = rgba(0,0,0,.1)；这里用等价的实色，省一次混合）。 */
  static readonly borderL2: Resource = $r('app.color.dsw_alias_border_l2');
  /** 卡片描边（DSH border-l4 = rgba(0,0,0,.16)）。 */
  static readonly borderL4: Resource = $r('app.color.dsw_alias_border_l4');
  /** 会话头 / 面板分隔线（DSH border-l3 = rgba(0,0,0,.12) / 深色 rgba(255,255,255,.16)）。 */
  static readonly borderL3: Resource = $r('app.color.dsw_alias_border_l3');

  // ================= 颜色：--dsw-alias-interactive-bg-* =================
  /** 行 hover / 按下底色（DSH interactive-bg-hover：浅 rgba(38,49,72,.06) / 深 rgba(255,255,255,.08)）。 */
  static readonly interactiveBgHover: Resource = $r('app.color.dsw_alias_interactive_bg_hover');

  // ================= 颜色：--dsw-alias-label-* =================
  /** 主文字（DSH bluish-1000 #0F1115 / bluish-50）。 */
  static readonly labelPrimary: Resource = $r('app.color.dsw_alias_label_primary');
  /** 次要文字（DSH bluish-700 #61666B / bluish-300 #CFD3D6，与 DSH 同值）。 */
  static readonly labelSecondary: Resource = $r('app.color.dsw_alias_label_secondary');
  /** 三级文字 / 时间戳（DSH bluish-600 #81858C / bluish-400 #ADB2B8；这里压深到满足 4.5:1）。 */
  static readonly labelTertiary: Resource = $r('app.color.dsw_alias_label_tertiary');
  /** 彩色底上的文字（DSH label-on-color：浅色白字 / 深色深字）。 */
  static readonly labelOnColor: Resource = $r('app.color.dsw_alias_label_on_color');

  // ================= 颜色：品牌与状态 =================
  /** 品牌主色。DSH 的 brand-primary 是近黑（浅 #0F1115 / 深 #F9FAFB）、蓝色在 state-business-primary；
   *  本工程把主色当「可点的强调色」用（发送钮、选中态），故取鸿蒙蓝 #0A59F7 / #5B8CFF。 */
  static readonly brandPrimary: Resource = $r('app.color.dsw_alias_brand_primary');
  /** 蓝的浅底（DSH state-business-tertiary = deepseek-100 #E4EDFD，这里近同）。 */
  static readonly stateBusinessTertiary: Resource = $r('app.color.dsw_alias_state_business_tertiary');
  /** 成功（DSH state-success-primary = green-500 #22C55E；这里压深以满足 4.5:1）。 */
  static readonly stateSuccessPrimary: Resource = $r('app.color.dsw_alias_state_success_primary');
  /** 成功的浅底（DSH state-success-tertiary = green-100 #E6FAED）。 */
  static readonly stateSuccessTertiary: Resource = $r('app.color.dsw_alias_state_success_tertiary');
  /** 警告（DSH state-warn-primary = amber-500 #F59E0B；这里压深以满足 4.5:1）。 */
  static readonly stateWarnPrimary: Resource = $r('app.color.dsw_alias_state_warn_primary');
  /** 警告的浅底（DSH state-warn-tertiary = amber-100 #FEF5E7）。 */
  static readonly stateWarnTertiary: Resource = $r('app.color.dsw_alias_state_warn_tertiary');
  /** 错误（DSH state-error-primary = red-600 / red-400）。 */
  static readonly stateErrorPrimary: Resource = $r('app.color.dsw_alias_state_error_primary');
  /** 错误的浅底。DSH 的 state-* 只做到 primary/secondary，这里按同一命名规律补 tertiary 档。 */
  static readonly stateErrorTertiary: Resource = $r('app.color.dsw_alias_state_error_tertiary');

  // ================= 颜色：图标与代码 =================
  /** 菜单 / 行尾图标（DSH menu-icon = bluish-800，深色用 label-primary-dimmed）。 */
  static readonly menuIcon: Resource = $r('app.color.dsw_alias_menu_icon');
  /** 代码块底（DSH markdown-code-block = bluish-50 / bluish-900）。 */
  static readonly markdownCodeBlock: Resource = $r('app.color.dsw_alias_markdown_code_block');
  /** 行内代码 / 输入框下沉底（DSH markdown-inline-code = neutral-50 / neutral-800）。 */
  static readonly markdownInlineCode: Resource = $r('app.color.dsw_alias_markdown_inline_code');

  // ================= 阴影（本工程刻度；DSH 是 elevation 变量，这里固化三档） =================
  /** 浮层 / 弹层 / 悬浮卡：柔和（DSH elevation-panel）。 */
  static readonly shadowSoft: string = '#1F000000';
  /** 输入卡、半模态里的块：更淡（DSH elevation-card）。 */
  static readonly shadowCard: string = '#08000000';
  /** 小浮标（轮次提示卡等）：介于两者之间（DSH elevation-prominent 的低透明度档）。 */
  static readonly shadowScrim: string = '#29000000';

  // ================= 圆角（vp）：--dsw-radius-* =================
  /** --dsw-radius-sm 8：控件、chip、标签 */
  static readonly radiusSm: number = 8;
  /** --dsw-radius-md 12：列表项、输入框、次级卡片 */
  static readonly radiusMd: number = 12;
  /** --dsw-radius-lg 16：容器 / 卡片 */
  static readonly radiusLg: number = 16;
  /** --dsw-radius-xl 20：大容器、整页底部面板 */
  static readonly radiusXl: number = 20;
  /** --dsw-radius-panel 28：对话框卡片、半模态内块 */
  static readonly radiusPanel: number = 28;
  /** 胶囊（DSH 没有对应令牌，按需保留）。 */
  static readonly radiusPill: number = 999;

  // ================= 间距（vp，本工程刻度；DSH 无令牌） =================
  static readonly gapXs: number = 4;
  static readonly gapSm: number = 8;
  static readonly gap: number = 12;
  static readonly gapLg: number = 16;
  /** 页面左右安全边距 */
  static readonly gutter: number = 16;

  // ================= 字号（fp，本工程刻度；DSH 写在组件 CSS 里） =================
  // 对齐 DSH 组件实测层级（侧栏基底 14px）：行标题 14 / 副标题 12 / 时间 10。
  /** 时间戳 / 极小的角标（DSH Rows 的时间是 10px） */
  static readonly fontMicro: number = 10;
  /** 辅助信息 / 角标 */
  static readonly fontTiny: number = 10;
  /** 次要文字、列表副标题（DSH 副标题 12px） */
  static readonly fontSmall: number = 11;
  /** DSH 的 .select / .add 这类 chip 用的字号（13/20/500）。 */
  static readonly fontChip: number = 12;
  static readonly lineHeightChip: number = 18;
  /** 正文（DSH 行标题 14px） */
  static readonly fontBody: number = 13;
  /** 区块标题 / 小标题 */
  static readonly fontTitle: number = 14;
  /** 页面主标题 */
  static readonly fontLarge: number = 16;
  /** 大标题 / 空态主文案（DSH HeroShell 大标题 26px，手机端按 19 收） */
  static readonly fontH2: number = 18;

  // ================= 尺寸（vp） =================
  /** 最小可点热区（HarmonyOS 规范：不小于 40vp） */
  static readonly touchTarget: number = 40;
  /** 单行列表项最小高度 */
  static readonly rowHeight: number = 56;
  /** 顶部栏高度 */
  static readonly topBarHeight: number = 56;
  /** 小控件高度（DSH InputBar 的模型 chip 是 28px，组件内写死，这里做成刻度） */
  static readonly controlSm: number = 28;
  /** 主按钮直径（DSH InputBar 的发送圆钮 34px） */
  static readonly controlLg: number = 34;
  /** 图标尺寸（HarmonyOS：绘制区 22vp + 安全边，取 24vp） */
  static readonly iconSize: number = 24;
  /** 小图标：列表内联、角标 */
  static readonly iconSizeSm: number = 20;
  /** 抽屉里的文件夹图标：比 iconSizeSm 再小一号，配合缩小的字号。 */
  static readonly iconSizeXs: number = 16;
  /** 大图标：空态 / 欢迎页的装饰图形（官方 48vp 档） */
  static readonly iconSizeLg: number = 48;
  /** 正文行高倍数 */
  static readonly lineHeightBody: number = 1.5;

  // ================= 动效（ms）：--ds-transition-duration-* =================
  /** 100ms：--ds-transition-duration-fast，常规状态切换 */
  static readonly motionFast: number = 100;
  /** 200ms：--ds-transition-duration */
  static readonly motionBase: number = 200;
  /** 300ms：--ds-transition-duration-slow，页面与半模态进出场 */
  static readonly motionSlow: number = 300;
}

/**
 * `--dsw-specific-*` 层：产品特定的底色。DSH 用这一层放侧栏、气泡、输入框这些
 * 「不属于通用语义、但全站统一」的颜色。
 */
export class Specific {
  /** --dsw-specific-sidebar-fill：侧栏 / 抽屉底色（浅 #F9FAFB / 深 bluish-900 #1B1B1C）。 */
  static readonly sidebarFill: Resource = $r('app.color.dsw_specific_sidebar_fill');
  /** --dsw-specific-bubble：用户气泡底（浅 deepseek-50 #EDF3FE / 深 bluish-850 #2C2C2E）。 */
  static readonly bubble: Resource = $r('app.color.dsw_specific_bubble');
  /** --dsw-specific-input-major：输入卡底色（浅 #FFFFFF / 深 bluish-850 #2C2C2E）。 */
  static readonly inputMajor: Resource = $r('app.color.dsw_specific_input_major');
  /** --dsw-specific-selector：#F5F6F7 / #353638，输入卡左侧「＋」圆钮的底。 */
  static readonly selector: Resource = $r('app.color.dsw_specific_selector');
}