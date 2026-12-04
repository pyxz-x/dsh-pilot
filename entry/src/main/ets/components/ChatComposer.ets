/**
 * 底部对话框（composer）：仿 DSH Harness 的 ui-conversation/skeleton/InputBar，
 * 并按安卓版补齐「+」菜单：图片、文件、命令、计划模式、权限模式，以及 @ 引用。
 *
 * 对齐点（数值取自 DSH 的 InputBar.module.css）：
 *  - 外层只有左右留白，卡片自己圆角 28（--dsw-radius-panel）；
 *  - 卡片里上边是输入区（min-height 36、内距 4/8/0/14，字号 14/行高 24），
 *    下边是工具行（内距 2/8/6、左右分布、间隔 12）；
 *  - 工具行左侧是「+」（28 圆、底 Specific.selector）、「计划」chip、「权限」chip；
 *    右侧是模型触发件（13/20、档位小字 + 尾部 chevron）与发送圆钮（DSH 的 .primary：
 *    34 圆、蓝底、白箭头、禁用时 0.4 不透明度）。
 *  - 模型与权限都不是「弹一整块面板」，而是照 DSH 的 MenuSurface：用 bindPopup 锚在
 *    触发件**上方**弹出的浮层菜单（模型两级：根菜单「模型 / 推理档位」→ 清单）。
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

/** 浮层菜单宽度：DSH 的 .menu 是 min(420, 100vw-24) 的 fit-content，手机上固定宽度更稳。 */
const MENU_W_MODEL: number = 300;
const MENU_W_PERM: number = 240;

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
  @Prop @Watch('onSessionChanged') sessionId: string = '';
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
  /** 模型清单：工具行里的触发件点开就是锚在它上方的两级菜单。 */
  @Prop models: ModelChoice[] = [];
  /** 选中某个模型：页面负责去调宿主。 */
  onPickModelAt: (provider: string, model: string) => void = () => {
  };
  /** 选中某个推理档位（模型不变）。 */
  onPickEffort: (effort: string, label: string) => void = () => {
  };
  /** 打开模型菜单时请上层拉一次清单（菜单自己不缓存模型目录）。 */
  onRequestModels: () => void = () => {
  };
  /**
   * 发一条 slash 命令（/plan、/plan off 这类）。
   *
   * 和 onSend 的区别：命令不该在会话里留下一条用户消息，所以页面只发请求、
   * 不做乐观插入、不置 running。DSH 的计划 chip 也是这么走的（宿主 commands.execute）。
   */
  onCommand: (line: string) => void = () => {
  };
  /** 当前模型的 `provider/model`：菜单里打勾用。 */
  @Prop modelKey: string = '';
  /** 当前推理档位的显示名（空串 = 默认档）。 */
  @Prop effortLabel: string = '';
  /** 当前推理档位 id。 */
  @Prop currentEffort: string = '';
  /** 当前模型可选的推理档位 id / 显示名（一一对应）。 */
  @Prop efforts: string[] = [];
  @Prop effortNames: string[] = [];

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
  /** 权限请求 8 秒还没回：菜单里换成可点的重试入口。 */
  @State permSlow: boolean = false;
  private permTimer: number = -1;
  /** 刚点过计划开关：目标值 + 是否还在等宿主跟上 + 已重试次数。 */
  private planWant: boolean = false;
  private planPending: boolean = false;
  private planRetries: number = 0;
  // 上次点计划开关的时刻：1 秒内连点只认最后一次，避免两条 /plan 背靠背发出去
  private planWantAt: number = 0;

  // 计划模式
  @State planActive: boolean = false;

  // 工具行的两个上弹菜单：DSH 把菜单 portal 到 body 再按 anchor 定位，
  // ArkUI 这边用 bindPopup（placement: Top）挂在触发件上，效果等价。
  @State modelMenuOpen: boolean = false;
  /** 模型菜单的层级：root（模型 / 推理档位两行）→ model / effort 清单。 */
  @State modelPane: string = 'root';
  @State permMenuOpen: boolean = false;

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

  aboutToAppear(): void {
    // 计划状态与权限档位都不是随会话流下发的：进页面时主动读一次，
    // 否则冷启动时 chip 一律显示「计划 / 权限」默认值，与宿主真实状态不符。
    this.onSessionChanged();
  }

  /** sessionId 变了（切会话）就把与会话绑定的两件事重读一遍。 */
  private onSessionChanged(): void {
    if (this.sessionId.length === 0) {
      return;
    }
    this.loadPermission();
    this.loadPlan();
  }

  aboutToDisappear(): void {
    this.clearPermTimer();
  }

  // ---------------------------------------------------------------- 面板动作

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.note = '';
    this.sheetOpen = true;
    if (kind === 'command') {
      this.loadCommands();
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
    this.permSlow = false;
    this.clearPermTimer();
    // 请求挂着时菜单会一直停在「正在读取」，8 秒后放一枚重试入口。
    this.permTimer = setTimeout(() => {
      this.permTimer = -1;
      if (this.permLoading) {
        this.permSlow = true;
      }
    }, 8000) as number;
    composer.permissionState().then((state: PermissionState) => {
      this.clearPermTimer();
      this.permCurrent = state.current;
      this.permRevision = state.revision;
      this.permPresets = state.presets;
      this.permLoading = false;
      this.permSlow = false;
    }).catch((err: Error) => {
      this.clearPermTimer();
      this.permLoading = false;
      this.toastLine(`读权限模式失败：${err.message}`);
    });
  }

  private clearPermTimer(): void {
    if (this.permTimer !== -1) {
      clearTimeout(this.permTimer);
      this.permTimer = -1;
    }
  }

  private loadPlan(): void {
    const composer = this.composer();
    if (composer === undefined || this.sessionId.length === 0) {
      return;
    }
    composer.planState(this.sessionId).then((state) => {
      // 刚点过开关时，宿主那边 /plan 命令还在路上，这时读到的还是旧值；
      // 连续几次都对不上就认了（只认宿主，UI 不撒谎）。
      if (this.planPending && state.active !== this.planWant) {
        this.planRetries++;
        // 宿主执行 slash 命令是排队的：连着发两条时第二条要等前一条落地。
        // 窗口给到 14 × 700ms ≈ 9.8 秒，窗口内一律保持用户点选的值，不中途回摆。
        if (this.planRetries <= 14) {
          setTimeout(() => {
            this.loadPlan();
          }, 700);
          return;
        }
        Logger.warn(TAG, `计划模式：宿主没有应用 ${this.planWant ? '/plan' : '/plan off'}，回读仍是 ${state.active}`);
      }
      this.planPending = false;
      this.planRetries = 0;
      this.planActive = state.active;
    }).catch((err: Error) => {
      this.planPending = false;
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
    const now: number = Date.now();
    if (now - this.planWantAt < 1000) {
      return;
    }
    this.planWantAt = now;
    const on: boolean = !this.planActive;
    // 记下想要的目标值：命令发出后回读可能还是旧状态，见 loadPlan 里的重试
    this.planWant = on;
    this.planPending = true;
    this.planRetries = 0;
    // 计划模式的开关在宿主那边仍是一条 slash 命令（/plan 与 /plan off），
    // 但它是一条命令、不是一句话：走 onCommand，会话里不留用户气泡。
    this.planActive = on;
    this.sheetOpen = false;
    this.sheetKind = '';
    this.onCommand(on ? '/plan' : '/plan off');
    // 宿主可能拒绝（例如会话已不在），1.2 秒后回读一次真实状态，UI 不撒谎。
    setTimeout(() => {
      this.loadPlan();
    }, 1200);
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
        .fontSize(Theme.fontTitle)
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
        .fontSize(Theme.fontSmall)
        .fontColor([Theme.labelSecondary])
        .margin({ left: 2 })
    }
    .height(Theme.controlSm)
    .padding({ left: Theme.gapSm, right: 6 })
    .borderRadius(Theme.radiusSm)
    .backgroundColor(Color.Transparent)
    .enabled(!this.disabled)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .accessibilityText('切换权限档位，菜单在按钮上方弹出')
    .onClick(() => {
      this.openPermMenu();
    })
    .bindPopup($$this.permMenuOpen, this.permPopup())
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

  // ------------------------------------------------------------ 上弹菜单（模型 / 权限）

  /**
   * 菜单外壳的公共参数：DSH `.menu` 的 padding 4 / radius-md / elevation-prominent。
   *
   * 注意 `builder` 必须用箭头函数包一层：直接把 `this.modelMenuCard` 当函数引用传进去，
   * 调用时 `this` 是 undefined，@Builder 展开的第一句 `this.observeComponentCreation2(...)`
   * 会抛 `TypeError: Cannot read property observeComponentCreation2 of undefined`，
   * 在真机上表现为「点一下菜单，整个应用退出」（AMS 记 exit_msg=TypeError）。
   */
  private popupBase(build: () => void, width: number, onHide: () => void): CustomPopupOptions {
    return {
      builder: (): void => {
        build();
      },
      placement: Placement.Top,
      showInSubWindow: false,
      enableArrow: false,
      autoCancel: true,
      mask: true,
      popupColor: Theme.bgLayer1,
      backgroundBlurStyle: BlurStyle.NONE,
      radius: Theme.radiusMd,
      shadow: { radius: 24, color: Theme.shadowSoft, offsetX: 0, offsetY: 8 },
      width: width,
      // DSH 的 .menu 底边离触发器 8px（bottom: calc(anchor(top) + 8px)）。
      targetSpace: 8,
      onStateChange: (event: PopupStateChangeParam) => {
        if (!event.isVisible) {
          onHide();
        }
      }
    };
  }

  private modelPopup(): CustomPopupOptions {
    return this.popupBase(() => {
      this.modelMenuCard();
    }, MENU_W_MODEL, () => {
      this.modelMenuOpen = false;
    });
  }

  private permPopup(): CustomPopupOptions {
    return this.popupBase(() => {
      this.permMenuCard();
    }, MENU_W_PERM, () => {
      this.permMenuOpen = false;
    });
  }

  /** 按渠道分组：返回去重后的渠道名（DSH 的 MenuGroup 标题）。 */
  private providerGroups(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.models.length; i++) {
      const name: string = this.models[i].providerName.length > 0
        ? this.models[i].providerName : this.models[i].provider;
      if (out.indexOf(name) < 0) {
        out.push(name);
      }
    }
    return out;
  }

  private modelsOf(group: string): ModelChoice[] {
    const out: ModelChoice[] = [];
    for (let i = 0; i < this.models.length; i++) {
      const m: ModelChoice = this.models[i];
      const name: string = m.providerName.length > 0 ? m.providerName : m.provider;
      if (name === group) {
        out.push(m);
      }
    }
    return out;
  }

  private modelText(m: ModelChoice): string {
    return m.name.length > 0 ? m.name : `${m.provider}/${m.model}`;
  }

  private isCurrentModel(m: ModelChoice): boolean {
    return this.modelKey.length > 0 && `${m.provider}/${m.model}` === this.modelKey;
  }

  private openModelMenu(): void {
    this.permMenuOpen = false;
    // DSH：还没选过模型就直接进清单，选过就先进根菜单。
    this.modelPane = (this.modelKey.length > 0 && this.efforts.length > 1) ? 'root' : 'model';
    // 清单是页面持有的：菜单每次打开都请它拉一遍，否则永远是上次的（或空白）。
    this.onRequestModels();
    this.modelMenuOpen = true;
  }

  private openPermMenu(): void {
    this.modelMenuOpen = false;
    this.loadPermission();
    this.permMenuOpen = true;
  }

  private pickModelRow(m: ModelChoice): void {
    this.modelMenuOpen = false;
    this.onPickModelAt(m.provider, m.model);
  }

  private pickEffortRow(effort: string, label: string): void {
    this.modelMenuOpen = false;
    this.onPickEffort(effort, label);
  }

  private pickPermRow(preset: PermissionPreset): void {
    this.permMenuOpen = false;
    this.selectPreset(preset);
  }

  private effortText(index: number, effort: string): string {
    return this.effortNames.length > index ? this.effortNames[index] : effort;
  }

  /** 通用行：34 高、13/18、行尾 14px 勾（DSH `.option` + `.check`）。 */
  @Builder
  menuRow(label: string, selected: boolean, onTap: () => void) {
    Row() {
      Text(label)
        .fontSize(Theme.fontChip)
        .lineHeight(18)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (selected) {
        SymbolGlyph(Icons.check)
          .fontSize(Theme.fontTitle)
          .fontColor([Theme.labelPrimary])
          .width(14)
          .height(14)
          .margin({ left: 6 })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 34 })
    .padding({ left: 7, right: 7, top: 5, bottom: 5 })
    .borderRadius(Theme.radiusMd)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(() => {
      onTap();
    })
  }

  /** 两级根行：左标签、右当前值、尾部 12px 右箭头（DSH `.cell`）。 */
  @Builder
  menuCell(label: string, value: string, onTap: () => void) {
    Row() {
      Text(label)
        .fontSize(Theme.fontChip)
        .lineHeight(Theme.lineHeightChip)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
      Text(value)
        .fontSize(Theme.fontChip)
        .lineHeight(Theme.lineHeightChip)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.End)
        .margin({ left: 6 })
      SymbolGlyph(Icons.chevronRight)
        .fontSize(Theme.fontSmall)
        .fontColor([Theme.labelTertiary])
        .margin({ left: 4 })
    }
    .width('100%')
    .height(34)
    .padding({ left: 8, right: 8 })
    .borderRadius(Theme.radiusMd)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  menuGroupTitle(text: string) {
    Text(text)
      .fontSize(Theme.fontTiny)
      .fontColor(Theme.labelTertiary)
      .width('100%')
      .maxLines(1)
      .padding({ left: 7, right: 7, top: 6, bottom: 2 })
  }

  @Builder
  menuStatus(text: string) {
    Text(text)
      .fontSize(Theme.fontSmall)
      .lineHeight(18)
      .fontColor(Theme.labelTertiary)
      .width('100%')
      .padding({ left: 8, right: 8, top: 8, bottom: 8 })
  }

  @Builder
  modelRootPane() {
    Column() {
      this.menuCell('模型', this.modelLabel.length > 0 ? this.modelLabel : '选择模型', () => {
        this.modelPane = 'model';
      })
      if (this.efforts.length > 1) {
        this.menuCell('推理档位', this.effortLabel.length > 0 ? this.effortLabel : '默认', () => {
          this.modelPane = 'effort';
        })
      }
    }
    .width('100%')
  }

  @Builder
  modelListPane() {
    Scroll() {
      Column() {
        if (this.models.length === 0) {
          this.menuStatus('还没拿到模型清单')
        } else {
          ForEach(this.providerGroups(), (group: string) => {
            this.menuGroupTitle(group)
            ForEach(this.modelsOf(group), (m: ModelChoice) => {
              this.menuRow(this.modelText(m), this.isCurrentModel(m), () => {
                this.pickModelRow(m);
              })
            }, (m: ModelChoice) => `${m.provider}/${m.model}`)
          }, (group: string) => group)
        }
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ maxHeight: 320 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  effortListPane() {
    Scroll() {
      Column() {
        if (this.efforts.length === 0) {
          this.menuStatus('这个模型没有可选的推理档位')
        } else {
          ForEach(this.efforts, (effort: string, index: number) => {
            this.menuRow(this.effortText(index, effort), effort === this.currentEffort, () => {
              this.pickEffortRow(effort, this.effortText(index, effort));
            })
          }, (effort: string) => effort)
        }
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ maxHeight: 320 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  /** 模型菜单本体：DSH 的两级结构（根 = 模型 / 推理档位，点进去才是清单）。 */
  @Builder
  modelMenuCard() {
    Column() {
      if (this.modelPane === 'model') {
        this.modelListPane()
      } else if (this.modelPane === 'effort') {
        this.effortListPane()
      } else {
        this.modelRootPane()
      }
    }
    .width('100%')
    .padding(4)
    .borderRadius(Theme.radiusMd)
    .backgroundColor(Theme.bgLayer1)
    .border({ width: 0.5, color: Theme.borderL2 })
  }

  /** 权限菜单：单级，行尾打勾（DSH PermissionSelect 的 Menu side="top"）。 */
  @Builder
  permMenuCard() {
    Column() {
      if (this.permLoading && this.permSlow) {
        this.menuRow('读取超时了，点一下重试', false, () => {
          this.loadPermission();
        })
      } else if (this.permLoading) {
        this.menuStatus('正在读取权限档位…')
      } else if (this.permPresets.length === 0) {
        this.menuStatus('这台电脑没报出权限预设')
      } else {
        ForEach(this.permPresets, (preset: PermissionPreset) => {
          this.menuRow(shortLabel(preset.label), preset.name === this.permCurrent, () => {
            this.pickPermRow(preset);
          })
        }, (preset: PermissionPreset) => preset.name)
      }
    }
    .width('100%')
    .padding(4)
    .borderRadius(Theme.radiusMd)
    .backgroundColor(Theme.bgLayer1)
    .border({ width: 0.5, color: Theme.borderL2 })
  }

  /**
   * 工具行右侧的模型触发件：对应 DSH 的 `.trigger`
   * （13/20、labelSecondary、高 28、圆角 8、透明底、尾部 chevron 打开时转 180°），
   * 档位名（labelCaption）在模型名后面，窄了先被省略。
   */
  @Builder
  modelTrigger() {
    Row() {
      // 模型名自己吃掉「档位 + 箭头」之外的所有剩余宽度，窄屏就在名字上省略。
      // 之前是给外层写死 maxWidth，名字不会省略、直接把「High」顶到发送钮底下（实测重叠）。
      Text(this.modelLabel.length > 0 ? this.modelLabel : '选择模型')
        .fontSize(Theme.fontChip)
        .lineHeight(Theme.lineHeightChip)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.effortLabel.length > 0 && this.efforts.length > 1) {
        Text(this.effortLabel)
          .fontSize(Theme.fontChip)
          .lineHeight(Theme.lineHeightChip)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .margin({ left: 4 })
          .flexShrink(0)
      }
      SymbolGlyph(Icons.chevronDown)
        .fontSize(Theme.fontSmall)
        .fontColor([Theme.labelTertiary])
        .margin({ left: 2 })
        .flexShrink(0)
        .rotate({ angle: this.modelMenuOpen ? 180 : 0 })
    }
    .height(Theme.controlSm)
    // 触发器占住右侧组里除发送钮之外的空间：菜单右边缘因此正好对齐它（DSH 同为右对齐）。
    .layoutWeight(1)
    .padding({ left: Theme.gapSm, right: 4 })
    .borderRadius(Theme.radiusSm)
    .enabled(!this.disabled)
    .accessibilityText('选择模型与推理档位，菜单在按钮上方弹出')
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .onClick(() => {
      this.openModelMenu();
    })
    .bindPopup($$this.modelMenuOpen, this.modelPopup())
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
      Text('计划模式已开启 · 点一下关掉')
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
          .flexShrink(0)

          Row({ space: Theme.gap }) {
            if (this.running && this.canSend()) {
              this.queueChip()
            }
            this.modelTrigger()
            this.primaryButton()
          }
          .alignItems(VerticalAlign.Center)
          .layoutWeight(1)
          .justifyContent(FlexAlign.End)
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
      .shadow({ radius: 16, color: Theme.shadowCard, offsetX: 0, offsetY: 4 })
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
