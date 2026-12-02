import { picker } from '@kit.CoreFileKit';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import {
  ApiFiles, DirCrumb, FileEntry, UploadFinished, filesErrorText
} from '../service/ApiFiles';

const TAG = 'FilesPage';
/** appState.init() 最多等 6 秒（60 × 100ms）。 */
const MAX_BOOT_TRIES: number = 60;

/** 把字节数说成人话。 */
function formatSize(size: number): string {
  if (size <= 0) {
    return '';
  }
  if (size < 1024) {
    return `${size} B`;
  }
  if (size < 1024 * 1024) {
    return `${Math.round(size / 1024)} KB`;
  }
  if (size < 1024 * 1024 * 1024) {
    return `${(size / (1024 * 1024)).toFixed(1)} MB`;
  }
  return `${(size / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

/** 取路径最后一段。 */
function baseName(path: string): string {
  const text = path.trim();
  if (text.length === 0) {
    return '';
  }
  let end = text.length;
  while (end > 0) {
    const ch = text.charAt(end - 1);
    if (ch === '/' || ch === '\\') {
      end--;
    } else {
      break;
    }
  }
  let start = end;
  while (start > 0) {
    const ch = text.charAt(start - 1);
    if (ch === '/' || ch === '\\') {
      break;
    }
    start--;
  }
  return text.substring(start, end);
}

/** 用目录自己的分隔符拼一个子路径（宿主在 Windows 上给的是反斜杠）。 */
function joinPath(dir: string, name: string): string {
  const base = dir.trim();
  if (base.length === 0) {
    return name;
  }
  const last = base.charAt(base.length - 1);
  if (last === '/' || last === '\\') {
    return base + name;
  }
  const sep = base.indexOf('\\') >= 0 ? '\\' : '/';
  return base + sep + name;
}

/** 目录在前、名字升序（大小写不敏感）。 */
function sortEntries(rows: FileEntry[]): FileEntry[] {
  const out: FileEntry[] = [];
  for (let i = 0; i < rows.length; i++) {
    out.push(rows[i]);
  }
  out.sort((a: FileEntry, b: FileEntry): number => {
    if (a.isDir !== b.isDir) {
      return a.isDir ? -1 : 1;
    }
    const left = a.name.toLowerCase();
    const right = b.name.toLowerCase();
    if (left < right) {
      return -1;
    }
    if (left > right) {
      return 1;
    }
    return 0;
  });
  return out;
}

/** 从 picker 回的 fileUri 里取文件名。 */
function nameOfUri(uri: string): string {
  let text = uri;
  const slash = text.lastIndexOf('/');
  if (slash >= 0) {
    text = text.substring(slash + 1);
  }
  try {
    return decodeURIComponent(text);
  } catch (err) {
    return text;
  }
}

/**
 * 手机侧的文件浏览器：列电脑上的文件、看文本、新建 / 改名 / 删除、从手机上传。
 *
 * 由 Index 的 NavDestination 承载（本页不写 @Entry / NavDestination），返回用 nav.pop()。
 * ApiFiles 用 `new ApiFiles(appState.api.raw)` 创建 —— appState 里那个 client 绑着宿主的
 * 地址 / 密钥 / 校时，页面自己不另建 DshClient。
 */
@Component
export struct FilesPage {
  nav: NavPathStack = new NavPathStack();

  @State booted: boolean = false;
  @State path: string = '';
  @State crumbs: DirCrumb[] = [];
  @State entries: FileEntry[] = [];
  @State loading: boolean = false;
  @State truncated: boolean = false;
  @State error: string = '';

  // 查看文本
  @State viewing: boolean = false;
  @State viewName: string = '';
  @State viewText: string = '';
  @State viewNote: string = '';

  // 底部半模态：长按菜单 / 新建 / 改名共用一个 bindSheet，用 sheetKind 分发
  @State sheetOpen: boolean = false;
  @State sheetKind: string = '';
  @State menuName: string = '';
  @State menuPath: string = '';

  // 新建 / 改名
  @State inputName: string = '';
  @State busy: boolean = false;

  // 上传
  @State uploading: boolean = false;
  @State progress: number = 0;
  @State uploadLabel: string = '';

  private bootTries: number = 0;
  private loadingNow: boolean = false;

  aboutToAppear(): void {
    this.waitBoot(0);
  }

  // ------------------------------------------------------------ 启动与加载

  /** appState 不在状态管理里，只能自己轮询等它初始化完。 */
  private waitBoot(attempt: number): void {
    if (appState.loaded) {
      this.booted = true;
      this.load('', false);
      return;
    }
    if (attempt >= MAX_BOOT_TRIES) {
      Logger.warn(`${TAG} 等 appState.init 超时`);
      this.booted = true;
      this.loading = false;
      this.error = '应用状态没初始化完，下拉刷新再试';
      return;
    }
    setTimeout(() => {
      this.waitBoot(attempt + 1);
    }, 100);
  }

  private client(): ApiFiles | undefined {
    const api = appState.api;
    if (api === undefined) {
      return undefined;
    }
    return new ApiFiles(api.raw);
  }

  /** 列一个目录。path 为空串 = 电脑主目录。 */
  private async load(path: string, announce: boolean): Promise<void> {
    const api = this.client();
    if (api === undefined) {
      this.booted = true;
      this.loading = false;
      this.error = '还没有配对电脑';
      return;
    }
    if (this.loadingNow) {
      return;
    }
    this.loadingNow = true;
    this.loading = true;
    this.error = '';
    try {
      const listing = await api.listDir(path);
      this.path = listing.path;
      this.crumbs = listing.crumbs;
      this.entries = sortEntries(listing.entries);
      this.truncated = listing.truncated;
    } catch (err) {
      this.error = filesErrorText(err as Object);
      Logger.warn(`${TAG} 列目录失败：${this.error}`);
      if (announce) {
        this.uploadLabel = '';
      }
    } finally {
      this.loading = false;
      this.loadingNow = false;
      this.booted = true;
    }
  }

  private refresh(): void {
    this.load(this.path, true);
  }

  private goUp(): void {
    if (this.crumbs.length >= 2) {
      this.load(this.crumbs[this.crumbs.length - 2].path, false);
    }
  }

  private goCrumb(crumb: DirCrumb): void {
    this.load(crumb.path, false);
  }

  /** 点一条：文件夹进去，文件看内容。 */
  private onEntry(entry: FileEntry): void {
    if (entry.isDir) {
      this.load(entry.path, false);
    } else {
      this.openViewer(entry);
    }
  }

  private openViewer(entry: FileEntry): void {
    this.closeSheet();
    this.viewName = entry.name;
    this.viewText = '';
    this.viewNote = `正在读取…（${formatSize(entry.size)}）`;
    this.viewing = true;
    this.readInto(entry);
  }

  /** 读文本；宿主不支持 JSON 文本时会拿到一句人话，降级成「只看大小」。 */
  private async readInto(entry: FileEntry): Promise<void> {
    const api = this.client();
    if (api === undefined) {
      this.viewNote = '还没有配对电脑';
      return;
    }
    try {
      const text = await api.readText(entry.path);
      this.viewText = text.content;
      const parts: string[] = [];
      parts.push(formatSize(text.bytes > 0 ? text.bytes : entry.size));
      if (text.binary) {
        parts.push('二进制');
      }
      if (text.truncated) {
        parts.push('内容被截断');
      }
      this.viewNote = parts.join(' · ');
    } catch (err) {
      this.viewNote = `${formatSize(entry.size)} · ${filesErrorText(err as Object)}`;
      Logger.warn(`${TAG} 读文件失败：${this.viewNote}`);
    }
  }

  private closeViewer(): void {
    this.viewing = false;
    this.viewText = '';
    this.viewNote = '';
  }

  // ------------------------------------------------------------ 写操作

  private openMenu(entry: FileEntry): void {
    if (entry.isDir) {
      return;
    }
    this.menuName = entry.name;
    this.menuPath = entry.path;
    this.openSheet('menu');
  }

  private async doDelete(): Promise<void> {
    const api = this.client();
    const path = this.menuPath;
    if (api === undefined || this.busy) {
      return;
    }
    this.busy = true;
    this.closeSheet();
    try {
      await api.deleteFile(path);
      this.uploadLabel = `已删除 ${baseName(path)}`;
      await this.load(this.path, false);
    } catch (err) {
      this.error = filesErrorText(err as Object);
    } finally {
      this.busy = false;
    }
  }

  /** 打开底部半模态：kind = menu / new / rename。 */
  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  /** 收起半模态；内容留到 onDisappear 再清，避免收起动画里闪空。 */
  private closeSheet(): void {
    this.sheetOpen = false;
  }

  private openNew(): void {
    this.inputName = '';
    this.openSheet('new');
  }

  private openRename(): void {
    this.inputName = this.menuName;
    this.openSheet('rename');
  }

  /** 新建：在当前目录里写一个空文件。 */
  private async doCreate(): Promise<void> {
    const api = this.client();
    const name = this.inputName.trim();
    if (api === undefined || this.busy) {
      return;
    }
    if (name.length === 0) {
      this.error = '文件名为空';
      return;
    }
    this.busy = true;
    try {
      const created = await api.createFile(joinPath(this.path, name), '');
      this.closeSheet();
      this.uploadLabel = `已新建 ${baseName(created)}`;
      await this.load(this.path, false);
    } catch (err) {
      this.error = filesErrorText(err as Object);
    } finally {
      this.busy = false;
    }
  }

  /** 改名：宿主只认单个文件名（不含分隔符）。 */
  private async doRename(): Promise<void> {
    const api = this.client();
    const name = this.inputName.trim();
    if (api === undefined || this.busy) {
      return;
    }
    if (name.length === 0) {
      this.error = '名字不能为空';
      return;
    }
    this.busy = true;
    try {
      const renamed = await api.rename(this.menuPath, name);
      this.closeSheet();
      this.uploadLabel = `已改名为 ${baseName(renamed)}`;
      await this.load(this.path, false);
    } catch (err) {
      this.error = filesErrorText(err as Object);
    } finally {
      this.busy = false;
    }
  }

  // ------------------------------------------------------------ 上传

  /** 手机选文件 → 传到电脑收件目录（宿主 upload/begin 不给 destPath 就是 ~/.dsh/mobile-inbox/日期）。 */
  private async pickAndUpload(): Promise<void> {
    const api = this.client();
    if (api === undefined) {
      this.error = '还没有配对电脑';
      return;
    }
    if (this.uploading) {
      return;
    }
    let uris: string[] = [];
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const documentPicker = new picker.DocumentViewPicker(getContext(this));
      uris = await documentPicker.select(options);
    } catch (err) {
      Logger.warn(`${TAG} 选文件失败`);
      return;
    }
    if (uris.length === 0) {
      return;
    }
    const uri = uris[0];
    const name = nameOfUri(uri);
    this.uploading = true;
    this.progress = 0;
    this.error = '';
    this.uploadLabel = `正在上传 ${name}`;
    try {
      const done: UploadFinished = await api.upload(uri, name, '', (sent: number, total: number) => {
        this.progress = total > 0 ? Math.floor(sent * 100 / total) : 0;
      });
      this.progress = 100;
      this.uploadLabel = `已传到 ${done.path.length > 0 ? done.path : done.name}`;
    } catch (err) {
      this.uploadLabel = '';
      this.error = `上传失败：${filesErrorText(err as Object)}`;
    } finally {
      this.uploading = false;
    }
  }

  // ------------------------------------------------------------ 视图

  @Builder
  headerBar() {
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
        Text(baseName(this.path).length > 0 ? baseName(this.path) : '根目录')
          .fontSize(Theme.fontTitle)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.path.length > 0 ? this.path : '电脑主目录')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: Theme.gapXs, right: Theme.gapXs })

      SymbolGlyph(Icons.add)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.brandPrimary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('新建文件')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.openNew();
        })
      SymbolGlyph(Icons.upload)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.brandPrimary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('上传文件到电脑')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.pickAndUpload();
        })
      SymbolGlyph(Icons.refresh)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelSecondary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('刷新目录')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.refresh();
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: Theme.gapXs, right: Theme.gapSm })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  crumbBar() {
    Row() {
      Text('根目录')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.brandPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minHeight: Theme.touchTarget })
        .padding({ left: Theme.gapSm, right: Theme.gapSm })
        .backgroundColor(Theme.bgLayer3)
        .borderRadius(Theme.radiusMd)
        .margin({ right: 6 })
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
        .onClick(() => {
          this.load('', false);
        })
      ForEach(this.crumbs, (crumb: DirCrumb) => {
        Text(crumb.name.length > 0 ? crumb.name : crumb.path)
          .fontSize(Theme.fontTiny)
          .fontColor(crumb.path === this.path ? Theme.labelPrimary : Theme.labelSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minHeight: Theme.touchTarget })
          .padding({ left: Theme.gapSm, right: Theme.gapSm })
          .backgroundColor(Theme.bgLayer3)
          .borderRadius(Theme.radiusMd)
          .margin({ right: 6 })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
          .onClick(() => {
            this.goCrumb(crumb);
          })
      }, (crumb: DirCrumb) => `crumb|${crumb.path}`)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  statusBar() {
    if (this.error.length > 0) {
      Text(this.error)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.stateErrorPrimary)
        .width('100%')
        .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 6 })
    }
    if (this.uploadLabel.length > 0) {
      Row() {
        Text(this.uploadLabel)
          .fontSize(Theme.fontTiny)
          .fontColor(this.error.length > 0 ? Theme.stateErrorPrimary : Theme.stateSuccessPrimary)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 6 })
    }
    if (this.uploading) {
      Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
        .width('100%')
        .color(Theme.brandPrimary)
        .backgroundColor(Theme.bgLayer3)
        .height(4)
        .accessibilityText(`上传进度 ${this.progress}%`)
    }
  }

  @Builder
  entryRow(entry: FileEntry) {
    Row() {
      SymbolGlyph(entry.isDir ? Icons.folder : Icons.file)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .margin({ right: Theme.gapSm })
      Column() {
        Text(entry.name)
          .fontSize(Theme.fontBody)
          .fontColor(entry.hidden ? Theme.labelTertiary : Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(entry.isDir ? '文件夹' : formatSize(entry.size))
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      if (entry.isDir) {
        SymbolGlyph(Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.onEntry(entry);
    })
    .gesture(
      LongPressGesture({ repeat: false, duration: 400 })
        .onAction(() => {
          this.openMenu(entry);
        })
    )
  }

  @Builder
  listBody() {
    if (this.loading && this.entries.length === 0) {
      Column() {
        LoadingProgress()
          .width(40)
          .height(40)
          .color(Theme.brandPrimary)
        Text('读取目录…')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .margin({ top: 10 })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else if (this.entries.length === 0) {
      Column() {
        Text('这个文件夹是空的')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelSecondary)
        Text('文件都在你配对的电脑上：去那边的这个目录新建或放入文件，再回来刷新。')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .textAlign(TextAlign.Center)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm })
        Text('刷新目录')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.brandPrimary)
          .textAlign(TextAlign.Center)
          .constraintSize({ minHeight: Theme.touchTarget })
          .padding({ left: Theme.gapLg, right: Theme.gapLg })
          .margin({ top: Theme.gap })
          .borderRadius(Theme.radiusMd)
          .backgroundColor(Theme.bgLayer3)
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
          .onClick(() => {
            this.refresh();
          })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      List() {
        if (this.path.length > 0 && this.crumbs.length > 0) {
          ListItem() {
            Row() {
              SymbolGlyph(Icons.undo)
                .fontSize(Theme.iconSizeSm)
                .fontColor([Theme.brandPrimary])
              Text('返回上一级')
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.brandPrimary)
                .margin({ left: Theme.gapXs })
            }
            .width('100%')
            .constraintSize({ minHeight: Theme.rowHeight })
            .padding({ left: Theme.gutter, right: Theme.gutter })
            .alignItems(VerticalAlign.Center)
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.goUp();
            })
          }
        }
        ForEach(this.entries, (entry: FileEntry) => {
          ListItem() {
            this.entryRow(entry)
          }
        }, (entry: FileEntry) => entry.path)
        if (this.truncated) {
          ListItem() {
            Text('这个目录太大了，宿主只回了前一部分')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.stateWarnPrimary)
              .width('100%')
              .padding({ left: Theme.gutter, top: 12, bottom: 12 })
          }
        }
      }
      .width('100%')
      .layoutWeight(1)
      .divider({ strokeWidth: 0.5, color: Theme.borderL2 })
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  /** 长按半模态内容：查看 / 重命名 / 删除。 */
  @Builder
  menuSheetBody() {
    Column() {
      Row() {
        Text(this.menuName)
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
            this.closeSheet();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('查看')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.brandPrimary)
          .constraintSize({ minHeight: Theme.touchTarget })
          .padding({ right: Theme.gapLg })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.openViewer({
              name: this.menuName, path: this.menuPath, isDir: false,
              size: 0, modified: 0, hidden: false
            });
          })
        Text('重命名')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .constraintSize({ minHeight: Theme.touchTarget })
          .padding({ right: Theme.gapLg })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.openRename();
          })
        Blank()
        Text('删除')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.stateErrorPrimary)
          .constraintSize({ minHeight: Theme.touchTarget })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.doDelete();
          })
      }
      .width('100%')
      .margin({ top: Theme.gapXs })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gap, bottom: Theme.gapLg })
  }

  /** 全屏文本查看层。 */
  @Builder
  viewerSheet() {
    if (this.viewing) {
      Column() {
        Row() {
          Text(this.viewName)
            .fontSize(Theme.fontBody)
            .fontColor(Theme.labelPrimary)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          SymbolGlyph(Icons.close)
            .fontSize(Theme.iconSize)
            .fontColor([Theme.labelSecondary])
            .width(Theme.touchTarget)
            .height(Theme.touchTarget)
            .accessibilityText('关闭查看')
            .stateStyles({ pressed: { .opacity(0.6) } })
            .onClick(() => {
              this.closeViewer();
            })
        }
        .width('100%')
        .padding({ left: Theme.gutter, right: Theme.gutter, top: 10, bottom: 6 })
        .alignItems(VerticalAlign.Center)

        Text(this.viewNote)
          .fontSize(Theme.fontTiny)
          .fontColor(this.viewText.length > 0 ? Theme.labelTertiary : Theme.stateWarnPrimary)
          .width('100%')
          .padding({ left: Theme.gutter, right: Theme.gutter, bottom: 8 })
          .maxLines(3)

        Scroll() {
          Text(this.viewText.length > 0 ? this.viewText : '（没有可显示的内容）')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelPrimary)
            .width('100%')
            .textAlign(TextAlign.Start)
            .padding(Theme.gutter)
            .backgroundColor(Theme.markdownCodeBlock)
            .borderRadius(Theme.radiusMd)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: Theme.gap, right: Theme.gap, bottom: Theme.gap })
        .align(Alignment.TopStart)
        .scrollBar(BarState.Auto)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Theme.bgBase)
    }
  }

  /** 新建 / 改名共用的输入半模态内容（带输入框，靠键盘避让）。 */
  @Builder
  inputSheetBody() {
    Column() {
      Text(this.sheetKind === 'rename' ? '重命名' : '新建文件')
        .fontSize(Theme.fontTitle)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .width('100%')
      Text(this.sheetKind === 'rename' ? '只填文件名，不能带路径。' : `在当前目录新建一个空文件：${baseName(this.path)}`)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelSecondary)
        .width('100%')
        .margin({ top: 6 })
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      TextInput({ text: this.inputName, placeholder: '例如 notes.md' })
        .width('100%')
        .height(44)
        .margin({ top: 12 })
        .backgroundColor(Theme.markdownInlineCode)
        .fontColor(Theme.labelPrimary)
        .placeholderColor(Theme.labelTertiary)
        .borderRadius(Theme.radiusMd)
        .onChange((value: string) => {
          this.inputName = value;
        })
      Row() {
        Blank()
        Text('取消')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelSecondary)
          .textAlign(TextAlign.Center)
          .constraintSize({ minHeight: Theme.touchTarget })
          .padding({ left: Theme.gapLg, right: Theme.gapLg })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.closeSheet();
          })
        Text(this.sheetKind === 'rename' ? '改名' : '创建')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelOnColor)
          .textAlign(TextAlign.Center)
          .constraintSize({ minHeight: Theme.touchTarget })
          .padding({ left: Theme.gapLg, right: Theme.gapLg })
          .backgroundColor(this.busy ? Theme.stateBusinessTertiary : Theme.brandPrimary)
          .borderRadius(Theme.radiusMd)
          .margin({ left: Theme.gapSm })
          .stateStyles({ pressed: { .opacity(0.7) } })
          .onClick(() => {
            if (this.sheetKind === 'rename') {
              this.doRename();
            } else {
              this.doCreate();
            }
          })
      }
      .width('100%')
      .margin({ top: Theme.gap })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapLg, bottom: Theme.gapLg })
  }

  /** 半模态内容分发：一个组件只能挂一个 bindSheet，用 sheetKind 区分菜单 / 输入。 */
  @Builder
  sheetBody() {
    if (this.sheetKind === 'menu') {
      this.menuSheetBody()
    } else {
      this.inputSheetBody()
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景层：铺到状态栏 / 手势条下面；真正的内容保持默认安全区避让
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.headerBar()
        this.crumbBar()
        this.statusBar()
        this.listBody()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Theme.bgBase)
      .alignItems(HorizontalAlign.Start)

      this.viewerSheet()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
    .bindSheet($$this.sheetOpen, this.sheetBody(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onDisappear: () => {
        this.sheetOpen = false;
        this.sheetKind = '';
      }
    })
  }
}