/**
 * Markdown 渲染：把 parseMarkdown 切出来的块用原生组件画出来。
 *
 * 字号阶梯对齐电脑端 DSH（`dsh-web-frontend` 的 gradient-shadow-text.css）：
 *   - 正文 base 14/24 → 令牌 fontBody；h1 21/30 → fontLarge、h2/h3 → fontTitle、h4 = 正文；
 *   - 表格 13/22（表头 w500）→ fontChip；代码块 markdown-code-block 11/19 → fontSmall；
 *   - 行内代码 markdown-code 12/19 → 正文降一档（底 markdownInlineCode）。
 * 全部走 Theme 令牌（主 agent 已整体下调一档），不写死 vp。
 *
 * 代码块直接复用 CodeBlockView：它本来就是 DSH 的等宽块形态（11/19、markdownCodeBlock 底、
 * 横向滚动、超长时「查看全部」胶囊）。
 */
import { MdBlock, MdRun, MD_CODE, MD_HEADING, MD_HR, MD_LIST, MD_QUOTE, MD_TABLE, parseInline, parseMarkdown } from '../common/Markdown';
import { Theme } from '../common/Theme';
import { CodeBlockView } from './CodeBlockView';

const MONO: string = 'monospace';
/** DSH base 行高比：24 / 14 ≈ 1.7。 */
const LINE_RATIO: number = 1.7;
/** 代码块折叠前显示的行数（DSH 中等宽块默认收起，超出给「查看全部」）。 */
const CODE_MAX_LINES: number = 14;

@Component
export struct MarkdownView {
  @Prop @Watch('rebuild') text: string = '';
  /** 窄容器（工具卡、引用块里）用紧凑版：标题不再放大。 */
  @Prop compact: boolean = false;

  @State blocks: MdBlock[] = [];

  aboutToAppear(): void {
    this.blocks = parseMarkdown(this.text);
  }

  rebuild(): void {
    this.blocks = parseMarkdown(this.text);
  }

  /** 正文/列表/引用用的字号：DSH base 14/24，令牌里就是 fontBody；窄容器（工具卡里）小一档。 */
  private bodySize(): number {
    return this.compact ? Theme.fontSmall : Theme.fontBody;
  }

  /** 沿字号阶梯往下走一档（DSH 行内代码 markdown-code 12 对 base 14）。 */
  private codeSize(size: number): number {
    if (size > Theme.fontChip) {
      return Theme.fontChip;
    }
    if (size > Theme.fontSmall) {
      return Theme.fontSmall;
    }
    if (size > Theme.fontMicro) {
      return Theme.fontMicro;
    }
    return size;
  }

  /** 一行内的样式片段：粗体/斜体/行内代码/链接/删除线。 */
  @Builder
  runsView(runs: MdRun[], size: number, color: Resource) {
    Text() {
      ForEach(runs, (r: MdRun) => {
        Span(r.text)
          .fontSize(r.code ? this.codeSize(size) : size)
          .fontColor(r.link.length > 0 ? Theme.brandPrimary : (r.code ? Theme.labelPrimary : color))
          .fontWeight(r.bold ? FontWeight.Medium : FontWeight.Normal)
          .fontStyle(r.italic ? FontStyle.Italic : FontStyle.Normal)
          .fontFamily(r.code ? MONO : '')
          .decoration({
            type: r.link.length > 0 ? TextDecorationType.Underline :
              (r.strike ? TextDecorationType.LineThrough : TextDecorationType.None),
            color: r.link.length > 0 ? Theme.brandPrimary : color
          })
          .textBackgroundStyle(r.code ? {
            color: Theme.markdownInlineCode,
            radius: Theme.radiusSm
          } : { color: Color.Transparent, radius: 0 })
      }, (r: MdRun) => `${r.text}|${r.bold}|${r.italic}|${r.code}|${r.strike}|${r.link}`)
    }
    .width('100%')
    .lineHeight(size * LINE_RATIO)
    .textAlign(TextAlign.Start)
  }

  /** 标题：1~2 级有字号差，3 级往下统一当小标题（DSH h4 就是正文字号加粗）。 */
  @Builder
  headingView(block: MdBlock) {
    Text() {
      ForEach(block.runs, (r: MdRun) => {
        Span(r.text)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .fontFamily(r.code ? MONO : '')
      }, (r: MdRun) => `${r.text}|${r.code}`)
    }
    .fontSize(this.headingSize(block.level))
    .lineHeight(this.headingSize(block.level) * 1.45)
    .width('100%')
  }

  private headingSize(level: number): number {
    if (this.compact) {
      return Theme.fontChip;
    }
    if (level <= 1) {
      return Theme.fontLarge;
    }
    if (level === 2) {
      return Theme.fontTitle;
    }
    // DSH 的 h4 就是正文字号加粗，h3 比正文大一档。
    if (level === 3) {
      return Theme.fontTitle;
    }
    return Theme.fontBody;
  }

  /** 代码块：等宽块形态，超长折叠并给「查看全部」（复用 CodeBlockView）。 */
  @Builder
  codeView(block: MdBlock) {
    CodeBlockView({
      text: block.lines.join('\n'),
      label: block.lang,
      maxLines: CODE_MAX_LINES
    })
  }

  /** 列表：无序用圆点形状画，有序用序号。 */
  @Builder
  listView(block: MdBlock) {
    Column() {
      ForEach(block.items, (item: MdRun[], index: number) => {
        Row() {
          if (block.ordered) {
            Text(`${block.start + index}.`)
              .fontSize(this.bodySize())
              .fontColor(Theme.labelSecondary)
              .lineHeight(this.bodySize() * LINE_RATIO)
              .width(Theme.iconSizeXs)
              .textAlign(TextAlign.End)
              .margin({ right: Theme.gapXs + 2 })
          } else {
            Row() {
              Circle()
                .width(3)
                .height(3)
                .fill(Theme.labelSecondary)
            }
            .width(Theme.iconSizeXs)
            .justifyContent(FlexAlign.End)
            .padding({ top: this.bodySize() * 0.62 })
            .margin({ right: Theme.gapXs + 2 })
          }
          Column() {
            this.runsView(item, this.bodySize(), Theme.labelPrimary)
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .margin({ bottom: 1 })
      }, (item: MdRun[], index: number) => `${index}|${item.length}|${item.length > 0 ? item[0].text : ''}`)
    }
    .width('100%')
    .padding({ left: Theme.gapXs })
  }

  /** 引用：左边一根 2vp 竖条，正文次要色。 */
  @Builder
  quoteView(block: MdBlock) {
    Row() {
      Column()
        .width(2)
        .height('100%')
        .borderRadius(1)
        .backgroundColor(Theme.borderL4)
      Column() {
        this.runsView(block.runs, this.bodySize(), Theme.labelSecondary)
      }
      .layoutWeight(1)
      .padding({ left: Theme.gapSm })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  /** 表格：每行几格等分，表头加粗；字号比正文小一档（DSH table 13/22）。 */
  @Builder
  tableView(block: MdBlock) {
    Column() {
      ForEach(block.cells, (row: string[], rowIndex: number) => {
        Row() {
          ForEach(row, (cell: string, cellIndex: number) => {
            Text() {
              ForEach(parseInline(cell), (r: MdRun) => {
                Span(r.text)
                  .fontColor(r.code ? Theme.labelSecondary : Theme.labelPrimary)
                  .fontWeight(rowIndex === 0 ? FontWeight.Medium : FontWeight.Normal)
                  .fontFamily(r.code ? MONO : '')
              })
            }
            .fontSize(Theme.fontChip)
            .lineHeight(Theme.fontChip * LINE_RATIO)
            .layoutWeight(1)
            .padding({ left: Theme.gapXs + 2, right: Theme.gapXs + 2, top: Theme.gapXs, bottom: Theme.gapXs })
          }, (cell: string, cellIndex: number) => `${rowIndex}_${cellIndex}_${cell}`)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .backgroundColor(rowIndex === 0 ? Theme.bgLayer2 : Color.Transparent)
        .border({
          width: { bottom: 0.5 },
          color: Theme.borderL2
        })
      }, (row: string[], rowIndex: number) => `${rowIndex}_${row.length}_${row.join('|')}`)
    }
    .width('100%')
    .borderRadius(Theme.radiusSm)
    .border({ width: 0.5, color: Theme.borderL2 })
    .clip(true)
  }

  /** 块间距：DSH 的 --dsh-assistant-block-gap 是 16，紧凑容器收到 8。 */
  private blockGap(index: number): number {
    if (index === 0) {
      return 0;
    }
    return this.compact ? Theme.gapSm : Theme.gap;
  }

  build() {
    Column() {
      ForEach(this.blocks, (block: MdBlock, index: number) => {
        Column() {
          if (block.kind === MD_HEADING) {
            this.headingView(block)
          } else if (block.kind === MD_CODE) {
            this.codeView(block)
          } else if (block.kind === MD_LIST) {
            this.listView(block)
          } else if (block.kind === MD_QUOTE) {
            this.quoteView(block)
          } else if (block.kind === MD_TABLE) {
            this.tableView(block)
          } else if (block.kind === MD_HR) {
            Divider()
              .color(Theme.borderL2)
              .strokeWidth(0.5)
              .margin({ top: Theme.gapXs, bottom: Theme.gapXs })
          } else {
            this.runsView(block.runs, this.bodySize(), Theme.labelPrimary)
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .margin({ top: this.blockGap(index) })
      }, (block: MdBlock, index: number) => `${index}_${block.kind}_${block.runs.length}_${block.lines.length}_${block.cells.length}_${block.items.length}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
