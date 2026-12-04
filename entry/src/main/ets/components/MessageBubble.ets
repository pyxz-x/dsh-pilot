/**
 * 一条普通消息气泡，形态对齐电脑端 DSH 的 `MessageItem` + `AssistantMarkdown`。
 *
 * DSH 的取值（`dsh-client-ui-chat/src/client/chat/MessageItem.module.css`、
 * `AssistantMarkdown.module.css`）：
 *   - `.userRow`：column、align-items:flex-end、gap:6px；
 *   - `.userStack`：gap:8px，`max-width: min(内容宽 × 0.702, 82%)` —— 用户气泡 82% 宽；
 *   - 助手正文不是气泡：`AssistantMarkdown .root` 是整幅流式正文，
 *     `font-size: 14px; line-height: 24px`，块间距 `--dsh-assistant-block-gap: 16px`；
 *   - 助手底部统计 `StatsPills`：12/20、tertiary 色、tabular-nums、胶囊 padding 1px 8px；
 *   - 中断标记 `.stopped`：11/18、interactive-bg-hover 底、radius-sm、tertiary 字。
 *
 * 手机侧的字号一律走 Theme 令牌（主 agent 正在整体下调一档），不写死 vp 数值。
 */
import { HistoryItem, Block, StepInfo } from '../model/Session';
import { Specific, Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { ChatReducer } from '../viewmodel/ChatReducer';
import { ToolCallCard } from './ToolCallCard';
import { LiveStepsBar } from './LiveStepsBar';
import { MarkdownView } from './MarkdownView';

@Component
export struct MessageBubble {
  @Prop item: HistoryItem = ChatReducer.emptyItem();
  /** 点开一个工具块：页面按 callId 去电脑取那一步的参数与输出。 */
  onOpenStep: (callId: string) => void = () => {};
  /** 点开历史里某一步的明细（工具参数/结果、思考全文）。 */
  onOpenStepRow: (step: StepInfo) => void = () => {};

  /** 图片占位框：不加载真实数据，只告诉用户「这里有张图」。 */
  @Builder
  imagePlaceholder(block: Block) {
    Row() {
      // 「▨」是色块类装饰不是图标：用形状 + backgroundColor 画，避免换字体走形。
      Row()
        .width(Theme.iconSizeXs)
        .height(Theme.iconSizeXs)
        .borderRadius(Theme.radiusSm)
        .border({ width: 0.5, color: Theme.borderL2 })
        .backgroundColor(Theme.bgLayer1)
      Text(MessageBubble.imageLabel(block))
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ left: Theme.gapSm })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapXs + 2, bottom: Theme.gapXs + 2 })
    .backgroundColor(Theme.bgLayer3)
    .borderRadius(Theme.radiusMd)
    .constraintSize({ minHeight: Theme.controlLg })
  }

  /** 用户消息里那些没有正文只有图片的附件也给个占位（同一个占位样式的无参版本）。 */
  @Builder
  attachmentPlaceholder() {
    Row() {
      Row()
        .width(Theme.iconSizeXs)
        .height(Theme.iconSizeXs)
        .borderRadius(Theme.radiusSm)
        .border({ width: 0.5, color: Theme.borderL2 })
        .backgroundColor(Theme.bgLayer1)
      Text('图片')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
        .margin({ left: Theme.gapSm })
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapXs + 2, bottom: Theme.gapXs + 2 })
    .backgroundColor(Theme.bgLayer3)
    .borderRadius(Theme.radiusMd)
    .constraintSize({ minHeight: Theme.controlLg })
  }

  /** 无 blocks 但有 text 的兜底正文（同样按 Markdown 渲染：模型回的内容基本都带格式）。 */
  @Builder
  plainText(text: string) {
    MarkdownView({ text: text })
  }

  /** 底部统计：DSH StatsPills 的位置与字号（12/20、tertiary、单行省略）。 */
  @Builder
  footer() {
    Row() {
      if (this.item.actualModel.length > 0) {
        Text(this.item.actualModel)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.item.timingText.length > 0) {
        Text(this.item.timingText)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: this.item.actualModel.length > 0 ? Theme.gapSm : 0 })
      }
      if (this.item.usageText.length > 0) {
        Text(this.item.usageText)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: Theme.gapSm })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ top: Theme.gapSm })
  }

  /** 流式中断/失败标记：DSH 的 `.stopped`（11/18、interactive-bg-hover 底、radius-sm）。 */
  @Builder
  stateTag(text: string, failed: boolean) {
    Row() {
      SymbolGlyph(failed ? Icons.closeCircle : Icons.stop)
        .fontSize(Theme.iconSizeXs)
        .fontColor([failed ? Theme.stateErrorPrimary : Theme.labelTertiary])
      Text(text)
        .fontSize(Theme.fontSmall)
        .fontColor(failed ? Theme.stateErrorPrimary : Theme.labelTertiary)
        .maxLines(1)
        .margin({ left: Theme.gapXs })
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gapXs + 2, right: Theme.gapXs + 2, top: 1, bottom: 1 })
    .borderRadius(Theme.radiusSm)
    .backgroundColor(Theme.interactiveBgHover)
    .margin({ top: Theme.gapXs })
  }

  private static imageLabel(block: Block): string {
    if (block.width > 0 && block.height > 0) {
      return `图片 ${block.width}×${block.height}`;
    }
    return '图片';
  }

  /** 用户气泡的最大宽度比例（对齐 DSH .userStack 的 min(内容宽 × 0.702, 82%)）。 */
  private static bubbleWidth(): string {
    return '82%';
  }

  /** 助手正文占满内容列（DSH 的 AssistantMarkdown .root 是整幅流式正文，没有气泡）。 */
  private static assistantWidth(): string {
    return '100%';
  }

  build() {
    Column() {
      if (this.item.role === 'user') {
        Column() {
          if (this.item.text.length > 0) {
            Text(this.item.text)
              .fontSize(Theme.fontBody)
              .fontColor(Theme.labelPrimary)
              .lineHeight(Theme.fontBody * Theme.lineHeightBody)
              .width('100%')
              .copyOption(CopyOptions.LocalDevice)
          }
          if (this.item.images.length > 0) {
            // DSH `.userStack` 的 gap:8 —— 正文与附件之间留一档。
            Column() {
              this.attachmentPlaceholder()
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: this.item.text.length > 0 ? Theme.gapSm : 0 })
          }
          if (this.item.state === 'failed') {
            this.stateTag('发送失败', true)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
        .backgroundColor(Specific.bubble)
        .borderRadius(Theme.radiusLg)
        .constraintSize({ maxWidth: MessageBubble.bubbleWidth() })
      } else {
        Column() {
          if (this.item.blocks.length > 0) {
            ForEach(this.item.blocks, (block: Block, index: number) => {
              if (block.type === 'text') {
                Column() {
                  MarkdownView({ text: block.text })
                }
                .width('100%')
                // DSH 助手正文块间距 16（--dsh-assistant-block-gap）。
                .margin({ top: index === 0 ? 0 : Theme.gapLg })
              } else if (block.type === 'tool-call') {
                // 工具行自带上下 4 的留白，这里不再额外加间距（DSH 过程行是紧排的）。
                ToolCallCard({ block: block, onOpen: this.onOpenStep })
              } else if (block.type === 'image') {
                this.imagePlaceholder(block)
              }
            }, (block: Block, index: number) => `${index}_${block.type}_${block.callId}_${block.state}_${block.text.length}_${block.output.length}`)
          } else if (this.item.text.length > 0) {
            this.plainText(this.item.text)
          }
          if (this.item.streaming) {
            // 流式光标：2vp 竖条（形状），高度跟正文字号一致。
            Row()
              .width(2)
              .height(Theme.fontBody)
              .backgroundColor(Theme.brandPrimary)
              .borderRadius(1)
              .margin({ top: Theme.gapXs })
          }
          if (this.item.state === 'stopped') {
            this.stateTag('已停止', false)
          } else if (this.item.state === 'failed') {
            this.stateTag('回复中断', true)
          }
          this.footer()
        }
        .alignItems(HorizontalAlign.Start)
        .width(MessageBubble.assistantWidth())
      }

      if (this.item.steps.length > 0) {
        LiveStepsBar({
          steps: this.item.steps,
          onOpenStep: (step: StepInfo) => {
            this.onOpenStepRow(step);
          }
        })
      }
    }
    .width('100%')
    .alignItems(this.item.role === 'user' ? HorizontalAlign.End : HorizontalAlign.Start)
    // DSH 内容列左右留白 16（本工程沿用 gutter 令牌），上下留白比原来更紧。
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapXs, bottom: Theme.gapSm })
  }
}
