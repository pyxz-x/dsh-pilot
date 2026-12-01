import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from './Logger';

const TAG: string = 'Onboarding';
const STORE_NAME: string = 'dsh_remote_ui';
const KEY_PREFIX: string = 'hint_';

/**
 * 「这个手势提示过了没有」的持久化记录。
 *
 * 安卓版用 `SwipeHintOverlay` 在第一次进工作台时教用户「从左边缘往右滑出抽屉」，
 * 滑动一次或点过「知道了」就再也不出现。这里用 preferences 记一行布尔值，
 * 与 Appearance / LastSession 共用 `dsh_remote_ui` 这个存储（键前缀 `hint_`）。
 */
export class Onboarding {
  private static pref: preferences.Preferences | undefined = undefined;

  private static store(): preferences.Preferences | undefined {
    if (Onboarding.pref === undefined) {
      const ctx: common.Context | undefined = AppStorage.get<common.Context>('appContext');
      if (ctx === undefined) {
        return undefined;
      }
      try {
        Onboarding.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      } catch (e) {
        Logger.warn(TAG, '打开引导记录的存储失败: ' + JSON.stringify(e));
        return undefined;
      }
    }
    return Onboarding.pref;
  }

  /** 某个手势提示是否已经看过。读不到一律当「没看过」。 */
  static hintSeen(key: string): boolean {
    try {
      const p: preferences.Preferences | undefined = Onboarding.store();
      if (p === undefined) {
        return false;
      }
      const v: preferences.ValueType = p.getSync(KEY_PREFIX + key, false);
      return v === true;
    } catch (e) {
      return false;
    }
  }

  /** 记下「看过了」，下次不再弹。写失败只记日志。 */
  static markHintSeen(key: string): void {
    try {
      const p: preferences.Preferences | undefined = Onboarding.store();
      if (p === undefined) {
        return;
      }
      p.putSync(KEY_PREFIX + key, true);
      p.flush();
    } catch (e) {
      Logger.warn(TAG, '记录引导已看过失败: ' + JSON.stringify(e));
    }
  }

  /** 清掉全部引导记录（设置页「重看新手提示」用）。 */
  static resetHints(): void {
    try {
      const p: preferences.Preferences | undefined = Onboarding.store();
      if (p === undefined) {
        return;
      }
      p.putSync(KEY_PREFIX + 'drawer', false);
      p.flush();
    } catch (e) {
      Logger.warn(TAG, '重置引导记录失败: ' + JSON.stringify(e));
    }
  }
}
