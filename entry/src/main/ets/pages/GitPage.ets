import { promptAction } from '@kit.ArkUI';
import { appState } from '../common/AppState';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import {
  ApiGit, gitErrorText, emptyRepo, emptyStatus, emptyDiff, emptyCommitDetail, LOG_PAGE, MESSAGE_MAX,
  GitRepoInfo, GitRepoEntry, GitStatus, GitFileEntry, GitDiff, GitHunk, GitDiffLine,
  GitCommitRow, GitCommitDetail, GitCommitFile, GitBranchInfo, GitWorkspace, GitModel
} from '../service/ApiGit';

/** 等宽字体（设备上没有该族时自动回退） */
const MONO: string = 'monospace';

function toast(msg: string): void {
  promptAction.showToast({ message: msg, duration: 2200 });
}

/** 路径比较用：统一分隔符、去尾斜杠、小写 */
function pathKey(p: string): string {
  let s: string = p.replace(/\\/g, '/');
  while (s.length > 1 && s.endsWith('/')) {
    s = s.slice(0, s.length - 1);
  }
  return s.toLowerCase();
}

/** ISO 时间裁成 “2026-11-30 08:33”（宿主给的是带时区的 ISO） */
function fmtTime(iso: string): string {
  if (iso.length >= 16 && iso.charAt(10) === 'T') {
    return `${iso.slice(0, 10)} ${iso.slice(11, 16)}`;
  }
  return iso;
}

function fileColor(status: string): ResourceColor {
  if (status === '?') {
    return Theme.brandPrimary;
  }
  if (status === 'U') {
    return Theme.stateErrorPrimary;
  }
  if (status === 'A') {
    return Theme.stateSuccessPrimary;
  }
  if (status === 'D') {
    return Theme.stateErrorPrimary;
  }
  if (status === 'R') {
    return Theme.stateWarnPrimary;
  }
  if (status === 'M') {
    return Theme.stateWarnPrimary;
  }
  return Theme.labelSecondary;
}

function kindColor(kind: string): ResourceColor {
  if (kind === 'add') {
    return Theme.stateSuccessPrimary;
  }
  if (kind === 'del') {
    return Theme.stateErrorPrimary;
  }
  return Theme.labelPrimary;
}

function kindSign(kind: string): string {
  if (kind === 'add') {
    return '+';
  }
  if (kind === 'del') {
    return '-';
  }
  return ' ';
}

function kindBg(kind: string): ResourceColor {
  if (kind === 'add') {
    return Theme.stateSuccessTertiary;
  }
  if (kind === 'del') {
    return Theme.stateErrorTertiary;
  }
  return Theme.markdownCodeBlock;
}

function lineNo(n: number): string {
  return n > 0 ? `${n}` : '';
}

/**
 * Git 页：仓库概览 / 状态三段 / diff / 暂存 / 提交（可让模型写信息）/ 推送 / 分支 / 日志。
 * 只做本地仓库；PR、forge、worktree 不在范围内。
 */
const PANE_LABELS: string[] = [];

@Component
export struct GitPage {
  nav: NavPathStack = new NavPathStack();
  /** Index 传来的路由参数（缺省空串时让用户自己选工作区） */
  @Prop sessionId: string = '';
  @Prop cwd: string = '';

  @State ready: boolean = false;
  @State failure: string = '';
  @State workspaces: GitWorkspace[] = [];
  @State wsIndex: number = -1;
  @State repos: GitRepoEntry[] = [];
  @State repoIndex: number = 0;
  @State repoRoot: string = '';
  @State repo: GitRepoInfo = emptyRepo();
  @State status: GitStatus = emptyStatus();
  @State branches: GitBranchInfo[] = [];
  @State branchCurrent: string = '';
  @State branchDetached: boolean = false;
  @State logRows: GitCommitRow[] = [];
  @State logHasMore: boolean = false;
  @State logMoreBusy: boolean = false;
  @State paneIndex: number = 0;
  @State busy: string = '';
  @State acting: string = '';
  @State committing: boolean = false;
  @State pushing: boolean = false;
  @State checkingOut: boolean = false;
  @State aiBusy: boolean = false;
  @State message: string = '';
  @State models: GitModel[] = [];
  @State modelIndex: number = 0;

  @State diffOpen: boolean = false;
  @State diffLoading: boolean = false;
  @State diffTitle: string = '';
  @State diffSub: string = '';
  @State diffData: GitDiff = emptyDiff();
  @State showOpen: boolean = false;
  @State showLoading: boolean = false;
  @State showData: GitCommitDetail = emptyCommitDetail();

  aboutToAppear(): void {
    this.init();
  }

  /* ------------------------------ 数据加载 ------------------------------ */

  private gitClient(): ApiGit | undefined {
    const api = appState.api;
    if (api === undefined) {
      toast('还没配对电脑');
      return undefined;
    }
    return new ApiGit(api);
  }

  private wsId(): string {
    if (this.wsIndex < 0 || this.wsIndex >= this.workspaces.length) {
      return '';
    }
    return this.workspaces[this.wsIndex].workspaceId;
  }

  private fail(prefix: string, err: Error): void {
    const text = gitErrorText(err);
    this.failure = `${prefix}：${text}`;
    Logger.warn('git', `${prefix}: ${err.message}`);
  }

  private async init(): Promise<void> {
    this.ready = false;
    this.failure = '';
    this.busy = 'init';
    const git = this.gitClient();
    if (git === undefined) {
      this.failure = '还没配对电脑，无法读取仓库';
      this.busy = '';
      this.ready = true;
      return;
    }
    try {
      const all: GitWorkspace[] = await git.workspaces();
      const list: GitWorkspace[] = [];
      for (const w of all) {
        if (w.isRepo) {
          list.push(w);
        }
      }
      this.workspaces = list;
      if (list.length === 0) {
        this.failure = '没有找到 git 仓库工作区：先在电脑上把项目目录加入工作区';
        this.ready = true;
        this.busy = '';
        return;
      }
      let pick: number = 0;
      const want: string = pathKey(this.cwd);
      if (want.length > 0) {
        for (let i = 0; i < list.length; i++) {
          const p = pathKey(list[i].path);
          const r = pathKey(list[i].root);
          if (p === want || r === want || (r.length > 0 && want.startsWith(r))) {
            pick = i;
            break;
          }
        }
      }
      await this.activate(pick);
    } catch (err) {
      this.failure = gitErrorText(err);
      Logger.warn('git', `init: ${err.message}`);
    } finally {
      this.busy = '';
      this.ready = true;
    }
  }

  /** 选中第 index 个工作区，刷新仓库 + 状态 + 分支 + 日志 */
  private async activate(index: number): Promise<void> {
    if (index < 0 || index >= this.workspaces.length) {
      return;
    }
    this.wsIndex = index;
    this.repoIndex = 0;
    this.repoRoot = '';
    this.repos = [];
    await this.loadRepo();
    await this.loadStatus();
    await this.loadBranches();
    await this.loadLog(true);
  }

  private async loadRepo(): Promise<void> {
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    try {
      const info: GitRepoInfo = await git.repo(this.wsId(), this.repoRoot);
      if (this.repos.length === 0) {
        const nextRepos: GitRepoEntry[] = info.repos;
        let nextIndex: number = 0;
        const want: string = pathKey(this.cwd);
        if (want.length > 0) {
          for (let i = 0; i < nextRepos.length; i++) {
            const r = pathKey(nextRepos[i].root);
            if (r === want || (r.length > 0 && want.startsWith(r))) {
              nextIndex = i;
              break;
            }
          }
        }
        this.repos = nextRepos;
        this.repoIndex = nextIndex;
        const chosen: string = nextIndex < nextRepos.length ? nextRepos[nextIndex].root : '';
        if (chosen.length > 0 && pathKey(chosen) !== pathKey(info.root)) {
          this.repoRoot = chosen;
          await this.loadRepo();
          return;
        }
      }
      this.repo = info;
    } catch (err) {
      this.fail('读取仓库失败', err);
    }
  }

  private async loadStatus(): Promise<void> {
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    try {
      const s: GitStatus = await git.status(this.wsId(), this.repoRoot);
      this.status = s;
    } catch (err) {
      this.fail('读取状态失败', err);
    }
  }

  private async loadBranches(): Promise<void> {
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    try {
      const b: GitBranchInfo[] = [];
      const res = await git.branches(this.wsId(), this.repoRoot);
      for (const it of res.branches) {
        b.push(it);
      }
      this.branches = b;
      this.branchCurrent = res.current;
      this.branchDetached = res.detached;
    } catch (err) {
      this.fail('读取分支失败', err);
    }
  }

  private async loadLog(reset: boolean): Promise<void> {
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    const skip: number = reset ? 0 : this.logRows.length;
    try {
      const page = await git.log(this.wsId(), this.repoRoot, LOG_PAGE, skip);
      const rows: GitCommitRow[] = reset ? [] : this.logRows.slice();
      for (const c of page.commits) {
        rows.push(c);
      }
      this.logRows = rows;
      this.logHasMore = page.hasMore;
    } catch (err) {
      this.fail('读取日志失败', err);
    }
  }

  private async refreshAll(): Promise<void> {
    if (this.busy.length > 0 || this.wsIndex < 0) {
      return;
    }
    this.busy = 'refresh';
    this.failure = '';
    try {
      await this.loadRepo();
      await this.loadStatus();
      await this.loadBranches();
      await this.loadLog(true);
    } finally {
      this.busy = '';
    }
  }

  /* ------------------------------ 暂存 / 取消暂存 ------------------------------ */

  private async stageOne(f: GitFileEntry): Promise<void> {
    if (this.acting.length > 0) {
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.acting = `stage:${f.path}`;
    try {
      const s: GitStatus = await git.stageFiles(this.wsId(), this.repoRoot, [f.path]);
      this.status = s;
      await this.loadRepo();
    } catch (err) {
      this.fail('暂存失败', err);
    } finally {
      this.acting = '';
    }
  }

  private async unstageOne(f: GitFileEntry): Promise<void> {
    if (this.acting.length > 0) {
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.acting = `unstage:${f.path}`;
    try {
      const s: GitStatus = await git.unstageFiles(this.wsId(), this.repoRoot, [f.path]);
      this.status = s;
      await this.loadRepo();
    } catch (err) {
      this.fail('取消暂存失败', err);
    } finally {
      this.acting = '';
    }
  }

  private async stageAll(): Promise<void> {
    if (this.acting.length > 0) {
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.acting = 'stage:all';
    try {
      const s: GitStatus = await git.stageAll(this.wsId(), this.repoRoot);
      this.status = s;
      await this.loadRepo();
    } catch (err) {
      this.fail('全部暂存失败', err);
    } finally {
      this.acting = '';
    }
  }

  private async unstageAll(): Promise<void> {
    if (this.acting.length > 0) {
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.acting = 'unstage:all';
    try {
      const s: GitStatus = await git.unstageAll(this.wsId(), this.repoRoot);
      this.status = s;
      await this.loadRepo();
    } catch (err) {
      this.fail('全部取消暂存失败', err);
    } finally {
      this.acting = '';
    }
  }

  /* ------------------------------ 提交 ------------------------------ */

  private async aiMessage(): Promise<void> {
    if (this.aiBusy || this.committing) {
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.aiBusy = true;
    try {
      if (this.models.length === 0) {
        const list: GitModel[] = await git.models();
        this.models = list;
        this.modelIndex = 0;
      }
      if (this.models.length === 0) {
        toast('电脑上没有可用的模型');
        return;
      }
      const idx: number = this.modelIndex < this.models.length ? this.modelIndex : 0;
      const m: GitModel = this.models[idx];
      const text: string = await git.commitMessage(this.wsId(), this.repoRoot, m.provider, m.model);
      if (text.length === 0) {
        toast('模型没有给出内容');
        return;
      }
      this.message = text;
    } catch (err) {
      this.fail('生成提交信息失败', err);
    } finally {
      this.aiBusy = false;
    }
  }

  private async commit(): Promise<void> {
    if (this.committing) {
      return;
    }
    const text: string = this.message.trim();
    if (text.length === 0) {
      toast('先写提交信息，或让模型写');
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.committing = true;
    this.failure = '';
    try {
      const res = await git.commit(this.wsId(), this.repoRoot, text);
      this.message = '';
      toast(`已提交 ${res.shortHash}`);
      await this.loadRepo();
      await this.loadStatus();
      await this.loadLog(true);
      await this.loadBranches();
    } catch (err) {
      this.fail('提交失败', err);
    } finally {
      this.committing = false;
    }
  }

  private cycleModel(): void {
    if (this.models.length <= 1) {
      return;
    }
    this.modelIndex = (this.modelIndex + 1) % this.models.length;
    toast(`模型：${this.modelLabel()}`);
  }

  private modelLabel(): string {
    if (this.models.length === 0) {
      return '默认模型';
    }
    const idx: number = this.modelIndex < this.models.length ? this.modelIndex : 0;
    const m: GitModel = this.models[idx];
    return this.models.length > 1 ? `${m.name}（点我切换）` : m.name;
  }

  /* ------------------------------ 推送 / 切分支 ------------------------------ */

  private askPush(): void {
    if (this.pushing || this.busy.length > 0) {
      return;
    }
    if (this.repo.detached) {
      toast('游离 HEAD 无法推送');
      return;
    }
    if (this.repo.upstream.length === 0) {
      toast('当前分支没有上游分支');
      return;
    }
    AlertDialog.show({
      title: '推送分支',
      message: `把本地的 ${this.repo.branch} 推到 ${this.repo.upstream}？宿主不会强制推送。`,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        fontColor: Theme.labelSecondary,
        action: () => {
        }
      },
      secondaryButton: {
        value: '推送',
        fontColor: Theme.brandPrimary,
        action: () => {
          this.doPush();
        }
      }
    });
  }

  private async doPush(): Promise<void> {
    if (this.pushing) {
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.pushing = true;
    this.failure = '';
    try {
      const res = await git.push(this.wsId(), this.repoRoot);
      toast(res.branch.length > 0 ? `已推送 ${res.branch}` : '已推送');
      await this.loadRepo();
      await this.loadLog(true);
    } catch (err) {
      this.fail('推送失败', err);
    } finally {
      this.pushing = false;
    }
  }

  private askCheckout(name: string): void {
    if (this.checkingOut || this.busy.length > 0) {
      return;
    }
    AlertDialog.show({
      title: '切换分支',
      message: `切换到 ${name}？工作区有未提交改动时宿主会拒绝这次切换。`,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        fontColor: Theme.labelSecondary,
        action: () => {
        }
      },
      secondaryButton: {
        value: '切换',
        fontColor: Theme.brandPrimary,
        action: () => {
          this.doCheckout(name);
        }
      }
    });
  }

  private async doCheckout(name: string): Promise<void> {
    if (this.checkingOut) {
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.checkingOut = true;
    this.failure = '';
    try {
      const res = await git.checkout(this.wsId(), this.repoRoot, name);
      toast(`已切到 ${res.branch}`);
      await this.loadRepo();
      await this.loadStatus();
      await this.loadBranches();
      await this.loadLog(true);
    } catch (err) {
      this.fail('切换分支失败', err);
    } finally {
      this.checkingOut = false;
    }
  }

  /* ------------------------------ diff / 提交摘要 ------------------------------ */

  private async loadDiff(path: string, staged: boolean, commit: string): Promise<void> {
    animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
      this.diffOpen = true;
    });
    this.diffLoading = true;
    this.diffTitle = path;
    this.diffSub = staged ? '已暂存' : (commit.length > 0 ? commit.slice(0, 7) : '工作区');
    this.diffData = emptyDiff();
    const git = this.gitClient();
    if (git === undefined) {
      this.diffLoading = false;
      return;
    }
    try {
      const d: GitDiff = await git.diff(this.wsId(), this.repoRoot, path, staged, commit);
      this.diffData = d;
      if (d.path.length > 0) {
        this.diffTitle = d.path;
      }
    } catch (err) {
      this.diffOpen = false;
      this.fail('读取 diff 失败', err);
    } finally {
      this.diffLoading = false;
    }
  }

  private async openShow(hash: string): Promise<void> {
    animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
      this.showOpen = true;
    });
    this.showLoading = true;
    this.showData = emptyCommitDetail();
    const git = this.gitClient();
    if (git === undefined) {
      this.showLoading = false;
      return;
    }
    try {
      const d: GitCommitDetail = await git.show(this.wsId(), this.repoRoot, hash);
      this.showData = d;
    } catch (err) {
      this.showOpen = false;
      this.fail('读取提交摘要失败', err);
    } finally {
      this.showLoading = false;
    }
  }

  /* ------------------------------ 顶部能力提示 ------------------------------ */

  private canText(): string {
    if (!this.repo.isRepo) {
      return '这个目录不是 git 仓库';
    }
    if (this.repo.detached) {
      return 'HEAD 处于游离状态：能看能提交，但切分支前请先 checkout 一个分支';
    }
    if (this.status.conflicted.length > 0) {
      return '有未解决的冲突：先解决冲突再提交或切分支';
    }
    if (this.status.staged.length === 0) {
      return '暂存区为空：暂存文件后才能提交';
    }
    return `可以提交：${this.status.staged.length} 个文件已暂存`;
  }

  private syncText(): string {
    if (this.repo.detached) {
      return '游离 HEAD，无法推送';
    }
    if (this.repo.upstream.length === 0) {
      return '没有上游分支，无法推送';
    }
    if (this.repo.ahead === 0 && this.repo.behind === 0) {
      return `与 ${this.repo.upstream} 同步`;
    }
    return `↑${this.repo.ahead} ↓${this.repo.behind}`;
  }

  private branchLabel(): string {
    if (this.repo.detached) {
      return `detached @ ${this.repo.head}`;
    }
    return this.repo.branch.length > 0 ? this.repo.branch : '未知分支';
  }

  /* ------------------------------ 视图 ------------------------------ */

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景层：铺到状态栏 / 手势条下面；真正的内容保持默认安全区避让
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.TopBar()
        if (this.failure.length > 0) {
          Row() {
            Text(this.failure)
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.stateErrorPrimary)
              .layoutWeight(1)
              .maxLines(3)
            Text('重试')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.brandPrimary)
              .height(Theme.touchTarget)
              .textAlign(TextAlign.Center)
              .padding({ left: 10, right: 10 })
              .accessibilityText('重试')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.failure = '';
                this.refreshAll();
              })
          }
          .width('100%')
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: 8 })
          .backgroundColor(Theme.stateErrorTertiary)
        }
        if (!this.ready) {
          Column() {
            LoadingProgress().width(34).height(34).color(Theme.brandPrimary)
            Text('正在读取仓库…').fontSize(Theme.fontSmall).fontColor(Theme.labelSecondary).margin({ top: 10 })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.workspaces.length === 0) {
          Column() {
            Text('没有可用的 git 仓库').fontSize(Theme.fontBody).fontColor(Theme.labelSecondary)
            Text('在电脑上把项目目录加进工作区后，回到这里点下面的按钮重新加载。').fontSize(Theme.fontSmall).fontColor(Theme.labelTertiary).margin({ top: 8 })
            Text('重新加载')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.brandPrimary)
              .height(Theme.touchTarget)
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16 })
              .margin({ top: 12 })
              .accessibilityText('重新加载')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.refreshAll();
              })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          this.PickerBar()
          this.OverviewCard()
          this.paneBar()
          Column() {
            if (this.paneIndex === 0) {
              this.ChangesPane()
              this.CommitBar()
            } else if (this.paneIndex === 1) {
              this.BranchesPane()
            } else {
              this.LogPane()
            }
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')

      if (this.showOpen) {
        this.ShowPanel()
      }
      if (this.diffOpen) {
        this.DiffPanel()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
  }


  /** 分区的切换条：自绘（SubTabBarStyle 在中文标签 + 固定 barHeight 下会把字压扁/盖住）。 */
  @Builder
  paneBar() {
    Row({ space: Theme.gapLg }) {
      ForEach(PANE_LABELS, (label: string, index: number) => {
        Text(label)
          .fontSize(Theme.fontSmall)
          .fontWeight(this.paneIndex === index ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.paneIndex === index ? Theme.labelPrimary : Theme.labelSecondary)
          .maxLines(1)
          .padding({ left: 2, right: 2, top: 6, bottom: 6 })
          .border({ width: { bottom: 2 }, color: this.paneIndex === index ? Theme.brandPrimary : Color.Transparent })
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.paneIndex = index;
            if (index === 2 && this.logRows.length === 0) {
              this.loadLog(true);
            }
          })
      }, (label: string) => label)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm })
  }

  @Builder
  TopBar() {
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
      Text('Git')
        .fontSize(Theme.fontTitle)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelPrimary)
        .layoutWeight(1)
      if (this.busy.length > 0 || this.pushing || this.checkingOut) {
        LoadingProgress().width(20).height(20).color(Theme.brandPrimary).margin({ right: 6 })
      }
      Text('刷新')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .height(Theme.touchTarget)
        .textAlign(TextAlign.Center)
        .padding({ left: 10, right: 10 })
        .accessibilityText('刷新')
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        .onClick(() => {
          this.refreshAll();
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: 6, right: 10 })
  }

  /** 工作区 / 多仓库选择（只有一个时不占地方） */
  @Builder
  PickerBar() {
    if (this.workspaces.length > 1 || this.repos.length > 1) {
      Scroll() {
        Row() {
          if (this.workspaces.length > 1) {
            ForEach(this.workspaces, (w: GitWorkspace, i: number) => {
              Text(w.title.length > 0 ? w.title : w.path)
                .fontSize(Theme.fontTiny)
                .fontColor(i === this.wsIndex ? Theme.labelOnColor : Theme.labelSecondary)
                .backgroundColor(i === this.wsIndex ? Theme.brandPrimary : Theme.bgLayer2)
                .borderRadius(Theme.radiusMd)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .margin({ right: 6 })
                .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                .onClick(() => {
                  if (i === this.wsIndex || this.busy.length > 0) {
                    return;
                  }
                  this.activate(i);
                })
            }, (w: GitWorkspace, i: number) => `ws:${w.workspaceId}:${i === this.wsIndex}`)
          }
          if (this.repos.length > 1) {
            ForEach(this.repos, (r: GitRepoEntry, i: number) => {
              Text(r.relative.length > 0 ? r.relative : r.name)
                .fontSize(Theme.fontTiny)
                .fontColor(i === this.repoIndex ? Theme.labelOnColor : Theme.labelSecondary)
                .backgroundColor(i === this.repoIndex ? Theme.brandPrimary : Theme.bgLayer2)
                .borderRadius(Theme.radiusMd)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .margin({ right: 6 })
                .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                .onClick(() => {
                  if (i === this.repoIndex || this.busy.length > 0) {
                    return;
                  }
                  this.repoIndex = i;
                  this.repoRoot = this.repos[i].root;
                  this.repos = []; // 让 loadRepo 重新挑仓库
                  this.refreshAll();
                })
            }, (r: GitRepoEntry, i: number) => `repo:${r.root}:${i === this.repoIndex}`)
          }
        }
        .padding({ left: Theme.gutter, right: Theme.gutter })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .margin({ bottom: 4 })
    }
  }

  @Builder
  OverviewCard() {
    Column() {
      Row() {
        Text(this.branchLabel())
          .fontSize(Theme.fontBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.repo.detached ? Theme.stateWarnPrimary : Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.syncText())
          .fontSize(Theme.fontTiny)
          .fontColor(this.repo.ahead > 0 || this.repo.behind > 0 ? Theme.stateWarnPrimary : Theme.labelTertiary)
      }
      .width('100%')

      Text(this.repo.root.length > 0 ? this.repo.root : this.workspaces[this.wsIndex].path)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: 3 })

      Row() {
        Text(`已暂存 ${this.status.staged.length}`).fontSize(Theme.fontTiny).fontColor(Theme.stateSuccessPrimary)
        Text('·').fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary).margin({ left: 6, right: 6 })
        Text(`未暂存 ${this.status.unstaged.length}`).fontSize(Theme.fontTiny).fontColor(Theme.stateWarnPrimary)
        Text('·').fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary).margin({ left: 6, right: 6 })
        Text(`未跟踪 ${this.status.untracked.length}`).fontSize(Theme.fontTiny).fontColor(Theme.brandPrimary)
        if (this.status.conflicted.length > 0) {
          Text('·').fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary).margin({ left: 6, right: 6 })
          Text(`冲突 ${this.status.conflicted.length}`).fontSize(Theme.fontTiny).fontColor(Theme.stateErrorPrimary)
        }
        Blank()
        if (this.repo.upstream.length > 0) {
          Text('推送').fontSize(Theme.fontTiny).fontColor(Theme.brandPrimary)
            .height(Theme.touchTarget)
            .textAlign(TextAlign.Center)
            .padding({ left: 10, right: 10 })
            .accessibilityText('推送分支')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.askPush();
            })
        }
      }
      .width('100%')
      .margin({ top: 8 })

      Text(this.canText())
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .margin({ top: 6 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: 8 })
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .margin({ left: Theme.gutter, right: Theme.gutter })
  }

  /* ------------------------------ 变更 ------------------------------ */

  @Builder
  ChangesPane() {
    Scroll() {
      Column() {
        if (this.status.conflicted.length > 0) {
          Column() {
            Text('冲突文件（解决后再操作）')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.stateErrorPrimary)
              .width('100%')
              .margin({ bottom: 4 })
            ForEach(this.status.conflicted, (f: GitFileEntry) => {
              this.FileRow(f, false)
            }, (f: GitFileEntry) => `conflict:${f.path}:${f.status}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: 6 })
        }
        this.ChangeSection('已暂存', this.status.staged, true)
        this.ChangeSection('未暂存', this.status.unstaged, false)
        this.ChangeSection('未跟踪', this.status.untracked, false)
        if (this.status.staged.length === 0 && this.status.unstaged.length === 0
          && this.status.untracked.length === 0 && this.status.conflicted.length === 0) {
          Column() {
            Text('工作区干净，没有待处理的改动')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelTertiary)
            Text('改动会出现在这里：改完文件再回来暂存、提交。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .textAlign(TextAlign.Center)
              .margin({ top: 6 })
            Text('刷新状态')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.brandPrimary)
              .height(Theme.touchTarget)
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16 })
              .margin({ top: 6 })
              .accessibilityText('刷新状态')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.refreshAll();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .margin({ top: 36 })
        }
        if (this.acting.length > 0) {
          Text('处理中…').fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary).margin({ top: 8, left: Theme.gutter })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ bottom: 8 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  ChangeSection(title: string, files: GitFileEntry[], staged: boolean) {
    if (files.length > 0) {
      Column() {
        Row() {
          Text(`${title} ${files.length}`)
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
            .layoutWeight(1)
          Text(staged ? '全部取消暂存' : '全部暂存')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.brandPrimary)
            .height(Theme.touchTarget)
            .textAlign(TextAlign.Center)
            .padding({ left: 10, right: 10 })
            .accessibilityText(staged ? '全部取消暂存' : '全部暂存')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              if (staged) {
                this.unstageAll();
              } else {
                this.stageAll();
              }
            })
        }
        .width('100%')
        .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: 2 })

        ForEach(files, (f: GitFileEntry) => {
          this.FileRow(f, staged)
        }, (f: GitFileEntry) => `${f.stage}:${f.path}:${f.status}:${f.additions}:${f.deletions}`)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  FileRow(f: GitFileEntry, staged: boolean) {
    Row() {
      Text(f.status.length > 0 ? f.status : 'M')
        .fontSize(Theme.fontTiny)
        .fontWeight(FontWeight.Bold)
        .fontColor(fileColor(f.status))
        .width(18)
        .textAlign(TextAlign.Center)
      Column() {
        Text(f.path)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (f.oldPath.length > 0) {
          Text(`← ${f.oldPath}`)
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        Row() {
          if (f.additions > 0) {
            Text(`+${f.additions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateSuccessPrimary)
          }
          if (f.deletions > 0) {
            Text(`-${f.deletions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateErrorPrimary).margin({ left: 6 })
          }
          if (f.binary) {
            Text('二进制').fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary)
          }
        }
        .width('100%')
        .margin({ top: 1 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        this.loadDiff(f.path, staged, '');
      })

      if (f.status !== 'U') {
        if (staged) {
          Button('取消暂存')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelSecondary)
            .height(26)
            .padding({ left: 8, right: 8 })
            .backgroundColor(Theme.bgLayer3)
            .accessibilityText('取消暂存')
            .stateStyles({ pressed: { .backgroundColor(Theme.markdownInlineCode) } })
            .onClick(() => {
              this.unstageOne(f);
            })
        } else {
          Button('暂存')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelOnColor)
            .height(26)
            .padding({ left: 10, right: 10 })
            .backgroundColor(Theme.stateBusinessTertiary)
            .accessibilityText('暂存')
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.stageOne(f);
            })
        }
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 6 })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.loadDiff(f.path, staged, '');
    })
  }

  /* ------------------------------ 提交 ------------------------------ */

  @Builder
  CommitBar() {
    Column() {
      Row() {
        Text('提交信息').fontSize(Theme.fontTiny).fontColor(Theme.labelSecondary)
        Blank()
        Text(this.modelLabel())
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '55%' })
          .height(Theme.touchTarget)
          .accessibilityText('切换模型')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.cycleModel();
          })
      }
      .width('100%')

      TextArea({ text: this.message, placeholder: '一句话说清这次改了什么' })
        .height(64)
        .width('100%')
        .maxLength(MESSAGE_MAX)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .backgroundColor(Theme.bgLayer2)
        .borderRadius(Theme.radiusMd)
        .padding(8)
        .margin({ top: 4 })
        .onChange((value: string) => {
          this.message = value;
        })

      Row() {
        Button(this.aiBusy ? '模型生成中…' : '让模型写')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.brandPrimary)
          .height(30)
          .padding({ left: 10, right: 10 })
          .backgroundColor(Theme.bgLayer3)
          .accessibilityText('让模型写提交信息')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
          .enabled(!this.aiBusy && !this.committing)
          .onClick(() => {
            this.aiMessage();
          })
        Text(`${this.status.staged.length} 个已暂存`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ left: 8 })
        Blank()
        Button(this.committing ? '提交中…' : '提交')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelOnColor)
          .height(32)
          .padding({ left: 18, right: 18 })
          .backgroundColor(Theme.brandPrimary)
          .accessibilityText('提交')
          .stateStyles({ pressed: { .backgroundColor(Theme.stateBusinessTertiary) } })
          .opacity(this.status.staged.length > 0 && this.message.trim().length > 0 && !this.committing ? 1 : 0.45)
          .enabled(this.status.staged.length > 0 && this.message.trim().length > 0 && !this.committing)
          .onClick(() => {
            this.commit();
          })
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 10 })
    .backgroundColor(Theme.bgLayer1)
    .border({ width: { top: 0.5 }, color: Theme.borderL2 })
  }

  /* ------------------------------ 分支 ------------------------------ */

  @Builder
  BranchesPane() {
    Scroll() {
      Column() {
        if (this.branchDetached) {
          Text('当前是游离 HEAD，切到一个分支后才能继续')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.stateWarnPrimary)
            .width('100%')
            .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: 4 })
        }
        ForEach(this.branches, (b: GitBranchInfo) => {
          Column() {
            Row() {
              Text(b.name)
                .fontSize(Theme.fontSmall)
                .fontColor(b.current ? Theme.brandPrimary : (b.remote ? Theme.labelTertiary : Theme.labelPrimary))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (b.current) {
                Text('当前')
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.brandPrimary)
                  .border({ width: 1, color: Theme.stateBusinessTertiary, radius: 4 })
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              } else if (b.remote) {
                Text('远端')
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.labelTertiary)
                  .border({ width: 1, color: Theme.borderL2, radius: 4 })
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              }
            }
            .width('100%')

            Row() {
              if (b.lastCommitShort.length > 0) {
                Text(b.lastCommitShort).fontSize(Theme.fontTiny).fontColor(Theme.labelSecondary).fontFamily(MONO)
              }
              if (b.lastCommitTime.length > 0) {
                Text(fmtTime(b.lastCommitTime)).fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary).margin({ left: 8 })
              }
              if (b.upstream.length > 0) {
                Text(`→ ${b.upstream}`)
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.labelTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .margin({ left: 8 })
              }
              Blank()
              if (b.ahead > 0 || b.behind > 0) {
                Text(`↑${b.ahead} ↓${b.behind}`).fontSize(Theme.fontTiny).fontColor(Theme.stateWarnPrimary)
              }
            }
            .width('100%')
            .margin({ top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .constraintSize({ minHeight: Theme.rowHeight })
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 9, bottom: 9 })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            if (b.current || b.remote) {
              return;
            }
            this.askCheckout(b.name);
          })
        }, (b: GitBranchInfo) => `br:${b.name}:${b.current}:${b.ahead}:${b.behind}`)
        if (this.branches.length === 0) {
          Column() {
            Text('还没有分支')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelTertiary)
            Text('本地和远端都没有分支；先在电脑上完成第一次提交，或换一个有提交的仓库。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .textAlign(TextAlign.Center)
              .margin({ top: 6 })
            Text('重新加载')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.brandPrimary)
              .height(Theme.touchTarget)
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16 })
              .margin({ top: 6 })
              .accessibilityText('重新加载分支')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.refreshAll();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .margin({ top: 36 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ bottom: 12 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  /* ------------------------------ 历史 ------------------------------ */

  @Builder
  LogPane() {
    Scroll() {
      Column() {
        ForEach(this.logRows, (c: GitCommitRow) => {
          Column() {
            Text(c.subject.length > 0 ? c.subject : '(无标题)')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelPrimary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Row() {
              Text(c.shortHash).fontSize(Theme.fontTiny).fontColor(Theme.brandPrimary).fontFamily(MONO)
              Text(c.author).fontSize(Theme.fontTiny).fontColor(Theme.labelSecondary).margin({ left: 8 })
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
              Text(fmtTime(c.time)).fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary)
              Text(`+${c.additions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateSuccessPrimary).margin({ left: 6 })
              Text(`-${c.deletions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateErrorPrimary).margin({ left: 4 })
            }
            .width('100%')
            .margin({ top: 3 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .constraintSize({ minHeight: Theme.rowHeight })
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 10, bottom: 10 })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.openShow(c.hash);
          })
        }, (c: GitCommitRow) => `log:${c.hash}:${c.subject}`)

        if (this.logHasMore) {
          Row() {
            if (this.logMoreBusy) {
              LoadingProgress().width(18).height(18).color(Theme.brandPrimary)
            } else {
              Text('加载更多')
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.brandPrimary)
                .height(Theme.touchTarget)
                .textAlign(TextAlign.Center)
                .padding({ left: 16, right: 16 })
                .accessibilityText('加载更多提交')
                .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                .onClick(() => {
                  this.logMoreBusy = true;
                  this.loadLog(false).then(() => {
                    this.logMoreBusy = false;
                  });
                })
            }
          }
          .width('100%')
          .height(44)
          .justifyContent(FlexAlign.Center)
        }
        if (this.logRows.length === 0) {
          Column() {
            Text('还没有提交')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelTertiary)
            Text('这个仓库还没有提交记录；先在「变更」里暂存并提交一次，历史就会出现在这里。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .textAlign(TextAlign.Center)
              .margin({ top: 6 })
            Text('去变更里提交')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.brandPrimary)
              .height(Theme.touchTarget)
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16 })
              .margin({ top: 6 })
              .accessibilityText('去变更里提交')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
                  this.paneIndex = 0;
                });
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .margin({ top: 36 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ bottom: 12 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  /* ------------------------------ diff 面板 ------------------------------ */

  @Builder
  DiffPanel() {
    Column() {
      Row() {
        Column() {
          Text(this.diffTitle)
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelPrimary)
            .fontFamily(MONO)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row() {
            Text(this.diffSub).fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary)
            if (!this.diffLoading) {
              Text(`+${this.diffData.additions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateSuccessPrimary).margin({ left: 8 })
              Text(`-${this.diffData.deletions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateErrorPrimary).margin({ left: 4 })
              if (this.diffData.truncated) {
                Text('已截断').fontSize(Theme.fontTiny).fontColor(Theme.stateWarnPrimary).margin({ left: 8 })
              }
            }
          }
          .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSize)
          .fontColor([Theme.labelSecondary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('关闭差异面板')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
              this.diffOpen = false;
              this.diffData = emptyDiff();
            });
          })
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: 8, top: 8, bottom: 8 })
      .backgroundColor(Theme.bgLayer1)

      if (this.diffLoading) {
        Column() {
          LoadingProgress().width(30).height(30).color(Theme.brandPrimary)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.diffData.binary) {
        Column() {
          Text('二进制文件，不显示文本 diff')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelSecondary)
          Text('图片、压缩包这类文件没法按行比较；在电脑上用专门的工具看内容。')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .textAlign(TextAlign.Center)
            .margin({ top: 6 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .margin({ top: 40 })
      } else if (this.diffData.hunks.length === 0) {
        Column() {
          Text('没有可显示的差异')
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelTertiary)
          Text('这个文件在暂存区和工作区之间没有内容变化；改点东西再回来看看。')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .textAlign(TextAlign.Center)
            .margin({ top: 6 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .margin({ top: 40 })
      } else {
        Scroll() {
          Column() {
            ForEach(this.diffData.hunks, (h: GitHunk, hi: number) => {
              this.HunkBlock(h, hi)
            }, (h: GitHunk, hi: number) => `hunk:${hi}:${h.header}:${h.lines.length}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .backgroundColor(Theme.markdownCodeBlock)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
  }

  @Builder
  HunkBlock(h: GitHunk, hi: number) {
    Column() {
      Scroll() {
        Text(h.header)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelSecondary)
          .fontFamily(MONO)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .backgroundColor(Theme.bgLayer2)

      Scroll() {
        Column() {
          ForEach(h.lines, (l: GitDiffLine, li: number) => {
            Row() {
              Text(lineNo(l.oldLine))
                .fontSize(Theme.fontTiny)
                .fontFamily(MONO)
                .fontColor(Theme.labelTertiary)
                .width(34)
                .textAlign(TextAlign.End)
              Text(lineNo(l.newLine))
                .fontSize(Theme.fontTiny)
                .fontFamily(MONO)
                .fontColor(Theme.labelTertiary)
                .width(34)
                .textAlign(TextAlign.End)
                .margin({ right: 6 })
              Text(`${kindSign(l.kind)}${l.text}`)
                .fontSize(Theme.fontTiny)
                .fontFamily(MONO)
                .fontColor(kindColor(l.kind))
            }
            .backgroundColor(kindBg(l.kind))
            .height(19)
          }, (l: GitDiffLine, li: number) => `line:${hi}:${li}:${l.kind}:${l.text}`)
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 2, bottom: 2 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
    .border({ width: { bottom: 1 }, color: Theme.borderL2 })
  }

  /* ------------------------------ 提交摘要面板 ------------------------------ */

  @Builder
  ShowPanel() {
    Column() {
      Row() {
        Text(this.showLoading ? '提交' : `提交 ${this.showData.shortHash}`)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .layoutWeight(1)
        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSize)
          .fontColor([Theme.labelSecondary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('关闭提交详情')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
              this.showOpen = false;
              this.showData = emptyCommitDetail();
            });
          })
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: 8, top: 8, bottom: 8 })
      .backgroundColor(Theme.bgLayer1)

      if (this.showLoading) {
        Column() {
          LoadingProgress().width(30).height(30).color(Theme.brandPrimary)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column() {
            Text(this.showData.subject)
              .fontSize(Theme.fontBody)
              .fontColor(Theme.labelPrimary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Row() {
              Text(this.showData.shortHash).fontSize(Theme.fontTiny).fontColor(Theme.brandPrimary).fontFamily(MONO)
              Text(this.showData.author).fontSize(Theme.fontTiny).fontColor(Theme.labelSecondary).margin({ left: 8 })
              Text(fmtTime(this.showData.time)).fontSize(Theme.fontTiny).fontColor(Theme.labelTertiary)
                .layoutWeight(1).textAlign(TextAlign.End)
            }
            .width('100%')
            .margin({ top: 4 })

            Text(this.showData.message)
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelPrimary)
              .fontFamily(MONO)
              .width('100%')
              .padding(8)
              .backgroundColor(Theme.markdownCodeBlock)
              .borderRadius(Theme.radiusMd)
              .margin({ top: 8 })

            Row() {
              Text(`${this.showData.filesChanged} 个文件`).fontSize(Theme.fontTiny).fontColor(Theme.labelSecondary)
              Text(`+${this.showData.additions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateSuccessPrimary).margin({ left: 8 })
              Text(`-${this.showData.deletions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateErrorPrimary).margin({ left: 4 })
            }
            .width('100%')
            .margin({ top: 10, bottom: 4 })

            ForEach(this.showData.files, (f: GitCommitFile) => {
              Row() {
                Text(f.status)
                  .fontSize(Theme.fontTiny)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(fileColor(f.status))
                  .width(18)
                Text(f.path)
                  .fontSize(Theme.fontSmall)
                  .fontColor(Theme.labelPrimary)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`+${f.additions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateSuccessPrimary).margin({ left: 6 })
                Text(`-${f.deletions}`).fontSize(Theme.fontTiny).fontColor(Theme.stateErrorPrimary).margin({ left: 4 })
              }
              .width('100%')
              .constraintSize({ minHeight: 48 })
              .padding({ top: 7, bottom: 7 })
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.loadDiff(f.path, false, this.showData.hash);
              })
            }, (f: GitCommitFile) => `sf:${f.path}:${f.status}:${f.additions}:${f.deletions}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 10, bottom: 12 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
  }
}
