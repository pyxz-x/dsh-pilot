/**
 * 等宽代码块（对齐 DSH 的 CodeBlock / TerminalBlock 小号形态）。
 *
 * DSH 的数值（`dsh-client-ui-tool/src/client/tool/components/ToolRow.module.css`
 * 的 `.ioCard` / `.terminalBody`、`dsh-client-ui-theme` 的 `--dsw-font-markdown-code-block-small`）：
 *   - 字号 11px / 行高 16px 的等宽字体，底 `--dsw-alias-markdown-code-block`
 *   - 圆角 `--dsw-radius-lg`(16)，描边 0.5px `--dsw-alias-border-l1`
 *   - 段落内边距 12px / 16px，正文区最大高度 150~224px
 *   - 长正文按行折叠，给「展开剩余 N 行 / 收起」的胶囊按钮
 *
 * 这里用 Theme 令牌落同样一档：`fontSmall` + `markdownCodeBlock` 底 + `radiusMd`，并且
 * 折叠是**按行裁剪文本**（只把前 N 行交给 Text 排版），不是 `maxLines` 硬裁——手机上一段
 * 上万字的输出直接排版会让这一帧掉得很明显。
 */
import { Theme } from '../common/Theme';

const MONO: string = 'monospace';
/** 交给 Text 排版的正文上限（字符）。宿主偶尔把整段压缩 JSON 塞成一行几万字，
 *  折行排版会卡住这一帧，所以硬封顶并标记已截断。 */
const HARD_CHARS: number = 12000;

@Component
export struct CodeBlockView {
  /** 正文（含换行，调用方原样给）。文本变化时重算行表（流式追加时每帧都会走）。 */
  @Prop @Watch('onTextChanged') text: string = '';
  /** 左上角角标：语言 / 「参数」「输出」这类标签，空串不画。 */
  @Prop label: string = '';
  /** 折叠时最多显示多少行。 */
  @Prop maxLines: number = 12;
  /** 失败输出：正文改用错误色（对齐 DSH `.ioText[data-error]`）。 */
  @Prop failed: boolean = false;
  /** 整块最多显示多少行（展开「查看全部」之后的上限，防一次排几万行）。 */
  @Prop hardLines: number = 400;

  @State expanded: boolean = false;
  /** 预切好的行表：避免每帧在 build 里对整段正文重复 split（手机上几万字输出差别明显）。 */
  @State lines: string[] = [];

  aboutToAppear(): void {
    this.refreshLines();
  }

  onTextChanged(): void {
    this.refreshLines();
    if (!this.canExpand()) {
      this.expanded = false;
    }
  }

  private refreshLines(): void {
    if (this.text.length === 0) {
      this.lines = [];
      return;
    }
    this.lines = this.text.split('\n');
  }

  private lineCount(): number {
    return this.lines.length;
  }

  private canExpand(): boolean {
    return this.lines.length > this.maxLines;
  }

  /** 要交给 Text 的正文：折叠时只取前 maxLines 行，展开时按 hardLines 封顶，
   *  最后再按字符数硬封顶（防一行几万字的压缩 JSON 拖垮排版）。 */
  private visibleText(): string {
    const limit: number = this.expanded ? this.hardLines : this.maxLines;
    let body: string = this.text;
    if (this.lines.length > limit) {
      const head: string[] = [];
      for (let i = 0; i < limit; i++) {
        head.push(this.lines[i]);
      }
      body = head.join('\n');
    }
    if (body.length > HARD_CHARS) {
      return `${body.substring(0, HARD_CHARS)}\n…（已截断，共 ${this.text.length} 字符）`;
    }
    return body;
  }

  /** 「查看全部（共 N 行）」/「收起」。 */
  private toggleText(): string {
    if (this.expanded) {
      return '收起';
    }
    return `查看全部 · 共 ${this.lineCount()} 行`;
  }

  @Builder
  header() {
    Row() {
      Text(this.label)
        .fontSize(Theme.fontMicro)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.lineCount() > 1) {
        Text(`${this.lineCount()} 行`)
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .margin({ left: Theme.gapSm })
      }
    }
    .width('100%')
    .padding({ left: Theme.gap, right: Theme.gap, top: 6, bottom: 2 })
  }

  build() {
    Column() {
      if (this.label.length > 0) {
        this.header()
      }
      // 正文按 DSH `.ioText` 的 `white-space:pre-wrap; word-break:break-word` 处理：换行保留、
      // 超宽行折行（手机窄屏上横向滚一屏命令比折行更难用），所以这里不用 Scroll 包一层。
      Text(this.visibleText())
        .fontSize(Theme.fontSmall)
        .fontColor(this.failed ? Theme.stateErrorPrimary : Theme.labelSecondary)
        .fontFamily(MONO)
        .lineHeight(Theme.fontSmall * 1.45)
        .width('100%')
        .wordBreak(WordBreak.BREAK_WORD)
        .padding({
          left: Theme.gap,
          right: Theme.gap,
          top: this.label.length > 0 ? Theme.gapXs : Theme.gapSm,
          bottom: Theme.gapSm
        })
        .copyOption(CopyOptions.LocalDevice)

      if (this.canExpand()) {
        Row() {
          Text(this.toggleText())
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .maxLines(1)
            .padding({ left: Theme.gapSm, right: Theme.gapSm, top: 2, bottom: 2 })
            .border({ width: 0.5, color: Theme.borderL2 })
            .borderRadius(Theme.radiusPill)
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: Theme.gap, right: Theme.gap, top: 2, bottom: Theme.gapSm })
        .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
        .accessibilityText(this.expanded ? '收起这段正文' : '展开这段正文的全部行')
        .onClick(() => {
          animateTo({ duration: Theme.motionFast, curve: Curve.Friction }, () => {
            this.expanded = !this.expanded;
          });
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(Theme.markdownCodeBlock)
    .borderRadius(Theme.radiusMd)
    .clip(true)
  }
}
