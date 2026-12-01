// 按 WCAG 2.1 复算深浅两套颜色令牌的对比度，验证「正文/次要文字/图标 ≥ 4.5:1」这条硬指标。
// 用法：node scripts/check-contrast.cjs        （有任何一对不达标就 exit 1）
const fs = require('fs');

const BASE = 'entry/src/main/resources/base/element/color.json';
const DARK = 'entry/src/main/resources/dark/element/color.json';
const NEED = 4.5; // 正文与图标统一按 AA 正文标准（惯例值，官方 Markdown 未给数）

const load = (p) => {
  const out = {};
  for (const c of JSON.parse(fs.readFileSync(p, 'utf8')).color) out[c.name] = c.value;
  return out;
};
const base = load(BASE);
const dark = load(DARK);

const rgb = (h) => {
  let s = h.replace('#', '');
  if (s.length === 8) s = s.slice(2); // #AARRGGBB → 丢 alpha，scrim 类不参与对比
  return [0, 2, 4].map((i) => parseInt(s.slice(i, i + 2), 16) / 255);
};
const lum = (c) => {
  const f = (v) => (v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4));
  const [r, g, b] = rgb(c).map(f);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const ratio = (a, b) => {
  const [x, y] = [lum(a), lum(b)].sort((m, n) => n - m);
  return (x + 0.05) / (y + 0.05);
};

// 会落在正文位置的前景色
const FG = ['dsh_text', 'dsh_text_dim', 'dsh_text_faint', 'dsh_accent', 'dsh_success', 'dsh_warn', 'dsh_danger', 'dsh_icon', 'dsh_icon_dim'];
// 会当背景的表面色
const BG = ['dsh_bg', 'dsh_sidebar', 'dsh_surface', 'dsh_surface_alt', 'dsh_surface_hi', 'dsh_surface_sunken'];
// 成对使用的（前景 / 背景）
const PAIRS = [
  ['dsh_accent_text', 'dsh_accent'],
  ['dsh_text', 'dsh_bubble_user'],
  ['dsh_text', 'dsh_bubble_assistant'],
  ['dsh_text', 'dsh_bubble_tool'],
  ['dsh_code_text', 'dsh_code_bg'],
  ['dsh_success', 'dsh_success_dim'],
  ['dsh_warn', 'dsh_warn_dim'],
  ['dsh_danger', 'dsh_danger_dim'],
  ['dsh_accent', 'dsh_accent_dim'],
];

const miss = Object.keys(base).filter((k) => !(k in dark));
const extra = Object.keys(dark).filter((k) => !(k in base));
if (miss.length || extra.length) {
  console.log(`\x1b[31m两套令牌不一致：浅色缺 ${miss.join(',') || '无'}；深色缺 ${extra.join(',') || '无'}\x1b[0m`);
  process.exit(1);
}

const rows = [];
for (const fg of FG) {
  for (const bg of BG) {
    rows.push([fg, bg, ratio(base[fg], base[bg]), ratio(dark[fg], dark[bg])]);
  }
}
for (const [fg, bg] of PAIRS) {
  rows.push([fg, bg, ratio(base[fg], base[bg]), ratio(dark[fg], dark[bg])]);
}

let bad = 0;
const pad = (s, n) => String(s) + ' '.repeat(Math.max(0, n - String(s).length));
console.log(pad('前景', 18) + pad('背景', 22) + '  浅色    深色');
for (const [fg, bg, r1, r2] of rows) {
  const fail = r1 < NEED || r2 < NEED;
  if (fail) bad += 1;
  const tag = fail ? '  ✗' : '';
  console.log(pad(fg, 18) + pad(bg, 22) + `  ${r1.toFixed(2)}    ${r2.toFixed(2)}${tag}`);
}

const worst = rows.slice().sort((a, b) => Math.min(a[2], a[3]) - Math.min(b[2], b[3]))[0];
console.log('');
console.log(`令牌 ${Object.keys(base).length} 个（浅/深一一对应）｜检查 ${rows.length} 对｜要求 ≥ ${NEED}:1`);
console.log(`最低的一对：${worst[0]} on ${worst[1]} → 浅 ${worst[2].toFixed(2)} / 深 ${worst[3].toFixed(2)}`);
if (bad > 0) {
  console.log(`\x1b[31m${bad} 对不达标\x1b[0m`);
  process.exit(1);
}
console.log('\x1b[32m全部达标\x1b[0m');
