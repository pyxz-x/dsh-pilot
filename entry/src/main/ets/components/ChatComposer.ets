/**
 * 底部对话框（composer）：仿 DSH Harness 的 ui-conversation/skeleton/InputBar，
 * 并按安卓版补齐「+」菜单：图片、文件、命令、计划模式、权限模式，以及 @ 引用。
 *
 * 对齐点（数值取自 DSH 的 InputBar.module.css）：
 *  - 外层只有左右留白，卡片自己圆角 28（--dsw-radius-panel）；
 *  - 卡片里上边是输入区（min-height 36、内距 4/8/0/14，字号 14/行高 24），
 *    下边是工具行（内距 2/8/6、左右分布、间隔 12）；
 *  - 工具行左侧是「+」（28 圆、底 Specific.selector）、「计划」chip、「权限」chip；
 *    右侧（margin-left:auto）是模型 Select（13/20/500、高 28、圆角 8、透明底 + 尾部 chevron）
 *    与发送圆钮（DSH 的 .primary：34 圆、蓝底、白箭头、禁用时 0.4 不透明度）。
 *
 * ArkUI 没有「高度自适应且限行」的现成控件，所以用 TextArea + constraintSize 的
 * maxHeight 做视觉上限（约 6 行），超过就内部滚动。
 */
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { util } from '@kit.ArkTS';
import { promptAction } from '@kit.ArkUI';
import { Specific, Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import { ApiFiles } from '../service/ApiFiles';
import { ModelChoice } from '../model/Session';
import {
  ApiComposer, CommandItem, FileRefItem, PermissionPreset, PermissionState
} from '../service/ApiComposer';

const TAG = 'ChatComposer';

/** 把候选路径截成人看得懂的一行。 */
function shortPath(path: string): string {
  const parts: string[] = path.split('/');
  if (parts.length <= 3) {
    return path;
  }
  return `…/${parts[parts.length - 2]}/${parts[parts.length - 1]}`;
}

/** 预设名的短标签：「只读（read-only）」→「只读」。 */
function shortLabel(text: string): string {
  const cut: number = text.indexOf('（');
  if (cut > 0) {
    return text.slice(0, cut);
  }
  return text;
}

/** 由文件名猜媒体类型（宿主只要 image/*）。 */
function mediaTypeOf(name: string): string {
  const dot = name.lastIndexOf('.');
  const ext = dot >= 0 ? name.slice(dot + 1).toLowerCase() : '';
  if (ext === 'jpg' || ext === 'jpeg') {
    return 'image/jpeg';
  }
  if (ext === 'webp') {
    return 'image/webp';
  }
  if (ext === 'heic' || ext === 'heif') {
    return 'image/heic';
  }
  if (ext === 'gif') {
    return 'image/gif';
  }
  return 'image/png';
}

/** uri 末尾那段就是文件名。 */
function nameOfUri(uri: string): string {
  const cut = uri.lastIndexOf('/');
  return cut >= 0 ? uri.slice(cut + 1) : uri;
}

@Component
export struct ChatComposer {
  /** 本轮是否在跑：跑的时候发送键变「停止」。 */
  @Prop running: boolean = false;
  /** 宿主队列里排着的用户消息条数。 */
  @Prop queueCount: number = 0;
  /** 没配对/流断开时禁用输入。 */
  @Prop disabled: boolean = false;
  /** 当前会话选中的模型名；空串时 chip 显示「选择模型」。 */
  @Prop modelLabel: string = '';
  /** 当前会话 id：命令目录、计划模式、@ 引用都要它。 */
  @Prop sessionId: string = '';
  /** 输入卡上方那条 22vp 统计行（DSH `.dock` 的 StatsPills：用量 / 缓存）；空串只留空占位，
   *  这样读数到达时输入卡不会被顶高（DSH `InputBar.module.css` 的 `.dock{min-height:22px}`）。 */
  @Prop statsLine: string = '';

  /** 发送：文本与客户端消息 id 一起交给页面（页面负责乐观插入与失败标记）。 */
  onSend: (text: string, clientMessageId: string) => void = () => {
  };
  /** 发一条带图片的消息（图片已转成 base64）。 */
  onSendImage: (text: string, mediaType: string, base64: string, clientMessageId: string) => void = () => {
  };
  /** 停止本轮。 */
  onStop: () => void = () => {
  };
  /** 请求打开模型选择面板（长按模型下拉时用，里面还有推理档位）。 */
  onPickModel: () => void = () => {
  };
  /** 模型清单：DSH 的 .select 就在工具行里内联展开，不再弹面板。 */
  models: ModelChoice[] = [];
  /** 选中某个模型：页面负责去调宿主。 */
  onPickModelAt: (provider: string, model: string) => void = () => {
  };

  @State text: string = '';

  // ---------------------------------------------------------------- 抽屉与面板
  @State sheetOpen: boolean = false;
  @State sheetKind: string = '';
  @State busy: boolean = false;
  @State note: string = '';

  // 命令面板
  @State commands: CommandItem[] = [];
  @State commandsLoading: boolean = false;

  // 权限模式
  @State permCurrent: string = '';
  @State permRevision: number = 0;
  @State permPresets: PermissionPreset[] = [];
  @State permLoading: boolean = false;

  // 计划模式
  @State planActive: boolean = false;

  // 待发送的图片
  @State imageB64: string = '';
  @State imageType: string = '';
  @State imageName: string = '';

  // @ 引用
  @State refQuery: string = '';
  @State fileRefs: FileRefItem[] = [];
  @State refLoading: boolean = false;

  private composer(): ApiComposer | undefined {
    const api = appState.api;
    return api === undefined ? undefined : new ApiComposer(api.raw);
  }

  private filesApi(): ApiFiles | undefined {
    const api = appState.api;
    return api === undefined ? undefined : new ApiFiles(api.raw);
  }

  private toastLine(message: string): void {
    this.note = message;
    promptAction.showToast({ message: message, duration: 2200 });
  }

  /** 和安卓版一致的 id 形状：c_<时间戳>_<随机>，宿主用它做回执对号。 */
  private newClientMessageId(): string {
    const rand = Math.floor(Math.random() * 1000000);
    return `c_${Date.now()}_${rand}`;
  }

  private canSend(): boolean {
    return !this.disabled && (this.text.trim().length > 0 || this.imageB64.length > 0);
  }

  private submit(): void {
    if (!this.canSend()) {
      return;
    }
    const body = this.text.trim();
    const id = this.newClientMessageId();
    if (this.imageB64.length > 0) {
      const mediaType: string = this.imageType.length > 0 ? this.imageType : 'image/png';
      const base64: string = this.imageB64;
      this.text = '';
      this.imageB64 = '';
      this.imageType = '';
      this.imageName = '';
      this.onSendImage(body, mediaType, base64, id);
      return;
    }
    this.text = '';
    this.onSend(body, id);
  }

  // ---------------------------------------------------------------- 面板动作

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.note = '';
    this.sheetOpen = true;
    if (kind === 'command') {
      this.loadCommands();
    } else if (kind === 'permission') {
      this.loadPermission();
    } else if (kind === 'ref') {
      this.loadRefs();
    }
  }

  private loadCommands(): void {
    const composer = this.composer();
    if (composer === undefined || this.sessionId.length === 0) {
      return;
    }
    this.commandsLoading = true;
    composer.commands(this.sessionId).then((items: CommandItem[]) => {
      this.commands = items;
      this.commandsLoading = false;
    }).catch((err: Error) => {
      this.commands = [];
      this.commandsLoading = false;
      Logger.warn(TAG, `拉命令目录失败：${err.message}`);
    });
  }

  private loadPermission(): void {
    const composer = this.composer();
    if (composer === undefined) {
      return;
    }
    this.permLoading = true;
    composer.permissionState().then((state: PermissionState) => {
      this.permCurrent = state.current;
      this.permRevision = state.revision;
      this.permPresets = state.presets;
      this.permLoading = false;
    }).catch((err: Error) => {
      this.permLoading = false;
      this.toastLine(`读权限模式失败：${err.message}`);
    });
  }

  private loadPlan(): void {
    const composer = this.composer();
    if (composer === undefined || this.sessionId.length === 0) {
      return;
    }
    composer.planState(this.sessionId).then((state) => {
      this.planActive = state.active;
    }).catch((err: Error) => {
      Logger.warn(TAG, `读计划模式失败：${err.message}`);
    });
  }

  private loadRefs(): void {
    const composer = this.composer();
    if (composer === undefined || this.sessionId.length === 0) {
      return;
    }
    this.refLoading = true;
    composer.fileReferences(this.sessionId, this.refQuery).then((items: FileRefItem[]) => {
      this.fileRefs = items;
      this.refLoading = false;
    }).catch((err: Error) => {
      this.fileRefs = [];
      this.refLoading = false;
      Logger.warn(TAG, `拉文件引用失败：${err.message}`);
    });
  }

  private insertCommand(name: string): void {
    this.text = `${this.text.length > 0 ? this.text : ''}/${name} `;
    this.sheetOpen = false;
    this.sheetKind = '';
  }

  private insertRef(path: string): void {
    this.text = `${this.text}@${path} `;
    this.sheetOpen = false;
    this.sheetKind = '';
  }

  private togglePlan(): void {
    const on: boolean = !this.planActive;
    // 计划模式的开关就是一条 slash 命令（与安卓版一致：/plan 与 /plan off）。
    const id = this.newClientMessageId();
    this.planActive = on;
    this.sheetOpen = false;
    this.sheetKind = '';
    this.onSend(on ? '/plan' : '/plan off', id);
  }

  private selectPreset(preset: PermissionPreset): void {
    const composer = this.composer();
    if (composer === undefined) {
      return;
    }
    this.busy = true;
    composer.selectPermissionPreset(preset.name, this.permRevision).then(() => {
      this.permCurrent = preset.name;
      this.busy = false;
      this.sheetOpen = false;
      this.sheetKind = '';
      this.toastLine(`已切到「${preset.label}」`);
    }).catch((err: Error) => {
      this.busy = false;
      this.toastLine(`切换失败：${err.message}`);
    });
  }

  // ---------------------------------------------------------------- 选图与选文件

  /** 相册选一张图，读成 base64 挂在这一发上（宿主只接受内联图片块）。 */
  private async pickImage(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const viewPicker = new photoAccessHelper.PhotoViewPicker();
      const result = await viewPicker.select(options);
      if (result.photoUris.length === 0) {
        this.busy = false;
        return;
      }
      const uri: string = result.photoUris[0];
      const name: string = nameOfUri(uri);
      const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      try {
        const size: number = fileIo.statSync(uri).size;
        const buffer = new ArrayBuffer(size);
        fileIo.readSync(file.fd, buffer);
        const helper = new util.Base64Helper();
        this.imageB64 = helper.encodeToStringSync(new Uint8Array(buffer));
        this.imageType = mediaTypeOf(name);
        this.imageName = name;
      } finally {
        fileIo.closeSync(file);
      }
      this.sheetOpen = false;
      this.sheetKind = '';
    } catch (err) {
      Logger.warn(TAG, '选图失败');
      this.toastLine('选图失败，换一张试试');
    } finally {
      this.busy = false;
    }
  }

  /** 选一个文件传到电脑的收件目录，再把它的路径以 @ 引用插进输入框。 */
  private async pickFile(): Promise<void> {
    const files = this.filesApi();
    if (files === undefined || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const documentPicker = new picker.DocumentViewPicker(getContext(this));
      const uris: string[] = await documentPicker.select(options);
      if (uris.length === 0) {
        this.busy = false;
        return;
      }
      const uri: string = uris[0];
      const name: string = nameOfUri(uri);
      this.note = `正在上传 ${name}`;
      const done = await files.upload(uri, name, '', (sent: number, total: number) => {
        const pct: number = total > 0 ? Math.floor(sent * 100 / total) : 0;
        this.note = `正在上传 ${name} ${pct}%`;
      });
      this.text = `${this.text}@${done.path} `;
      this.sheetOpen = false;
      this.sheetKind = '';
      this.toastLine(`已上传到 ${done.path}`);
    } catch (err) {
      Logger.warn(TAG, `上传文件失败：${err instanceof Error ? err.message : String(err)}`);
      this.toastLine('上传失败，检查电脑侧插件是否在跑');
    } finally {
      this.busy = false;
      this.note = '';
    }
  }

  // ---------------------------------------------------------------- 视图

  /** 工具行左侧的「+」：安卓版同一个位置。 */
  @Builder
  plusButton() {
    Stack() {
      SymbolGlyph(Icons.add)
        .fontSize(14)
        .fontColor([Theme.labelPrimary])
    }
    .width(Theme.controlSm)
    .height(Theme.controlSm)
    .borderRadius(Theme.radiusPill)
    .backgroundColor(Specific.selector)
    .enabled(!this.disabled)
    .accessibilityText('更多：图片、文件、引用文件、命令')
    .stateStyles({ pressed: { .opacity(0.6) } })
    .onClick(() => {
      this.loadPlan();
      this.openSheet('attach');
    })
  }

  /** 计划模式 chip：DSH 工具行左侧的 Plan（点一下发 /plan 或 /plan off）。 */
  @Builder
  planChip() {
    Row() {
      Text(this.planActive ? '计划中' : '计划')
        .fontSize(Theme.fontChip)
        .lineHeight(Theme.lineHeightChip)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.planActive ? Theme.brandPrimary : Theme.labelSecondary)
        .maxLines(1)
      SymbolGlyph(Icons.chevronDown)
        .fontSize(12)
        .fontColor([Theme.labelSecondary])
        .margin({ left: 2 })
    }
    .height(Theme.controlSm)
    .padding({ left: Theme.gapSm, right: 6 })
    .borderRadius(Theme.radiusSm)
    .backgroundColor(this.planActive ? Theme.stateBusinessTertiary : Color.Transparent)
    .enabled(!this.disabled)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .accessibilityText(this.planActive ? '关闭计划模式' : '打开计划模式')
    .onClick(() => {
      this.togglePlan();
    })
  }

  /** 权限档位 chip：DSH 工具行左侧的 Read-only（点开三档面板）。 */
  @Builder
  permChip() {
    Row() {
      Text(this.permChipLabel())
        .fontSize(Theme.fontChip)
        .lineHeight(Theme.lineHeightChip)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
      SymbolGlyph(Icons.chevronDown)
        .fontSize(12)
        .fontColor([Theme.labelSecondary])
        .margin({ left: 2 })
    }
    .height(Theme.controlSm)
    .padding({ left: Theme.gapSm, right: 6 })
    .borderRadius(Theme.radiusSm)
    .backgroundColor(Color.Transparent)
    .enabled(!this.disabled)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .accessibilityText('切换权限档位')
    .onClick(() => {
      this.loadPermission();
      this.openSheet('permission');
    })
  }

  /** 权限档短名：预设名的中文标签去掉括号里的英文（「只读（read-only）」→「只读」）。 */
  private permChipLabel(): string {
    for (let i = 0; i < this.permPresets.length; i++) {
      if (this.permPresets[i].name === this.permCurrent) {
        return shortLabel(this.permPresets[i].label);
      }
    }
    return this.permCurrent.length > 0 ? shortLabel(this.permCurrent) : '权限';
  }

  /** 模型下拉的选项：DSH 的 .select 直接列模型名，分组信息放选项右半边不方便，这里只放名字。 */
  private modelOptions(): SelectOption[] {
    const options: SelectOption[] = [];
    for (let i = 0; i < this.models.length; i++) {
      const m: ModelChoice = this.models[i];
      options.push({ value: m.name.length > 0 ? m.name : `${m.provider}/${m.model}` });
    }
    return options;
  }

  private modelIndex(): number {
    for (let i = 0; i < this.models.length; i++) {
      const m: ModelChoice = this.models[i];
      const label: string = m.name.length > 0 ? m.name : `${m.provider}/${m.model}`;
      if (label === this.modelLabel) {
        return i;
      }
    }
    return 0;
  }

  /**
   * 工具行右侧的模型下拉：对应 DSH 的 `.select`
   * （13/20/500、labelSecondary、高 28、圆角 8、透明底、尾部 chevron）。
   * 长按还能打开原来的半模态面板——里面有推理档位。
   */
  @Builder
  modelSelect() {
    Select(this.modelOptions())
      .selected(this.modelIndex())
      .value(this.modelLabel.length > 0 ? this.modelLabel : '选择模型')
      .font({ size: Theme.fontChip, weight: FontWeight.Medium })
      .fontColor(Theme.labelSecondary)
      .selectedOptionFont({ size: Theme.fontBody })
      .optionFont({ size: Theme.fontBody })
      .height(Theme.controlSm)
      // DSH 桌面上是 220；手机上一行得同时放下「权限/计划 + 模型 + 发送」，收到 150 才不会挤
      .constraintSize({ maxWidth: 150 })
      .backgroundColor(Color.Transparent)
      .borderRadius(Theme.radiusSm)
      .enabled(!this.disabled)
      .accessibilityText('选择模型，长按看推理档位')
      .onSelect((index: number) => {
        if (index < 0 || index >= this.models.length) {
          return;
        }
        const picked: ModelChoice = this.models[index];
        this.onPickModelAt(picked.provider, picked.model);
      })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            this.onPickModel();
          })
      )
  }

  /** 运行中且输入框有字时的「排队」chip。 */
  @Builder
  queueChip() {
    Text('排队')
      .fontSize(Theme.fontSmall)
      .fontColor(Theme.labelSecondary)
      .height(Theme.controlSm)
      .padding({ left: Theme.gap, right: Theme.gap })
      .borderRadius(Theme.radiusSm)
      .backgroundColor(Theme.bgLayer3)
      .enabled(this.canSend())
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.submit();
      })
  }

  /** 右侧圆钮：对应 DSH 的 `.primary`（34 圆）。 */
  @Builder
  primaryButton() {
    Stack() {
      SymbolGlyph(this.running ? Icons.stop : Icons.send)
        .fontSize(Theme.iconSizeSm)
        .fontColor([this.running ? Theme.labelPrimary : Theme.labelOnColor])
    }
    .width(Theme.controlLg)
    .height(Theme.controlLg)
    .borderRadius(Theme.radiusPill)
    .backgroundColor(this.running ? Theme.stateErrorPrimary : (this.canSend() ? Theme.brandPrimary : Theme.bgLayer3))
    .enabled(this.running || this.canSend())
    .accessibilityText(this.running ? '停止本轮' : '发送')
    .stateStyles({ pressed: { .opacity(0.6) } })
    .onClick(() => {
      if (this.running) {
        this.onStop();
      } else {
        this.submit();
      }
    })
  }

  /** 待发图片的缩略提示（选择后、发送前）。 */
  @Builder
  imageChip() {
    Row() {
      SymbolGlyph(Icons.photo)
        .fontSize(Theme.fontSmall)
        .fontColor([Theme.brandPrimary])
      Text(this.imageName.length > 0 ? this.imageName : '图片')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ left: Theme.gapXs })
      SymbolGlyph(Icons.close)
        .fontSize(Theme.fontTiny)
        .fontColor([Theme.labelTertiary])
        .padding(Theme.gapXs)
        .onClick(() => {
          this.imageB64 = '';
          this.imageType = '';
          this.imageName = '';
        })
    }
    .width('100%')
    .height(Theme.controlSm)
    .padding({ left: Theme.gapSm, right: Theme.gapXs })
    .borderRadius(Theme.radiusSm)
    .backgroundColor(Theme.bgLayer2)
    .margin({ left: Theme.gap, right: Theme.gap })
  }

  /** 面板里的通用一行。 */
  @Builder
  sheetRow(icon: Resource, label: string, detail: string, action: () => void) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.menuIcon])
        .width(Theme.iconSize)
      Column() {
        Text(label)
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (detail.length > 0) {
          Text(detail)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: Theme.gap })

      SymbolGlyph(Icons.chevronRight)
        .fontSize(Theme.fontSmall)
        .fontColor([Theme.labelTertiary])
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .padding({ left: Theme.gapSm, right: Theme.gapSm })
    .borderRadius(Theme.radiusMd)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
    .onClick(() => {
      action();
    })
  }

  @Builder
  sheetTitle(title: string, subtitle: string) {
    Column() {
      Text(title)
        .fontSize(Theme.fontTitle)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelPrimary)
      if (subtitle.length > 0) {
        Text(subtitle)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: Theme.gapXs })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapSm, bottom: Theme.gap })
  }

  /** 「+」面板：图片 / 文件 / 引用文件 / 命令 / 计划模式 / 权限模式。 */
  @Builder
  attachSheet() {
    Column() {
      this.sheetTitle('更多', this.note)

      this.sheetRow(Icons.photo, '图片', '从相册挑一张发过去', () => {
        this.pickImage();
      })
      this.sheetRow(Icons.folder, '文件', '传到电脑的收件目录，并引用它的路径', () => {
        this.pickFile();
      })
      this.sheetRow(Icons.search, '引用文件', '在输入框里插一个 @ 路径', () => {
        this.openSheet('ref');
      })
      this.sheetRow(Icons.terminal, '命令', this.commands.length > 0 ? `${this.commands.length} 条可用` : '斜杠命令与技能', () => {
        this.openSheet('command');
      })

      Button('关闭')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelSecondary)
        .backgroundColor(Color.Transparent)
        .width('100%')
        .height(Theme.touchTarget)
        .margin({ top: Theme.gapSm, bottom: Theme.gapSm })
        .onClick(() => {
          this.sheetOpen = false;
          this.sheetKind = '';
        })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  /** 斜杠命令清单。 */
  @Builder
  commandSheet() {
    Column() {
      this.sheetTitle('命令', '点一条插进输入框；发送时以 / 开头的整条会被当成命令执行')
      if (this.commandsLoading) {
        Column()
          .width('100%')
          .height(120)
          .borderRadius(Theme.radiusLg)
          .backgroundColor(Theme.bgLayer2)
      } else if (this.commands.length === 0) {
        Text('这台电脑上没有可用的命令')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .padding(Theme.gutter)
      } else {
        List() {
          ForEach(this.commands, (item: CommandItem) => {
            ListItem() {
              this.sheetRow(Icons.terminal, `/${item.name}`,
                item.description.length > 0 ? item.description : item.hint, () => {
                  this.insertCommand(item.name);
                })
            }
          }, (item: CommandItem) => item.name)
        }
        .constraintSize({ maxHeight: '60%' })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  /** 权限模式：当前档打勾，点别的档直接切。 */
  @Builder
  permissionSheet() {
    Column() {
      this.sheetTitle('权限模式', '沙箱范围与审批策略，改的是电脑端这一档的默认值')
      if (this.permLoading) {
        Column()
          .width('100%')
          .height(120)
          .borderRadius(Theme.radiusLg)
          .backgroundColor(Theme.bgLayer2)
      } else if (this.permPresets.length === 0) {
        Text('这台电脑没报出权限预设，到电脑端的设置里看看')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .padding(Theme.gutter)
      } else {
        ForEach(this.permPresets, (preset: PermissionPreset) => {
          Row() {
            Column() {
              Text(preset.label)
                .fontSize(Theme.fontBody)
                .fontColor(Theme.labelPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (preset.description.length > 0) {
                Text(preset.description)
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.labelTertiary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: Theme.gapXs })
              } else {
                Text('这一档没有说明')
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.labelTertiary)
                  .margin({ top: Theme.gapXs })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (preset.name === this.permCurrent) {
              SymbolGlyph(Icons.check)
                .fontSize(Theme.iconSizeSm)
                .fontColor([Theme.brandPrimary])
            }
          }
          .width('100%')
          .constraintSize({ minHeight: Theme.rowHeight })
          .padding({ left: Theme.gapSm, right: Theme.gapSm })
          .borderRadius(Theme.radiusMd)
          .enabled(!this.busy)
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
          .onClick(() => {
            this.selectPreset(preset);
          })
        }, (preset: PermissionPreset) => preset.name)
      }
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  /** @ 引用：搜当前会话能看到的文件。 */
  @Builder
  refSheet() {
    Column() {
      this.sheetTitle('引用文件', '插进输入框的 @ 路径会随消息一起发给电脑')

      Search({ value: this.refQuery, placeholder: '文件名或目录' })
        .height(Theme.touchTarget)
        .backgroundColor(Theme.bgLayer2)
        .borderRadius(Theme.radiusPill)
        .onChange((value: string) => {
          this.refQuery = value;
          this.loadRefs();
        })

      if (this.refLoading) {
        Column()
          .width('100%')
          .height(80)
          .borderRadius(Theme.radiusLg)
          .backgroundColor(Theme.bgLayer2)
          .margin({ top: Theme.gap })
      } else if (this.fileRefs.length === 0) {
        Text('没有匹配的文件')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .padding(Theme.gutter)
      } else {
        List() {
          ForEach(this.fileRefs, (item: FileRefItem) => {
            ListItem() {
              this.sheetRow(item.kind === 'dir' ? Icons.folder : Icons.file,
                shortPath(item.path), item.path, () => {
                  this.insertRef(item.path);
                })
            }
          }, (item: FileRefItem) => item.path)
        }
        .constraintSize({ maxHeight: '50%' })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .margin({ top: Theme.gap })
      }
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter })
  }

  @Builder
  sheetContent() {
    if (this.sheetKind === 'command') {
      this.commandSheet()
    } else if (this.sheetKind === 'permission') {
      this.permissionSheet()
    } else if (this.sheetKind === 'ref') {
      this.refSheet()
    } else {
      this.attachSheet()
    }
  }

  /** DSH `.dock`：输入卡上方固定留 22vp 一行统计，读数到了不会把输入卡顶高。 */
  @Builder
  dockPills() {
    Row() {
      Text(this.statsLine)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(22)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  /** DSH `.notice`：12/18 的提示条，底用 interactive-bg-hover（计划模式开着时提示怎么关）。 */
  @Builder
  planNotice() {
    Row() {
      Text('计划模式已开启 — 点击关闭（/plan off）')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .lineHeight(18)
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .borderRadius(Theme.radiusMd)
    .backgroundColor(Theme.interactiveBgHover)
    .margin({ bottom: 6 })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.togglePlan();
    })
  }

  build() {
    Column() {
      this.dockPills()
      if (this.planActive) {
        this.planNotice()
      }
      if (this.queueCount > 0) {
        Text(`排队中 ${this.queueCount} 条`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.stateWarnPrimary)
          .width('100%')
          .padding({ left: Theme.gapXs, bottom: Theme.gapXs })
      }

      // 卡片：DSH 的 .card（radius-panel + 上内距 8 + gap 12 + elevation-soft）
      Column({ space: Theme.gap }) {
        if (this.imageName.length > 0 || this.imageB64.length > 0) {
          this.imageChip()
        }

        TextArea({ placeholder: this.disabled ? '未连接宿主机' : '输入消息', text: this.text })
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .placeholderColor(Theme.labelTertiary)
          .backgroundColor(Color.Transparent)
          .borderRadius(0)
          .padding({ left: 14, right: Theme.gapSm, top: Theme.gapXs })
          .constraintSize({ minHeight: 36, maxHeight: 132 })
          .width('100%')
          .enabled(!this.disabled)
          .onChange((value: string) => {
            this.text = value;
          })

        // 工具行：DSH 的 .row（attach + Plan + Read-only 在左，model + send 在右，gap 12）
        Row({ space: Theme.gap }) {
          Row({ space: Theme.gap }) {
            this.plusButton()
            this.permChip()
            this.planChip()
          }
          .alignItems(VerticalAlign.Center)

          Row({ space: Theme.gap }) {
            if (this.running && this.canSend()) {
              this.queueChip()
            }
            this.modelSelect()
            this.primaryButton()
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
        .padding({ left: Theme.gapSm, right: Theme.gapSm, top: 2, bottom: 6 })
      }
      .width('100%')
      .padding({ top: Theme.gapSm })
      .borderRadius(Theme.radiusPanel)
      .backgroundColor(Specific.inputMajor)
      .border({ width: 0.5, color: Theme.borderL2 })
      .shadow({ radius: 16, color: '#08000000', offsetX: 0, offsetY: 4 })
    }
    .width('100%')
    .padding({ left: Theme.gapSm, right: Theme.gapSm, bottom: 4 })
    .bindSheet($$this.sheetOpen, this.sheetContent(), {
      height: SheetSize.MEDIUM,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      onDisappear: () => {
        this.sheetKind = '';
      }
    })
  }
}
