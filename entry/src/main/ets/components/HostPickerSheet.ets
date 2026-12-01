import { Theme } from '../common/Theme';

/** 半透明遮罩（Theme 里没有，局部常量）。 */
const SCRIM: string = '#B3000000';

/**
 * 多宿主切换的底部弹层。
 *
 * 宿主列表用「平行数组」传进来（titles / ids）：HostProfile 是 class 且带密钥字段，
 * 不适合跨组件 @Prop 深拷贝；UI 只需要名字和 id。
 * 组件自己不做显示/隐藏动画，父组件用 @State 控制 visible。
 */
@Component
export struct HostPickerSheet {
  @Prop visible: boolean = false;
  @Prop titles: string[] = [];
  @Prop ids: string[] = [];
  @Prop activeId: string = '';

  onPick: (instanceId: string) => void = (instanceId: string): void => {};
  onClose: () => void = (): void => {};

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
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.visible) {
        // 遮罩：点空白处关闭
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(SCRIM)
          .onClick(() => {
            this.onClose();
          })

        // 面板
        Column() {
          Row() {
            Text('切换宿主')
              .fontSize(Theme.fontTitle)
              .fontColor(Theme.text)
              .fontWeight(FontWeight.Medium)
            Blank()
            Text('✕')
              .fontSize(Theme.fontBody)
              .fontColor(Theme.textDim)
              .padding(6)
              .onClick(() => {
                this.onClose();
              })
          }
          .width('100%')
          .margin({ bottom: 8 })

          if (this.ids.length === 0) {
            Text('还没有配对任何电脑')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.textDim)
              .padding({ top: 12, bottom: 12 })
          } else {
            ForEach(this.ids, (id: string, index: number) => {
              Row() {
                Column() {
                  Text(this.titleAt(index))
                    .fontSize(Theme.fontBody)
                    .fontColor(Theme.text)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.shortId(id))
                    .fontSize(Theme.fontTiny)
                    .fontColor(Theme.textFaint)
                    .margin({ top: 2 })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (id === this.activeId) {
                  Text('当前')
                    .fontSize(Theme.fontTiny)
                    .fontColor(Theme.accent)
                    .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                    .borderRadius(Theme.radiusSm)
                    .backgroundColor(Theme.accentDim)
                }
              }
              .width('100%')
              .padding({ top: 12, bottom: 12 })
              .onClick(() => {
                this.onPick(id);
              })
            }, (id: string) => id)
          }
        }
        .width('100%')
        .padding({ left: Theme.gutter, right: Theme.gutter, top: 16, bottom: 28 })
        .backgroundColor(Theme.surfaceAlt)
        .borderRadius({ topLeft: Theme.radius, topRight: Theme.radius })
      }
    }
    .width(this.visible ? '100%' : 0)
    .height(this.visible ? '100%' : 0)
  }
}