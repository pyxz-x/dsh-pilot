import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0d5b;
const TAG: string = 'DshRemote';

/**
 * 极简日志封装。release 下只保留 warn/error，避免刷屏。
 *
 * 两个参数都可缺省：调用点既有 `Logger.info('msg')`，也有全工程惯用的
 * `Logger.info(TAG, 'msg')`。detail 存在时拼在 msg 后面一起打出来，
 * 这样不用去动任何调用点（调用点可能正在被并行修改）。
 */
export class Logger {
  static debug(msg: string, detail?: string): void {
    hilog.debug(DOMAIN, TAG, '%{public}s', Logger.join(msg, detail));
  }

  static info(msg: string, detail?: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', Logger.join(msg, detail));
  }

  static warn(msg: string, detail?: string): void {
    hilog.warn(DOMAIN, TAG, '%{public}s', Logger.join(msg, detail));
  }

  static error(msg: string, detail?: string): void {
    hilog.error(DOMAIN, TAG, '%{public}s', Logger.join(msg, detail));
  }

  private static join(msg: string, detail?: string): string {
    return detail === undefined ? msg : msg + ' ' + detail;
  }
}
