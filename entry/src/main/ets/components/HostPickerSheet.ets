import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';

/**
 * 多宿主切换的底部弹层。
 *
 * 宿主列表用「平行数组」传进来（titles / ids）：HostProfile 是 class 且带密钥字段，
 * 不适合跨组件 @Prop 深拷贝；UI 只需要名字和 id。
 * 弹层改用系统 bindSheet（遮罩 / 圆角 / 拖拽条 / 下滑关闭都由系统负责）；
 * 对外接口不变：调用方仍然只传 visible，并通过 onClose 收回显示状态。
 */
@Component
export struct HostPickerSheet {
  /** 调用方接口保持原样；内部同步成 bindSheet 需要的 sheetShown。 */
  @Prop @Watch('onVisibleChanged') visible: boolean = false;
  @Prop titles: string[] = [];
  @Prop ids: string[] = [];
  @Prop activeId: string = '';

  @State sheetShown: boolean = false;

  onPick: (instanceId: string) => void = (instanceId: string): void => {};
  onClose: () => void = (): void => {};

  aboutToAppear(): void {
    this.sheetShown = this.visible;
  }

  private onVisibleChanged(): void {
    this.sheetShown = this.visible;
  }

  /** instanceId 尾部 6 位，够区分就行。 */
  private shortId(id: string): string {
    if (id.length <= 6) {
      return id;
    }
    return id.substring(id.length - 6);
  }

  private titleAt(index: number): string {
    if (index < 0 || index >= this.titles.length) {
      return '未命名宿主';
    }
    const name: string = this.titles[index];
    return name.length > 0 ? name : '未命名宿主';
  }

  build() {
    // 真正的 UI 全部交给系统 bindSheet；这里只留一个不拦截触摸的透明宿主节点。
    Stack() {
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
    .bindSheet($$this.sheetShown, this.sheetBody(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      onDisappear: () => {
        this.sheetShown = false;
        this.onClose();
      }
    })
  }

  /** 半模态内容：标题 + 宿主行（每行 ≥ Theme.rowHeight）或空态说明。 */
  @Builder
  sheetBody() {
    Column() {
      Row() {
        Text('切换宿主')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSize)
          .fontColor([Theme.labelSecondary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('关闭')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.onClose();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minHeight: Theme.touchTarget })
      .margin({ bottom: Theme.gapSm })

      if (this.ids.length === 0) {
        Text('还没有配对任何电脑')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .padding({ top: Theme.gap, bottom: Theme.gapXs })
        Text('先在这台手机的设置里扫码配对，配好之后就能在这里切换宿主。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .padding({ bottom: Theme.gap })
      } else {
        ForEach(this.ids, (id: string, index: number) => {
          Row() {
            Column() {
              Text(this.titleAt(index))
                .fontSize(Theme.fontBody)
                .fontColor(Theme.labelPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.shortId(id))
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelTertiary)
                .margin({ top: Theme.gapXs })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (id === this.activeId) {
              Text('当前')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.brandPrimary)
                .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapXs, bottom: Theme.gapXs })
                .borderRadius(Theme.radiusMd)
                .backgroundColor(Theme.stateBusinessTertiary)
            }
          }
          .width('100%')
          .constraintSize({ minHeight: Theme.rowHeight })
          .alignItems(VerticalAlign.Center)
          .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.onPick(id);
          })
        }, (id: string) => id)
      }
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }
}