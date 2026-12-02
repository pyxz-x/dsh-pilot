/**
 * 骨架屏与扫光占位（对齐安卓版的 `StatsSkeleton` / `ShimmerText`）。
 *
 * 安卓版用 Reanimated 的 `interpolateColor(strength,[0,1],[base,shimmer])` 做两件事：
 *   1. 列表加载时的骨架条（`StatsSkeleton`）——灰条 + 呼吸，不是一行「正在加载…」；
 *   2. 流式文字未到达时的扫光占位（`ShimmerText`）——占位条淡淡地闪。
 *
 * 鸿蒙端照这个思路做，但**不做逐字形扫光**：ArkUI 的 `Text` 没有 `background-clip: text`，
 * 想在字形上跑一条渐变得套混合模式遮罩，代价大、真机性能也不稳。这里用「整条透明度呼吸」
 * 替代——观感上同样是「有东西在等」，实现上只用一次 `animation` 属性。
 *
 * 定时器只在**容器**里起一个（不是每条骨架一个），phase 通过 `@Prop` 往下传：
 * 一屏 6 条骨架如果各起一个 setInterval，既费电又容易不同步。
 *
 * 用法：
 *   SkeletonRows({ count: 6 })         // 抽屉里的一叠会话骨架
 *   SkeletonBubbles({ count: 3 })      // 聊天页的骨架气泡
 *   ShimmerLine({ lineWidth: '46%' })  // 「思考中」这类不可预期等待的占位条
 */
import { Theme } from '../common/Theme';

/** 呼吸一个来回的时长（ms）。安卓版 shimmer 一轮约 1.2s，这里稍快更「轻」。 */
const PULSE_MS: number = 1100;

/** 骨架条的通用外观：灰底、胶囊圆角、随 phase 呼吸。 */
@Component
export struct SkeletonBar {
  /** 宽度：字符串（'60%'）或数字（vp）。 */
  barWidth: string | number = '100%';
  barHeight: number = 12;
  /** 相位（由容器交替翻转）。 */
  @Prop phase: boolean = false;

  build() {
    Row()
      .width(this.barWidth)
      .height(this.barHeight)
      .borderRadius(this.barHeight / 2)
      .backgroundColor(Theme.bgLayer3)
      .opacity(this.phase ? 0.42 : 1)
      .animation({ duration: PULSE_MS, curve: Curve.EaseInOut })
  }
}

/**
 * 抽屉里的一行会话骨架：标题条 + 右侧时间条 + 副标题条。
 * 高度与真行一致（`Theme.rowHeight`），加载完时列表不会跳一下。
 */
@Component
export struct SkeletonRow {
  @Prop phase: boolean = false;

  build() {
    Column() {
      Row() {
        SkeletonBar({ barWidth: '58%', barHeight: 13, phase: this.phase })
        Blank()
        SkeletonBar({ barWidth: 40, barHeight: 10, phase: this.phase })
      }
      .width('100%')

      SkeletonBar({ barWidth: '74%', barHeight: 10, phase: this.phase })
        .margin({ top: 8 })
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Theme.gap, right: Theme.gapSm })
  }
}

/** 一叠会话骨架：只有一个定时器，相位下发给每一行。 */
@Component
export struct SkeletonRows {
  @Prop count: number = 6;

  @State phase: boolean = false;
  private timer: number = -1;

  aboutToAppear(): void {
    this.timer = setInterval(() => {
      this.phase = !this.phase;
    }, PULSE_MS);
  }

  aboutToDisappear(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private indexes(): number[] {
    const out: number[] = [];
    for (let i = 0; i < this.count; i++) {
      out.push(i);
    }
    return out;
  }

  build() {
    Column() {
      ForEach(this.indexes(), (index: number) => {
        SkeletonRow({ phase: this.phase })
      }, (index: number) => `sk${index}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/**
 * 聊天气泡骨架：左边助理气泡形状里放两三条宽度递减的条。
 * 用在「会话已切换但历史还没回来」这种空窗，避免闪一下「还没有消息」。
 */
@Component
export struct SkeletonBubbles {
  @Prop count: number = 3;

  @State phase: boolean = false;
  private timer: number = -1;

  aboutToAppear(): void {
    this.timer = setInterval(() => {
      this.phase = !this.phase;
    }, PULSE_MS);
  }

  aboutToDisappear(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private indexes(): number[] {
    const out: number[] = [];
    for (let i = 0; i < this.count; i++) {
      out.push(i);
    }
    return out;
  }

  build() {
    Column() {
      ForEach(this.indexes(), (index: number) => {
        Column() {
          SkeletonBar({ barWidth: '68%', barHeight: 12, phase: this.phase })
          SkeletonBar({ barWidth: '44%', barHeight: 12, phase: this.phase })
            .margin({ top: 10 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor(Theme.bgLayer1)
        .borderRadius(Theme.radiusLg)
        .margin({ top: index === 0 ? 0 : 10 })
      }, (index: number) => `sb${index}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gap })
  }
}

/** 一行短扫光条：给「思考中」这类时长不可预期的等待用。 */
@Component
export struct ShimmerLine {
  @Prop lineWidth: string = '46%';

  @State phase: boolean = false;
  private timer: number = -1;

  aboutToAppear(): void {
    this.timer = setInterval(() => {
      this.phase = !this.phase;
    }, PULSE_MS);
  }

  aboutToDisappear(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  build() {
    Row() {
      Row()
        .width(this.lineWidth)
        .height(11)
        .borderRadius(6)
        .backgroundColor(Theme.stateBusinessTertiary)
        .opacity(this.phase ? 0.35 : 1)
        .animation({ duration: PULSE_MS, curve: Curve.EaseInOut })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapSm })
  }
}
