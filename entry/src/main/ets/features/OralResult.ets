import { C, F, W, alpha, mix, ORAL_GREEN, CONTENT_MAX_W } from '../design/Theme';
import { ChunkyButton, DuoIcon, ModalCard, TitleBar } from '../components/Kit';
import { Mascot } from '../components/Mascot';
import { dateString } from '../domain/Dates';
import { InkBounds, InkPoint } from '../domain/OralInk';
import { oralBookIndex, oralTopicTitle } from '../domain/OralMath';
import { ParentLock } from '../services/ParentLock';
import { LearnerStore } from '../stores/LearnerStore';
import { OralHistory, OralRecord, OralResponse, oralAccuracy, oralTime } from '../stores/OralHistory';
import { ParentGate } from './Family';
import { AppRoute, Router } from './Router';

@ComponentV2
export struct OralResult {
  @Require @Param record: OralRecord;
  @Event onAgain: () => void = () => {};
  @Event onClose: () => void = () => {};
  @Local learnerName: string = '';
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    this.learnerName = LearnerStore.shared.active.name;
    this.unsubscribe = LearnerStore.shared.onChange(() => {
      this.learnerName = LearnerStore.shared.active.name;
    });
  }

  aboutToDisappear(): void {
    this.unsubscribe();
  }

  private thumbnail(strokes: InkPoint[][]): string {
    const box = new InkBounds(strokes);
    const px = this.getUIContext().vp2px(1);
    const scale = Math.min(26 / Math.max(1, box.width), 19 / Math.max(1, box.height));
    const path: string[] = [];
    for (const line of strokes) {
      for (let i = 0; i < line.length; i++) {
        const x = (15 + (line[i].x - (box.left + box.right) / 2) * scale) * px;
        const y = (11 + (line[i].y - (box.top + box.bottom) / 2) * scale) * px;
        path.push(`${i === 0 ? 'M' : 'L'}${x.toFixed(1)} ${y.toFixed(1)}`);
      }
    }
    return path.join(' ');
  }

  @Builder
  stat(value: string, label: string, accent: boolean = false) {
    Column({ space: 4 }) {
      Text(value).fontSize(16).fontWeight(W.bold).fontColor(accent ? ORAL_GREEN : C.tone('oral_ink'))
        .maxLines(1).minFontSize(11).maxFontSize(16)
      Text(label).fontSize(12).fontColor(C.tone('oral_hint'))
    }.layoutWeight(1)
  }

  @Builder
  answer(a: OralResponse) {
    Column() {
      if (a.question.hint) {
        Text(a.question.hint).fontSize(11).fontColor(C.tone('oral_hint'))
      }
      Row({ space: 3 }) {
        if (a.question.left.length > 0) {
          Text(a.question.left + (a.question.comparison || a.question.inline ? '' : ' ='))
            .maxLines(1).minFontSize(10).maxFontSize(16).fontWeight(W.medium).fontColor(C.tone('oral_ink')).flexShrink(1)
        }
        Stack() {
          if (a.ink && a.ink.length > 0) {
            Path().commands(this.thumbnail(a.ink)).width(30).height(23)
              .stroke(C.tone('oral_hint')).strokeWidth(0.9).fill(Color.Transparent)
              .strokeLineJoin(LineJoinStyle.Round).strokeLineCap(LineCapStyle.Round)
          } else {
            Text(a.value || a.question.answer).minFontSize(10).maxFontSize(16).maxLines(1)
              .fontColor(a.value ? C.tone('oral_ink') : C.tone('option_wrong_ink'))
          }
          if (a.value === a.question.answer) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(23).fontWeight(W.bold)
              .fontColor([ORAL_GREEN]).translate({ y: 11 })
          }
        }
        .width(a.question.answer.length > 3 ? 48 : 30).height(27)
        .backgroundColor(C.tone('oral_paper')).borderRadius(5)
        if (a.question.right.length > 0) {
          Text(a.question.right).maxLines(1).minFontSize(10).maxFontSize(16).fontWeight(W.medium)
            .fontColor(C.tone('oral_ink')).flexShrink(1)
        }
      }.width('100%').justifyContent(FlexAlign.Center)
      if (a.value === '') {
        Text('已跳过').fontSize(10).fontColor(C.tone('option_wrong_ink'))
      }
    }
    .width('100%').height(a.question.hint ? 66 : 50).justifyContent(FlexAlign.Center).accessibilityGroup(true)
    .accessibilityText((a.question.hint ?? '') + a.question.left +
      (a.question.comparison || a.question.inline ? '' : '等于') + a.question.answer +
      a.question.right + (a.value ? '，正确' : '，已跳过'))
  }

  @Builder
  card() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        Text(this.learnerName).fontSize(15).fontColor(C.tone('oral_hint')).maxLines(1)
        Text(oralAccuracy(this.record) === '100%' ? '全对，太厉害了！' : '练习完成，继续加油！')
          .fontSize(F.heading).fontWeight(W.bold).fontColor(C.tone('oral_ink')).margin({ top: 6 })
        Row() {
          this.stat(oralAccuracy(this.record), '正确率', true)
          Divider().vertical(true).height(17).color(alpha(C.ink, 0.09))
          this.stat(this.record.answers.length.toString(), '总题数')
          this.stat(oralTime(this.record.elapsedMs), '总用时')
          this.stat((this.record.elapsedMs / 1000 / this.record.answers.length).toFixed(1) + 's', '每题用时')
        }
        .width('100%').height(78).backgroundColor(C.tone('oral_paper')).borderRadius(15)
        .padding({ left: 8, right: 8 }).margin({ top: 28, bottom: 36 })
        Row({ space: 12 }) {
          Column().width(5).height(15).borderRadius(3).backgroundColor(ORAL_GREEN)
          Text('答题卡').fontSize(18).fontWeight(W.bold).fontColor(C.tone('oral_ink')).layoutWeight(1)
          Text(this.record.date).fontSize(13).fontColor(C.tone('oral_hint'))
        }.width('100%').margin({ bottom: 14 })
        GridRow({ columns: 2, gutter: { x: 10, y: 2 } }) {
          ForEach(this.record.answers, (a: OralResponse) => {
            GridCol({ span: a.question.left.length + a.question.right.length > 14 ? 2 : 1 }) {
              this.answer(a)
            }
          }, (_a: OralResponse, i: number) => i.toString())
        }
      }
      .width('100%').padding({ top: 78, left: 16, right: 16, bottom: 20 })
      .backgroundColor(C.surface).borderRadius(20).margin({ top: 40 })

      Stack() {
        Mascot({ mood: 'proud', sz: 88, illustrated: false, still: true })
      }.width(100).height(100).borderRadius(50).backgroundColor('#A9D5D8').clip(true)
    }
    .constraintSize({ maxWidth: CONTENT_MAX_W }).width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 14 }) {
        Scroll() {
          this.card()
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
        Button('再练一次', { type: ButtonType.Normal }).fontSize(17).fontWeight(W.bold)
          .constraintSize({ maxWidth: CONTENT_MAX_W }).width('100%').height(54)
          .backgroundColor(ORAL_GREEN).fontColor(Color.White)
          .borderRadius(14).onClick(() => this.onAgain())
      }
      .width('100%').height('100%').padding({ left: 16, right: 16, top: 14, bottom: 20 })
      Stack() {
        SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(22).fontColor([C.tone('oral_ink')])
      }.width(44).height(44).accessibilityText('返回').onClick(() => this.onClose())
    }.width('100%').height('100%').backgroundColor(C.tone('oral_paper'))
  }
}

@ComponentV2
export struct OralHistoryPage {
  @Local records: OralRecord[] = [];
  @Local selected: OralRecord | null = null;
  @Local managing: boolean = false;
  @Local marked: number[] = [];
  @Local confirming: boolean = false;
  @Local gateReason: string = '';
  private gateAction: (() => void) | null = null;
  private learnerId: string = '';
  private unsubscribe: () => void = () => {};
  private unsubscribeBack: () => void = () => {};

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    this.records = OralHistory.read(this.learnerId);
    this.unsubscribe = Router.shared.onChange(() => {
      if (Router.shared.top?.name === 'oralHistory') {
        this.records = OralHistory.read(this.learnerId);
      }
    });
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => this.back());
  }

  aboutToDisappear(): void {
    this.unsubscribe();
    this.unsubscribeBack();
  }

  private back(): boolean {
    if (Router.shared.top?.name !== 'oralHistory') {
      return false;
    }
    if (this.gateReason.length > 0) {
      this.gateAction = null;
      this.gateReason = '';
    } else if (this.confirming) {
      this.confirming = false;
    } else if (this.managing) {
      this.managing = false;
      this.marked = [];
    } else if (this.selected !== null) {
      this.selected = null;
    } else {
      return false;
    }
    return true;
  }

  private repeat(record: OralRecord): void {
    this.selected = null;
    Router.shared.push(AppRoute.oralRun(record.topicId, record.answers.length,
      record.title ?? oralTopicTitle(record.topicId), record.book ?? oralBookIndex(record.topicId)));
  }

  private guard(action: () => void): void {
    if (ParentLock.isUnlocked()) {
      action();
      return;
    }
    this.gateAction = action;
    this.gateReason = '删除练习记录需要家长确认';
  }

  private remove(): void {
    this.confirming = false;
    this.guard(() => {
      if (this.learnerId !== LearnerStore.shared.activeId || this.marked.length === 0) {
        return;
      }
      try {
        this.records = OralHistory.removeSelected(this.learnerId, this.records, this.marked);
      } catch (e) {
        this.records = OralHistory.read(this.learnerId);
        this.getUIContext().getPromptAction().showToast({ message: '未能删除，请重新选择练习记录' });
      }
      this.managing = false;
      this.marked = [];
    });
  }

  private open(index: number): void {
    if (!this.managing) {
      this.selected = this.records[index];
      return;
    }
    this.marked = this.marked.includes(index) ?
      this.marked.filter((i: number): boolean => i !== index) : this.marked.concat([index]);
  }

  private dayLabel(day: string): string {
    const key = day.replace(/\./g, '-');
    if (key === dateString(0)) {
      return '今天';
    }
    return key === dateString(-1) ? '昨天' : day;
  }

  @Builder
  recordTile(record: OralRecord, index: number) {
    Column({ space: 5 }) {
      Text(record.title ?? oralTopicTitle(record.topicId)).fontSize(16).fontWeight(W.bold)
        .fontColor(C.tone('oral_ink')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .height(44).width('100%').textAlign(TextAlign.Start)
      Text('正确率 ' + oralAccuracy(record)).fontSize(14).fontColor(C.tone('oral_ink'))
      Text('用时 ' + oralTime(record.elapsedMs)).fontSize(14).fontColor(C.tone('oral_ink'))
      Row({ space: 6 }) {
        Text(`共 ${record.answers.length} 题`).fontSize(13).fontColor(C.tone('oral_hint'))
        Blank()
        if (this.managing) {
          Stack() {
            if (this.marked.includes(index)) {
              SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([Color.White])
            }
          }
          .width(22).height(22).borderRadius(11)
          .backgroundColor(this.marked.includes(index) ? ORAL_GREEN : C.surface)
          .border({ width: 1, color: this.marked.includes(index) ? ORAL_GREEN : C.tone('oral_hint') })
        } else if (record.time) {
          Text(record.time).fontSize(13).fontColor(C.tone('oral_hint'))
        }
      }.width('100%').height(26).margin({ top: 16 })
    }
    .alignItems(HorizontalAlign.Start).width('100%').padding({ left: 12, right: 12, top: 12, bottom: 8 })
    .linearGradient({ angle: 180, colors: [[mix('#71DBF5', C.surface, 0.23), 0], [C.surface, 0.93]] })
    .border({ width: 2, radius: 15, color: this.marked.includes(index) ? ORAL_GREEN : Color.Transparent })
    .accessibilityGroup(true).accessibilitySelected(this.marked.includes(index))
    .onClick(() => this.open(index))
  }

  @Builder
  history() {
    Column() {
      TitleBar({ title: this.managing ? '选择练习记录' : '练习记录', barColor: C.tone('oral_paper'),
        onBack: () => Router.shared.handleBack() }) {
        if (this.managing) {
          Text('取消').fontSize(15).fontColor(C.tone('oral_hint')).padding(10).onClick(() => this.back())
        } else if (this.records.length > 0) {
          Stack() {
            DuoIcon({ name: 'trash', sz: 21, color: C.tone('oral_hint') })
          }.width(44).height(44).accessibilityText('删除练习记录')
          .onClick(() => this.guard(() => { this.managing = true; }))
        }
      }
      if (this.records.length === 0) {
        Text('完成一次口算练习后，就能在这里查看答题卡')
          .fontSize(15).fontColor(C.tone('oral_hint')).textAlign(TextAlign.Center)
          .layoutWeight(1).padding(24)
      } else {
        Scroll() {
          GridRow({ columns: 2, gutter: 12 }) {
            ForEach(this.records, (r: OralRecord, i: number) => {
              if (i === 0 || r.date !== this.records[i - 1].date) {
                GridCol({ span: 2 }) {
                  Text(this.dayLabel(r.date)).fontSize(14).fontWeight(W.medium)
                    .fontColor(C.tone('oral_hint')).margin({ top: 6 })
                }
              }
              GridCol() {
                this.recordTile(r, i)
              }
            }, (r: OralRecord, i: number) => `${i}-${r.topicId}-${r.date}-${r.time}-${r.elapsedMs}`)
          }.constraintSize({ maxWidth: CONTENT_MAX_W }).width('100%').padding(14)
        }.width('100%').layoutWeight(1).align(Alignment.Top)
        if (this.managing) {
          Button(this.marked.length > 0 ? `删除所选（${this.marked.length}）` : '删除所选', { type: ButtonType.Normal })
            .backgroundColor(C.danger).fontColor(Color.White).enabled(this.marked.length > 0)
            .width('90%').height(48).borderRadius(14).margin({ top: 8, bottom: 16 })
            .onClick(() => { this.confirming = true; })
        }
      }
    }
    .width('100%').height('100%')
    .accessibilityLevel(this.confirming || this.gateReason.length > 0 ? 'no-hide-descendants' : 'auto')
  }

  build() {
    Stack() {
      if (this.selected !== null) {
        OralResult({ record: this.selected, onClose: () => this.back(),
          onAgain: () => this.repeat(this.selected as OralRecord) })
      } else {
        this.history()
      }
      if (this.confirming) {
        ModalCard({ onBackdrop: () => this.back() }) {
          Text(`删除这 ${this.marked.length} 条练习记录？`)
            .fontSize(F.heading).fontWeight(W.heavy).fontColor(C.ink)
          Text('所选答题卡和手写笔迹将从本机永久删除。')
            .fontSize(F.caption).fontColor(C.inkMuted).textAlign(TextAlign.Center)
          ChunkyButton({ label: '确认删除', variant: 'danger', onTap: () => this.remove() })
          ChunkyButton({ label: '取消', variant: 'ghost', onTap: () => this.back() })
        }
      }
      if (this.gateReason.length > 0) {
        ParentGate({
          reason: this.gateReason,
          onUnlocked: () => {
            const action = this.gateAction;
            this.gateAction = null;
            this.gateReason = '';
            if (action !== null) {
              action();
            }
          },
          onCancel: () => this.back()
        })
      }
    }.width('100%').height('100%').backgroundColor(C.tone('oral_paper'))
  }
}
