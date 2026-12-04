#!/usr/bin/env bash
# 界面回归：从冷启动开始，把这一轮动过的地方逐条点一遍。
# 只做「点按钮 + dump 断言」，不改代码；每段开头都会重启应用回到聊天页，
# 所以可以从任何界面开始跑，重复跑结果一致。
#
#   bash scripts/regress-ui.sh                  # 默认模拟器 127.0.0.1:5555
#   DEV=2CM0224131003002 bash scripts/regress-ui.sh
#
# 注意：别接 `| tail`，管道会把非 0 退出码吃掉；要看退出码用
#   bash scripts/regress-ui.sh; echo "exit=$?"
set -u

HDC="${HDC:-D:/app/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe}"
DEV="${DEV:-127.0.0.1:5555}"
HAP="entry/build/default/outputs/default/entry-default-signed.hap"
BUNDLE="com.example.dsh_remote"
UI="$(dirname "$0")/../tmp/ui.py"
FAIL=0

export PYTHONIOENCODING=utf-8
export DEV

h() { "$HDC" -t "$DEV" shell "$@" 2>/dev/null | tr -d '\r'; }
ok() { echo "[PASS] $1"; }
no() { echo "[FAIL] $1"; FAIL=1; }
pid() { h "pidof $BUNDLE"; }
tap() { h "uitest uiInput click $1 $2" >/dev/null; sleep "${3:-2}"; stale; }

# 屏幕文本缓存：DUMP 存上一次 dump 的文本，FRESH 标记是不是当前状态的
DUMP=""
FRESH=0
dumpnow() {
  h "uitest dumpLayout -p /data/local/tmp/r.json" >/dev/null
  DUMP="$(python "$UI" "${1:-}" 2>/dev/null)"
  FRESH=1
}
stale() { FRESH=0; }
has() { [ "$FRESH" = "1" ] || dumpnow; echo "$DUMP" | grep -qF -- "$1"; }
need() {
  [ "$FRESH" = "1" ] || dumpnow
  if echo "$DUMP" | grep -qF -- "$1"; then ok "$2"; else no "$2（没找到「$1」）"; fi
}
nothave() {
  [ "$FRESH" = "1" ] || dumpnow
  if echo "$DUMP" | grep -qF -- "$1"; then no "$2（不该出现「$1」）"; else ok "$2"; fi
}

# 按文本找坐标并点它；找不到就记 FAIL 并返回 1
tapText() {
  local xy try
  # 模拟器上的 dumpLayout 偶尔会拍到动画中的空帧，隔一会儿再试一次
  for try in 1 2 3; do
    xy="$(python "$UI" "at:$1" 2>/dev/null)"
    case "$xy" in
      NOTFOUND|"") sleep 2 ;;
      *) tap $xy "${2:-2}"; return 0 ;;
    esac
  done
  no "找不到可点的「$1」"
  return 1
}

# 回到稳定的聊天页：冷启动 + 等进程 + 等「权限」出现在屏幕上
normalize() {
  # 冷启动到「聊天页 + 只要屏幕上出现工具行」为止；装包后第一次 aa start 偶尔会
  # 被系统挡掉（bundle 还在收尾），所以整轮最多重试 4 次，并且要求 pid 与界面同时到位。
  local round i
  for round in 1 2 3 4; do
    h "aa force-stop $BUNDLE" >/dev/null
    sleep 2
    h "aa start -b $BUNDLE -a EntryAbility" >/dev/null
    for i in $(seq 1 20); do [ -n "$(pid)" ] && break; sleep 2; done
    if [ -n "$(pid)" ]; then
      stale
      for i in $(seq 1 12); do
        if has "权限"; then sleep 2; dumpnow; sleep 4; return 0; fi
        sleep 2
      done
    fi
    echo "  (启动没到位，重试第 $round 轮)"
    sleep 5
  done
  sleep 2
  return 0
}

echo "== 设备 $DEV"
if [ -z "$(pid)" ] || ! has "权限"; then
  normalize
fi
[ -n "$(pid)" ] && ok "聊天页在前台、进程在" || no "应用没起来"

echo
echo "== 1. 输入卡上方：子代理 / 后台任务 / 目标条"
need "子代理" "输入卡上方有「子代理」"
need "后台任务" "输入卡上方有「后台任务」"
need "进行中" "目标条显示「进行中」"

echo
echo "== 2. 工具行：权限 / 计划 / 模型"
need "权限" "工具行有「权限」"
need "计划" "工具行有「计划」"

echo
echo "== 3. 计划：在输入框内切换，不落 /plan 消息"
# 先归零：上一轮可能把计划留成「计划中」，这里先点掉再测「开」
if has "计划中"; then
  tapText "计划中" 3
  # 宿主执行 /plan off 是排队的，留够它落地的时间再断言
  sleep 4
  stale
  nothave "计划中" "先复位：计划已关"
fi
tapText "计划" 3
need "计划中" "点「计划」后 chip 变「计划中」"
need "点一下关掉" "出现「计划模式已开启 · 点一下关掉」提示条"
nothave "/plan" "消息流里没有 /plan 气泡"
tapText "计划中" 3
sleep 4
stale
nothave "计划中" "再点一次关掉计划"

echo
echo "== 4. 权限：浮层在触发件上方弹出"
tapText "权限" 4
need "只读" "权限菜单列出「只读」"
need "可写工作区" "权限菜单列出「可写工作区」"
need "完全访问" "权限菜单列出「完全访问」"
tap 640 1500 2
nothave "只读" "点空白后权限菜单收起"

echo
echo "== 5. 抽屉：设备 / 工作区，没有「点这台电脑的文件夹切过去」"
tap 8 1500 3
need "工作台" "抽屉打开"
need "dsh_remote" "抽屉列出工作区 dsh_remote"
nothave "点这台电脑的文件夹切过去" "抽屉不再出现切换提示"
tap 1270 1500 3
nothave "工作台" "点抽屉右侧遮罩后收起"

echo
echo "== 6. 会话操作菜单：关闭会话在首屏，Git 项可达"
tap 1175 224 3
need "会话操作" "菜单打开"
need "关闭会话" "「关闭会话」在菜单里"
need "当前工作目录的 Git" "菜单里能到「当前工作目录的 Git」"

echo
echo "== 7. Git 页：单列 VSCode SCM"
if tapText "当前工作目录的 Git" 6; then
  need "源代码管理" "Git 页打开（VSCode SCM 形态）"
  need "已同步" "分支行显示同步状态"
  nothave "对话" "Git 页没有对话内容"
  tap 70 213 4
  need "权限" "点标题栏返回箭头回到聊天页"
fi

echo
echo "== 8. 键盘：点输入框后输入卡仍完整可见"
tap 640 2500 4
need "权限" "弹出键盘后工具行还在屏内"
[ -n "$(pid)" ] && ok "弹出键盘后应用没崩" || no "弹出键盘后应用退出了"

echo
echo "== 收尾：回聊天页"
tap 640 600 1
normalize
[ -n "$(pid)" ] && ok "收尾时进程在" || no "收尾时进程不在"

echo
if [ "$FAIL" = "0" ]; then echo "全部通过"; else echo "有失败项，见上方 [FAIL]"; fi
exit "$FAIL"
