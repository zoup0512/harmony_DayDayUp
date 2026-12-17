import { C, F, W, alpha, ORAL_GREEN } from '../design/Theme';
import { TitleBar } from '../components/Kit';
import { OralSound } from './OralSound';
import { OralPrintPreview } from './OralPrintPreview';
import { DEFAULT_ORAL_BOOK, ORAL_EDITIONS, ORAL_GRADES, ORAL_TERMS, OralTopic, OralUnit, oralBookTitle } from '../domain/OralMath';
import { Haptics } from '../services/Feedback';
import { fetchOralBook } from '../services/OralApi';
import { LearnerStore } from '../stores/LearnerStore';
import { ORAL_COUNTS, OralHistory, OralSelection } from '../stores/OralHistory';
import { AppRoute, Router } from './Router';

@ComponentV2
export struct OralPracticePage {
  @Local book: number = DEFAULT_ORAL_BOOK;
  @Local draftBook: number = DEFAULT_ORAL_BOOK;
  @Local units: OralUnit[] = [];
  @Local expanded: string = '';
  @Local lastTopic: string = '';
  @Local lastBook: number = -1;
  @Local count: number = 10;
  @Local picking: boolean = false;
  @Local loading: boolean = true;
  @Local failed: boolean = false;
  @Local printTitle: string = '';
  private counts: Map<string, number> = new Map<string, number>();
  private scroller: Scroller = new Scroller();
  private requestId: number = 0;
  private scrollTarget: string = '';
  private unsubscribe: () => void = () => {};
  private unsubscribeBack: () => void = () => {};

  aboutToAppear(): void {
    const last = OralHistory.lastStarted(LearnerStore.shared.activeId);
    if (last) {
      this.restore(last);
    }
    this.loadBook(this.lastBook >= 0 ? this.lastBook : DEFAULT_ORAL_BOOK);
    this.unsubscribe = Router.shared.onChange(() => {
      if (Router.shared.top?.name === 'oralPractice') {
        const recent = OralHistory.lastStarted(LearnerStore.shared.activeId);
        if (recent && (recent.topicId !== this.lastTopic || recent.book !== this.lastBook || recent.count !== this.count)) {
          this.restore(recent);
          if (this.lastBook !== this.book) {
            this.loadBook(this.lastBook);
          } else {
            this.selectTopic(recent.topicId);
          }
        }
      }
    });
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => {
      if (Router.shared.top?.name === 'oralPractice' && this.printTitle) {
        this.printTitle = '';
        return true;
      }
      return false;
    });
  }

  aboutToDisappear(): void {
    this.requestId++;
    this.unsubscribe();
    this.unsubscribeBack();
  }

  private restore(last: OralSelection): void {
    if (last.book >= ORAL_EDITIONS.length * 12) {
      return;
    }
    this.lastBook = last.book;
    this.lastTopic = last.topicId;
    this.counts.set(last.topicId, last.count);
  }

  private selectTopic(id: string): void {
    this.expanded = id;
    this.count = this.counts.get(id) ?? 10;
  }

  private async loadBook(index: number): Promise<void> {
    const request = ++this.requestId;
    this.book = index;
    this.failed = false;
    this.loading = true;
    this.units = [];
    this.scrollTarget = '';
    try {
      const result = await fetchOralBook(index);
      if (request !== this.requestId) {
        return;
      }
      const resume = this.lastBook === index && result.units.some((unit: OralUnit): boolean =>
        unit.topics.some((t: OralTopic): boolean => t.id === this.lastTopic));
      this.selectTopic(resume ? this.lastTopic : result.units[0]?.topics[0]?.id ?? '');
      this.scrollTarget = resume && this.lastTopic !== result.units[0].topics[0].id ? this.lastTopic : '';
      this.units = result.units;
    } catch (e) {
      if (request === this.requestId) {
        this.failed = true;
      }
    } finally {
      if (request === this.requestId) {
        this.loading = false;
      }
    }
  }

  private titleFor(topic: OralTopic): string {
    if (topic.title === '单元练习') {
      const unit = this.units.find((u: OralUnit): boolean => u.topics.some((t: OralTopic): boolean => t.id === topic.id));
      if (unit) {
        return unit.title + ' · 单元练习';
      }
    }
    return topic.title;
  }

  private choice(group: number): number {
    if (group === 0) {
      return Math.floor(this.draftBook % 12 / 2);
    }
    return group === 1 ? this.draftBook % 2 : Math.floor(this.draftBook / 12);
  }

  @Builder
  choices(group: number, label: string, items: string[]) {
    Text(label).fontColor(C.ink).fontSize(16).fontWeight(W.medium)
    GridRow({ columns: 3, gutter: 10 }) {
      ForEach(items, (item: string, i: number) => {
        GridCol() {
          Text(item).fontSize(15).fontWeight(W.medium).fontColor(C.tone('oral_ink'))
            .backgroundColor(this.choice(group) === i ? alpha(ORAL_GREEN, 0.16) : C.surface)
            .border({ width: 1, color: this.choice(group) === i ? Color.Transparent : alpha(C.ink, 0.10), radius: 12 })
            .width('100%').height(42).textAlign(TextAlign.Center)
            .accessibilityText(item + (this.choice(group) === i ? '，已选' : ''))
            .onClick(() => {
              const step = group === 0 ? 2 : (group === 1 ? 1 : 12);
              this.draftBook += (i - this.choice(group)) * step;
            })
        }
      }, (item: string) => item)
    }
  }

  @Builder
  bookPicker() {
    Column({ space: 12 }) {
      Row() {
        Text('设置年级').fontColor(C.ink).fontSize(19).fontWeight(W.bold).layoutWeight(1)
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([C.ink])
          .padding(8).backgroundColor(C.tone('oral_paper')).borderRadius(18)
          .accessibilityText('关闭').onClick(() => { this.picking = false; })
      }.width('100%')
      Scroll() {
        Column({ space: 12 }) {
          this.choices(0, '年级', ORAL_GRADES)
          this.choices(1, '学期', ORAL_TERMS)
          this.choices(2, '教材版本', ORAL_EDITIONS)
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).align(Alignment.Top)
      Button('确定', { type: ButtonType.Normal }).fontWeight(W.bold).fontSize(17)
        .height(52).width('100%').backgroundColor(ORAL_GREEN).fontColor(Color.White).borderRadius(14)
        .onClick(() => {
          this.picking = false;
          if (this.draftBook !== this.book || this.units.length === 0) {
            this.loadBook(this.draftBook);
          }
        })
    }.padding({ left: 18, right: 18, bottom: 20, top: 10 }).height('100%')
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
              this.counts.set(topic.id, n);
            })
        }, (n: number) => n.toString())
      }.width('100%')
      Row({ space: 12 }) {
        Button('打印', { type: ButtonType.Normal })
          .fontSize(16).fontColor(C.tone('oral_ink')).backgroundColor(C.tone('oral_paper'))
          .height(48).borderRadius(13).layoutWeight(1)
          .onClick(() => { this.printTitle = this.titleFor(topic); })
        Button('开始练习', { type: ButtonType.Normal }).fontSize(16).fontWeight(W.bold)
          .fontColor(Color.White).backgroundColor(ORAL_GREEN)
          .height(48).borderRadius(13).layoutWeight(1.9)
          .onClick(() => {
            Haptics.tap();
            Router.shared.push(AppRoute.oralRun(topic.id, this.count, this.titleFor(topic), this.book));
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
          if (this.lastBook === this.book && this.lastTopic === topic.id) {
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
        this.selectTopic(this.expanded === topic.id ? '' : topic.id);
      })
      if (this.expanded === topic.id) {
        this.controls(topic)
      }
    }
    .width('100%').padding({ top: 17, bottom: 17 })
    .onAreaChange((_old: Area, area: Area) => {
      if (this.scrollTarget === topic.id) {
        this.scrollTarget = '';
        const rect = this.getUIContext().getComponentUtils().getRectangleById('oral-directory');
        const y = Number(area.globalPosition.y) - this.getUIContext().px2vp(rect.windowOffset.y);
        this.scroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, y - 10) });
      }
    })
  }

  @Builder
  unitCard(unit: OralUnit) {
    Column() {
      Row({ space: 12 }) {
        Column().width(5).height(13).backgroundColor(ORAL_GREEN)
        Text(unit.title).fontSize(16).fontWeight(W.bold).fontColor(C.tone('oral_unit')).layoutWeight(1)
      }.width('100%').padding({ top: 17 })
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

  @Builder
  directory() {
    Column() {
      TitleBar({ title: '口算练习', sideWidth: 88, barColor: C.tone('oral_paper'), onBack: () => Router.shared.pop() }) {
        OralSound()
        Stack() {
          SymbolGlyph($r('sys.symbol.clock')).fontSize(21).fontColor([C.tone('oral_ink')])
        }.width(44).height(44).accessibilityText('练习记录')
        .onClick(() => Router.shared.push(new AppRoute('oralHistory')))
      }
      Row() {
        Row({ space: 4 }) {
          Text(oralBookTitle(this.book)).fontSize(13).fontColor(C.tone('oral_hint'))
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(10).fontColor([C.tone('oral_hint')])
        }
        .padding({ left: 24, right: 12 }).height(42).accessibilityGroup(true)
        .onClick(() => {
          this.draftBook = this.book;
          this.picking = true;
        })
        .bindSheet(this.picking, this.bookPicker(), {
          height: 652, dragBar: false, backgroundColor: C.surface,
          onDisappear: () => { this.picking = false; }
        })
      }.width('100%')
      if (this.loading) {
        Column({ space: 12 }) {
          LoadingProgress().width(30).height(30).color(ORAL_GREEN)
          Text('页面加载中').fontColor(C.tone('oral_hint')).fontSize(15)
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.units.length === 0) {
        Column({ space: 14 }) {
          Text(this.failed ? '无法获取口算目录，请检查网络连接' : '暂无知识点')
            .fontColor(C.tone('oral_hint')).fontSize(15)
          Button('点击重试').fontSize(15).backgroundColor(alpha(ORAL_GREEN, 0.15))
            .fontColor(C.tone('oral_unit')).onClick(() => this.loadBook(this.book))
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        Scroll(this.scroller) {
          Column({ space: 11 }) {
            ForEach(this.units, (unit: OralUnit) => {
              this.unitCard(unit)
            }, (unit: OralUnit) => this.book + '-' + unit.topics[0].id)
          }.width('100%').padding({ left: 12, right: 12, bottom: 20 })
        }.id('oral-directory').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
      }
    }.width('100%').height('100%').backgroundColor(C.tone('oral_paper'))
    .accessibilityLevel(this.printTitle ? 'no-hide-descendants' : 'auto')
    .hitTestBehavior(this.printTitle ? HitTestMode.None : HitTestMode.Default)
  }

  build() {
    Stack() {
      this.directory()
      if (this.printTitle.length > 0) {
        OralPrintPreview({ topic: this.expanded, sheetTitle: this.printTitle, count: this.count,
          grade: Math.floor(this.book % 12 / 2) + 1,
          onClose: () => { this.printTitle = ''; } })
      }
    }.width('100%').height('100%')
  }
}
