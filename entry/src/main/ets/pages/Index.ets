import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../common/Theme';
import { Logger } from '../common/Logger';
import { appState } from '../common/AppState';
import { Parse } from '../model/Session';
import { HomePage } from './HomePage';
import { ChatPage } from './ChatPage';
import { PairingPage } from './PairingPage';
import { SettingsPage } from './SettingsPage';
import { SelfTestPage } from './SelfTestPage';
import { WorkspacesPage } from './WorkspacesPage';
import { GitPage } from './GitPage';
import { FilesPage } from './FilesPage';
import { ModelsPage } from './ModelsPage';
import { SchedulesPage } from './SchedulesPage';
import { SubagentsPage } from './SubagentsPage';

const TAG = 'Index';

/**
 * 应用唯一入口：一个 Navigation 容器 + 全局路由表。
 *
 * 页面自己画标题栏（各页顶部栏），所以这里统一 hideTitleBar；
 * 根页面是**工作台**（ChatPage 不带 sessionId：左边抽屉里放会话/工作区/设备，
 * 中间是聊天区），其余路由：sessions(全部会话) / chat / pair / settings /
 * selftest / workspaces / git / files / models / schedules / subagents。
 * 传参：chat 传 { sessionId, title }，models/schedules/subagents 传 { sessionId }，
 * 其余传空串。
 */
@Entry
@Component
struct Index {
  /** 全局页面栈，传给每个页面，页面用 nav.pushPathByName / nav.pop。 */
  stack: NavPathStack = new NavPathStack();
  @State ready: boolean = false;

  aboutToAppear(): void {
    const stored: Context | undefined = AppStorage.get<Context>('appContext');
    if (stored === undefined) {
      Logger.warn(TAG, 'AppStorage 里没有 appContext，跳过状态初始化');
      this.ready = true;
      return;
    }
    const ctx: common.UIAbilityContext = stored as common.UIAbilityContext;
    appState.init(ctx).then(() => {
      this.ready = true;
    }).catch((e: BusinessError) => {
      Logger.error(TAG, '初始化失败: ' + e.message);
      this.ready = true;
    });
  }

  /** 从路由参数里安全取一个字符串字段。 */
  private paramStr(param: Object, key: string): string {
    if (param === undefined || param === null || typeof param !== 'object') {
      return '';
    }
    const rec: Record<string, Object> = param as Record<string, Object>;
    return Parse.str(rec[key]);
  }

  @Builder
  pageMap(name: string, param: Object) {
    NavDestination() {
      if (name === 'chat') {
        ChatPage({
          nav: this.stack,
          sessionId: this.paramStr(param, 'sessionId'),
          title: this.paramStr(param, 'title')
        })
      } else if (name === 'sessions') {
        HomePage({ nav: this.stack })
      } else if (name === 'pair') {
        PairingPage({ nav: this.stack })
      } else if (name === 'settings') {
        SettingsPage({ nav: this.stack })
      } else if (name === 'selftest') {
        SelfTestPage({ nav: this.stack })
      } else if (name === 'workspaces') {
        WorkspacesPage({ nav: this.stack })
      } else if (name === 'git') {
        GitPage({ nav: this.stack })
      } else if (name === 'files') {
        FilesPage({ nav: this.stack })
      } else if (name === 'models') {
        ModelsPage({ nav: this.stack, sessionId: this.paramStr(param, 'sessionId') })
      } else if (name === 'schedules') {
        SchedulesPage({ nav: this.stack, sessionId: this.paramStr(param, 'sessionId') })
      } else if (name === 'subagents') {
        SubagentsPage({ nav: this.stack, sessionId: this.paramStr(param, 'sessionId') })
      }
    }
    .hideTitleBar(true)
    .backgroundColor(Theme.bg)
  }

  @Builder
  booting() {
    Column() {
      LoadingProgress()
        .width(36)
        .height(36)
        .color(Theme.accent)
      Text('正在读取已配对的电脑…')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.textDim)
        .margin({ top: 12 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(Theme.bg)
  }

  build() {
    Navigation(this.stack) {
      if (this.ready) {
        // 根页面就是工作台：左边抽屉（会话 / 工作区 / 设备），中间聊天。
        ChatPage({ nav: this.stack, sessionId: '', title: '' })
      } else {
        this.booting()
      }
    }
    .mode(NavigationMode.Stack)
    .hideTitleBar(true)
    .navDestination(this.pageMap)
    .backgroundColor(Theme.bg)
    .width('100%')
    .height('100%')
  }
}