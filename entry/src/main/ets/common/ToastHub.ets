/**
 * 全局提示栈（对齐安卓版 `ToastStack`）。
 *
 * 安卓版不是用系统 toast，而是自己在根容器上叠一列圆角提示条：可以同时挂几条、
 * 从上往下排队淡入淡出。鸿蒙侧原本每个页面各自 `promptAction.showToast`，
 * 同一时刻只能看到一条，且样式跟界面不统一。这里改成共享一个队列：
 *
 * - 页面调 `ToastHub.push('已保存')`，条目进 `AppStorage('toasts')`；
 * - 根组件 `Index.ets` 挂一个 `ToastStack`，只负责画；
 * - 每条 2.4 秒后自动出队，最多同时显示 3 条（多了丢最旧的）。
 *
 * 用 `AppStorage` 而不是静态变量，是因为 ArkUI 只更新「读了变化过的状态」的节点，
 * 静态数组改了界面上不会动。
 */
export const TOAST_KEY: string = 'toasts';

/** 最多同时挂几条。 */
const MAX_TOASTS: number = 3;

/** 每条停留多久（毫秒）。 */
const TOAST_LIFE: number = 2400;

/** 一条提示。`kind` 决定图标与强调色：`info`（默认）/ `ok` / `warn` / `error`。 */
export interface ToastItem {
  id: number;
  text: string;
  kind: string;
}

/** 提示队列。 */
export class ToastHub {
  private static nextId: number = 1;

  /** 推一条提示。文字为空时直接忽略（避免出现空气泡）。 */
  static push(text: string, kind: string = 'info'): void {
    const message: string = text === undefined || text === null ? '' : text;
    if (message.length === 0) {
      return;
    }
    const current: ToastItem[] = ToastHub.items();
    const item: ToastItem = { id: ToastHub.nextId, text: message, kind: kind };
    ToastHub.nextId = ToastHub.nextId + 1;
    let next: ToastItem[] = current.concat([item]);
    if (next.length > MAX_TOASTS) {
      next = next.slice(next.length - MAX_TOASTS);
    }
    AppStorage.setOrCreate<ToastItem[]>(TOAST_KEY, next);
    setTimeout(() => {
      ToastHub.drop(item.id);
    }, TOAST_LIFE);
  }

  /** 报错用的快捷方式。 */
  static error(text: string): void {
    ToastHub.push(text, 'error');
  }

  /** 成功用的快捷方式。 */
  static ok(text: string): void {
    ToastHub.push(text, 'ok');
  }

  /** 从队列里摘掉一条。 */
  static drop(id: number): void {
    const current: ToastItem[] = ToastHub.items();
    const next: ToastItem[] = current.filter((t: ToastItem) => t.id !== id);
    if (next.length !== current.length) {
      AppStorage.setOrCreate<ToastItem[]>(TOAST_KEY, next);
    }
  }

  /** 清空（切换设备/退出时用）。 */
  static clear(): void {
    AppStorage.setOrCreate<ToastItem[]>(TOAST_KEY, [] as ToastItem[]);
  }

  private static items(): ToastItem[] {
    const stored: ToastItem[] | undefined = AppStorage.get<ToastItem[]>(TOAST_KEY);
    if (stored === undefined || stored === null) {
      return [] as ToastItem[];
    }
    return stored;
  }
}
