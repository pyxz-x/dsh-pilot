import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from './Logger';

const TAG: string = 'ReadMark';
const STORE_NAME: string = 'dsh_remote_ui';
const PREFIX: string = 'read_seq_';

/**
 * 每个会话「读到哪一条」的断点。
 *
 * 安卓版在会话里画一条「上次看到这儿 · 点一下跳过去」的分隔条，靠的就是这个位置：
 * 离开会话时记下最后一条的 seq，下次进来把分隔条插在它后面。这里只存 seq（宿主
 * 的全局单调序号），不存消息 id，重进会话即使翻页对不上也能用。
 *
 * 与 Appearance / LastSession 共用 dsh_remote_ui 这个 preferences 文件，
 * 键按会话区分（read_seq_<sessionId>），互不影响。
 */
export class ReadMark {
  private static pref: preferences.Preferences | undefined = undefined;

  private static store(): preferences.Preferences | undefined {
    if (ReadMark.pref === undefined) {
      const ctx: common.Context | undefined = AppStorage.get<common.Context>('appContext');
      if (ctx === undefined) {
        return undefined;
      }
      try {
        ReadMark.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      } catch (e) {
        Logger.warn(TAG, '打开已读断点的存储失败: ' + JSON.stringify(e));
        return undefined;
      }
    }
    return ReadMark.pref;
  }

  private static keyOf(sessionId: string): string {
    return PREFIX + sessionId;
  }

  /** 这个会话上次读到的 seq；没记过返回 0。 */
  static get(sessionId: string): number {
    if (sessionId.length === 0) {
      return 0;
    }
    try {
      const p: preferences.Preferences | undefined = ReadMark.store();
      if (p === undefined) {
        return 0;
      }
      const v: preferences.ValueType = p.getSync(ReadMark.keyOf(sessionId), 0);
      return typeof v === 'number' ? v as number : 0;
    } catch (e) {
      return 0;
    }
  }

  /** 记下这个会话读到的位置；写失败只记日志，不打扰用户。 */
  static set(sessionId: string, seq: number): void {
    if (sessionId.length === 0 || seq <= 0) {
      return;
    }
    try {
      const p: preferences.Preferences | undefined = ReadMark.store();
      if (p === undefined) {
        return;
      }
      p.putSync(ReadMark.keyOf(sessionId), seq);
      p.flush();
    } catch (e) {
      Logger.warn(TAG, '记住已读断点失败: ' + JSON.stringify(e));
    }
  }
}