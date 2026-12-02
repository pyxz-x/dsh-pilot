/**
 * 极简 Markdown 解析器（只做聊天消息里真正会出现的那部分）。
 *
 * 为什么要自己写：ArkUI 没有内置 Markdown，`RichText` 是 Web 内核渲染 HTML，套进来既重又没法
 * 跟着我们的主题走（深色、字号、圆角都会打架）。聊天正文的 Markdown 用量很集中：标题、段落、
 * 有序/无序列表、围栏代码、引用、分隔线、表格，加上行内的粗体/斜体/行内代码/链接/删除线，
 * 这十几样覆盖了 DSH 里 99% 的输出，所以写个小解析器，渲染交给 MarkdownView 用原生组件画。
 *
 * 解析只做两件事：切成块（block），块内再切成行内片段（run）。不追求 CommonMark 全兼容。
 */

/** 行内片段：一段同一样式的文字。 */
export interface MdRun {
  text: string;
  bold: boolean;
  italic: boolean;
  code: boolean;
  strike: boolean;
  /** 非空表示这是个链接（值是要打开的地址）。 */
  link: string;
}

/** 一个块。kind 取值见下面的常量。 */
export interface MdBlock {
  kind: string;
  /** 标题层级 1..6；表格不用。 */
  level: number;
  runs: MdRun[];
  /** 代码块/表格的原始行。 */
  lines: string[];
  /** 代码块的语言标注。 */
  lang: string;
  /** 表格：每行若干单元格。 */
  cells: string[][];
  /** 列表项：每项是若干行内片段。 */
  items: MdRun[][];
  /** 列表是否有序。 */
  ordered: boolean;
  /** 有序列表的起始号。 */
  start: number;
}

export const MD_PARA: string = 'p';
export const MD_HEADING: string = 'h';
export const MD_CODE: string = 'code';
export const MD_LIST: string = 'list';
export const MD_QUOTE: string = 'quote';
export const MD_HR: string = 'hr';
export const MD_TABLE: string = 'table';

function emptyBlock(kind: string): MdBlock {
  const b: MdBlock = {
    kind: kind,
    level: 0,
    runs: [],
    lines: [],
    lang: '',
    cells: [],
    items: [],
    ordered: false,
    start: 1
  };
  return b;
}

function emptyRun(): MdRun {
  const r: MdRun = { text: '', bold: false, italic: false, code: false, strike: false, link: '' };
  return r;
}

/** 把一段纯文本切成行内片段。 */
export function parseInline(text: string): MdRun[] {
  const out: MdRun[] = [];
  let buf: string = '';
  const flush = (): void => {
    if (buf.length > 0) {
      const r: MdRun = emptyRun();
      r.text = buf;
      out.push(r);
      buf = '';
    }
  };
  let i: number = 0;
  while (i < text.length) {
    const c: string = text.charAt(i);
    // 行内代码：`code`（不支持在里面再套样式）
    if (c === '`') {
      const end: number = text.indexOf('`', i + 1);
      if (end > i + 1) {
        flush();
        const r: MdRun = emptyRun();
        r.text = text.substring(i + 1, end);
        r.code = true;
        out.push(r);
        i = end + 1;
        continue;
      }
    }
    // 粗体：**x** 或 __x__
    if (text.startsWith('**', i) || text.startsWith('__', i)) {
      const mark: string = text.substring(i, i + 2);
      const end: number = text.indexOf(mark, i + 2);
      if (end > i + 2) {
        flush();
        const inner: MdRun[] = parseInline(text.substring(i + 2, end));
        for (let k = 0; k < inner.length; k++) {
          inner[k].bold = true;
          out.push(inner[k]);
        }
        i = end + 2;
        continue;
      }
    }
    // 删除线：~~x~~
    if (text.startsWith('~~', i)) {
      const end: number = text.indexOf('~~', i + 2);
      if (end > i + 2) {
        flush();
        const inner: MdRun[] = parseInline(text.substring(i + 2, end));
        for (let k = 0; k < inner.length; k++) {
          inner[k].strike = true;
          out.push(inner[k]);
        }
        i = end + 2;
        continue;
      }
    }
    // 斜体：*x* 或 _x_（前后不能是空格，避免把 * 当普通字符）
    if (c === '*' || c === '_') {
      const end: number = text.indexOf(c, i + 1);
      if (end > i + 1) {
        const innerText: string = text.substring(i + 1, end);
        if (innerText.length > 0 && innerText.indexOf('\n') < 0) {
          flush();
          const inner: MdRun[] = parseInline(innerText);
          for (let k = 0; k < inner.length; k++) {
            inner[k].italic = true;
            out.push(inner[k]);
          }
          i = end + 1;
          continue;
        }
      }
    }
    // 链接：[文字](地址)
    if (c === '[') {
      const closeBracket: number = text.indexOf(']', i + 1);
      if (closeBracket > i + 1 && text.charAt(closeBracket + 1) === '(') {
        const closeParen: number = text.indexOf(')', closeBracket + 2);
        if (closeParen > closeBracket + 2) {
          flush();
          const label: string = text.substring(i + 1, closeBracket);
          const url: string = text.substring(closeBracket + 2, closeParen);
          const inner: MdRun[] = parseInline(label);
          for (let k = 0; k < inner.length; k++) {
            inner[k].link = url;
            out.push(inner[k]);
          }
          i = closeParen + 1;
          continue;
        }
      }
    }
    buf += c;
    i++;
  }
  flush();
  return out;
}

/** 行首是块级语法吗？段落遇到它们就断。 */
function startsBlock(line: string): boolean {
  const t: string = line.trim();
  if (t.length === 0) {
    return true;
  }
  if (t.startsWith('```') || t.startsWith('~~~')) {
    return true;
  }
  if (/^#{1,6}\s+/.test(t)) {
    return true;
  }
  if (/^(-{3,}|\*{3,}|_{3,})$/.test(t)) {
    return true;
  }
  if (/^>\s?/.test(t)) {
    return true;
  }
  if (/^([-*+]|\d+[.)])\s+/.test(t)) {
    return true;
  }
  if (t.startsWith('|')) {
    return true;
  }
  return false;
}

/** 把一个表格行拆成单元格。 */
function splitRow(line: string): string[] {
  let t: string = line.trim();
  if (t.startsWith('|')) {
    t = t.substring(1);
  }
  if (t.endsWith('|')) {
    t = t.substring(0, t.length - 1);
  }
  const parts: string[] = t.split('|');
  const out: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    out.push(parts[i].trim());
  }
  return out;
}

/** 分隔行：|---|---| */
function isTableDivider(line: string): boolean {
  const t: string = line.trim();
  if (!/^\|?[\s:|-]+\|?$/.test(t)) {
    return false;
  }
  return t.indexOf('-') >= 0;
}

/** 主入口：把整段 Markdown 切成块。 */
export function parseMarkdown(text: string): MdBlock[] {
  const lines: string[] = text.split('\n');
  const blocks: MdBlock[] = [];
  let i: number = 0;
  while (i < lines.length) {
    const raw: string = lines[i];
    const line: string = raw.trim();
    if (line.length === 0) {
      i++;
      continue;
    }
    // 围栏代码块
    if (line.startsWith('```') || line.startsWith('~~~')) {
      const fence: string = line.substring(0, 3);
      const lang: string = line.substring(3).trim();
      const body: string[] = [];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith(fence)) {
        body.push(lines[i]);
        i++;
      }
      if (i < lines.length) {
        i++; // 跳过收尾围栏
      }
      const b: MdBlock = emptyBlock(MD_CODE);
      b.lang = lang;
      b.lines = body;
      blocks.push(b);
      continue;
    }
    // 标题
    const h: RegExpMatchArray | null = line.match(/^(#{1,6})\s+(.*)$/);
    if (h !== null) {
      const b: MdBlock = emptyBlock(MD_HEADING);
      b.level = h[1].length;
      b.runs = parseInline(h[2].trim());
      blocks.push(b);
      i++;
      continue;
    }
    // 分隔线
    if (/^(-{3,}|\*{3,}|_{3,})$/.test(line)) {
      blocks.push(emptyBlock(MD_HR));
      i++;
      continue;
    }
    // 引用：连续的 > 行合成一个块
    if (/^>\s?/.test(line)) {
      const parts: string[] = [];
      while (i < lines.length && /^>\s?/.test(lines[i].trim())) {
        parts.push(lines[i].trim().replace(/^>\s?/, ''));
        i++;
      }
      const b: MdBlock = emptyBlock(MD_QUOTE);
      b.runs = parseInline(parts.join('\n'));
      blocks.push(b);
      continue;
    }
    // 表格
    if (line.startsWith('|') && i + 1 < lines.length && isTableDivider(lines[i + 1])) {
      const b: MdBlock = emptyBlock(MD_TABLE);
      b.cells.push(splitRow(lines[i]));
      i += 2; // 表头 + 分隔行
      while (i < lines.length && lines[i].trim().startsWith('|')) {
        b.cells.push(splitRow(lines[i]));
        i++;
      }
      blocks.push(b);
      continue;
    }
    // 列表
    const li: RegExpMatchArray | null = line.match(/^([-*+]|\d+[.)])\s+(.*)$/);
    if (li !== null) {
      const ordered: boolean = /^\d/.test(li[1]);
      const b: MdBlock = emptyBlock(MD_LIST);
      b.ordered = ordered;
      b.start = ordered ? parseInt(li[1], 10) : 1;
      while (i < lines.length) {
        const cur: string = lines[i].trim();
        const m: RegExpMatchArray | null = cur.match(/^([-*+]|\d+[.)])\s+(.*)$/);
        if (m === null) {
          // 缩进的续行并到上一项
          if (cur.length > 0 && b.items.length > 0 && /^\s{2,}/.test(lines[i])) {
            const last: MdRun[] = b.items[b.items.length - 1];
            const more: MdRun[] = parseInline(cur);
            for (let k = 0; k < more.length; k++) {
              last.push(more[k]);
            }
            i++;
            continue;
          }
          break;
        }
        b.items.push(parseInline(m[2]));
        i++;
      }
      blocks.push(b);
      continue;
    }
    // 段落：一直吃到空行或下一个块的入口
    const para: string[] = [];
    while (i < lines.length && !startsBlock(lines[i])) {
      para.push(lines[i].trim());
      i++;
    }
    if (para.length > 0) {
      const b: MdBlock = emptyBlock(MD_PARA);
      b.runs = parseInline(para.join('\n'));
      blocks.push(b);
    } else {
      i++; // 兜底：避免死循环
    }
  }
  return blocks;
}
