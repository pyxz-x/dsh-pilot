/**
 * 视觉常量：照 Android 版那套深色配色（App 80% 时间在深色下用）。
 * 页面里只引用这里的常量，避免各处散落 #RRGGBB。
 */
export class Theme {
  // 背景层次
  static readonly bg: string = '#0B0D12';
  static readonly surface: string = '#12151D';
  static readonly surfaceAlt: string = '#191D28';
  static readonly surfaceHi: string = '#212636';
  static readonly divider: string = '#232936';

  // 文字
  static readonly text: string = '#E9ECF5';
  static readonly textDim: string = '#99A2B6';
  static readonly textFaint: string = '#6B748A';

  // 品牌与语义色
  static readonly accent: string = '#5B8CFF';
  static readonly accentDim: string = '#2A3C6B';
  static readonly accentText: string = '#FFFFFF';
  static readonly success: string = '#3ECF7A';
  static readonly warn: string = '#F5A524';
  static readonly danger: string = '#F2555A';

  // 气泡
  static readonly bubbleUser: string = '#2C4A86';
  static readonly bubbleAssistant: string = '#171B25';
  static readonly bubbleTool: string = '#131722';

  // 尺寸
  static readonly radius: number = 14;
  static readonly radiusSm: number = 10;
  static readonly gap: number = 12;
  static readonly gapSm: number = 8;
  static readonly gutter: number = 16;

  // 字号
  static readonly fontTitle: number = 18;
  static readonly fontBody: number = 15;
  static readonly fontSmall: number = 13;
  static readonly fontTiny: number = 11;

  // 代码块
  static readonly codeBg: string = '#0E1118';
  static readonly codeText: string = '#C8D3F0';
}