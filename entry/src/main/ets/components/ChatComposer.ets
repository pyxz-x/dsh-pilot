/**
 * 底部输入区：多行文本 + 发送/停止按钮 + 排队提示。
 *
 * ArkUI 没有「高度自适应且限行」的现成控件，所以用 TextArea + constraintSize 的
 * maxHeight 做视觉上限（约 6 行），超过就内部滚动。
 */
import { Theme } from '../common/Theme';

@Component
export struct ChatComposer {
  /** 本轮是否在跑：跑的时候发送键变「停止」。 */
  @Prop running: boolean = false;
  /** 宿主队列里排着的用户消息条数。 */
  @Prop queueCount: number = 0;
  /** 没配对/流断开时禁用输入。 */
  @Prop disabled: boolean = false;
  /** 发送：文本与客户端消息 id 一起交给页面（页面负责乐观插入与失败标记）。 */
  onSend: (text: string, clientMessageId: string) => void = () => {
  };
  /** 停止本轮。 */
  onStop: () => void = () => {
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

  build() {
    Column() {
      if (this.queueCount > 0) {
        Text(`排队中 ${this.queueCount} 条`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.warn)
          .width('100%')
          .padding({ left: Theme.gapXs, bottom: Theme.gapXs })
      }

      Row() {
        TextArea({ placeholder: this.disabled ? '未连接宿主机' : '发消息…', text: this.text })
          .fontSize(Theme.fontBody)
          .fontColor(Theme.text)
          .placeholderColor(Theme.textFaint)
          .backgroundColor(Theme.surfaceAlt)
          .borderRadius(Theme.radiusSm)
          .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
          .constraintSize({ minHeight: Theme.touchTarget, maxHeight: 132 })
          .layoutWeight(1)
          .enabled(!this.disabled)
          .onChange((value: string) => {
            this.text = value;
          })

        if (this.running) {
          // 跑的时候两件事都要能做：停止本轮，或者把这句话排进队列（宿主在下个步骤之后插入）。
          Button('排队')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.accentText)
            .backgroundColor(this.canSend() ? Theme.accent : Theme.surfaceHi)
            .height(Theme.touchTarget)
            .width(64)
            .enabled(this.canSend())
            .stateStyles({ pressed: { .opacity(0.6) } })
            .margin({ left: Theme.gapSm })
            .onClick(() => {
              this.submit();
            })
          Button('停止')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.text)
            .backgroundColor(Theme.danger)
            .height(Theme.touchTarget)
            .width(56)
            .stateStyles({ pressed: { .opacity(0.6) } })
            .margin({ left: Theme.gapSm })
            .onClick(() => {
              this.onStop();
            })
        } else {
          Button('发送')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.accentText)
            .backgroundColor(this.canSend() ? Theme.accent : Theme.surfaceHi)
            .height(Theme.touchTarget)
            .width(64)
            .enabled(this.canSend())
            .stateStyles({ pressed: { .opacity(0.6) } })
            .margin({ left: Theme.gapSm })
            .onClick(() => {
              this.submit();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapSm })
    .backgroundColor(Theme.surface)
    .border({ width: { top: 0.5 }, color: Theme.divider })
  }
}