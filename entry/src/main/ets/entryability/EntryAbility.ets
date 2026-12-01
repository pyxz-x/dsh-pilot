import { AbilityConstant, Configuration, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { appState } from '../common/AppState';
import { Appearance } from '../common/Appearance';
import { Logger } from '../common/Logger';
import { connectionService } from '../service/ConnectionService';

const DOMAIN = 0x0d5b;

export default class EntryAbility extends UIAbility {
  /** 配置变化（深浅色切换）时要重刷系统栏，所以留一份窗口舞台。 */
  private stage: window.WindowStage | undefined = undefined;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onCreate');
    // 页面层（尤其 store）需要在别处拿到 context，放在 AppStorage 里最省事。
    AppStorage.setOrCreate<Context>('appContext', this.context);
    // 颜色模式要在首帧之前定下来，否则会先闪一下默认深色。
    Appearance.applyColorMode(Appearance.current(), this.context);
    // 宿主列表是持久化的：启动时先读出来，页面首帧就能直接判断要不要进配对页。
    appState.init(this.context).catch((err: Error) => {
      Logger.error('EntryAbility', `初始化失败：${err.message}`);
    });
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onWindowStageCreate');
    this.stage = windowStage;
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'DshRemote', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'DshRemote', 'Succeeded in loading the content.');
      // 界面已加载，按偏好（默认跟随系统）定深浅色，并把状态栏/导航栏刷成主题色。
      Appearance.initWindow(windowStage, this.context);
    });
  }

  /**
   * 系统深浅色变化时会被回调。颜色本身是资源，界面会自动跟着变，
   * 这里只需要把系统栏（状态栏/导航栏）的颜色重刷一遍。
   */
  onConfigurationUpdate(newConfig: Configuration): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onConfigurationUpdate');
    if (this.stage === undefined) {
      return;
    }
    try {
      Appearance.applySystemBars(this.stage.getMainWindowSync(), this.context);
    } catch (e) {
      Logger.warn('EntryAbility', '配置变化后刷系统栏失败: ' + JSON.stringify(e));
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onWindowStageDestroy');
    this.stage = undefined;
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onForeground');
    // 回前台补一次线路刷新：电脑端的地址集合与中转票据可能已经变了。
    // 没有配对（client 为空）时什么都不做，不要在这里触发配对流程。
    const client = appState.api?.raw;
    if (client !== undefined) {
      connectionService.onForeground(client);
    }
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onBackground');
  }
}
