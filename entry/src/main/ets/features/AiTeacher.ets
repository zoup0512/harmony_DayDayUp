import { AiReadButton, AiVoiceInput } from '../components/AiVoice';
import { DuoIcon, TitleBar } from '../components/Kit';
import { C, CONTENT_MAX_W, F, R, W, alpha, mix } from '../design/Theme';
import { renderMathText } from '../domain/MathText';
import { ORAL_GRADES } from '../domain/OralMath';
import { Book, KnowledgePoint, Unit } from '../models/Types';
import { AiAnswer, AiRequest, askAi } from '../services/AiApi';
import { pickAiImage } from '../services/AiImage';
import { DataLoader } from '../services/DataLoader';
import { Files } from '../services/Files';
import { LearnerStore } from '../stores/LearnerStore';
import { ProgressStore } from '../stores/ProgressStore';
import { StudyNotes } from '../stores/StudyNotes';
import { LessonTurn, TeacherHistory, TeacherRecord } from '../stores/TeacherHistory';
import { activeBook, allBooks, bookInstalled } from './Books';
import { AppRoute, Router } from './Router';
import { TeacherArchive } from './TeacherArchive';

interface TeachingPoint {
  name: string;
  source: string;
  description: string;
}

const GRADE_OPTIONS: SelectOption[] = ORAL_GRADES.map((name: string): SelectOption => {
  return { value: name };
});

function localPoints(grade: number): TeachingPoint[] {
  const points: TeachingPoint[] = [];
  const activeId = ProgressStore.shared.activeBookId;
  const books = allBooks().filter((b: Book): boolean => b.grade === grade && bookInstalled(b.id));
  const current = books.findIndex((b: Book): boolean => b.id === activeId);
  if (current > 0) {
    books.unshift(books.splice(current, 1)[0]);
  }
  for (const book of books) {
    const outline = DataLoader.tryOutline(book.id);
    outline?.units.forEach((unit: Unit): void => {
      unit.knowledge_points.forEach((point: KnowledgePoint): void => {
        points.push({
          name: point.name, source: book.fullName + ' · ' + unit.title, description: point.description || ''
        });
      });
    });
  }
  return points;
}

@ComponentV2
export struct AiTeacherPage {
  @Param initialText: string = '';
  @Param initialGrade: number = 0;
  @Local grade: number = 3;
  @Local draft: string = '';
  @Local photo: string = '';
  @Local sending: boolean = false;
  @Local picking: boolean = false;
  @Local errorText: string = '';
  @Local showHistory: boolean = false;
  @Local showBooks: boolean = false;
  @Local points: TeachingPoint[] = [];
  @Local searchText: string = '';
  @Local textbook: string = '';
  @Local turns: LessonTurn[] = [];
  @Local turn: number = 0;
  @Local shown: number = 1;
  @Local savedTurns: number[] = [];
  private owner: string = '';
  private route: AppRoute | null = null;
  private lessonId: string = '';
  private lessonTitle: string = '';
  private requestId: number = 0;
  private retryMode: string = '讲解';
  private unsubscribeBack: () => void = () => {};
  private unsubscribeLearner: () => void = () => {};
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.owner = LearnerStore.shared.activeId;
    this.route = Router.shared.top;
    const store = ProgressStore.shared;
    const level = this.initialGrade || (store.activeBookId ? (activeBook(store)?.grade ?? 3) : store.selectedGrade);
    this.grade = level >= 1 && level <= 6 ? level : 3;
    this.draft = this.initialText.slice(0, 3000);
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => this.back());
    this.unsubscribeLearner = LearnerStore.shared.onChange((): void => {
      if (this.owner !== LearnerStore.shared.activeId) {
        this.reset();
        this.showHistory = false;
        this.showBooks = false;
        this.points = [];
      }
    });
  }

  aboutToDisappear(): void {
    this.requestId++;
    this.unsubscribeBack();
    this.unsubscribeLearner();
    this.photo = '';
  }

  private active(): boolean {
    return this.owner === LearnerStore.shared.activeId && this.route === Router.shared.top;
  }

  private back(): boolean {
    if (!this.active()) {
      return false;
    }
    if (this.showBooks) {
      this.showBooks = false;
      return true;
    }
    if (this.sending) {
      this.requestId++;
      this.sending = false;
      return true;
    }
    return false;
  }

  private reset(): void {
    this.requestId++;
    this.sending = false;
    this.picking = false;
    this.draft = '';
    this.photo = '';
    this.textbook = '';
    this.errorText = '';
    this.lessonId = '';
    this.lessonTitle = '';
    this.turns = [];
    this.turn = 0;
    this.shown = 1;
    this.savedTurns = [];
  }

  private openRecord(row: TeacherRecord): void {
    if (!this.active()) {
      return;
    }
    this.reset();
    this.grade = row.grade;
    this.lessonId = row.id;
    this.lessonTitle = row.title;
    this.textbook = row.textbook ?? '';
    this.turns = row.turns;
    this.turn = this.turns.length - 1;
    this.showHistory = false;
  }

  private saveRecord(): void {
    const record: TeacherRecord = {
      id: this.lessonId, title: this.lessonTitle, updated: Date.now(), grade: this.grade,
      textbook: this.textbook, turns: this.turns.slice(-20)
    };
    try {
      TeacherHistory.save(this.owner, '课堂', record);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '课堂记录未保存，请检查存储空间' });
    }
  }

  private bookmark(): void {
    if (!this.active() || this.savedTurns.includes(this.turn)) {
      return;
    }
    try {
      StudyNotes.save(this.owner, this.turns[this.turn].reply, this.grade);
      this.savedTurns = this.savedTurns.concat([this.turn]);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: (e as Error).message || '保存失败，请重试' });
    }
  }

  private async attach(camera: boolean): Promise<void> {
    if (this.picking || this.sending || !this.active()) {
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    const id = ++this.requestId;
    this.picking = true;
    try {
      const jpeg = await pickAiImage(camera);
      if (id === this.requestId && this.active() && jpeg) {
        this.photo = jpeg;
        this.errorText = '';
      }
    } catch (e) {
      if (id === this.requestId && this.active()) {
        this.getUIContext().getPromptAction().showToast({ message: (e as Error).message });
      }
    } finally {
      if (id === this.requestId) {
        this.picking = false;
      }
    }
  }

  private context(): string {
    const parts: string[] = [];
    if (this.textbook) {
      parts.push('学生选用的教材知识点：' + this.textbook.slice(0, 750));
    }
    if (this.turns.length) {
      const current = this.turns[this.turn];
      const reply = current.reply;
      parts.push('本课主题：' + this.lessonTitle.slice(0, 450));
      parts.push('上次提问：' + current.input.slice(0, 450));
      parts.push('老师留给我的问题：' + reply.tip.slice(0, 400));
      parts.push('已学到第' + this.shown + '步：' + reply.steps.slice(0, this.shown).join('\n').slice(0, 900));
      parts.push('上次讲解：' + reply.answer.slice(0, 800));
    }
    return parts.join('\n').slice(0, 4000);
  }

  private async send(mode: string): Promise<void> {
    if (!this.active() || this.sending || this.picking) {
      return;
    }
    let text = this.draft.trim();
    if (!text && !this.photo && !this.turns.length && !this.textbook) {
      this.errorText = '可以先写下问题、添加题图，或从教材选一个知识点。';
      return;
    }
    if (!text && !this.photo && this.turns.length && mode !== '提示') {
      this.errorText = '写下你的答案或想问的问题吧。';
      return;
    }
    if (!text) {
      text = mode === '提示' ? '给我一点提示，先让我自己试一试。' :
        (this.photo ? '请讲解题图中的问题。' : '请讲解我选的知识点。');
    }
    this.getUIContext().getFocusController().clearFocus();
    this.sending = true;
    this.retryMode = mode;
    this.errorText = '';
    const id = ++this.requestId;
    const request: AiRequest = {
      task: 'teach', grade: this.grade, text: text.slice(0, 3000), context: this.context() || undefined,
      mode: mode, imageBase64: this.photo || undefined
    };
    try {
      const reply = await askAi(request);
      if (id !== this.requestId || !this.active()) {
        return;
      }
      if (!this.lessonId) {
        this.lessonId = Files.uuid();
        this.lessonTitle = reply.question || text;
      }
      const next: LessonTurn = { input: text, reply: reply };
      this.turns = this.turns.concat([next]);
      this.turn = this.turns.length - 1;
      this.shown = 1;
      this.draft = '';
      this.photo = '';
      this.saveRecord();
      this.scroller.scrollEdge(Edge.Top);
    } catch (e) {
      if (id === this.requestId && this.active()) {
        this.errorText = (e as Error).message || '课堂暂时连不上，请重试';
      }
    } finally {
      if (id === this.requestId) {
        this.sending = false;
      }
    }
  }

  private turnTo(index: number): void {
    this.turn = index;
    this.shown = 1;
    this.draft = '';
    this.errorText = '';
    this.scroller.scrollEdge(Edge.Top);
  }

  private matches(): TeachingPoint[] {
    const query = this.searchText.trim().toLowerCase();
    if (!query) {
      return this.points;
    }
    return this.points.filter((point: TeachingPoint): boolean =>
      (point.source + point.name + point.description).toLowerCase().includes(query));
  }

  @Builder
  textbookPicker() {
    Column({ space: 12 }) {
      Text(ORAL_GRADES[this.grade - 1] + ' · 已下载的课本').fontSize(F.subhead).fontWeight(W.bold).fontColor(C.ink)
      if (!this.points.length) {
        Text('这个年级还没有下载课本。也可以直接输入问题或拍题。')
          .fontSize(F.body).fontColor(C.inkMuted).padding(16)
        Button('返回课堂').onClick(() => { this.showBooks = false; })
      } else {
        TextInput({ text: this.searchText, placeholder: '搜索课名、科目或知识点' })
          .fontColor(C.ink).backgroundColor(C.surfaceAlt).placeholderColor(C.inkMuted)
          .onChange((text: string) => { this.searchText = text; })
        if (!this.matches().length) {
          Text('换个关键词试试').fontColor(C.inkMuted)
        }
        List({ space: 8 }) {
          ForEach(this.matches(), (point: TeachingPoint) => {
            ListItem() {
              Column({ space: 6 }) {
                Text(point.source).fontColor(C.inkMuted).fontSize(F.caption)
                Text(point.name).fontColor(C.ink).fontSize(F.body).fontWeight(W.bold)
              }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
              .backgroundColor(C.surfaceAlt).borderRadius(R.control)
            }.onClick(() => {
              this.textbook = point.name + '\n' + point.source + '\n' + point.description.slice(0, 500);
              this.errorText = '';
              this.showBooks = false;
            })
          }, (point: TeachingPoint, i: number) => point.source + point.name + i)
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%').padding({ left: 16, right: 16, top: 8, bottom: 16 })
  }

  @Builder
  questionStart() {
    Row() {
      Text('今天想学什么？').fontSize(F.subhead).fontColor(C.ink).fontWeight(W.heavy).layoutWeight(1)
      Select(GRADE_OPTIONS).selected(this.grade - 1).value(ORAL_GRADES[this.grade - 1])
        .font({ size: 14, weight: W.bold }).fontColor(C.ink).backgroundColor(C.surfaceAlt)
        .onSelect((index: number) => {
          if (index >= 0 && index < 6 && index + 1 !== this.grade) {
            this.grade = index + 1;
            this.textbook = '';
            this.errorText = '';
          }
        })
    }.width('100%')
    if (this.photo) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Image('data:image/jpeg;base64,' + this.photo).height(174).width('100%').objectFit(ImageFit.Contain)
        DuoIcon({ name: 'xmarkCircle', sz: 24, color: C.ink }).padding(10).backgroundColor(C.surface)
          .borderRadius(22).accessibilityText('移除题图').onClick(() => { this.photo = ''; })
      }.width('100%').backgroundColor(C.surfaceAlt).borderRadius(R.control)
    }
    Row({ space: 8 }) {
      Button('拍题').layoutWeight(1).fontSize(14).fontColor(C.ink).backgroundColor(alpha(C.secondary, 0.13))
        .onClick(() => this.attach(true))
      Button('相册').layoutWeight(1).fontSize(14).fontColor(C.ink).backgroundColor(alpha(C.secondary, 0.13))
        .onClick(() => this.attach(false))
      Button('选知识点').layoutWeight(1.4).fontSize(14).fontColor(C.ink).backgroundColor(alpha(C.primary, 0.15))
        .onClick(() => {
          this.searchText = '';
          this.points = localPoints(this.grade);
          this.showBooks = true;
        })
        .bindSheet(this.showBooks, this.textbookPicker(), {
          height: '80%', dragBar: true, backgroundColor: C.surface,
          onDisappear: () => { this.showBooks = false; }
        })
    }.width('100%')
    if (this.textbook) {
      Row({ space: 8 }) {
        DuoIcon({ name: 'books', color: C.tone('oral_unit'), sz: 22 })
        Text(this.textbook).fontColor(C.ink).fontSize(14).lineHeight(21).layoutWeight(1)
        DuoIcon({ name: 'xmark', color: C.inkMuted, sz: 15 }).padding(8)
          .accessibilityText('移除知识点').onClick(() => { this.textbook = ''; })
      }.width('100%').padding(12).backgroundColor(C.surfaceAlt).borderRadius(R.control)
    }
  }

  @Builder
  board(reply: AiAnswer) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        if (this.turns.length > 1) {
          DuoIcon({ name: 'chevronLeft', color: C.ink, sz: 17 }).padding(8)
            .opacity(this.turn > 0 ? 1 : 0.3).enabled(this.turn > 0)
            .accessibilityText('上一轮').onClick(() => this.turnTo(this.turn - 1))
          Text((this.turn + 1) + ' / ' + this.turns.length).fontColor(C.inkMuted).fontSize(14)
          DuoIcon({ name: 'chevronRight', color: C.ink, sz: 17 }).padding(8)
            .opacity(this.turn + 1 < this.turns.length ? 1 : 0.3).enabled(this.turn + 1 < this.turns.length)
            .accessibilityText('下一轮').onClick(() => this.turnTo(this.turn + 1))
        } else {
          Text(ORAL_GRADES[this.grade - 1] + ' · ' + reply.subject).fontColor(C.inkMuted).fontSize(14)
        }
        Blank()
        Button('新课堂').fontSize(14).backgroundColor(C.surfaceAlt).fontColor(C.ink)
          .onClick(() => this.reset())
      }.width('100%').enabled(!this.sending)
      Text(renderMathText(reply.question || this.turns[this.turn].input))
        .fontSize(F.subhead).fontWeight(W.bold).fontColor(C.ink).lineHeight(28).copyOption(CopyOptions.LocalDevice)
      if (this.turn > 0 && this.turns[this.turn].input !== reply.question) {
        Text('我说：' + this.turns[this.turn].input).fontSize(14).fontColor(C.inkMuted).lineHeight(22)
      }
      if (reply.steps.length) {
        Column({ space: 14 }) {
          Row({ space: 8 }) {
            Text(reply.knowledge || '随堂板书').fontSize(14).fontWeight(W.bold).fontColor('#B6F3DD')
              .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.shown + ' / ' + reply.steps.length).fontSize(14).fontColor('#E1F6F0')
          }.width('100%')
          ForEach(reply.steps.slice(0, this.shown), (step: string, i: number) => {
            Row({ space: 10 }) {
              Text(String(i + 1)).fontSize(14).fontWeight(W.bold).fontColor('#144F45').width(24).height(24)
                .textAlign(TextAlign.Center).backgroundColor(i + 1 === this.shown ? '#FFE79E' : '#D5F0E9').borderRadius(12)
              Text(renderMathText(step)).fontColor('#FAFFFC').fontSize(17).lineHeight(27)
                .layoutWeight(1).copyOption(CopyOptions.LocalDevice)
            }.width('100%').alignItems(VerticalAlign.Top)
          }, (step: string, i: number) => String(i) + step)
        }.width('100%').padding(18).borderRadius(R.card)
        .linearGradient({ angle: 143, colors: [['#195B4E', 0], ['#103B38', 1]] })
        Row({ space: 6 }) {
          Button('上一步').fontSize(14).height(40).layoutWeight(1).fontColor(C.ink).backgroundColor(C.surfaceAlt)
            .enabled(this.shown > 1).onClick(() => { this.shown--; })
          AiReadButton({ text: reply.steps[this.shown - 1], label: '朗读' })
          Button(this.shown === reply.steps.length ? '已讲完' : '下一步').fontSize(14).height(40).layoutWeight(1)
            .fontColor(C.surface).backgroundColor(C.tone('oral_unit'))
            .enabled(this.shown < reply.steps.length).onClick(() => { this.shown++; })
        }.width('100%').enabled(!this.sending)
      }
      if (this.shown >= reply.steps.length) {
        Column({ space: 8 }) {
          Row() {
            Text('课堂小结').fontSize(15).fontWeight(W.bold).fontColor(C.tone('oral_unit')).layoutWeight(1)
            AiReadButton({ text: reply.answer + '\n' + reply.tip, label: '听小结' })
          }.width('100%')
          Text(renderMathText(reply.answer)).fontSize(F.body).fontColor(C.ink).lineHeight(26)
            .copyOption(CopyOptions.LocalDevice)
        }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
        .backgroundColor(alpha(C.primary, 0.11)).borderRadius(R.control)
        if (reply.tip) {
          Text('轮到你了').fontSize(14).fontWeight(W.bold).fontColor(C.inkMuted)
          Text(renderMathText(reply.tip)).fontSize(F.body).fontWeight(W.medium).lineHeight(25).fontColor(C.ink)
        }
      }
      Row({ space: 8 }) {
        DuoIcon({ name: this.savedTurns.includes(this.turn) ? 'check' : 'bookmark', sz: 16, color: C.ink })
        Text(this.savedTurns.includes(this.turn) ? '已加入学习本' : '加入学习本')
          .fontColor(C.ink).fontSize(14).fontWeight(W.bold)
      }.width('100%').height(42).justifyContent(FlexAlign.Center).backgroundColor(C.surfaceAlt)
      .borderRadius(R.control).accessibilityGroup(true).onClick(() => this.bookmark())
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(R.large).backgroundColor(C.surface)
  }

  @Builder
  questionBox() {
    Column({ space: 12 }) {
      if (this.turns.length === 0) {
        this.questionStart()
      }
      TextArea({ text: this.draft, placeholder: this.turns.length ? '回答老师的问题，或者继续追问' : '输入问题，或补充题图里的题号' })
        .fontSize(F.body).fontColor(C.ink).placeholderColor(C.inkMuted)
        .width('100%').height(this.turns.length || this.photo ? 84 : 128)
        .backgroundColor(C.surfaceAlt).borderRadius(R.control).padding(12).maxLength(3000)
        .onChange((text: string) => {
          this.draft = text;
          this.errorText = '';
        })
      ForEach([this.lessonId + '-' + this.turn], (key: string) => {
        AiVoiceInput({ busy: this.sending || this.picking || this.showBooks,
          onText: (text: string) => {
            if (this.active() && !this.sending && key === this.lessonId + '-' + this.turn) {
              this.draft = text.slice(0, 3000);
              this.errorText = '';
            }
          }
        })
      }, (key: string) => key)
      Text(this.turns.length ? '追问会发送本课主题、所选知识点和最近问答。' :
        '提问会将文字、已选题图和知识点发送给 DeepSeek。请遮住姓名等个人信息。本机仅保留文字记录。')
        .fontColor(C.inkMuted).fontSize(F.caption).lineHeight(19).width('100%')
      if (this.errorText) {
        Text(this.errorText).fontSize(14).fontColor(C.dangerDark).width('100%')
      }
      if (this.sending || this.picking) {
        Row({ space: 10 }) {
          LoadingProgress().width(22).height(22).color(C.secondary)
          Text(this.picking ? '正在准备题图' : '老师正在准备讲解…').fontSize(15).fontColor(C.ink)
        }.height(46).width('100%').justifyContent(FlexAlign.Center)
      } else {
        Row({ space: 10 }) {
          Button('给点提示', { type: ButtonType.Normal }).layoutWeight(1).height(46)
            .fontSize(15).fontColor(C.ink).backgroundColor(C.surfaceAlt).borderRadius(R.control)
            .onClick(() => this.send('提示'))
          Button(this.errorText ? '重试' : (this.turns.length ? '回答 / 追问' : '开始讲解'), { type: ButtonType.Normal })
            .layoutWeight(1.5).height(46).fontSize(F.body).fontWeight(W.bold).fontColor(C.surface)
            .backgroundColor(C.tone('oral_unit')).borderRadius(R.control)
            .onClick(() => this.send(this.errorText ? this.retryMode : (this.turns.length ? '答疑' : '讲解')))
        }.width('100%')
      }
    }.width('100%').padding(16).backgroundColor(C.surface).borderRadius(R.large)
    .enabled(!this.sending && !this.picking)
  }

  build() {
    if (this.showHistory) {
      TeacherArchive({
        onClose: () => { this.showHistory = false; },
        onOpen: (row: TeacherRecord) => this.openRecord(row),
        onRemoved: (id: string) => {
          if (this.lessonId && (!id || id === this.lessonId)) {
            this.reset();
          }
        }
      })
    } else {
      Column() {
        TitleBar({ title: 'AI 老师', sideWidth: 84, onBack: () => Router.shared.handleBack() }) {
          Text('课堂记录').fontSize(15).fontColor(C.ink).fontWeight(W.bold).padding(8)
            .enabled(!this.sending && !this.picking)
            .onClick(() => { this.showHistory = true; })
        }
        Scroll(this.scroller) {
          Column({ space: 14 }) {
            if (this.turns.length > 0) {
              ForEach([this.turn], (index: number) => {
                this.board(this.turns[index].reply)
              }, (index: number) => this.lessonId + '-' + index)
            }
            this.questionBox()
          }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).padding(16)
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      }.width('100%').height('100%')
      .linearGradient({ angle: 150, colors: [[mix('#60EEC8', C.surface, 0.16), 0],
        [C.tone('oral_paper'), 0.42]] })
    }
  }
}
