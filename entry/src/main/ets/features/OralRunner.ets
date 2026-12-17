import { C, W, alpha, ORAL_GREEN } from '../design/Theme';
import { Mascot } from '../components/Mascot';
import { dateKey } from '../domain/Dates';
import { InkPoint } from '../domain/OralInk';
import { OralQuestion } from '../domain/OralMath';
import { SFXEngine } from '../services/Audio';
import { fetchOralQuestions } from '../services/OralApi';
import { OralAudio, oralMusicOn } from '../services/OralAudio';
import { Haptics } from '../services/Feedback';
import { LearnerStore } from '../stores/LearnerStore';
import { OralHistory, OralRecord, OralResponse } from '../stores/OralHistory';
import { OralPad, PadMode } from './OralPad';
import { OralResult } from './OralResult';
import { OralSound } from './OralSound';
import { AppRoute, Router } from './Router';

type OralPhase = 'loading' | 'failed' | 'ready' | 'go' | 'writing' | 'correct' | 'retry' | 'done';

@ComponentV2
export struct OralRunner {
  @Require @Param route: AppRoute;
  @Local questions: OralQuestion[] = [];
  @Local index: number = 0;
  @Local phase: OralPhase = 'ready';
  @Local mode: PadMode = 'ink';
  @Local value: string = '';
  @Local elapsedMs: number = 0;
  @Local quitting: boolean = false;
  @Local soundOpen: boolean = false;
  @Local hidden: boolean = false;
  @Local streak: number = 0;
  @Local result: OralRecord | null = null;
  @Local pageWidth: number = 380;
  @Local pageHeight: number = 750;
  private learnerId: string = '';
  private beforeDraft: PadMode = 'ink';
  private answers: OralResponse[] = [];
  private music: OralAudio = new OralAudio();
  private showGuide: boolean = false;
  private guideCanvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private guideTimer: number = -1;
  private requestId: number = 0;
  private startedAt: number = 0;
  private pausedAt: number = 0;
  private clock: number = -1;
  private transitionTimer: number = -1;
  private unsubscribeBack: () => void = () => {};

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => this.back());
    SFXEngine.shared.warmUp();
    this.start();
  }

  aboutToDisappear(): void {
    this.requestId++;
    this.stopTimers();
    this.unsubscribeBack();
  }

  private stopTimers(): void {
    clearInterval(this.clock);
    clearInterval(this.guideTimer);
    clearTimeout(this.transitionTimer);
    this.clock = -1;
    this.music.setActive(false);
  }

  private async start(): Promise<void> {
    if (this.phase === 'loading') {
      return;
    }
    this.stopTimers();
    const request = ++this.requestId;
    this.phase = 'loading';
    this.questions = [];
    this.index = 0;
    this.answers = [];
    this.result = null;
    this.pausedAt = 0;
    this.elapsedMs = 0;
    this.value = '';
    this.streak = 0;
    this.mode = 'ink';
    try {
      const questions = await fetchOralQuestions(this.route.itemId, this.route.questionCount);
      if (request !== this.requestId || LearnerStore.shared.activeId !== this.learnerId ||
        Router.shared.top?.name !== 'oralRun' || Router.shared.top?.itemId !== this.route.itemId) {
        return;
      }
      this.questions = questions;
    } catch (e) {
      if (request === this.requestId) {
        this.phase = 'failed';
      }
      return;
    }
    this.showGuide = !this.current.operator && !OralHistory.lastStarted(this.learnerId);
    try {
      OralHistory.markStarted(this.learnerId, this.route.itemId, this.route.questionCount,
        this.route.oralTitle, this.route.oralBook);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '未能保存上次练习位置' });
    }
    this.phase = 'ready';
    this.transitionTimer = setTimeout(() => {
      clearInterval(this.guideTimer);
      this.phase = 'go';
      SFXEngine.shared.play('progressTick');
      this.transitionTimer = setTimeout(() => {
        this.phase = 'writing';
        this.startedAt = Date.now();
        this.clock = setInterval(() => {
          if (!this.paused) {
            this.elapsedMs = Date.now() - this.startedAt;
          }
        }, 250);
        this.syncActivity();
      }, 600);
    }, this.showGuide ? 1600 : 820);
  }

  private demonstrateInk(): void {
    if (this.phase !== 'ready') {
      return;
    }
    const c = this.guideCanvas;
    c.lineCap = 'round';
    c.lineJoin = 'round';
    c.lineWidth = 7;
    c.strokeStyle = C.tone('oral_ink');
    c.setLineDash([255, 255]);
    const start = Date.now();
    clearInterval(this.guideTimer);
    this.guideTimer = setInterval(() => {
      c.clearRect(0, 0, c.width, c.height);
      c.lineDashOffset = Math.max(0, 255 - (Date.now() - start) * 0.21);
      c.beginPath();
      c.moveTo(21, 38);
      c.bezierCurveTo(31, -10, 119, 9, 73, 56);
      c.lineTo(19, 108);
      c.lineTo(95, 108);
      c.stroke();
    }, 32);
  }

  private get paused(): boolean {
    return this.quitting || this.soundOpen || this.hidden;
  }

  private syncActivity(): void {
    if (this.clock < 0) {
      return;
    }
    // 暂停原因可能重叠，例如在声音菜单打开时切到后台。
    if (this.paused && this.pausedAt === 0) {
      this.pausedAt = Date.now();
      this.elapsedMs = this.pausedAt - this.startedAt;
    } else if (!this.paused && this.pausedAt !== 0) {
      this.startedAt += Date.now() - this.pausedAt;
      this.pausedAt = 0;
    }
    this.music.setActive(!this.paused && oralMusicOn());
  }

  private back(): boolean {
    if (Router.shared.top?.name !== 'oralRun' || this.phase === 'done') {
      return false;
    }
    if (this.soundOpen) {
      return true;
    } else if (this.quitting) {
      this.quitting = false;
      this.syncActivity();
    } else if (this.mode !== 'ink' && this.phase === 'writing') {
      this.mode = this.mode === 'draft' ? this.beforeDraft : 'ink';
    } else if (this.phase === 'writing') {
      this.quitting = true;
      this.syncActivity();
    } else if (this.phase === 'loading' || this.phase === 'failed' || this.phase === 'ready' || this.phase === 'go') {
      this.requestId++;
      this.stopTimers();
      return false;
    }
    return true;
  }

  private submit(value: string, ink: InkPoint[][]): void {
    if (this.phase !== 'writing' || this.paused || value.length === 0) {
      return;
    }
    const q = this.questions[this.index];
    this.value = value;
    if (q.answer !== value) {
      this.phase = 'retry';
      this.streak = 0;
      Haptics.wrong();
      SFXEngine.shared.play('wrong');
      this.transitionTimer = setTimeout(() => {
        this.value = '';
        this.phase = 'writing';
      }, 1050);
      return;
    }
    this.phase = 'correct';
    this.streak++;
    Haptics.correct();
    const milestone = this.streak % 5 === 0;
    SFXEngine.shared.play(milestone ? 'combo' : 'correct');
    if (this.index + 1 === this.questions.length) {
      this.stopClock();
    }
    this.transitionTimer = setTimeout(() => this.advance(value, ink), milestone ? 1050 : 720);
  }

  private stopClock(): void {
    clearInterval(this.clock);
    this.clock = -1;
    this.music.setActive(false);
    this.elapsedMs = Math.max(0, Date.now() - this.startedAt);
  }

  private advance(value: string, ink: InkPoint[][]): void {
    this.answers.push({ question: this.questions[this.index], value: value, ink: ink });
    if (this.index + 1 < this.questions.length) {
      this.index++;
      this.value = '';
      this.phase = 'writing';
      return;
    }
    this.phase = 'done';
    this.result = {
      topicId: this.route.itemId, title: this.route.oralTitle, book: this.route.oralBook,
      date: dateKey().replace(/-/g, '.'), elapsedMs: this.elapsedMs, answers: this.answers
    };
    try {
      OralHistory.save(this.learnerId, this.result);
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: '本次答题卡未能保存到练习记录' });
    }
    SFXEngine.shared.play('complete');
  }

  private skip(): void {
    if (this.phase !== 'writing' || this.paused) {
      return;
    }
    this.streak = 0;
    if (this.mode === 'draft') {
      this.mode = this.beforeDraft;
    }
    if (this.index + 1 === this.questions.length) {
      this.stopClock();
    }
    this.advance('', []);
  }

  private get shortScreen(): boolean {
    return this.pageHeight < 560;
  }

  private get current(): OralQuestion {
    return this.questions[this.index];
  }

  private get boxSize(): number {
    if (this.denominator) {
      return this.shortScreen ? 32 : 43;
    }
    return Math.min(this.shortScreen ? 45 : 70, this.pageWidth * (this.current.comparison ? 0.175 : 0.16));
  }

  private get denominator(): string {
    return this.current.right.startsWith('/') ? this.current.right.slice(1) : '';
  }

  private get fractionSize(): number {
    return this.shortScreen || this.pageWidth < 360 ? 19 : 24;
  }

  private get answerColor(): string {
    return this.phase === 'retry' ? '#F35C47' : ORAL_GREEN;
  }

  @Builder
  header() {
    Row({ space: 6 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(21).fontColor([C.tone('oral_ink')])
      }.width(44).height(44).onClick(() => Router.shared.handleBack()).accessibilityText('返回')
      Blank().layoutWeight(0.23)
      Text() {
        Span((this.index + 1).toString()).fontColor(C.tone('oral_ink')).fontWeight(W.medium)
        Span('/' + this.questions.length).fontColor(C.tone('oral_hint'))
      }.fontSize(16)
      Stack({ alignContent: Alignment.Start }) {
        Row().height(8).borderRadius(4).backgroundColor(ORAL_GREEN)
          .width(`${100 * (this.index + 1) / this.questions.length}%`)
          .animation({ duration: 240, curve: Curve.EaseOut })
      }.layoutWeight(1).height(8).borderRadius(4).backgroundColor(alpha(C.ink, 0.1))
      Text('跳过').fontSize(15).fontColor(C.tone('oral_hint')).textAlign(TextAlign.Center)
        .width(44).height(44).onClick(() => this.skip())
      Blank().layoutWeight(0.23)
      OralSound({ onMenuChange: (visible: boolean) => {
        this.soundOpen = visible;
        this.syncActivity();
      } }).enabled(this.phase === 'writing')
    }.width('100%').height(50).padding({ left: 3, right: 4 })
  }

  // 在构建器内部读取当前题，按值传入的字符串在连续同类题之间不会刷新。
  private expression(left: boolean): string {
    return left ? this.current.left : this.current.right;
  }

  @Builder
  operand(left: boolean) {
    if (this.expression(left).includes('/')) {
      Row({ space: 3 }) {
        ForEach(this.expression(left).split(/(\d+\/\d+)/), (piece: string) => {
          if (piece.includes('/')) {
            Column() {
              Text(piece.split('/')[0]).fontSize(this.fractionSize).fontWeight(W.medium).fontColor(C.tone('oral_ink'))
              Divider().strokeWidth(1.5).color(C.tone('oral_ink'))
              Text(piece.split('/')[1]).fontSize(this.fractionSize).fontWeight(W.medium).fontColor(C.tone('oral_ink'))
            }.width(this.fractionSize * 1.6)
          } else if (piece.trim().length > 0) {
            Text(piece.trim()).maxLines(1).minFontSize(12).maxFontSize(this.fractionSize + 5)
              .fontWeight(W.medium).fontColor(C.tone('oral_ink')).flexShrink(1)
          }
        }, (piece: string, i: number) => i.toString() + ':' + piece)
      }.flexShrink(1)
    } else {
      Text(this.expression(left)).fontWeight(W.medium).fontColor(C.tone('oral_ink')).maxLines(1)
        .minFontSize(12).maxFontSize(this.shortScreen ? 28 : 37).flexShrink(1)
    }
  }

  @Builder
  formula() {
    Row({ space: this.pageWidth < 360 ? 6 : 9 }) {
      if (this.current.left.length > 0) {
        this.operand(true)
      }
      if (!this.current.comparison && !this.current.inline) {
        Text('=').fontSize(this.shortScreen ? 21 : 25).fontWeight(W.bold).fontColor(ORAL_GREEN)
      }
      this.blank()
      if (this.current.right.length > 0 && !this.denominator) {
        this.operand(false)
      }
    }
    .width('100%').justifyContent(FlexAlign.Center)
    .padding({ left: 14, right: 14, top: this.shortScreen || this.current.hint ? 0 : Math.min(65, this.pageHeight * 0.078),
      bottom: this.shortScreen ? 6 : 16 })
    .accessibilityGroup(true).accessibilityText(this.current.left +
      (this.current.comparison ? '比大小' : (this.current.inline ? '' : '等于')) +
      (this.value || '问号') + this.current.right)
  }

  @Builder
  blank() {
    Column({ space: 3 }) {
      Stack() {
        Text(this.value || '?').fontWeight(this.value ? W.medium : W.bold)
          .fontColor(C.tone('oral_ink')).maxLines(1).textAlign(TextAlign.Center)
          .minFontSize(12).maxFontSize(this.shortScreen ? 29 : 40).width('100%')
        if (this.phase === 'correct') {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(this.boxSize * 0.78).fontWeight(W.bold)
            .fontColor([ORAL_GREEN]).translate({ y: this.boxSize * 0.18 })
        } else if (this.phase === 'retry') {
          Column().width('88%').height('88%').border({ width: 2.5, radius: 50, color: this.answerColor })
        }
      }
      .width(this.boxSize).height(this.boxSize)
      .backgroundColor(alpha(this.answerColor, 0.10))
      .border({ width: 2.5, color: alpha(this.answerColor, 0.30), radius: this.current.comparison ? 50 : 14 })
      .animation({ duration: 170 })
      if (this.denominator) {
        Divider().width(this.boxSize).strokeWidth(1.5).color(C.tone('oral_ink'))
        Text(this.denominator).fontSize(this.fractionSize).fontWeight(W.medium).fontColor(C.tone('oral_ink'))
      }
    }
  }

  private get nextQuestion(): OralQuestion {
    return this.questions[this.index + 1] ?? this.current;
  }

  @Builder
  preview() {
    Row({ space: 7 }) {
      Text(this.nextQuestion.left + (this.nextQuestion.comparison || this.nextQuestion.inline ? '' : ' ='))
        .minFontSize(10).maxFontSize(21).maxLines(1).flexShrink(1).fontColor(C.tone('oral_hint'))
      Column().width(30).height(30).backgroundColor(alpha(C.ink, 0.09))
        .border({ width: 1.5, color: alpha(C.ink, 0.18), radius: this.nextQuestion.comparison ? 18 : 6 })
      Text(this.nextQuestion.right).minFontSize(10).maxFontSize(21).maxLines(1).flexShrink(1)
        .fontColor(C.tone('oral_hint'))
    }.width('100%').height(58).justifyContent(FlexAlign.Center).opacity(0.36)
  }

  @Builder
  exercise() {
    Column() {
      this.header()
      if (this.current.hint) {
        Text(this.current.hint).fontSize(14).fontWeight(W.medium).fontColor(C.surface)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 }).backgroundColor(C.tone('oral_ink')).borderRadius(11)
          .margin({ top: this.shortScreen ? 0 : 12, bottom: 6 })
      }
      this.formula()
      Divider().width('83%').color(alpha(C.ink, 0.10))
      if (!this.shortScreen) {
        Column() {
          if (this.index + 1 < this.questions.length) {
            this.preview()
          }
        }.width('100%').height(72).justifyContent(FlexAlign.Center)
      }
      Column() {
        OralPad({
          mode: this.mode, paused: this.paused, locked: this.phase !== 'writing',
          operator: this.current.operator ?? false,
          comparison: this.current.comparison, digitCount: this.current.answer.length, questionNo: this.index,
          elapsedMs: this.elapsedMs, streak: this.phase === 'correct' && this.streak % 5 === 0 ? this.streak : 0,
          onPreview: (v: string) => { this.value = v; },
          onMode: (mode: PadMode) => {
            if (this.phase === 'writing' && !this.paused) {
              if (mode === 'draft') {
                this.beforeDraft = this.mode;
              }
              this.mode = this.mode === 'draft' ? this.beforeDraft : mode;
            }
          },
          onAnswer: (v: string, ink: InkPoint[][]) => this.submit(v, ink)
        })
      }
      .layoutWeight(1).width('100%')
      .padding({ left: 12, right: 12, bottom: this.shortScreen ? 8 : 28, top: this.shortScreen ? 4 : 0 })
    }
    .width('100%').height('100%')
    .hitTestBehavior(this.quitting ? HitTestMode.None : HitTestMode.Default)
    .accessibilityLevel(this.quitting || this.phase === 'ready' || this.phase === 'go' ? 'no-hide-descendants' : 'auto')
  }

  @Builder
  loadingPage() {
    Column({ space: 16 }) {
      Row() {
        Stack() {
          SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(21).fontColor([C.tone('oral_ink')])
        }.width(44).height(44).accessibilityText('返回').onClick(() => Router.shared.handleBack())
      }.width('100%')
      Blank()
      if (this.phase === 'loading') {
        LoadingProgress().width(36).height(36).color(ORAL_GREEN)
        Text('正在准备题目…').fontSize(16).fontColor(C.tone('oral_hint'))
      } else {
        Text('题目加载失败，请检查网络后重试').fontSize(16).fontColor(C.tone('oral_hint'))
        Button('重新加载').fontSize(16).fontWeight(W.bold).backgroundColor(ORAL_GREEN)
          .fontColor(Color.White).width(150).height(46).onClick(() => this.start())
      }
      Blank()
    }.width('100%').height('100%')
  }

  @Builder
  quitPage() {
    Column() {
      Mascot({ mood: 'think', sz: this.shortScreen ? 58 : 120, illustrated: false })
      Text('再坚持一下').fontSize(21).fontWeight(W.bold).fontColor(C.tone('oral_ink')).margin({ top: 10 })
      Text(`本次挑战还有 ${this.questions.length - this.index} 题就完成啦！`)
        .fontSize(16).fontColor(C.tone('oral_hint')).margin({ top: 5 })
      Button('继续练习', { type: ButtonType.Normal }).fontWeight(W.bold).fontSize(16)
        .width('74%').height(48).backgroundColor(ORAL_GREEN).borderRadius(13).fontColor(Color.White)
        .margin({ top: this.shortScreen ? 16 : 40 }).onClick(() => this.back())
      Button('退出', { type: ButtonType.Normal }).fontWeight(W.bold).fontSize(16)
        .width('74%').height(48).backgroundColor(C.tone('oral_paper')).borderRadius(13)
        .fontColor(C.tone('oral_ink')).margin({ top: 12 }).onClick(() => Router.shared.pop())
    }
    .width('100%').height('100%').backgroundColor(C.surface)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Stack() {
      if (this.phase === 'loading' || this.phase === 'failed') {
        this.loadingPage()
      } else if (this.result !== null) {
        OralResult({ record: this.result, onClose: () => Router.shared.pop(),
          onAgain: () => this.start() })
      } else if (this.questions.length > 0) {
        this.exercise()
        if (this.phase === 'ready' && this.showGuide) {
          Column() {
            Column({ space: 16 }) {
              Canvas(this.guideCanvas).width(112).height(122).onReady(() => this.demonstrateInk())
              Text('在这里手写答案').fontSize(17).fontWeight(W.bold).fontColor(C.tone('oral_ink'))
            }.width('92%').height('58%').justifyContent(FlexAlign.Center).backgroundColor(C.surface).borderRadius(19)
          }.width('100%').height('100%').justifyContent(FlexAlign.End).padding({ bottom: 28 })
            .backgroundColor('#7730333A').hitTestBehavior(HitTestMode.Block)
        } else if (this.phase === 'ready' || this.phase === 'go') {
          Text(this.phase === 'ready' ? 'Ready' : 'GO !')
            .fontSize(50).fontStyle(FontStyle.Italic).fontWeight(W.heavy).fontColor('#BEFFA9')
            .width('100%').height('100%').textAlign(TextAlign.Center).backgroundColor('#7730333A')
            .hitTestBehavior(HitTestMode.Block).expandSafeArea([SafeAreaType.SYSTEM])
        }
        if (this.quitting) {
          this.quitPage()
        }
      }
    }
    .width('100%').height('100%').backgroundColor(C.surface)
    .onAreaChange((_old: Area, area: Area) => {
      this.pageWidth = Number(area.width);
      this.pageHeight = Number(area.height);
    })
    .onVisibleAreaChange([0], (visible: boolean) => {
      this.hidden = !visible;
      this.syncActivity();
    })
  }
}
