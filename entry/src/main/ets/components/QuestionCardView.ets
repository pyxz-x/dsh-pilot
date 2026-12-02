/**
 * 提问卡：宿主里某个工具要问用户几个问题才能继续。
 *
 * 逐题渲染（header / question / options），multiSelect 时多选、否则单选；每题还带一个
 * 自定义输入框。提交时**每题恰好一条答案** `{ selected: string[], custom?: string }`，
 * 由页面调 api.respondQuestion(card, answers)。
 */
import { QuestionCard, QuestionItem, QuestionOption } from '../model/Session';
import { Theme } from '../common/Theme';
import { Icons } from '../common/Icons';

@Component
export struct QuestionCardView {
  @Prop card: QuestionCard = {
    rpcId: '',
    sessionId: '',
    questions: [],
    resolved: false
  };

  /** 每题已选的 option id（单选时长度恒为 0 或 1）。 */
  @State selected: string[][] = [];
  /** 每题的自定义文本。 */
  @State customs: string[] = [];

  /** 用户提交：answers 已是协议要求的 Object[] 形状。 */
  onSubmit: (answers: Object[]) => void = () => {
  };

  aboutToAppear(): void {
    const sel: string[][] = [];
    const cus: string[] = [];
    for (let i = 0; i < this.card.questions.length; i++) {
      const empty: string[] = [];
      sel.push(empty);
      cus.push('');
    }
    this.selected = sel;
    this.customs = cus;
  }

  private isPicked(qIndex: number, optionId: string): boolean {
    if (qIndex < 0 || qIndex >= this.selected.length) {
      return false;
    }
    return this.selected[qIndex].indexOf(optionId) >= 0;
  }

  /** 点一个选项：多选切换，单选独占。整体替换外层数组才触发刷新。 */
  private pick(qIndex: number, optionId: string, multi: boolean): void {
    const next: string[][] = [];
    for (let i = 0; i < this.selected.length; i++) {
      const row = this.selected[i];
      if (i !== qIndex) {
        next.push(row.slice());
        continue;
      }
      if (multi) {
        const row2: string[] = row.slice();
        const at = row2.indexOf(optionId);
        if (at >= 0) {
          row2.splice(at, 1);
        } else {
          row2.push(optionId);
        }
        next.push(row2);
      } else {
        if (row.length === 1 && row[0] === optionId) {
          const emptyRow: string[] = [];
          next.push(emptyRow);
        } else {
          next.push([optionId]);
        }
      }
    }
    this.selected = next;
  }

  private setCustom(qIndex: number, text: string): void {
    const next: string[] = this.customs.slice();
    if (qIndex >= 0 && qIndex < next.length) {
      next[qIndex] = text;
    }
    this.customs = next;
  }

  /** 组装协议答案：每题一条 { selected: string[], custom?: string }。 */
  private buildAnswers(): Object[] {
    const answers: Object[] = [];
    for (let i = 0; i < this.card.questions.length; i++) {
      const selected: Object[] = [];
      const picked = i < this.selected.length ? this.selected[i] : [];
      for (let k = 0; k < picked.length; k++) {
        selected.push(picked[k]);
      }
      const rec: Record<string, Object> = { 'selected': selected };
      const custom = i < this.customs.length ? this.customs[i].trim() : '';
      if (custom.length > 0) {
        rec['custom'] = custom;
      }
      answers.push(rec);
    }
    return answers;
  }

  private optionColor(qIndex: number, optionId: string): ResourceColor {
    return this.isPicked(qIndex, optionId) ? Theme.stateBusinessTertiary : Theme.bgLayer3;
  }

  private optionTextColor(qIndex: number, optionId: string): ResourceColor {
    return this.isPicked(qIndex, optionId) ? Theme.labelPrimary : Theme.labelSecondary;
  }

  /**
   * 选项前的选择标记：多选画方框 + 勾，单选画圆点；勾选/选中用 Theme.brandPrimary。
   * 不再用「☑/☐/◉/○」字形（换字体会走形，也给不了无障碍语义）。
   */
  @Builder
  optionMarker(qIndex: number, optionId: string, multi: boolean) {
    if (multi) {
      Row() {
        if (this.isPicked(qIndex, optionId)) {
          SymbolGlyph(Icons.check)
            .fontSize(Theme.fontTiny)
            .fontColor([Theme.labelOnColor])
        }
      }
      .width(Theme.iconSizeSm)
      .height(Theme.iconSizeSm)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.radiusSm)
      .backgroundColor(this.isPicked(qIndex, optionId) ? Theme.brandPrimary : Theme.bgLayer3)
      .border({ width: 1, color: this.isPicked(qIndex, optionId) ? Theme.brandPrimary : Theme.labelTertiary })
    } else {
      Circle()
        .width(Theme.iconSizeSm)
        .height(Theme.iconSizeSm)
        .fill(this.isPicked(qIndex, optionId) ? Theme.brandPrimary : Theme.bgLayer3)
        .stroke(this.isPicked(qIndex, optionId) ? Theme.brandPrimary : Theme.labelTertiary)
        .strokeWidth(1)
    }
  }

  @Builder
  questionBlock(q: QuestionItem, qIndex: number) {
    Column() {
      if (q.header.length > 0) {
        Text(q.header)
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
      }
      Text(q.question)
        .fontSize(Theme.fontBody)
        .fontColor(Theme.labelPrimary)
        .fontWeight(FontWeight.Medium)
        .width('100%')
        .margin({ top: q.header.length > 0 ? 4 : 0 })

      if (q.detail.length > 0) {
        Text(q.detail)
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelSecondary)
          .width('100%')
          .margin({ top: 4 })
      }

      if (q.multiSelect) {
        Text('可多选')
          .fontSize(Theme.fontTiny)
          .fontColor(Theme.labelTertiary)
          .width('100%')
          .margin({ top: 4 })
      }

      ForEach(q.options, (opt: QuestionOption, i: number) => {
        Row() {
          this.optionMarker(qIndex, opt.id, q.multiSelect)
          Text(opt.label)
            .fontSize(Theme.fontSmall)
            .fontColor(this.optionTextColor(qIndex, opt.id))
            .layoutWeight(1)
            .margin({ left: 8 })
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .backgroundColor(this.optionColor(qIndex, opt.id))
        .borderRadius(Theme.radiusMd)
        .margin({ top: 6 })
        .onClick(() => {
          this.pick(qIndex, opt.id, q.multiSelect);
        })
      }, (opt: QuestionOption, i: number) => `${qIndex}_${i}_${opt.id}_${opt.label}_${this.isPicked(qIndex, opt.id)}`)

      TextInput({ placeholder: '其他（可自己填）', text: qIndex < this.customs.length ? this.customs[qIndex] : '' })
        .fontSize(Theme.fontSmall)
        .fontColor(Theme.labelPrimary)
        .placeholderColor(Theme.labelTertiary)
        .backgroundColor(Theme.bgLayer3)
        .borderRadius(Theme.radiusMd)
        .height(38)
        .margin({ top: 6 })
        .onChange((value: string) => {
          this.setCustom(qIndex, value);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      Row() {
        SymbolGlyph(Icons.question)
          .fontSize(Theme.iconSizeSm)
          .fontColor([this.card.resolved ? Theme.labelTertiary : Theme.brandPrimary])
        Text('需要你回答')
          .fontSize(Theme.fontSmall)
          .fontColor(this.card.resolved ? Theme.labelTertiary : Theme.brandPrimary)
          .fontWeight(FontWeight.Medium)
          .margin({ left: 6 })
        Blank()
        if (this.card.resolved) {
          Text('已提交')
            .fontSize(Theme.fontTiny)
            .fontColor(Theme.labelTertiary)
        }
      }
      .width('100%')

      ForEach(this.card.questions, (q: QuestionItem, index: number) => {
        this.questionBlock(q, index)
      }, (q: QuestionItem, index: number) => `${index}_${q.id}_${q.question.length}`)

      if (!this.card.resolved) {
        Button('提交')
          .fontSize(Theme.fontSmall)
          .fontColor(Theme.labelOnColor)
          .backgroundColor(Theme.brandPrimary)
          .height(36)
          .width('100%')
          .margin({ top: 12 })
          .onClick(() => {
            this.onSubmit(this.buildAnswers());
          })
      }
    }
    .width('100%')
    .padding(Theme.gap)
    .backgroundColor(this.card.resolved ? Theme.bgLayer2 : Theme.bgLayer1)
    .borderRadius(Theme.radiusLg)
    .border({ width: 1, color: this.card.resolved ? Theme.borderL2 : Theme.stateBusinessTertiary })
    .margin({ left: Theme.gutter, right: Theme.gutter, top: 4, bottom: 4 })
    .opacity(this.card.resolved ? 0.7 : 1)
  }
}