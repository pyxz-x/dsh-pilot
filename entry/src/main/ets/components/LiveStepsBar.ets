/**
 * 一轮对话的思考/工具轨迹条（挂在开启该轮的 user 消息下面）。
 *
 * 形态对齐电脑端 DSH 的 `TurnProcessNodeView`
 * （`dsh-client-ui-chat/src/client/chat/TurnProcessNodeView.module.css`）：
 *   `.root{height:calc(33px + delta); padding:0 0 8px; border-bottom:0.5px solid border-l2}`
 *   文字 tertiary、`.chevron` 14px `margin-left:4px`、`.label` 24px 行高 ellipsis、
 *   `.durationNumber` 等宽 + tabular-nums。
 * 展开后的每条步骤沿用 `ReasoningRow` 的缩进（leading 16 + gap 6 = 22px）。
 *
 * steps 来自 historyItem.steps 或 session/live-steps；宿主为省流量砍掉了每一步的正文，
 * 所以点某一步仍然上报给页面（onOpenStep）去电脑取明细。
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
    let n: number = 0;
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

  /** 有没有还在跑的步骤：折叠态的点与文字据此着色（DSH 的 running 态）。 */
  private running(): boolean {
    for (let i = 0; i < this.steps.length; i++) {
      if (this.steps[i].state === 'running') {
        return true;
      }
    }
    return false;
  }

  /** 「思考 x 步 · 工具 y 次」，两个都为 0 时不显示。 */
  private label(): string {
    const tools: number = this.toolCount();
    const think: number = this.steps.length - tools;
    const parts: string[] = [];
    if (think > 0) {
      parts.push(`思考 ${think} 步`);
    }
    if (tools > 0) {
      parts.push(`工具 ${tools} 次`);
    }
    return parts.join(' · ');
  }

  /** 正在做的事的一句话（DSH 折叠态标题就是这一步的摘要）：取第一条 running 步骤。 */
  private runningLine(): string {
    for (let i = 0; i < this.steps.length; i++) {
      const step: StepInfo = this.steps[i];
      if (step.state === 'running') {
        const head: string = step.name.length > 0 ? step.name : step.kind;
        if (step.summary.length > 0) {
          return `${head} · ${step.summary}`;
        }
        return head;
      }
    }
    return '';
  }

  private stepStateWord(step: StepInfo): string {
    const think: boolean = !LiveStepsBar.isToolStatic(step);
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

  /** 一步的一行描述：name（工具）+ summary（宿主给的摘要）。 */
  private stepBody(step: StepInfo): string {
    const head: string = step.name.length > 0 ? step.name : step.kind;
    return step.summary.length === 0 ? head : `${head} · ${step.summary}`;
  }

  build() {
    Column() {
      Row() {
        // DSH 折叠条的 leading 位置：一个 4px 状态点（形状而非字形）。
        Circle()
          .width(Theme.gapXs)
          .height(Theme.gapXs)
          .fill(this.running() ? Theme.stateWarnPrimary : Theme.labelTertiary)
        Text(this.label())
          .fontSize(Theme.fontSmall)
          .fontColor(this.running() ? Theme.labelSecondary : Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: Theme.gapSm })
        if (this.running() && this.runningLine().length > 0) {
          // 正在做的事：DSH 把当前动作的一句话放在标题后面（次要色、单行省略）。
          Text(this.runningLine())
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .margin({ left: Theme.gapXs })
        } else {
          Blank()
        }
        SymbolGlyph(this.open ? Icons.chevronDown : Icons.chevronRight)
          .fontSize(Theme.iconSizeXs)
          .fontColor([Theme.labelTertiary])
          .margin({ left: Theme.gapXs })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 0, right: 0, top: Theme.gapXs, bottom: Theme.gapSm })
      .constraintSize({ minHeight: Theme.controlLg })
      .border({ width: { bottom: 0.5 }, color: Theme.borderL2 })
      .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
      .accessibilityText(this.open ? '收起思考步骤' : '展开思考步骤')
      .onClick(() => {
        animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
          this.open = !this.open;
        });
      })

      if (this.open) {
        Column() {
          ForEach(this.steps, (step: StepInfo, index: number) => {
            Row() {
              // 单步状态点：DSH 步骤行 4px 圆点 + 8px 文字间距。
              Circle()
                .width(Theme.gapXs)
                .height(Theme.gapXs)
                .fill(this.stepStateColor(step))
                .margin({ top: Theme.gapXs })
              Text(this.stepBody(step))
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.labelSecondary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .margin({ left: Theme.gapSm })
              if (this.stepStateWord(step).length > 0) {
                Text(this.stepStateWord(step))
                  .fontSize(Theme.fontMicro)
                  .fontColor(this.stepStateColor(step))
                  .maxLines(1)
                  .margin({ left: Theme.gapXs })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            // DSH 步骤行缩进 = leading 16 + gap 6（ReasoningRow 的 .thinkBody）。
            .padding({ left: Theme.iconSizeXs + 6, right: 0, top: 3, bottom: 3 })
            .borderRadius(Theme.radiusSm)
            .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
            .accessibilityText('查看这一步的明细')
            .onClick(() => {
              this.onOpenStep(step);
            })
          }, (step: StepInfo, index: number) => `${index}_${step.kind}_${step.callId}_${step.name}_${step.state}_${step.summary.length}`)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: Theme.gapXs, bottom: Theme.gapXs })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: Theme.gapXs })
  }
}
