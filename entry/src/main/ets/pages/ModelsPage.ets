import { promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { apiExtras, ModelCatalog, ModelRow, ChannelRow, ProviderRow, ChannelModelRow } from '../service/ApiExtras';

/** 一个 provider 下的模型分组（页面内自己聚合，服务层给的是平铺 items）。 */
interface ModelGroup {
  provider: string;
  providerName: string;
  rows: ModelRow[];
}

/** 推理档位弹层里的一行。 */
interface EffortRow {
  id: string;
  name: string;
}

function toast(message: string): void {
  promptAction.showToast({ message: message, duration: 2000 });
}

function errorText(err: Error): string {
  return err.message.length > 0 ? err.message : '未知错误';
}

/**
 * 模型页：可用模型（会话级切换）+ 渠道（本机 provider / 外部渠道）。
 *
 * 只读为主：切换模型走 /session/select-model；渠道的新增/编辑没有封装写接口，
 * 页面里只给一句「请在电脑端配置」，不自己编 API。
 */
const MODEL_PANE_LABELS: string[] = [];

@Component
export struct ModelsPage {
  nav: NavPathStack = new NavPathStack();
  sessionId: string = '';

  @State tab: number = 0;

  // ---------------------------------------------------------------- 模型 tab
  @State loading: boolean = true;
  @State error: string = '';
  @State groups: ModelGroup[] = [];
  @State currentProvider: string = '';
  @State currentModel: string = '';
  @State currentEffort: string = '';
  @State failures: string[] = [];
  @State sessionScoped: boolean = false;

  // 弹层：一个组件只能挂一个 bindSheet，用 sheetKind 分发，sheetOpen 做双向绑定
  @State sheetOpen: boolean = false;
  @State sheetKind: string = '';
  @State pickProvider: string = '';
  @State pickModel: string = '';
  @State pickLabel: string = '';
  @State effortRows: EffortRow[] = [];
  @State selecting: boolean = false;
  @State selectError: string = '';

  // ---------------------------------------------------------------- 渠道 tab
  @State chLoading: boolean = false;
  @State chError: string = '';
  @State providerRows: ProviderRow[] = [];
  @State channelRows: ChannelRow[] = [];

  // 探测模型
  @State discoverId: string = '';
  @State discoverLoading: boolean = false;
  @State discoverError: string = '';
  @State discoverRows: ChannelModelRow[] = [];

  // 删除确认
  @State deleteId: string = '';
  @State deleteName: string = '';
  @State deleting: boolean = false;
  @State deleteError: string = '';

  aboutToAppear(): void {
    this.loadCatalog();
  }

  // ================================================================ 数据

  loadCatalog(): void {
    this.loading = true;
    this.error = '';
    this.fetchCatalog()
      .then(() => {
        this.loading = false;
      })
      .catch((err: Error) => {
        this.error = errorText(err);
        this.loading = false;
      });
  }

  private async fetchCatalog(): Promise<void> {
    const cat: ModelCatalog = await apiExtras.modelCatalog(this.sessionId);
    this.groups = this.groupItems(cat.items);
    this.currentProvider = cat.currentProvider;
    this.currentModel = cat.currentModel;
    this.currentEffort = cat.currentEffort;
    this.failures = cat.failures;
    this.sessionScoped = cat.sessionScoped;
  }

  /** 平铺 items -> 按 provider 聚合（@State 数组整体赋新值）。 */
  private groupItems(items: ModelRow[]): ModelGroup[] {
    const out: ModelGroup[] = [];
    for (const row of items) {
      let idx: number = -1;
      for (let i = 0; i < out.length; i++) {
        if (out[i].provider === row.provider) {
          idx = i;
          break;
        }
      }
      if (idx < 0) {
        const fresh: ModelGroup = {
          provider: row.provider,
          providerName: row.providerName,
          rows: [row]
        };
        out.push(fresh);
      } else {
        out[idx].rows.push(row);
      }
    }
    return out;
  }

  loadChannels(): void {
    this.chLoading = true;
    this.chError = '';
    this.fetchChannels()
      .then(() => {
        this.chLoading = false;
      })
      .catch((err: Error) => {
        this.chError = errorText(err);
        this.chLoading = false;
      });
  }

  private async fetchChannels(): Promise<void> {
    const ps: ProviderRow[] = await apiExtras.providers();
    this.providerRows = ps;
    const cs: ChannelRow[] = await apiExtras.channels();
    this.channelRows = cs;
  }

  switchTab(next: number): void {
    this.tab = next;
    if (next === 1 && !this.chLoading && this.channelRows.length === 0 && this.providerRows.length === 0) {
      this.loadChannels();
    }
  }

  reloadCurrent(): void {
    if (this.tab === 0) {
      this.loadCatalog();
    } else {
      this.loadChannels();
    }
  }

  private isCurrent(row: ModelRow): boolean {
    return this.currentProvider === row.provider && this.currentModel === row.id;
  }

  private badgeColor(tone: string): ResourceColor {
    if (tone === 'success') {
      return Theme.stateSuccessPrimary;
    }
    if (tone === 'warn') {
      return Theme.stateWarnPrimary;
    }
    if (tone === 'danger') {
      return Theme.stateErrorPrimary;
    }
    if (tone === 'accent' || tone === 'info') {
      return Theme.brandPrimary;
    }
    return Theme.labelSecondary;
  }

  private badgeBg(tone: string): ResourceColor {
    if (tone === 'success') {
      return Theme.stateSuccessTertiary;
    }
    if (tone === 'warn') {
      return Theme.stateWarnTertiary;
    }
    if (tone === 'danger') {
      return Theme.stateErrorTertiary;
    }
    if (tone === 'accent' || tone === 'info') {
      return Theme.stateBusinessTertiary;
    }
    return Theme.bgLayer3;
  }

  // ================================================================ 切换模型

  tapModel(row: ModelRow): void {
    if (this.sessionId.length === 0) {
      toast('当前是全局目录，进入会话后才能切换模型');
      return;
    }
    if (row.effortIds.length === 0) {
      this.applySelect(row.provider, row.id, '');
      return;
    }
    const list: EffortRow[] = [];
    for (let i = 0; i < row.effortIds.length; i++) {
      const nm: string = i < row.effortNames.length ? row.effortNames[i] : row.effortIds[i];
      const item: EffortRow = { id: row.effortIds[i], name: nm };
      list.push(item);
    }
    this.effortRows = list;
    this.pickProvider = row.provider;
    this.pickModel = row.id;
    this.pickLabel = row.name.length > 0 ? row.name : row.id;
    this.selectError = '';
    this.openSheet('effort');
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  /** 半模态统一关闭入口：下滑关闭 / 取消 / 业务完成都走这里。 */
  private closeSheet(): void {
    const kind: string = this.sheetKind;
    this.sheetOpen = false;
    this.sheetKind = '';
    if (kind === 'effort') {
      this.selectError = '';
    } else if (kind === 'delete') {
      this.cancelDelete();
    }
  }

  applySelect(provider: string, model: string, effort: string): void {
    if (this.selecting) {
      return;
    }
    this.selecting = true;
    this.selectError = '';
    apiExtras.selectModel(this.sessionId, provider, model, effort)
      .then(() => {
        this.selecting = false;
        this.closeSheet();
        toast('已切换');
        this.loadCatalog();
      })
      .catch((err: Error) => {
        this.selecting = false;
        this.selectError = errorText(err);
      });
  }

  closeEffort(): void {
    this.closeSheet();
  }

  // ================================================================ 渠道动作

  runDiscover(row: ChannelRow): void {
    if (this.discoverLoading) {
      return;
    }
    animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
      this.discoverId = row.id;
      this.discoverRows = [];
    });
    this.discoverError = '';
    this.discoverLoading = true;
    apiExtras.discoverModels(row.id, row.protocol, row.baseUrl)
      .then((rows: ChannelModelRow[]) => {
        this.discoverRows = rows;
        this.discoverLoading = false;
      })
      .catch((err: Error) => {
        this.discoverError = errorText(err);
        this.discoverLoading = false;
      });
  }

  askDelete(row: ChannelRow): void {
    this.deleteId = row.id;
    this.deleteName = row.name;
    this.deleteError = '';
    this.openSheet('delete');
  }

  cancelDelete(): void {
    if (this.deleting) {
      return;
    }
    this.deleteId = '';
    this.deleteError = '';
    this.sheetOpen = false;
    this.sheetKind = '';
  }

  doDelete(): void {
    if (this.deleting) {
      return;
    }
    this.deleting = true;
    this.deleteError = '';
    apiExtras.deleteChannel(this.deleteId)
      .then(() => {
        this.deleting = false;
        this.closeSheet();
        toast('已删除渠道');
        this.loadChannels();
      })
      .catch((err: Error) => {
        this.deleting = false;
        this.deleteError = errorText(err);
      });
  }

  // ================================================================ 头部 / 结构

  @Builder
header() {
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
        Text('模型')
          .fontSize(Theme.fontTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
        Text(this.sessionScoped ? '会话级选择' : '全局目录')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: 1 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('刷新')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .height(Theme.touchTarget)
        .textAlign(TextAlign.Center)
        .padding({ left: 10, right: 10 })
        .accessibilityText('刷新')
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        .onClick(() => {
          this.reloadCurrent();
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: 6, right: 12 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: Theme.borderL2 })
  }

  @Builder
body() {
    this.paneBar()
    Column() {
      if (this.tab === 0) {
        this.modelsBody()
      } else {
        this.channelsBody()
      }
    }
    .width('100%')
    .layoutWeight(1)
  }


  /** 分区的切换条：自绘（SubTabBarStyle 在中文标签 + 固定 barHeight 下会把字压扁/盖住）。 */
  @Builder
  paneBar() {
    Row({ space: Theme.gapLg }) {
      ForEach(MODEL_PANE_LABELS, (label: string, index: number) => {
        Text(label)
          .fontSize(Theme.fontSmall)
          .fontWeight(this.tab === index ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.tab === index ? Theme.labelPrimary : Theme.labelSecondary)
          .maxLines(1)
          .padding({ left: 2, right: 2, top: 6, bottom: 6 })
          .border({ width: { bottom: 2 }, color: this.tab === index ? Theme.brandPrimary : Color.Transparent })
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.switchTab(index);
          })
      }, (label: string) => label)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm })
  }

  // ================================================================ 可用模型

  @Builder
modelsBody() {
    Column() {
      if (this.loading) {
        this.hint('加载中…')
      } else if (this.error.length > 0) {
        this.errorBlock(this.error, true)
      } else {
        List() {
          if (this.failures.length > 0) {
            ListItem() {
              this.failureBlock()
            }
          }
          if (this.groups.length === 0) {
            ListItem() {
              this.emptyBlock('暂无可用模型', '宿主没有返回模型列表；确认已配置好 provider，或稍后重新加载。', '重新加载', () => {
                this.loadCatalog();
              })
            }
          }
          ForEach(this.groups, (g: ModelGroup) => {
            ListItem() {
              this.groupBlock(g)
            }
          }, (g: ModelGroup) => g.provider)
          ListItem() {
            this.noteBlock(this.sessionId.length > 0
              ? '点模型卡片切换；有推理档位的模型会先让你选档位。会话正在跑时切换可能被宿主拒绝（409）。'
              : '还没有绑定会话，这里展示的是全局模型目录，无法切换。')
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: Theme.gutter, right: Theme.gutter })
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
groupBlock(group: ModelGroup) {
    Column() {
      Row() {
        Text(group.providerName.length > 0 ? group.providerName : group.provider)
          .fontSize(Theme.fontSmall)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelSecondary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${group.rows.length}`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
      }
      .width('100%')
      .margin({ top: 14, bottom: 2 })
      .alignItems(VerticalAlign.Center)
      ForEach(group.rows, (row: ModelRow) => {
        this.modelCard(row)
      }, (row: ModelRow) => row.provider + '/' + row.id)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
modelCard(row: ModelRow) {
    Row() {
      Column() {
        Row() {
          Text(row.name.length > 0 ? row.name : row.id)
            .fontSize(Theme.fontBody)
            .fontColor(this.isCurrent(row) ? Theme.brandPrimary : Theme.labelPrimary)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (row.badge.length > 0) {
            Text(row.badge)
              .fontSize(Theme.fontTiny)
              .fontColor(this.badgeColor(row.badgeTone))
              .backgroundColor(this.badgeBg(row.badgeTone))
              .borderRadius(6)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .margin({ left: 6 })
          }
          if (this.isCurrent(row)) {
            SymbolGlyph(Icons.check)
              .fontSize(Theme.iconSizeSm)
              .fontColor([Theme.brandPrimary])
              .margin({ left: 6 })
              .accessibilityText('当前选中')
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        if (row.description.length > 0) {
          Text(row.description)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .margin({ top: 3 })
        }
        Row() {
          Text(row.id)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelSecondary)
            .fontFamily('monospace')
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (row.effortIds.length > 0) {
            Text(`${row.effortIds.length} 档推理`)
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .margin({ left: 6 })
          }
          if (this.isCurrent(row) && this.currentEffort.length > 0) {
            Text(this.currentEffort)
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.brandPrimary)
              .margin({ left: 6 })
          }
        }
        .width('100%')
        .margin({ top: 4 })
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(this.isCurrent(row) ? Theme.bgLayer2 : Theme.bgLayer1)
    .borderRadius(Theme.radiusMd)
    .border({ width: { left: 3 }, color: this.isCurrent(row) ? Theme.brandPrimary : Theme.bgLayer2 })
    .margin({ top: 6 })
    .constraintSize({ minHeight: Theme.rowHeight })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.tapModel(row);
    })
  }

  @Builder
failureBlock() {
    Column() {
      ForEach(this.failures, (f: string) => {
        Text(f)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.stateWarnPrimary)
          .width('100%')
          .margin({ top: 2 })
      }, (f: string) => f)
    }
    .width('100%')
    .padding(10)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 10 })
    .alignItems(HorizontalAlign.Start)
  }

  // ================================================================ 渠道

  @Builder
channelsBody() {
    Column() {
      if (this.chLoading) {
        this.hint('加载中…')
      } else if (this.chError.length > 0) {
        this.errorBlock(this.chError, false)
      } else {
        List() {
          ListItem() {
            this.sectionTitle('本机渠道')
          }
          if (this.providerRows.length === 0) {
            ListItem() {
              this.emptyBlock('暂无本机渠道', '宿主没有返回本机可用的模型渠道；确认电脑端已经配置好 provider。', '重新加载', () => {
                this.loadChannels();
              })
            }
          }
          ForEach(this.providerRows, (p: ProviderRow) => {
            ListItem() {
              this.providerCard(p)
            }
          }, (p: ProviderRow) => p.provider)
          ListItem() {
            this.sectionTitle('外部渠道')
          }
          if (this.channelRows.length === 0) {
            ListItem() {
              this.emptyBlock('暂无外部渠道', '还没有添加外部渠道；新增渠道需要在电脑端配置。', '重新加载', () => {
                this.loadChannels();
              })
            }
          }
          ForEach(this.channelRows, (c: ChannelRow) => {
            ListItem() {
              this.channelCard(c)
            }
          }, (c: ChannelRow) => c.id)
          ListItem() {
            this.noteBlock('新增渠道请在电脑端配置。手机端还没有封装渠道写接口，这里只做查看、探测和删除。')
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: Theme.gutter, right: Theme.gutter })
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
sectionTitle(title: string) {
    Text(title)
      .fontSize(Theme.fontSmall)
      .fontWeight(FontWeight.Medium)
      .fontColor(Theme.labelSecondary)
      .width('100%')
      .margin({ top: 14, bottom: 2 })
  }

  @Builder
providerCard(p: ProviderRow) {
    Row() {
      Circle()
        .width(8)
        .height(8)
        .fill(p.active ? Theme.stateSuccessPrimary : Theme.labelTertiary)
        .margin({ right: 8 })
      Column() {
        Text(p.displayName.length > 0 ? p.displayName : p.provider)
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(p.provider)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .fontFamily('monospace')
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text(p.active ? '启用' : '停用')
        .fontSize(Theme.fontTiny)
        .fontColor(p.active ? Theme.stateSuccessPrimary : Theme.labelTertiary)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6 })
    .constraintSize({ minHeight: Theme.rowHeight })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
channelCard(c: ChannelRow) {
    Column() {
      Row() {
        Text(c.name.length > 0 ? c.name : c.id)
          .fontSize(Theme.fontBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(c.active ? '启用' : '停用')
          .fontSize(Theme.fontTiny)
          .fontColor(c.active ? Theme.stateSuccessPrimary : Theme.labelTertiary)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      Text(`${c.source.length > 0 ? c.source : '未知来源'} · ${c.protocol.length > 0 ? c.protocol : '未知协议'}`)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .width('100%')
        .margin({ top: 3 })
      Text(c.baseUrl.length > 0 ? c.baseUrl : '（没有 baseUrl）')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 2 })
      Row() {
        Text(`${c.models.length} 个模型`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .layoutWeight(1)
        if (c.importable) {
          Text('可导入')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.brandPrimary)
            .margin({ left: 6 })
        }
      }
      .width('100%')
      .margin({ top: 2 })
      .alignItems(VerticalAlign.Center)
      Row() {
        Text(this.discoverId === c.id && this.discoverLoading ? '探测中…' : '探测模型')
          .fontSize(Theme.fontSmall)
          .fontColor(this.discoverLoading ? Theme.labelTertiary : Theme.brandPrimary)
          .height(Theme.touchTarget)
          .textAlign(TextAlign.Center)
          .padding({ right: 16 })
          .accessibilityText('探测模型')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.runDiscover(c);
          })
        Text('删除')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.stateErrorPrimary)
          .height(Theme.touchTarget)
          .textAlign(TextAlign.Center)
          .padding({ left: 4, right: 4 })
          .accessibilityText('删除渠道')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.askDelete(c);
          })
      }
      .width('100%')
      .margin({ top: 4 })
      .alignItems(VerticalAlign.Center)
      if (this.discoverId === c.id) {
        if (this.discoverLoading) {
          Text('正在向宿主探测…')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelSecondary)
            .width('100%')
            .margin({ top: 4 })
        } else if (this.discoverError.length > 0) {
          Text(this.discoverError)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.stateErrorPrimary)
            .width('100%')
            .margin({ top: 4 })
        } else if (this.discoverRows.length === 0) {
          Text('没有探测到模型')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .width('100%')
            .margin({ top: 4 })
        } else {
          Column() {
            ForEach(this.discoverRows, (m: ChannelModelRow) => {
              Text(m.name.length > 0 ? m.name : m.id)
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelSecondary)
                .fontFamily('monospace')
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: 3 })
            }, (m: ChannelModelRow) => m.id)
          }
          .width('100%')
          .padding({ top: 4, bottom: 2 })
          .alignItems(HorizontalAlign.Start)
        }
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusMd)
    .margin({ top: 6 })
    .constraintSize({ minHeight: Theme.rowHeight })
    .alignItems(HorizontalAlign.Start)
  }

  // ================================================================ 通用块

  /** 空态：一句话说明 + 一个可点的下一步动作。 */
  @Builder
emptyBlock(title: string, desc: string, actionLabel: string, action: () => void) {
    Column() {
      Text(title)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .width('100%')
        .textAlign(TextAlign.Center)
      Text(desc)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ top: 6 })
      Text(actionLabel)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .height(Theme.touchTarget)
        .textAlign(TextAlign.Center)
        .padding({ left: 12, right: 12 })
        .margin({ top: 6 })
        .accessibilityText(actionLabel)
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        .onClick(() => {
          action();
        })
    }
    .width('100%')
    .padding({ top: 32, bottom: 24 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
hint(text: string) {
    Text(text)
      .fontSize(Theme.fontSmall)
      .fontColor(Theme.labelSecondary)
      .width('100%')
      .textAlign(TextAlign.Center)
      .padding({ top: 36, bottom: 20 })
  }

  @Builder
errorBlock(message: string, isModelTab: boolean) {
    Column() {
      Text(message)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.stateErrorPrimary)
        .width('100%')
      Text('重试')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .margin({ top: 12 })
        .height(Theme.touchTarget)
        .textAlign(TextAlign.Center)
        .padding({ left: 12, right: 12 })
        .accessibilityText('重试')
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        .onClick(() => {
          if (isModelTab) {
            this.loadCatalog();
          } else {
            this.loadChannels();
          }
        })
    }
    .width('100%')
    .padding({ top: 24 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
noteBlock(text: string) {
    Text(text)
      .fontSize(Theme.fontTiny)
      .fontColor(Theme.labelTertiary)
      .width('100%')
      .margin({ top: 16, bottom: 24 })
  }

  // ================================================================ 弹层

  @Builder
effortSheet() {
    Column() {
        Text('选择推理档位')
          .fontSize(Theme.fontTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
        Text(this.pickLabel)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: 4 })
        List() {
          ForEach(this.effortRows, (e: EffortRow) => {
            ListItem() {
              Row() {
                Text(e.name.length > 0 ? e.name : e.id)
                  .fontSize(Theme.fontBody)
                  .fontColor(Theme.labelPrimary)
                  .layoutWeight(1)
                if (this.currentEffort === e.id) {
                  Text('当前')
                    .fontSize(Theme.fontTiny)
                    .fontColor(Theme.brandPrimary)
                }
              }
              .width('100%')
              .padding({ left: 4, right: 4, top: 11, bottom: 11 })
              .constraintSize({ minHeight: 48 })
              .alignItems(VerticalAlign.Center)
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.applySelect(this.pickProvider, this.pickModel, e.id);
              })
            }
          }, (e: EffortRow) => e.id)
        }
        .width('100%')
        .height(190)
        .margin({ top: 8 })
        .edgeEffect(EdgeEffect.Spring)
        if (this.selectError.length > 0) {
          Text(this.selectError)
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.stateErrorPrimary)
            .width('100%')
            .margin({ top: 8 })
        }
        Row() {
          Text('取消')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .height(Theme.touchTarget)
            .textAlign(TextAlign.Center)
            .padding({ left: 12, right: 12 })
            .accessibilityText('取消')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.closeEffort();
            })
          Text(this.selecting ? '切换中…' : '直接切换（默认档）')
            .fontSize(Theme.fontSmall)
            .fontColor(this.selecting ? Theme.labelTertiary : Theme.brandPrimary)
            .height(Theme.touchTarget)
            .textAlign(TextAlign.Center)
            .padding({ left: 12, right: 12 })
            .accessibilityText('直接切换（默认档）')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.applySelect(this.pickProvider, this.pickModel, '');
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .margin({ top: 6 })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapLg })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
deleteSheet() {
    Column() {
        Text('删除渠道')
          .fontSize(Theme.fontTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
        Text(`确定删除「${this.deleteName.length > 0 ? this.deleteName : this.deleteId}」？删除后要在电脑端重新配置。`)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .width('100%')
          .margin({ top: 8 })
        if (this.deleteError.length > 0) {
          Text(this.deleteError)
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.stateErrorPrimary)
            .width('100%')
            .margin({ top: 8 })
        }
        Row() {
          Text('取消')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .height(Theme.touchTarget)
            .textAlign(TextAlign.Center)
            .padding({ left: 12, right: 12 })
            .accessibilityText('取消')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.cancelDelete();
            })
          Text(this.deleting ? '删除中…' : '删除')
            .fontSize(Theme.fontSmall)
            .fontColor(this.deleting ? Theme.labelTertiary : Theme.stateErrorPrimary)
            .height(Theme.touchTarget)
            .textAlign(TextAlign.Center)
            .padding({ left: 12, right: 12 })
            .accessibilityText('删除渠道')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.doDelete();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .margin({ top: 12 })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapLg })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
sheetBody() {
    if (this.sheetKind === 'effort') {
      this.effortSheet()
    } else if (this.sheetKind === 'delete') {
      this.deleteSheet()
    }
  }

  // ================================================================ build

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景层：铺到状态栏 / 手势条下面；真正的内容保持默认安全区避让
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.header()
        this.body()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Theme.bgBase)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
    .bindSheet($$this.sheetOpen, this.sheetBody(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      onDisappear: () => {
        this.closeSheet();
      }
    })
  }
}