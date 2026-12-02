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
import { SearchPage } from './SearchPage';
import { StatsPage } from './StatsPage';
import { SubagentsPage } from './SubagentsPage';
import { ToastStack } from '../components/ToastStack';

const TAG = 'Index';

/** 二级页面滑入/滑出的横向位移。对齐安卓 `PageSlideLayer` 的手感。 */
const SLIDE_DISTANCE: string = '26%';

/**
 * 二级页面转场：新页从右侧滑入并淡入，退出反向。
 *
 * 安卓版（RN）用 `PageSlideLayer` / `ScreenLayer` 做这件事；鸿蒙侧用组件级
 * `TransitionEffect.asymmetric`，出现与消失各一套效果，系统在挂载/卸载瞬间
 * 取初值，不会像自定义转场那样先闪一帧终态。
 */
function slideTransition(): TransitionEffect {
  const enter: TransitionEffect =
    TransitionEffect.translate({ x: SLIDE_DISTANCE }).combine(TransitionEffect.OPACITY);
  const exit: TransitionEffect =
    TransitionEffect.translate({ x: SLIDE_DISTANCE }).combine(TransitionEffect.OPACITY);
  return TransitionEffect.asymmetric(enter, exit);
}

/**
 * 应用唯一入口：一个 Navigation 容器 + 全局路由表。
 *
 * 页面自己画标题栏（各页顶部栏），所以这里统一 hideTitleBar；
 * 根页面是**工作台**（ChatPage 不带 sessionId：左边抽屉里放会话/工作区/设备，
 * 中间是聊天区），其余路由：sessions(全部会话) / chat / pair / settings /
 * selftest / workspaces / git / files / models / schedules / subagents / search / stats。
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
      Column() {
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
        GitPage({
          nav: this.stack,
          sessionId: this.paramStr(param, 'sessionId'),
          cwd: this.paramStr(param, 'cwd')
        })
      } else if (name === 'files') {
        FilesPage({ nav: this.stack })
      } else if (name === 'models') {
        ModelsPage({ nav: this.stack, sessionId: this.paramStr(param, 'sessionId') })
      } else if (name === 'schedules') {
        SchedulesPage({ nav: this.stack, sessionId: this.paramStr(param, 'sessionId') })
        } else if (name === 'subagents') {
          SubagentsPage({ nav: this.stack, sessionId: this.paramStr(param, 'sessionId') })
        } else if (name === 'search') {
          SearchPage({ nav: this.stack })
        } else if (name === 'stats') {
          StatsPage({ nav: this.stack })
        }
      }
      .width('100%')
      .height('100%')
      .transition(slideTransition())
    }
    .hideTitleBar(true)
    .backgroundColor(Theme.bgBase)
  }

  @Builder
  booting() {
    Column() {
      LoadingProgress()
        .width(36)
        .height(36)
        .color(Theme.brandPrimary)
      Text('正在读取已配对的电脑…')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .margin({ top: 12 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(Theme.bgBase)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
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
      .backgroundColor(Theme.bgBase)
      .width('100%')
      .height('100%')

      // 全局提示栈：任何页面 ToastHub.push() 的条目都落在这一层，
      // 只画在最上面、不参与点击（提示不挡操作）。
      ToastStack()
    }
    .width('100%')
    .height('100%')
  }
}