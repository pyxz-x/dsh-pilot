import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { window } from '@kit.ArkUI';
import { Logger } from './Logger';
import { Theme } from './Theme';

const TAG: string = 'Appearance';
const STORE_NAME: string = 'dsh_remote_ui';
const KEY_MODE: string = 'appearance_mode';

/** 跟随系统深浅色（默认，HarmonyOS 设计原则「一致」）。 */
export const MODE_SYSTEM: string = 'system';
export const MODE_LIGHT: string = 'light';
export const MODE_DARK: string = 'dark';

/**
 * 外观：深浅色的偏好与落地。
 *
 * 颜色本身是资源（resources/base 是浅色、resources/dark 是深色），
 * 所以只要把系统颜色模式切对，整套界面（含系统栏）就会自己变，
 * 页面里不需要写任何「是不是深色」的分支。
 */
export class Appearance {
  private static pref: preferences.Preferences | undefined = undefined;

  private static store(): preferences.Preferences | undefined {
    if (Appearance.pref === undefined) {
      const ctx: common.Context | undefined = AppStorage.get<common.Context>('appContext');
      if (ctx === undefined) {
        return undefined;
      }
      try {
        Appearance.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      } catch (e) {
        Logger.warn(TAG, '打开外观偏好的存储失败: ' + JSON.stringify(e));
        return undefined;
      }
    }
    return Appearance.pref;
  }

  /** 当前偏好：system / light / dark。读不到就是 system。 */
  static current(): string {
    try {
      const p: preferences.Preferences | undefined = Appearance.store();
      if (p === undefined) {
        return MODE_SYSTEM;
      }
      const v: preferences.ValueType = p.getSync(KEY_MODE, MODE_SYSTEM);
      const s: string = typeof v === 'string' ? v as string : MODE_SYSTEM;
      if (s === MODE_LIGHT || s === MODE_DARK) {
        return s;
      }
      return MODE_SYSTEM;
    } catch (e) {
      return MODE_SYSTEM;
    }
  }

  static label(mode: string): string {
    if (mode === MODE_LIGHT) {
      return '浅色';
    }
    if (mode === MODE_DARK) {
      return '深色';
    }
    return '跟随系统';
  }

  /** 存偏好并立刻应用。 */
  static set(mode: string, context?: common.UIAbilityContext): void {
    try {
      const p: preferences.Preferences | undefined = Appearance.store();
      if (p !== undefined) {
        p.putSync(KEY_MODE, mode);
        p.flush();
      }
    } catch (e) {
      Logger.warn(TAG, '保存外观偏好失败: ' + JSON.stringify(e));
    }
    Appearance.applyColorMode(mode, context);
  }

  private static colorModeOf(mode: string): ConfigurationConstant.ColorMode {
    if (mode === MODE_LIGHT) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    if (mode === MODE_DARK) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  }

  /** 把偏好落成系统颜色模式；切模式会触发资源配置重建，界面自动跟随。 */
  static applyColorMode(mode: string, context?: common.UIAbilityContext): void {
    const ctx: common.UIAbilityContext | undefined =
      context !== undefined ? context : AppStorage.get<common.UIAbilityContext>('appContext');
    if (ctx === undefined) {
      Logger.warn(TAG, '还没有 appContext，颜色模式等下次启动生效');
      return;
    }
    try {
      ctx.getApplicationContext().setColorMode(Appearance.colorModeOf(mode));
    } catch (e) {
      Logger.error(TAG, '设置颜色模式失败: ' + JSON.stringify(e));
    }
  }

  /** 由资源取颜色值（#AARRGGBB）；取不到返回空串。 */
  private static hex(ctx: common.Context, res: Resource): string {
    try {
      const c: number = ctx.resourceManager.getColorSync(res.id);
      let s: string = (c >>> 0).toString(16);
      while (s.length < 8) {
        s = '0' + s;
      }
      return '#' + s;
    } catch (e) {
      Logger.warn(TAG, '取资源颜色失败: ' + JSON.stringify(e));
      return '';
    }
  }

  /**
   * 系统栏跟着主题走：状态栏/导航栏底色用页面底色，内容（时间、图标）用主文字色。
   * 页面不要自己去改窗口，统一在这里做。
   */
  static applySystemBars(win: window.Window, ctx: common.Context): void {
    const bg: string = Appearance.hex(ctx, Theme.bgBase);
    const fg: string = Appearance.hex(ctx, Theme.labelPrimary);
    if (bg.length === 0 || fg.length === 0) {
      return;
    }
    try {
      win.setWindowSystemBarProperties({
        statusBarColor: bg,
        statusBarContentColor: fg,
        navigationBarColor: bg,
        navigationBarContentColor: fg
      });
      win.setWindowBackgroundColor(bg);
    } catch (e) {
      Logger.warn(TAG, '设置系统栏颜色失败: ' + JSON.stringify(e));
    }
  }

  /** 窗口创建完成后调用：按偏好定模式，并把系统栏刷成当前主题色。 */
  static initWindow(windowStage: window.WindowStage, ctx: common.UIAbilityContext): void {
    Appearance.applyColorMode(Appearance.current(), ctx);
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      Appearance.applySystemBars(win, ctx);
    } catch (e) {
      Logger.warn(TAG, '取主窗口失败: ' + JSON.stringify(e));
    }
  }
}
