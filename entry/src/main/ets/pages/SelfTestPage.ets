import { common } from '@kit.AbilityKit';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import { Bytes } from '../protocol/Bytes';
import { Crypto } from '../protocol/Crypto';
import { Protocol, PairQr, SessionKeys } from '../protocol/Protocol';
import { Parse } from '../model/Session';
import { appState } from '../common/AppState';

const TAG = 'SelfTest';

/** 一条自检结果。 */
interface TestRow {
  name: string;
  expected: string;
  actual: string;
  ok: boolean;
}

/** 向量文件结构（只声明用到的字段）。 */
interface VectorInputs {
  ticket: string;
  deviceKey: string;
  instanceId: string;
  pairNonce: string;
  bodyNonce: string;
  downNonce: string;
  paramsNonce: string;
  pairPlain: string;
  bodyPlain: string;
  responsePlain: string;
  paramsPlain: string;
  requestMethod: string;
  requestPath: string;
  requestQuery: string;
  requestTs: number;
}

interface VectorExpect {
  pairKey: string;
  keyUp: string;
  keyDown: string;
  keySig: string;
  pairSealed: string;
  upSealed: string;
  downSealed: string;
  paramsSealed: string;
  canonical: string;
  signature: string;
}

/**
 * 协议自检页：拿宿主下发的跨端测试向量（rawfile/e2ee-vectors.json）逐项比对。
 *
 * 这是「不用连电脑也能证明加密层是对的」的唯一手段：向量里 pairKey/密钥/密文/签名
 * 都是宿主编解码出来的确定值，本地算出来必须逐字节一致，否则配对或 SSE 一定失败。
 * 注意：向量里的 nonce 是 **hex**，而线上协议里传的 nonce 是 base64url —— 两者不要混。
 */
@Component
export struct SelfTestPage {
  nav: NavPathStack = new NavPathStack();
  @State rows: TestRow[] = [];
  @State running: boolean = false;
  @State summary: string = '';
  @State allPassed: boolean = false;

  aboutToAppear(): void {
    this.run();
  }

  private loadVectors(): string {
    const ctx: common.UIAbilityContext | undefined = appState.context;
    if (ctx === undefined) {
      throw new Error('应用上下文未就绪');
    }
    const raw: Uint8Array = ctx.resourceManager.getRawFileContentSync('e2ee-vectors.json');
    return Bytes.str(raw);
  }

  private push(name: string, expected: string, actual: string): void {
    const ok: boolean = expected.length > 0 && expected === actual;
    this.rows.push({ name: name, expected: expected, actual: actual, ok: ok } as TestRow);
  }

  private run(): void {
    if (this.running) {
      return;
    }
    this.running = true;
    this.rows = [];
    let passed: number = 0;
    let total: number = 0;
    try {
      const text: string = this.loadVectors();
      const root: Record<string, Object> = JSON.parse(text) as Record<string, Object>;
      const rawIn: Record<string, Object> = Parse.obj(root['inputs']);
      const rawEx: Record<string, Object> = Parse.obj(root['expect']);

      const inputs: VectorInputs = {
        ticket: Parse.str(rawIn['ticket']),
        deviceKey: Parse.str(rawIn['deviceKey']),
        instanceId: Parse.str(rawIn['instanceId']),
        pairNonce: Parse.str(rawIn['pairNonce']),
        bodyNonce: Parse.str(rawIn['bodyNonce']),
        downNonce: Parse.str(rawIn['downNonce']),
        paramsNonce: Parse.str(rawIn['paramsNonce']),
        pairPlain: Parse.str(rawIn['pairPlain']),
        bodyPlain: Parse.str(rawIn['bodyPlain']),
        responsePlain: Parse.str(rawIn['responsePlain']),
        paramsPlain: Parse.str(rawIn['paramsPlain']),
        requestMethod: Parse.str(rawIn['requestMethod']),
        requestPath: Parse.str(rawIn['requestPath']),
        requestQuery: Parse.str(rawIn['requestQuery']),
        requestTs: Parse.num(rawIn['requestTs'])
      };
      const expect: VectorExpect = {
        pairKey: Parse.str(rawEx['pairKey']),
        keyUp: Parse.str(rawEx['keyUp']),
        keyDown: Parse.str(rawEx['keyDown']),
        keySig: Parse.str(rawEx['keySig']),
        pairSealed: Parse.str(rawEx['pairSealed']),
        upSealed: Parse.str(rawEx['upSealed']),
        downSealed: Parse.str(rawEx['downSealed']),
        paramsSealed: Parse.str(rawEx['paramsSealed']),
        canonical: Parse.str(rawEx['canonical']),
        signature: Parse.str(rawEx['signature'])
      };

      const ticket: Uint8Array = Bytes.fromHex(inputs.ticket);
      const deviceKey: Uint8Array = Bytes.fromHex(inputs.deviceKey);
      const method: string = inputs.requestMethod;
      const path: string = inputs.requestPath;
      const query: string = inputs.requestQuery;
      const ts: number = inputs.requestTs;

      // 1) 配对密钥：HKDF(ticket, salt=instanceId, info='dsh-pair-v2')
      const pairKey: Uint8Array = Protocol.pairKey(Bytes.b64url(ticket), inputs.instanceId);
      this.push('pairKey HKDF', expect.pairKey, Bytes.hex(pairKey));

      // 2) 会话密钥三条
      const keys: SessionKeys = Protocol.sessionKeys(deviceKey);
      this.push('keyUp', expect.keyUp, Bytes.hex(keys.up));
      this.push('keyDown', expect.keyDown, Bytes.hex(keys.down));
      this.push('keySig', expect.keySig, Bytes.hex(keys.sig));

      // 3) 配对信封：nonce 来自向量（hex），AAD = pair|v2|<instanceId>
      const pairNonce: Uint8Array = Bytes.fromHex(inputs.pairNonce);
      const pairSealed: Uint8Array = Crypto.aesGcmEncrypt(pairKey, pairNonce,
        Bytes.utf8(inputs.pairPlain), Bytes.utf8('pair|v2|' + inputs.instanceId));
      this.push('pairSealed', expect.pairSealed, Bytes.hex(pairSealed));
      const pairBack: string = Bytes.str(Crypto.aesGcmDecrypt(pairKey, pairNonce, pairSealed,
        Bytes.utf8('pair|v2|' + inputs.instanceId)));
      this.push('pair 解密回原文', inputs.pairPlain, pairBack);

      // 4) 请求体上行信封：AAD = v2|up|<METHOD>|<PATH>
      const upNonce: Uint8Array = Bytes.fromHex(inputs.bodyNonce);
      const upAad: string = 'v2|up|' + method + '|' + path;
      const upSealed: Uint8Array = Crypto.aesGcmEncrypt(keys.up, upNonce,
        Bytes.utf8(inputs.bodyPlain), Bytes.utf8(upAad));
      this.push('upSealed', expect.upSealed, Bytes.hex(upSealed));
      this.push('up 解密回原文', inputs.bodyPlain,
        Bytes.str(Crypto.aesGcmDecrypt(keys.up, upNonce, upSealed, Bytes.utf8(upAad))));

      // 5) 响应信封（下行）：AAD = v2|down|<METHOD>|<PATH>|<TS>|<NONCE>
      const downNonce: Uint8Array = Bytes.fromHex(inputs.downNonce);
      const reqNonce: string = Bytes.b64url(Bytes.fromHex(inputs.bodyNonce));
      const downAad: string = 'v2|down|' + method + '|' + path + '|' + ts.toString() + '|' + reqNonce;
      const downSealed: Uint8Array = Crypto.aesGcmEncrypt(keys.down, downNonce,
        Bytes.utf8(inputs.responsePlain), Bytes.utf8(downAad));
      this.push('downSealed', expect.downSealed, Bytes.hex(downSealed));
      this.push('down 解密回原文', inputs.responsePlain,
        Bytes.str(Crypto.aesGcmDecrypt(keys.down, downNonce, downSealed, Bytes.utf8(downAad))));

      // 6) 私密查询参数信封：AAD = v2|params|<TS>|<NONCE>
      const paramsNonce: Uint8Array = Bytes.fromHex(inputs.paramsNonce);
      const paramsAad: string = 'v2|params|' + ts.toString() + '|' + reqNonce;
      const paramsSealed: Uint8Array = Crypto.aesGcmEncrypt(keys.up, paramsNonce,
        Bytes.utf8(inputs.paramsPlain), Bytes.utf8(paramsAad));
      this.push('paramsSealed', expect.paramsSealed, Bytes.hex(paramsSealed));

      // 7) 签名：canonical 拼的是「封装后的请求体」的 sha256，不是明文
      const signed = Protocol.signRequest(keys, '0011223344556677', method, path, query,
        inputs.bodyPlain, ts, reqNonce);
      this.push('canonical 拼接', expect.canonical,
        this.canonical(method, path, query, ts, reqNonce, signed.body));
      this.push('请求签名', expect.signature, signed.sig);

      // 8) 编码往返（base64url 无填充是本工程手写的，容易错）
      const rnd: Uint8Array = Crypto.randomBytes(32);
      this.push('base64url 往返', Bytes.hex(rnd), Bytes.hex(Bytes.fromB64url(Bytes.b64url(rnd))));
      const rnd2: Uint8Array = Crypto.randomBytes(16);
      this.push('base64 往返', Bytes.hex(rnd2), Bytes.hex(Bytes.fromB64(Bytes.b64(rnd2))));
      this.push('二维码解析', 'a1b2c3d4', this.qrProbe());

      for (let i = 0; i < this.rows.length; i++) {
        total++;
        if (this.rows[i].ok) {
          passed++;
        }
      }
    } catch (e) {
      const msg: string = (e as Error).message;
      Logger.error(TAG, '自检异常: ' + msg);
      this.rows.push({ name: '自检执行异常', expected: '无异常', actual: msg, ok: false } as TestRow);
    }
    this.rows = this.rows.slice();
    this.allPassed = total > 0 && passed === total;
    this.summary = passed + '/' + total + ' 项通过' + (this.allPassed ? '：加密与协议实现与宿主完全一致' : '：存在不一致，请先修协议层');
    Logger.info(TAG, this.summary);
    this.running = false;
  }

  /** 独立重建 canonical 串（哈希对象是最终 body 字符串），避免直接借用被测的 signRequest 内部实现。 */
  private canonical(method: string, path: string, query: string, ts: number, nonce: string, bodyText: string): string {
    return 'v2\n' + method + '\n' + path + '\n' + query + '\n' + ts.toString() + '\n' + nonce + '\n' +
      Bytes.hex(Crypto.sha256(Bytes.utf8(bodyText)));
  }

  /** 扫到的二维码原文能否解析出 instanceId（顺带验证 dshpair:// 拆包）。 */
  private qrProbe(): string {
    const payload: string = '{"type":"dsh-pair","version":1,"name":"PC","instanceId":"a1b2c3d4",' +
      '"code":"123456","proto":2,"ticket":"' + Bytes.b64url(Crypto.randomBytes(32)) + '",' +
      '"lanUrls":["http://192.168.1.2:51887"]}';
    const qr: PairQr = Protocol.parseQr('dshpair://v1?data=' + encodeURIComponent(payload));
    return qr.instanceId;
  }

  private runColor(ok: boolean): ResourceColor {
    return ok ? Theme.stateSuccessPrimary : Theme.stateErrorPrimary;
  }

  @Builder
  header() {
    Row() {
      SymbolGlyph(Icons.back)
        .fontSize(Theme.iconSize)
        .fontColor([Theme.labelPrimary])
        .width(Theme.touchTarget)
        .height(Theme.touchTarget)
        .accessibilityText('返回')
        .stateStyles({ pressed: { .opacity(0.6) } })
        .onClick(() => {
          this.nav.pop();
        })
      Text('协议自检')
        .fontSize(Theme.fontTitle)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ left: Theme.gapSm })
      Row() {
        Text(this.running ? '…' : '重跑')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.brandPrimary)
      }
      .height(Theme.touchTarget)
      .padding({ left: Theme.gap, right: Theme.gap })
      .alignItems(VerticalAlign.Center)
      .accessibilityText('重新运行自检')
      .stateStyles({ pressed: { .opacity(0.6) } })
      .onClick(() => {
        this.run();
      })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: Theme.gapSm, right: Theme.gutter })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: Theme.borderL2 })
  }

  @Builder
  rowView(row: TestRow) {
    Column() {
      Row() {
        SymbolGlyph(row.ok ? Icons.checkCircle : Icons.closeCircle)
          .fontSize(Theme.iconSizeSm)
          .fontColor([this.runColor(row.ok)])
          .width(Theme.iconSizeSm)
        Text(row.name)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      if (!row.ok) {
        Text('期望 ' + row.expected)
          .fontSize(Theme.fontTiny)
          .fontFamily('monospace')
          .fontColor(Theme.labelSecondary)
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityText('期望 ' + row.expected)
          .margin({ top: 4 })
        Text('实际 ' + row.actual)
          .fontSize(Theme.fontTiny)
          .fontFamily('monospace')
          .fontColor(Theme.stateErrorPrimary)
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityText('实际 ' + row.actual)
          .margin({ top: 2 })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Theme.rowHeight })
    .padding({ top: Theme.gapSm, bottom: Theme.gapSm, left: 4, right: 4 })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      Column() {
      this.header()
      Row() {
        Text(this.summary.length > 0 ? this.summary : '正在运行…')
          .fontSize(Theme.fontSmall)
          .fontColor(this.allPassed ? Theme.stateSuccessPrimary : Theme.stateWarnPrimary)
          .padding({ top: 10, bottom: 10 })
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter })

      List() {
        ForEach(this.rows, (row: TestRow) => {
          ListItem() {
            this.rowView(row)
          }
        }, (row: TestRow) => row.name + (row.ok ? '1' : '0'))
        ListItem() {
          Text('自检使用 rawfile/e2ee-vectors.json（与宿主仓库同一份向量）。向量里的 nonce 是 hex 表示，' +
            '线上协议中传输的 nonce 是 base64url；本页把两者都算了一遍。')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .padding({ top: 14, bottom: 20 })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter })
      .divider({ strokeWidth: 1, color: Theme.borderL2 })
    }
    .width('100%')
    .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}
