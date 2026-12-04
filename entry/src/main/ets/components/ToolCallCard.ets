/**
 * 一个工具调用行，形态对齐电脑端 DSH 的 `ToolRow`（不是卡片，是一行过程条目）。
 *
 * DSH 的一行（`dsh-client-ui-tool/src/client/tool/components/ToolRow.module.css` 顶部注释）：
 *   「24px single line — [16 leading] gap6 [title 13/24] gap8 [2x2 dot] gap8 [summary FILL truncate]」
 *   点整行展开，展开体是 `.ioCard`：0.5px border-l1 + radius-lg + markdown-code-block 底 +
 *   11/16 等宽，IN/OUT 两段（`.ioLabel` 用 label-caption 色，`.ioText` 用 label-secondary 色，
 *   失败时错误色），正文各自滚动、`max-height:150px`。
 *
 * 手机线路上的现实：宿主 wire-cut.js 为省流量砍掉了 argsRaw / output，读出来常常是空串。
 * 所以这里的展开体分两种情况——有正文就地展开看，没正文给一颗「在电脑上查看」的胶囊按钮，
 * 点它回到原来的半模态（ChatPage 的 openToolStep 去 `GET /session/step` 取）。
 */
import { Block } from '../model/Session';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { ChatReducer } from '../viewmodel/ChatReducer';
import { CodeBlockView } from './CodeBlockView';

/** 折叠态摘要最多多少字（DSH 是一行 nowrap+ellipsis，这里限个长度省排版）。 */
const SUMMARY_MAX: number = 96;

@Component
export struct ToolCallCard {
  @Prop block: Block = ChatReducer.emptyBlock();
  /** 展开体里点「在电脑上查看」：交给页面按 callId 去电脑取完整参数与输出。 */
  onOpen: (callId: string) => void = () => {};

  /** 本地位展开态（DSH 的 disclosure）。 */
  @State open: boolean = false;

  /** 状态 → 颜色：running 琥珀、ok 绿、error 红、stopped 灰。 */
  private stateColor(): ResourceColor {
    if (this.block.state === 'running') {
      return Theme.stateWarnPrimary;
    }
    if (this.block.state === 'ok') {
      return Theme.stateSuccessPrimary;
    }
    if (this.block.state === 'error') {
      return Theme.stateErrorPrimary;
    }
    return Theme.labelTertiary;
  }

  /** 右侧角标文案：DSH 成功行不写字（只靠颜色/图标），失败/中断/进行中才写。 */
  private stateText(): string {
    if (this.block.state === 'running') {
      return '运行中';
    }
    if (this.block.state === 'error') {
      return '失败';
    }
    if (this.block.state === 'stopped') {
      return '已停止';
    }
    return '';
  }

  private title(): string {
    return this.block.name.length > 0 ? this.block.name : '工具';
  }

  /** 行首图标：按工具名归类，取 Icons 里已有的 symbol（没有专用图标就落到扳手）。 */
  private icon(): Resource {
    const n: string = this.block.name.toLowerCase();
    if (n.indexOf('bash') >= 0 || n.indexOf('shell') >= 0 || n.indexOf('terminal') >= 0
      || n.indexOf('exec') >= 0 || n.indexOf('command') >= 0) {
      return Icons.terminal;
    }
    if (n.indexOf('search') >= 0 || n.indexOf('grep') >= 0 || n.indexOf('glob') >= 0
      || n.indexOf('find') >= 0) {
      return Icons.search;
    }
    if (n.indexOf('web') >= 0 || n.indexOf('fetch') >= 0 || n.indexOf('http') >= 0
      || n.indexOf('url') >= 0) {
      return Icons.download;
    }
    if (n.indexOf('read') >= 0 || n.indexOf('write') >= 0 || n.indexOf('edit') >= 0
      || n.indexOf('file') >= 0 || n.indexOf('patch') >= 0 || n.indexOf('diff') >= 0) {
      return Icons.file;
    }
    if (n.indexOf('ask') >= 0 || n.indexOf('question') >= 0) {
      return Icons.question;
    }
    if (n.indexOf('todo') >= 0 || n.indexOf('plan') >= 0 || n.indexOf('list') >= 0) {
      return Icons.list;
    }
    if (n.indexOf('agent') >= 0 || n.indexOf('task') >= 0 || n.indexOf('fork') >= 0) {
      return Icons.fork;
    }
    return Icons.tools;
  }

  /**
   * 一句话参数摘要（DSH 的 `.summary`）：优先把参数 JSON 里最像「一句话」的字段抠出来
   * （命令 / 路径 / 查询词），抠不到再退回参数首行，最后退回输出首行。
   */
  private summary(): string {
    const args: string = this.block.argsRaw;
    const out: string = this.block.output;
    // 失败行：DSH 用结果首行顶替摘要（`.errorSummary`）。
    if (this.block.state === 'error' && out.length > 0) {
      return ToolCallCard.clamp(ToolCallCard.firstLine(out));
    }
    if (args.length > 0) {
      if (args.charAt(0) === '{') {
        const cmd: string = ToolCallCard.jsonString(args, 'command');
        if (cmd.length > 0) {
          return ToolCallCard.clamp(ToolCallCard.oneLine(cmd));
        }
        const filePath: string = ToolCallCard.jsonString(args, 'file_path');
        if (filePath.length > 0) {
          return ToolCallCard.clamp(filePath);
        }
        const path: string = ToolCallCard.jsonString(args, 'path');
        if (path.length > 0) {
          return ToolCallCard.clamp(path);
        }
        const query: string = ToolCallCard.jsonString(args, 'query');
        if (query.length > 0) {
          return ToolCallCard.clamp(ToolCallCard.oneLine(query));
        }
      }
      const line: string = ToolCallCard.firstLine(args);
      if (line.length > 0) {
        return ToolCallCard.clamp(line);
      }
    }
    if (out.length > 0) {
      const line: string = ToolCallCard.firstLine(out);
      if (line.length > 0) {
        return ToolCallCard.clamp(line);
      }
    }
    return '';
  }

  private hasInput(): boolean {
    return this.block.argsRaw.length > 0;
  }

  private hasOutput(): boolean {
    return this.block.output.length > 0;
  }

  private static firstLine(text: string): string {
    const idx: number = text.indexOf('\n');
    const line: string = idx >= 0 ? text.substring(0, idx) : text;
    return line.trim();
  }

  /** JSON 里的换行/制表转义压成空格，摘要保持一行。 */
  private static oneLine(text: string): string {
    return text.split('\n').join(' ').split('\r').join(' ').split('\t').join(' ');
  }

  private static clamp(text: string): string {
    return text.length > SUMMARY_MAX ? `${text.substring(0, SUMMARY_MAX)}…` : text;
  }

  /** 从参数 JSON 里抠一个字符串字段（不做完整解析，够用且不会因为坏 JSON 抛错）。 */
  private static jsonString(raw: string, key: string): string {
    const needle: string = `"${key}"`;
    const at: number = raw.indexOf(needle);
    if (at < 0) {
      return '';
    }
    let i: number = at + needle.length;
    while (i < raw.length && (raw.charAt(i) === ':' || raw.charAt(i) === ' ')) {
      i++;
    }
    if (i >= raw.length || raw.charAt(i) !== '"') {
      return '';
    }
    i++;
    let out: string = '';
    while (i < raw.length) {
      const c: string = raw.charAt(i);
      if (c === '\\') {
        const n: string = i + 1 < raw.length ? raw.charAt(i + 1) : '';
        if (n === 'n' || n === 'r' || n === 't') {
          out += ' ';
        } else {
          out += n;
        }
        i += 2;
        continue;
      }
      if (c === '"') {
        break;
      }
      out += c;
      i++;
    }
    return out;
  }

  @Builder
  headerView() {
    Row() {
      // DSH 的 leading：16px 图标，与标题 gap 6。
      SymbolGlyph(this.icon())
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelTertiary])
      Text(this.title())
        .fontSize(Theme.fontChip)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.labelPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '46%' })
        .margin({ left: Theme.gapXs + 2 })
      if (this.summary().length > 0) {
        // DSH 的 .sep 分隔点：2×2、圆角 1、左右各 8（用形状画，不写 glyph）。
        Circle()
          .width(2)
          .height(2)
          .fill(Theme.labelTertiary)
          .margin({ left: Theme.gapSm, right: Theme.gapSm })
        Text(this.summary())
          .fontSize(Theme.fontSmall)
          .fontColor(this.block.state === 'error' ? Theme.stateErrorPrimary :
            (this.block.state === 'stopped' ? Theme.stateWarnPrimary : Theme.labelSecondary))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      } else {
        Blank()
      }
      if (this.stateText().length > 0) {
        Text(this.stateText())
          .fontSize(Theme.fontMicro)
          .fontColor(this.stateColor())
          .maxLines(1)
          .margin({ left: Theme.gapSm })
      }
      SymbolGlyph(this.open ? Icons.chevronDown : Icons.chevronRight)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelTertiary])
        .margin({ left: Theme.gapXs })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gapSm, right: Theme.gapXs, top: Theme.gapXs, bottom: Theme.gapXs })
    .constraintSize({ minHeight: Theme.controlLg })
    .borderRadius(Theme.radiusSm)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .accessibilityText(this.open ? '收起这一步的参数与输出' : '展开这一步的参数与输出')
    .onClick(() => {
      animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
        this.open = !this.open;
      });
    })
  }

  /** 展开体里的「去电脑取」胶囊：DSH 的 `.inspectButton`（11/16、胶囊、border-l3）。 */
  @Builder
  inspectButton() {
    Row() {
      SymbolGlyph(Icons.info)
        .fontSize(Theme.iconSizeXs)
        .fontColor([Theme.labelSecondary])
      Text('在电脑上查看')
        .fontSize(Theme.fontMicro)
        .fontColor(Theme.labelSecondary)
        .maxLines(1)
        .margin({ left: Theme.gapXs })
    }
    .alignItems(VerticalAlign.Center)
    .padding({ left: Theme.gapSm, right: Theme.gapSm, top: 2, bottom: 2 })
    .border({ width: 0.5, color: Theme.borderL2 })
    .borderRadius(Theme.radiusPill)
    .stateStyles({ pressed: { .backgroundColor(Theme.interactiveBgHover) } })
    .accessibilityText('在电脑上查看这一步的完整参数与输出')
    .onClick(() => {
      this.onOpen(this.block.callId);
    })
  }

  @Builder
  bodyView() {
    Column() {
      if (this.hasInput()) {
        Column() {
          CodeBlockView({ text: this.block.argsRaw, label: '参数', maxLines: 8 })
        }
        .width('100%')
        .margin({ bottom: Theme.gapSm })
      }
      if (this.hasOutput()) {
        Column() {
          CodeBlockView({
            text: this.block.output,
            label: '输出',
            maxLines: 12,
            failed: this.block.state === 'error'
          })
        }
        .width('100%')
      }
      if (!this.hasInput() && !this.hasOutput()) {
        Text('这一步的参数与输出没随会话下发')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .padding({ left: Theme.gapSm, right: Theme.gapSm, top: Theme.gapXs, bottom: Theme.gapXs })
      }
      if (this.block.callId.length > 0) {
        Row() {
          this.inspectButton()
        }
        .width('100%')
        .padding({ left: Theme.gapXs, top: Theme.gapXs })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Theme.gapSm, right: Theme.gapSm, bottom: Theme.gapSm })
  }

  build() {
    Column() {
      this.headerView()
      if (this.open) {
        this.bodyView()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: Theme.gapXs, bottom: Theme.gapXs })
  }
}
