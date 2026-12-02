/**
 * 一个工具调用块：折叠态显示「名字 + 状态色点 + 一行摘要」，点一下看参数与输出。
 *
 * 参数与结果正文**不在手机线路上**：宿主 wire-cut.js 为了省流量主动砍掉了（插件的说法是
 * 「App 的对话页不看过程」），所以这里的 argsRaw / output 经常是空串。要看得点开时去
 * `GET /session/step` 单独取——安卓版也是这么做的，取的动作在 ChatPage 里。
 */
import { Block } from '../model/Session';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { ChatReducer } from '../viewmodel/ChatReducer';

@Component
export struct ToolCallCard {
  @Prop block: Block = ChatReducer.emptyBlock();
  /** 点开这一步：把 callId 交给页面，由它按需去电脑取参数与输出。 */
  onOpen: (callId: string) => void = () => {};

  /** 状态 → 颜色：running 琥珀、ok 绿、error 红、stopped 灰。 */
  private stateColor(): ResourceColor {
    if (this.block.state === 'running') {
      return Theme.stateWarnPrimary;
    }
    if (this.block.state === 'ok') {
      return Theme.stateSuccessPrimary;
    }
    if (this.block.state === 'error') {
      return Theme.stateErrorPrimary;
    }
    return Theme.labelTertiary;
  }

  private stateText(): string {
    if (this.block.state === 'running') {
      return '运行中';
    }
    if (this.block.state === 'ok') {
      return '完成';
    }
    if (this.block.state === 'error') {
      return '失败';
    }
    if (this.block.state === 'stopped') {
      return '已停止';
    }
    return '';
  }

  /** 折叠态的一行摘要：优先参数首行，其次输出首行（线路没砍走时才有）。 */
  private summary(): string {
    const args = this.block.argsRaw;
    if (args.length > 0) {
      const line = ToolCallCard.firstLine(args);
      if (line.length > 0) {
        return ToolCallCard.truncate(line, 80);
      }
    }
    const out = this.block.output;
    if (out.length > 0) {
      const line = ToolCallCard.firstLine(out);
      if (line.length > 0) {
        return ToolCallCard.truncate(line, 80);
      }
    }
    return '';
  }

  private static firstLine(text: string): string {
    const idx = text.indexOf('\n');
    const line = idx >= 0 ? text.substring(0, idx) : text;
    return line.trim();
  }

  private static truncate(text: string, max: number): string {
    return text.length > max ? `${text.substring(0, max)}…` : text;
  }

  build() {
    Column() {
      Row() {
        // 状态色点：形状 + 状态色，不再用「●」字形。
        Circle()
          .width(8)
          .height(8)
          .fill(this.stateColor())
        Text(this.block.name.length > 0 ? this.block.name : '工具')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: 6 })
        if (this.stateText().length > 0) {
          Text(this.stateText())
            .fontSize(Theme.fontTiny)
            .fontColor(this.stateColor())
            .margin({ left: 8 })
        }
        Blank()
        SymbolGlyph(Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
      }
      .width('100%')
      .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
      .constraintSize({ minHeight: Theme.touchTarget })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .accessibilityText('查看这一步的参数与输出')
      .onClick(() => {
        this.onOpen(this.block.callId);
      })

      if (this.summary().length > 0) {
        Text(this.summary())
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 22, right: 10, bottom: 8 })
      }
    }
    .width('100%')
    .backgroundColor(Theme.bgLayer2)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6 })
  }
}
