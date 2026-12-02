import { promptAction } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import { HostProfile } from '../model/Host';
import { Protocol, PairQr } from '../protocol/Protocol';
import { PairingService, PairAttempt } from '../service/PairingService';
import { Scanner } from '../service/Scanner';

const TAG = 'PairingPage';
const MAX_LOG: number = 20;
const FALLBACK_DEVICE_NAME: string = 'HarmonyOS 手机';

function toast(message: string): void {
  promptAction.showToast({ message: message, duration: 2500 });
}

function errorText(err: Object): string {
  if (err instanceof Error) {
    const text: string = err.message;
    return text.length > 0 ? text : '未知错误';
  }
  return String(err);
}

/** 默认设备名：系统市场名（拿不到就退回通用名）。 */
function defaultDeviceName(): string {
  try {
    const name: string = deviceInfo.marketName;
    if (name.length > 0) {
      return name;
    }
  } catch (err) {
    Logger.warn(`${TAG} 读取设备名失败：${errorText(err)}`);
  }
  return FALLBACK_DEVICE_NAME;
}

/**
 * 扫码配对页。
 *
 * 流程：扫描（ScanKit）或手动粘贴 dshpair:// 原文 → Protocol.parseQr 预检并展示
 * 名字/instanceId/入口数 → PairingService.pair 逐个入口握手 → appState.addHost → pop 回首页。
 * 主控用 NavDestination 包住，标题栏由本页自己画。
 */
@Component
export struct PairingPage {
  nav: NavPathStack = new NavPathStack();

  @State deviceName: string = FALLBACK_DEVICE_NAME;
  @State scanning: boolean = false;
  @State pairing: boolean = false;
  @State raw: string = '';
  @State qrName: string = '';
  @State qrInstanceId: string = '';
  @State entryCount: number = 0;
  @State log: string[] = [];
  @State error: string = '';
  @State manualOpen: boolean = false;
  @State manualText: string = '';

  aboutToAppear(): void {
    this.deviceName = defaultDeviceName();
  }

  // ------------------------------------------------------------ 配对流程

  private async scan(): Promise<void> {
    if (this.scanning || this.pairing) {
      return;
    }
    const ctx = appState.context;
    if (ctx === undefined) {
      this.error = '拿不到应用上下文，暂时无法唤起扫码；请用下方「手动粘贴配对链接」。';
      this.manualOpen = true;
      return;
    }
    this.scanning = true;
    this.error = '';
    try {
      const value: string = await Scanner.scanQr(ctx);
      this.acceptRaw(value);
    } catch (err) {
      const text: string = errorText(err);
      if (text.indexOf('取消') >= 0) {
        // 用户主动取消不算错误
        Logger.info(`${TAG} 扫码被取消`);
      } else {
        this.error = text;
      }
    } finally {
      this.scanning = false;
    }
  }

  /** 校验二维码原文并展示摘要（不发起网络请求）。 */
  private acceptRaw(raw: string): void {
    const text: string = raw.trim();
    if (text.length === 0) {
      this.error = '内容为空，请重新扫描或粘贴';
      return;
    }
    try {
      const qr: PairQr = Protocol.parseQr(text);
      const attempts: PairAttempt[] = PairingService.attempts(qr);
      this.raw = text;
      this.qrName = qr.name;
      this.qrInstanceId = qr.instanceId;
      this.entryCount = attempts.length;
      this.error = attempts.length === 0 ? '二维码里没有可用的连接地址，请在电脑端重新生成' : '';
      this.log = [];
    } catch (err) {
      this.raw = '';
      this.qrName = '';
      this.qrInstanceId = '';
      this.entryCount = 0;
      this.error = `二维码无法识别：${errorText(err)}`;
    }
  }

  private appendLog(message: string): void {
    const next: string[] = this.log.concat([message]);
    while (next.length > MAX_LOG) {
      next.splice(0, next.length - MAX_LOG);
    }
    this.log = next;
  }

  private async pair(): Promise<void> {
    if (this.pairing) {
      return;
    }
    if (this.raw.length === 0) {
      this.error = '请先扫描二维码，或粘贴配对链接';
      return;
    }
    const name: string = this.deviceName.trim().length > 0 ? this.deviceName.trim() : FALLBACK_DEVICE_NAME;
    this.pairing = true;
    this.error = '';
    this.log = [];
    try {
      const host: HostProfile = await PairingService.pair(this.raw, name, (message: string) => {
        this.appendLog(message);
      });
      await appState.addHost(host);
      Logger.info(`${TAG} 配对成功：${host.name} ${host.instanceId}`);
      toast('配对成功');
      this.nav.pop();
    } catch (err) {
      this.error = errorText(err);
      this.appendLog(`失败：${this.error}`);
      Logger.warn(`${TAG} 配对失败：${this.error}`);
    } finally {
      this.pairing = false;
    }
  }

  // ------------------------------------------------------------ 视图

  @Builder
  topBar() {
    Row() {
      SymbolGlyph(Icons.back)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('返回')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.nav.pop();
        })
      Text('扫码配对')
        .fontSize(Theme.fontTitle)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ left: Theme.gapSm })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gapSm, right: Theme.gutter })
  }

  @Builder
  qrSummary() {
    Column() {
      Text(this.qrName.length > 0 ? this.qrName : '未命名电脑')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .width('100%')
      Text(`instanceId：${this.qrInstanceId}`)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 4 })
      Text(`可用连接入口：${this.entryCount} 个`)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .width('100%')
        .margin({ top: 2 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  @Builder
  logCard() {
    Column() {
      Text('配对进度')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .width('100%')
      if (this.log.length === 0) {
        Text(this.pairing ? '正在准备…' : '还没有进度')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: 6 })
        if (!this.pairing) {
          Text('点上面的「扫描二维码」，或往下展开「手动粘贴配对链接」，握手过程会逐条显示在这里。')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .width('100%')
            .margin({ top: 4 })
        }
      } else {
        ForEach(this.log, (line: string, index: number) => {
          Text(line)
            .fontSize(Theme.fontTiny)
            .fontColor(index === this.log.length - 1 ? Theme.labelPrimary : Theme.labelTertiary)
            .width('100%')
            .margin({ top: 4 })
        }, (line: string, index: number) => `${index}|${line}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.markdownCodeBlock)
    .borderRadius(Theme.radiusLg)
  }

  @Builder
  errorCard() {
    Column() {
      Row() {
        SymbolGlyph(Icons.warning)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.stateErrorPrimary])
        Text('配对失败')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.stateErrorPrimary)
          .fontWeight(FontWeight.Medium)
          .margin({ left: 6 })
      }
      .width('100%')
      Text(this.error)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.stateErrorPrimary)
        .width('100%')
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 6 })
      Text('常见原因：二维码已过期或被用过、手机和电脑不在同一局域网、中转服务器不可达。可以重新在电脑端生成二维码再试。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .margin({ top: 6 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .border({ width: 1, color: Theme.stateErrorPrimary })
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

      Scroll() {
        Column() {
          Text('用手机里的「扫一扫」对准电脑上 DSH Pilot 的配对二维码。配对成功后，电脑上的会话会出现在首页。')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .width('100%')
            .margin({ bottom: 14 })

          Button(this.scanning ? '正在扫码…' : '扫描二维码')
            .type(ButtonType.Capsule)
            .width('100%')
            .height(46)
            .backgroundColor(Theme.brandPrimary)
            .fontColor(Theme.labelOnColor)
            .enabled(!this.scanning && !this.pairing)
            .onClick(() => {
              this.scan();
            })

          // 设备名：可改，写进宿主侧的设备列表
          Text('设备名称')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .width('100%')
            .margin({ top: 16, bottom: 6 })
          TextInput({ text: this.deviceName, placeholder: FALLBACK_DEVICE_NAME })
            .height(44)
            .backgroundColor(Theme.bgLayer3)
            .fontColor(Theme.labelPrimary)
            .placeholderColor(Theme.labelTertiary)
            .borderRadius(Theme.radiusMd)
            .onChange((value: string) => {
              this.deviceName = value;
            })

          if (this.raw.length > 0) {
            Column() {
              this.qrSummary()
            }
            .width('100%')
            .margin({ top: 14 })

            Button(this.pairing ? '配对中…' : '开始配对')
              .type(ButtonType.Capsule)
              .width('100%')
              .height(46)
              .backgroundColor(Theme.stateSuccessPrimary)
              .fontColor(Theme.labelOnColor)
              .enabled(!this.pairing)
              .margin({ top: 12 })
              .onClick(() => {
                this.pair();
              })
          }

          if (this.pairing) {
            Row() {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(Theme.brandPrimary)
              Text('正在与电脑握手，请不要退出…')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelSecondary)
                .margin({ left: 8 })
            }
            .width('100%')
            .margin({ top: 12 })
          }

          if (this.log.length > 0) {
            Column() {
              this.logCard()
            }
            .width('100%')
            .margin({ top: 12 })
          }

          if (this.error.length > 0) {
            Column() {
              this.errorCard()
            }
            .width('100%')
            .margin({ top: 12 })
          }

          // 手动粘贴
          Row() {
            Text(this.manualOpen ? '收起手动粘贴' : '手动粘贴配对链接')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.brandPrimary)
          }
          .width('100%')
          .constraintSize({ minHeight: Theme.touchTarget })
          .alignItems(VerticalAlign.Center)
          .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.manualOpen = !this.manualOpen;
          })

          if (this.manualOpen) {
            Text('模拟器或相机不可用时，把电脑上的 dshpair:// 链接整段复制进来。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .width('100%')
              .margin({ bottom: 6 })
            TextArea({ text: this.manualText, placeholder: 'dshpair://...' })
              .height(110)
              .width('100%')
              .backgroundColor(Theme.bgLayer3)
              .fontColor(Theme.labelPrimary)
              .placeholderColor(Theme.labelTertiary)
              .borderRadius(Theme.radiusMd)
              .onChange((value: string) => {
                this.manualText = value;
              })
            Button('解析链接')
              .type(ButtonType.Capsule)
              .width('100%')
              .height(42)
              .backgroundColor(Theme.bgLayer3)
              .fontColor(Theme.labelPrimary)
              .margin({ top: 10 })
              .onClick(() => {
                this.acceptRaw(this.manualText);
              })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 32 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}