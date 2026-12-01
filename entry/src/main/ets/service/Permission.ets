/**
 * 设备权限档位：把宿主回的那一句中文 403，翻译成「这台手机现在能做什么」。
 *
 * 事实来源（插件 0.5.149 的 lib/mobile/permissions.js，逐位对账过）：
 *   readonly = [view, files.read]
 *   approve  = [view, files.read, approve]
 *   full     = 全部 10 位（view/files.read/input/dispatch/approve/operate/
 *              files.write/transfer/manage/config）
 *
 * 宿主**没有**「查我当前是什么档」的只读接口，所以客户端只有两条线索：
 *   1. 配对时电脑侧选了哪一档 —— 这一条客户端看不到；
 *   2. 某条请求被拒时 403 明文里的 `required` 与 `granted` —— 唯一可靠的线索。
 * 因此本文件的主体是 `fromError`：从 RpcError 的 details（宿主 error 对象原文）里
 * 读出 granted，推出档位，供 UI 置灰按钮并解释原因。
 *
 * 另一条口径要记牢：**提权只能去电脑端做**。手机能调的只有
 * `POST /device-credential/permissions { tier }`，宿主只接受「不比当前更大」的档位，
 * 所以这里只提供 describe / 门控，不提供任何调档入口。
 */
import { RpcError } from './DshClient';
import { Logger } from '../common/Logger';

const TAG = 'Permission';

/** 十个权限位，取值与宿主 permissions.js 完全一致。 */
export const PERM_VIEW: string = 'view';
export const PERM_FILES_READ: string = 'files.read';
export const PERM_INPUT: string = 'input';
export const PERM_DISPATCH: string = 'dispatch';
export const PERM_APPROVE: string = 'approve';
export const PERM_OPERATE: string = 'operate';
export const PERM_FILES_WRITE: string = 'files.write';
export const PERM_TRANSFER: string = 'transfer';
export const PERM_MANAGE: string = 'manage';
export const PERM_CONFIG: string = 'config';

/** 档位名。'unknown' 表示还没学到（没被拒过、也没降过档）。 */
export const TIER_READONLY: string = 'readonly';
export const TIER_APPROVE: string = 'approve';
export const TIER_FULL: string = 'full';
export const TIER_UNKNOWN: string = 'unknown';

/** 宿主 403 响应体里的 `error` 对象（只取本文件用得到的字段）。 */
interface DenialError {
  code?: string;
  message?: string;
  required?: string;
  granted?: string[];
}

/** 解析出来的「被拒」详情，给页面直接用。 */
export interface PermissionDenial {
  /** 这条路由需要的权限位（宿主 required）。 */
  required: string;
  /** 该设备当前拥有的权限位；null 形态用 hasGranted=false 表示「老凭据 = 全权」。 */
  granted: string[];
  hasGranted: boolean;
  code: string;
  message: string;
  /** 推出来的档位，可能等于 TIER_UNKNOWN。 */
  tier: string;
}

export class Permission {
  /** 由 granted 数组反推档位。空数组是「明确什么都不给」，算只读以下，仍按只读门控。 */
  static tierOf(granted: string[]): string {
    if (granted.length === 0) {
      return TIER_UNKNOWN;
    }
    if (Permission.has(granted, PERM_FILES_WRITE) || Permission.has(granted, PERM_MANAGE)
      || Permission.has(granted, PERM_CONFIG) || Permission.has(granted, PERM_TRANSFER)) {
      return TIER_FULL;
    }
    if (Permission.has(granted, PERM_APPROVE)) {
      return TIER_APPROVE;
    }
    if (Permission.has(granted, PERM_VIEW)) {
      return TIER_READONLY;
    }
    return TIER_UNKNOWN;
  }

  private static has(list: string[], value: string): boolean {
    for (let i = 0; i < list.length; i++) {
      if (list[i] === value) {
        return true;
      }
    }
    return false;
  }

  /** 只读档：看得到会话与文件，但发不出消息、批不了审批、写不了盘。 */
  static isReadonly(tier: string): boolean {
    return tier === TIER_READONLY;
  }

  /** 能不能往会话里发东西（input 位）。未知档按旧的「全权凭据」处理。 */
  static canSend(tier: string): boolean {
    return tier !== TIER_READONLY;
  }

  /** 能不能答审批/提问（approve 位）。 */
  static canApprove(tier: string): boolean {
    return tier === TIER_APPROVE || tier === TIER_FULL || tier === TIER_UNKNOWN;
  }

  /** 能不能写文件/目录/工作区/git（files.write 位）。 */
  static canWrite(tier: string): boolean {
    return tier === TIER_FULL || tier === TIER_UNKNOWN;
  }

  /** 中文档位名，用在设置页与置灰提示里。 */
  static describe(tier: string): string {
    if (tier === TIER_READONLY) {
      return '只读';
    }
    if (tier === TIER_APPROVE) {
      return '可审批';
    }
    if (tier === TIER_FULL) {
      return '完整';
    }
    return '未识别';
  }

  /** 权限位的中文名（置灰提示里说「缺：写文件」比说 files.write 好读）。 */
  static describeBits(bits: string[]): string {
    const names: string[] = [];
    for (let i = 0; i < bits.length; i++) {
      names.push(Permission.bitName(bits[i]));
    }
    return names.join('、');
  }

  static bitName(bit: string): string {
    if (bit === PERM_VIEW) {
      return '查看';
    }
    if (bit === PERM_FILES_READ) {
      return '读文件';
    }
    if (bit === PERM_INPUT) {
      return '发消息';
    }
    if (bit === PERM_DISPATCH) {
      return '新建会话';
    }
    if (bit === PERM_APPROVE) {
      return '答审批';
    }
    if (bit === PERM_OPERATE) {
      return '操作手机';
    }
    if (bit === PERM_FILES_WRITE) {
      return '写文件';
    }
    if (bit === PERM_TRANSFER) {
      return '传文件';
    }
    if (bit === PERM_MANAGE) {
      return '管设备';
    }
    if (bit === PERM_CONFIG) {
      return '改配置';
    }
    return bit;
  }

  /**
   * 从任意错误里解析 403 详情。
   *
   * 两种来源都要认：
   *   - `RpcError`（它把宿主 error 对象原文留在 details 里）；
   *   - 别处抛的 `Error`，message 里直接是宿主 JSON 的（少见，但解析失败就返回 undefined）。
   * 返回 undefined = 这不是一条权限拒绝，调用方按普通错误处理。
   */
  static fromError(err: Object): PermissionDenial | undefined {
    let code = '';
    let message = '';
    let details = '';
    if (err instanceof RpcError) {
      code = err.code;
      message = err.message;
      details = err.details;
    } else if (err instanceof Error) {
      message = err.message;
    } else {
      return undefined;
    }
    if (code !== '' && code !== 'permission-denied' && code !== 'permission-unclassified') {
      return undefined;
    }
    if (details.length === 0) {
      // 只有 message 时，只能靠文案判断；判断不了就认「是权限问题但没有结构化字段」。
      if (code === '' && message.indexOf('权限') < 0) {
        return undefined;
      }
      return {
        required: '',
        granted: [],
        hasGranted: false,
        code: code === '' ? 'permission-denied' : code,
        message: message,
        tier: TIER_UNKNOWN
      };
    }
    let parsed: DenialError | undefined = undefined;
    try {
      parsed = JSON.parse(details) as DenialError;
    } catch (e) {
      Logger.warn(TAG, '权限详情不是 JSON，按无结构化字段处理');
      parsed = undefined;
    }
    if (parsed === undefined) {
      return {
        required: '',
        granted: [],
        hasGranted: false,
        code: code === '' ? 'permission-denied' : code,
        message: message,
        tier: TIER_UNKNOWN
      };
    }
    const grantedRaw: string[] | undefined = parsed.granted;
    const granted: string[] = grantedRaw === undefined || grantedRaw === null ? [] : grantedRaw;
    const hasGranted: boolean = grantedRaw !== undefined && grantedRaw !== null;
    return {
      required: parsed.required === undefined ? '' : parsed.required,
      granted: granted,
      hasGranted: hasGranted,
      code: parsed.code === undefined ? 'permission-denied' : parsed.code,
      message: parsed.message === undefined ? message : parsed.message,
      tier: hasGranted ? Permission.tierOf(granted) : TIER_UNKNOWN
    };
  }

  /** 一句给用户看的解释：缺哪一位、当前是什么档。 */
  static explain(denial: PermissionDenial): string {
    if (denial.code === 'permission-unclassified') {
      return '这条功能在电脑端插件里还没登记权限，暂时不放行。';
    }
    if (!denial.hasGranted) {
      return '这台手机没有该操作的权限，请到电脑端插件的设备管理里把权限提上来。';
    }
    const missing: string = denial.required.length > 0 ? Permission.bitName(denial.required) : '该操作';
    return `当前档位「${Permission.describe(denial.tier)}」不含「${missing}」，请在电脑端提权。`;
  }
}
