import { C, F, W, alpha, ORAL_GREEN } from '../design/Theme';
import { TitleBar } from '../components/Kit';
import { Mascot } from '../components/Mascot';
import { InkPoint } from '../domain/OralInk';
import { LearnerStore } from '../stores/LearnerStore';
import { OralHistory, OralRecord, OralResponse, oralAccuracy, oralTime, oralTopicTitle } from '../stores/OralHistory';
import { AppRoute, Router } from './Router';

@ComponentV2
export struct OralResult {
  @Require @Param record: OralRecord;
  @Param handwriting: InkPoint[][][] = [];
  @Event onAgain: () => void = () => {};
  @Event onClose: () => void = () => {};

  // 将本轮答题时的笔画等比缩到答题卡的格子里。
  private thumbnail(strokes: InkPoint[][]): string {
    let left = Infinity;
    let right = -Infinity;
    let top = Infinity;
    let bottom = -Infinity;
    for (const line of strokes) {
      for (const p of line) {
        left = Math.min(left, p.x);
        right = Math.max(right, p.x);
        top = Math.min(top, p.y);
        bottom = Math.max(bottom, p.y);
      }
    }
    const px = this.getUIContext().vp2px(1);
    const scale = Math.min(26 / Math.max(1, right - left), 19 / Math.max(1, bottom - top));
    const path: string[] = [];
    for (const line of strokes) {
      for (let i = 0; i < line.length; i++) {
        const x = (15 + (line[i].x - (left + right) / 2) * scale) * px;
        const y = (11 + (line[i].y - (top + bottom) / 2) * scale) * px;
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
  answer(a: OralResponse, i: number) {
    Column() {
      Row({ space: 3 }) {
        Text(a.question.left + (a.question.comparison ? '' : ' ='))
          .maxLines(1).minFontSize(9).maxFontSize(16).fontWeight(W.medium).fontColor(C.tone('oral_ink')).flexShrink(1)
        Stack() {
          if (this.handwriting[i]?.length > 0) {
            Path().commands(this.thumbnail(this.handwriting[i])).width(30).height(23)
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
        .width(a.value.length > 3 || a.question.answer.length > 3 ? 36 : 30).height(27)
        .backgroundColor(C.tone('oral_paper')).borderRadius(5)
        if (a.question.right.length > 0) {
          Text(a.question.right).fontSize(15).fontWeight(W.medium).fontColor(C.tone('oral_ink'))
        }
      }.width('100%').justifyContent(FlexAlign.Center)
      if (a.value === '') {
        Text('已跳过').fontSize(10).fontColor(C.tone('option_wrong_ink'))
      }
    }
    .width('100%').height(50).justifyContent(FlexAlign.Center).accessibilityGroup(true)
    .accessibilityText(a.question.left + (a.question.comparison ? '' : '等于') + a.question.answer +
      a.question.right + (a.value ? '，正确' : '，已跳过'))
  }

  @Builder
  card() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        Text(LearnerStore.shared.active.name).fontSize(15).fontColor(C.tone('oral_hint')).maxLines(1)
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
          ForEach(this.record.answers, (a: OralResponse, i: number) => {
            GridCol() {
              this.answer(a, i)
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
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 14 }) {
        Scroll() {
          this.card()
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
        Button('再练一次', { type: ButtonType.Normal }).fontSize(17).fontWeight(W.bold)
          .width('100%').height(54).backgroundColor(ORAL_GREEN).fontColor(Color.White)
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
  private unsubscribe: () => void = () => {};
  private unsubscribeBack: () => void = () => {};

  aboutToAppear(): void {
    this.records = OralHistory.read(LearnerStore.shared.activeId);
    this.unsubscribe = Router.shared.onChange(() => {
      if (Router.shared.top?.name === 'oralHistory') {
        this.records = OralHistory.read(LearnerStore.shared.activeId);
      }
    });
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => {
      if (Router.shared.top?.name !== 'oralHistory' || this.selected === null) {
        return false;
      }
      this.selected = null;
      return true;
    });
  }

  aboutToDisappear(): void {
    this.unsubscribe();
    this.unsubscribeBack();
  }

  private repeat(record: OralRecord): void {
    this.selected = null;
    Router.shared.push(AppRoute.oralRun(record.topicId, record.answers.length));
  }

  build() {
    Column() {
      if (this.selected !== null) {
        OralResult({ record: this.selected, onClose: () => { this.selected = null; },
          onAgain: () => this.repeat(this.selected as OralRecord) })
      } else {
        TitleBar({ title: '练习记录', barColor: C.tone('oral_paper'), onBack: () => Router.shared.pop() })
        if (this.records.length === 0) {
          Text('完成一次口算练习后，就能在这里查看答题卡')
            .fontSize(15).fontColor(C.tone('oral_hint')).textAlign(TextAlign.Center)
            .layoutWeight(1).padding(24)
        } else {
          Scroll() {
            Column({ space: 10 }) {
              ForEach(this.records, (r: OralRecord) => {
                Row({ space: 12 }) {
                  Column({ space: 6 }) {
                    Text(oralTopicTitle(r.topicId)).fontSize(17).fontWeight(W.bold).fontColor(C.tone('oral_ink'))
                    Text(`${r.date}    ${r.answers.length} 题    用时 ${oralTime(r.elapsedMs)}`)
                      .fontSize(13).fontColor(C.tone('oral_hint'))
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Text(oralAccuracy(r)).fontSize(17).fontColor(C.tone('oral_unit')).fontWeight(W.bold)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([C.tone('oral_hint')])
                }.width('100%').padding(16).borderRadius(15).backgroundColor(C.surface)
                .onClick(() => { this.selected = r; })
              }, (r: OralRecord, i: number) => `${i}-${r.topicId}-${r.date}-${r.elapsedMs}`)
            }.width('100%').padding(14)
          }.layoutWeight(1).align(Alignment.Top)
        }
      }
    }.width('100%').height('100%').backgroundColor(C.tone('oral_paper'))
  }
}
