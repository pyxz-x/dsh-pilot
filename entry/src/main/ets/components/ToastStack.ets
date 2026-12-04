import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { ToastItem, TOAST_KEY } from '../common/ToastHub';

/** 每条停留多久。 */
const TOAST_LIFE: number = 2400;

/** 最多同时挂几条。 */
const MAX_TOASTS: number = 3;

/**
 * 全局提示栈（对齐安卓版 `ToastStack`）。
 *
 * 挂在 `Index.ets` 的根 Stack 上，读 `AppStorage('toasts')`：
 * 页面调 `ToastHub.push()` 往队列里塞一条，这里负责画。
 * 提示条从顶部往下排，圆角胶囊 + 语义图标，进出各带一个 translate/opacity 过渡。
 */
@Component
export struct ToastStack {
  @StorageLink(TOAST_KEY) toasts: ToastItem[] = [];

  /** 图标按语义走。 */
  @Builder
  iconOf(kind: string) {
    if (kind === 'ok') {
      SymbolGlyph(Icons.checkCircle)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.stateSuccessPrimary])
    } else if (kind === 'error') {
      SymbolGlyph(Icons.closeCircle)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.stateErrorPrimary])
    } else if (kind === 'warn') {
      SymbolGlyph(Icons.warning)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.stateWarnPrimary])
    } else {
      SymbolGlyph(Icons.info)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.brandPrimary])
    }
  }

  @Builder
  hint(item: ToastItem) {
    Row() {
      this.iconOf(item.kind)
      Text(item.text)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ left: Theme.gapSm })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: Theme.gapSm })
    .backgroundColor(Theme.bgLayer3)
    .borderRadius(Theme.radiusPill)
    .shadow({ radius: 16, color: Theme.shadowSoft, offsetY: 4 })
    .transition(TransitionEffect.asymmetric(
      TransitionEffect.translate({ y: -16 }).combine(TransitionEffect.OPACITY),
      TransitionEffect.translate({ y: -16 }).combine(TransitionEffect.OPACITY)
    ))
  }

  build() {
    Column() {
      ForEach(this.toasts, (item: ToastItem) => {
        this.hint(item)
      }, (item: ToastItem) => item.id.toString())
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm })
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }
}

/** 供页面引用的显式常量（避免魔法数散落）。 */
export const TOAST_MAX: number = MAX_TOASTS;

/** 供页面引用的停留时长。 */
export const TOAST_DURATION: number = TOAST_LIFE;
