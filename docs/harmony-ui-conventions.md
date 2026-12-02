# 鸿蒙 UI 落地约定（本工程专用）

这份文件写给要改这个工程界面的人（和 AI）：把 HarmonyOS Design 的通用设计原则
（一致 / 高效 / 清晰 / 安全）翻译成**本仓库能直接照抄的 ArkTS 写法**。
规范数值的依据与出处见 [`harmony-design-checklist.md`](harmony-design-checklist.md)。

一句话判断标准：**能被鸿蒙系统组件做的事，就不要自己画；颜色和尺寸只从 `Theme` 取；
凡是「点了没反应、看不懂、点不到」的地方都是 bug。**

---

## 0. 改之前先看这三条

1. **不要新增 `#RRGGBB` 字面量。** 颜色一律 `Theme.xxx`，它指向 `app.color.dsh_*` 资源，
   浅色在 `resources/base/element/color.json`、深色在 `resources/dark/element/color.json`，
   系统切深浅色时自动替换。要新颜色就往这两个文件里加一对同名资源，再在 `Theme` 里暴露。
2. **不要新增自绘的全屏遮罩弹层。** 半模态用 `bindSheet`，菜单用 `bindMenu` /
   `bindContextMenu`，确认框用系统弹窗。理由：系统的半模态自带遮罩、拖拽条、进出场动效、
   手势返回（下滑关闭）和焦点管理，自绘的这五样全都要自己写还写不对。
3. **每个可点区域至少 40vp × 40vp。** 图标按钮写 `.width(Theme.touchTarget).height(Theme.touchTarget)`，
   文字按钮用 `.padding()` 撑到 40vp 高，列表行用 `.constraintSize({ minHeight: Theme.rowHeight })`。

---

## 1. 颜色

**令牌键名一律照搬 DSH 的语义层**（`--dsw-alias-*` / `--dsw-specific-*`），别再自拟名字。
对着 `D:/app/harness/resources/app.asar` 里的 `dsh-client-ui-theme/src/styles/design-platform.css`
能一行对一行；颜色值按本工程 `scripts/check-contrast.cjs` 的结论走。

```ts
// 对
.backgroundColor(Theme.bgLayer1)
.fontColor(Theme.labelSecondary)
.borderColor(Theme.borderL2)

// 错 1：硬编码，浅色模式下必然崩
.backgroundColor('#12151D')

// 错 2：自拟键名（text / surface / accent / radiusSm 那套已经删了）
.fontColor(Theme.textDim)
```

| 用途 | 该用哪个字段 |
| --- | --- |
| 页面底 | `bgBase` |
| 卡片 / 顶栏 / 助理气泡 | `bgLayer1` |
| 次级块、工具气泡 | `bgLayer2` |
| 按下 / 选中 / 骨架条 | `bgLayer3` |
| 代码块底 | `markdownCodeBlock` |
| 行内代码 / 输入框底 | `markdownInlineCode` |
| 正文 | `labelPrimary` |
| 次要说明 | `labelSecondary` |
| 时间戳、脚注、路径 | `labelTertiary` |
| 强调色填充上的文字 | `labelOnColor` |
| 分割线 | `borderL2` |
| 描边 / 更重的边 | `borderL4` |
| 遮罩（轻 / 重） | `bgMask1` / `bgMask3` |
| 主色 | `brandPrimary` |
| 成对语义色 | `stateSuccessPrimary` + `stateSuccessTertiary`、`stateWarnPrimary` + `stateWarnTertiary`、`stateErrorPrimary` + `stateErrorTertiary` |
| 图标 | `menuIcon` |
| 抽屉底 / 用户气泡 | `Specific.sidebarFill` / `Specific.bubble` |

正文对比度 ≥ 4.5:1（`node scripts/check-contrast.cjs` 复算，26 令牌 × 103 对）。
`labelTertiary` 只能用于时间戳这类辅助信息，不要拿它写正文。

## 2. 尺寸与间距

只用 `Theme` 里的档位：`gapXs(4) gapSm(8) gap(12) gapLg(16) gutter(16)`、
`radiusSm(8) radiusMd(12) radiusLg(16) radiusXl(20) radiusPanel(28) radiusPill(999)`（对齐 `--dsw-radius-*`）、
`fontMicro(10) fontTiny(11) fontSmall(12) fontBody(14) fontTitle(15) fontLarge(17) fontH2(19)`（对齐 DSH 前端实测层级）、
`touchTarget(40) rowHeight(56) topBarHeight(56)`、动效 `motionFast(100) motionBase(200) motionSlow(300)`。
页面左右边距用 `Theme.gutter`，区块之间 `Theme.gap`/`gapLg`，不要出现 13、18 这种随手值。

## 3. 半模态：`bindSheet` 代替自绘遮罩

自绘遮罩（`Stack({alignContent: Alignment.Bottom})` + `#B3000000` 全屏 Column）要删掉，改成：

```ts
@State sheetOpen: boolean = false;

@Builder
actionsSheet() {
  Column() {
    Text('会话操作')
      .fontSize(Theme.fontTitle).fontColor(Theme.text)
      .width('100%')
      .padding({ top: Theme.gapLg, bottom: Theme.gapSm })
    this.actionRow('重命名', () => { this.sheetOpen = false; this.beginRename(); })
    this.actionRow('分叉', () => { this.sheetOpen = false; this.fork(); })
  }
  .width('100%')
  .padding({ left: Theme.gutter, right: Theme.gutter, bottom: Theme.gapLg })
}

// 挂在页面根容器（build 的最外层组件）上，不是挂在某个子节点上
build() {
  Column() { /* 页面内容 */ }
    .width('100%').height('100%')
    .backgroundColor(Theme.bg)
    .bindSheet($$this.sheetOpen, this.actionsSheet(), {
      height: SheetSize.FIT_CONTENT,   // 内容不多时用 FIT_CONTENT，长了用 MEDIUM/LARGE
      dragBar: true,                    // 顶部拖拽条，半模态规范要求
      showClose: false,
      backgroundColor: Theme.surface,
      onDisappear: () => { this.sheetOpen = false; }
    })
}

@Builder
actionRow(label: string, action: () => void) {
  Row() {
    Text(label).fontSize(Theme.fontBody).fontColor(Theme.text).layoutWeight(1)
  }
  .width('100%')
  .constraintSize({ minHeight: Theme.rowHeight })   // 热区 ≥ 56
  .alignItems(VerticalAlign.Center)
  .onClick(action)
  .stateStyles({ pressed: { .backgroundColor(Theme.surfaceHi) } })   // 按下反馈
}
```

要点：
- `$$this.sheetOpen` 是双向绑定，下滑关闭后变量会自动回到 false，但**同时**写 `onDisappear`
  更稳（有些版本只回调事件）。
- 有输入框的半模态要 `keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE`（或默认值），
  别让键盘盖住输入框。
- 一个页面可以有多个 `bindSheet` 吗？**不行**，一个组件只能有一个 `bindSheet`。
  多个弹层用一个 `@State sheetKind: string` 分发：在 builder 里 `if (kind === 'rename') ... else if ...`。
- 需要「从下往上顶到中间」的确认框，用 `SheetType.CENTER` + `SheetSize.FIT_CONTENT`。

## 4. 菜单：`bindMenu` / `bindContextMenu`

```ts
// 点一下出菜单（顶栏的 ⋮ / 更多）
Text('⋯')
  .width(Theme.touchTarget).height(Theme.touchTarget)
  .textAlign(TextAlign.Center)
  .fontSize(Theme.fontLarge).fontColor(Theme.textDim)
  .bindMenu(this.moreMenu())

@Builder
moreMenu() {
  Menu() {
    MenuItem({ content: '刷新' }).onClick(() => this.load())
    MenuItem({ content: '设置' }).onClick(() => this.openSettings())
  }
}

// 长按出菜单（列表项）
ListItem() { ... }
  .bindContextMenu(this.sessionMenu(), ResponseType.LongPress)
```
菜单项数量超过 5 个、或需要标题/说明时改用 `bindSheet`。

## 5. Tabs：不要再手搓分段控件

```ts
@State tabIndex: number = 0;

Tabs({ barPosition: BarPosition.Start, index: this.tabIndex }) {
  TabContent() { this.listBody() }.tabBar(new SubTabBarStyle('会话'))
  TabContent() { this.archivedBody() }.tabBar(new SubTabBarStyle('已归档'))
}
.barMode(BarMode.Fixed)
.barHeight(48)
.animationDuration(Theme.motionBase)
.onChange((i: number) => { this.tabIndex = i; })
```
`SubTabBarStyle` 就是鸿蒙原生的分段样式（自带指示器与动效），比自绘的圆角胶囊更「原生」。

## 6. 列表

```ts
List({ space: Theme.gapSm }) {
  ForEach(this.items, (item: Row) => {
    ListItem() { this.row(item) }
      .constraintSize({ minHeight: Theme.rowHeight })
      .swipeAction({ end: this.swipeDelete(item) })   // 侧滑删除用系统能力
  }, (item: Row) => item.id)
}
.divider({ strokeWidth: 0.5, color: Theme.divider, startMargin: Theme.gutter, endMargin: Theme.gutter })
.edgeEffect(EdgeEffect.Spring)      // 边缘回弹，鸿蒙手感
.scrollBar(BarState.Off)
```
长列表必须给 `ForEach` 的 key 生成器（第三个参数），否则复用时状态会串。

## 7. 动效

- 状态变化引起的布局/颜色变化，用 `animateTo` 包住赋值：
  ```ts
  animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => { this.expanded = !this.expanded; });
  ```
- 只改自己的属性、不涉及其它组件的，直接 `.animation({ duration: Theme.motionFast, curve: Curve.EaseOut })`。
- 按下反馈优先用 `.stateStyles({ pressed: { .opacity(0.6) } })` 或上面第 3 节的背景色，
  不要自己写 `onTouch` 改样式。
- 不要为了动效而延迟业务动作；离开页面时的动画不能阻塞数据刷新。

## 8. 系统栏与安全区

- App 跟随系统深浅色（`EntryAbility` 里不再钉死 `COLOR_MODE_DARK`），
  系统栏颜色由 `EntryAbility` 按 `Theme.bg` / `Theme.text` 统一设置，页面**不要**各自去改窗口。
- 页面内容默认就在安全区内（ArkUI 默认避让）。要让背景铺到状态栏/手势条下面，只在
  **背景层**上开 `expandSafeArea`，别在整个页面根容器上开：
  ```ts
  Stack() {
    Column().width('100%').height('100%').backgroundColor(Theme.bg)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    Column() { /* 真正的内容，保持默认避让 */ }
  }
  ```
- 底部固定条（输入框、工具条）要考虑手势条：外层留 `Theme.gapSm` 的底边距。

## 9. 文字

- 字号只用第 2 节的档位；正文 `fontBody(16)`，次要信息 `fontSmall(14)`，
  角标 `fontTiny(12)`（**不许再小**）。
- 长文本必须给 `maxLines` + `textOverflow`：
  ```ts
  Text(title).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
  ```
- 可滚动区域里的长文本用 `.lineHeight(Theme.fontBody * Theme.lineHeightBody)` 提升可读性。

## 10. 反馈与无障碍

- 图标按钮必须有 `accessibilityText`：
  ```ts
  Button({ type: ButtonType.Circle }) { Text('⋯') }.accessibilityText('更多操作')
  ```
- 破坏性操作（删除、解绑、吊销）必须二次确认，用系统弹窗：
  ```ts
  this.getUIContext().showAlertDialog({
    title: '删除会话',
    message: '删除后不可恢复，确定吗？',
    primaryButton: { value: '取消', action: () => {} },
    secondaryButton: { value: '删除', fontColor: Theme.danger, action: () => this.remove() }
  });
  ```
- 空态要有「一句话说明 + 一个下一步动作」，不要只放一个「暂无数据」。
- 加载中不要只转圈：超过 300ms 的等待要有文字说明在等什么。

## 11. 自查清单（改完逐条过）

- [ ] 文件里 `grep '#[0-9A-Fa-f]\{6\}'` 没有新增硬编码颜色
- [ ] `grep 'alignContent: Alignment.Bottom'` 没有新增自绘弹层
- [ ] 新增/改动的可点区域都有 ≥ 40vp 热区，图标按钮有 `accessibilityText`
- [ ] 字号只用了 `Theme.font*`，没有 11fp 这类超出阶梯的值
- [ ] 列表项 `minHeight` ≥ `Theme.rowHeight`，长文本有 `maxLines` + `textOverflow`
- [ ] 状态切换有动效（`animateTo` / `.animation` / `stateStyles`）
- [ ] 浅色模式下文字与背景对比度够（不要在浅底上用 `textFaint` 写正文）
- [ ] 破坏性操作有二次确认

## 12. 官方依据与数值（别自己编）

完整的官方条文、抓取来源、数值表与「本工程不符合项」清单在 [`harmony-design-checklist.md`](harmony-design-checklist.md)，
本文件只记落地写法和本仓库口径。几条容易被说错的：

- 官方通用设计原则是 **差异性 / 一致性 / 灵活性 / 兼容性**（OpenHarmony《应用 UX 设计》app-ux-design.md），
  不是「一致 / 高效 / 清晰 / 安全」；后者是华为官网总览页的口径，别混着引用。
- 基础网格 **8vp**，小控件 4vp；官方把 `<16vp` 的间距列为「过于拥挤」。本仓库 `Theme.gap = 12` 是明确的
  「4 的倍数例外」，只用于卡片内部元素间距，页面边距一律 `Theme.gutter`(16)。
- 动效分档 **150 / 200 / 300 / 350ms**：展开收起 150、列表增删 200、弹层出现 300、页面转场 350。
  标准曲线是 `cubic-bezier(0.40, 0, 0.20, 1)`＝ArkUI 的 `Curve.FastOutSlowIn`；减速曲线
  `cubic-bezier(0, 0, 0.40, 1)`；弹性用 `curves.springMotion(0.555, 0.53)`。
  本仓库 `Theme.motionFast/Base/Slow = 150/250/350` 是近似档位，别声称是官方阶梯。
- 图标 **24vp**（绘制区 22vp、描边 1.5vp、外圆角 4vp）；用 `SymbolGlyph` + `sys.symbol.*` 或 24vp 图标资源，
  不要用 `Text('←')`/`Text('✕')` 这类 Unicode 字形（换字体会走形、也无法给无障碍文本）。
- 弹窗内容区上下留 24vp，竖屏最大高度 **0.8 ×（屏高 − 状态栏 − 导航栏）**，横屏 0.9；这就是
  `bindSheet` 里 `SheetSize.LARGE` 之外不要自己写死高度的原因。
- 底部页签 2~5 个、标题栏右侧图标 0~3 个；本工程是一级 `Navigation` 单栈、没有一级 Tab，
  所以只在页内用 `Tabs` + `SubTabBarStyle` 做分段。
- 系统色 `#007DFF`（强调）/ `#FA2A2D`（警告）/ `#FF7500`（强调橙）。
- 有争议的「惯例值」（最小热区 40vp、正文字号、卡片圆角、对比度 4.5:1）官方 Markdown 正文没有给数，
  一律按惯例执行并在文档里标注「惯例」，不要冒充规范。

## 13. 图标、字号、标题栏（第二批硬规则）

### 13.1 图标一律用系统符号

```ts
import { Icons } from '../common/Icons';
SymbolGlyph(Icons.back)
  .fontSize(Theme.iconSize)          // 24vp；内联小图标用 Theme.iconSizeSm(20)
  .fontColor([Theme.text])           // 注意是数组
  .width(Theme.touchTarget)          // 可点击的一定要撑到 40vp 热区
  .height(Theme.touchTarget)
  .accessibilityText('返回')
  .stateStyles({ pressed: { .opacity(0.6) } })
```

- **禁止** `Text('←')`、`Text('✕')`、`Text('☰')`、`Text('🔍')`、`Text('＋')`、`Text('⟳')`、`Text('⋯')`、
  `Text('✓')`、`Text('▾')`、`Text('›')`、`Text('‹')`、`Text('⬆')`、`Text('⚠')`、`Text('📁')`… 这些都属于图标。
- 名字只能取自 `common/Icons.ets`；那份表里的名字都在 SDK 符号表（`ets-loader/sysResource.js` 的
  `symbol` 段，4042 个）里核对过。**写错名字编译能过、运行时是空白**，所以不要自己新造 `sys.symbol.*`。
- 映射速查：返回 `Icons.back`／关闭 `Icons.close`／新增 `Icons.add`／刷新 `Icons.refresh`／
  更多 `Icons.more`／设置 `Icons.settings`／搜索 `Icons.search`／菜单 `Icons.menu`／勾选 `Icons.check`／
  展开 `Icons.chevronDown`／进入 `Icons.chevronRight`／上传 `Icons.upload`／发送 `Icons.send`／
  运行 `Icons.bolt`／停止 `Icons.stop`／删除 `Icons.trash`／文件夹 `Icons.folder`／文件 `Icons.file`／
  分叉 `Icons.fork`／子代理 `Icons.person`／定时 `Icons.clock`／置顶 `Icons.pin`／归档 `Icons.archive`／
  警告 `Icons.warning`／权限 `Icons.lock`／只读 `Icons.eye`／编辑 `Icons.edit`／撤销 `Icons.undo`。
- **状态点、色块、进度条这类不是图标**：用 `Circle()` / `Row()` 形状 + `backgroundColor` 画，
  不要用 `Text('●')`、`Text('◇')`、`Text('▨')`、`Text('▍')`。
- 纯文本分隔符（`·`、`—`、`/`）可以保留为 `Text`，但字号要用令牌。

### 13.2 字号只用令牌，且不放大

`Theme.fontTiny 12` / `fontSmall 13` / `fontBody 14` / `fontTitle 16` / `fontLarge 18` / `fontH2 20`。

- **禁止** `.fontSize(18)`、`.fontSize(22)`、`.fontSize(28)` 这类写死的数字——一律换成最接近的令牌。
- 这一批比全局早先的 12/14/16/18/20/24 又小了一档：列表/聊天/日志类应用信息密度高，字号大等于一屏看不完。
- 行高：正文用 `Theme.lineHeightBody`(1.5) 乘字号；紧凑单行不要设行高。
- 权重：一级标题 `FontWeight.Medium`，强调数字 `FontWeight.Bold`，正文默认。不要用 `FontWeight.Bolder` 叠加大字号。

### 13.3 标题栏（页面自绘，但规格对齐系统）

本工程 12 个页面都在 `NavDestination` 里自绘标题栏（`hideTitleBar(true)`），原因是栏里要放宿主名、
连接状态点和 2~3 个页内动作，系统 `.title()` 放不下。自绘就要按系统规格来：

- 高度恒为 `Theme.topBarHeight`(56)，左右内边距 `Theme.gutter`(16)，垂直居中。
- 返回按钮：`Icons.back`，24vp 图标 + 40vp 热区 + `accessibilityText('返回')`；**不要再出现 `‹` / `←` 两种写法**。
- 标题：`Theme.fontTitle`(16) + `FontWeight.Medium`，`maxLines(1)` + `textOverflow({overflow: TextOverflow.Ellipsis})`。
- 右侧图标最多 3 个，顺序固定「搜索/刷新 → 更多操作 → 页面专属」；纯图标按钮必须有 `accessibilityText`。
- 需要和内容区分时用 0.5vp 的 `Theme.divider` 下边线；不要用阴影。
- 返回逻辑统一 `this.nav.pop()`（或页面原有的返回方法），不要新写。

### 13.4 背景层要盖到系统栏下面

页面根容器的背景层加：

```ts
.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
```

只加在**背景/滚动容器**上，标题栏和底部输入条自己留安全区内边距（`Theme.gutter` 已经够）。

### 13.5 列表与行

- 主列表行 `constraintSize({ minHeight: Theme.rowHeight })`(56)；密集列表（变更文件、模型行）最小 48vp。
- `List()` 加 `.edgeEffect(EdgeEffect.Spring)`，`ForEach` 必须有第三个参数 key。
- 相邻行之间用 `Divider().color(Theme.divider).strokeWidth(0.5).margin({left: Theme.gutter})`；不要给每行画边框。

### 13.6 禁止改动的部分

改图标/字号/标题栏时**不要**顺手改：业务逻辑、API 调用、`@State` 名字与语义、`bindSheet` 的结构与
`sheetKind` 分发、权限判断、错误文案分支。这些已经在上一轮验证过，动了要重新做一遍活体联调。

---

## 14. 第二轮落地结果（2025-12-01，可复算）

执行完 §13 之后，工程当前的状态（命令都在仓库根跑）：

```bash
grep -rnoE "'#[0-9A-Fa-f]{6}'" entry/src/main/ets --include=*.ets | wc -l         # 0
grep -rn 'alignContent: Alignment.Bottom' entry/src/main/ets --include=*.ets | wc -l  # 0
grep -rnE '\.fontSize\([0-9]' entry/src/main/ets --include=*.ets | wc -l          # 0
grep -rn 'SymbolGlyph' entry/src/main/ets --include=*.ets | wc -l                  # 60
grep -rc 'expandSafeArea' entry/src/main/ets/pages --include=*.ets | grep -c ':1$' # 11
node scripts/check-contrast.cjs                                                    # 54 对全部 ≥ 4.5:1
```

踩过的两个坑，写在这里免得下一轮再犯：

1. **`expandSafeArea` 不要加在内容根上。** 加在内容根，沉浸式布局下标题栏会钻到状态栏底下。
   正确写法是 §13.4 的「`Stack` + 背景层」：背景层负责铺满，内容保持默认避让。
   （判断方法：如果 `build()` 的第一个子节点是 `this.topBar()`，那它就不是背景层。）
2. **`Circle()` 用 `.fill()`，不是 `.backgroundColor()`。** `Circle` 是形状组件，`backgroundColor` 填的是外接矩形。

还有一条与 UI 无关但每次改文件都会踩的：`README.md` 与 `pages/GitPage.ets` 是 **CRLF**，
用 Python 文本模式 `open(p).read()` 会把整个文件归一成 LF，diff 会从几十行爆成「全文件重写」。
脚本改文件一律 `open(p, 'rb')` 读写。
