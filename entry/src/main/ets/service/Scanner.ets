import { scanBarcode, scanCore } from '@kit.ScanKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

const TAG = 'Scanner';

/**
 * 扫二维码：调系统扫码 UI（ScanKit），只认二维码。
 * 返回 originalValue 原文，交给 Protocol.parseQr 解析 dshpair:// 链接。
 */
export class Scanner {
  static async scanQr(context: common.Context): Promise<string> {
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: false,
      enableAlbum: true
    };
    try {
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(context, options);
      const value: string = result.originalValue;
      Logger.info(TAG, `扫码结果长度=${value.length}`);
      return value;
    } catch (err) {
      const e = err as BusinessError;
      Logger.warn(TAG, `扫码失败 code=${e.code} msg=${e.message}`);
      throw new Error(e.code === 1000500002 ? '扫码已取消' : `扫码失败：${e.message}`);
    }
  }
}