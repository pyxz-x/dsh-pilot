/**
 * 一条普通消息气泡。
 *
 * - role==='user'：右侧、Specific.bubble、气泡内只显示 text，图片一律占位（手机线路不带
 *   base64 图片数据，拿不到就不画，绝不因为图片字段缺失崩）。
 * - role==='assistant'：左侧、Theme.bgLayer1，按 blocks 逐块渲染：text 用 Text，
 *   tool-call 用 ToolCallCard，image 用占位框。
 * - 气泡下方：开启该轮的 user 消息挂 LiveStepsBar（思考/工具轨迹）；assistant 消息底部
 *   小字显示 actualModel / timingText / usageText / streaming 光标。
 */
import { HistoryItem, Block, StepInfo } from '../model/Session';
import { Specific, Theme } from '../common/Theme';
import { ChatReducer } from '../viewmodel/ChatReducer';
import { ToolCallCard } from './ToolCallCard';
import { LiveStepsBar } from './LiveStepsBar';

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
        .width(Theme.iconSizeSm)
        .height(Theme.iconSizeSm)
        .borderRadius(Theme.radiusSm)
        .border({ width: 1, color: Theme.labelSecondary })
        .backgroundColor(Theme.bgLayer1)
      Text(MessageBubble.imageLabel(block))
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .margin({ left: 8 })
    }
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor(Theme.bgLayer3)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6 })
  }

  /** 用户消息里那些没有正文只有图片的附件也给个占位。 */
  @Builder
  attachmentPlaceholder() {
    Row() {
      // 同上：图片占位色块，不用 Unicode 字形。
      Row()
        .width(Theme.iconSizeSm)
        .height(Theme.iconSizeSm)
        .borderRadius(Theme.radiusSm)
        .border({ width: 1, color: Theme.labelSecondary })
        .backgroundColor(Theme.bgLayer1)
      Text('图片')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .margin({ left: 8 })
    }
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor(Theme.bgLayer3)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6 })
  }

  /** 无 blocks 但有 text 的兜底正文。 */
  @Builder
  plainText(text: string) {
    Text(text)
      .fontSize(Theme.fontBody)
      .fontColor(Theme.labelPrimary)
      .lineHeight(Theme.fontBody * Theme.lineHeightBody)
      .width('100%')
  }

  /** 底部小字：模型 / 耗时 / 用量，有啥显示啥。 */
  @Builder
  footer() {
    Row() {
      if (this.item.actualModel.length > 0) {
        Text(this.item.actualModel)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.item.timingText.length > 0) {
        Text(this.item.timingText)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: this.item.actualModel.length > 0 ? Theme.gapSm : 0 })
      }
      if (this.item.usageText.length > 0) {
        Text(this.item.usageText)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: Theme.gapSm })
      }
    }
    .width('100%')
    .margin({ top: 4 })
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
              .lineHeight(22)
              .width('100%')
          }
          if (this.item.images.length > 0) {
            this.attachmentPlaceholder()
          }
          if (this.item.state === 'failed') {
            Text('发送失败')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.stateErrorPrimary)
              .margin({ top: 4 })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .backgroundColor(Specific.bubble)
        .borderRadius(Theme.radiusXl)
        .constraintSize({ maxWidth: MessageBubble.bubbleWidth() })
      } else {
        Column() {
          if (this.item.blocks.length > 0) {
            ForEach(this.item.blocks, (block: Block, index: number) => {
              if (block.type === 'text') {
                Text(block.text)
                  .fontSize(Theme.fontBody)
                  .fontColor(Theme.labelPrimary)
                  .lineHeight(24)
                  .width('100%')
                  .margin({ top: index === 0 ? 0 : Theme.gapLg })
              } else if (block.type === 'tool-call') {
                ToolCallCard({ block: block, onOpen: this.onOpenStep })
              } else if (block.type === 'image') {
                this.imagePlaceholder(block)
              }
            }, (block: Block, index: number) => `${index}_${block.type}_${block.callId}_${block.state}_${block.text.length}_${block.output.length}`)
          } else if (this.item.text.length > 0) {
            this.plainText(this.item.text)
          }
          if (this.item.streaming) {
            // 流式光标：2vp 竖条（形状），不再用「▍」字形。
            Row()
              .width(2)
              .height(Theme.fontBody)
              .backgroundColor(Theme.brandPrimary)
              .borderRadius(1)
              .margin({ top: 2 })
          }
          this.footer()
        }
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ maxWidth: MessageBubble.assistantWidth() })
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
    .padding({ left: 24, right: 24, top: 4, bottom: 8 })
  }
}