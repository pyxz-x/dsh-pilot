import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { HostProfile, HostJson } from '../model/Host';
import { Logger } from '../common/Logger';

const STORE_NAME: string = 'dsh_remote_hosts';
const KEY_HOSTS: string = 'hosts';
const KEY_ACTIVE: string = 'active';

/** 已配对宿主的本地存储（preferences，明文，等同设备密码，随应用卸载清除） */
export class HostStore {
  private static pref: preferences.Preferences | undefined = undefined;

  private static store(): preferences.Preferences {
    if (HostStore.pref === undefined) {
      const ctx: common.Context = AppStorage.get<common.Context>('appContext') as common.Context;
      HostStore.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
    }
    return HostStore.pref as preferences.Preferences;
  }

  static load(): HostProfile[] {
    try {
      const raw: preferences.ValueType = HostStore.store().getSync(KEY_HOSTS, '[]');
      const text: string = typeof raw === 'string' ? raw as string : '[]';
      const list: Object[] = JSON.parse(text) as Object[];
      const out: HostProfile[] = [];
      list.forEach((row: Object) => {
        out.push(HostProfile.fromJson(row as Record<string, Object>));
      });
      return out;
    } catch (e) {
      Logger.warn('HostStore.load failed: ' + JSON.stringify(e));
      return [];
    }
  }

  static save(hosts: HostProfile[]): void {
    try {
      const rows: HostJson[] = [];
      hosts.forEach((h: HostProfile) => rows.push(h.toJson()));
      const p: preferences.Preferences = HostStore.store();
      p.putSync(KEY_HOSTS, JSON.stringify(rows));
      p.flush();
    } catch (e) {
      Logger.error('HostStore.save failed: ' + JSON.stringify(e));
    }
  }

  static activeId(): string {
    const v: preferences.ValueType = HostStore.store().getSync(KEY_ACTIVE, '');
    return typeof v === 'string' ? v as string : '';
  }

  static setActive(id: string): void {
    try {
      const p: preferences.Preferences = HostStore.store();
      p.putSync(KEY_ACTIVE, id);
      p.flush();
    } catch (e) {
      Logger.error('HostStore.setActive failed: ' + JSON.stringify(e));
    }
  }

  static upsert(host: HostProfile): HostProfile[] {
    const list: HostProfile[] = HostStore.load();
    const idx: number = list.findIndex((h: HostProfile) => h.instanceId === host.instanceId);
    if (idx >= 0) {
      list[idx] = host;
    } else {
      list.push(host);
    }
    HostStore.save(list);
    HostStore.setActive(host.instanceId);
    return list;
  }

  static remove(instanceId: string): HostProfile[] {
    const list: HostProfile[] = HostStore.load().filter((h: HostProfile) => h.instanceId !== instanceId);
    HostStore.save(list);
    if (HostStore.activeId() === instanceId) {
      HostStore.setActive(list.length > 0 ? list[0].instanceId : '');
    }
    return list;
  }

  static find(instanceId: string): HostProfile | undefined {
    return HostStore.load().find((h: HostProfile) => h.instanceId === instanceId);
  }
}