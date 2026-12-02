/**
 * 审批卡：宿主里某个工具调用要用户点头才能继续。
 *
 * 卡片只负责展示与点击回调，真正调 api.respondApproval 的是页面（那里统一处理 RpcError
 * 与 409 not-pending，然后把卡的 resolved 置真，这张卡就灰掉变成「已处理」）。
 */
import { ApprovalCard } from '../model/Session';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';

@Component
export struct ApprovalCardView {
  @Prop card: ApprovalCard = {
    rpcId: '',
    sessionId: '',
    approvalId: '',
    toolName: '',
    reason: '',
    command: '',
    resolved: false,
    outcome: ''
  };

  /** 用户点按钮：'allowed-once' 或 'rejected'。 */
  onRespond: (outcome: string) => void = () => {
  };

  private resolvedLabel(): string {
    if (this.card.outcome === 'allowed-once') {
      return '已允许一次';
    }
    if (this.card.outcome === 'rejected') {
      return '已拒绝';
    }
    if (this.card.outcome === 'invalid') {
      return '已失效，请回电脑端处理';
    }
    return '已处理';
  }

  build() {
    Column() {
      Row() {
        SymbolGlyph(Icons.warning)
          .fontSize(Theme.iconSizeSm)
          .fontColor([this.card.resolved ? Theme.labelTertiary : Theme.stateWarnPrimary])
        Text('需要审批')
          .fontSize(Theme.fontSmall)
          .fontColor(this.card.resolved ? Theme.labelTertiary : Theme.stateWarnPrimary)
          .fontWeight(FontWeight.Medium)
          .margin({ left: 6 })
        Blank()
        if (this.card.resolved) {
          Text(this.resolvedLabel())
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
        }
      }
      .width('100%')

      if (this.card.toolName.length > 0) {
        Text(this.card.toolName)
          .fontSize(Theme.fontBody)
          .fontColor(this.card.resolved ? Theme.labelSecondary : Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .width('100%')
          .margin({ top: 6 })
      }

      if (this.card.reason.length > 0) {
        Text(this.card.reason)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .width('100%')
          .margin({ top: 4 })
      }

      if (this.card.command.length > 0) {
        Text(this.card.command)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelPrimary)
          .fontFamily('monospace')
          .width('100%')
          .padding(8)
          .backgroundColor(Theme.markdownCodeBlock)
          .borderRadius(Theme.radiusMd)
          .margin({ top: 8 })
          .maxLines(8)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (!this.card.resolved) {
        Row() {
          Button('允许一次')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelOnColor)
            .backgroundColor(Theme.brandPrimary)
            .height(Theme.touchTarget)
            .layoutWeight(1)
            .onClick(() => {
              this.onRespond('allowed-once');
            })
          Button('拒绝')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelPrimary)
            .backgroundColor(Theme.bgLayer3)
            .height(Theme.touchTarget)
            .layoutWeight(1)
            .margin({ left: Theme.gapSm })
            .onClick(() => {
              this.onRespond('rejected');
            })
        }
        .width('100%')
        .margin({ top: 10 })
      }
    }
    .width('100%')
    .padding(Theme.gap)
    .backgroundColor(this.card.resolved ? Theme.bgLayer2 : Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .border({ width: 1, color: this.card.resolved ? Theme.borderL2 : Theme.stateWarnPrimary })
    .margin({ left: Theme.gutter, right: Theme.gutter, top: 4, bottom: 4 })
    .opacity(this.card.resolved ? 0.7 : 1)
  }
}