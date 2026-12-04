/**
 * Git 页：仿 VSCode「源代码管理（Source Control）」侧栏的**单列**版本。
 *
 * 自上而下（手机 400vp 放不下左右两栏，所以整页只有一列）：
 *   1. 标题行：返回 + 「源代码管理」+ 忙碌指示
 *   2. 分支行：⎇ 分支名 + ↑↓ 同步数 + 刷新 / 拉取 / 推送 / 更多（bindPopup）
 *   3. 提交区：提交信息 TextArea + 「提交」（暂存区空时给「全部暂存并提交」）
 *   4. 分组列表（可折叠）：冲突 / 暂存的更改 / 更改 / 未跟踪
 *   5. 底部提示：当前能不能提交
 *
 * 浮层：更多菜单（bindPopup）、文件操作（bindSheet）、分支 / 历史 / 提交详情 / diff（全屏面板）。
 * 这里**没有**任何会话、消息气泡或 AI 聊天内容；提交信息一律手写。
 */
import { promptAction } from '@kit.ArkUI';
import { appState } from '../common/AppState';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import {
  ApiGit, gitErrorText, emptyRepo, emptyStatus, emptyDiff, emptyCommitDetail, LOG_PAGE, MESSAGE_MAX,
  GitRepoInfo, GitRepoEntry, GitStatus, GitFileEntry, GitDiff, GitHunk, GitDiffLine,
  GitCommitRow, GitCommitDetail, GitCommitFile, GitBranchInfo, GitWorkspace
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

/** 文件名：只留最后一段（VSCode 的树行是「文件名 + 灰色目录」） */
function baseName(p: string): string {
  const i: number = p.lastIndexOf('/');
  return i >= 0 ? p.slice(i + 1) : p;
}

/** 目录前缀（不含文件名）；根目录下返回空串 */
function dirName(p: string): string {
  const i: number = p.lastIndexOf('/');
  return i > 0 ? p.slice(0, i) : '';
}

/** 状态字母：未跟踪在 git 里是 `?`，VSCode 显示成 U */
function statusLetter(status: string): string {
  if (status === '?') {
    return 'U';
  }
  return status.length > 0 ? status : 'M';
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

/** 文件操作 sheet 的占位值（GitFileEntry 在 ApiGit 里没有空值工厂） */
function emptyFile(): GitFileEntry {
  return {
    path: '',
    oldPath: '',
    status: '',
    additions: 0,
    deletions: 0,
    binary: false,
    stage: ''
  };
}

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

  @State busy: string = '';
  @State acting: string = '';
  @State committing: boolean = false;
  @State pushing: boolean = false;
  @State checkingOut: boolean = false;
  @State message: string = '';

  /* 分组折叠状态（VSCode 的树节点） */
  @State collapsedConflict: boolean = false;
  @State collapsedStaged: boolean = false;
  @State collapsedChanges: boolean = false;
  @State collapsedUntracked: boolean = false;

  /* 更多菜单（bindPopup，锚在分支行右侧） */
  @State moreOpen: boolean = false;

  /* 文件操作（唯一的 bindSheet） */
  @State sheetOpen: boolean = false;
  @State sheetKind: string = '';
  @State sheetFile: GitFileEntry = emptyFile();
  @State sheetStaged: boolean = false;

  /* 浮层面板 */
  @State branchPanelOpen: boolean = false;
  @State logPanelOpen: boolean = false;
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

  private needStageAll(): boolean {
    return this.status.staged.length === 0
      && (this.status.unstaged.length + this.status.untracked.length) > 0;
  }

  private canCommit(): boolean {
    return this.status.staged.length > 0 && this.message.trim().length > 0
      && !this.committing && this.acting.length === 0;
  }

  private async commit(): Promise<void> {
    if (this.committing) {
      return;
    }
    const text: string = this.message.trim();
    if (text.length === 0) {
      toast('先写提交信息');
      return;
    }
    if (this.status.staged.length === 0) {
      toast('暂存区为空：先暂存文件，或用「全部暂存并提交」');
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

  /** 暂存区为空时的一步提交：先全部暂存，再提交 */
  private async stageAllThenCommit(): Promise<void> {
    if (this.committing || this.acting.length > 0) {
      return;
    }
    const text: string = this.message.trim();
    if (text.length === 0) {
      toast('先写提交信息');
      return;
    }
    const git = this.gitClient();
    if (git === undefined) {
      return;
    }
    this.committing = true;
    this.failure = '';
    try {
      const s: GitStatus = await git.stageAll(this.wsId(), this.repoRoot);
      this.status = s;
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
      this.branchPanelOpen = false;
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

  /* ------------------------------ 交互小工具 ------------------------------ */

  private toggleGroup(kind: string): void {
    if (kind === 'conflict') {
      this.collapsedConflict = !this.collapsedConflict;
    } else if (kind === 'staged') {
      this.collapsedStaged = !this.collapsedStaged;
    } else if (kind === 'changes') {
      this.collapsedChanges = !this.collapsedChanges;
    } else {
      this.collapsedUntracked = !this.collapsedUntracked;
    }
  }

  private groupCollapsed(kind: string): boolean {
    if (kind === 'conflict') {
      return this.collapsedConflict;
    }
    if (kind === 'staged') {
      return this.collapsedStaged;
    }
    if (kind === 'changes') {
      return this.collapsedChanges;
    }
    return this.collapsedUntracked;
  }

  private openFileSheet(f: GitFileEntry, staged: boolean): void {
    this.sheetFile = f;
    this.sheetStaged = staged;
    this.sheetKind = 'file';
    this.sheetOpen = true;
  }

  private fileAction(kind: string): void {
    const f: GitFileEntry = this.sheetFile;
    const staged: boolean = this.sheetStaged;
    this.sheetOpen = false;
    if (kind === 'diff') {
      this.loadDiff(f.path, staged, '');
      return;
    }
    if (kind === 'stage') {
      this.stageOne(f);
      return;
    }
    if (kind === 'unstage') {
      this.unstageOne(f);
      return;
    }
    toast('宿主没有丢弃接口：要在电脑上用 git restore / git checkout 还原');
  }

  private moreAction(kind: string): void {
    this.moreOpen = false;
    if (kind === 'refresh') {
      this.refreshAll();
      return;
    }
    if (kind === 'pull') {
      toast('宿主没有拉取接口：在电脑上 git pull 后再刷新');
      return;
    }
    if (kind === 'push') {
      this.askPush();
      return;
    }
    if (kind === 'branches') {
      this.branchPanelOpen = true;
      return;
    }
    if (kind === 'log') {
      this.logPanelOpen = true;
      if (this.logRows.length === 0) {
        this.loadLog(true);
      }
    }
  }

  private morePopup(): CustomPopupOptions {
    return {
      builder: (): void => {
        this.moreMenuCard();
      },
      placement: Placement.Bottom,
      showInSubWindow: false,
      enableArrow: false,
      autoCancel: true,
      mask: false,
      popupColor: Theme.bgLayer1,
      backgroundBlurStyle: BlurStyle.NONE,
      radius: Theme.radiusMd,
      width: 264,
      targetSpace: 6,
      onStateChange: (event: PopupStateChangeParam) => {
        if (!event.isVisible) {
          this.moreOpen = false;
        }
      }
    };
  }

  /* ------------------------------ 顶部提示语 ------------------------------ */

  private canText(): string {
    if (!this.repo.isRepo) {
      return '这个目录不是 git 仓库';
    }
    if (this.repo.detached) {
      return '游离 HEAD：能提交，切分支前先 checkout 一个分支';
    }
    if (this.status.conflicted.length > 0) {
      return '有未解决的冲突：先解决冲突再提交';
    }
    if (this.status.staged.length === 0) {
      return '暂存区为空：暂存文件后才能提交';
    }
    return `${this.status.staged.length} 个文件已暂存`;
  }

  private syncText(): string {
    if (this.repo.detached) {
      return '游离 HEAD';
    }
    if (this.repo.upstream.length === 0) {
      return '无上游';
    }
    if (this.repo.ahead === 0 && this.repo.behind === 0) {
      return '已同步';
    }
    return `↑${this.repo.ahead} ↓${this.repo.behind}`;
  }

  private branchLabel(): string {
    if (this.repo.detached) {
      return `detached @ ${this.repo.head}`;
    }
    if (this.repo.branch.length > 0) {
      return this.repo.branch;
    }
    return this.branchCurrent.length > 0 ? this.branchCurrent : '未知分支';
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
        this.TitleBar()
        if (this.failure.length > 0) {
          Row() {
            Text(this.failure)
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.stateErrorPrimary)
              .layoutWeight(1)
              .maxLines(2)
            Text('重试')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.brandPrimary)
              .constraintSize({ minHeight: 28 })
              .textAlign(TextAlign.Center)
              .padding({ left: 8, right: 8 })
              .accessibilityText('重试')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.failure = '';
                this.refreshAll();
              })
          }
          .width('100%')
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 6 })
          .backgroundColor(Theme.stateErrorTertiary)
        }
        if (!this.ready) {
          Column() {
            LoadingProgress().width(30).height(30).color(Theme.brandPrimary)
            Text('正在读取仓库…').fontSize(Theme.fontTiny).fontColor(Theme.labelSecondary).margin({ top: 8 })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.workspaces.length === 0) {
          Column() {
            Text('没有可用的 git 仓库').fontSize(Theme.fontSmall).fontColor(Theme.labelSecondary)
            Text('在电脑上把项目目录加进工作区后，回来点下面的按钮重新加载。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .textAlign(TextAlign.Center)
              .padding({ left: Theme.gutter, right: Theme.gutter })
              .margin({ top: 6 })
            Text('重新加载')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.brandPrimary)
              .constraintSize({ minHeight: Theme.controlLg })
              .textAlign(TextAlign.Center)
              .padding({ left: 14, right: 14 })
              .margin({ top: 8 })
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
          this.BranchBar()
          this.CommitBox()
          this.ChangesList()
          this.StatusLine()
        }
      }
      .width('100%')
      .height('100%')

      if (this.branchPanelOpen) {
        this.BranchPanel()
      }
      if (this.logPanelOpen) {
        this.LogPanel()
      }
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

  /** 标题行：VSCode SCM 的「源代码管理」标题 */
  @Builder
  TitleBar() {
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
      Text('源代码管理')
        .fontSize(Theme.fontChip)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelPrimary)
        .layoutWeight(1)
        .maxLines(1)
      if (this.busy.length > 0 || this.pushing || this.checkingOut || this.committing || this.acting.length > 0) {
        LoadingProgress().width(16).height(16).color(Theme.brandPrimary).margin({ right: Theme.gapSm })
      }
      Text(this.repo.name.length > 0 ? this.repo.name : 'Git')
        .fontSize(Theme.fontMicro)
        .fontColor(Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 120 })
    }
    .width('100%')
    .height(44)
    .padding({ left: 4, right: Theme.gutter })
  }

  /** 分支行：⎇ 分支名 + 同步数 + 刷新 / 拉取 / 推送 / 更多 */
  @Builder
  BranchBar() {
    Row() {
      SymbolGlyph(Icons.fork)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelSecondary])
      Text(this.branchLabel())
        .fontSize(Theme.fontSmall)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.repo.detached ? Theme.stateWarnPrimary : Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ left: 5 })
      Text(this.syncText())
        .fontSize(Theme.fontMicro)
        .fontColor(this.repo.ahead > 0 || this.repo.behind > 0 ? Theme.stateWarnPrimary : Theme.labelTertiary)
        .maxLines(1)
        .margin({ right: Theme.gapXs })

      SymbolGlyph(Icons.refresh)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelSecondary])
        .width(30)
        .height(30)
        .accessibilityText('刷新')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.refreshAll();
        })
      SymbolGlyph(Icons.download)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelTertiary])
        .width(30)
        .height(30)
        .accessibilityText('拉取')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.moreAction('pull');
        })
      SymbolGlyph(Icons.upload)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelSecondary])
        .width(30)
        .height(30)
        .accessibilityText('推送')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.askPush();
        })
      SymbolGlyph(Icons.more)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelSecondary])
        .width(30)
        .height(30)
        .accessibilityText('更多')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.moreOpen = true;
        })
        .bindPopup($$this.moreOpen, this.morePopup())
    }
    .width('100%')
    .height(36)
    .padding({ left: Theme.gutter, right: Theme.gapXs })
    .backgroundColor(Theme.bgLayer1)
    .border({ width: { bottom: 0.5 }, color: Theme.borderL2 })
  }

  /** 提交区：VSCode 的提交消息框 + 主按钮 */
  @Builder
  CommitBox() {
    Column() {
      TextArea({ text: this.message, placeholder: '消息（Ctrl+Enter 提交）' })
        .width('100%')
        .height(56)
        .maxLength(MESSAGE_MAX)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .backgroundColor(Theme.bgLayer2)
        .borderRadius(Theme.radiusSm)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onChange((value: string) => {
          this.message = value;
        })

      Row() {
        Button(this.committing ? '提交中…' : '提交')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelOnColor)
          .height(Theme.controlSm)
          .layoutWeight(1)
          .backgroundColor(Theme.brandPrimary)
          .borderRadius(Theme.radiusSm)
          .accessibilityText('提交')
          .opacity(this.canCommit() ? 1 : 0.45)
          .enabled(this.canCommit())
          .stateStyles({ pressed: { .backgroundColor(Theme.stateBusinessTertiary) } })
          .onClick(() => {
            this.commit();
          })
        if (this.needStageAll()) {
          Button(this.committing ? '提交中…' : '全部暂存并提交')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.brandPrimary)
            .height(Theme.controlSm)
            .layoutWeight(1)
            .backgroundColor(Theme.bgLayer3)
            .borderRadius(Theme.radiusSm)
            .margin({ left: Theme.gapSm })
            .accessibilityText('全部暂存并提交')
            .opacity(this.message.trim().length > 0 && !this.committing ? 1 : 0.45)
            .enabled(this.message.trim().length > 0 && !this.committing)
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
            .onClick(() => {
              this.stageAllThenCommit();
            })
        }
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapSm })
    .backgroundColor(Theme.bgLayer1)
    .border({ width: { bottom: 0.5 }, color: Theme.borderL2 })
  }

  /** 分组列表（VSCode 的树）：冲突 / 暂存的更改 / 更改 / 未跟踪 */
  @Builder
  ChangesList() {
    Scroll() {
      Column() {
        if (this.status.conflicted.length > 0) {
          this.GroupHeader('conflict', '冲突', this.status.conflicted.length)
          if (!this.collapsedConflict) {
            ForEach(this.status.conflicted, (f: GitFileEntry) => {
              this.FileRow(f, false)
            }, (f: GitFileEntry) => `conflict:${f.path}:${f.status}`)
          }
        }
        if (this.status.staged.length > 0) {
          this.GroupHeader('staged', '暂存的更改', this.status.staged.length)
          if (!this.collapsedStaged) {
            ForEach(this.status.staged, (f: GitFileEntry) => {
              this.FileRow(f, true)
            }, (f: GitFileEntry) => `staged:${f.path}:${f.status}:${f.additions}:${f.deletions}`)
          }
        }
        if (this.status.unstaged.length > 0) {
          this.GroupHeader('changes', '更改', this.status.unstaged.length)
          if (!this.collapsedChanges) {
            ForEach(this.status.unstaged, (f: GitFileEntry) => {
              this.FileRow(f, false)
            }, (f: GitFileEntry) => `changes:${f.path}:${f.status}:${f.additions}:${f.deletions}`)
          }
        }
        if (this.status.untracked.length > 0) {
          this.GroupHeader('untracked', '未跟踪', this.status.untracked.length)
          if (!this.collapsedUntracked) {
            ForEach(this.status.untracked, (f: GitFileEntry) => {
              this.FileRow(f, false)
            }, (f: GitFileEntry) => `untracked:${f.path}:${f.status}`)
          }
        }
        if (this.status.staged.length === 0 && this.status.unstaged.length === 0
          && this.status.untracked.length === 0 && this.status.conflicted.length === 0) {
          Column() {
            SymbolGlyph(Icons.checkCircle)
              .fontSize(Theme.iconSizeLg)
              .fontColor([Theme.stateSuccessPrimary])
            Text('没有待处理的更改')
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelSecondary)
              .margin({ top: Theme.gapSm })
            Text('在电脑上改完文件，回来点刷新就会出现在这里。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .textAlign(TextAlign.Center)
              .padding({ left: Theme.gutter, right: Theme.gutter })
              .margin({ top: 4 })
            Text('刷新状态')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.brandPrimary)
              .constraintSize({ minHeight: Theme.controlLg })
              .textAlign(TextAlign.Center)
              .padding({ left: 14, right: 14 })
              .margin({ top: 4 })
              .accessibilityText('刷新状态')
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.refreshAll();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .margin({ top: 48 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ bottom: Theme.gapSm })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  /** 可折叠分组的标题行：▾ 更改 3 */
  @Builder
  GroupHeader(kind: string, title: string, count: number) {
    Row() {
      SymbolGlyph(this.groupCollapsed(kind) ? Icons.chevronRight : Icons.chevronDown)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelTertiary])
        .margin({ right: 4 })
      Text(title)
        .fontSize(Theme.fontSmall)
        .fontWeight(FontWeight.Medium)
        .fontColor(kind === 'conflict' ? Theme.stateErrorPrimary : Theme.labelSecondary)
        .maxLines(1)
      Text(`${count}`)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ left: 4 })
      Blank()
      if (kind === 'staged') {
        Text('全部取消暂存')
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.brandPrimary)
          .constraintSize({ minHeight: 26 })
          .textAlign(TextAlign.Center)
          .padding({ left: 6, right: 6 })
          .accessibilityText('全部取消暂存')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.unstageAll();
          })
      } else if (kind !== 'conflict') {
        Text('全部暂存')
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.brandPrimary)
          .constraintSize({ minHeight: 26 })
          .textAlign(TextAlign.Center)
          .padding({ left: 6, right: 6 })
          .accessibilityText('全部暂存')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.stageAll();
          })
      }
    }
    .width('100%')
    .height(30)
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer2) } })
    .onClick(() => {
      this.toggleGroup(kind);
    })
  }

  /** 文件行：文件图标 + 文件名（灰色目录）+ 状态字母；点击看 diff，长按出操作 */
  @Builder
  FileRow(f: GitFileEntry, staged: boolean) {
    Row() {
      SymbolGlyph(Icons.file)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelSecondary])
        .margin({ right: Theme.gapSm })
      Column() {
        Row() {
          Text(baseName(f.path))
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '70%' })
          if (dirName(f.path).length > 0) {
            Text(dirName(f.path))
              .fontSize(Theme.fontMicro)
              .fontColor(Theme.labelTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ left: 5 })
              .layoutWeight(1)
          }
        }
        .width('100%')
        if (f.oldPath.length > 0) {
          Text(`← ${f.oldPath}`)
            .fontSize(Theme.fontMicro)
            .fontColor(Theme.labelTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .margin({ top: 1 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (f.additions > 0) {
        Text(`+${f.additions}`).fontSize(Theme.fontMicro).fontColor(Theme.stateSuccessPrimary)
      }
      if (f.deletions > 0) {
        Text(`-${f.deletions}`)
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.stateErrorPrimary)
          .margin({ left: 3 })
      }
      Text(statusLetter(f.status))
        .fontSize(Theme.fontTiny)
        .fontWeight(FontWeight.Bold)
        .fontColor(fileColor(f.status))
        .width(14)
        .textAlign(TextAlign.Center)
        .margin({ left: 5 })
      SymbolGlyph(Icons.more)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelTertiary])
        .width(26)
        .height(26)
        .accessibilityText('文件操作')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.openFileSheet(f, staged);
        })
    }
    .width('100%')
    .constraintSize({ minHeight: 34 })
    .padding({ left: Theme.gutter, right: Theme.gapXs, top: 3, bottom: 3 })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.loadDiff(f.path, staged, '');
    })
    .gesture(
      LongPressGesture({ repeat: false, duration: 400 })
        .onAction(() => {
          this.openFileSheet(f, staged);
        })
    )
  }

  /** 底部状态提示：当前能不能提交 */
  @Builder
  StatusLine() {
    Row() {
      Text(this.acting.length > 0 ? '处理中…' : this.canText())
        .fontSize(Theme.fontMicro)
        .fontColor(this.acting.length > 0 ? Theme.brandPrimary : Theme.labelTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.message.length > 0) {
        Text(`${this.message.trim().length}/${MESSAGE_MAX}`)
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
      }
    }
    .width('100%')
    .height(22)
    .padding({ left: Theme.gutter, right: Theme.gutter })
    .backgroundColor(Theme.bgLayer1)
    .border({ width: { top: 0.5 }, color: Theme.borderL2 })
  }

  /* ------------------------------ 更多菜单（popup） ------------------------------ */

  @Builder
  moreRow(icon: Resource, label: string, kind: string, muted: boolean) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeXs)
        .fontColor([muted ? Theme.labelTertiary : Theme.menuIcon])
        .margin({ right: Theme.gapSm })
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontColor(muted ? Theme.labelTertiary : Theme.labelPrimary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(36)
    .padding({ left: Theme.gap, right: Theme.gap })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.moreAction(kind);
    })
  }

  @Builder
  moreMenuCard() {
    Column() {
      this.moreRow(Icons.refresh, '刷新状态', 'refresh', false)
      this.moreRow(Icons.download, '拉取（宿主无此接口）', 'pull', true)
      this.moreRow(Icons.upload, '推送当前分支', 'push', this.repo.upstream.length === 0)
      Row()
        .width('100%')
        .height(0.5)
        .backgroundColor(Theme.borderL2)
        .margin({ top: Theme.gapXs, bottom: Theme.gapXs })
      this.moreRow(Icons.fork, '切换分支…', 'branches', false)
      this.moreRow(Icons.clock, '提交历史…', 'log', false)
      if (this.workspaces.length > 1) {
        Text('工作区')
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: 2 })
        ForEach(this.workspaces, (w: GitWorkspace, i: number) => {
          Row() {
            Text(w.title.length > 0 ? w.title : w.path)
              .fontSize(Theme.fontSmall)
              .fontColor(i === this.wsIndex ? Theme.brandPrimary : Theme.labelPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (i === this.wsIndex) {
              SymbolGlyph(Icons.check)
                .fontSize(Theme.iconSizeXs)
                .fontColor([Theme.brandPrimary])
            }
          }
          .width('100%')
          .height(32)
          .padding({ left: Theme.gap, right: Theme.gap })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.moreOpen = false;
            if (i !== this.wsIndex && this.busy.length === 0) {
              this.activate(i);
            }
          })
        }, (w: GitWorkspace, i: number) => `mws:${w.workspaceId}:${i === this.wsIndex}`)
      }
      if (this.repos.length > 1) {
        Text('仓库')
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .padding({ left: Theme.gap, right: Theme.gap, top: Theme.gapSm, bottom: 2 })
        ForEach(this.repos, (r: GitRepoEntry, i: number) => {
          Row() {
            Text(r.relative.length > 0 ? r.relative : r.name)
              .fontSize(Theme.fontSmall)
              .fontColor(i === this.repoIndex ? Theme.brandPrimary : Theme.labelPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (i === this.repoIndex) {
              SymbolGlyph(Icons.check)
                .fontSize(Theme.iconSizeXs)
                .fontColor([Theme.brandPrimary])
            }
          }
          .width('100%')
          .height(32)
          .padding({ left: Theme.gap, right: Theme.gap })
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.moreOpen = false;
            if (i !== this.repoIndex && this.busy.length === 0) {
              this.repoIndex = i;
              this.repoRoot = this.repos[i].root;
              this.repos = [];
              this.refreshAll();
            }
          })
        }, (r: GitRepoEntry, i: number) => `mrepo:${r.root}:${i === this.repoIndex}`)
      }
    }
    .width('100%')
    .padding({ top: Theme.gapXs, bottom: Theme.gapXs })
    .alignItems(HorizontalAlign.Start)
  }

  /* ------------------------------ 文件操作（唯一的 bindSheet） ------------------------------ */

  @Builder
  sheetBody() {
    Column() {
      Row() {
        SymbolGlyph(Icons.file)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelSecondary])
          .margin({ right: Theme.gapSm })
        Column() {
          Text(baseName(this.sheetFile.path))
            .fontSize(Theme.fontSmall)
            .fontColor(Theme.labelPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.sheetFile.path)
            .fontSize(Theme.fontMicro)
            .fontColor(Theme.labelTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        Text(statusLetter(this.sheetFile.status))
          .fontSize(Theme.fontTiny)
          .fontWeight(FontWeight.Bold)
          .fontColor(fileColor(this.sheetFile.status))
      }
      .width('100%')
      .padding({ top: Theme.gapSm, bottom: Theme.gapXs })

      this.sheetAction(Icons.file, '查看差异', 'diff', false)
      if (!this.sheetStaged && this.sheetFile.status !== 'U') {
        this.sheetAction(Icons.add, '暂存', 'stage', false)
      }
      if (this.sheetStaged) {
        this.sheetAction(Icons.minus, '取消暂存', 'unstage', false)
      }
      this.sheetAction(Icons.trash, '丢弃改动（需在电脑上操作）', 'discard', true)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gutter })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sheetAction(icon: Resource, label: string, kind: string, muted: boolean) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(Theme.iconSizeXs)
        .fontColor([muted ? Theme.labelTertiary : Theme.menuIcon])
        .margin({ right: Theme.gapSm })
      Text(label)
        .fontSize(Theme.fontSmall)
        .fontColor(muted ? Theme.labelTertiary : Theme.labelPrimary)
        .layoutWeight(1)
        .maxLines(1)
    }
    .width('100%')
    .height(40)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.fileAction(kind);
    })
  }

  /* ------------------------------ 分支面板 ------------------------------ */

  @Builder
  BranchPanel() {
    Column() {
      Row() {
        Text('切换分支')
          .fontSize(Theme.fontChip)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
          .layoutWeight(1)
        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelSecondary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('关闭分支面板')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.branchPanelOpen = false;
          })
      }
      .width('100%')
      .height(44)
      .padding({ left: Theme.gutter, right: 4 })
      .backgroundColor(Theme.bgLayer1)
      .border({ width: { bottom: 0.5 }, color: Theme.borderL2 })

      Scroll() {
        Column() {
          if (this.branchDetached) {
            Text('当前是游离 HEAD，切到一个分支后才能继续')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.stateWarnPrimary)
              .width('100%')
              .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: 4 })
          }
          ForEach(this.branches, (b: GitBranchInfo) => {
            Row() {
              SymbolGlyph(b.current ? Icons.check : Icons.fork)
                .fontSize(Theme.iconSizeXs)
                .fontColor([b.current ? Theme.brandPrimary : Theme.labelTertiary])
                .margin({ right: Theme.gapSm })
              Column() {
                Row() {
                  Text(b.name)
                    .fontSize(Theme.fontSmall)
                    .fontColor(b.current ? Theme.brandPrimary : (b.remote ? Theme.labelTertiary : Theme.labelPrimary))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (b.remote) {
                    Text('远端')
                      .fontSize(Theme.fontMicro)
                      .fontColor(Theme.labelTertiary)
                      .border({ width: 1, color: Theme.borderL2, radius: 3 })
                      .padding({ left: 4, right: 4 })
                  }
                }
                .width('100%')
                Row() {
                  if (b.lastCommitShort.length > 0) {
                    Text(b.lastCommitShort).fontSize(Theme.fontMicro).fontColor(Theme.labelSecondary).fontFamily(MONO)
                  }
                  if (b.lastCommitTime.length > 0) {
                    Text(fmtTime(b.lastCommitTime)).fontSize(Theme.fontMicro).fontColor(Theme.labelTertiary).margin({ left: 6 })
                  }
                  if (b.upstream.length > 0) {
                    Text(`→ ${b.upstream}`)
                      .fontSize(Theme.fontMicro)
                      .fontColor(Theme.labelTertiary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .margin({ left: 6 })
                  }
                  Blank()
                  if (b.ahead > 0 || b.behind > 0) {
                    Text(`↑${b.ahead} ↓${b.behind}`).fontSize(Theme.fontMicro).fontColor(Theme.stateWarnPrimary)
                  }
                }
                .width('100%')
                .margin({ top: 1 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .constraintSize({ minHeight: 44 })
            .padding({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 6 })
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              if (!b.current && !b.remote) {
                this.askCheckout(b.name);
              }
            })
          }, (b: GitBranchInfo) => `br:${b.name}:${b.current}:${b.ahead}:${b.behind}`)
          if (this.branches.length === 0) {
            Column() {
              Text('还没有分支')
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.labelTertiary)
              Text('本地和远端都没有分支；先在电脑上完成第一次提交。')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelTertiary)
                .textAlign(TextAlign.Center)
                .margin({ top: 6 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .margin({ top: 40 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ bottom: Theme.gap })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
  }

  /* ------------------------------ 历史面板 ------------------------------ */

  @Builder
  LogPanel() {
    Column() {
      Row() {
        Text('提交历史')
          .fontSize(Theme.fontChip)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
          .layoutWeight(1)
        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSizeSm)
          .fontColor([Theme.labelSecondary])
          .width(Theme.touchTarget)
          .height(Theme.touchTarget)
          .accessibilityText('关闭历史面板')
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.logPanelOpen = false;
          })
      }
      .width('100%')
      .height(44)
      .padding({ left: Theme.gutter, right: 4 })
      .backgroundColor(Theme.bgLayer1)
      .border({ width: { bottom: 0.5 }, color: Theme.borderL2 })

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
                Text(c.shortHash).fontSize(Theme.fontMicro).fontColor(Theme.brandPrimary).fontFamily(MONO)
                Text(c.author)
                  .fontSize(Theme.fontMicro)
                  .fontColor(Theme.labelSecondary)
                  .margin({ left: 6 })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(fmtTime(c.time)).fontSize(Theme.fontMicro).fontColor(Theme.labelTertiary)
                Text(`+${c.additions}`).fontSize(Theme.fontMicro).fontColor(Theme.stateSuccessPrimary).margin({ left: 5 })
                Text(`-${c.deletions}`).fontSize(Theme.fontMicro).fontColor(Theme.stateErrorPrimary).margin({ left: 3 })
              }
              .width('100%')
              .margin({ top: 2 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .constraintSize({ minHeight: 44 })
            .padding({ left: Theme.gutter, right: Theme.gutter, top: 7, bottom: 7 })
            .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
            .onClick(() => {
              this.openShow(c.hash);
            })
          }, (c: GitCommitRow) => `log:${c.hash}:${c.subject}`)

          if (this.logHasMore) {
            Row() {
              if (this.logMoreBusy) {
                LoadingProgress().width(16).height(16).color(Theme.brandPrimary)
              } else {
                Text('加载更多')
                  .fontSize(Theme.fontTiny)
                  .fontColor(Theme.brandPrimary)
                  .constraintSize({ minHeight: Theme.controlLg })
                  .textAlign(TextAlign.Center)
                  .padding({ left: 14, right: 14 })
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
            .height(40)
            .justifyContent(FlexAlign.Center)
          }
          if (this.logRows.length === 0) {
            Column() {
              Text('还没有提交')
                .fontSize(Theme.fontSmall)
                .fontColor(Theme.labelTertiary)
              Text('这个仓库还没有提交记录；先在电脑上完成第一次提交。')
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.labelTertiary)
                .textAlign(TextAlign.Center)
                .margin({ top: 6 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .margin({ top: 40 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ bottom: Theme.gap })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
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
            Text(this.diffSub).fontSize(Theme.fontMicro).fontColor(Theme.labelTertiary)
            if (!this.diffLoading) {
              Text(`+${this.diffData.additions}`)
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.stateSuccessPrimary)
                .margin({ left: 6 })
              Text(`-${this.diffData.deletions}`)
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.stateErrorPrimary)
                .margin({ left: 3 })
              if (this.diffData.truncated) {
                Text('已截断').fontSize(Theme.fontMicro).fontColor(Theme.stateWarnPrimary).margin({ left: 6 })
              }
            }
          }
          .margin({ top: 1 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph(Icons.close)
          .fontSize(Theme.iconSizeSm)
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
      .padding({ left: Theme.gutter, right: 4, top: 6, bottom: 6 })
      .backgroundColor(Theme.bgLayer1)
      .border({ width: { bottom: 0.5 }, color: Theme.borderL2 })

      if (this.diffLoading) {
        Column() {
          LoadingProgress().width(28).height(28).color(Theme.brandPrimary)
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
            .padding({ left: Theme.gutter, right: Theme.gutter })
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
            .padding({ left: Theme.gutter, right: Theme.gutter })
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
          .fontSize(Theme.fontMicro)
          .fontColor(Theme.labelSecondary)
          .fontFamily(MONO)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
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
                .fontSize(Theme.fontMicro)
                .fontFamily(MONO)
                .fontColor(Theme.labelTertiary)
                .width(30)
                .textAlign(TextAlign.End)
              Text(lineNo(l.newLine))
                .fontSize(Theme.fontMicro)
                .fontFamily(MONO)
                .fontColor(Theme.labelTertiary)
                .width(30)
                .textAlign(TextAlign.End)
                .margin({ right: 5 })
              Text(`${kindSign(l.kind)}${l.text}`)
                .fontSize(Theme.fontTiny)
                .fontFamily(MONO)
                .fontColor(kindColor(l.kind))
            }
            .backgroundColor(kindBg(l.kind))
            .height(18)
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
          .fontSize(Theme.iconSizeSm)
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
      .height(44)
      .padding({ left: Theme.gutter, right: 4 })
      .backgroundColor(Theme.bgLayer1)
      .border({ width: { bottom: 0.5 }, color: Theme.borderL2 })

      if (this.showLoading) {
        Column() {
          LoadingProgress().width(28).height(28).color(Theme.brandPrimary)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column() {
            Text(this.showData.subject)
              .fontSize(Theme.fontSmall)
              .fontColor(Theme.labelPrimary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Row() {
              Text(this.showData.shortHash).fontSize(Theme.fontMicro).fontColor(Theme.brandPrimary).fontFamily(MONO)
              Text(this.showData.author).fontSize(Theme.fontMicro).fontColor(Theme.labelSecondary).margin({ left: 6 })
              Text(fmtTime(this.showData.time))
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.labelTertiary)
                .layoutWeight(1)
                .textAlign(TextAlign.End)
            }
            .width('100%')
            .margin({ top: 3 })

            Text(this.showData.message)
              .fontSize(Theme.fontMicro)
              .fontColor(Theme.labelPrimary)
              .fontFamily(MONO)
              .width('100%')
              .padding(8)
              .backgroundColor(Theme.markdownCodeBlock)
              .borderRadius(Theme.radiusSm)
              .margin({ top: 6 })

            Row() {
              Text(`${this.showData.filesChanged} 个文件`).fontSize(Theme.fontMicro).fontColor(Theme.labelSecondary)
              Text(`+${this.showData.additions}`)
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.stateSuccessPrimary)
                .margin({ left: 6 })
              Text(`-${this.showData.deletions}`)
                .fontSize(Theme.fontMicro)
                .fontColor(Theme.stateErrorPrimary)
                .margin({ left: 3 })
            }
            .width('100%')
            .margin({ top: 8, bottom: 3 })

            ForEach(this.showData.files, (f: GitCommitFile) => {
              Row() {
                Text(statusLetter(f.status))
                  .fontSize(Theme.fontTiny)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(fileColor(f.status))
                  .width(14)
                SymbolGlyph(Icons.file)
                  .fontSize(Theme.iconSizeXs)
                  .fontColor([Theme.labelSecondary])
                  .margin({ left: 4, right: 5 })
                Text(baseName(f.path))
                  .fontSize(Theme.fontSmall)
                  .fontColor(Theme.labelPrimary)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`+${f.additions}`).fontSize(Theme.fontMicro).fontColor(Theme.stateSuccessPrimary).margin({ left: 5 })
                Text(`-${f.deletions}`).fontSize(Theme.fontMicro).fontColor(Theme.stateErrorPrimary).margin({ left: 3 })
              }
              .width('100%')
              .constraintSize({ minHeight: 36 })
              .padding({ top: 5, bottom: 5 })
              .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
              .onClick(() => {
                this.loadDiff(f.path, false, this.showData.hash);
              })
            }, (f: GitCommitFile) => `sf:${f.path}:${f.status}:${f.additions}:${f.deletions}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: Theme.gutter, right: Theme.gutter, top: 8, bottom: Theme.gap })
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
