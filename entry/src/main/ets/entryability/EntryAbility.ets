import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { appState } from '../common/AppState';
import { Logger } from '../common/Logger';
import { connectionService } from '../service/ConnectionService';

const DOMAIN = 0x0d5b;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onCreate');
    // 页面层（尤其 store）需要在别处拿到 context，放在 AppStorage 里最省事。
    AppStorage.setOrCreate<Context>('appContext', this.context);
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
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'DshRemote', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'DshRemote', 'Succeeded in loading the content.');
    });
    try {
      // 深色界面是主形态，直接钉死，不跟随系统。
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, 'DshRemote', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'DshRemote', '%{public}s', 'Ability onWindowStageDestroy');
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