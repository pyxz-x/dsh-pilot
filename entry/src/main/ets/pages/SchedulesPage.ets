/**
 * 定时任务页：看 / 建 / 改 / 暂停恢复 / 立刻跑 / 删 / 投递记录。
 *
 * 路由：'schedules'，参数 { sessionId }（可空 = 只看全局目录，不看「本会话」那一栏）。
 *
 * 三个口径必须守住，都是宿主 schedule-edit.js 的原文约定：
 *   1. **时序字段是 snake_case**（after_seconds / every_seconds / time_zone），
 *      这是宿主 normalizeTiming 认的形状，别按驼峰发；
 *   2. **改、暂停、删都带 expectedUpdatedAt 做 CAS**，冲突时宿主回 409，
 *      这时唯一正确的动作是「重新拉最新记录再让用户决定」，不能盲目重发；
 *   3. **立刻跑不消耗原定触发时刻**，且同一任务正在执行时回
 *      `schedule_execution_pending`（ran=false）——这不是失败，如实说「正在跑」。
 */
import { promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';
import { Logger } from '../common/Logger';
import {
  apiExtras, Fmt, ScheduleEntry, ScheduleCatalog, ScheduleHistory, DeliveryRecord,
  TimingBody, TimingAt, TimingDaily, TimingWeekly, TimingCron, SchedulePatch
} from '../service/ApiExtras';

const TAG = 'SchedulesPage';

/** 表单里能选的时间规则。与宿主 timing.kind 一一对应。 */
interface KindOption {
  key: string;
  label: string;
}

const KINDS: KindOption[] = [
  { key: 'at', label: '某时刻' },
  { key: 'after', label: 'N 分钟后' },
  { key: 'every', label: '每 N 分钟' },
  { key: 'daily', label: '每天' },
  { key: 'weekly', label: '每周' },
  { key: 'cron', label: 'cron' },
  { key: 'rrule', label: 'rrule' }
];

const WEEK_LABELS: string[] = ['一', '二', '三', '四', '五', '六', '日'];

const SCHED_PANE_LABELS: string[] = [];

@Component
export struct SchedulesPage {
  nav: NavPathStack = new NavPathStack();
  sessionId: string = '';

  @State entries: ScheduleEntry[] = [];
  @State loading: boolean = true;
  @State error: string = '';
  @State note: string = '';
  @State tab: number = 0;
  @State busyId: string = '';
  @State nowMs: number = Date.now();

  /** 长按出来的动作面板。 */
  @State actionFor: ScheduleEntry | undefined = undefined;

  /** 弹层：一个组件只能挂一个 bindSheet，用 sheetKind 分发（'action' | 'form' | 'history'）。 */
  @State sheetOpen: boolean = false;
  @State sheetKind: string = '';

  /** 新建 / 编辑表单。 */
  @State formOpen: boolean = false;
  @State editingId: string = '';
  @State editingUpdatedAt: string = '';
  @State fTitle: string = '';
  @State fPrompt: string = '';
  @State fKind: string = 'daily';
  @State fDate: string = '';
  @State fTime: string = '09:00';
  @State fMinutes: string = '30';
  @State fWeekdays: string = '1';
  @State fCron: string = '0 9 * * *';
  @State fRrule: string = '';
  @State fZone: string = 'Asia/Shanghai';
  @State saving: boolean = false;
  @State formError: string = '';

  /** 投递记录弹层。 */
  @State historyFor: string = '';
  @State history: ScheduleHistory | undefined = undefined;
  @State historyLoading: boolean = false;

  aboutToAppear(): void {
    this.nowMs = Date.now();
    this.load();
  }

  // ------------------------------------------------------------------ 数据

  private load(): void {
    this.loading = true;
    this.error = '';
    apiExtras.scheduleCatalog().then((cat: ScheduleCatalog) => {
      this.entries = cat.records;
      this.loading = false;
      this.nowMs = Date.now();
      if (cat.records.length === 0) {
        this.note = '宿主上还没有定时任务。';
      } else {
        this.note = '';
      }
    }).catch((err: Error) => {
      this.loading = false;
      this.error = SchedulesPage.text(err);
      Logger.warn(TAG, '拉取日程目录失败：' + this.error);
    });
  }

  private static text(err: Object): string {
    if (err instanceof Error) {
      return err.message;
    }
    return String(err);
  }

  /** 当前标签页要显示的任务。 */
  private visible(): ScheduleEntry[] {
    if (this.tab === 0 || this.sessionId.length === 0) {
      return this.entries;
    }
    const out: ScheduleEntry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      const e: ScheduleEntry = this.entries[i];
      if (e.sessionId === this.sessionId || e.targetSessionId === this.sessionId) {
        out.push(e);
      }
    }
    return out;
  }

  /** 找一条最新记录（CAS 前刷新用）。 */
  private find(id: string): ScheduleEntry | undefined {
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].id === id) {
        return this.entries[i];
      }
    }
    return undefined;
  }

  private active(e: ScheduleEntry): boolean {
    return e.state === 'active' || e.state === 'scheduled' || e.executionActive;
  }

  private stateColor(e: ScheduleEntry): ResourceColor {
    if (e.executionActive) {
      return Theme.stateWarnPrimary;
    }
    return this.active(e) ? Theme.stateSuccessPrimary : Theme.labelTertiary;
  }

  private stateText(e: ScheduleEntry): string {
    if (e.executionActive) {
      return '正在跑';
    }
    if (e.state === 'paused' || e.state === 'inactive') {
      return '已暂停';
    }
    if (e.state === 'ended') {
      return '已结束';
    }
    return '待触发';
  }

  /** 下一次触发时间：宿主给了就直接用，没给就退回 rrule/字段自算一个可读串。 */
  private whenText(e: ScheduleEntry): string {
    if (e.scheduledAt.length > 0) {
      return Fmt.when(e.scheduledAt, this.nowMs);
    }
    if (e.rrule.length > 0) {
      return e.rrule;
    }
    if (e.everySeconds > 0) {
      return `每 ${Math.round(e.everySeconds / 60)} 分钟`;
    }
    if (e.expression.length > 0) {
      return e.expression;
    }
    return '—';
  }

  private summary(e: ScheduleEntry): string {
    const bits: string[] = [];
    bits.push(e.kind.length > 0 ? e.kind : '未识别规则');
    if (e.timeZone.length > 0) {
      bits.push(e.timeZone);
    }
    if (e.hasLastDelivery && e.lastDeliveredAt.length > 0) {
      bits.push('上次投递 ' + Fmt.relative(e.lastDeliveredAt, this.nowMs));
    }
    return bits.join(' · ');
  }

  // ------------------------------------------------------------------ 动作

  private toast(msg: string): void {
    try {
      promptAction.showToast({ message: msg, duration: 2000 });
    } catch (e) {
      Logger.warn(TAG, 'toast 失败：' + SchedulesPage.text(e));
    }
  }

  /**
   * 立刻跑一次。宿主 busy 时回 ran=false 而不是报错，这里照实说「正在跑」。
   */
  private runNow(e: ScheduleEntry): void {
    this.busyId = e.id;
    apiExtras.scheduleRun(e.id).then((ran: boolean) => {
      this.busyId = '';
      this.closeSheet();
      this.toast(ran ? '已经开跑' : '这个任务正在执行，本次不重复触发');
    }).catch((err: Error) => {
      this.busyId = '';
      this.toast('运行失败：' + SchedulesPage.text(err));
    });
  }

  /**
   * 暂停 / 恢复。这是 edit 的一个 patch，所以同样要 CAS；
   * 409 说明这条任务在别处被改过，刷新后让用户重试。
   */
  private toggleActive(e: ScheduleEntry): void {
    const want: boolean = !this.active(e);
    this.busyId = e.id;
    apiExtras.scheduleSetActive(e.id, want, e.updatedAt).then(() => {
      this.busyId = '';
      this.closeSheet();
      this.toast(want ? '已恢复' : '已暂停');
      this.load();
    }).catch((err: Error) => {
      this.busyId = '';
      const msg: string = SchedulesPage.text(err);
      if (msg.indexOf('冲突') >= 0 || msg.indexOf('conflict') >= 0 || msg.indexOf('409') >= 0) {
        this.toast('这条任务刚被别处改过，已刷新，请再试一次');
        this.load();
      } else {
        this.toast('操作失败：' + msg);
      }
    });
  }

  private remove(e: ScheduleEntry): void {
    this.busyId = e.id;
    apiExtras.scheduleDelete(e.sessionId.length > 0 ? e.sessionId : this.sessionId, e.id, e.updatedAt)
      .then(() => {
        this.busyId = '';
        this.closeSheet();
        this.toast('已删除');
        this.load();
      }).catch((err: Error) => {
        this.busyId = '';
        this.toast('删除失败：' + SchedulesPage.text(err));
      });
  }

  /** 打开半模态弹层：先定 kind 再置 true，避免高度/内容先闪错。 */
  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  /** 关闭半模态：下滑关闭、取消、业务完成都走这里。 */
  private closeSheet(): void {
    this.sheetOpen = false;
    this.sheetKind = '';
    this.actionFor = undefined;
    this.formOpen = false;
    this.historyFor = '';
  }

  private openHistory(e: ScheduleEntry): void {
    this.actionFor = undefined;
    this.historyFor = e.id;
    this.history = undefined;
    this.historyLoading = true;
    this.openSheet('history');
    apiExtras.scheduleHistory(e.id, 50).then((h: ScheduleHistory) => {
      this.history = h;
      this.historyLoading = false;
    }).catch((err: Error) => {
      this.historyLoading = false;
      this.history = undefined;
      this.toast('拉投递记录失败：' + SchedulesPage.text(err));
    });
  }

  // ------------------------------------------------------------------ 表单

  private openCreate(): void {
    this.editingId = '';
    this.editingUpdatedAt = '';
    this.fTitle = '';
    this.fPrompt = '';
    this.fKind = 'daily';
    this.fDate = SchedulesPage.today();
    this.fTime = '09:00';
    this.fMinutes = '30';
    this.fWeekdays = '1';
    this.fCron = '0 9 * * *';
    this.fRrule = '';
    this.fZone = 'Asia/Shanghai';
    this.formError = '';
    this.formOpen = true;
    this.openSheet('form');
  }

  private openEdit(e: ScheduleEntry): void {
    this.actionFor = undefined;
    this.editingId = e.id;
    this.editingUpdatedAt = e.updatedAt;
    this.fTitle = e.title;
    this.fPrompt = e.prompt;
    this.fKind = SchedulesPage.kindOf(e);
    this.fDate = SchedulesPage.today();
    this.fTime = e.time.length > 0 ? e.time : '09:00';
    this.fMinutes = e.everySeconds > 0
      ? String(Math.round(e.everySeconds / 60))
      : (e.afterSeconds > 0 ? String(Math.round(e.afterSeconds / 60)) : '30');
    this.fWeekdays = SchedulesPage.joinWeekdays(e.weekdays);
    this.fCron = e.expression.length > 0 ? e.expression : '0 9 * * *';
    this.fRrule = e.rrule;
    this.fZone = e.timeZone.length > 0 ? e.timeZone : 'Asia/Shanghai';
    this.formError = '';
    this.formOpen = true;
    this.openSheet('form');
  }

  private static kindOf(e: ScheduleEntry): string {
    const k: string = e.kind;
    if (k === 'at' || k === 'after' || k === 'every' || k === 'daily' || k === 'weekly'
      || k === 'cron' || k === 'rrule') {
      return k;
    }
    if (e.rrule.length > 0) {
      return 'rrule';
    }
    if (e.expression.length > 0) {
      return 'cron';
    }
    if (e.everySeconds > 0) {
      return 'every';
    }
    if (e.afterSeconds > 0) {
      return 'after';
    }
    return 'daily';
  }

  private static today(): string {
    const d: Date = new Date();
    return `${d.getFullYear()}-${Fmt.pad(d.getMonth() + 1)}-${Fmt.pad(d.getDate())}`;
  }

  private static joinWeekdays(days: number[]): string {
    const out: string[] = [];
    for (let i = 0; i < days.length; i++) {
      out.push(String(days[i]));
    }
    return out.length > 0 ? out.join(',') : '1';
  }

  private static num(text: string, fallback: number): number {
    const n: number = Number.parseInt(text, 10);
    return Number.isNaN(n) || n <= 0 ? fallback : n;
  }

  private static weekdayList(text: string): number[] {
    const out: number[] = [];
    const parts: string[] = text.split(',');
    for (let i = 0; i < parts.length; i++) {
      const n: number = Number.parseInt(parts[i].trim(), 10);
      if (!Number.isNaN(n) && n >= 1 && n <= 7 && !out.includes(n)) {
        out.push(n);
      }
    }
    if (out.length === 0) {
      out.push(1);
    }
    return out;
  }

  /** 按当前表单拼出宿主认的 snake_case timing。 */
  private buildTiming(): TimingBody {
    const zone: string = this.fZone.trim().length > 0 ? this.fZone.trim() : 'Asia/Shanghai';
    if (this.fKind === 'after') {
      return { kind: 'after', after_seconds: SchedulesPage.num(this.fMinutes, 30) * 60 };
    }
    if (this.fKind === 'every') {
      return { kind: 'every', every_seconds: SchedulesPage.num(this.fMinutes, 30) * 60 };
    }
    if (this.fKind === 'cron') {
      const cron: TimingCron = { expression: this.fCron.trim(), time_zone: zone };
      return { kind: 'cron', cron: cron };
    }
    if (this.fKind === 'rrule') {
      const at: TimingAt = { date: this.fDate, time: this.fTime, time_zone: zone };
      return { kind: 'rrule', rrule: this.fRrule.trim(), at: at };
    }
    if (this.fKind === 'weekly') {
      const weekly: TimingWeekly = {
        time: this.fTime.trim(),
        time_zone: zone,
        weekdays: SchedulesPage.weekdayList(this.fWeekdays)
      };
      return { kind: 'weekly', weekly: weekly };
    }
    if (this.fKind === 'at') {
      const at: TimingAt = { date: this.fDate.trim(), time: this.fTime.trim(), time_zone: zone };
      return { kind: 'at', at: at };
    }
    const daily: TimingDaily = { time: this.fTime.trim(), time_zone: zone };
    return { kind: 'daily', daily: daily };
  }

  private submit(): void {
    const title: string = this.fTitle.trim();
    const prompt: string = this.fPrompt.trim();
    if (title.length === 0) {
      this.formError = '给这个任务起个名字。';
      return;
    }
    if (prompt.length === 0) {
      this.formError = '「到点要它做什么」的指令不能为空。';
      return;
    }
    const timing: TimingBody = this.buildTiming();
    this.saving = true;
    this.formError = '';
    if (this.editingId.length > 0) {
      const patch: SchedulePatch = { title: title, prompt: prompt, timing: timing };
      apiExtras.scheduleUpdate(this.editingId, patch, this.editingUpdatedAt).then(() => {
        this.saving = false;
        this.closeSheet();
        this.toast('已保存');
        this.load();
      }).catch((err: Error) => {
        this.saving = false;
        const msg: string = SchedulesPage.text(err);
        if (msg.indexOf('冲突') >= 0 || msg.indexOf('conflict') >= 0) {
          this.formError = '这条任务刚被别处改过，已重新拉取最新版本，请确认后再保存。';
          this.load();
        } else {
          this.formError = msg;
        }
      });
      return;
    }
    apiExtras.scheduleCreate(this.sessionId, title, prompt, timing).then(() => {
      this.saving = false;
      this.closeSheet();
      this.toast('任务已建好');
      this.load();
    }).catch((err: Error) => {
      this.saving = false;
      this.formError = SchedulesPage.text(err);
    });
  }

  // ------------------------------------------------------------------ 视图

  @Builder
  topBar() {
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
      Column() {
        Text('定时任务')
          .fontSize(Theme.fontTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.labelPrimary)
        Text('到点自动把这条指令发给宿主')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .margin({ top: 1 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('新建')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .height(Theme.touchTarget)
        .textAlign(TextAlign.Center)
        .padding({ left: 10, right: 10 })
        .accessibilityText('新建定时任务')
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        .onClick(() => {
          this.openCreate();
        })
    }
    .width('100%')
    .height(Theme.topBarHeight)
    .padding({ left: 6, right: 12 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: Theme.borderL2 })
  }

  @Builder
  body() {
    if (this.sessionId.length > 0) {
      this.paneBar()
    }
    Column() {
      this.tabBody()
    }
    .width('100%')
    .layoutWeight(1)
  }


  /** 分区的切换条：自绘（SubTabBarStyle 在中文标签 + 固定 barHeight 下会把字压扁/盖住）。 */
  @Builder
  paneBar() {
    Row({ space: Theme.gapLg }) {
      ForEach(SCHED_PANE_LABELS, (label: string, index: number) => {
        Text(label)
          .fontSize(Theme.fontSmall)
          .fontWeight(this.tab === index ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.tab === index ? Theme.labelPrimary : Theme.labelSecondary)
          .maxLines(1)
          .padding({ left: 2, right: 2, top: 6, bottom: 6 })
          .border({ width: { bottom: 2 }, color: this.tab === index ? Theme.brandPrimary : Color.Transparent })
          .stateStyles({ pressed: { .opacity(0.6) } })
          .onClick(() => {
            this.tab = index;
          })
      }, (label: string) => label)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm })
  }

  /** 列表主体：说明条 + 加载 / 空态 / 列表，两个标签页共用。 */
  @Builder
  tabBody() {
    Column() {
      this.noticeBar()
      if (this.loading) {
        this.loadingView()
      } else if (this.visible().length === 0) {
        this.emptyView()
      } else {
        this.listView()
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  noticeBar() {
    Column() {
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.stateErrorPrimary)
          .width('100%')
      }
      if (this.note.length > 0) {
        Text(this.note)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: this.error.length > 0 ? 4 : 0 })
      }
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: 2, bottom: 2 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  entryCard(e: ScheduleEntry) {
    Column() {
      Row() {
        Text(e.title.length > 0 ? e.title : '(无标题)')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.stateText(e))
          .fontSize(Theme.fontTiny)
          .fontColor(this.stateColor(e))
      }
      .width('100%')

      Text(e.prompt)
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelSecondary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: 4 })

      Row() {
        Text(this.whenText(e))
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.brandPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.busyId === e.id) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color(Theme.brandPrimary)
        }
      }
      .width('100%')
      .margin({ top: 6 })

      Text(this.summary(e))
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
        .margin({ top: 2 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .margin({ bottom: 10 })
    .constraintSize({ minHeight: Theme.rowHeight })
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .onClick(() => {
      this.actionFor = e;
      this.openSheet('action');
    })
  }

  @Builder
  loadingView() {
    Column() {
      LoadingProgress()
        .width(32)
        .height(32)
        .color(Theme.brandPrimary)
      Text('正在读定时任务…')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ top: 10 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  emptyView() {
    Column() {
      Text('还没有定时任务')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelSecondary)
      Text('点右上角「新建」，说清到点要它做什么。')
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .margin({ top: 6 })
      Text('新建任务')
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.brandPrimary)
        .height(Theme.touchTarget)
        .textAlign(TextAlign.Center)
        .padding({ left: 12, right: 12 })
        .margin({ top: 8 })
        .accessibilityText('新建任务')
        .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
        .onClick(() => {
          this.openCreate();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  listView() {
    Scroll() {
      Column() {
        ForEach(this.visible(), (e: ScheduleEntry) => {
          this.entryCard(e)
        }, (e: ScheduleEntry) => e.id + e.updatedAt)
      }
      .width('100%')
      .padding({ left: Theme.gutter, right: Theme.gutter, top: 6, bottom: 30 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }

  // ---------------------------------------------------------------- 动作面板

  @Builder
  actionRow(label: string, danger: boolean, tap: () => void) {
    Row() {
      Text(label)
        .fontSize(Theme.fontBody)
        .fontColor(danger ? Theme.stateErrorPrimary : Theme.labelPrimary)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 13, bottom: 13 })
    .constraintSize({ minHeight: Theme.rowHeight })
    .borderRadius(Theme.radiusMd)
    .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
    .accessibilityText(label)
    .onClick(tap)
  }

  @Builder
  actionSheetBody() {
    Column() {
        if (this.actionFor !== undefined) {
          Text(this.actionFor.title.length > 0 ? this.actionFor.title : '(无标题)')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.labelPrimary)
            .fontWeight(FontWeight.Medium)
            .width('100%')
            .padding({ bottom: 6 })

          this.actionRow('立刻跑一次', false, () => {
            const e: ScheduleEntry | undefined = this.actionFor;
            if (e !== undefined) {
              this.runNow(e);
            }
          })
          this.actionRow(this.actionFor !== undefined && this.active(this.actionFor) ? '暂停' : '恢复', false, () => {
            const e: ScheduleEntry | undefined = this.actionFor;
            if (e !== undefined) {
              this.toggleActive(e);
            }
          })
          this.actionRow('编辑', false, () => {
            const e: ScheduleEntry | undefined = this.actionFor;
            if (e !== undefined) {
              this.openEdit(e);
            }
          })
          this.actionRow('投递记录', false, () => {
            const e: ScheduleEntry | undefined = this.actionFor;
            if (e !== undefined) {
              this.openHistory(e);
            }
          })
          this.actionRow('删除', true, () => {
            const e: ScheduleEntry | undefined = this.actionFor;
            if (e !== undefined) {
              this.remove(e);
            }
          })
        }
        Text('取消')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelSecondary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .height(Theme.touchTarget)
          .padding({ top: 13, bottom: 8 })
          .accessibilityText('取消')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.closeSheet();
          })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapLg })
    .alignItems(HorizontalAlign.Start)
  }

  // ------------------------------------------------------------------ 表单

  @Builder
  kindChips() {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(KINDS, (k: KindOption) => {
        Text(k.label)
          .fontSize(Theme.fontTiny)
          .fontColor(this.fKind === k.key ? Theme.labelOnColor : Theme.labelSecondary)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(this.fKind === k.key ? Theme.brandPrimary : Theme.bgLayer2)
          .borderRadius(Theme.radiusMd)
          .margin({ right: 6, bottom: 6 })
          .onClick(() => {
            animateTo({ duration: Theme.motionBase, curve: Curve.Friction }, () => {
              this.fKind = k.key;
            });
          })
      }, (k: KindOption) => k.key)
    }
    .width('100%')
  }

  @Builder
  field(label: string, value: string, hint: string, onChange: (v: string) => void) {
    Column() {
      Text(label)
        .fontSize(Theme.fontTiny)
        .fontColor(Theme.labelTertiary)
        .width('100%')
      TextInput({ text: value, placeholder: hint })
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .backgroundColor(Theme.bgLayer2)
        .borderRadius(Theme.radiusMd)
        .margin({ top: 4 })
        .onChange(onChange)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 10 })
  }

  @Builder
  timingFields() {
    Column() {
      if (this.fKind === 'at') {
        this.field('日期 (YYYY-MM-DD)', this.fDate, '2026-12-01', (v: string) => {
          this.fDate = v;
        })
        this.field('时间 (HH:MM)', this.fTime, '09:00', (v: string) => {
          this.fTime = v;
        })
      } else if (this.fKind === 'after') {
        this.field('多少分钟后', this.fMinutes, '30', (v: string) => {
          this.fMinutes = v;
        })
      } else if (this.fKind === 'every') {
        this.field('每隔多少分钟', this.fMinutes, '30', (v: string) => {
          this.fMinutes = v;
        })
      } else if (this.fKind === 'daily') {
        this.field('时间 (HH:MM)', this.fTime, '09:00', (v: string) => {
          this.fTime = v;
        })
      } else if (this.fKind === 'weekly') {
        this.field('时间 (HH:MM)', this.fTime, '09:00', (v: string) => {
          this.fTime = v;
        })
        this.field('星期（1=一 … 7=日，逗号分隔）', this.fWeekdays, '1,3,5', (v: string) => {
          this.fWeekdays = v;
        })
        Text(`已选：${SchedulesPage.weekdayText(this.fWeekdays)}`)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: 4 })
      } else if (this.fKind === 'cron') {
        this.field('cron 表达式', this.fCron, '0 9 * * *', (v: string) => {
          this.fCron = v;
        })
      } else {
        this.field('rrule', this.fRrule, 'FREQ=DAILY;COUNT=1', (v: string) => {
          this.fRrule = v;
        })
        this.field('首次日期 (YYYY-MM-DD)', this.fDate, '2026-12-01', (v: string) => {
          this.fDate = v;
        })
        this.field('首次时间 (HH:MM)', this.fTime, '09:00', (v: string) => {
          this.fTime = v;
        })
      }
      if (this.fKind !== 'after' && this.fKind !== 'every') {
        this.field('时区', this.fZone, 'Asia/Shanghai', (v: string) => {
          this.fZone = v;
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private static weekdayText(csv: string): string {
    const days: number[] = SchedulesPage.weekdayList(csv);
    const out: string[] = [];
    for (let i = 0; i < days.length; i++) {
      out.push('周' + WEEK_LABELS[days[i] - 1]);
    }
    return out.join(' ');
  }

  @Builder
  formSheetBody() {
    Column() {
        Text(this.editingId.length > 0 ? '编辑定时任务' : '新建定时任务')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .width('100%')

        Scroll() {
          Column() {
            this.field('名字', this.fTitle, '每天早上汇报', (v: string) => {
              this.fTitle = v;
            })
            this.field('到点说什么', this.fPrompt, '把昨天的提交总结一下发给我', (v: string) => {
              this.fPrompt = v;
            })
            Text('什么时候')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .width('100%')
              .margin({ top: 12, bottom: 6 })
            this.kindChips()
            this.timingFields()

            if (this.formError.length > 0) {
              Text(this.formError)
                .fontSize(Theme.fontTiny)
                .fontColor(Theme.stateErrorPrimary)
                .width('100%')
                .margin({ top: 10 })
            }

            Row() {
              Text('取消')
                .fontSize(Theme.fontBody)
                .fontColor(Theme.labelSecondary)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .height(Theme.touchTarget)
                .padding({ top: 12, bottom: 12 })
                .accessibilityText('取消')
                .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
                .onClick(() => {
                  if (!this.saving) {
                    this.closeSheet();
                  }
                })
              Text(this.saving ? '保存中…' : '保存')
                .fontSize(Theme.fontBody)
                .fontColor(Theme.labelOnColor)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .height(Theme.touchTarget)
                .padding({ top: 12, bottom: 12 })
                .backgroundColor(this.saving ? Theme.stateBusinessTertiary : Theme.brandPrimary)
                .borderRadius(Theme.radiusMd)
                .margin({ left: 10 })
                .accessibilityText('保存')
                .stateStyles({ pressed: { .backgroundColor(Theme.stateBusinessTertiary) } })
                .onClick(() => {
                  if (!this.saving) {
                    this.submit();
                  }
                })
            }
            .width('100%')
            .margin({ top: 18, bottom: 6 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .constraintSize({ maxHeight: 460 })
        .scrollBar(BarState.Off)
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapLg })
    .alignItems(HorizontalAlign.Start)
  }

  // ---------------------------------------------------------------- 投递记录

  @Builder
  historyBody() {
    Column() {
        Text('投递记录')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelPrimary)
          .fontWeight(FontWeight.Medium)
          .width('100%')
        if (this.historyLoading) {
          LoadingProgress()
            .width(26)
            .height(26)
            .color(Theme.brandPrimary)
            .margin({ top: 18 })
        } else if (this.history === undefined) {
          Text('没拿到记录。')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .margin({ top: 10 })
          Text('宿主暂时没返回这份记录；关掉这个面板再打开可以重试。')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
            .margin({ top: 4 })
        } else {
          if (this.history.records.length === 0) {
            Text('这个任务还没投递过。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .margin({ top: 10 })
            Text('到点跑过第一次之后，这里会按时间列出每次投递的指令和消息号。')
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.labelTertiary)
              .margin({ top: 4 })
          }
          if (this.history.earlierPruned || this.history.earlierUnavailable) {
            Text(`只保留最近 ${this.history.retentionDays} 天 / ${this.history.retentionRecords} 条，更早的看不到。`)
              .fontSize(Theme.fontTiny)
              .fontColor(Theme.stateWarnPrimary)
              .margin({ top: 8 })
          }
          Scroll() {
            Column() {
              ForEach(this.history.records, (r: DeliveryRecord) => {
                Column() {
                  Row() {
                    Text(Fmt.when(r.deliveredAt.length > 0 ? r.deliveredAt : r.scheduledAt, Date.now()))
                      .fontSize(Theme.fontTiny)
                      .fontColor(Theme.brandPrimary)
                      .layoutWeight(1)
                    Text(Fmt.shortId(r.messageId))
                      .fontSize(Theme.fontTiny)
                      .fontColor(Theme.labelTertiary)
                  }
                  .width('100%')
                  Text(r.prompt)
                    .fontSize(Theme.fontSmall)
                    .fontColor(Theme.labelSecondary)
                    .maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .margin({ top: 3 })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ top: 8, bottom: 8 })
                .border({ width: { bottom: 1 }, color: Theme.borderL2 })
              }, (r: DeliveryRecord) => r.messageId + r.deliveredAt)
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: 380 })
          .scrollBar(BarState.Off)
          .margin({ top: 8 })
        }
        Text('关闭')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.labelSecondary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .height(Theme.touchTarget)
          .padding({ top: 13, bottom: 6 })
          .accessibilityText('关闭')
          .stateStyles({ pressed: { .backgroundColor(Theme.bgLayer3) } })
          .onClick(() => {
            this.closeSheet();
          })
    }
    .width('100%')
    .padding({ left: Theme.gutter, right: Theme.gutter, top: Theme.gapSm, bottom: Theme.gapLg })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sheetBody() {
    if (this.sheetKind === 'action') {
      this.actionSheetBody()
    } else if (this.sheetKind === 'form') {
      this.formSheetBody()
    } else if (this.sheetKind === 'history') {
      this.historyBody()
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景层：铺到状态栏 / 手势条下面；真正的内容保持默认安全区避让
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.bgBase)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.topBar()
        this.body()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Theme.bgBase)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bgBase)
    .bindSheet($$this.sheetOpen, this.sheetBody(), {
      height: this.sheetKind === 'action' ? SheetSize.FIT_CONTENT : SheetSize.MEDIUM,
      dragBar: true,
      showClose: false,
      backgroundColor: Theme.bgLayer1,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onDisappear: () => {
        this.closeSheet();
      }
    })
  }
}
