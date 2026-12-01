import { ApiService } from './ApiService';
import { RpcError } from './DshClient';
import { Parse } from '../model/Session';
import { Permission, PermissionDenial } from './Permission';

/**
 * 宿主 /api/mobile/v1/git/* 的客户端封装。
 *
 * 契约要点（来自插件 lib/mobile/git.js / lib/routes/mobile-api.js）：
 * - 每个 /git/* 都必须带 workspaceId（GET 放 query，POST 放 body）；
 * - 可选 repo = 仓库根的绝对路径（用于一个工作区里有多个仓库的情况），
 *   不传则宿主用工作区自身的仓库；
 * - 不接受 sessionId / cwd，Git 操作与活动会话无关。
 */

const P: string = '/api/mobile/v1';

/** 日志默认分页条数（宿主上限 200） */
export const LOG_PAGE: number = 30;
/** 提交信息长度上限（宿主 8000） */
export const MESSAGE_MAX: number = 8000;

export interface GitRepoEntry {
  root: string;
  name: string;
  relative: string;
  kind: string;
  branch: string;
  detached: boolean;
  main: boolean;
}

export interface GitRepoInfo {
  isRepo: boolean;
  root: string;
  name: string;
  branch: string;
  detached: boolean;
  head: string;
  upstream: string;
  ahead: number;
  behind: number;
  dirtyCount: number;
  conflictedCount: number;
  repos: GitRepoEntry[];
  truncated: boolean;
}

export interface GitFileEntry {
  path: string;
  oldPath: string;
  status: string;
  additions: number;
  deletions: number;
  binary: boolean;
  stage: string;
}

export interface GitStatus {
  staged: GitFileEntry[];
  unstaged: GitFileEntry[];
  untracked: GitFileEntry[];
  conflicted: GitFileEntry[];
}

export interface GitDiffLine {
  kind: string;
  text: string;
  oldLine: number;
  newLine: number;
}

export interface GitHunk {
  header: string;
  lines: GitDiffLine[];
}

export interface GitDiff {
  path: string;
  binary: boolean;
  truncated: boolean;
  additions: number;
  deletions: number;
  hunks: GitHunk[];
}

export interface GitCommitRow {
  hash: string;
  shortHash: string;
  author: string;
  time: string;
  subject: string;
  filesChanged: number;
  additions: number;
  deletions: number;
}

export interface GitLogPage {
  commits: GitCommitRow[];
  hasMore: boolean;
}

export interface GitCommitFile {
  path: string;
  oldPath: string;
  status: string;
  additions: number;
  deletions: number;
  binary: boolean;
}

export interface GitCommitDetail {
  hash: string;
  shortHash: string;
  author: string;
  time: string;
  subject: string;
  message: string;
  filesChanged: number;
  additions: number;
  deletions: number;
  files: GitCommitFile[];
}

export interface GitBranchInfo {
  name: string;
  remote: boolean;
  current: boolean;
  upstream: string;
  lastCommitShort: string;
  lastCommitTime: string;
  ahead: number;
  behind: number;
}

export interface GitBranches {
  current: string;
  detached: boolean;
  branches: GitBranchInfo[];
}

export interface GitWorkspace {
  workspaceId: string;
  title: string;
  path: string;
  isRepo: boolean;
  root: string;
  branch: string;
}

export interface GitModel {
  provider: string;
  providerName: string;
  model: string;
  name: string;
}

export interface GitPushResult {
  branch: string;
  detached: boolean;
  ahead: number;
  behind: number;
}

export interface GitCommitResult {
  hash: string;
  shortHash: string;
}

export interface GitCheckoutResult {
  branch: string;
  detached: boolean;
}

/* ---------------- POST body（ArkTS 禁止裸对象字面量赋给 Record，用具名接口） ---------------- */

interface ScopeBody {
  workspaceId: string;
  repo: string;
}

interface PathsBody {
  workspaceId: string;
  repo: string;
  paths: string[];
}

interface AllBody {
  workspaceId: string;
  repo: string;
  all: boolean;
}

interface CommitBody {
  workspaceId: string;
  repo: string;
  message: string;
}

interface CheckoutBody {
  workspaceId: string;
  repo: string;
  branch: string;
}

interface MessageBody {
  workspaceId: string;
  repo: string;
  provider: string;
  model: string;
}

/* ------------------------------------ 空值工厂 ------------------------------------ */

export function emptyRepo(): GitRepoInfo {
  return {
    isRepo: false, root: '', name: '', branch: '', detached: false, head: '',
    upstream: '', ahead: 0, behind: 0, dirtyCount: 0, conflictedCount: 0,
    repos: [], truncated: false
  };
}

export function emptyStatus(): GitStatus {
  return { staged: [], unstaged: [], untracked: [], conflicted: [] };
}

export function emptyDiff(): GitDiff {
  return { path: '', binary: false, truncated: false, additions: 0, deletions: 0, hunks: [] };
}

export function emptyCommitDetail(): GitCommitDetail {
  return {
    hash: '', shortHash: '', author: '', time: '', subject: '', message: '',
    filesChanged: 0, additions: 0, deletions: 0, files: []
  };
}

/* ------------------------------------ 解析 ------------------------------------ */

function parseFile(v: Object): GitFileEntry {
  const o = Parse.obj(v);
  return {
    path: Parse.str(o['path']),
    oldPath: Parse.str(o['oldPath']),
    status: Parse.str(o['status']),
    additions: Parse.num(o['additions']),
    deletions: Parse.num(o['deletions']),
    binary: Parse.bool(o['binary']),
    stage: Parse.str(o['stage'])
  };
}

function parseFiles(v: Object[]): GitFileEntry[] {
  const out: GitFileEntry[] = [];
  for (const it of v) {
    out.push(parseFile(it));
  }
  return out;
}

function parseStatus(v: Object): GitStatus {
  const o = Parse.obj(v);
  return {
    staged: parseFiles(Parse.arr(o['staged'])),
    unstaged: parseFiles(Parse.arr(o['unstaged'])),
    untracked: parseFiles(Parse.arr(o['untracked'])),
    conflicted: parseFiles(Parse.arr(o['conflicted']))
  };
}

function parseRepo(v: Object): GitRepoInfo {
  const o = Parse.obj(v);
  const repos: GitRepoEntry[] = [];
  for (const it of Parse.arr(o['repos'])) {
    const e = Parse.obj(it);
    repos.push({
      root: Parse.str(e['root']),
      name: Parse.str(e['name']),
      relative: Parse.str(e['relative']),
      kind: Parse.str(e['kind']),
      branch: Parse.str(e['branch']),
      detached: Parse.bool(e['detached']),
      main: Parse.bool(e['main'])
    });
  }
  return {
    isRepo: Parse.bool(o['isRepo']),
    root: Parse.str(o['root']),
    name: Parse.str(o['name']),
    branch: Parse.str(o['branch']),
    detached: Parse.bool(o['detached']),
    head: Parse.str(o['head']),
    upstream: Parse.str(o['upstream']),
    ahead: Parse.num(o['ahead']),
    behind: Parse.num(o['behind']),
    dirtyCount: Parse.num(o['dirtyCount']),
    conflictedCount: Parse.num(o['conflictedCount']),
    repos: repos,
    truncated: Parse.bool(o['truncated'])
  };
}

function parseDiff(v: Object): GitDiff {
  const o = Parse.obj(v);
  const hunks: GitHunk[] = [];
  for (const it of Parse.arr(o['hunks'])) {
    const h = Parse.obj(it);
    const lines: GitDiffLine[] = [];
    for (const li of Parse.arr(h['lines'])) {
      const l = Parse.obj(li);
      lines.push({
        kind: Parse.str(l['kind']),
        text: Parse.str(l['text']),
        oldLine: Parse.num(l['oldLine']),
        newLine: Parse.num(l['newLine'])
      });
    }
    hunks.push({ header: Parse.str(h['header']), lines: lines });
  }
  return {
    path: Parse.str(o['path']),
    binary: Parse.bool(o['binary']),
    truncated: Parse.bool(o['truncated']),
    additions: Parse.num(o['additions']),
    deletions: Parse.num(o['deletions']),
    hunks: hunks
  };
}

function parseCommitRow(v: Object): GitCommitRow {
  const o = Parse.obj(v);
  return {
    hash: Parse.str(o['hash']),
    shortHash: Parse.str(o['shortHash']),
    author: Parse.str(o['author']),
    time: Parse.str(o['time']),
    subject: Parse.str(o['subject']),
    filesChanged: Parse.num(o['filesChanged']),
    additions: Parse.num(o['additions']),
    deletions: Parse.num(o['deletions'])
  };
}

function parseCommitDetail(v: Object): GitCommitDetail {
  const o = Parse.obj(v);
  const files: GitCommitFile[] = [];
  for (const it of Parse.arr(o['files'])) {
    const f = Parse.obj(it);
    files.push({
      path: Parse.str(f['path']),
      oldPath: Parse.str(f['oldPath']),
      status: Parse.str(f['status']),
      additions: Parse.num(f['additions']),
      deletions: Parse.num(f['deletions']),
      binary: Parse.bool(f['binary'])
    });
  }
  return {
    hash: Parse.str(o['hash']),
    shortHash: Parse.str(o['shortHash']),
    author: Parse.str(o['author']),
    time: Parse.str(o['time']),
    subject: Parse.str(o['subject']),
    message: Parse.str(o['message']),
    filesChanged: Parse.num(o['filesChanged']),
    additions: Parse.num(o['additions']),
    deletions: Parse.num(o['deletions']),
    files: files
  };
}

function parseBranches(v: Object): GitBranches {
  const o = Parse.obj(v);
  const branches: GitBranchInfo[] = [];
  for (const it of Parse.arr(o['branches'])) {
    const b = Parse.obj(it);
    branches.push({
      name: Parse.str(b['name']),
      remote: Parse.bool(b['remote']),
      current: Parse.bool(b['current']),
      upstream: Parse.str(b['upstream']),
      lastCommitShort: Parse.str(b['lastCommitShort']),
      lastCommitTime: Parse.str(b['lastCommitTime']),
      ahead: Parse.num(b['ahead']),
      behind: Parse.num(b['behind'])
    });
  }
  return {
    current: Parse.str(o['current']),
    detached: Parse.bool(o['detached']),
    branches: branches
  };
}

/* ------------------------------------ 客户端 ------------------------------------ */

export class ApiGit {
  private api: ApiService;

  constructor(api: ApiService) {
    this.api = api;
  }

  /** 拼 ?workspaceId=…[&repo=…]（GET 用；POST 的 repo 走 body） */
  private query(workspaceId: string, repo: string, extra: string): string {
    let q: string = `?workspaceId=${encodeURIComponent(workspaceId)}`;
    if (repo.length > 0) {
      q += `&repo=${encodeURIComponent(repo)}`;
    }
    return q + extra;
  }

  /** 工作区列表（带 git 标记的才能进 Git 页） */
  async workspaces(): Promise<GitWorkspace[]> {
    const body: Record<string, Object> = await this.api.raw.get(`${P}/workspaces`);
    const out: GitWorkspace[] = [];
    for (const it of Parse.arr(body['items'])) {
      const o = Parse.obj(it);
      const git = Parse.obj(o['git']);
      const title = Parse.str(o['title']).length > 0 ? Parse.str(o['title']) : Parse.str(o['name']);
      out.push({
        workspaceId: Parse.str(o['workspaceId']),
        title: title,
        path: Parse.str(o['path']),
        isRepo: Parse.bool(git['isRepo']),
        root: Parse.str(git['root']),
        branch: Parse.str(git['branch'])
      });
    }
    return out;
  }

  /** 可选模型列表（用于「让模型写」提交信息） */
  async models(): Promise<GitModel[]> {
    const body: Record<string, Object> = await this.api.raw.get(`${P}/llm/models`);
    const out: GitModel[] = [];
    for (const gi of Parse.arr(body['groups'])) {
      const g = Parse.obj(gi);
      const provider = Parse.str(g['provider']);
      const providerName = Parse.str(g['displayName']).length > 0 ? Parse.str(g['displayName']) : provider;
      for (const mi of Parse.arr(g['models'])) {
        const m = Parse.obj(mi);
        const id = Parse.str(m['id']);
        const name = Parse.str(m['name']).length > 0 ? Parse.str(m['name']) : id;
        if (id.length > 0) {
          out.push({ provider: provider, providerName: providerName, model: id, name: name });
        }
      }
    }
    return out;
  }

  /** 仓库概览：根路径、当前分支、有无上游、多仓库列表 */
  async repo(workspaceId: string, repo: string): Promise<GitRepoInfo> {
    const body: Record<string, Object> = await this.api.raw.get(`${P}/git/repo`, this.query(workspaceId, repo, ''));
    return parseRepo(body);
  }

  /** 状态三段：已暂存 / 未暂存 / 未跟踪（外加冲突） */
  async status(workspaceId: string, repo: string): Promise<GitStatus> {
    const body: Record<string, Object> = await this.api.raw.get(`${P}/git/status`, this.query(workspaceId, repo, ''));
    return parseStatus(body);
  }

  /** 单文件 diff：staged=true 看已暂存区，commit=hash 看某次提交 */
  async diff(workspaceId: string, repo: string, path: string, staged: boolean, commit: string): Promise<GitDiff> {
    let extra: string = `&path=${encodeURIComponent(path)}`;
    if (staged) {
      extra += '&staged=1';
    }
    if (commit.length > 0) {
      extra += `&commit=${encodeURIComponent(commit)}`;
    }
    const body: Record<string, Object> = await this.api.raw.get(`${P}/git/diff`, this.query(workspaceId, repo, extra));
    return parseDiff(body);
  }

  /** 提交历史（skip 分页） */
  async log(workspaceId: string, repo: string, limit: number, skip: number): Promise<GitLogPage> {
    const extra: string = `&limit=${limit}&skip=${skip}`;
    const body: Record<string, Object> = await this.api.raw.get(`${P}/git/log`, this.query(workspaceId, repo, extra));
    const commits: GitCommitRow[] = [];
    for (const it of Parse.arr(body['commits'])) {
      commits.push(parseCommitRow(it));
    }
    return { commits: commits, hasMore: Parse.bool(body['hasMore']) };
  }

  /** 单次提交摘要（含文件列表） */
  async show(workspaceId: string, repo: string, hash: string): Promise<GitCommitDetail> {
    const extra: string = `&hash=${encodeURIComponent(hash)}`;
    const body: Record<string, Object> = await this.api.raw.get(`${P}/git/show`, this.query(workspaceId, repo, extra));
    return parseCommitDetail(Parse.obj(body['commit']));
  }

  /** 分支列表 */
  async branches(workspaceId: string, repo: string): Promise<GitBranches> {
    const body: Record<string, Object> = await this.api.raw.get(`${P}/git/branches`, this.query(workspaceId, repo, ''));
    return parseBranches(body);
  }

  /** 暂存指定文件（返回最新状态） */
  async stageFiles(workspaceId: string, repo: string, paths: string[]): Promise<GitStatus> {
    const payload: PathsBody = { workspaceId: workspaceId, repo: repo, paths: paths };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/stage`, payload);
    return parseStatus(Parse.obj(body['status']));
  }

  /** 暂存全部（含未跟踪） */
  async stageAll(workspaceId: string, repo: string): Promise<GitStatus> {
    const payload: AllBody = { workspaceId: workspaceId, repo: repo, all: true };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/stage`, payload);
    return parseStatus(Parse.obj(body['status']));
  }

  /** 取消暂存指定文件 */
  async unstageFiles(workspaceId: string, repo: string, paths: string[]): Promise<GitStatus> {
    const payload: PathsBody = { workspaceId: workspaceId, repo: repo, paths: paths };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/unstage`, payload);
    return parseStatus(Parse.obj(body['status']));
  }

  /** 取消暂存全部 */
  async unstageAll(workspaceId: string, repo: string): Promise<GitStatus> {
    const payload: AllBody = { workspaceId: workspaceId, repo: repo, all: true };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/unstage`, payload);
    return parseStatus(Parse.obj(body['status']));
  }

  /** 提交 */
  async commit(workspaceId: string, repo: string, message: string): Promise<GitCommitResult> {
    const payload: CommitBody = { workspaceId: workspaceId, repo: repo, message: message };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/commit`, payload);
    return { hash: Parse.str(body['hash']), shortHash: Parse.str(body['shortHash']) };
  }

  /** 让模型根据全部改动写提交信息（只填框，不提交） */
  async commitMessage(workspaceId: string, repo: string, provider: string, model: string): Promise<string> {
    const payload: MessageBody = { workspaceId: workspaceId, repo: repo, provider: provider, model: model };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/commit-message`, payload);
    return Parse.str(body['message']);
  }

  /** 切分支（只允许本地分支；工作区脏会被宿主拒绝） */
  async checkout(workspaceId: string, repo: string, branch: string): Promise<GitCheckoutResult> {
    const payload: CheckoutBody = { workspaceId: workspaceId, repo: repo, branch: branch };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/checkout`, payload);
    return { branch: Parse.str(body['branch']), detached: Parse.bool(body['detached']) };
  }

  /** 推送当前分支（宿主永不 force） */
  async push(workspaceId: string, repo: string): Promise<GitPushResult> {
    const payload: ScopeBody = { workspaceId: workspaceId, repo: repo };
    const body: Record<string, Object> = await this.api.raw.post(`${P}/git/push`, payload);
    return {
      branch: Parse.str(body['branch']),
      detached: Parse.bool(body['detached']),
      ahead: Parse.num(body['ahead']),
      behind: Parse.num(body['behind'])
    };
  }
}

/* ------------------------------------ 错误文案 ------------------------------------ */

/** 把宿主返回的错误码翻成能看懂的提示（message 本身多数已是中文） */
export function gitErrorText(err: Error): string {
  const raw = err.message;
  if (err instanceof RpcError) {
    const denial: PermissionDenial | undefined = Permission.fromError(err);
    if (denial !== undefined) {
      return Permission.explain(denial);
    }
    const code = err.code;
    if (code === 'TIMEOUT') {
      return '操作超时，稍后重试';
    }
    if (code === 'DIRTY') {
      return '工作区还有未提交改动，先提交或暂存';
    }
    if (code === 'NO_UPSTREAM') {
      return '当前分支没有上游分支，先在电脑上设置 upstream';
    }
    if (code === 'NOTHING_STAGED') {
      return '还没有暂存任何文件';
    }
    if (code === 'NOTHING_TO_COMMIT') {
      return '工作区是干净的，没有可写的改动';
    }
    if (code === 'CONFLICT') {
      return '存在未解决的冲突，先解决冲突';
    }
    if (code === 'REJECTED') {
      return '远端有新提交，先同步再推送';
    }
    if (code === 'DETACHED') {
      return 'HEAD 处于游离状态，先切到一个分支';
    }
    if (code === 'NOT_A_REPO') {
      return '当前工作区不是 git 仓库';
    }
    if (code === 'FORBIDDEN' || code === 'UNAUTHORIZED' || code === 'AUTH_REQUIRED') {
      return '宿主拒绝了这个操作（会话或权限失效）';
    }
    if (code === 'NOT_FOUND') {
      return '工作区或仓库找不到了，下拉刷新试试';
    }
    if (code === 'BAD_REQUEST') {
      return raw.length > 0 ? raw : '请求参数不对';
    }
  }
  return raw.length > 0 ? raw : '操作失败';
}