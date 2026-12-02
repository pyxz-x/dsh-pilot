/**
 * 一个工具调用块：折叠态显示「名字 + 状态色点 + 一行摘要」，点开看参数与输出。
 *
 * 手机线路上工具参数/结果正文被裁掉了（wire-cut.js），所以 argsRaw / output 经常是空串，
 * 这时候只画骨架，别画空框。
 */
import { Block } from '../model/Session';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { ChatReducer } from '../viewmodel/ChatReducer';

@Component
export struct ToolCallCard {
  @Prop block: Block = ChatReducer.emptyBlock();

  @State open: boolean = false;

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

  /** 折叠态的一行摘要：优先参数首行，其次输出首行。 */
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

  /** 输出只给人看前若干行，别把一份长结果铺满屏。 */
  private static head(text: string, maxLines: number): string {
    if (text.length === 0) {
      return '';
    }
    const lines = text.split('\n');
    if (lines.length <= maxLines) {
      return text;
    }
    return `${lines.slice(0, maxLines).join('\n')}\n…`;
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
        SymbolGlyph(this.open ? Icons.chevronDown : Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
      }
      .width('100%')
      .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
      .constraintSize({ minHeight: Theme.touchTarget })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .accessibilityText(this.open ? '收起工具详情' : '展开工具详情')
      .onClick(() => {
        animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
          this.open = !this.open;
        });
      })

      if (this.summary().length > 0 && !this.open) {
        Text(this.summary())
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 22, right: 10, bottom: 8 })
      }

      if (this.open) {
        if (this.block.argsRaw.length > 0) {
          Text(ToolCallCard.head(this.block.argsRaw, 12))
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelPrimary)
            .fontFamily('monospace')
            .width('100%')
            .maxLines(12)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding(8)
            .backgroundColor(Theme.markdownCodeBlock)
            .borderRadius(Theme.radiusMd)
            .margin({ left: 10, right: 10, bottom: 6 })
            .textAlign(TextAlign.Start)
        }
        if (this.block.output.length > 0) {
          Text(ToolCallCard.head(this.block.output, 20))
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelPrimary)
            .fontFamily('monospace')
            .width('100%')
            .maxLines(20)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding(8)
            .backgroundColor(Theme.markdownCodeBlock)
            .borderRadius(Theme.radiusMd)
            .margin({ left: 10, right: 10, bottom: 8 })
            .textAlign(TextAlign.Start)
        }
        if (this.block.argsRaw.length === 0 && this.block.output.length === 0) {
          Text('参数与输出不上手机线路')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .width('100%')
            .padding({ left: 22, right: 10, bottom: 8 })
        }
      }
    }
    .width('100%')
    .backgroundColor(Theme.bgLayer2)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6 })
  }
}