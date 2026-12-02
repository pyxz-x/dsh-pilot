import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';

/**
 * 会话列表里的一张卡片。
 *
 * 刻意把所有字段都拍平成 @Prop 基础类型：SessionRow 是 interface（宿主回包的宽松结构），
 * 直接塞进 @Prop 的深层对象在 ArkUI 里既不保证刷新也不保证类型检查，拍平最稳。
 * 父组件只要重新给这些 @Prop 赋新值就会刷新。
 */
@Component
export struct SessionTile {
  @Prop sessionId: string = '';
  @Prop title: string = '';
  @Prop previewRole: string = '';
  @Prop previewText: string = '';
  @Prop timeText: string = '';
  @Prop running: boolean = false;
  @Prop pendingText: string = '';
  @Prop pinned: boolean = false;
  @Prop lastError: string = '';

  /** 点击整卡时回传会话 id（父组件负责 push 'chat'）。 */
  onSelect: (sessionId: string) => void = (sessionId: string): void => {};

  /** 角色前缀：「你：」/「助手：」，其它角色不前缀。 */
  private rolePrefix(): string {
    if (this.previewRole === 'user') {
      return '你：';
    }
    if (this.previewRole === 'assistant') {
      return '助手：';
    }
    return '';
  }

  /** 预览文本：去掉换行、压缩空白，空消息给占位文案。 */
  private previewLine(): string {
    const parts: string[] = this.previewText.split('\n');
    let joined: string = '';
    for (let i = 0; i < parts.length; i++) {
      const piece: string = parts[i].trim();
      if (piece.length > 0) {
        joined = joined.length === 0 ? piece : `${joined} ${piece}`;
      }
    }
    if (joined.length === 0) {
      return this.running ? '正在运行…' : '暂无消息';
    }
    return `${this.rolePrefix()}${joined}`;
  }

  build() {
    Column() {
      // 第一行：置顶图标 + 标题 + 运行中转圈
      Row() {
        if (this.pinned) {
          SymbolGlyph(Icons.pin)
            .fontSize(Theme.iconSizeSm)
            .fontColor([Theme.labelSecondary])
            .margin({ right: Theme.gapXs })
        }
        Text(this.title.length > 0 ? this.title : '未命名会话')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.running) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(Theme.brandPrimary)
            .margin({ left: Theme.gapSm })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 第二行：最后一条消息预览
      Text(this.previewLine())
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .textAlign(TextAlign.Start)
        .margin({ top: Theme.gapXs })

      // 宿主最近一次回合的错误
      if (this.lastError.length > 0) {
        Row() {
          SymbolGlyph(Icons.warning)
            .fontSize(Theme.iconSizeSm)
            .fontColor([Theme.stateErrorPrimary])
          Text(this.lastError)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.stateErrorPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .margin({ left: Theme.gapXs })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .margin({ top: Theme.gapXs })
      }

      // 底行：待处理 / 运行中 徽标 + 相对时间
      Row() {
        if (this.pendingText.length > 0) {
          Row() {
            Circle()
              .width(8)
              .height(8)
              .fill(Theme.stateErrorPrimary)
            Text('待处理')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.stateErrorPrimary)
              .margin({ left: Theme.gapXs })
          }
        } else if (this.running) {
          Text('运行中')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.brandPrimary)
        }
        Blank()
        Text(this.timeText)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: Theme.gapSm })
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gap, bottom: Theme.gap })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.onSelect(this.sessionId);
    })
  }
}