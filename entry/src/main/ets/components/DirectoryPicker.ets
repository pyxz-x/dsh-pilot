import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import { ApiBrowse, BrowseRoot, browseErrorText } from '../service/ApiBrowse';
import { DirCrumb, DirListing, FileEntry } from '../service/ApiFiles';

const TAG = 'DirectoryPicker';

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

/**
 * 目录选择器：本身就是一张卡片，由调用方塞进 bindSheet（系统的遮罩 / 虚线拖拽条 /
 * 下滑关闭都归调用方，这里不自己画半模态）。
 *
 * 两种用法：
 *   - 普通模式：从 roots 或 startPath 开始逐层进目录，点底部按钮选当前目录；
 *   - rootOnly：只看 roots 这一层（新建工作区场景），点中哪一项就直接选中。
 *
 * 数据层是 ApiBrowse（内部组合 ApiFiles），目录形状直接复用 FileEntry / DirCrumb / DirListing，
 * 宿主回包的 path / name / kind==='folder' 解析都在 ApiFiles 里，这里不重复实现。
 */
@Component
export struct DirectoryPicker {
  title: string = '选择目录';
  /** 打开时定位到的目录；空则先展示 roots 列表。 */
  startPath: string = '';
  /** true = 只能选 roots 里的顶层路径（新建工作区场景）。 */
  rootOnly: boolean = false;
  onPick: (path: string) => void = (path: string): void => {};
  onClose: () => void = (): void => {};

  @State roots: BrowseRoot[] = [];
  @State entries: FileEntry[] = [];
  @State crumbs: DirCrumb[] = [];
  @State cwd: string = '';
  @State loading: boolean = false;
  @State error: string = '';
  @State creating: boolean = false;
  /** 内联「新建文件夹」输入行是否展开。 */
  @State newOpen: boolean = false;
  @State newName: string = '';

  /** 同一时刻只跑一次目录请求（快速连点返回 / 行会重入）。 */
  private loadingNow: boolean = false;

  aboutToAppear(): void {
    this.cwd = this.startPath;
    this.loadRoots();
  }

  // ------------------------------------------------------------------ 数据

  private api(): ApiBrowse | undefined {
    const api = appState.api;
    if (api === undefined) {
      return undefined;
    }
    return new ApiBrowse(api.raw);
  }

  /**
   * 先拉 roots；普通模式下若已定位到 startPath，再补一次该目录的 listing。
   * roots 失败不挡住 listing —— roots 只用于「返回顶层」这一屏。
   */
  private async loadRoots(): Promise<void> {
    if (this.loadingNow) {
      return;
    }
    const api = this.api();
    if (api === undefined) {
      this.loading = false;
      this.error = '还没有配对电脑';
      return;
    }
    this.loadingNow = true;
    this.loading = true;
    this.error = '';
    try {
      this.roots = await api.roots();
    } catch (err) {
      this.error = browseErrorText(err as Object);
      Logger.warn(`${TAG} 拉取 roots 失败：${this.error}`);
    } finally {
      this.loading = false;
      this.loadingNow = false;
    }
    if (this.rootOnly || this.cwd.length === 0) {
      return;
    }
    await this.loadListing(this.cwd);
  }

  /** 列一个目录；listing.path 是宿主归一化后的绝对路径，用它回写 cwd。 */
  private async loadListing(path: string): Promise<void> {
    if (this.loadingNow) {
      return;
    }
    const api = this.api();
    if (api === undefined) {
      this.loading = false;
      this.error = '还没有配对电脑';
      return;
    }
    this.loadingNow = true;
    this.loading = true;
    this.error = '';
    try {
      const listing: DirListing = await api.listing(path);
      this.cwd = listing.path.length > 0 ? listing.path : path;
      this.crumbs = listing.crumbs;
      this.entries = sortEntries(listing.entries);
    } catch (err) {
      this.error = browseErrorText(err as Object);
      Logger.warn(`${TAG} 列目录失败：${this.error}`);
    } finally {
      this.loading = false;
      this.loadingNow = false;
    }
  }

  private retry(): void {
    if (this.showRoots()) {
      this.loadRoots();
      return;
    }
    this.loadListing(this.cwd);
  }

  // ------------------------------------------------------------------ 导航

  /** 当前这一屏是不是 roots（rootOnly 恒为 roots；普通模式只有 cwd 为空时才是）。 */
  private showRoots(): boolean {
    return this.rootOnly || this.cwd.length === 0;
  }

  private hasRows(): boolean {
    return this.showRoots() ? this.roots.length > 0 : this.entries.length > 0;
  }

  /** roots 没有 parent，listing 的上一级只能从 crumbs 的倒数第二跳取。 */
  private parentPath(): string {
    if (this.crumbs.length >= 2) {
      return this.crumbs[this.crumbs.length - 2].path;
    }
    return '';
  }

  private canGoUp(): boolean {
    return !this.rootOnly && this.cwd.length > 0;
  }

  private goUp(): void {
    if (!this.canGoUp()) {
      return;
    }
    const parent = this.parentPath();
    if (parent.length > 0) {
      this.loadListing(parent);
      return;
    }
    // 已经是某个盘的根，上一级就是 roots 那一屏。
    this.cwd = '';
    this.entries = [];
    this.crumbs = [];
    this.error = '';
    if (this.roots.length === 0) {
      this.loadRoots();
    }
  }

  private isRootPath(path: string): boolean {
    for (let i = 0; i < this.roots.length; i++) {
      if (this.roots[i].path === path) {
        return true;
      }
    }
    return false;
  }

  private canPick(): boolean {
    if (this.cwd.length === 0) {
      return false;
    }
    if (this.rootOnly) {
      return this.isRootPath(this.cwd);
    }
    return true;
  }

  private pick(): void {
    if (!this.canPick()) {
      return;
    }
    const path = this.cwd;
    this.onPick(path);
    this.onClose();
  }

  /** rootOnly 下点 roots 行 = 直接选中这一项。 */
  private pickRoot(root: BrowseRoot): void {
    this.cwd = root.path;
    this.onPick(root.path);
    this.onClose();
  }

  private onRoot(root: BrowseRoot): void {
    if (this.rootOnly) {
      this.pickRoot(root);
      return;
    }
    this.loadListing(root.path);
  }

  /** 点一条：目录进去，文件无反应。 */
  private onEntry(entry: FileEntry): void {
    if (entry.isDir) {
      this.loadListing(entry.path);
    }
  }

  // ------------------------------------------------------------------ 新建目录

  private openNew(): void {
    if (this.rootOnly || this.cwd.length === 0 || this.creating) {
      return;
    }
    this.newName = '';
    this.newOpen = true;
    this.error = '';
  }

  private cancelNew(): void {
    this.newOpen = false;
    this.newName = '';
  }

  private async createFolder(): Promise<void> {
    if (this.creating) {
      return;
    }
    const api = this.api();
    if (api === undefined) {
      this.error = '还没有配对电脑';
      return;
    }
    const name = this.newName.trim();
    if (name.length === 0) {
      this.error = '文件夹名字不能为空';
      return;
    }
    if (name.indexOf('/') >= 0 || name.indexOf('\\') >= 0) {
      this.error = '文件夹名字不能带路径分隔符';
      return;
    }
    const target = joinPath(this.cwd, name);
    this.creating = true;
    this.error = '';
    try {
      await api.createDir(target);
      this.newOpen = false;
      this.newName = '';
      await this.loadListing(target);
    } catch (err) {
      this.error = browseErrorText(err as Object);
      Logger.warn(`${TAG} 新建目录失败：${this.error}`);
    } finally {
      this.creating = false;
    }
  }

  // ------------------------------------------------------------------ UI

  build() {
    Column() {
      this.headerBar()
      this.pathBar()
      if (this.loading && !this.hasRows()) {
        this.skeletonRows()
      } else if (this.error.length > 0 && !this.hasRows()) {
        this.errorState()
      } else {
        this.listArea()
      }
      if (this.error.length > 0 && this.hasRows()) {
        this.errorBanner()
      }
      if (this.newOpen) {
        this.newFolderRow()
      }
      Divider()
        .color(Theme.borderL2)
      this.bottomBar()
    }
    .width('100%')
    .height('72%')
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusPanel)
    .clip(true)
  }

  /** 顶栏：标题 + 关闭。 */
  @Builder
  headerBar() {
    Row() {
      Text(this.title)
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
    .height(Theme.topBarHeight)
    .padding({ left: Theme.gutter, right: Theme.gapSm })
    .alignItems(VerticalAlign.Center)
  }

  /** 第二行：上一级 + 当前路径（单行省略）+ 新建文件夹入口。 */
  @Builder
  pathBar() {
    Row() {
      SymbolGlyph(Icons.arrowUp)
        .fontSize(Theme.iconSizeSm)
        .fontColor([this.canGoUp() ? Theme.labelSecondary : Theme.labelTertiary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('返回上一级')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.goUp();
        })

      Text(this.cwd.length > 0 ? this.cwd : '电脑上的位置')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapXs, bottom: Theme.gapXs })
        .backgroundColor(Theme.markdownCodeBlock)
        .borderRadius(Theme.radiusSm)

      if (!this.rootOnly && this.cwd.length > 0) {
        SymbolGlyph(Icons.add)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.brandPrimary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('新建文件夹')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.openNew();
          })
      }
    }
    .width('100%')
    .padding({ left: Theme.gapSm, right: Theme.gutter, bottom: Theme.gapSm })
    .alignItems(VerticalAlign.Center)
  }

  /** 列表区：roots / 空态 / 目录内容。骨架和错误态由 build 里先分流。 */
  @Builder
  listArea() {
    if (this.showRoots()) {
      if (this.roots.length === 0) {
        this.emptyState()
      } else {
        this.rootsList()
      }
    } else if (this.entries.length === 0) {
      this.emptyState()
    } else {
      this.entriesList()
    }
  }

  @Builder
  rootsList() {
    List() {
      ForEach(this.roots, (root: BrowseRoot) => {
        ListItem() {
          this.rootRow(root)
        }
      }, (root: BrowseRoot) => `root|${root.path}`)
    }
    .width('100%')
    .layoutWeight(1)
    .divider({ strokeWidth: 0.5, color: Theme.borderL2 })
    .edgeEffect(EdgeEffect.Spring)
    .scrollBar(BarState.Off)
  }

  @Builder
  entriesList() {
    List() {
      ForEach(this.entries, (entry: FileEntry) => {
        ListItem() {
          this.entryRow(entry)
        }
      }, (entry: FileEntry) => `entry|${entry.path}`)
    }
    .width('100%')
    .layoutWeight(1)
    .divider({ strokeWidth: 0.5, color: Theme.borderL2 })
    .edgeEffect(EdgeEffect.Spring)
    .scrollBar(BarState.Off)
  }

  @Builder
  rootRow(root: BrowseRoot) {
    Row() {
      SymbolGlyph(Icons.folder)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .margin({ right: Theme.gapSm })
      Text(root.label)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      SymbolGlyph(this.rootOnly ? Icons.check : Icons.chevronRight)
        .fontSize(Theme.iconSizeSm)
        .fontColor([this.rootOnly ? Theme.brandPrimary : Theme.labelTertiary])
    }
    .width('100%')
    .height(Theme.rowHeight)
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .alignItems(VerticalAlign.Center)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
    .onClick(() => {
      this.onRoot(root);
    })
  }

  @Builder
  entryRow(entry: FileEntry) {
    Row() {
      SymbolGlyph(entry.isDir ? Icons.folder : Icons.file)
        .fontSize(Theme.iconSizeSm)
        .fontColor([Theme.labelSecondary])
        .margin({ right: Theme.gapSm })
      Text(entry.name)
        .fontSize(Theme.fontBody)
        .fontColor(entry.hidden ? Theme.labelTertiary : Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (entry.isDir) {
        SymbolGlyph(Icons.chevronRight)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelTertiary])
      }
    }
    .width('100%')
    .height(Theme.rowHeight)
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .alignItems(VerticalAlign.Center)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
    .onClick(() => {
      this.onEntry(entry);
    })
  }

  /** 加载中：3 行呼吸骨架（不用整屏 LoadingProgress，尺寸与真实行一致不跳版）。 */
  @Builder
  skeletonRows() {
    Column() {
      this.skeletonRow()
      this.skeletonRow()
      this.skeletonRow()
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  skeletonRow() {
    Column()
      .width('100%')
      .height(Theme.rowHeight)
      .backgroundColor(Theme.bgLayer2)
      .borderRadius(Theme.radiusMd)
      .margin({ bottom: Theme.gapSm })
  }

  @Builder
  emptyState() {
    Column() {
      Text('没有子目录')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelSecondary)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  errorState() {
    Column() {
      Text(this.error)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.stateErrorPrimary)
        .textAlign(TextAlign.Center)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: Theme.gutter, right: Theme.gutter })
      Text('重试')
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
          this.retry();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  /** 已有内容时的小错误条（比如新建目录失败），不顶掉列表。 */
  @Builder
  errorBanner() {
    Text(this.error)
      .fontSize(Theme.fontSmall)
      .fontColor(Theme.stateErrorPrimary)
      .width('100%')
      .maxLines(2)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapXs, bottom: Theme.gapXs })
  }

  /** 内联新建文件夹：就地输入，不另开一层半模态。 */
  @Builder
  newFolderRow() {
    Row() {
      TextInput({ text: this.newName, placeholder: '新文件夹名字' })
        .layoutWeight(1)
        .height(Theme.touchTarget)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .placeholderColor(Theme.labelTertiary)
        .backgroundColor(Theme.markdownInlineCode)
        .borderRadius(Theme.radiusMd)
        .onChange((value: string) => {
          this.newName = value;
        })
      Text('取消')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelSecondary)
        .textAlign(TextAlign.Center)
        .constraintSize({ minHeight: Theme.touchTarget })
        .padding({ left: Theme.gap, right: Theme.gap })
        .margin({ left: Theme.gapSm })
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.cancelNew();
        })
      Text(this.creating ? '创建中…' : '创建')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelOnColor)
        .textAlign(TextAlign.Center)
        .constraintSize({ minHeight: Theme.touchTarget })
        .padding({ left: Theme.gapLg, right: Theme.gapLg })
        .margin({ left: Theme.gapSm })
        .backgroundColor(this.creating ? Theme.stateBusinessTertiary : Theme.brandPrimary)
        .borderRadius(Theme.radiusMd)
        .stateStyles({ pressed: { .opacity(0.7) } })
        .onClick(() => {
          this.createFolder();
        })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gapSm })
    .alignItems(VerticalAlign.Center)
  }

  /** 底部：当前路径 + 主按钮。 */
  @Builder
  bottomBar() {
    Row() {
      Text(this.cwd.length > 0 ? this.cwd : '还没选目录')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ right: Theme.gapSm })
      Text(this.rootOnly ? '选这个位置' : '选这个目录')
        .fontSize(Theme.fontBody)
        .fontColor(this.canPick() ? Theme.labelOnColor : Theme.labelTertiary)
        .fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center)
        .height(Theme.touchTarget)
        .padding({ left: Theme.gapLg, right: Theme.gapLg })
        .backgroundColor(this.canPick() ? Theme.brandPrimary : Theme.bgLayer3)
        .borderRadius(Theme.radiusPill)
        .accessibilityText(this.rootOnly ? '选这个位置' : '选这个目录')
        .stateStyles({ pressed: { .opacity(0.7) } })
        .onClick(() => {
          this.pick();
        })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapSm })
    .alignItems(VerticalAlign.Center)
  }
}
