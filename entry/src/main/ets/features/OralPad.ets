import { C, W, alpha, ORAL_GREEN } from '../design/Theme';
import { InkPoint, answerStrokes } from '../domain/OralInk';
import { recognizeAnswer } from '../services/OralRecognition';
import { oralTime } from '../stores/OralHistory';

export type PadMode = 'ink' | 'draft' | 'keys';

@ComponentV2
export struct OralPad {
  @Param mode: PadMode = 'ink';
  @Param paused: boolean = false;
  @Param locked: boolean = false;
  @Param elapsedMs: number = 0;
  @Param questionNo: number = 0;
  @Param comparison: boolean = false;
  @Param operator: boolean = false;
  @Param digitCount: number = 1;
  @Param streak: number = 0;
  @Event onMode: (mode: PadMode) => void = () => {};
  @Event onAnswer: (value: string, ink: InkPoint[][]) => void = () => {};
  @Event onPreview: (value: string) => void = () => {};

  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private ink: InkPoint[][] = [];
  private draft: InkPoint[][] = [];
  private undone: InkPoint[][] = [];
  private finger: number = -1;
  private usingMouse: boolean = false;
  private readTimer: number = -1;
  private revision: number = 0;
  private typed: string = '';
  @Local hasInk: boolean = false;
  @Local canRedo: boolean = false;
  @Local hint: string = '';
  @Local compact: boolean = false;

  aboutToDisappear(): void {
    this.cancelRead();
  }

  // 续写、擦除、切题或离开后，之前发出的 OCR 结果失效。
  private cancelRead(): void {
    clearTimeout(this.readTimer);
    this.revision++;
  }

  private get lines(): InkPoint[][] {
    return this.mode === 'draft' ? this.draft : this.ink;
  }

  private get keyboardVisible(): boolean {
    return this.mode === 'keys' || (this.operator && this.mode !== 'draft');
  }

  @Monitor('questionNo')
  nextQuestion(): void {
    this.ink = [];
    this.typed = '';
    this.refresh();
  }

  @Monitor('mode', 'paused', 'locked')
  refresh(): void {
    this.cancelRead();
    this.finger = -1;
    this.hint = '';
    if (this.locked) {
      this.ink = [];
      this.typed = '';
    }
    this.hasInk = this.lines.length > 0;
    this.paint();
    if (!this.paused && !this.locked) {
      this.onPreview(this.keyboardVisible ? this.typed : '');
      this.scheduleRead();
    }
  }

  private resetInput(): void {
    this.cancelRead();
    this.finger = -1;
    this.hint = '';
    if (this.mode === 'draft') {
      this.undone = this.undone.concat(this.draft.reverse());
      this.canRedo = this.undone.length > 0;
      this.draft = [];
    } else {
      this.ink = [];
      this.typed = '';
      this.onPreview('');
    }
    this.hasInk = false;
    this.paint();
  }

  private editDraft(redo: boolean): void {
    if (this.paused || this.locked || this.finger !== -1) {
      return;
    }
    const line = redo ? this.undone.pop() : this.draft.pop();
    if (line) {
      const target = redo ? this.draft : this.undone;
      target.push(line);
    }
    this.hasInk = this.draft.length > 0;
    this.canRedo = this.undone.length > 0;
    this.paint();
  }

  private paint(): void {
    const c = this.ctx;
    if (!(c.width > 0 && c.height > 0)) {
      return;
    }
    c.clearRect(0, 0, c.width, c.height);
    c.fillStyle = alpha(C.tone('oral_hint'), 0.10);
    const gap = Math.min(46, c.width / 8);
    for (let y = c.height / 2 % gap + gap; y < c.height - 42; y += gap) {
      for (let x = c.width / 2 - 3 * gap; x < c.width - 6; x += gap) {
        c.beginPath();
        c.arc(x, y, 1.6, 0, Math.PI * 2);
        c.fill();
      }
    }
    c.lineCap = 'round';
    c.lineJoin = 'round';
    c.lineWidth = this.mode === 'draft' ? 3 : 6;
    c.strokeStyle = C.tone('oral_ink');
    for (const line of this.lines) {
      c.beginPath();
      for (const point of line) {
        c.lineTo(point.x, point.y);
      }
      c.stroke();
    }
  }

  private addPoint(x: number, y: number): void {
    const line = this.lines[this.lines.length - 1];
    const last = line[line.length - 1];
    const point: InkPoint = { x: x, y: y };
    if (last) {
      if (Math.abs(last.x - point.x) + Math.abs(last.y - point.y) < 1) {
        return;
      }
      this.ctx.beginPath();
      this.ctx.moveTo(last.x, last.y);
      this.ctx.lineTo(point.x, point.y);
      this.ctx.stroke();
    }
    line.push(point);
  }

  private draw(event: TouchEvent): void {
    if (this.paused || this.locked || this.keyboardVisible) {
      return;
    }
    if (event.type === TouchType.Cancel) {
      if (this.finger !== -1) {
        this.lines.pop();
        this.refresh();
      }
      return;
    }
    if (event.type === TouchType.Down && this.finger === -1) {
      const touch = event.changedTouches[0] ?? event.touches[0];
      if (!touch) {
        return;
      }
      if (this.hint.length > 0) {
        this.resetInput();
      } else {
        this.cancelRead();
      }
      this.usingMouse = event.source === SourceType.Mouse;
      this.finger = touch.id;
      this.lines.push([]);
      this.addPoint(touch.x, touch.y);
      this.hasInk = true;
    } else if (this.finger !== -1 && event.type !== TouchType.Down) {
      const changed = event.changedTouches.find((t: TouchObject): boolean => t.id === this.finger);
      const touch = event.type === TouchType.Move ?
        (event.touches.find((t: TouchObject): boolean => t.id === this.finger) ?? changed) : changed;
      if (!touch) {
        return;
      }
      for (const sample of event.getHistoricalPoints()) {
        if (sample.touchObject.id === this.finger) {
          this.addPoint(sample.touchObject.x, sample.touchObject.y);
        }
      }
      this.addPoint(touch.x, touch.y);
      if (event.type === TouchType.Up) {
        this.finger = -1;
        if (this.lines[this.lines.length - 1].length < 2) {
          this.lines.pop();
          this.hasInk = this.lines.length > 0;
        } else if (this.mode === 'draft') {
          this.undone = [];
          this.canRedo = false;
        }
        this.scheduleRead();
      }
    }
  }

  private scheduleRead(): void {
    if (this.mode !== 'ink' || this.operator || this.ink.length === 0) {
      return;
    }
    const revision = this.revision;
    this.readTimer = setTimeout(() => this.readAnswer(revision), 820);
  }

  private async readAnswer(revision: number): Promise<void> {
    const lines = answerStrokes(this.ink);
    if (lines.length === 0) {
      this.resetInput();
      return;
    }
    const text = await recognizeAnswer(lines, this.comparison);
    if (revision !== this.revision || this.locked || this.paused || this.mode !== 'ink' || this.finger !== -1) {
      return;
    }
    if (text.length === 0) {
      this.onPreview('');
      // 等号和分笔数字可能还没写完，给孩子留出落下一笔的时间。
      this.readTimer = setTimeout(() => {
        this.hint = '没认清，请直接重写';
      }, 1000);
    } else if (text.length < this.digitCount) {
      this.onPreview(text);
      this.readTimer = setTimeout(() => this.onAnswer(text, lines), 2400);
    } else {
      this.onAnswer(text, lines);
    }
  }

  private pressKey(text: string): void {
    if (this.locked || this.paused) {
      return;
    }
    if (text === '确定') {
      if (this.typed.length > 0) {
        this.onAnswer(this.typed, []);
      }
      return;
    }
    if (text === '删除') {
      this.typed = this.typed.slice(0, -1);
    } else if (this.comparison || this.operator) {
      this.onAnswer(text, []);
      return;
    } else if (this.typed.length < 6) {
      this.typed += text;
    }
    this.onPreview(this.typed);
  }

  private get keys(): string[][] {
    if (this.operator) {
      return [['+', '-', '×', '÷']];
    }
    if (this.comparison) {
      return [['<', '=', '>']];
    }
    return [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['删除', '0', '确定']];
  }

  @Builder
  keyboard() {
    Column({ space: 8 }) {
      ForEach(this.keys, (row: string[]) => {
        Row({ space: 8 }) {
          ForEach(row, (key: string) => {
            Button(key, { type: ButtonType.Normal }).borderRadius(12)
              .fontSize(key.length === 1 ? 25 : 16).fontWeight(W.medium)
              .fontColor(key === '确定' ? Color.White : C.tone('oral_ink'))
              .backgroundColor(key === '确定' ? ORAL_GREEN : C.surface)
              .layoutWeight(1).height('100%')
              .onClick(() => this.pressKey(key))
          }, (key: string) => key)
        }.width('100%').layoutWeight(1).constraintSize({ maxHeight: 68 })
      }, (row: string[]) => row[0])
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    .padding({ top: 48, bottom: 12, left: 12, right: 12 })
  }

  @Builder
  actions() {
    Row({ space: 4 }) {
      Text(oralTime(this.elapsedMs)).fontColor(alpha(C.tone('oral_hint'), 0.78)).fontSize(15)
      Blank()
      if (this.mode === 'draft') {
        Text('撤销').fontSize(15).fontColor(C.tone('oral_hint')).height(44).width(44)
          .textAlign(TextAlign.Center).enabled(this.hasInk).opacity(this.hasInk ? 1 : 0.3)
          .onClick(() => this.editDraft(false))
        Text('重做').fontSize(15).fontColor(C.tone('oral_hint')).height(44).width(44)
          .textAlign(TextAlign.Center).enabled(this.canRedo).opacity(this.canRedo ? 1 : 0.3)
          .onClick(() => this.editDraft(true))
      }
      if (this.hasInk && !this.keyboardVisible) {
        Text(this.mode === 'draft' ? '清空' : '重写').fontSize(14).fontColor(C.tone('oral_hint'))
          .height(44).padding({ left: 8, right: 8 }).onClick(() => this.resetInput())
      }
      if (this.keyboardVisible) {
        Text('草稿').fontSize(15).fontColor(C.tone('oral_hint')).height(44).width(44)
          .textAlign(TextAlign.Center).onClick(() => this.onMode('draft'))
      }
      if (this.mode === 'keys' && !this.operator) {
        Text('手写').fontSize(15).fontColor(C.tone('oral_unit')).height(44)
          .onClick(() => this.onMode('ink'))
      } else if (this.mode === 'ink' && !this.operator) {
        SymbolGlyph($r('sys.symbol.keyboard')).fontSize(20).fontColor([alpha(C.tone('oral_hint'), 0.68)])
          .padding(10).accessibilityText('键盘输入').onClick(() => this.onMode('keys'))
      }
    }
    .padding({ left: 16, right: 10 }).width('100%').height(44)
  }

  build() {
    Stack() {
      if (!this.hasInk && !this.keyboardVisible && this.streak === 0) {
        Text(this.mode === 'draft' ? '在这里打草稿' : '在这里手写答案')
          .fontSize(22).fontWeight(W.bold).fontColor(alpha(C.tone('oral_hint'), 0.18))
      }
      Canvas(this.ctx).width('100%').height('100%')
        .onReady(() => this.paint())
        .onTouch((e: TouchEvent) => this.draw(e))
        // 部分设备仅把鼠标按下和抬起转换成触控事件。
        .onMouse((e: MouseEvent) => {
          if (this.usingMouse && this.finger !== -1 && e.action === MouseAction.Move) {
            this.addPoint(e.x, e.y);
          }
        })
        .visibility(this.keyboardVisible ? Visibility.Hidden : Visibility.Visible)
      if (this.keyboardVisible && this.streak === 0) {
        this.keyboard()
      }
      Column() {
        this.actions()
        if (this.hint.length > 0) {
          Text(this.hint).fontSize(14).fontColor(C.tone('oral_hint')).padding(6)
            .borderRadius(8).backgroundColor(C.surface)
        }
        Blank()
        if (!this.keyboardVisible) {
          Row() {
            Blank()
            Column({ space: 1 }) {
              SymbolGlyph(this.mode === 'draft' ? $r('sys.symbol.checkmark') : $r('sys.symbol.pencil_line'))
                .fontSize(17).fontColor([C.tone('oral_hint')])
              Text(this.mode === 'draft' ? '返回' : '草稿').fontSize(12).fontColor(C.tone('oral_hint'))
            }
            .width(52).height(52).borderRadius(26).backgroundColor(C.surface)
            .justifyContent(FlexAlign.Center).shadow({ radius: 6, offsetY: 2, color: '#0D000000' })
            .margin({ right: 16, bottom: 18 }).accessibilityGroup(true)
            .onClick(() => this.onMode(this.mode === 'draft' ? 'ink' : 'draft'))
          }.width('100%').hitTestBehavior(HitTestMode.Transparent)
        }
      }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)
      if (this.streak > 0) {
        Row({ space: 5 }) {
          Text('👏 连对').fontSize(28).fontWeight(W.bold).fontColor(C.tone('oral_ink'))
          Text(this.streak.toString()).fontSize(29).fontWeight(W.heavy).fontColor(ORAL_GREEN)
          Text('题！').fontSize(28).fontWeight(W.bold).fontColor(C.tone('oral_ink'))
        }.translate({ y: this.compact ? 0 : -88 }).transition(TransitionEffect.OPACITY)
      }
    }
    .width('100%').height('100%').clip(true).borderRadius(19)
    .backgroundColor(C.tone('oral_paper'))
    .onAreaChange((_old: Area, area: Area) => {
      this.compact = Number(area.height) < 300;
    })
  }
}
