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

```ts
// 对
.backgroundColor(Theme.surface)
.fontColor(Theme.textDim)
.borderColor(Theme.stroke)

// 错：硬编码，浅色模式下必然崩
.backgroundColor('#12151D')
```

层次用法（从下往上）：`bg`（页面底）→ `surface`（卡片/顶栏）→ `surfaceAlt`（次级块）
→ `surfaceHi`（按下/选中态）→ `surfaceSunken`（代码块、输入框底）。
语义色成对使用：`danger` 配 `dangerDim`（浅底红字 chip）、`warn` 配 `warnDim`、`success` 配 `successDim`。
正文对比度按规范 ≥ 4.5:1，浅色下不要用 `textFaint` 写正文（只用于时间戳这类辅助信息）。

## 2. 尺寸与间距

只用 `Theme` 里的档位：`gapXs(4) gapSm(8) gap(12) gapLg(16) gutter(16)`、
`radiusXs(8) radiusSm(12) radius(16) radiusLg(24) radiusPill(999)`、
`fontTiny(12) fontSmall(14) fontBody(16) fontTitle(18) fontLarge(20) fontH2(24)`、
`touchTarget(40) rowHeight(56) topBarHeight(56)`。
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
