# HarmonyOS Design 合规清单（dsh_remote 专用）

**用途**：把「符合鸿蒙 UI 设计理念」从形容词变成可判定、可验证、带数值的条目。每条规则要么给官方原文数值，要么明确标注「官方未给数值 / 业界惯例」，不允许把惯例写成规范。适用于本工程 `G:\DevEcoStudioProjects\dsh_remote`（HarmonyOS NEXT / ArkTS，targetSdkVersion 26.0.0，compatibleSdkVersion 6.1.1(24)）的评审、改造与回归。

**来源与可信度说明**

- **【官方原文】**：华为 OpenHarmony 官方文档仓库 `openharmony/docs`（HarmonyOS 的开源同源实现，设计与 ArkUI 章节与华为文档站内容一致），可抓到 Markdown 正文。
- **【官方页面·正文抓取受限】**：`developer.huawei.com` 文档站为 JS 渲染，`web_fetch` 只能取到「文档中心」外壳，**无法核对正文**，仅登记 URL 作为入口，不作为数值依据。
- **【二手/惯例】**：官方 Markdown 正文没有给出确定数值、只有配图或指向 `.xlsm` 的情况。此类条目一律写成「官方未给数值，业界惯例：X」，只可作为工程内部约定，不得声称是鸿蒙规范。
- 本清单默认「官方页面 URL = GitHub 镜像 URL + 同名文件」，两个域名内容一致。

官方来源（每个 URL 一行）：

1. https://developer.huawei.com/consumer/cn/doc/doccenter-ux-design/general_overview-0000001929599380 【官方页面·正文抓取受限】
2. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/app-ux-design.md 【官方原文】
3. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/design-checklist.md 【官方原文】
4. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/visual-basis.md 【官方原文】
5. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/visual-colors.md 【官方原文】
6. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/visual-fonts.md 【官方原文】
7. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/visual-icons.md 【官方原文】
8. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/visual-app-icons.md 【官方原文】
9. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/grid-system.md 【官方原文】
10. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/responsive-layout.md 【官方原文】
11. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/adaptive-layout.md 【官方原文】
12. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/animation-attributes.md 【官方原文】
13. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/animation-design-principles.md 【官方原文】
14. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/gesture-animation.md 【官方原文】
15. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/transition-animation.md 【官方原文】
16. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/app-page-structure-design.md 【官方原文】
17. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/multimodal-title-bar.md 【官方原文】
18. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/multimodal-bottom-tab.md 【官方原文】
19. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/multimodal-button.md 【官方原文】
20. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/multimodal-search-box.md 【官方原文】
21. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/multimodal-slidable-panel.md 【官方原文】
22. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/multimodal-dialog.md 【官方原文】
23. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/multimodal-component-overview.md 【官方原文】
24. https://github.com/openharmony/docs/blob/master/zh-cn/design/ux-design/design-resources.md 【官方原文，指向《OpenHarmony系统资源分层设计表V1.0.xlsm》】
25. https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkui/arkui-ts/ts-universal-attributes-sheet-transition.md 【官方原文·bindSheet】
26. https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkui/arkui-ts/ts-universal-attributes-expand-safe-area.md 【官方原文·expandSafeArea】
27. https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/quick-start/resource-categories-and-access.md 【官方原文·sys.* 系统资源】
28. https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkui/arkui-ts/ts-container-tabs.md 【官方原文·Tabs 默认值】
29. https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/ui/arkts-navigation-introduction.md 【官方原文·Navigation 与共享元素】
30. https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-ability-kit/js-apis-app-ability-configurationConstant.md 【官方原文·COLOR_MODE_NOT_SET = -1】

## 1. 设计原则（判断标准）

官方《应用UX设计原则》（`app-ux-design.md`）给的是 **四条**，不是「一致/高效/清晰/安全」四字诀——后者在本工程 `Theme.ets` 注释里被当作鸿蒙原则引用，属于**错误引用**。

| 官方原则 | 什么样算符合（可判定） |
| --- | --- |
| **差异性** | 针对设备特性做过设计：至少说明目标设备（手机默认设备）、交互方式（触控为主）、使用距离（默认设备 30cm）。未做差异说明时，默认设备单一形态可判「符合」。 |
| **一致性** | 跨页面同类控件外观/交互一致：按钮、列表项、标题栏、弹层在同一 App 内只有一种做法；同一动作在不同页面不出现两种视觉。 |
| **灵活性** | 横竖屏切换、分屏、窗口尺寸变化后不出现不合理空白/模糊/变形/截断。硬指标：空白 > 50%、行宽 > 30 字即为不通过（`responsive-layout.md`）。 |
| **兼容性** | 差异大的设备上支持不同输入方式并调整功能架构。仅手机时，简化为：触摸 + 键盘 + 鼠标（折叠屏/平板）至少不崩、可操作。 |

官方《设计自检表》（`design-checklist.md`）是**必选/推荐两档**，可直接当验收标准：

- **必须·单位**：界面布局单位全部用 **vp**；只有「严格控制元素尺寸」的场景才用 px。
- **必须·字体**：字号单位用 **fp**，且必须响应系统大字体模式；系统调大字体后布局**不得错乱**。
- **必须·拉通设计**：不同尺寸/分辨率下无错位/不截断/不变形；空白不超过 50%；**间距小于 16vp 视为过于拥挤**；无大图大字体。
- **必须·栅格**：栅格布局只能占 N 列及 N 列内部的 Gutter，**不含 N 列两侧的 Gutter**；按容器对齐栅格而非子元素；**禁止标了栅格却不用栅格布局**。
- **推荐·架构**：各设备导航结构保持一致（本工程为单栈 `Navigation`，天然一致）。
- **推荐·自适应**：标注自适应能力（拉伸、均分、占比、缩放、延伸、隐藏、折行）。
- **推荐·交互归一**：使用系统控件；全输入方式可用。
- **推荐·色彩**：色彩赋值使用分层参数（系统资源），推荐支持深色模式，切换时无识别性问题。
- **推荐·多态控件**：控件六态完整——正常态、不可用态、点击态、获焦态、激活态、悬停态（`multimodal-component-overview.md`）。

**动效原则**（`animation-design-principles.md`）六条：自然流畅 / 简洁高效 / **快速响应** / 运动一致 / 隐藏等待 / 凸显品牌。其中「快速响应」是硬指标：**长距离 ≤ 350ms，短距离 ≤ 250ms，较短动画 ≤ 150ms**。

**交互距离**（`human-machine-interaction-basis.md`）：智能穿戴 15cm、默认设备 30cm、桌面 60cm、大屏 260cm——决定元素尺寸与信息密度。

## 2. 数值令牌表

单位说明：vp = 虚拟像素（density = dpi/160，dpi160 时 1vp = 1px）；fp = 字体像素（1fp = 1vp × 用户字体缩放系数，默认 1fp = 1vp）。

| 项目 | 推荐值 | 适用场景 | 来源 |
| --- | --- | --- | --- |
| 基础网格单位 | **8vp**；更小控件（图标）可对齐 **4vp** | 全界面尺寸、位置、对齐 | 官方 `visual-basis.md` |
| 页面左右边距（栅格 Margin） | **32vp**（4 列栅格）或 **40vp**（8 列栅格）；小屏可退 16vp（惯例） | 页面级内容区 | 官方 `grid-system.md` |
| 栏间距（栅格 Gutter） | **16vp** 或 **24vp**；相邻元素间距 **< 16vp 判为过于拥挤** | 卡片间、列表项间、区块间 | 官方 `grid-system.md`、`design-checklist.md` |
| 间距取值约束 | 一般推荐 **4 或 8 的倍数** | 所有 margin/padding/gap | 官方 `grid-system.md` |
| 弹出框内容区上下留白 | **24vp**；内容为列表类时不留 | 弹窗内容区 | 官方 `multimodal-dialog.md` |
| 弹出框最大高度 | 竖屏 **0.8 ×（屏高 − 状态栏 − 导航栏）**；横屏 **0.9 ×（屏高 − 状态栏）** | 弹窗 | 官方 `multimodal-dialog.md` |
| 列表项最小高度 | 官方未给数值，业界惯例：单行 **48vp**、双行 **56~64vp**、三行 **72~88vp**（本工程 `rowHeight = 56`） | 会话列表、文件列表、设置项 | 惯例（本工程 token） |
| 标题栏高度 | 官方未给数值，业界惯例：**56vp**（Tabs 纵向页签默认值亦为 56vp） | 页面标题栏 | 惯例 + 官方 `ts-container-tabs.md` |
| **最小触控热区** | 官方 Markdown 未给数值，业界惯例：**≥ 40vp × 40vp**；热区可大于视觉尺寸 | 所有可点击元素（图标按钮、关闭按钮、列表项） | 惯例（二手，本工程 `touchTarget = 40`） |
| 正文字号 | 官方未给数值（在《分层设计表 xlsm》），业界惯例：**16fp** | 聊天正文、表单正文 | 惯例（本工程 `fontBody = 16`） |
| 标题字号 | 官方未给数值，业界惯例：页面标题 **20~24fp**、区块标题 **18fp** | 标题栏、分组标题 | 惯例（本工程 18/20/24） |
| 次要文字字号 | 官方未给数值，业界惯例：**12~14fp**；弹出框按钮文本**最小 9fp**，弹窗标题**最小 15fp** | 说明文字、时间戳、徽标 | 惯例 + 官方 `multimodal-dialog.md` |
| 系统图标尺寸 | **24vp**（中央 22vp 为绘制区，四边各留 1vp） | 界面内所有图标 | 官方 `visual-icons.md` |
| 图标绘制细节 | 描边粗细 **1.5vp**；外圆角 **4vp**、内圆角 **2.5vp**；断口宽度 **1vp**；形状基准 正方形 20vp / 圆形直径 22vp / 横矩形 22×18vp / 竖矩形 18×22vp | 自绘 SVG 图标 | 官方 `visual-icons.md` |
| 应用图标尺寸 | 设置界面 **40vp × 40vp**（120px）；通知界面 **16vp × 16vp**（48px）；图形间隙 1vp、拐角 3.5vp 内圆角 | 应用图标、通知图标 | 官方 `visual-app-icons.md` |
| 卡片圆角 | 官方未给数值（圆角是分层参数，数值在 xlsm），业界惯例：大卡片 **16vp**、小卡片 **12vp** | 消息气泡、卡片、面板 | 惯例（本工程 16/12/8/24） |
| 按钮圆角 | 官方未给数值，系统资源 ID 为 `sys.float.ohos_id_corner_radius_button`；胶囊按钮取 **height/2** | 按钮 | 官方 `resource-categories-and-access.md`（资源 ID）+ 惯例（数值） |
| 弹窗/半模态圆角 | 官方未给数值；`bindSheet` 提供 `radius`（API 15+），全屏模态样式下**不支持圆角** | 半模态、弹窗 | 官方 `ts-universal-attributes-sheet-transition.md` |
| 动效·简单动画（仅颜色） | **100ms** | 颜色/透明度变化 | 官方 `animation-attributes.md` |
| 动效·小范围运动 | **150ms** | 开关、图标 | 官方 `animation-attributes.md` |
| 动效·局部范围 | **200ms** | 删除一条列表项 | 官方 `animation-attributes.md` |
| 动效·复杂动画（旋转） | **300ms** | 旋转、加载 | 官方 `animation-attributes.md` |
| 动效·全屏范围 | **350ms** | 打开一张图片、全屏转场 | 官方 `animation-attributes.md` |
| 动效·响应上限 | 长距离 **≤ 350ms**、短距离 **≤ 250ms**、较短动画 **≤ 150ms** | 全部动效 | 官方 `animation-design-principles.md` |
| 点击反馈时序 | 按下—抬起平均 **100~130ms**，**按下那一刻**就要响应反馈 | 所有点击态 | 官方 `gesture-animation.md` |
| 动效·标准曲线 | `cubic-bezier(0.40, 0.00, 0.20, 1.00)` | 图片缩放、Tab 切换、开关 | 官方 `animation-attributes.md` |
| 动效·减速曲线 | `cubic-bezier(0.00, 0.00, 0.40, 1.00)` | 弹框出现 | 官方 `animation-attributes.md` |
| 动效·弹性曲线 | `interpolatingSpring(Stiffness:128, Damping:12, Mass:1, Velocity:0)` ≡ `springMotion(Response:0.555, DampingFraction:0.53)` | 跟手运动、列表滚动、上滑退出 | 官方 `animation-attributes.md` |
| 帧率 | **60fps**（1 帧 = **16.67ms**） | 动效 | 官方 `animation-attributes.md` |
| 深浅色对比度 | 官方 Markdown 未给数值，业界惯例（WCAG 2.1 AA）：正文 **≥ 4.5:1**、大字（≥18fp 或 14fp 粗体）**≥ 3:1** | 深浅两套主题全文本 | 惯例（二手） |
| 不透明度写法 | `#AARRGGBB`；`#7F` = 50%；`#FFFF0000` 与 `#FF0000` 都是完全不透明 | 遮罩、禁用态 | 官方 `design-resources.md` |
| 系统主色调 | 高亮色 **#007DFF**（`ohos_id_color_emphasize`）、反色 **#006CDE**、警告 **#FA2A2D**、警示 **#FF7500**、通讯 **#E84826** / **#00CB87** | 全局配色 | 官方 `visual-basis.md` |
| 深浅色两套 | 必须支持，切换时无识别性问题；高亮色 `ohos_id_color_activated` 在不同模式取不同值 | 全局 | 官方 `visual-colors.md`、`design-checklist.md` |
| 底部页签数量 | **2~5 个**，图标 + 文本，仅一级界面 | 一级导航 | 官方 `multimodal-bottom-tab.md` |
| 标题栏功能图标 | 右侧 **0~3 个**；非一级界面左侧**必须有返回按钮** | 标题栏 | 官方 `multimodal-title-bar.md` |
| 按钮文案 | 居中、不换行；中文 **2~4 个字** | 按钮 | 官方 `multimodal-button.md` |
| 响应式触发阈值 | 空白 > **50%** 或每行 > **30 字** → 缩进布局；宽高比变化 > **200%** → 挪移布局；内容放大 > **150%** → 重复布局；单内容放大不超过屏幕 **50%** | 平板/折叠屏/横竖屏 | 官方 `responsive-layout.md`、`adaptive-layout.md` |

## 3. ArkUI 落地写法

可直接抄。所有示例均按本工程 `entry/src/main/ets/` 的既有风格（Stage 模型、`Theme` 令牌类）。

**3.1 用系统资源色，而不是硬编码色值（`resource-categories-and-access.md` 官方示例）**

```ts
Text('强调文字')
  .fontColor($r('sys.color.ohos_id_color_emphasize'))
  .fontSize($r('sys.float.ohos_id_text_size_headline1'))
  .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
  .backgroundColor($r('sys.color.ohos_id_color_palette_aux1'))
  .border({ radius: $r('sys.float.ohos_id_corner_radius_button'), width: 2 })
  .padding({
    top: $r('sys.float.ohos_id_elements_margin_horizontal_m'),
    bottom: $r('sys.float.ohos_id_elements_margin_horizontal_l')
  })
```

**3.2 深浅色两套资源（本工程已有：`resources/base/element/color.json` 与 `resources/dark/element/color.json`）**

```ts
// 页面里只写资源引用，不写「是不是深色」的分支
Row().backgroundColor($r('app.color.dsh_surface'))
Text('正文').fontColor($r('app.color.dsh_text'))
// 两个 color.json 的 key 必须一一对应，缺一个就会在深色下回落到浅色值
```

**3.3 跟随系统深浅色（不要钉死深色）**

```ts
import { ConfigurationConstant } from '@kit.AbilityKit';
// 跟系统：COLOR_MODE_NOT_SET（= -1，表示未设置颜色模式）
ctx.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
```

**3.4 字体用 fp：`fontSize` 传 number 即 fp，传字符串才是 vp**

```ts
Text('正文').fontSize(16)            // ✅ 16fp，跟随系统大字体
Text('正文').fontSize('16vp')        // ❌ 不跟随字体缩放，系统大字体下不会变大
Row() { /* ... */ }.constraintSize({ minHeight: 56 })  // ✅ 高度用弹性/最小高度，别写死，避免大字体截断
```

**3.5 最小触控热区 ≥ 40vp（视觉可以是 24vp 图标）**

```ts
Text('✕')
  .fontSize(Theme.fontBody)
  .width(40).height(40)                      // 视觉热区直接给足
  .textAlign(TextAlign.Center)
  .onClick(() => this.onClose())
// 或保持视觉小巧，用 responseRegion 扩大命中区：
// .responseRegion({ x: -8, y: -8, width: '150%', height: '150%' })
```

**3.6 底部弹层用 `bindSheet`，不要自绘遮罩（替代 `SCRIM + Stack`）**

```ts
@State showSheet: boolean = false;

Button('选择宿主').onClick(() => { this.showSheet = true; })

@Builder
sheetBody() {
  Column() { /* 内容 */ }.width('100%')
}

// 绑定在同一个组件上；$$ 是双向绑定，用户下滑关闭会同步回 this.showSheet
SomeComponent()
  .bindSheet($$this.showSheet, this.sheetBody(), {
    height: SheetSize.MEDIUM,                                   // 或 detents: [MEDIUM, LARGE, 400]
    detents: [SheetSize.MEDIUM, SheetSize.LARGE, 400],           // API 11+，1~3 个挡位
    dragBar: true,                                               // 默认 true，多挡位才有意义
    showClose: true,                                             // 默认 true
    blurStyle: BlurStyle.Thick,                                  // 默认无模糊背景
    preferType: SheetType.CENTER,                                // 大屏居中
    onWillDismiss: (dismissSheetAction: DismissSheetAction) => { dismissSheetAction.dismiss(); }
  })
```

**3.7 全屏模态用 `bindContentCover`（无挡位、无圆角），别自绘全屏遮罩**

```ts
SomeComponent()
  .bindContentCover($$this.showFull, this.fullBody(), {
    modalTransition: ModalTransition.DEFAULT,   // API 20+，系统转场
    onWillDismiss: () => {}
  })
```

**3.8 安全区/沉浸式：`expandSafeArea`**

```ts
// 背景延伸到状态栏/导航栏；注意组件自身不要写死宽高，否则扩展不生效
Column() {
  // 背景层
}
.width('100%').height('100%')
.backgroundImage($r('app.media.background'))
.backgroundImageSize(ImageSize.Cover)
.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
// 键盘不避让（聊天输入框场景）：
// .expandSafeArea([SafeAreaType.KEYBOARD], [SafeAreaEdge.BOTTOM])
```

**3.9 标题栏交给 `Navigation`，不要自绘 `Row` + 自定义高度**

```ts
Navigation(this.stack) {
  // 首页内容
}
.mode(NavigationMode.Stack)
.navDestination(this.pageMap)

@Builder
pageMap(name: string) {
  NavDestination() {
    // 子页面内容
  }
  .title('会话')                      // 系统标题栏；非一级页面自动带返回按钮
  .titleMode(NavigationTitleMode.Mini)
  .hideTitleBar(false)               // 除沉浸式页面外，常规界面都要保留标题栏
}
```

**3.10 底部页签用 `Tabs` + `TabContent`（若将来引入一级 Tab）**

```ts
Tabs({ barPosition: BarPosition.End, controller: this.tabsController }) {
  TabContent() { /* 首页 */ }.tabBar(new BottomTabBarStyle($r('sys.symbol.house'), '首页'))
  TabContent() { /* 设置 */ }.tabBar(new BottomTabBarStyle($r('sys.symbol.gearshape'), '设置'))
}
.barMode(BarMode.Fixed)              // 2~5 个页签
.scrollable(false)                   // 底部页签通常不滑动切换
```

**3.11 列表：最小项高 + 分割线 + 弹性边缘（`edgeEffect` 用弹性曲线）**

```ts
List({ space: 8, scroller: this.scroller }) {
  ForEach(this.items, (item: Item) => {
    ListItem() { /* ... */ }.height(Theme.rowHeight)   // 列表项 ≥ 48~56vp
  }, (item: Item) => item.id)
}
.divider({ strokeWidth: 1, color: $r('app.color.dsh_divider'), startMargin: Theme.gutter, endMargin: Theme.gutter })
.edgeEffect(EdgeEffect.Spring)       // 官方弹性曲线场景：列表滚动
.scrollBar(BarState.Off)
```

**3.12 搜索用 `Search` 组件（需要突出搜索才用，否则用搜索图标）**

```ts
Search({ value: this.keyword, placeholder: '搜索会话' })
  .height(40)
  .searchIcon({ size: 16, color: $r('app.color.dsh_icon') })
  .searchButton('搜索')
  .onChange((v: string) => { this.keyword = v; })
  .onSubmit((v: string) => { this.runSearch(v); })
```

**3.13 动效：默认给进出场，时长/曲线用官方值**

```ts
import { curves } from '@kit.ArkUI';

// 标准曲线 + 150ms（小范围运动）
animateTo({ duration: 150, curve: Curve.FastOutSlowIn }, () => {
  this.expanded = !this.expanded;
});

// 弹性曲线（跟手/滚动/上滑退出）
animateTo({ curve: curves.springMotion(0.555, 0.53) }, () => { this.offsetY = 0; });

// 列表增删：200ms；全屏转场：350ms；弹框出现：减速曲线 300ms
animateTo({ duration: 200, curve: curves.cubicBezierCurve(0.40, 0.00, 0.20, 1.00) }, () => { this.msgs.push(m); });
```

**3.14 共享元素（一镜到底）：`geometryTransition`（Navigation 下可用）**

```ts
// 列表侧
Image($r('app.media.cover')).geometryTransition('card-cover')
// 详情侧（NavDestination 内同名 id，Navigation 支持 NavDestination 之间共享）
Image($r('app.media.cover')).geometryTransition('card-cover', { follow: true })
```

**3.15 弹窗与轻提示用系统组件**

```ts
// 确认类：AlertDialog
AlertDialog.show({ title: '删除会话', message: '删除后不可恢复', primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '删除', fontColor: $r('app.color.dsh_danger'), action: () => this.remove() } });

// 轻提示：promptAction.showToast（时长建议统一为一个 token）
promptAction.showToast({ message: '已复制', duration: 2000 });
```

**3.16 控件状态：六态至少补齐点击态/悬停态/获焦态**

```ts
Button('发送')
  .stateStyles({
    normal: { .backgroundColor($r('app.color.dsh_accent')) },
    pressed: { .backgroundColor($r('app.color.dsh_accent_dim')) },
    disabled: { .opacity(0.4) }
  })
  .hoverEffect(HoverEffect.Highlight)   // 鼠标/触控板悬停态
  .focusable(true)                      // 键盘走焦态
```

**3.17 无障碍标注**

```ts
Image($r('app.media.icon')).accessibilityText('会话列表').accessibilityLevel('yes')
Row() { /* 图标+文字组合 */ }.accessibilityGroup(true).accessibilityText('首页，3 条未读')
```

**3.18 图标统一走系统符号/自有资源，尺寸 24vp**

```ts
SymbolGlyph($r('sys.symbol.house')).fontSize(24).fontColor([$r('app.color.dsh_icon')])
// 自有图标：Image 限死 24vp，按 visual-icons.md 的绘制区规范出图
Image($r('app.media.ic_refresh')).width(24).height(24)
```

## 4. 常见「不符合」清单

| # | 错在哪 | 应该怎么做 |
| --- | --- | --- |
| 1 | 自绘全屏半透明遮罩弹层（`SCRIM = '#B3000000'` + `Stack` 底部对齐） | 用 `bindSheet` / `bindContentCover` / `bindPopup`，让系统给遮罩、模糊、进出场与下滑关闭 |
| 2 | 自绘弹层没有任何进出场动画 | `bindSheet` 自带转场；自绘的用 `animateTo` 按 150/200/300/350ms + 官方曲线 |
| 3 | 图标按钮热区 < 40vp（如 `Text('✕').padding(6)` 约 30vp） | `.width(40).height(40)` 或 `responseRegion`，视觉可仍为 24vp |
| 4 | 硬编码 `#RRGGBB` / 纯黑 `#000000` 背景 | 全部改为 `$r('app.color.xxx')`，并在 `base` 与 `dark` 两份 `color.json` 中成对定义 |
| 5 | 启动即 `setColorMode(COLOR_MODE_DARK)` 钉死深色 | 默认 `COLOR_MODE_NOT_SET` 跟随系统，用户偏好另存并在设置里可覆盖 |
| 6 | 字号写 `fontSize('16vp')` 或 px，系统大字体不生效 | `fontSize(16)`（number = fp）；高度用 `constraintSize`/弹性布局，别写死高度 |
| 7 | 间距/圆角不在 8vp 网格上（如 gap = 12、radius = 10） | 统一取 4 或 8 的倍数；非 8 倍数只能是 4 的倍数的小控件场景 |
| 8 | 全应用零过渡动画 | 列表增删 200ms、展开收起 150ms、弹层出现 300ms、全屏转场 350ms |
| 9 | 用 `Text('←')` `Text('✕')` `Text('⋯')` 等 Unicode 字形当图标 | 用 `SymbolGlyph` + `sys.symbol.*`，或按 24vp 规范的图片资源；字形图标在不同字体下会变样 |
| 10 | 自绘标题栏（自定义 `Row` + 固定高度常量），非一级页面自己画返回箭头 | 用 `Navigation` / `NavDestination` 的 `.title()`，系统提供返回按钮与沉浸式适配 |
| 11 | 完全不做安全区处理（无 `expandSafeArea`） | 背景类组件 `expandSafeArea([SafeAreaType.SYSTEM], [TOP, BOTTOM])`；键盘场景用 `SafeAreaType.KEYBOARD` |
| 12 | 只有深色一套，或深色只改了部分颜色 | `base` / `dark` 的 `color.json` key 严格一一对应，评审时逐 key diff |
| 13 | 同一类轻提示时长各页面不同（2000/2200/2500ms） | 收敛成一个 token，全局统一 |
| 14 | 列表项没有最小高度、没有分割线、主次不分 | 项高 ≥ 48~56vp；`List.divider` 统一；主信息与副信息用字号/颜色分层 |
| 15 | 把底部页签/子页签写成自绘 segment 或 `Row` + `@State selectedIndex` | 用 `Tabs` + `TabContent`（`BottomTabBarStyle` / `SubTabBarStyle`） |
| 16 | 聊天输入框被键盘遮挡或布局被顶飞 | `expandSafeArea([SafeAreaType.KEYBOARD])`，或设置 `KeyboardAvoidMode`，输入区随键盘上移 |
| 17 | 控件只有常态，按下/禁用/悬停/获焦没有视觉 | `.stateStyles()` 补 six states，鼠标场景 `.hoverEffect()` |
| 18 | 图标、自绘按钮、纯图形无无障碍文本 | `.accessibilityText()` / `.accessibilityLevel()` / `.accessibilityGroup(true)` |
| 19 | 用 px 做布局尺寸 | 全部换成 vp（ArkUI number 默认即 vp），仅严格控制尺寸的绘制场景用 px |
| 20 | 弹窗高度写死或超过屏幕 0.8 倍 | 竖屏 ≤ 0.8×（屏高−状态栏−导航栏），横屏 ≤ 0.9×（屏高−状态栏） |
| 21 | 只声明「8 的倍数」，实际存在 12vp 间距并当作合规 | 要么改成 8，要么在代码里明确标注「4 的倍数小控件例外」 |
| 22 | 在注释里把设计原则写成「一致/高效/清晰/安全」并声称是鸿蒙规范 | 官方四原则是「差异性 / 一致性 / 灵活性 / 兼容性」，不要自创术语 |

## 5. 本工程适用性备注

**工程现状（写入本清单时的实测）**

- 页面 12 个：`Index`（唯一入口，`Navigation(this.stack)` + `NavPathStack` + `navDestination`）、`HomePage`、`ChatPage`、`FilesPage`、`GitPage`、`ModelsPage`、`PairingPage`、`SchedulesPage`、`SelfTestPage`、`SettingsPage`、`SubagentsPage`、`WorkspacesPage`。
- 组件 8 个：`ApprovalCardView`、`ChatComposer`、`HostPickerSheet`、`LiveStepsBar`、`MessageBubble`、`QuestionCardView`、`SessionTile`、`ToolCallCard`；`common/` 下有 `Theme.ets`（令牌）、`Appearance.ets`（深浅色与系统栏）、`AppState.ets`、`Logger.ets`；另有 `service/` 10 个数据/协议文件。
- 已做对的部分：颜色已全部走 `$r('app.color.dsh_*')` 且 `base` / `dark` 两份 `color.json` 都存在（各 116 行）；`Theme.ets` 已把圆角/间距/字号/热区/行高/动效时长收敛成常量；`Appearance.ets` 用 `setColorMode()` + `preferences` 实现「跟随系统 / 浅色 / 深色」，系统栏颜色也跟着主题；列表用 `List`/`ListItem`，下拉刷新用了 `Refresh`。
- 明显的缺口：全仓 `.ets` 内 **没有** `expandSafeArea`、`bindSheet`、`bindContentCover`、`Tabs`/`TabContent`、`bindPopup`、`geometryTransition`、`animateTo`/`.transition(`/`.animation(`；`topBarHeight` 常量定义了但没有任何页面引用；图标全部是 Unicode 字形文本；仍有 27 处硬编码 `#RRGGBB` 散落在 `FilesPage`(2)、`GitPage`(5)、`HomePage`(4)、`ModelsPage`(5)、`SchedulesPage`(3)、`SubagentsPage`(1)、`WorkspacesPage`(6)、`HostPickerSheet`(1)。

**对本工程最重要的规则（按优先级）**

1. **半模态化**：`HostPickerSheet` 与其他底部弹层改 `bindSheet`——直接消灭自绘遮罩、补齐进出场动画和下滑关闭，是本工程性价比最高的一条。
2. **深浅色双套 + 跟随系统**：`Appearance.ets` 已领先于文档现状，剩余工作是清掉 8 个文件里的 27 处硬编码色，确保 `base`/`dark` key 一一对应（Git diff 的红绿底色尤其要拆成两份资源）。
3. **触控热区**：聊天页、文件页、Git 页有大量 24vp 左右的图标按钮，逐个补到 ≥ 40vp。
4. **动效补齐**：目前零动画。优先补列表增删（200ms）、展开收起（150ms）、弹层出现（300ms）、页面转场（350ms），曲线用官方标准/弹性曲线。
5. **图标系统化**：把 `← ✕ ⋯ ‹ › ＋ ⬆ ⟳ ·` 换成 `SymbolGlyph` 或 24vp 图标资源，否则换字体/换设备就会走形，且无法给无障碍文本。
6. **标题栏归一**：现在 `topBarHeight = 56` 定义了却没人用，说明各页各写各的头部；收敛到 `Navigation` / `NavDestination` 的 `.title()`。
7. **长文本与代码块可读性**：聊天流与 Git diff 大量等宽/彩色文本，必须按对比度要求（正文 ≥ 4.5:1）核一遍深浅两套配色。
8. **输入与键盘**：`ChatComposer` 是核心交互，必须验证键盘弹出时不遮挡、滚动不跳动。
9. **列表性能与项高**：会话列表、文件浏览列表要固定项高 + 复用，避免滚动卡顿（官方要求 60fps 稳定）。

**不适用的规则（可明确不投入）**

- 底部页签 2~5 个：本工程是一级 `Navigation` 单栈结构，没有一级 Tab；将来若加一级导航再套 `Tabs`。
- 可滑动面板三态（小/中/大 + 顶部短横杠 `Panel`）：用 `bindSheet` 的挡位即可覆盖，不必引入 `Panel`。
- 应用图标 / 启动页规范：单设备手机应用，启动页规范只在有内容加载等待时才有意义；本工程已有 `startIcon.png` 与 `layered_image.json`，保持即可。
- 大屏/智慧屏/车机/穿戴/遥控器/摇杆/260cm 交互距离、重复布局与挪移布局：当前交付目标是手机，属「推荐」项，折叠屏/平板展开时再评估。
- 服务卡片参数、音乐/视频垂类页面结构：与本工程业务无关。
- 分层参数里的「圆角/字体/间距」系统资源数值：官方只把数值放在《OpenHarmony系统资源分层设计表V1.0.xlsm》里，Markdown 正文没有数值，因此本工程继续用自己的 `Theme.ets` 常量即可，但要保证取值落在 8vp 网格与官方字号梯度的合理近似上，并且**不要再声称这些数值是「官方阶梯」**。

**上面这份现状已过期（2025-12-01 复核）**

本清单是改造**之前**的实测记录，留在这里是为了说明「为什么这么改」。改造后：

| 项 | 改造前 | 现在 |
| --- | --- | --- |
| 硬编码 `#RRGGBB` | 27 处（8 个文件） | **0**（全部 `$r('app.color.dsh_*')`，`base`/`dark` 两套一一对应） |
| 自绘底部弹层（`Stack` 底对齐 + `#B3000000`） | 19 处 | **0**（8 处 `bindSheet`；确认框走 `getUIContext().showAlertDialog`） |
| `bindSheet` / `Tabs` / `expandSafeArea` | 各 0 | 8 / 7（3 组 Tabs）/ 11（11 个页面各一处背景层） |
| 过渡动画 | 0 | `animateTo` 13 处、`stateStyles` 132 处 |
| 无障碍文案 | 0 | `accessibilityText` 81 处 |
| 启动钉死深色 | 是 | 否：默认跟随系统，设置页「外观」三选一（`common/Appearance.ets`） |
| 图标 | 27 个 Unicode 字形 + 12 个 `Text('●')` 状态点 | **0 个字形**：59 处 `SymbolGlyph(Icons.*)`（`common/Icons.ets` 集中命名，符号名逐个核对过 SDK 符号表 4042 项）+ 11 处 `Circle()` 状态点 |
| 字号 | 11fp 起、另有 20 处写死数字 | 六档令牌 12 / 13 / 14 / 16 / 18 / 20，写死数字 **0** 处 |
| 对比度 | 5 对低于 4.5:1（`text_faint` 最低 2.35） | 28 个令牌 × 54 对全部 ≥ 4.5:1，最低 4.55（`scripts/check-contrast.cjs` 可复算） |
| 标题栏 | 各页自绘，`topBarHeight` 无人用 | **仍是自绘**（`NavDestination.hideTitleBar(true)`），但规格已统一：高 56、`gutter` 16、返回键一律 `Icons.back`、标题 `fontTitle`+Medium、右侧图标 ≤3 |
| 设计原则引用 | 注释写成「一致/高效/清晰/安全」 | 已改为官方四条：差异性 / 一致性 / 灵活性 / 兼容性 |
| 间距口径 | 12vp 却声称「8 的倍数」 | `Theme.gap=12` 已明确标注为「4 的倍数例外（卡片内间距）」 |

标题栏归一是有意留的：栏里要放宿主名、连接状态与实时状态点，系统 `.title()` 放不下，所以改为把**规格**统一
（见上表最后一行），写进了 README 第 7 节「还没做的」。图标那一轮已做完（第二轮），过程中确认了一件反直觉的事：
`ellipsis`、`gear`、`pencil`、`bubble`、`sparkles`、`arrow_triangle_branch` 这些"看着该有"的符号名**并不存在**，
必须先去 `sysResource.js` 的 `symbol:` 段核对。
另：改这批文件时 `README.md`、`GitPage.ets` 是 CRLF，用 Python 文本模式读写会把换行归一，diff 会假性爆炸。
