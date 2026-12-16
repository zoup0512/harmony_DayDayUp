import { C, F, W, alpha, mix, ORAL_GREEN } from '../design/Theme';
import { TabHeader, TitleBar } from '../components/Kit';
import { MuteToggle } from '../components/Widgets';
import { DEFAULT_ORAL_BOOK, ORAL_BOOKS, OralBook, OralTopic, OralUnit, makeOralQuestions } from '../domain/OralMath';
import { Haptics } from '../services/Feedback';
import { printOralSheet } from '../services/OralPrint';
import { LearnerStore } from '../stores/LearnerStore';
import { ORAL_COUNTS, OralHistory, oralBookFor, oralTopicTitle } from '../stores/OralHistory';
import { AppRoute, Router } from './Router';

@ComponentV2
export struct ToolsTab {
  @Local collapsed: boolean = false;
  private scroller: Scroller = new Scroller();

  @Builder
  oralIcon() {
    Stack() {
      Row({ space: 2 }) {
        Text('+').fontSize(16).fontWeight(W.heavy).fontColor(Color.White)
        Text('−').fontSize(15).fontWeight(W.heavy).fontColor(Color.White)
      }.translate({ y: -4 })
      Path().commands(this.smile()).width(12).height(6)
        .stroke(Color.White).strokeWidth(2).strokeLineCap(LineCapStyle.Round)
        .fill(Color.Transparent).translate({ y: 6 })
    }
    .width(30).height(30).borderRadius(8)
    .linearGradient({ angle: 145, colors: [['#4EDFAA', 0], ['#10BD7C', 0.52], ['#31D697', 1]] })
  }

  private smile(): string {
    const p = this.getUIContext().vp2px(1);
    return `M ${p} ${p} Q ${6 * p} ${9 * p} ${11 * p} ${p}`;
  }

  build() {
    Column() {
      TabHeader({ title: '工具', collapsed: this.collapsed, transparent: true })
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          Text('专项练习').fontSize(F.body).fontWeight(W.medium).fontColor(C.tone('oral_hint'))
            .margin({ left: 4 })
          Row({ space: 12 }) {
            this.oralIcon()
            Column({ space: 3 }) {
              Text('口算练习').fontSize(16).fontWeight(W.bold).fontColor(C.tone('oral_ink'))
              Text('手写天天练').fontSize(13).fontColor(C.tone('oral_hint'))
            }
            .alignItems(HorizontalAlign.Start)
          }
          .padding({ left: 16, right: 10, top: 18, bottom: 18 })
          .constraintSize({ minWidth: 152, maxWidth: 240 }).width('48%')
          .borderRadius(16).backgroundColor(C.surface)
          .shadow({ radius: 18, offsetY: 3, color: '#080C1F29' })
          .accessibilityGroup(true).accessibilityText('口算练习，手写天天练')
          .onClick(() => {
            Haptics.tap();
            Router.shared.push(new AppRoute('oralPractice'));
          })
        }
        .alignItems(HorizontalAlign.Start).width('100%').padding(16)
      }
      .layoutWeight(1).width('100%').align(Alignment.Top)
      .onDidScroll(() => {
        this.collapsed = this.scroller.currentOffset().yOffset > 12;
      })
    }
    .width('100%').height('100%')
    .linearGradient({ angle: 168, colors: [[mix('#94C6FF', C.surface, 0.12), 0],
      [mix('#68F6D1', C.surface, 0.14), 0.13], [C.tone('oral_paper'), 0.33]] })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}

@ComponentV2
export struct OralPracticePage {
  @Local book: OralBook = DEFAULT_ORAL_BOOK;
  @Local expanded: string = DEFAULT_ORAL_BOOK.units[0].topics[0].id;
  @Local lastTopic: string = '';
  @Local count: number = 10;
  @Local picking: boolean = false;
  @Local printing: boolean = false;
  private scroller: Scroller = new Scroller();
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    const last = OralHistory.read(LearnerStore.shared.activeId)[0];
    if (last) {
      this.book = oralBookFor(last.topicId);
      this.lastTopic = last.topicId;
      this.expanded = last.topicId;
      this.count = last.answers.length;
    }
    this.unsubscribe = Router.shared.onChange(() => {
      if (Router.shared.top?.name === 'oralPractice') {
        this.lastTopic = OralHistory.read(LearnerStore.shared.activeId)[0]?.topicId ?? '';
      }
    });
  }

  aboutToDisappear(): void {
    this.unsubscribe();
  }

  private async printTopic(id: string): Promise<void> {
    if (this.printing) {
      return;
    }
    this.printing = true;
    try {
      await printOralSheet(oralTopicTitle(id), makeOralQuestions(id, this.count));
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '暂时无法打印，请检查系统打印服务' });
    } finally {
      this.printing = false;
    }
  }

  @Builder
  bookPicker() {
    Column({ space: 12 }) {
      Text('选择年级').fontColor(C.ink).fontSize(F.subhead).fontWeight(W.bold)
      Scroll() {
        GridRow({ columns: 2, gutter: 12 }) {
          ForEach(ORAL_BOOKS, (book: OralBook) => {
            GridCol() {
              Text(book.title).fontSize(15).fontWeight(W.medium)
                .fontColor(this.book.title === book.title ? C.tone('oral_unit') : C.ink)
                .backgroundColor(this.book.title === book.title ? alpha(ORAL_GREEN, 0.15) : C.tone('oral_paper'))
                .width('100%').height(50).textAlign(TextAlign.Center).borderRadius(12)
                .onClick(() => {
                  this.book = book;
                  this.expanded = book.units[0].topics[0].id;
                  this.picking = false;
                  this.scroller.scrollEdge(Edge.Top);
                })
            }
          }, (book: OralBook) => book.title)
        }
      }.layoutWeight(1).align(Alignment.Top)
    }.padding({ left: 16, right: 16, bottom: 16, top: 8 }).height('100%')
  }

  @Builder
  controls(topic: OralTopic) {
    Column({ space: 10 }) {
      Text('题目数量').fontSize(15).fontWeight(W.medium).fontColor(C.tone('oral_ink'))
      Row({ space: 8 }) {
        ForEach(ORAL_COUNTS, (n: number) => {
          Text(n.toString()).fontSize(16).fontColor(this.count === n ? C.tone('oral_ink') : C.tone('oral_hint'))
            .height(36).layoutWeight(1).textAlign(TextAlign.Center)
            .backgroundColor(this.count === n ? alpha('#54E98B', 0.2) : Color.Transparent)
            .border({ width: 1, radius: 11, color: this.count === n ? Color.Transparent : alpha(C.ink, 0.08) })
            .accessibilityText(`${n}题${this.count === n ? '，已选' : ''}`)
            .onClick(() => {
              this.count = n;
            })
        }, (n: number) => n.toString())
      }.width('100%')
      Row({ space: 12 }) {
        Button(this.printing ? '准备中' : '打印', { type: ButtonType.Normal })
          .fontSize(16).fontColor(C.tone('oral_ink')).backgroundColor(C.tone('oral_paper'))
          .height(48).borderRadius(13).layoutWeight(1).enabled(!this.printing)
          .onClick(() => this.printTopic(topic.id))
        Button('开始练习', { type: ButtonType.Normal }).fontSize(16).fontWeight(W.bold)
          .fontColor(Color.White).backgroundColor(ORAL_GREEN)
          .height(48).borderRadius(13).layoutWeight(1.9)
          .onClick(() => {
            Haptics.tap();
            Router.shared.push(AppRoute.oralRun(topic.id, this.count));
          })
      }.width('100%').margin({ top: 16, bottom: 4 })
    }.width('100%').alignItems(HorizontalAlign.Start).margin({ top: 22 })
  }

  @Builder
  topicRow(topic: OralTopic) {
    Column() {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text(topic.title).fontSize(18).fontWeight(W.bold).fontColor(C.tone('oral_ink')).flexShrink(1)
          if (this.lastTopic === topic.id) {
            Text('上次练习').fontColor(C.tone('oral_hint')).fontSize(12)
              .padding({ left: 5, right: 5, top: 2, bottom: 2 })
              .border({ width: 1, color: alpha(C.ink, 0.12), radius: 6 })
          }
          Blank()
          SymbolGlyph(this.expanded === topic.id ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
            .fontSize(14).fontWeight(W.bold).fontColor([C.tone('oral_ink')])
            .padding(6).backgroundColor(alpha(C.ink, 0.05)).borderRadius(20)
        }.width('100%')
        Text('例题：' + topic.example).fontColor(C.tone('oral_hint')).fontSize(13)
      }
      .width('100%').alignItems(HorizontalAlign.Start).accessibilityGroup(true)
      .onClick(() => {
        this.expanded = this.expanded === topic.id ? '' : topic.id;
      })
      if (this.expanded === topic.id) {
        this.controls(topic)
      }
    }
    .width('100%').padding({ top: 17, bottom: 17 })
  }

  @Builder
  unitCard(unit: OralUnit, index: number) {
    Column() {
      if (index !== 0 || unit.topics.length === 1) {
        Row({ space: 12 }) {
          Column().width(5).height(13).backgroundColor(ORAL_GREEN)
          Text(unit.title).fontSize(16).fontWeight(W.bold).fontColor(C.tone('oral_unit')).layoutWeight(1)
        }.width('100%').padding({ top: 17 })
      }
      Column() {
        ForEach(unit.topics, (topic: OralTopic, i: number) => {
          if (i > 0) {
            Divider().color(alpha(C.ink, 0.05))
          }
          this.topicRow(topic)
        }, (topic: OralTopic) => topic.id)
      }.padding({ left: 16, right: 16 })
    }.width('100%').backgroundColor(C.surface).borderRadius(16).clip(true)
  }

  build() {
    Column() {
      TitleBar({ title: '口算练习', sideWidth: 88, barColor: C.tone('oral_paper'), onBack: () => Router.shared.pop() }) {
        MuteToggle({ tint: C.tone('oral_ink') })
        Stack() {
          SymbolGlyph($r('sys.symbol.clock')).fontSize(21).fontColor([C.tone('oral_ink')])
        }.width(44).height(44).accessibilityText('练习记录')
        .onClick(() => Router.shared.push(new AppRoute('oralHistory')))
      }
      Row() {
        Row({ space: 4 }) {
          Text(this.book.title).fontSize(13).fontColor(C.tone('oral_hint'))
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(10).fontColor([C.tone('oral_hint')])
        }
        .padding({ left: 24, right: 12 }).height(42).accessibilityGroup(true)
        .onClick(() => { this.picking = true; })
        .bindSheet(this.picking, this.bookPicker(), {
          height: 480, dragBar: true, backgroundColor: C.surface,
          onDisappear: () => { this.picking = false; }
        })
      }.width('100%')
      Scroll(this.scroller) {
        Column({ space: 11 }) {
          ForEach(this.book.units, (unit: OralUnit, i: number) => {
            this.unitCard(unit, i)
          }, (unit: OralUnit) => unit.topics[0].id)
        }.width('100%').padding({ left: 12, right: 12, bottom: 20 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor(C.tone('oral_paper'))
  }
}
