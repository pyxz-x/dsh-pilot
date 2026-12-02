/**
 * 输入器的补充能力（照安卓版）：命令目录、文件 / 会话引用、计划模式、权限模式。
 *
 * 端点（都已核对插件源码）：
 *  - GET  /api/mobile/v1/commands?sessionId=…        → { items:[{name,description,input?:{hint}}] }
 *  - GET  /api/mobile/v1/file-references?sessionId=…&query=…    → { items:[{path,kind}] }
 *  - GET  /api/mobile/v1/session-references?sessionId=…&query=… → { items:[{sessionId,label,mention,cwd?,createdAt}] }
 *  - GET  /api/mobile/v1/session/stats?sessionId=…   → { projections:{…, planMode?:{active,pending?}} }
 *  - GET  /api/mobile/v1/host-settings               → { namespaces:[{ns,value,revision,fields?}] }
 *  - POST /api/mobile/v1/host-settings/mutate        { ns, ops:[{op:'set',path:[…],value}], expectedRevision? }
 *
 * 计划模式的开关本身是 slash 命令（宿主 `/plan` / `/plan off`），这里只负责读状态。
 */
import { DshClient } from './DshClient';
import { Parse } from '../model/Session';
import { Logger } from '../common/Logger';

const P = '/api/mobile/v1';
const TAG = 'ApiComposer';

/** 一条 slash 命令（宿主命令注册表的移动端投影）。 */
export interface CommandItem {
  name: string;
  description: string;
  hint: string;
}

/** @ 引用的文件候选。 */
export interface FileRefItem {
  path: string;
  kind: string;
}

/** @ 引用的会话候选。 */
export interface SessionRefItem {
  sessionId: string;
  label: string;
  mention: string;
  cwd: string;
}

/** 计划模式状态（宿主 projections 里的 plan 归一化）。 */
export interface PlanState {
  active: boolean;
  pending: boolean;
}

/**
 * 一档权限预设。
 * 宿主下发的是 `{ 档名: { name?, description? } }`（plugin 的 augmentPermissionPresets 只补
 * 真实显示名与说明，沙箱/审批策略本身由桌面端解析），所以这里以 name/description 为准，
 * sandbox/approval 只在某些版本存在时才带上。
 */
export interface PermissionPreset {
  /** 档位键名，例如 read-only / workspace-write / danger-full-access。 */
  name: string;
  /** 人看的档名（宿主给了就用，没给就用键名）。 */
  label: string;
  /** 一句话说明这一档能做什么。 */
  description: string;
}

/** 权限模式的当前档与可选档。 */
export interface PermissionState {
  current: string;
  revision: number;
  presets: PermissionPreset[];
}

export class ApiComposer {
  private client: DshClient;

  constructor(client: DshClient) {
    this.client = client;
  }

  /** 会话可用命令；宿主失败时降级成空清单（输入区不该因为目录拉不到就报错）。 */
  async commands(sessionId: string): Promise<CommandItem[]> {
    const body = await this.client.get(P + '/commands', '?sessionId=' + encodeURIComponent(sessionId));
    const rows = Parse.arr(body['items']);
    const out: CommandItem[] = [];
    for (const row of rows) {
      const o = Parse.obj(row);
      const name = Parse.str(o['name']);
      if (name.length === 0) {
        continue;
      }
      const input = Parse.obj(o['input']);
      out.push({
        name: name,
        description: Parse.str(o['description']),
        hint: Parse.str(input['hint'])
      });
    }
    return out;
  }

  /** @ 的文件候选（路径 + 种类）。 */
  async fileReferences(sessionId: string, query: string): Promise<FileRefItem[]> {
    const body = await this.client.get(P + '/file-references',
      '?sessionId=' + encodeURIComponent(sessionId) + '&query=' + encodeURIComponent(query));
    const rows = Parse.arr(body['items']);
    const out: FileRefItem[] = [];
    for (const row of rows) {
      const o = Parse.obj(row);
      const path = Parse.str(o['path']);
      if (path.length === 0) {
        continue;
      }
      out.push({ path: path, kind: Parse.str(o['kind']) });
    }
    return out;
  }

  /** @ 的会话候选（历史会话引用）。 */
  async sessionReferences(sessionId: string, query: string): Promise<SessionRefItem[]> {
    const body = await this.client.get(P + '/session-references',
      '?sessionId=' + encodeURIComponent(sessionId) + '&query=' + encodeURIComponent(query));
    const rows = Parse.arr(body['items']);
    const out: SessionRefItem[] = [];
    for (const row of rows) {
      const o = Parse.obj(row);
      const id = Parse.str(o['sessionId']);
      if (id.length === 0) {
        continue;
      }
      out.push({
        sessionId: id,
        label: Parse.str(o['label']),
        mention: Parse.str(o['mention']),
        cwd: Parse.str(o['cwd'])
      });
    }
    return out;
  }

  /** 计划模式是否开着（读 projections.planMode）。 */
  async planState(sessionId: string): Promise<PlanState> {
    const body = await this.client.get(P + '/session/stats', '?sessionId=' + encodeURIComponent(sessionId));
    const projections = Parse.obj(body['projections']);
    const plan = Parse.obj(projections['planMode']);
    return { active: Parse.bool(plan['active']), pending: Parse.bool(plan['pending']) };
  }

  /**
   * 权限模式：从 host-settings 的 permission 命名空间里取当前档与可选档。
   * 宿主只下发 volatile 字段（defaultPreset），presets 目录由插件侧补回，形状是
   * `value.presets = { 档名: { sandbox, approval } }`。
   */
  /** 三档的通俗说明（宿主不自带描述，这里给固定文案）。 */
  private static presetHint(name: string): string {
    if (name === 'read-only') {
      return '只能看：不能改文件、不能执行命令、不能审批';
    }
    if (name === 'workspace-write') {
      return '能改登记过的工作区，动命令前会先问你';
    }
    if (name === 'danger-full-access') {
      return '不再逐条问你：装插件、跑命令、改配置都直接放行';
    }
    return '';
  }

  /** 宿主三档的中文说法；插件侧 catalog 里没有 label 字段，只能自己映射。 */
  private static presetLabel(name: string): string {
    if (name === 'read-only') {
      return '只读（read-only）';
    }
    if (name === 'workspace-write') {
      return '可写工作区（workspace-write）';
    }
    if (name === 'danger-full-access') {
      return '完全访问（danger-full-access）';
    }
    return name;
  }

  async permissionState(): Promise<PermissionState> {
    const body = await this.client.get(P + '/host-settings');
    const list = Parse.arr(body['namespaces']);
    for (const row of list) {
      const ns = Parse.obj(row);
      if (Parse.str(ns['ns']) !== 'permission') {
        continue;
      }
      const value = Parse.obj(ns['value']);
      const current = Parse.str(value['defaultPreset']);
      const table = Parse.obj(value['presets']);
      const presets: PermissionPreset[] = [];
      const names = Object.keys(table);
      for (const name of names) {
        const item = Parse.obj(table[name]);
        const own = Parse.str(item['name']);
        const sandbox = Parse.str(item['sandbox']);
        const approval = Parse.str(item['approval']);
        const parts: string[] = [];
        if (sandbox.length > 0) {
          parts.push(sandbox);
        }
        if (approval.length > 0) {
          parts.push(approval);
        }
        const desc = Parse.str(item['description']);
        // 实测这台宿主的 presets 只有 { name } 一项（没有 sandbox/approval/description），
        // 所以档位的说明由客户端给，避免面板里只剩三行英文键名。
        presets.push({
          name: name,
          label: ApiComposer.presetLabel(own.length > 0 ? own : name),
          description: desc.length > 0 ? desc : (parts.length > 0 ? parts.join(' · ') : ApiComposer.presetHint(name))
        });
      }
      return {
        current: current,
        revision: Parse.num(ns['revision']),
        presets: presets
      };
    }
    return { current: '', revision: 0, presets: [] };
  }

  /** 切到某一档权限预设（写宿主 settings 的 permission.defaultPreset）。 */
  async selectPermissionPreset(name: string, expectedRevision: number): Promise<void> {
    const path: Object[] = ['defaultPreset'];
    const setOp: Record<string, Object> = {} as Record<string, Object>;
    setOp['op'] = 'set' as Object;
    setOp['path'] = path as Object;
    setOp['value'] = name as Object;
    const ops: Object[] = [];
    ops.push(setOp);
    const payload: Record<string, Object> = {} as Record<string, Object>;
    payload['ns'] = 'permission' as Object;
    payload['ops'] = ops as Object;
    if (expectedRevision > 0) {
      payload['expectedRevision'] = expectedRevision;
    }
    await this.client.post(P + '/host-settings/mutate', payload);
    Logger.info(TAG, `权限预设已切到 ${name}`);
  }
}
