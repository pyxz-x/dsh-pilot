/**
 * 一轮对话的思考/工具轨迹条（挂在开启该轮的 user 消息下面）。
 *
 * 折叠态一行：「思考 x 步 · 工具 y 次」，展开列出每一步的 name/summary/状态。
 * steps 来自 historyItem.turnProcess.steps 或 session/live-steps。
 */
import { StepInfo } from '../model/Session';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';

@Component
export struct LiveStepsBar {
  @Prop steps: StepInfo[] = [];
  /** 点开某一步看明细（工具的参数与输出、思考的全文）：正文按需去电脑取，不在清单里。 */
  onOpenStep: (step: StepInfo) => void = () => {};

  @State open: boolean = false;

  private toolCount(): number {
    let n = 0;
    for (let i = 0; i < this.steps.length; i++) {
      if (LiveStepsBar.isToolStatic(this.steps[i])) {
        n++;
      }
    }
    return n;
  }

  private static isToolStatic(step: StepInfo): boolean {
    return step.callId.length > 0 || step.name.length > 0;
  }

  /** 「思考 x 步 · 工具 y 次」，两个都为 0 时不显示。 */
  private label(): string {
    const tools = this.toolCount();
    const think = this.steps.length - tools;
    const parts: string[] = [];
    if (think > 0) {
      parts.push(`思考 ${think} 步`);
    }
    if (tools > 0) {
      parts.push(`工具 ${tools} 次`);
    }
    return parts.join(' · ');
  }

  /** 一步的状态词：安卓版是「正在思考中 / 已思考 / 正在调用 / 已调用 / 调用失败 / 已取消」。 */
  private stepStateWord(step: StepInfo): string {
    const think = !LiveStepsBar.isToolStatic(step);
    if (step.state === 'running') {
      return think ? '正在思考中' : '正在调用';
    }
    if (step.state === 'ok') {
      return think ? '已思考' : '已调用';
    }
    if (step.state === 'error') {
      return '调用失败';
    }
    if (step.state === 'stopped') {
      return '已取消';
    }
    return '';
  }

  private stepStateColor(step: StepInfo): ResourceColor {
    if (step.state === 'running') {
      return Theme.stateWarnPrimary;
    }
    if (step.state === 'ok') {
      return Theme.stateSuccessPrimary;
    }
    if (step.state === 'error') {
      return Theme.stateErrorPrimary;
    }
    return Theme.labelTertiary;
  }

  /** 一步的一行描述：状态词 + name（工具）+ summary（宿主给的摘要）。 */
  private stepLine(step: StepInfo): string {
    const head = step.name.length > 0 ? step.name : step.kind;
    const word = this.stepStateWord(step);
    const body = step.summary.length === 0 ? head : `${head} · ${step.summary}`;
    return word.length > 0 ? `${word} ${body}` : body;
  }

  build() {
    Column() {
      Row() {
        // 步骤轨道的装饰点：形状而非「◇」字形。
        Circle()
          .width(8)
          .height(8)
          .fill(Theme.labelTertiary)
        Text(this.label())
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: Theme.gapSm })
        Blank()
        SymbolGlyph(this.open ? Icons.chevronDown : Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
      }
      .width('100%')
      .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
      .constraintSize({ minHeight: Theme.touchTarget })
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .accessibilityText(this.open ? '收起思考步骤' : '展开思考步骤')
      .onClick(() => {
        animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
          this.open = !this.open;
        });
      })

      if (this.open) {
        ForEach(this.steps, (step: StepInfo, index: number) => {
          Row() {
            // 单步状态点：颜色由 stepStateColor 给，形状自绘。
            Circle()
              .width(8)
              .height(8)
              .fill(this.stepStateColor(step))
              .margin({ top: Theme.gapXs })
            Text(this.stepLine(step))
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelSecondary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .margin({ left: 6 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ left: 20, right: 10, top: 3, bottom: 3 })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .accessibilityText('查看这一步的明细')
          .onClick(() => {
            this.onOpenStep(step);
          })
        }, (step: StepInfo, index: number) => `${index}_${step.kind}_${step.callId}_${step.name}_${step.state}_${step.summary.length}`)
      }
    }
    .width('100%')
    .backgroundColor(Theme.bgLayer2)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6 })
  }
}