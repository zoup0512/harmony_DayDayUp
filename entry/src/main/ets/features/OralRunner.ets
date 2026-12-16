import { C, W, alpha, ORAL_GREEN } from '../design/Theme';
import { MuteToggle } from '../components/Widgets';
import { Mascot } from '../components/Mascot';
import { dateKey } from '../domain/Dates';
import { InkPoint } from '../domain/OralInk';
import { makeOralQuestions, OralQuestion } from '../domain/OralMath';
import { SFXEngine } from '../services/Audio';
import { Haptics } from '../services/Feedback';
import { LearnerStore } from '../stores/LearnerStore';
import { OralHistory, OralRecord, OralResponse } from '../stores/OralHistory';
import { OralPad, PadMode } from './OralPad';
import { OralResult } from './OralResult';
import { AppRoute, Router } from './Router';

type OralPhase = 'ready' | 'go' | 'writing' | 'correct' | 'retry' | 'done';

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
  @Local streak: number = 0;
  @Local result: OralRecord | null = null;
  @Local pageWidth: number = 380;
  @Local pageHeight: number = 750;
  private learnerId: string = '';
  private answers: OralResponse[] = [];
  private handwriting: InkPoint[][][] = [];
  private startedAt: number = 0;
  private pausedAt: number = 0;
  private clock: number = -1;
  private transitionTimer: number = -1;
  private unsubscribeBack: () => void = () => {};

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => this.back());
    SFXEngine.shared.warmUp();
    const firstRound = !OralHistory.read(this.learnerId).some((r: OralRecord): boolean =>
      r.topicId === this.route.itemId);
    this.start(firstRound);
  }

  aboutToDisappear(): void {
    this.stopTimers();
    this.unsubscribeBack();
  }

  private stopTimers(): void {
    clearInterval(this.clock);
    clearTimeout(this.transitionTimer);
  }

  private start(firstRound: boolean): void {
    this.stopTimers();
    this.questions = makeOralQuestions(this.route.itemId, this.route.questionCount, firstRound);
    this.index = 0;
    this.answers = [];
    this.handwriting = [];
    this.result = null;
    this.elapsedMs = 0;
    this.value = '';
    this.streak = 0;
    this.mode = 'ink';
    this.phase = 'ready';
    this.transitionTimer = setTimeout(() => {
      this.phase = 'go';
      SFXEngine.shared.play('progressTick');
      this.transitionTimer = setTimeout(() => {
        this.phase = 'writing';
        this.startedAt = Date.now();
        this.clock = setInterval(() => {
          if (!this.quitting) {
            this.elapsedMs = Date.now() - this.startedAt;
          }
        }, 250);
      }, 600);
    }, 820);
  }

  private back(): boolean {
    if (Router.shared.top?.name !== 'oralRun' || this.phase === 'done') {
      return false;
    }
    if (this.quitting) {
      this.startedAt += Date.now() - this.pausedAt;
      this.quitting = false;
    } else if (this.mode !== 'ink' && this.phase === 'writing') {
      this.mode = 'ink';
    } else if (this.phase === 'writing') {
      this.pausedAt = Date.now();
      this.quitting = true;
    } else if (this.phase === 'ready' || this.phase === 'go') {
      this.stopTimers();
      return false;
    }
    return true;
  }

  private submit(value: string, ink: InkPoint[][]): void {
    if (this.phase !== 'writing' || this.quitting || value.length === 0) {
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
    this.elapsedMs = Math.max(0, Date.now() - this.startedAt);
  }

  private advance(value: string, ink: InkPoint[][]): void {
    this.answers.push({ question: this.questions[this.index], value: value });
    this.handwriting.push(ink);
    if (this.index + 1 < this.questions.length) {
      this.index++;
      this.value = '';
      this.phase = 'writing';
      return;
    }
    this.phase = 'done';
    this.result = {
      topicId: this.route.itemId, date: dateKey().replace(/-/g, '.'), elapsedMs: this.elapsedMs, answers: this.answers
    };
    try {
      OralHistory.save(this.learnerId, this.result);
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: '本次答题卡未能保存到练习记录' });
    }
    SFXEngine.shared.play('complete');
  }

  private skip(): void {
    if (this.phase !== 'writing' || this.quitting) {
      return;
    }
    this.streak = 0;
    if (this.mode === 'draft') {
      this.mode = 'ink';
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
    return Math.min(this.shortScreen ? 45 : 70, this.pageWidth * (this.current.comparison ? 0.175 : 0.16));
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
      MuteToggle({ tint: C.tone('oral_ink') })
    }.width('100%').height(50).padding({ left: 3, right: 4 })
  }

  @Builder
  formula() {
    Row({ space: this.pageWidth < 360 ? 6 : 9 }) {
      Text(this.current.left).fontWeight(W.medium).fontColor(C.tone('oral_ink')).maxLines(1)
        .minFontSize(14).maxFontSize(this.shortScreen ? 28 : 37).flexShrink(1)
      if (!this.current.comparison) {
        Text('=').fontSize(this.shortScreen ? 21 : 25).fontWeight(W.bold).fontColor(ORAL_GREEN)
      }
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
      if (this.current.right.length > 0) {
        Text(this.current.right).fontWeight(W.medium).fontColor(C.tone('oral_ink')).maxLines(1)
          .minFontSize(14).maxFontSize(this.shortScreen ? 28 : 37).flexShrink(1)
      }
    }
    .width('100%').justifyContent(FlexAlign.Center)
    .padding({ left: 14, right: 14, top: this.shortScreen ? 0 : Math.min(65, this.pageHeight * 0.078),
      bottom: this.shortScreen ? 6 : 16 })
    .accessibilityGroup(true).accessibilityText(this.current.left + (this.current.comparison ? '比大小' : '等于') +
      (this.value || '问号') + this.current.right)
  }

  private get nextQuestion(): OralQuestion {
    return this.questions[this.index + 1] ?? this.current;
  }

  @Builder
  preview() {
    Row({ space: 7 }) {
      Text(this.nextQuestion.left + (this.nextQuestion.comparison ? '' : ' ='))
        .fontSize(21).maxLines(1).flexShrink(1).fontColor(C.tone('oral_hint'))
      Column().width(30).height(30).backgroundColor(alpha(C.ink, 0.09))
        .border({ width: 1.5, color: alpha(C.ink, 0.18), radius: this.nextQuestion.comparison ? 18 : 6 })
      Text(this.nextQuestion.right).fontSize(21).fontColor(C.tone('oral_hint'))
    }.width('100%').height(58).justifyContent(FlexAlign.Center).opacity(0.36)
  }

  @Builder
  exercise() {
    Column() {
      this.header()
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
          mode: this.mode, paused: this.quitting, locked: this.phase !== 'writing',
          comparison: this.current.comparison, digitCount: this.current.answer.length, questionNo: this.index,
          elapsedMs: this.elapsedMs, streak: this.phase === 'correct' && this.streak % 5 === 0 ? this.streak : 0,
          onPreview: (v: string) => { this.value = v; },
          onMode: (mode: PadMode) => {
            if (this.phase === 'writing' && !this.quitting) {
              this.mode = mode;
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
      if (this.result !== null) {
        OralResult({ record: this.result, handwriting: this.handwriting, onClose: () => Router.shared.pop(),
          onAgain: () => this.start(false) })
      } else if (this.questions.length > 0) {
        this.exercise()
        if (this.phase === 'ready' || this.phase === 'go') {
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
  }
}
