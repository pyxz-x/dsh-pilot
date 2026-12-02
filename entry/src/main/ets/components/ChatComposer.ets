/**
 * 底部对话框（composer）：仿 DSH Harness 的 ui-conversation/skeleton/InputBar。
 *
 * 对齐点（数值取自 DSH 的 InputBar.module.css）：
 *  - 外层只有左右留白，卡片自己圆角 28（--dsw-radius-panel）；
 *  - 卡片里上边是输入区（min-height 36、内距 4/8/0/14，字号 14/行高 24），
 *    下边是工具行（内距 2/8/6、左右分布、间隔 12）；
 *  - 工具行左侧是模型选择 chip（DSH 的 .select：高 28、圆角 8、13/20 medium、
 *    右侧 12px 折角），右侧是发送圆钮（DSH 的 .primary：34 圆、蓝底、白箭头、
 *    禁用时 0.4 不透明度）。
 * 模型选择就在对话框里完成（用户要求：会话页与 DSH 一致，模型不再单独占一处）。
 *
 * ArkUI 没有「高度自适应且限行」的现成控件，所以用 TextArea + constraintSize 的
 * maxHeight 做视觉上限（约 6 行），超过就内部滚动。
 */
import { Specific, Theme } from '../common/Theme';
import { Icons } from '../common/Icons';

@Component
export struct ChatComposer {
  /** 本轮是否在跑：跑的时候发送键变「停止」。 */
  @Prop running: boolean = false;
  /** 宿主队列里排着的用户消息条数。 */
  @Prop queueCount: number = 0;
  /** 没配对/流断开时禁用输入。 */
  @Prop disabled: boolean = false;
  /** 当前会话选中的模型名；空串时 chip 显示「选择模型」。 */
  @Prop modelLabel: string = '';
  /** 发送：文本与客户端消息 id 一起交给页面（页面负责乐观插入与失败标记）。 */
  onSend: (text: string, clientMessageId: string) => void = () => {
  };
  /** 停止本轮。 */
  onStop: () => void = () => {
  };
  /** 请求打开模型选择面板（页面负责拉清单并弹半模态）。 */
  onPickModel: () => void = () => {
  };

  @State text: string = '';

  /** 和安卓版一致的 id 形状：c_<时间戳>_<随机>，宿主用它做回执对号。 */
  private newClientMessageId(): string {
    const rand = Math.floor(Math.random() * 1000000);
    return `c_${Date.now()}_${rand}`;
  }

  private canSend(): boolean {
    return !this.disabled && this.text.trim().length > 0;
  }

  private submit(): void {
    if (!this.canSend()) {
      return;
    }
    const body = this.text.trim();
    const id = this.newClientMessageId();
    this.text = '';
    this.onSend(body, id);
  }

  /** 工具行左侧的模型 chip：对应 DSH 的 `.select`。 */
  @Builder
  modelChip() {
    Row() {
      SymbolGlyph(Icons.grid)
        .fontSize(Theme.fontSmall)
        .fontColor([Theme.labelTertiary])
      Text(this.modelLabel.length > 0 ? this.modelLabel : '选择模型')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ left: Theme.gapXs, right: Theme.gapXs })
      SymbolGlyph(Icons.chevronDown)
        .fontSize(Theme.fontTiny)
        .fontColor([Theme.labelTertiary])
    }
    .constraintSize({ maxWidth: 200 })
    .height(Theme.controlSm)
    .padding({ left: Theme.gapSm, right: Theme.gapSm })
    .borderRadius(Theme.radiusSm)
    .enabled(!this.disabled)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.onPickModel();
    })
  }

  /** 运行中且输入框有字时的「排队」chip。 */
  @Builder
  queueChip() {
    Text('排队')
      .fontSize(Theme.fontSmall)
      .fontColor(Theme.labelSecondary)
      .height(Theme.controlSm)
      .padding({ left: Theme.gap, right: Theme.gap })
      .borderRadius(Theme.radiusSm)
      .backgroundColor(Theme.bgLayer3)
      .enabled(this.canSend())
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.submit();
      })
  }

  /** 右侧圆钮：对应 DSH 的 `.primary`（34 圆）。 */
  @Builder
  primaryButton() {
    Stack() {
      SymbolGlyph(this.running ? Icons.stop : Icons.send)
        .fontSize(Theme.iconSizeSm)
        .fontColor([this.running ? Theme.labelPrimary : Theme.labelOnColor])
    }
    .width(Theme.controlLg)
    .height(Theme.controlLg)
    .borderRadius(Theme.radiusPill)
    .backgroundColor(this.running ? Theme.stateErrorPrimary : (this.canSend() ? Theme.brandPrimary : Theme.bgLayer3))
    .enabled(this.running || this.canSend())
    .accessibilityText(this.running ? '停止本轮' : '发送')
    .stateStyles({ pressed: { .opacity(0.6) } })
    .onClick(() => {
      if (this.running) {
        this.onStop();
      } else {
        this.submit();
      }
    })
  }

  build() {
    Column() {
      if (this.queueCount > 0) {
        Text(`排队中 ${this.queueCount} 条`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.stateWarnPrimary)
          .width('100%')
          .padding({ left: Theme.gapXs, bottom: Theme.gapXs })
      }

      // 卡片：DSH 的 .card（radius-panel + 上内距 8 + gap 12 + elevation-soft）
      Column({ space: Theme.gap }) {
        TextArea({ placeholder: this.disabled ? '未连接宿主机' : '输入消息', text: this.text })
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .placeholderColor(Theme.labelTertiary)
          .backgroundColor(Color.Transparent)
          .borderRadius(0)
          .padding({ left: 14, right: Theme.gapSm, top: Theme.gapXs })
          .constraintSize({ minHeight: 36, maxHeight: 132 })
          .width('100%')
          .enabled(!this.disabled)
          .onChange((value: string) => {
            this.text = value;
          })

        // 工具行：DSH 的 .accessory（左右分布、内距 10/12/0）
        Row() {
          this.modelChip()

          Row() {
            if (this.running && this.canSend()) {
              this.queueChip()
            }
            this.primaryButton()
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
        .padding({ left: Theme.gap, right: Theme.gap, top: 10, bottom: 0 })
      }
      .width('100%')
      .padding({ top: Theme.gapSm })
      .borderRadius(Theme.radiusPanel)
      .backgroundColor(Specific.inputMajor)
      .border({ width: 0.5, color: Theme.borderL2 })
      .shadow({ radius: 16, color: '#08000000', offsetX: 0, offsetY: 4 })
    }
    .width('100%')
    .padding({ left: Theme.gapSm, right: Theme.gapSm, bottom: 4 })
  }
}
