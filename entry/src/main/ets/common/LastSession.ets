import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from './Logger';

const TAG: string = 'LastSession';
const STORE_NAME: string = 'dsh_remote_ui';
const KEY_SESSION: string = 'last_session';

/**
 * 最后打开的会话 id。
 *
 * 工作台（ChatPage）冷启动时不带 sessionId，用它恢复上次那一条；
 * 读不到就停在空工作台，等用户从左侧抽屉里挑。
 *
 * 与 Appearance 共用同一个 preferences 文件（dsh_remote_ui），
 * 但键不同，互不影响。
 */
export class LastSession {
  private static pref: preferences.Preferences | undefined = undefined;

  private static store(): preferences.Preferences | undefined {
    if (LastSession.pref === undefined) {
      const ctx: common.Context | undefined = AppStorage.get<common.Context>('appContext');
      if (ctx === undefined) {
        return undefined;
      }
      try {
        LastSession.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      } catch (e) {
        Logger.warn(TAG, '打开会话偏好的存储失败: ' + JSON.stringify(e));
        return undefined;
      }
    }
    return LastSession.pref;
  }

  /** 上次的会话 id；没有就返回空串。 */
  static get(): string {
    try {
      const p: preferences.Preferences | undefined = LastSession.store();
      if (p === undefined) {
        return '';
      }
      const v: preferences.ValueType = p.getSync(KEY_SESSION, '');
      return typeof v === 'string' ? v as string : '';
    } catch (e) {
      return '';
    }
  }

  /** 记住这次打开的会话；写失败只记日志，不打扰用户。 */
  static set(sessionId: string): void {
    try {
      const p: preferences.Preferences | undefined = LastSession.store();
      if (p === undefined) {
        return;
      }
      p.putSync(KEY_SESSION, sessionId);
      p.flush();
    } catch (e) {
      Logger.warn(TAG, '记住会话失败: ' + JSON.stringify(e));
    }
  }
}
