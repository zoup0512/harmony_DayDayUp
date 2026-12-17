import { ChunkyButton, DuoIcon, TitleBar } from '../components/Kit';
import { AiReadButton, AiVoiceInput } from '../components/AiVoice';
import { C, CONTENT_MAX_W, F, R, W, alpha, mix } from '../design/Theme';
import { renderMathText } from '../domain/MathText';
import { ORAL_GRADES } from '../domain/OralMath';
import { AiAnswer, AiRequest, askAi } from '../services/AiApi';
import { pickAiImage } from '../services/AiImage';
import { LearnerStore } from '../stores/LearnerStore';
import { ProgressStore } from '../stores/ProgressStore';
import { StudyNotes } from '../stores/StudyNotes';
import { activeBook } from './Books';
import { AppRoute, Router } from './Router';

function currentGrade(): number {
  const store = ProgressStore.shared;
  const grade = store.activeBookId ? activeBook(store)?.grade ?? 3 : store.selectedGrade;
  return grade >= 1 && grade <= 6 ? grade : 3;
}

function gradeOptions(): SelectOption[] {
  return ORAL_GRADES.map((label: string): SelectOption => {
    return { value: label };
  });
}

@ComponentV2
export struct AiSolvePage {
  @Param translateMode: boolean = false;
  @Param initialText: string = '';
  @Local grade: number = 3;
  @Local language: string = '中文';
  @Local draft: string = '';
  @Local photo: string = '';
  @Local picking: boolean = false;
  @Local sending: boolean = false;
  @Local errorText: string = '';
  @Local replies: AiAnswer[] = [];
  @Local turn: number = 0;
  @Local savedTurns: number[] = [];
  private scroller: Scroller = new Scroller();
  private learnerId: string = '';
  private route: AppRoute | null = null;
  private requestId: number = 0;
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    this.route = Router.shared.top;
    this.grade = currentGrade();
    this.draft = this.initialText.slice(0, 3000);
    this.unsubscribe = LearnerStore.shared.onChange((): void => {
      if (this.learnerId !== LearnerStore.shared.activeId) {
        this.resetQuestion();
      }
    });
  }

  aboutToDisappear(): void {
    this.requestId++;
    this.unsubscribe();
    this.photo = '';
  }

  private resetQuestion(): void {
    this.requestId++;
    this.picking = false;
    this.sending = false;
    this.errorText = '';
    this.photo = '';
    this.draft = '';
    this.turn = 0;
    this.replies = [];
    this.savedTurns = [];
    this.scroller.scrollEdge(Edge.Top);
  }

  private async choosePhoto(fromCamera: boolean): Promise<void> {
    if (this.picking || this.sending) {
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    this.picking = true;
    const request = ++this.requestId;
    try {
      const jpeg = await pickAiImage(fromCamera);
      if (request === this.requestId && jpeg) {
        this.photo = jpeg;
        this.errorText = '';
      }
    } catch (error) {
      if (request === this.requestId) {
        this.getUIContext().getPromptAction().showToast({ message: (error as Error).message });
      }
    } finally {
      if (request === this.requestId) {
        this.picking = false;
      }
    }
  }

  private canSend(): boolean {
    return this.learnerId === LearnerStore.shared.activeId && !this.sending && !this.picking &&
      (this.draft.trim().length > 0 || this.photo.length > 0);
  }

  private async send(): Promise<void> {
    if (!this.canSend()) {
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    const request = ++this.requestId;
    const input: AiRequest = {
      task: this.translateMode ? 'translate' : 'solve',
      text: this.draft.trim().slice(0, 3000),
      grade: this.grade
    };
    if (this.translateMode) {
      input.language = this.language;
    }
    if (this.replies.length > 0) {
      const reply = this.replies[this.turn];
      input.context = [reply.question.slice(0, 1800), reply.answer, reply.steps.join('\n'), reply.tip]
        .join('\n').slice(0, 4000);
    } else if (this.photo) {
      input.imageBase64 = this.photo;
    }
    this.sending = true;
    this.errorText = '';
    try {
      const reply = await askAi(input);
      if (request !== this.requestId || this.learnerId !== LearnerStore.shared.activeId || Router.shared.top !== this.route) {
        return;
      }
      this.replies = this.replies.concat([reply]);
      this.turn = this.replies.length - 1;
      this.draft = '';
      this.photo = '';
      this.scroller.scrollEdge(Edge.Top);
    } catch (error) {
      if (request === this.requestId) {
        this.errorText = (error as Error).message || '暂时无法回答，请稍后重试';
      }
    } finally {
      if (request === this.requestId) {
        this.sending = false;
      }
    }
  }

  private saveReply(): void {
    if (this.savedTurns.includes(this.turn) || this.learnerId !== LearnerStore.shared.activeId) {
      return;
    }
    try {
      StudyNotes.save(this.learnerId, this.replies[this.turn], this.grade);
      this.savedTurns = this.savedTurns.concat([this.turn]);
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: (error as Error).message || '保存失败，请重试' });
    }
  }

  private submitLabel(): string {
    if (this.errorText) {
      return '重新提交';
    }
    if (this.replies.length > 0) {
      return '继续追问';
    }
    return this.translateMode ? '翻译成' + this.language : '分步解答';
  }

  @Builder
  photoAction(fromCamera: boolean) {
    Row({ space: 8 }) {
      SymbolGlyph(fromCamera ? $r('sys.symbol.camera_fill') : $r('sys.symbol.picture_fill'))
        .fontSize(22).fontColor([fromCamera ? C.secondary : C.primaryDark])
      Text(fromCamera ? '拍照' : '从相册选').fontSize(F.body).fontWeight(W.bold).fontColor(C.ink)
    }
    .layoutWeight(1).height(56).justifyContent(FlexAlign.Center)
    .backgroundColor(alpha(fromCamera ? C.secondary : C.primary, 0.12)).borderRadius(R.control)
    .accessibilityGroup(true).onClick(() => this.choosePhoto(fromCamera))
  }

  @Builder
  questionInput() {
    Row() {
      Text(this.translateMode ? '原文' : '题目').fontSize(F.subhead).fontWeight(W.heavy).fontColor(C.ink)
        .layoutWeight(1)
      Select(gradeOptions()).selected(this.grade - 1).value(ORAL_GRADES[this.grade - 1])
        .font({ size: 14, weight: W.bold }).fontColor(C.ink).backgroundColor(C.surfaceAlt)
        .onSelect((index: number) => {
          if (index >= 0 && index < ORAL_GRADES.length) {
            this.grade = index + 1;
            this.errorText = '';
          }
        })
    }.width('100%')
    if (this.translateMode) {
      Row({ space: 6 }) {
        Text('翻译成').fontSize(14).fontColor(C.inkMuted).margin({ right: 6 })
        ForEach(['中文', '英语'], (lang: string) => {
          Text(lang).fontSize(15).fontWeight(W.bold).fontColor(C.ink)
            .height(40).layoutWeight(1).textAlign(TextAlign.Center)
            .backgroundColor(this.language === lang ? alpha(C.secondary, 0.16) : C.surfaceAlt)
            .border({ width: 1, color: this.language === lang ? C.secondary : Color.Transparent, radius: R.control })
            .accessibilityText(lang + (this.language === lang ? '，已选' : ''))
            .onClick(() => {
              this.language = lang;
              this.errorText = '';
            })
        }, (lang: string) => lang)
      }.width('100%')
    }
    if (this.photo) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Image('data:image/jpeg;base64,' + this.photo).width('100%').height(194)
          .objectFit(ImageFit.Contain).accessibilityText('待提交的图片')
        Row() {
          DuoIcon({ name: 'xmarkCircle', sz: 24, color: C.ink })
        }.padding(10).backgroundColor(C.surface).borderRadius(22)
        .accessibilityText('移除图片').onClick(() => {
          this.photo = '';
          this.errorText = '';
        })
      }.width('100%').backgroundColor(C.surfaceAlt).borderRadius(R.control).clip(true)
    }
    if (this.picking) {
      Row({ space: 8 }) {
        LoadingProgress().width(22).height(22).color(C.secondary)
        Text('正在准备图片').fontColor(C.inkMuted).fontSize(14)
      }.height(56).width('100%').justifyContent(FlexAlign.Center)
    } else {
      Row({ space: 10 }) {
        this.photoAction(true)
        this.photoAction(false)
      }.width('100%')
    }
  }

  private placeholder(): string {
    if (this.replies.length > 0) {
      return this.translateMode ? '还想了解哪个词或句子？' : '哪一步还没看懂？接着问吧';
    }
    if (this.photo) {
      return this.translateMode ? '可补充说明，例如“只翻译第一段”' : '可补充说明，例如“只看第 2 题”';
    }
    return this.translateMode ? '也可以直接输入要翻译的内容' : '也可以直接输入题目';
  }

  @Builder
  composer() {
    Column({ space: 12 }) {
      if (this.replies.length === 0) {
        this.questionInput()
      }
      TextArea({ text: this.draft, placeholder: this.placeholder() })
        .fontSize(F.body).fontColor(C.ink).placeholderColor(C.inkMuted)
        .width('100%').height(this.replies.length > 0 || this.photo ? 84 : 134)
        .backgroundColor(C.surfaceAlt).borderRadius(R.control).padding(12).maxLength(3000)
        .onChange((value: string) => {
          this.draft = value;
          this.errorText = '';
        })
      ForEach([this.replies.length + '-' + this.turn], (key: string) => {
        AiVoiceInput({ busy: this.sending || this.picking, onText: (text: string) => {
          if (this.learnerId === LearnerStore.shared.activeId && Router.shared.top === this.route &&
            key === this.replies.length + '-' + this.turn && !this.sending) {
            this.draft = text.slice(0, 3000);
            this.errorText = '';
          }
        } })
      }, (key: string) => key)
      Text(this.replies.length > 0 ? '追问会将本次问题和上次问答发送给 DeepSeek。' :
        '提交后，图片和文字将发送给 DeepSeek。请遮住姓名等个人信息。')
        .fontColor(C.inkMuted).fontSize(F.caption).lineHeight(19).width('100%')
      if (this.errorText) {
        Text(this.errorText).width('100%').fontSize(14).fontColor(C.dangerDark)
      }
      if (this.sending) {
        Row({ space: 10 }) {
          LoadingProgress().width(24).height(24).color(C.secondary)
          Text(this.translateMode ? '正在翻译…' : '正在整理思路…').fontColor(C.ink).fontSize(F.body)
        }.height(54).width('100%').justifyContent(FlexAlign.Center)
      } else {
        ChunkyButton({ label: this.submitLabel(), icon: 'rocket', variant: this.canSend() ? 'primary' : 'disabled',
          onTap: () => this.send() })
      }
    }
    .width('100%').padding(16).borderRadius(R.large).backgroundColor(C.surface)
    .enabled(!this.sending && !this.picking)
  }

  @Builder
  replyHeader() {
    Row({ space: 8 }) {
      if (this.replies.length > 1) {
        DuoIcon({ name: 'chevronLeft', color: C.ink, sz: 17 }).padding(10)
          .opacity(this.turn > 0 ? 1 : 0.3).enabled(this.turn > 0)
          .accessibilityText('上个回答').onClick(() => { this.turn--; })
        Text(`${this.turn + 1} / ${this.replies.length}`).fontColor(C.inkMuted).fontSize(14)
        DuoIcon({ name: 'chevronRight', color: C.ink, sz: 17 }).padding(10)
          .opacity(this.turn + 1 < this.replies.length ? 1 : 0.3).enabled(this.turn + 1 < this.replies.length)
          .accessibilityText('下个回答').onClick(() => { this.turn++; })
      } else {
        Text(this.translateMode ? '原文' : '题目').fontSize(F.body).fontColor(C.inkMuted).fontWeight(W.bold)
      }
      Blank()
      Button(this.translateMode ? '再译一段' : '再问一题').fontSize(14).fontColor(C.ink)
        .backgroundColor(C.surfaceAlt).onClick(() => this.resetQuestion())
    }.width('100%').enabled(!this.sending)
  }

  @Builder
  answerText(value: string) {
    Column({ space: 6 }) {
      Row() {
        Text(this.translateMode ? this.language + '译文' : '答案').fontSize(F.caption).fontColor(C.inkMuted)
          .layoutWeight(1)
        AiReadButton({ text: value })
      }.width('100%')
      Text(renderMathText(value)).fontSize(F.subhead).fontWeight(W.bold).lineHeight(28).fontColor(C.ink)
        .copyOption(CopyOptions.LocalDevice)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(R.control)
    .backgroundColor(alpha(C.primary, 0.12))
  }

  @Builder
  replyPanel(reply: AiAnswer) {
    Column({ space: 14 }) {
      this.replyHeader()
      Text(renderMathText(reply.question)).fontSize(F.body).fontColor(C.ink).lineHeight(25)
        .copyOption(CopyOptions.LocalDevice)
      Row({ space: 8 }) {
        AiReadButton({ text: reply.question, label: this.translateMode ? '读原文' : '读题' })
        Blank()
        Button('问 AI 老师').fontColor(C.ink).fontSize(14).backgroundColor(alpha(C.secondary, 0.13))
          .enabled(!this.sending).onClick(() => {
            const route = AppRoute.item('aiTeacher', '', reply.question.slice(0, 3000));
            route.grade = this.grade;
            Router.shared.push(route);
          })
      }.width('100%')
      if (this.translateMode) {
        this.answerText(reply.answer)
      }
      if (reply.knowledge) {
        Text(reply.knowledge).fontSize(14).fontWeight(W.bold).fontColor(C.inkMuted)
      }
      if (reply.steps.length) {
        AiReadButton({ text: reply.steps.join('\n'), label: '听讲解' })
      }
      ForEach(reply.steps, (step: string, index: number) => {
        Row({ space: 10 }) {
          Text(String(index + 1)).fontSize(14).fontWeight(W.heavy).fontColor(C.ink)
            .width(26).height(26).textAlign(TextAlign.Center).backgroundColor(alpha(C.secondary, 0.16)).borderRadius(13)
          Text(renderMathText(step)).fontSize(F.body).fontColor(C.ink).lineHeight(26).layoutWeight(1)
            .copyOption(CopyOptions.LocalDevice)
        }.width('100%').alignItems(VerticalAlign.Top)
      }, (step: string, index: number) => index + '-' + step)
      if (!this.translateMode) {
        this.answerText(reply.answer)
      }
      if (reply.tip) {
        Text(renderMathText(reply.tip)).fontSize(14).fontColor(C.inkMuted).lineHeight(22)
      }
      Row({ space: 8 }) {
        DuoIcon({ name: this.savedTurns.includes(this.turn) ? 'check' : 'bookmark', sz: 16, color: C.ink })
        Text(this.savedTurns.includes(this.turn) ? '已加入学习本' : '加入学习本')
          .fontSize(15).fontWeight(W.bold).fontColor(C.ink)
      }.width('100%').height(46).justifyContent(FlexAlign.Center).backgroundColor(C.surfaceAlt)
      .borderRadius(R.control).accessibilityGroup(true).onClick(() => this.saveReply())
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).backgroundColor(C.surface).borderRadius(R.large)
  }

  @Builder
  notesLink() {
    Text('学习本').fontColor(C.ink).fontWeight(W.bold).fontSize(15).padding(8)
      .enabled(!this.picking && !this.sending)
      .onClick(() => Router.shared.push(new AppRoute('aiNotes')))
  }

  build() {
    Column() {
      TitleBar({ title: this.translateMode ? '拍照翻译' : '拍题答疑', sideWidth: 72,
        onBack: () => Router.shared.pop(), trailing: (): void => { this.notesLink(); } })
      Scroll(this.scroller) {
        Column({ space: 14 }) {
          if (this.replies.length > 0) {
            ForEach([this.turn], (index: number) => {
              this.replyPanel(this.replies[index])
            }, (index: number) => String(index))
          }
          this.composer()
        }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).padding(16)
      }.layoutWeight(1).width('100%').align(Alignment.Top)
    }.width('100%').height('100%')
    .linearGradient({ angle: 160, colors: [[mix(C.secondary, C.surface, 0.14), 0],
      [mix(C.primary, C.surface, 0.09), 0.3], [C.tone('oral_paper'), 0.63]] })
  }
}
