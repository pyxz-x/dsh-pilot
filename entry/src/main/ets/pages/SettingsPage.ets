import { promptAction } from '@kit.ArkUI';
import { bundleManager } from '@kit.AbilityKit';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Appearance, MODE_SYSTEM, MODE_LIGHT, MODE_DARK } from '../common/Appearance';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import { HostProfile } from '../model/Host';
import { Parse, StatusInfo } from '../model/Session';
import { HostStore } from '../store/HostStore';
import { connectionService, ConnectionSnapshot, RouteCandidate } from '../service/ConnectionService';
import { Permission, PermissionDenial } from '../service/Permission';

const TAG = 'SettingsPage';
const DAY_MS: number = 86400000;

function toast(message: string): void {
  promptAction.showToast({ message: message, duration: 2500 });
}

function errorText(err: Object): string {
  const denial: PermissionDenial | undefined = Permission.fromError(err);
  if (denial !== undefined) {
    return Permission.explain(denial);
  }
  if (err instanceof Error) {
    const text: string = err.message;
    return text.length > 0 ? text : '未知错误';
  }
  return String(err);
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

/** 时间戳 → YYYY-MM-DD HH:mm（本地时区）。 */
function formatDateTime(ms: number): string {
  if (ms <= 0) {
    return '—';
  }
  const d: Date = new Date(ms);
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

/** 凭据剩余有效期文案。 */
function remainText(expiresAt: number, now: number): string {
  if (expiresAt <= 0) {
    return '无有效期限制';
  }
  const diff: number = expiresAt - now;
  if (diff <= 0) {
    return '已过期';
  }
  const days: number = Math.floor(diff / DAY_MS);
  if (days >= 1) {
    return `剩余 ${days} 天`;
  }
  const hours: number = Math.floor(diff / 3600000);
  if (hours >= 1) {
    return `剩余 ${hours} 小时`;
  }
  return `剩余 ${Math.floor(diff / 60000)} 分钟`;
}

/**
 * 设置页：当前宿主、已配对宿主、诊断、关于。
 * 主控用 NavDestination 包住并隐藏标题栏，这里自己画顶部栏（左侧返回）。
 */
@Component
export struct SettingsPage {
  nav: NavPathStack = new NavPathStack();

  @State hostName: string = '';
  @State instanceId: string = '';
  @State urls: string[] = [];
  @State platform: string = '';
  @State pairedAt: number = 0;
  @State expiresAt: number = 0;
  @State relayUrl: string = '';

  @State hostIds: string[] = [];
  @State hostTitles: string[] = [];
  @State activeId: string = '';

  @State statusLines: string[] = [];
  @State busy: string = '';
  @State version: string = '1.0.0';
  @State nowMs: number = Date.now();
  /** 连接线路诊断：候选、选中的那条、是否正在探测、以及 /connection-info 的原始错误。 */
  @State routes: RouteCandidate[] = [];
  @State bestRoute: string = '';
  @State probing: boolean = false;
  @State routeNote: string = '';
  /** 外观偏好：system / light / dark。颜色都是资源，切完界面自己跟着变，不用刷新数据。 */
  @State appearance: string = Appearance.current();

  aboutToAppear(): void {
    this.reload();
    this.readVersion();
    this.probeRoutes();
    this.startRouteWatch();
  }

  /**
   * 设置页可见期间每 45 秒刷一次线路（宿主地址集合可能变）。
   *
   * 定时器由 connectionService 持有，aboutToDisappear 里的 stop() 负责清掉；
   * 页面不持有 timer，避免销毁后回调还在往不可见页面上写 @State。
   */
  private startRouteWatch(): void {
    const host: HostProfile | undefined = appState.activeHost();
    const client = appState.api?.raw;
    if (host === undefined || client === undefined) {
      return;
    }
    connectionService.startAuto(host, client, (snap: ConnectionSnapshot) => {
      this.routes = snap.candidates;
      this.bestRoute = snap.bestUrl;
    });
  }

  aboutToDisappear(): void {
    connectionService.stop();
  }

  // ------------------------------------------------------------ 数据

  private reload(): void {
    this.nowMs = Date.now();
    const host: HostProfile | undefined = appState.activeHost();
    if (host === undefined) {
      this.hostName = '';
      this.instanceId = '';
      this.urls = [];
      this.platform = '';
      this.pairedAt = 0;
      this.expiresAt = 0;
      this.relayUrl = '';
    } else {
      this.hostName = host.name;
      this.instanceId = host.instanceId;
      this.platform = host.hostPlatform;
      this.pairedAt = host.pairedAt;
      this.expiresAt = host.credentialExpiresAt;
      this.relayUrl = host.relayUrl;
      const list: string[] = [];
      for (let i = 0; i < host.baseUrls.length; i++) {
        list.push(host.baseUrls[i]);
      }
      this.urls = list;
    }
    const titles: string[] = [];
    const ids: string[] = [];
    for (let i = 0; i < appState.hosts.length; i++) {
      const h: HostProfile = appState.hosts[i];
      titles.push(h.name.length > 0 ? h.name : '未命名宿主');
      ids.push(h.instanceId);
    }
    this.hostTitles = titles;
    this.hostIds = ids;
    this.activeId = appState.activeInstanceId;
  }

  private readVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName.length > 0) {
        this.version = info.versionName;
      }
    } catch (err) {
      Logger.warn(`${TAG} 读取版本号失败：${errorText(err)}`);
    }
  }

  // ------------------------------------------------------------ 动作

  private async testHealth(): Promise<void> {
    if (this.busy.length > 0) {
      return;
    }
    const client = appState.client;
    if (client === undefined) {
      toast('还没有配对任何电脑');
      return;
    }
    this.busy = 'health';
    try {
      const body: Record<string, Object> = await client.health();
      const name: string = Parse.str(body['name']);
      toast(name.length > 0 ? `连接正常：${name}` : '连接正常');
    } catch (err) {
      toast(`连接失败：${errorText(err)}`);
    } finally {
      this.busy = '';
    }
  }

  private async refreshStatus(): Promise<void> {
    if (this.busy.length > 0) {
      return;
    }
    const api = appState.api;
    if (api === undefined) {
      toast('还没有配对任何电脑');
      return;
    }
    this.busy = 'status';
    try {
      const st: StatusInfo = await api.status();
      const lines: string[] = [];
      lines.push(`名称：${st.name.length > 0 ? st.name : '—'}`);
      lines.push(`平台：${st.hostPlatform.length > 0 ? st.hostPlatform : '—'}`);
      lines.push(`中转：${st.relayUrl.length > 0 ? st.relayUrl : '未配置'}`);
      lines.push(`远程控制：${st.remoteEnabled ? '可用' : '关闭'}`);
      lines.push(`团队协作：${st.teamAvailable ? '可用' : '不可用'}`);
      lines.push(`凭据到期：${formatDateTime(st.credentialExpiresAt)}`);
      this.statusLines = lines;
      toast('状态已刷新');
    } catch (err) {
      toast(`刷新状态失败：${errorText(err)}`);
    } finally {
      this.busy = '';
    }
  }

  private switchHost(instanceId: string): void {
    if (instanceId.length === 0 || instanceId === appState.activeInstanceId) {
      return;
    }
    appState.selectHost(instanceId).then(() => {
      this.reload();
      this.statusLines = [];
      toast('已切换宿主');
    }).catch((err: Error) => {
      toast(`切换失败：${err.message}`);
    });
  }

  private confirmUnbind(instanceId: string, name: string): void {
    this.getUIContext().showAlertDialog({
      title: '解绑宿主',
      message: `解绑「${name}」会在电脑端吊销这台设备的凭据，之后需要重新扫码配对，确定吗？`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '解绑',
        fontColor: Theme.stateErrorPrimary,
        action: () => {
          this.unbind(instanceId);
        }
      }
    });
  }

  private async unbind(instanceId: string): Promise<void> {
    try {
      // 先让宿主吊销这台设备的凭据（失败只提示，不挡本地解绑）——
      // 否则电脑端凭据库里还留着一条仍然可用的记录。
      let revokeReason: string = '';
      let revoked: boolean = false;
      const api = appState.api;
      if (api !== undefined && instanceId === appState.activeInstanceId) {
        const result = await api.revokeSelf();
        revoked = result.ok;
        revokeReason = result.reason;
      }
      await appState.removeHost(instanceId);
      this.reload();
      this.statusLines = [];
      if (revoked) {
        toast('已在电脑端吊销并解绑');
      } else if (revokeReason.length > 0) {
        toast(`本机已解绑；电脑端凭据没吊销（${revokeReason}），请到电脑端手动移除`);
      } else {
        toast('已在本机解绑');
      }
      if (!appState.hasHost()) {
        this.nav.pop();
      }
    } catch (err) {
      toast(`解绑失败：${errorText(err)}`);
    }
  }

  private confirmClearAll(): void {
    this.getUIContext().showAlertDialog({
      title: '清除所有数据',
      message: '会删除本机保存的全部宿主、密钥与凭据，之后需要重新扫码配对。该操作不可撤销。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '全部清除',
        fontColor: Theme.stateErrorPrimary,
        action: () => {
          this.clearAll();
        }
      }
    });
  }

  private clearAll(): void {
    try {
      const empty: HostProfile[] = [];
      HostStore.save(empty);
      HostStore.setActive('');
      appState.hosts = empty;
      appState.activeInstanceId = '';
      appState.bindActive();
      this.reload();
      this.statusLines = [];
      toast('已清除所有数据');
      this.nav.pop();
    } catch (err) {
      toast(`清除失败：${errorText(err)}`);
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
      Text('设置')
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
  sectionTitle(title: string) {
    Text(title)
      .fontSize(Theme.fontSmall)
      .fontColor(Theme.labelTertiary)
      .width('100%')
      .margin({ top: Theme.gapLg, bottom: Theme.gapSm })
  }

  @Builder
  infoRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .width(76)
      Text(value.length > 0 ? value : '—')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .margin({ top: 6 })
  }

  @Builder
  monoRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .width(76)
      Text(value.length > 0 ? value : '—')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .fontFamily('monospace')
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .margin({ top: 6 })
  }

  @Builder
  currentHostCard() {
    Column() {
      if (this.instanceId.length === 0) {
        Text('还没有配对电脑')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .width('100%')
        Text('配对后这里会显示宿主名称、instanceId 与凭据剩余时间。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: 4 })
        Button('扫描二维码配对')
          .type(ButtonType.Capsule)
          .width('100%')
          .height(42)
          .backgroundColor(Theme.brandPrimary)
          .fontColor(Theme.labelOnColor)
          .margin({ top: 12 })
          .onClick(() => {
            this.nav.pushPathByName('pair', '');
          })
      } else {
        Text(this.hostName.length > 0 ? this.hostName : '未命名宿主')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .width('100%')
        this.monoRow('instanceId', this.instanceId)
        this.infoRow('平台', this.platform)
        this.infoRow('配对时间', formatDateTime(this.pairedAt))
        this.infoRow('中转地址', this.relayUrl)
        Row() {
          Text('凭据')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelSecondary)
            .width(76)
          Text(remainText(this.expiresAt, this.nowMs))
            .fontSize(Theme.fontSmall)
            .fontColor(this.expiresAt > 0 && this.nowMs > this.expiresAt ? Theme.stateErrorPrimary : Theme.stateSuccessPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .margin({ top: 6 })

        // 连接地址（可能有多条候选）
        Text('连接地址')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .width('100%')
          .margin({ top: 10 })
        if (this.urls.length === 0) {
          Text('—')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .width('100%')
            .margin({ top: 4 })
        } else {
          ForEach(this.urls, (url: string) => {
            Text(url)
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelSecondary)
              .fontFamily('monospace')
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 4 })
          }, (url: string) => url)
        }

        Row() {
          Button(this.busy === 'health' ? '测试中…' : '测试连接')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.bgLayer3)
            .fontColor(Theme.labelPrimary)
            .enabled(this.busy.length === 0)
            .onClick(() => {
              this.testHealth();
            })
          Button(this.busy === 'status' ? '刷新中…' : '刷新状态')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(Theme.bgLayer3)
            .fontColor(Theme.labelPrimary)
            .enabled(this.busy.length === 0)
            .margin({ left: 10 })
            .onClick(() => {
              this.refreshStatus();
            })
        }
        .width('100%')
        .margin({ top: 14 })

        if (this.statusLines.length > 0) {
          Column() {
            ForEach(this.statusLines, (line: string) => {
              Text(line)
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelSecondary)
                .width('100%')
                .margin({ top: 3 })
            }, (line: string) => line)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(10)
          .margin({ top: 10 })
          .backgroundColor(Theme.markdownCodeBlock)
          .borderRadius(Theme.radiusMd)
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  @Builder
  hostListCard() {
    Column() {
      if (this.hostIds.length === 0) {
        Text('还没有配对任何电脑')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .width('100%')
        Text('在上面的「当前宿主」里点「扫描二维码配对」，配对成功的电脑会列在这里。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: 4 })
      } else {
        ForEach(this.hostIds, (id: string, index: number) => {
          Row() {
            Column() {
              Text(index < this.hostTitles.length ? this.hostTitles[index] : '未命名宿主')
                .fontSize(Theme.fontBody)
                .fontColor(Theme.labelPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(`…${id.length > 6 ? id.substring(id.length - 6) : id}`)
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelTertiary)
                .fontFamily('monospace')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (id === this.activeId) {
              Text('当前')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.brandPrimary)
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(Theme.radiusMd)
                .backgroundColor(Theme.stateBusinessTertiary)
                .margin({ right: 8 })
            }
            Row() {
              Text('解绑')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.stateErrorPrimary)
            }
            .height(Theme.touchTarget)
            .padding({ left: Theme.gapSm, right: Theme.gapSm })
            .alignItems(VerticalAlign.Center)
            .accessibilityText('解绑该宿主')
            .onClick(() => {
              const name: string = index < this.hostTitles.length ? this.hostTitles[index] : '未命名宿主';
              this.confirmUnbind(id, name);
            })
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          }
          .width('100%')
          .constraintSize({ minHeight: Theme.rowHeight })
          .alignItems(VerticalAlign.Center)
          .padding({ top: Theme.gapSm, bottom: Theme.gapSm })
          .onClick(() => {
            this.switchHost(id);
          })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        }, (id: string) => id)
      }

      Button() {
        Row() {
          SymbolGlyph(Icons.add)
            .fontSize(Theme.iconSizeSm)
            .fontColor([Theme.labelPrimary])
          Text('再配一台电脑')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.labelPrimary)
            .margin({ left: Theme.gapXs })
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .type(ButtonType.Capsule)
      .width('100%')
      .height(40)
      .backgroundColor(Theme.bgLayer3)
      .margin({ top: 12 })
        .onClick(() => {
          this.nav.pushPathByName('pair', '');
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  /**
   * 外观：三选一（跟随系统 / 浅色 / 深色）。
   *
   * 颜色全部是资源（base 是浅色、dark 是深色），所以 Appearance.set 只做两件事：
   * 存偏好 + 切系统颜色模式；界面不需要任何重建/刷新逻辑。
   */
  @Builder
  appearanceRow(mode: string, label: string) {
    Row() {
      Text(label)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.appearance === mode) {
        SymbolGlyph(Icons.check)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.brandPrimary])
          .accessibilityText('已选中')
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      Appearance.set(mode);
      this.appearance = mode;
    })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
  }

  @Builder
  appearanceCard() {
    Column() {
      this.appearanceRow(MODE_SYSTEM, '跟随系统')
      Divider().color(Theme.borderL2)
      this.appearanceRow(MODE_LIGHT, '浅色')
      Divider().color(Theme.borderL2)
      this.appearanceRow(MODE_DARK, '深色')
      Text('跟随系统时，深浅色由系统设置决定；界面颜色全部走资源，切换即时生效。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .margin({ top: Theme.gapSm })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Theme.gapLg)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  /** 探测全部候选线路（局域网 → 直连 → IPv6 → 中转），并顺手拉一次 /connection-info。 */
  probeRoutes(): void {
    const host: HostProfile | undefined = appState.activeHost();
    if (host === undefined) {
      this.routeNote = '还没有配对任何电脑';
      return;
    }
    this.probing = true;
    this.routeNote = '';
    connectionService.probe(host).then((snap: ConnectionSnapshot) => {
      this.routes = snap.candidates;
      this.bestRoute = snap.bestUrl;
      this.probing = false;
      if (snap.bestUrl.length === 0) {
        this.routeNote = '所有线路都探测失败：确认电脑侧插件在运行、且手机与电脑在同一网络。';
      }
      const client = appState.api?.raw;
      if (client !== undefined) {
        connectionService.refreshInfo(client).then((more: ConnectionSnapshot) => {
          this.routes = more.candidates;
        }).catch((err: Error) => {
          Logger.warn(TAG, '刷新线路失败：' + err.message);
        });
      }
    }).catch((err: Error) => {
      this.probing = false;
      this.routeNote = err.message;
    });
  }

  @Builder
  routeRow(route: RouteCandidate) {
    Row() {
      Circle()
        .width(8)
        .height(8)
        .fill(route.ok ? Theme.stateSuccessPrimary : Theme.labelTertiary)
        .margin({ right: 14 })
      Column() {
        Text(route.url)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(route.ok
          ? `${route.transport} · ${route.latencyMs} ms · ${route.source}`
          : `${route.transport} · ${route.error.length > 0 ? route.error : '不可达'}`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 7, bottom: 7 })
  }

  @Builder
  routeCard() {
    Column() {
      Row() {
        Text('连接线路')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .layoutWeight(1)
        if (this.probing) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(Theme.brandPrimary)
        } else {
          Text('重新探测')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.brandPrimary)
            .height(Theme.touchTarget)
            .padding({ left: Theme.gapSm, right: Theme.gapSm })
            .textAlign(TextAlign.Center)
            .accessibilityText('重新探测线路')
            .stateStyles({ pressed: { .opacity(0.6) } })
            .onClick(() => {
              this.probeRoutes();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text('按「局域网 → 直连 → IPv6 → 中转」的顺序并发探测 /health，取最快的一条。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ top: 4 })

      if (this.bestRoute.length > 0) {
        Text(`当前最快：${this.bestRoute}`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.stateSuccessPrimary)
          .margin({ top: 6 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.routeNote.length > 0) {
        Text(this.routeNote)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.stateWarnPrimary)
          .margin({ top: 6 })
      }

      if (this.routes.length === 0 && !this.probing) {
        Text('点右上角「重新探测」看看手机能拨通哪条线。')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: 8 })
      } else {
        ForEach(this.routes, (route: RouteCandidate) => {
          this.routeRow(route)
        }, (route: RouteCandidate) => route.url)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  @Builder
  diagnoseCard() {
    Column() {
      Row() {
        Text('协议自检')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .layoutWeight(1)
        SymbolGlyph(Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
      }
      .width('100%')
      .constraintSize({ minHeight: Theme.rowHeight })
      .alignItems(VerticalAlign.Center)
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.nav.pushPathByName('selftest', '');
      })

      Divider()
        .color(Theme.borderL2)
        .margin({ top: 2, bottom: 2 })

      Row() {
        Column() {
          Text('清除所有数据')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.stateErrorPrimary)
          Text('删除已保存的宿主、密钥与凭据')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: Theme.rowHeight })
      .alignItems(VerticalAlign.Center)
      .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
      .onClick(() => {
        this.confirmClearAll();
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
  }

  @Builder
  aboutCard() {
    Column() {
      Row() {
        Text('DSH Pilot')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text(`v${this.version}`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
      }
      .width('100%')
      Text('把电脑上的 DSH 智能体会话搬到手机上。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .width('100%')
        .margin({ top: 6 })
      Text('配对走局域网直连或中转，消息端到端加密（协议 v2）。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .margin({ top: 4 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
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
          this.sectionTitle('当前宿主')
          this.currentHostCard()

          this.sectionTitle('已配对宿主')
          this.hostListCard()

          this.sectionTitle('外观')
          this.appearanceCard()

          this.sectionTitle('连接线路')
          this.routeCard()

          this.sectionTitle('诊断')
          this.diagnoseCard()

          this.sectionTitle('关于')
          this.aboutCard()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 36 })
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