/**
 * 数字滚动（对齐安卓 `CountUpText`）。
 *
 * 安卓用的是 `easedProgress(t) = 1 - (1 + 8t) * e^(-8t)`：起步很快、末端很长
 * 一段尾巴，看起来像「数字弹一下再停住」。这里用同一条曲线，40ms 一帧共 600ms。
 */
import { Theme } from '../common/Theme';

const FRAME_MS: number = 40;
const TOTAL_MS: number = 600;
/** 末速度衰减系数，与安卓 CountUpText 一致。 */
const DECAY: number = 8;

function easedProgress(t: number): number {
  const clamped: number = t < 0 ? 0 : (t > 1 ? 1 : t);
  return 1 - (1 + DECAY * clamped) * Math.exp(-DECAY * clamped);
}

@Component
export struct CountUpText {
  /** 目标值；变化时从当前显示值滚过去。 */
  @Prop @Watch('onTarget') target: number = 0;
  /** 字号 / 颜色由调用方决定，组件只管数字。 */
  @Prop fontSize: number = Theme.fontMicro;
  @Prop fontColor: ResourceColor = Theme.stateWarnPrimary;
  @State shown: number = 0;
  private timer: number = -1;
  private from: number = 0;
  private startedAt: number = 0;

  aboutToAppear(): void {
    this.shown = this.target;
  }

  aboutToDisappear(): void {
    this.stop();
  }

  onTarget(): void {
    if (this.shown === this.target) {
      return;
    }
    this.from = this.shown;
    this.startedAt = Date.now();
    this.stop();
    this.timer = setInterval(() => {
      const elapsed: number = Date.now() - this.startedAt;
      if (elapsed >= TOTAL_MS) {
        this.shown = this.target;
        this.stop();
        return;
      }
      const ratio: number = easedProgress(elapsed / TOTAL_MS);
      this.shown = Math.round(this.from + (this.target - this.from) * ratio);
    }, FRAME_MS);
  }

  private stop(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  build() {
    Text(this.shown.toString())
      .fontSize(this.fontSize)
      .fontColor(this.fontColor)
      .fontWeight(FontWeight.Medium)
      .maxLines(1)
  }
}
