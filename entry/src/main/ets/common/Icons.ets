/**
 * 图标令牌。
 *
 * 用系统符号库（HarmonyOS Symbol）而不是 Unicode 字形或图片：
 *  - 名字都在 Sdk 的符号表里核对过（`ets-loader/sysResource.js` 的 symbol 段，
 *    本工程用的是 4042 个符号的那一版），写错名字编译能过但运行时是空白；
 *  - 单色符号跟随 `fontColor`，深浅色自动适配，不用两套图；
 *  - 尺寸统一 24vp（HarmonyOS 图标绘制区 22vp + 1vp 安全边），见 `Theme.iconSize`。
 *
 * 用法：`SymbolGlyph(Icons.back).fontSize(Theme.iconSize).fontColor(Theme.labelPrimary)`
 */
export class Icons {
  // ---- 导航 / 通用操作 ----
  /** 返回 */
  static readonly back: Resource = $r('sys.symbol.chevron_left');
  /** 关闭 */
  static readonly close: Resource = $r('sys.symbol.xmark');
  /** 新增 */
  static readonly add: Resource = $r('sys.symbol.plus');
  /** 刷新 / 重试 */
  static readonly refresh: Resource = $r('sys.symbol.arrow_clockwise');
  /** 更多 */
  static readonly more: Resource = $r('sys.symbol.more');
  /** 设置 */
  static readonly settings: Resource = $r('sys.symbol.gearshape');
  /** 搜索 */
  static readonly search: Resource = $r('sys.symbol.magnifyingglass');
  /** 菜单（汉堡） */
  static readonly menu: Resource = $r('sys.symbol.line_3_horizontal');

  // ---- 勾选 / 状态 ----
  static readonly check: Resource = $r('sys.symbol.checkmark');
  static readonly checkCircle: Resource = $r('sys.symbol.checkmark_circle_fill');
  static readonly closeCircle: Resource = $r('sys.symbol.xmark_circle_fill');
  static readonly warning: Resource = $r('sys.symbol.exclamationmark_triangle');
  static readonly info: Resource = $r('sys.symbol.info_circle_fill');
  static readonly question: Resource = $r('sys.symbol.questionmark_circle');
  static readonly circleFill: Resource = $r('sys.symbol.circle_fill');

  // ---- 方向 ----
  static readonly chevronRight: Resource = $r('sys.symbol.chevron_right');
  static readonly chevronDown: Resource = $r('sys.symbol.chevron_down');
  static readonly chevronUp: Resource = $r('sys.symbol.chevron_up');
  static readonly arrowUp: Resource = $r('sys.symbol.arrow_up');

  // ---- 业务语义 ----
  /** 文件 */
  static readonly file: Resource = $r('sys.symbol.doc_text');
  /** 文件夹 / 工作区 */
  static readonly folder: Resource = $r('sys.symbol.folder');
  /** 删除 */
  static readonly trash: Resource = $r('sys.symbol.trash');
  /** 运行中 / 立即执行 */
  static readonly bolt: Resource = $r('sys.symbol.bolt_1');
  /** 发送 */
  static readonly send: Resource = $r('sys.symbol.arrow_up_circle_fill');
  /** 上传 */
  static readonly upload: Resource = $r('sys.symbol.upload');
  /** 下载 / 拉取 */
  static readonly download: Resource = $r('sys.symbol.download');
  /** 停止本轮 */
  static readonly stop: Resource = $r('sys.symbol.stop_circle_fill');
  /** 暂停 */
  static readonly pause: Resource = $r('sys.symbol.pause');
  /** 继续 / 执行 */
  static readonly play: Resource = $r('sys.symbol.play_fill');
  /** 定时 / 历史 */
  static readonly clock: Resource = $r('sys.symbol.clock');
  /** 置顶 */
  static readonly pin: Resource = $r('sys.symbol.pin');
  /** 归档 */
  static readonly archive: Resource = $r('sys.symbol.archivebox');
  /** 子代理 / 人 */
  static readonly person: Resource = $r('sys.symbol.person');
  /** 分叉（从本轮分出分支） */
  static readonly fork: Resource = $r('sys.symbol.split');
  /** 会话 / 对话 */
  static readonly message: Resource = $r('sys.symbol.message');
  /** 提问 / 追问 */
  static readonly ask: Resource = $r('sys.symbol.paperplane_fill');
  /** 编辑 / 改名 */
  static readonly edit: Resource = $r('sys.symbol.pencil_line');
  /** 日历 */
  static readonly calendar: Resource = $r('sys.symbol.calendar');
  /** 提醒 */
  static readonly bell: Resource = $r('sys.symbol.bell');
  /** 权限 / 锁 */
  static readonly lock: Resource = $r('sys.symbol.lock');
  /** 只读 / 预览 */
  static readonly eye: Resource = $r('sys.symbol.eye');
  /** 撤销 / 回退 */
  static readonly undo: Resource = $r('sys.symbol.arrow_counterclockwise');
  /** 移除 / 减 */
  static readonly minus: Resource = $r('sys.symbol.minus');
  /** 网格 / 批量 */
  static readonly grid: Resource = $r('sys.symbol.square_grid_2x2');
  /** 列表 */
  static readonly list: Resource = $r('sys.symbol.list_bullet');
  /** 工具 / 维护 */
  static readonly tools: Resource = $r('sys.symbol.wrench_and_screwdriver');
  /** Git / 版本 */
  static readonly git: Resource = $r('sys.symbol.arrow_clockwise_clock');
  /** 图片 / 相册 */
  static readonly photo: Resource = $r('sys.symbol.picture');
  /** 命令 / 斜杠指令：SDK 的 symbol 表里没有终端图标，用 code_slash 顶替 */
  static readonly terminal: Resource = $r('sys.symbol.code_slash');
}
