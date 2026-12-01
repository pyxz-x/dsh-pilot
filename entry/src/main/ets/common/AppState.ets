import { common } from '@kit.AbilityKit';
import { HostProfile } from '../model/Host';
import { HostStore } from '../store/HostStore';
import { DshClient } from '../service/DshClient';
import { ApiService } from '../service/ApiService';
import { Logger } from './Logger';

const TAG = 'AppState';

/**
 * 全局应用状态：已配对的宿主、当前选中的宿主、以及为它建好的客户端。
 *
 * 页面都从这里取 api；切换宿主时要重建 client（密钥与地址都绑在 HostProfile 上）。
 */
export class AppState {
  hosts: HostProfile[] = [];
  activeInstanceId: string = '';
  client: DshClient | undefined = undefined;
  api: ApiService | undefined = undefined;
  context: common.UIAbilityContext | undefined = undefined;
  loaded: boolean = false;

  /** EntryAbility 与首页都会调用；用 pending 保证只真正加载一次。 */
  private pending: Promise<void> | undefined = undefined;

  /** 启动时调用：读持久化宿主列表并绑定当前宿主。 */
  init(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    if (this.pending === undefined) {
      this.pending = this.doInit(context);
    }
    return this.pending;
  }

  private async doInit(context: common.UIAbilityContext): Promise<void> {
    this.hosts = await HostStore.load();
    this.activeInstanceId = await HostStore.activeId();
    if (this.activeInstanceId.length === 0 && this.hosts.length > 0) {
      this.activeInstanceId = this.hosts[0].instanceId;
    }
    this.bindActive();
    this.loaded = true;
    Logger.info(TAG, `已加载 ${this.hosts.length} 台宿主，当前=${this.activeInstanceId}`);
  }

  /** 当前宿主；没有就 undefined。 */
  activeHost(): HostProfile | undefined {
    for (let i = 0; i < this.hosts.length; i++) {
      if (this.hosts[i].instanceId === this.activeInstanceId) {
        return this.hosts[i];
      }
    }
    return this.hosts.length > 0 ? this.hosts[0] : undefined;
  }

  /** 是否已经配对过（首页据此决定显示配对引导还是会话列表）。 */
  hasHost(): boolean {
    return this.hosts.length > 0;
  }

  /** 建好当前宿主的 client / api。 */
  bindActive(): void {
    const host = this.activeHost();
    if (host === undefined) {
      this.client = undefined;
      this.api = undefined;
      return;
    }
    this.activeInstanceId = host.instanceId;
    this.client = new DshClient(host);
    this.api = new ApiService(this.client);
  }

  /** 新增或更新一台宿主，并把它设为当前。 */
  async addHost(host: HostProfile): Promise<void> {
    this.hosts = await HostStore.upsert(host);
    this.activeInstanceId = host.instanceId;
    await HostStore.setActive(host.instanceId);
    this.bindActive();
    bumpHostTick();
  }

  /** 切换当前宿主。 */
  async selectHost(instanceId: string): Promise<void> {
    this.activeInstanceId = instanceId;
    await HostStore.setActive(instanceId);
    this.bindActive();
    bumpHostTick();
  }

  /** 解绑一台宿主（会清掉它的密钥与凭据）。 */
  async removeHost(instanceId: string): Promise<void> {
    this.hosts = await HostStore.remove(instanceId);
    if (this.activeInstanceId === instanceId) {
      this.activeInstanceId = this.hosts.length > 0 ? this.hosts[0].instanceId : '';
      await HostStore.setActive(this.activeInstanceId);
    }
    this.bindActive();
    bumpHostTick();
  }

  /** 记住校时结果（避免每次请求都重校）。 */
  persistActiveHost(): void {
    const host = this.activeHost();
    if (host !== undefined) {
      this.hosts = HostStore.upsert(host);
    }
  }
}

/** 单例：页面直接 import { appState } */
export const appState: AppState = new AppState();

/**
 * 宿主集合变化的广播计数。AppStorage 是全局的，页面用 `@StorageLink('hostTick')` 订阅它，
 * 这样配对 / 切换设备 / 解绑之后，已经挂在导航栏里的页面（根工作台 ChatPage）也会重新渲染。
 * appState 本身是普通对象、不是 @State，光改它不会触发任何刷新。
 */
function bumpHostTick(): void {
  const tick: number = AppStorage.get<number>('hostTick') ?? 0;
  AppStorage.setOrCreate<number>('hostTick', tick + 1);
}
