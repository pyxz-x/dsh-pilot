/**
 * 子代理页：看某个会话下正在跑的子代理，打断它，或者给它补一句话。
 *
 * 路由：'subagents'，参数 { sessionId }（父会话；空则是当前活动会话）。
 *
 * 三条口径来自宿主 subagents.js：
 *   1. `/subagents` 是**父会话视角**的目录，回 entries + parentAvailable +
 *      rootSessionId + capabilities；空目录和「这个会话根本没有子代理」是两回事，
 *      前者由 parentAvailable 区分；
 *   2. **补话的投递方式要按 capabilities 降级**：宿主声明 steer 才允许
 *      delivery='steer'（插进它当前的回合），否则只能 'queue'（排在它下一轮），
 *      硬发 steer 会被 400 `subagent-prompt-unsupported` 顶回来；
 *   3. 打断是 `subagents/interrupt`，只对 kind=child 且 targetAvailable 的条目有意义，
 *      诊断类条目（kind=diagnostic）没有可打断的目标，按钮应当直接置灰。
 */
import { promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import { apiExtras, Fmt, SubagentRow, SubagentCatalog, SubagentCapabilities } from '../service/ApiExtras';
import { Permission, PermissionDenial } from '../service/Permission';

const TAG = 'SubagentsPage';

@Component
export struct SubagentsPage {
  nav: NavPathStack = new NavPathStack();
  sessionId: string = '';

  @State entries: SubagentRow[] = [];
  @State loading: boolean = true;
  @State error: string = '';
  @State parentAvailable: boolean = true;
  @State rootSessionId: string = '';
  @State caps: SubagentCapabilities = { steer: false, delivery: false, images: false };
  @State busyId: string = '';
  @State nowMs: number = Date.now();

  /** 补话半模态：promptOpen 控制开合，promptFor 提供内容。 */
  @State promptOpen: boolean = false;
  @State promptFor: SubagentRow | undefined = undefined;
  @State promptText: string = '';
  @State promptDelivery: string = 'queue';
  @State sending: boolean = false;
  @State promptError: string = '';

  /** 权限被拒时的解释（403 里学到的档位）。 */
  @State denial: PermissionDenial | undefined = undefined;

  aboutToAppear(): void {
    this.nowMs = Date.now();
    this.load();
  }

  private parentId(): string {
    return this.sessionId;
  }

  private load(): void {
    const parent: string = this.parentId();
    if (parent.length === 0) {
      this.loading = false;
      this.error = '还没有选中的会话。';
      return;
    }
    this.loading = true;
    this.error = '';
    apiExtras.subagents(parent).then((cat: SubagentCatalog) => {
      this.entries = cat.entries;
      this.parentAvailable = cat.parentAvailable;
      this.rootSessionId = cat.rootSessionId;
      this.caps = cat.capabilities;
      this.loading = false;
      this.promptDelivery = cat.capabilities.steer ? 'steer' : 'queue';
      if (cat.entries.length === 0 && cat.parentAvailable) {
        this.error = '';
      }
    }).catch((err: Error) => {
      this.loading = false;
      const d: PermissionDenial | undefined = Permission.fromError(err);
      this.denial = d;
      this.error = d !== undefined ? Permission.explain(d) : SubagentsPage.text(err);
      Logger.warn(TAG, '拉取子代理失败：' + this.error);
    });
  }

  private static text(err: Object): string {
    if (err instanceof Error) {
      return err.message;
    }
    return String(err);
  }

  private toast(msg: string): void {
    try {
      promptAction.showToast({ message: msg, duration: 2000 });
    } catch (e) {
      Logger.warn(TAG, 'toast 失败：' + SubagentsPage.text(e));
    }
  }

  /** 能不能打断：只有 child、且宿主确认目标还在。 */
  private canInterrupt(row: SubagentRow): boolean {
    return row.kind === 'child' && row.targetAvailable;
  }

  private activityColor(row: SubagentRow): ResourceColor {
    if (row.activity === 'running' || row.activity === 'working') {
      return Theme.stateWarnPrimary;
    }
    if (row.activity === 'inactive' || row.activity === 'idle') {
      return Theme.labelTertiary;
    }
    return Theme.stateSuccessPrimary;
  }

  private title(row: SubagentRow): string {
    if (row.label.length > 0) {
      return row.label;
    }
    if (row.name.length > 0) {
      return row.name;
    }
    if (row.description.length > 0) {
      return row.description;
    }
    if (row.path.length > 0) {
      return row.path;
    }
    return Fmt.shortId(row.id);
  }

  private subtitle(row: SubagentRow): string {
    const bits: string[] = [];
    if (row.kind.length > 0) {
      bits.push(row.kind);
    }
    if (row.mode.length > 0) {
      bits.push(row.mode);
    }
    if (row.depth > 0) {
      bits.push(`第 ${row.depth} 层`);
    }
    if (row.hasChildren) {
      bits.push('还有下级');
    }
    if (row.reason.length > 0) {
      bits.push(row.reason);
    }
    return bits.join(' · ');
  }

  private interrupt(row: SubagentRow): void {
    const parent: string = this.parentId();
    this.busyId = row.id;
    apiExtras.subagentInterrupt(parent, row.id).then(() => {
      this.busyId = '';
      this.toast('已打断');
      this.load();
    }).catch((err: Error) => {
      this.busyId = '';
      const d: PermissionDenial | undefined = Permission.fromError(err);
      this.toast(d !== undefined ? Permission.explain(d) : '打断失败：' + SubagentsPage.text(err));
    });
  }

  private openPrompt(row: SubagentRow): void {
    this.promptFor = row;
    this.promptText = '';
    this.promptError = '';
    this.promptDelivery = this.caps.steer ? 'steer' : 'queue';
    this.promptOpen = true;
  }

  private sendPrompt(): void {
    const row: SubagentRow | undefined = this.promptFor;
    if (row === undefined) {
      return;
    }
    const text: string = this.promptText.trim();
    if (text.length === 0) {
      this.promptError = '先说点什么。';
      return;
    }
    // steer 要宿主确认支持，否则降级成 queue —— 别让用户看到 400。
    const delivery: string = this.promptDelivery === 'steer' && this.caps.steer ? 'steer' : 'queue';
    this.sending = true;
    this.promptError = '';
    apiExtras.subagentPrompt(this.parentId(), row.id, text, delivery).then(() => {
      this.sending = false;
      this.promptOpen = false;
      this.promptFor = undefined;
      this.toast(delivery === 'steer' ? '已经插进它的当前回合' : '已排队，等它这一轮结束')
      this.load();
    }).catch((err: Error) => {
      this.sending = false;
      const d: PermissionDenial | undefined = Permission.fromError(err);
      this.promptError = d !== undefined ? Permission.explain(d) : SubagentsPage.text(err);
    });
  }

  // ------------------------------------------------------------------ 视图

  @Builder
  topBar() {
    Row() {
      SymbolGlyph(Icons.back)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelPrimary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('返回')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.nav.pop();
        })
      Column() {
        Text('子代理')
          .fontSize(Theme.fontTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.caps.steer ? '支持插话（steer）' : '只能排队投递（queue）')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: 1 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Row() {
        Text('刷新')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.brandPrimary)
      }
      .height(Theme.touchTarget)
      .padding({ left: Theme.gapSm, right: Theme.gapSm })
      .alignItems(VerticalAlign.Center)
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.load();
      })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: 6, right: 12 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: Theme.borderL2 })
  }

  @Builder
  noticeBar() {
    Column() {
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(Theme.fontTiny)
          .fontColor(this.denial !== undefined ? Theme.stateWarnPrimary : Theme.stateErrorPrimary)
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.rootSessionId.length > 0 && this.rootSessionId !== this.parentId()) {
        Text(`根会话：${Fmt.shortId(this.rootSessionId)}`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: 4 })
      }
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: 2 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  entryCard(row: SubagentRow) {
    Column() {
      Row() {
        Text(this.title(row))
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(row.activity.length > 0 ? row.activity : (row.targetAvailable ? '在' : '已结束'))
          .fontSize(Theme.fontTiny)
          .fontColor(this.activityColor(row))
      }
      .width('100%')

      if (row.description.length > 0 && row.description !== this.title(row)) {
        Text(row.description)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: 4 })
      }

      Text(this.subtitle(row))
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .margin({ top: 4 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Row() {
        if (this.busyId === row.id) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color(Theme.brandPrimary)
        } else {
          if (this.canInterrupt(row)) {
            Row() {
              Text('打断')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.stateErrorPrimary)
            }
            .height(Theme.touchTarget)
            .padding({ left: Theme.gap, right: Theme.gap })
            .alignItems(VerticalAlign.Center)
            .backgroundColor(Theme.bgLayer2)
            .borderRadius(Theme.radiusMd)
            .margin({ right: Theme.gapSm })
            .accessibilityText('打断子代理')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.interrupt(row);
            })
          }
          Row() {
            Text(row.targetKnown ? '补一句话' : '补话（目标未知）')
              .fontSize(Theme.fontTiny)
              .fontColor(row.targetKnown ? Theme.labelOnColor : Theme.labelTertiary)
          }
          .height(Theme.touchTarget)
          .padding({ left: Theme.gap, right: Theme.gap })
          .alignItems(VerticalAlign.Center)
          .backgroundColor(row.targetKnown ? Theme.brandPrimary : Theme.bgLayer2)
          .borderRadius(Theme.radiusMd)
          .accessibilityText('给子代理补一句话')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.openPrompt(row);
          })
        }
      }
      .width('100%')
      .margin({ top: 10 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .margin({ bottom: 10 })
  }

  @Builder
  loadingView() {
    Column() {
      LoadingProgress()
        .width(32)
        .height(32)
        .color(Theme.brandPrimary)
      Text('正在读子代理…')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ top: 10 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  emptyView() {
    Column() {
      Text(this.parentAvailable ? '这个会话现在没有子代理' : '找不到这个父会话')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelSecondary)
      Text(this.parentAvailable
        ? '主代理派出子代理干活时，这里会出现它们的进度。'
        : '父会话可能已经被归档或删除，回上一层刷新看看。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ top: 6 })
        .textAlign(TextAlign.Center)
      Row() {
        Text(this.parentAvailable ? '刷新' : '返回上一层')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.brandPrimary)
      }
      .height(Theme.touchTarget)
      .padding({ left: Theme.gapLg, right: Theme.gapLg })
      .alignItems(VerticalAlign.Center)
      .margin({ top: Theme.gapLg })
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        if (this.parentAvailable) {
          this.load();
        } else {
          this.nav.pop();
        }
      })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 30, right: 30 })
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  listView() {
    Scroll() {
      Column() {
        ForEach(this.entries, (row: SubagentRow) => {
          this.entryCard(row)
        }, (row: SubagentRow) => row.id)
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: 30 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }

  /**
   * 补话半模态内容：遮罩、拖拽条、下滑关闭都交给系统 sheet，
   * 开合由 promptOpen 控制（bindSheet 挂在 build 的根容器上）。
   */
  @Builder
  promptSheet() {
    Column() {
      if (this.promptFor !== undefined) {
        Text('给 ' + this.title(this.promptFor) + ' 补一句')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .width('100%')

        Row() {
          this.deliveryChip('插进当前回合', 'steer', this.caps.steer)
          this.deliveryChip('排在下一轮', 'queue', true)
        }
        .width('100%')
        .margin({ top: Theme.gap })

        Text(this.promptDelivery === 'steer'
          ? 'steer：宿主把它插进子代理正在跑的回合里。'
          : 'queue：等子代理这一轮结束再投递。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: Theme.gapSm })

        TextArea({ text: this.promptText, placeholder: '说点什么…' })
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .backgroundColor(Theme.bgLayer2)
          .borderRadius(Theme.radiusMd)
          .height(110)
          .width('100%')
          .margin({ top: Theme.gap })
          .onChange((v: string) => {
            this.promptText = v;
          })

        if (this.promptError.length > 0) {
          Text(this.promptError)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.stateErrorPrimary)
            .width('100%')
            .margin({ top: Theme.gapSm })
        }

        Row() {
          Text('取消')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.labelSecondary)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .padding({ top: 12, bottom: 12 })
            .onClick(() => {
              if (!this.sending) {
                this.promptOpen = false;
              }
            })
          Text(this.sending ? '发送中…' : '发送')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.labelOnColor)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .padding({ top: 12, bottom: 12 })
            .backgroundColor(this.sending ? Theme.stateBusinessTertiary : Theme.brandPrimary)
            .borderRadius(Theme.radiusMd)
            .margin({ left: Theme.gap })
            .onClick(() => {
              if (!this.sending) {
                this.sendPrompt();
              }
            })
        }
        .width('100%')
        .margin({ top: Theme.gapLg, bottom: Theme.gapSm })
      }
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  @Builder
  deliveryChip(label: string, key: string, enabled: boolean) {
    Row() {
      Text(enabled ? label : label + '（宿主不支持）')
        .fontSize(Theme.fontTiny)
        .fontColor(!enabled ? Theme.labelTertiary
          : (this.promptDelivery === key ? Theme.labelOnColor : Theme.labelSecondary))
    }
    .height(Theme.touchTarget)
    .padding({ left: Theme.gap, right: Theme.gap })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(!enabled ? Theme.bgLayer2
      : (this.promptDelivery === key ? Theme.brandPrimary : Theme.bgLayer2))
    .borderRadius(Theme.radiusMd)
    .margin({ right: Theme.gapSm })
    .stateStyles({ pressed: { .opacity(0.6) } })
    .onClick(() => {
      if (enabled) {
        this.promptDelivery = key;
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      Column() {
      this.topBar()
      this.noticeBar()
      if (this.loading) {
        this.loadingView()
      } else if (this.entries.length === 0) {
        this.emptyView()
      } else {
        this.listView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
    .bindSheet($$this.promptOpen, this.promptSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onDisappear: () => {
        this.promptOpen = false;
      }
    })
    }
    .width('100%')
    .height('100%')
  }
}
