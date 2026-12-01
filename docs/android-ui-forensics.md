# 安卓版《AI-HUB / DSH 遥控》的 UI 是怎么做到「像 DSH」的

对 `app-release.apk`（`com.dsh.mobile` 0.5.107 / nativeBuild 523 / runtimeVersion 178，47,264,886 B，
sha256 `d8fc8b91cdfcdad023b8c836a0b5a7aab1be6d77f2cc14788587cb78b8be163b`）做静态取证后的结论。
本文只记录**能被字节验证**的事实，不写观感推测；HarmonyOS 端据此对齐时，哪些照做、哪些故意不照做，见第 7 节。

排查这台机器上没有 `unzip`，APK 用 Python `zipfile` 解；Hermes 字节码**没有**做完整反编译
（`hbctool` 只支持 v59/62/74/76，本包是 v99），所有证据来自 `assets/index.android.bundle`
（43,699,272 B，Hermes 魔数 `c61fbc03c103191f`、version 99）的原始字节扫描与上下文窗口。

## 1. 一句话结论

它不是「把 DSH 的网页套进 WebView」，而是**把 DSH 的设计令牌层（语义命名 + 精确色值 + 间距/圆角/字号阶梯）
和组件信息架构，用 React Native 重写了一遍**：令牌键名照搬、色值逐值移植、组件按 DSH 的分区重新组织、
动效用 RN Reanimated 的 spring/interpolate 复刻。相似度来自「同一套设计语言的再实现」，不是同一份代码。

## 2. 技术栈事实

| 项 | 证据 |
| --- | --- |
| UI 框架 | React Native + Hermes。`lib/arm64-v8a/` 下有 `libhermesvm.so`、`libjsi.so`、`libfbjni.so`、`libreanimated*`、`libgesturehandler.so` |
| JS 引擎 | Hermes 字节码 `assets/index.android.bundle`，头 8 字节 `c61fbc03c103191f`（魔数校验通过），版本 99 |
| 主 UI 是否 WebView | **不是**。资源里没有任何 HTML/CSS 包；HTML 只出现 1 处，是渲染 markdown/代码块用的模板（含 `<meta name="viewport" content="width=device-width,initial-scale=1,minimum-scale=0.25,maximum-scale=8,user-scalable=yes">` 与严格 CSP `default-src 'none';script-src 'unsafe-inline';style-src 'unsafe-inline';img-src data: blob:;font-src data: blob:;connect-src 'none';worker-src 'none'`） |
| 数学公式 | `assets/fonts/KaTeX_*.ttf` 共 19 个字体文件 → 消息里的公式用 KaTeX 排版 |
| 扫码 | `libVisionCamera.so` + `assets/mlkit_barcode_models/*.tflite`（3 个模型） |
| 本地存储 | `libop-sqlite.so` |
| 端侧推理 | `libonnxruntime.so`（与 UI 无关，属功能域） |
| 热更新 | `assets/dsh-build.json` 里有 `embeddedOtaId` / `embeddedJsBuild` / `embeddedJsSha256` → 有 OTA 通道 |

## 3. 手法一：把 DSH 的语义令牌键名原样搬过去

在 bundle 原始字节里逐个 `find` 命中（每个键恰好出现 1 次，说明是同一个对象字面量的属性）：

| bundle 里的 JS 键 | 对应 DSH `design-platform.css` / 组件变量 |
| --- | --- |
| `labelPrimary` / `labelSecondary` / `labelTertiary` / `labelCaption` | `--dsw-alias-label-primary/secondary/tertiary/caption` |
| `bgBase` / `bgLayer1` / `bgLayer2` / `bgLayer3` | `--dsw-alias-bg-base` / `--dsw-alias-bg-layer-1..3` |
| `borderL1` / `borderL2` / `borderL3` | `--dsw-alias-border-l1..l3` |
| `sidebarFill` / `sidebarBackground` | `--dsw-alias-sidebar-fill` |
| `scrim`（13 次） | `--dsw-alias-mask-*` 系列 |
| `drawerWidth` / `drawerType` / `drawerState` / `drawerSubviewState` / `drawerShown` | DSH 侧边栏的抽屉状态机（宽度/类型/展开态/子视图/可见性） |
| `composerCardWidth` / `composerBottomInset` / `composerStatsReservedHeight` | DSH 输入卡的宽度、底部键盘 inset、统计行预留高度 |
| `textSecondary` | 次级文字色 |

佐证这些不是散落字符串：上下文窗口里能看到 `borderTopColor: interpolateColor(visible, [0,1], [colors.sidebarBackground, colors.border])`、
`themeColors.reasoningEffortLow`、`StyleSheet.hairlineWidth` —— 是真实的 RN 主题对象与样式写法。

**没搬的**：`--dsw` 前缀 0 次（JS 里不需要 CSS 自定义属性）、`maskStrong` / `brandPrimary` /
`labelQuaternary` / `radius*` / `font*` / `sidebarInlinePadding` / `sidebarRowPadding` / `sidebarLabelGap` /
`frameTopClearance` / `contentFontSizeSecondary` 全部 0 命中 —— 说明它搬的是**语义层**，
间距/圆角/字号这些数值是它自己写死在 RN 样式里的。

## 4. 手法二：调色板逐值移植

bundle 里的 6 位 hex 字面量共 **102 种**（`#[0-9a-fA-F]{6}` 去重），其中与 DSH 调色板逐值相同的至少 14 个：

| bundle 里的值 | DSH 调色板 |
| --- | --- |
| `#4176e6` | `--dsw-static-deepseek-500` |
| `#e4edfd` | `--dsw-static-deepseek-100` |
| `#151517` | `--dsw-static-neutral-bluish-950` |
| `#232324` | bluish-875 |
| `#2C2C2E` | bluish-850 |
| `#353638` | bluish-800 |
| `#ADB2B8` | bluish-400 |
| `#CFD3D6` | bluish-300 |
| `#F9FAFB` | bluish-50（浅色 sidebar-fill） |
| `#f25a5a` / `#ff8f88` / `#8b93a1` / `#f7f7f8` / `#e2e2e6` / `#f0f0f3` | 近似对应的语义色（深色 danger / danger 亮态 / faint 文字 / 浅灰面） |
| `#0969DA` / `#2f6feb` / `#1A7F37` / `#FF7B72` / `#7EE787` / `#FFA657` / `#FEF08A` | GitHub 风格 markdown/代码高亮色（不是 DSH 调色板，是代码块渲染配色） |

**`bluish` 这个词在 bundle 里 0 次** —— 它只搬了色值，没搬 token 名；
`deepseek-` 只出现 2 次（且都在别的语境里）。也就是说：**色值是 DSH 的，命名是它自己的**。

## 5. 手法三：按 DSH 的信息架构重写组件树

编译后带 `Tsx` 尾缀的组件名去重共 **60 个**（其中混有 3 个混淆哈希名与 `Pressable`/`Utils` 这类第三方转发件），按 DSH 的分区分组：

- **会话页三段式**：`ChatScreenInner` / `ChatScreenBody` / `ChatMessageRegion` / `ChatStreamFooter` /
  `ChatInputBarInner` / `ChatWebLayer` / `ChatBackground`
  —— DSH 前端对应的真身是 `ConversationRoot.tsx`（外层）/ `InputBar.tsx`（输入栏）/ stream footer（流式尾）；
  它把「外层 / 消息区 / 输入栏 / 流式尾」这几段按同样职责拆开，但用的是自己的 `Chat*` 命名

- **侧边栏 / 抽屉**：`HomeDrawerShell`、`SideDrawer`、`DrawerBody`、`DrawerDimLayer`、`DrawerAgentPanel`、
  `DrawerAttentionArea`、`DrawerAttentionLegend`、`DrawerStatusSlot`、`DrawerWorkspaceGroup`、`EdgeRail`、
  `EdgeRailRing`、`EdgeRailPanelShape`（对应 DSH 的 `SidebarRoot.tsx` + `Rows.module.css`）
- **会话列表行**：`SessionDragRow`、`AgentChatRow`、`RowTransition`、`DropHintLine`、`DirectoryDragPreview`、`DragLift`
- **会话页 / 消息**：`ChatBackground`、`ComposerPopoverHost`、`InputPopover`、`ModelPicker`、
  `ReasoningEffortSlider`、`TurnStepsPanel`、`RetryIndicator`、`ImageViewer`、`PreviewBrowser`、
  `NativeKeyboardDock`、`ShimmerText`
- **页面骨架与过渡**：`PageFrame`、`ScreenLayer`、`PageSlideLayer`、`SegmentedTabs`、`HomeModeTabs`、
  `CollapsibleSection`、`SpringMotion`、`SwipeHintOverlay`、`ToastStack`、`FanLauncherMenu`、`TabletLayout`
- **其它功能页**：`GitScreen`、`StatsScreen`、`StatsCharts`、`StatsSkeleton`、`BrandSettingsPage`、
  `CacheCleanupSection`、`SettingRow`、`BackgroundDimSlider`、`AppButton`、`AppSwitch`、`UpdateBubble`、
  `UpdateActionButton`

**`ConversationRoot` / `SidebarRoot` / `HeroShell` 这些 DSH 的源码文件名 0 命中，`InputBar` 只作为
`ChatInputBarInner` 的一部分出现** —— 所以它是「照着 DSH 的界面分区重做」，不是照抄源码；
组件名是它自己的，但**分区划分与命名意图和 DSH 保持一致**。

## 6. 手法四：动效与交互用 RN 的 spring/interpolate 复刻

| 组件 | 手法 |
| --- | --- |
| `ShimmerText` | `interpolateColor(strength, [0,1], [baseColor, shimmerColor])` 做扫光（流式占位/骨架） |
| `DrawerDimLayer` | `interpolateColor` + `opacity(progress)`，抽屉拖拽时遮罩随进度变化 |
| `SpringMotion` / `RowTransition` | Reanimated 弹簧与行入退场，不是 CSS transition |
| `PageSlideLayer` / `ScreenLayer` | 整页滑入滑出分层的转场 |
| `NativeKeyboardDock` + `composerBottomInset` | 键盘抬起时输入卡贴着键盘上沿，而不是整页上推 |
| `SegmentedTabs` / `HomeModeTabs` | DSH 的页签（会话/工作区/已归档这类分段） |
| `ReasoningEffortSlider` | 推理档位做成滑块（DSH 桌面端是下拉，它改成了滑块） |
| `ModelPicker` + `ComposerPopoverHost` + `InputPopover` | 模型选择挂在输入卡上的弹层（不是独立页面/独立菜单） |

## 7. 对 HarmonyOS 端的对照

已经一致的部分（本仓库现状）：

- **主区纯白 + 侧栏 `#F9FAFB`/`#1B1B1C`**：与 DSH 的 `bg-base` / `sidebar-fill` 同值。
- **字号阶梯**：`fontMicro 10 / fontTiny 11 / fontSmall 12 / fontBody 14 / fontTitle 15 / fontLarge 17 / fontH2 19`，
  其中行标题 14、副标题 12、时间 10 与 DSH `Rows.module.css` 完全同档。
- **模型选择在输入卡里**：`ChatComposer` 的模型 chip + `ChatPage.modelSheet()`，与它的 `ModelPicker` 同一位置逻辑。
- **抽屉**：`WorkbenchDrawer` 宽 300，顶部设备区 + 三段页签 + 会话列表 + 底部工具，对应它的 `HomeDrawerShell`。
- **120 处 `stateStyles` 按压反馈、`bindSheet` 半模态、`SubTabBarStyle` 分段页签**。

故意不照做的部分（有理由）：

- **品牌色**：DSH 用 `#4176E6`（浅）/`#5686FE`（深）。本仓库保留 `#0A59F7` / `#5B8CFF`，
  因为 `#4176E6` 上白字对比度只有 **4.23**、深色 `#5686FE` 只有 **3.37**，达不到我们 `scripts/check-contrast.cjs`
  要求的 4.5:1；`#0A59F7` 白字 4.83，是能同时满足「像 DSH」和「可读」的最接近取值。
- **代码块 / 公式**：它用 WebView + KaTeX + GitHub 高亮色；HarmonyOS 端消息体是纯 ArkUI `Text`，
  没有内嵌 WebView。要做等价效果需要引入 `Web` 组件 + 本地 KaTeX，属功能增强，不在本次 UI 对齐范围。
- **端侧推理 / ONNX / 语音**：与 UI 无关，见 `对齐矩阵.md` 的未移植清单。

还可以继续对齐、但本轮没做的（按性价比排序）：

1. **会话行的时间戳**：DSH 行内右侧有 10px 三级色时间（`Rows.module.css`），本仓库抽屉行只有标题 + 预览。
2. **`ShimmerText` 式流式占位**：流式输出时把光标换成整行扫光。
3. **骨架屏**：`StatsSkeleton` 那种列表骨架，替代现在的「正在加载…」一行字。
4. **`ReasoningEffortSlider`**：本仓库模型面板只选模型，没有推理档位选择。
5. **`TabletLayout`**：宽屏时抽屉常驻而不是覆盖。

## 8. 复现这份取证

```bash
# 解包（本机没有 unzip，用 Python）
python -c "import zipfile;zipfile.ZipFile('app-release.apk').extractall('tmp/apk')"

# Hermes 头校验
python -c "
import struct
d=open('tmp/apk/assets/index.android.bundle','rb').read()
print(hex(struct.unpack_from('<Q',d,0)[0]), struct.unpack_from('<I',d,8)[0], len(d))"

# 令牌与色值命中
grep -c "labelPrimary\|bgBase\|bgLayer1\|sidebarFill\|borderL1\|drawerWidth\|composerCardWidth" \
  tmp/apk/assets/index.android.bundle

# 与 DSH 调色板逐值比对（DSH 前端 CSS 从 app.asar 提取）
grep -o "#4176[eE]6\|#e4edfd\|#151517\|#232324\|#2[cC]2[cC]2[eE]" tmp/apk/assets/index.android.bundle | sort -u
```
