/**
 * Markdown 渲染：把 parseMarkdown 切出来的块用原生组件画出来。
 *
 * 为什么不直接 Text(md原文)：聊天里到处是列表、代码块、粗体，纯文本会显示成一堆星号和竖线，
 * 读起来比不渲染还差。这里每块一个原生组件，行内样式用 Span 表达，深色/字号/圆角都跟着 Theme 走。
 *
 * 性能：解析放在 @Watch 里做，只有 text 变了才重新切块；流式输出时每帧 text 都变，
 * 但也只是重跑一遍轻量解析，量级远小于文本渲染本身。
 */
import { MdBlock, MdRun, MD_CODE, MD_HEADING, MD_HR, MD_LIST, MD_PARA, MD_QUOTE, MD_TABLE, parseInline, parseMarkdown } from '../common/Markdown';
import { Theme } from '../common/Theme';

const MONO: string = 'monospace';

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

  /** 一行内的样式片段：粗体/斜体/行内代码/链接/删除线。 */
  @Builder
  runsView(runs: MdRun[], size: number, color: Resource) {
    Text() {
      ForEach(runs, (r: MdRun) => {
        Span(r.text)
          .fontSize(size)
          .fontColor(r.link.length > 0 ? Theme.brandPrimary : (r.code ? Theme.brandPrimary : color))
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
    .lineHeight(size * 1.6)
    .textAlign(TextAlign.Start)
  }

  /** 标题：1~3 级有字号差，4 级往下统一当小标题。 */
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
    .margin({ top: this.compact ? 6 : 10, bottom: this.compact ? 2 : 4 })
  }

  private headingSize(level: number): number {
    if (this.compact) {
      return Theme.fontBody;
    }
    if (level <= 1) {
      return Theme.fontH2;
    }
    if (level === 2) {
      return Theme.fontLarge;
    }
    return Theme.fontTitle;
  }

  /** 代码块：横向可滚，右上角标语言。 */
  @Builder
  codeView(block: MdBlock) {
    Column() {
      if (block.lang.length > 0) {
        Text(block.lang)
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .padding({ left: Theme.gap, right: Theme.gap, top: 6 })
      }
      Scroll() {
        Text(block.lines.join('\n'))
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .fontFamily(MONO)
          .lineHeight(Theme.fontSmall * 1.6)
          .padding({
            left: Theme.gap,
            right: Theme.gap,
            top: block.lang.length > 0 ? 2 : 10,
            bottom: 10
          })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
    .backgroundColor(Theme.markdownCodeBlock)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6, bottom: 6 })
    .clip(true)
  }

  /** 列表：无序用圆点形状画，有序用序号。 */
  @Builder
  listView(block: MdBlock) {
    Column() {
      ForEach(block.items, (item: MdRun[], index: number) => {
        Row() {
          if (block.ordered) {
            Text(`${block.start + index}.`)
              .fontSize(this.compact ? Theme.fontSmall : Theme.fontBody)
              .fontColor(Theme.labelSecondary)
              .lineHeight(this.compact ? Theme.fontSmall * 1.6 : Theme.fontBody * 1.6)
              .width(24)
              .textAlign(TextAlign.End)
              .margin({ right: 6 })
          } else {
            Column() {
              Circle()
                .width(4)
                .height(4)
                .fill(Theme.labelSecondary)
            }
            .width(24)
            .alignItems(HorizontalAlign.End)
            .justifyContent(FlexAlign.Start)
            .margin({ right: 6 })
            .padding({ top: this.compact ? 7 : 9 })
          }
          Column() {
            this.runsView(item, this.compact ? Theme.fontSmall : Theme.fontBody, Theme.labelPrimary)
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .margin({ bottom: 2 })
      }, (item: MdRun[], index: number) => `${index}|${item.length}|${item.length > 0 ? item[0].text : ''}`)
    }
    .width('100%')
    .padding({ left: 2, top: 2 })
    .margin({ top: 4, bottom: 4 })
  }

  /** 引用：左边一根 2vp 竖条。 */
  @Builder
  quoteView(block: MdBlock) {
    Row() {
      Column()
        .width(2)
        .height('100%')
        .borderRadius(1)
        .backgroundColor(Theme.borderL4)
      Column() {
        this.runsView(block.runs, this.compact ? Theme.fontSmall : Theme.fontBody, Theme.labelSecondary)
      }
      .layoutWeight(1)
      .padding({ left: Theme.gap })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .margin({ top: 6, bottom: 6 })
  }

  /** 表格：每行几格就等分成几份，表头加粗。 */
  @Builder
  tableView(block: MdBlock) {
    Column() {
      ForEach(block.cells, (row: string[], rowIndex: number) => {
        Row() {
          ForEach(row, (cell: string, cellIndex: number) => {
            Text() {
              ForEach(parseInline(cell), (r: MdRun) => {
                Span(r.text)
                  .fontColor(Theme.labelPrimary)
                  .fontWeight(rowIndex === 0 ? FontWeight.Medium : FontWeight.Normal)
              })
            }
            .fontSize(Theme.fontSmall)
            .layoutWeight(1)
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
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
    .margin({ top: 6, bottom: 6 })
  }

  build() {
    Column() {
      ForEach(this.blocks, (block: MdBlock, index: number) => {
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
            .margin({ top: 10, bottom: 10 })
        } else {
          this.runsView(block.runs, this.compact ? Theme.fontSmall : Theme.fontBody, Theme.labelPrimary)
        }
      }, (block: MdBlock, index: number) => `${index}_${block.kind}_${block.runs.length}_${block.lines.length}_${block.cells.length}_${block.items.length}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
