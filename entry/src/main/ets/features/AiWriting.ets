import { DuoIcon, TitleBar } from '../components/Kit';
import { AiReadButton, AiVoiceInput } from '../components/AiVoice';
import { C, F, R, W, CONTENT_MAX_W, alpha, mix } from '../design/Theme';
import { WritingTopic, writingTopics } from '../domain/WritingTopics';
import { Book } from '../models/Types';
import { AiAnswer, askAi } from '../services/AiApi';
import { pickAiImage } from '../services/AiImage';
import { Files } from '../services/Files';
import { LearnerStore } from '../stores/LearnerStore';
import { ProgressStore } from '../stores/ProgressStore';
import { HistoryKind, LessonTurn, TeacherHistory, TeacherRecord } from '../stores/TeacherHistory';
import { allBooks } from './Books';
import { AppRoute, Router } from './Router';
import { TeacherArchive } from './TeacherArchive';

const GRADES: string[] = ['一年级', '二年级', '三年级', '四年级', '五年级', '六年级'];
const GENRES: string[] = ['不限', '写人', '记事', '写景', '状物', '日记', '想象', '说明文', '读后感', '书信'];
const ENGLISH_GENRES: string[] = ['不限', '人物介绍', '记事', '日记', '书信', '故事'];
type WritingMode = '思路' | '范文' | '审题' | '选材' | '素材';

@ComponentV2
export struct AiWritingPage {
  @Param unitMode: boolean = false;
  @Local grade: number = 3;
  @Local upper: boolean = true;
  @Local english: boolean = false;
  @Local promptText: string = '';
  @Local details: string = '';
  @Local genre: string = '不限';
  @Local lengthText: string = '300';
  @Local photo: string = '';
  @Local pickingPhoto: boolean = false;
  @Local choices: WritingTopic[] = [];
  @Local topic: WritingTopic | null = null;
  @Local sheetOpen: boolean = false;
  @Local mode: WritingMode = '思路';
  @Local warning: string = '';
  @Local working: boolean = false;
  @Local result: AiAnswer | null = null;
  @Local failed: string = '';
  @Local showHistory: boolean = false;
  private recordId: string = '';
  private requestId: number = 0;
  private learner: string = '';
  private route: AppRoute | null = null;
  private books: Book[] = [];
  private unsubscribe: () => void = () => {};
  private unsubscribeLearner: () => void = () => {};

  aboutToAppear(): void {
    this.learner = LearnerStore.shared.activeId;
    this.route = Router.shared.top;
    this.unsubscribe = Router.shared.interceptBack((): boolean => this.back());
    this.unsubscribeLearner = LearnerStore.shared.onChange((): void => {
      if (this.learner !== LearnerStore.shared.activeId) {
        this.requestId++;
        this.showHistory = false;
        this.working = false;
        this.result = null;
        this.failed = '';
        this.selectTopic(null);
      }
    });
    const store = ProgressStore.shared;
    this.books = allBooks();
    const current = this.books.find((book: Book): boolean => book.id === store.activeBookId);
    const selected = store.selectedGrade || current?.grade || 3;
    this.grade = selected >= 1 && selected <= 6 ? selected : 3;
    this.upper = current?.grade !== this.grade || current?.semester !== 'down';
    this.lengthText = this.defaultLength();
    if (this.unitMode) {
      this.mode = '审题';
      this.refreshTopics();
    }
  }

  aboutToDisappear(): void {
    this.requestId++;
    this.unsubscribe();
    this.unsubscribeLearner();
    this.photo = '';
  }

  private kind(): HistoryKind {
    return this.unitMode ? '单元作文' : '闪电写手';
  }

  private saveHistory(answer: AiAnswer): void {
    this.recordId = Files.uuid();
    const turn: LessonTurn = { input: this.promptText, reply: answer };
    const record: TeacherRecord = {
      id: this.recordId, title: this.promptText || answer.question || this.mode,
      grade: this.grade, updated: Date.now(), turns: [turn],
      writing: {
        details: this.details, genre: this.genre, wordCount: Number(this.lengthText),
        upper: this.upper, english: this.english, mode: this.mode
      }
    };
    try {
      TeacherHistory.save(this.learner, this.kind(), record);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '本次写作未能存入历史记录' });
    }
  }

  private openHistory(record: TeacherRecord): void {
    const settings = record.writing;
    if (!settings || !this.current(this.requestId)) {
      return;
    }
    this.recordId = record.id;
    this.grade = record.grade;
    this.upper = settings.upper;
    this.english = settings.english;
    this.mode = settings.mode as WritingMode;
    this.lengthText = String(settings.wordCount);
    this.genre = settings.genre;
    this.details = settings.details;
    this.promptText = (record.turns[0].input || record.title).slice(0, 500);
    if (this.unitMode) {
      this.choices = writingTopics(this.books, this.grade, this.upper);
      this.topic = this.choices.find((item: WritingTopic) => item.title === this.promptText) ?? null;
    }
    this.warning = '';
    this.failed = '';
    this.photo = '';
    this.result = record.turns[0].reply;
    this.showHistory = false;
  }

  private discuss(answer: AiAnswer): void {
    const title = this.promptText || answer.question;
    const text = ['请指导我改进这篇' + (this.english ? '英语' : '语文') + '作文。', title.slice(0, 500),
      this.details.slice(0, 400), this.mode + '：' + answer.answer].join('\n');
    const route = AppRoute.item('aiTeacher', '', text.slice(0, 3000));
    route.grade = this.grade;
    Router.shared.push(route);
  }

  private defaultLength(): string {
    return String(this.english ? this.grade * 10 + 20 : this.grade * 100);
  }

  private selectedTab(outputMode: boolean): string {
    if (outputMode) {
      return this.mode;
    }
    if (this.unitMode) {
      return this.upper ? '上册' : '下册';
    }
    return this.english ? '英语' : '语文';
  }

  private changeTab(item: string, outputMode: boolean): void {
    if (item === this.selectedTab(outputMode)) {
      return;
    }
    if (outputMode) {
      this.mode = item as WritingMode;
    } else if (this.unitMode) {
      this.upper = item === '上册';
      this.refreshTopics();
    } else {
      this.english = item === '英语';
      this.genre = '不限';
      this.lengthText = this.defaultLength();
      this.warning = '';
    }
  }

  private back(): boolean {
    if (Router.shared.top !== this.route) {
      return false;
    }
    if (this.sheetOpen) {
      this.sheetOpen = false;
      return true;
    }
    if (this.working || this.failed || this.result !== null) {
      this.requestId++;
      this.recordId = '';
      this.working = false;
      this.failed = '';
      this.result = null;
      return true;
    }
    return false;
  }

  private current(id: number): boolean {
    return this.requestId === id && this.learner === LearnerStore.shared.activeId && this.route === Router.shared.top;
  }

  private refreshTopics(): void {
    this.choices = writingTopics(this.books, this.grade, this.upper);
    this.selectTopic(this.choices.length ? this.choices[0] : null);
  }

  private selectTopic(item: WritingTopic | null): void {
    this.recordId = '';
    this.topic = item;
    this.promptText = item?.title ?? '';
    this.details = item?.guide ?? '';
    this.genre = item?.genre ?? '不限';
    this.photo = '';
    this.warning = '';
    this.sheetOpen = false;
  }

  private async choosePhoto(camera: boolean): Promise<void> {
    if (this.pickingPhoto) {
      return;
    }
    this.pickingPhoto = true;
    this.warning = '';
    const id = ++this.requestId;
    try {
      const image = await pickAiImage(camera);
      if (image && this.current(id)) {
        this.photo = image;
      }
    } catch (error) {
      if (this.current(id)) {
        this.warning = (error as Error).message || '图片导入失败，请重新选择';
      }
    } finally {
      if (this.current(id)) {
        this.pickingPhoto = false;
      }
    }
  }

  private async generate(): Promise<void> {
    if (this.working || this.pickingPhoto || !this.current(this.requestId)) {
      return;
    }
    const title = this.promptText.trim();
    const requirement = this.details.trim();
    if (!title && !requirement && !this.photo) {
      this.warning = '先写下题目或要求，也可以拍下老师布置的题目。';
      return;
    }
    const length = Number(this.lengthText);
    if (!Number.isInteger(length) || length < 30 || length > 1200) {
      this.warning = '请填写 30 至 1200 之间的' + (this.english ? '词数' : '字数');
      return;
    }
    let text = title || (this.photo ? '请识别图片中的写作题目。' : '请根据要求拟题。');
    if (this.unitMode) {
      text = GRADES[this.grade - 1] + (this.upper ? '上册' : '下册') + '单元作文\n' + text;
    }
    if (requirement) {
      text += '\n写作要求：' + requirement;
    }
    this.warning = '';
    this.getUIContext().getFocusController().clearFocus();
    this.working = true;
    this.failed = '';
    this.result = null;
    const id = ++this.requestId;
    try {
      const answer = await askAi({
        task: 'writing', text: text, grade: this.grade, language: this.english ? '英语' : '中文',
        mode: this.mode, genre: this.genre, wordCount: length, imageBase64: this.photo || undefined
      });
      if (this.current(id)) {
        this.result = answer;
        this.saveHistory(answer);
      }
    } catch (error) {
      if (this.current(id)) {
        this.failed = (error as Error).message || '生成失败，请稍后重试';
      }
    } finally {
      if (this.current(id)) {
        this.working = false;
      }
    }
  }

  @Builder
  segmented(items: string[], outputMode: boolean) {
    Row({ space: 4 }) {
      ForEach(items, (item: string) => {
        Text(item).fontSize(15).fontWeight(item === this.selectedTab(outputMode) ? W.bold : W.medium)
          .fontColor(item === this.selectedTab(outputMode) ? C.tone('oral_unit') : C.inkMuted)
          .height(38).layoutWeight(1).textAlign(TextAlign.Center).borderRadius(R.control)
          .backgroundColor(item === this.selectedTab(outputMode) ? C.surface : Color.Transparent)
          .accessibilityText(item + (item === this.selectedTab(outputMode) ? '，已选' : ''))
          .onClick(() => this.changeTab(item, outputMode))
      }, (item: string) => item)
    }.width('100%').padding(4).backgroundColor(alpha(C.tone('oral_unit'), 0.08)).borderRadius(R.card)
  }

  @Builder
  topicSheet() {
    Column({ space: 12 }) {
      Text(GRADES[this.grade - 1] + (this.upper ? '上册' : '下册') + ' · 选择习作')
        .fontSize(F.subhead).fontWeight(W.bold).fontColor(C.ink)
      Scroll() {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            DuoIcon({ name: 'pencil', sz: 20, color: C.tone('oral_unit') })
            Text('自己输入题目').fontSize(F.body).fontWeight(W.bold).fontColor(C.tone('oral_unit'))
          }.width('100%').height(48).onClick(() => this.selectTopic(null))
          ForEach(this.choices, (item: WritingTopic) => {
            Row({ space: 8 }) {
              Column({ space: 5 }) {
                Text(item.source).fontSize(F.caption).fontColor(C.inkMuted)
                Text(item.title).fontSize(F.body).fontWeight(W.bold).fontColor(C.ink)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (this.topic?.title === item.title) {
                DuoIcon({ name: 'checkCircle', color: C.tone('oral_unit'), sz: 21 })
              }
            }.width('100%').padding(13).borderRadius(R.control).backgroundColor(C.tone('oral_paper'))
            .accessibilityGroup(true).onClick(() => this.selectTopic(item))
          }, (item: WritingTopic) => item.source + item.title)
        }.width('100%').padding({ bottom: 16 })
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({ left: 16, right: 16, top: 8 })
  }

  @Builder
  subjectPicker() {
    this.segmented(this.unitMode ? ['上册', '下册'] : ['语文', '英语'], false)
    GridRow({ columns: 6, gutter: 5 }) {
      ForEach(GRADES, (label: string, i: number) => {
        GridCol() {
          Text(label).maxFontSize(14).minFontSize(10).maxLines(1).fontWeight(W.medium)
            .fontColor(i + 1 === this.grade ? C.surface : C.ink)
            .backgroundColor(i + 1 === this.grade ? C.tone('oral_unit') : C.surface)
            .borderRadius(10).width('100%').height(38).textAlign(TextAlign.Center)
            .accessibilityText(label + (this.grade === i + 1 ? '，已选' : ''))
            .onClick(() => {
              if (this.grade !== i + 1) {
                this.grade = i + 1;
                this.lengthText = this.defaultLength();
                this.warning = '';
                if (this.unitMode) {
                  this.refreshTopics();
                }
              }
            })
        }
      }, (label: string) => label)
    }.width('100%')
    if (this.unitMode && this.choices.length > 0) {
      Row({ space: 12 }) {
        DuoIcon({ name: 'books', sz: 24, color: C.tone('oral_unit') })
        Column({ space: 4 }) {
          Text(this.topic?.source ?? '自拟习作').fontSize(F.caption).fontColor(C.inkMuted)
          Text(this.topic?.title ?? '自己输入题目').fontSize(F.body).fontWeight(W.bold).fontColor(C.ink)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text('换题').fontSize(14).fontWeight(W.bold).fontColor(C.tone('oral_unit'))
        DuoIcon({ name: 'chevronRight', sz: 14, color: C.tone('oral_unit') })
      }.padding(15).width('100%').backgroundColor(C.surface).borderRadius(R.card)
      .accessibilityGroup(true).onClick(() => { this.sheetOpen = true; })
      .bindSheet(this.sheetOpen, this.topicSheet(), {
        height: '78%', dragBar: true, backgroundColor: C.surface,
        onDisappear: () => { this.sheetOpen = false; }
      })
    }
  }

  @Builder
  attachment() {
    Row({ space: 10 }) {
      if (this.photo) {
        Image('data:image/jpeg;base64,' + this.photo).width(54).height(54)
          .objectFit(ImageFit.Cover).borderRadius(8).accessibilityText('已选写作题目图片')
        Text('已添加题图').fontSize(14).fontColor(C.inkMuted).layoutWeight(1)
        Button('移除').fontSize(14).fontColor(C.danger).backgroundColor(C.surfaceAlt).height(36)
          .onClick(() => { this.photo = ''; })
      } else {
        Button('拍照录题').fontSize(14).height(36).backgroundColor(C.surfaceAlt).fontColor(C.ink)
          .onClick(() => this.choosePhoto(true))
        Button('从相册选题').fontSize(14).height(36).backgroundColor(C.surfaceAlt).fontColor(C.ink)
          .onClick(() => this.choosePhoto(false))
        if (this.pickingPhoto) {
          LoadingProgress().width(20).height(20).color(C.tone('oral_unit'))
        }
      }
    }.width('100%')
  }

  @Builder
  writingForm() {
    Column({ space: 12 }) {
      this.subjectPicker()
      Column({ space: 10 }) {
        Text(this.unitMode && !this.topic ? '输入课本上的习作题目' : '作文题目')
          .fontSize(F.body).fontColor(C.ink).fontWeight(W.bold)
        TextArea({ text: this.promptText, placeholder: this.english ? '例如 My Best Friend' : '写下题目，或者说说你想写什么' })
          .fontSize(F.body).fontColor(C.ink).placeholderColor(C.inkMuted).backgroundColor(C.tone('oral_paper'))
          .height(74).padding(12).borderRadius(R.control).maxLength(500)
          .onChange((text: string) => { this.promptText = text; })
        this.attachment()
        Text('作文要求').fontSize(F.body).fontColor(C.ink).fontWeight(W.bold).margin({ top: 6 })
        TextArea({ text: this.details, placeholder: '可以补充老师的要求、要写的事情或自己的感受' })
          .fontSize(15).fontColor(C.ink).placeholderColor(C.inkMuted).backgroundColor(C.tone('oral_paper'))
          .height(104).padding(12).borderRadius(R.control).maxLength(2200)
          .onChange((text: string) => { this.details = text; })
        AiVoiceInput({ busy: this.working || this.pickingPhoto || this.sheetOpen, onText: (text: string) => {
          if (this.current(this.requestId) && !this.working) {
            if (!this.promptText && !this.photo && !this.details) {
              this.promptText = text.slice(0, 500);
              this.details = text.slice(500, 2700);
            } else {
              this.details = (this.details ? this.details + '\n' + text : text).slice(0, 2200);
            }
            this.warning = '';
          }
        } })
        Text('生成时会将题目、要求和选图发送给 DeepSeek，本机保留文字记录。请遮住姓名等个人信息。')
          .fontSize(F.caption).lineHeight(19).fontColor(C.inkMuted)
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(C.surface).borderRadius(R.card)
      Column({ space: 12 }) {
        Text('体裁').fontSize(F.body).fontColor(C.ink).fontWeight(W.bold)
        GridRow({ columns: this.english ? 3 : 5, gutter: 6 }) {
          ForEach(this.english ? ENGLISH_GENRES : GENRES, (item: string) => {
            GridCol() {
              Text(item).maxLines(1).minFontSize(11).maxFontSize(14)
                .fontWeight(item === this.genre ? W.bold : W.medium).height(36).width('100%')
                .textAlign(TextAlign.Center).borderRadius(10)
                .fontColor(item === this.genre ? C.tone('oral_unit') : C.inkMuted)
                .backgroundColor(item === this.genre ? alpha(C.tone('oral_unit'), 0.13) : C.tone('oral_paper'))
                .onClick(() => { this.genre = item; })
            }
          }, (item: string) => item)
        }.width('100%')
        Row({ space: 8 }) {
          Text(this.english ? '词数' : '字数').fontSize(F.body).fontColor(C.ink).fontWeight(W.bold)
          Text('30 – 1200').fontSize(F.caption).fontColor(C.inkMuted)
          Blank()
          TextInput({ text: this.lengthText, placeholder: '自定' }).type(InputType.Number).placeholderColor(C.inkMuted)
            .maxLength(4).width(88).height(40).borderRadius(10).backgroundColor(C.tone('oral_paper'))
            .fontSize(F.body).fontColor(C.ink).textAlign(TextAlign.Center)
            .onChange((text: string) => { this.lengthText = text; })
          Text(this.english ? '词' : '字').fontSize(14).fontColor(C.inkMuted)
        }.width('100%')
      }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
      .backgroundColor(C.surface).borderRadius(R.card)
    }.width('100%').padding(16).enabled(!this.pickingPhoto)
  }

  @Builder
  output(answer: AiAnswer) {
    Column({ space: 16 }) {
      Column({ space: 8 }) {
        Text(GRADES[this.grade - 1] + ' · ' + (this.english ? '英语' : '语文') + ' · ' + this.mode)
          .fontSize(F.caption).fontColor(C.tone('oral_unit')).fontWeight(W.bold)
        Text(answer.question || this.promptText || this.mode).fontSize(F.heading).fontWeight(W.heavy)
          .fontColor(C.ink).copyOption(CopyOptions.LocalDevice)
        Row({ space: 10 }) {
          AiReadButton({ text: answer.answer, label: '朗读' + this.mode })
          Blank()
          Button('问 AI 老师').fontSize(14).fontColor(C.ink).backgroundColor(alpha(C.secondary, 0.14))
            .onClick(() => this.discuss(answer))
        }.width('100%')
      }.alignItems(HorizontalAlign.Start).width('100%')
      Text(answer.answer).width('100%').fontSize(17).lineHeight(31).fontColor(C.ink)
        .copyOption(CopyOptions.LocalDevice).padding(18).backgroundColor(C.surface).borderRadius(R.card)
      if (answer.steps.length > 0) {
        Column({ space: 12 }) {
          Text('写作要点').fontSize(F.body).fontWeight(W.bold).fontColor(C.ink)
          ForEach(answer.steps, (step: string) => {
            Row({ space: 10 }) {
              Column().width(7).height(7).backgroundColor(C.tone('oral_unit')).borderRadius(4).margin({ top: 9 })
              Text(step).fontSize(F.body).fontColor(C.ink).lineHeight(25).layoutWeight(1)
                .copyOption(CopyOptions.LocalDevice)
            }.width('100%').alignItems(VerticalAlign.Top)
          })
        }.alignItems(HorizontalAlign.Start).width('100%').padding(16).borderRadius(R.card)
        .backgroundColor(C.surface)
      }
      if (answer.tip) {
        Row({ space: 8 }) {
          DuoIcon({ name: 'sparkles', sz: 19, color: C.fox })
          Text(answer.tip).fontSize(15).fontColor(C.inkMuted).lineHeight(24).layoutWeight(1)
        }.width('100%').alignItems(VerticalAlign.Top)
      }
    }.width('100%').padding(18)
  }

  private actionTitle(): string {
    if (this.mode === '审题') return '分析题目';
    if (this.mode === '选材') return '帮我选材';
    if (this.mode === '素材') return '积累素材';
    return this.mode === '范文' ? '写范文' : '理清思路';
  }

  @Builder
  actions() {
    Column({ space: 10 }) {
      if (this.warning) {
        Text(this.warning).fontSize(14).fontColor(C.dangerDark).width('100%')
      }
      if (this.result === null && !this.working && !this.failed) {
        this.segmented(this.unitMode ? ['审题', '选材', '范文', '素材'] : ['思路', '范文'], true)
      }
      Row({ space: 10 }) {
        if (this.result !== null || this.working || this.failed) {
          Button(this.working ? '取消' : '修改要求', { type: ButtonType.Normal }).height(46)
            .fontSize(16).fontColor(C.ink).backgroundColor(C.surfaceAlt).borderRadius(R.control)
            .layoutWeight(1).onClick(() => { this.back(); })
        }
        if (!this.working) {
          Button(this.failed ? '重试' : (this.result !== null ? '重新生成' : this.actionTitle()),
            { type: ButtonType.Normal }).height(46).fontSize(F.button).fontWeight(W.bold)
            .fontColor(C.surface).backgroundColor(C.tone('oral_unit')).borderRadius(R.control)
            .layoutWeight(1.6).enabled(!this.pickingPhoto).onClick(() => this.generate())
        }
      }.width('100%')
    }.padding({ top: 8, bottom: 14, left: 16, right: 16 }).width('100%').backgroundColor(C.surface)
  }

  build() {
    if (this.showHistory) {
      TeacherArchive({ kind: this.kind(), onClose: () => { this.showHistory = false; },
        onOpen: (record: TeacherRecord) => this.openHistory(record),
        onRemoved: (id: string) => {
          if (this.recordId && (!id || this.recordId === id)) {
            this.recordId = '';
            this.result = null;
            this.selectTopic(null);
          }
        }
      })
    } else {
      this.contentPage()
    }
  }

  @Builder
  contentPage() {
    Column() {
      TitleBar({ title: this.kind(), barColor: C.surface, sideWidth: 78,
        onBack: (): void => {
          if (!this.back()) {
            Router.shared.pop();
          }
        }
      }) {
        Text('写作记录').fontSize(15).fontWeight(W.bold).fontColor(C.ink).padding(8)
          .enabled(!this.pickingPhoto && !this.working).onClick(() => { this.showHistory = true; })
      }
      Column() {
        if (this.working || this.failed) {
          Column({ space: 12 }) {
            if (this.working) {
              LoadingProgress().width(42).height(42).color(C.tone('oral_unit'))
              Text('正在生成' + this.mode + '…').fontSize(F.body).fontColor(C.ink)
            } else {
              Text(this.failed).fontSize(F.body).fontColor(C.ink).textAlign(TextAlign.Center)
            }
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding(24)
        } else if (this.result !== null) {
          Scroll() {
            this.output(this.result)
          }.width('100%').layoutWeight(1).align(Alignment.Top)
        } else {
          Scroll() {
            this.writingForm()
          }.width('100%').layoutWeight(1).align(Alignment.Top)
        }
        this.actions()
      }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).layoutWeight(1)
    }.width('100%').height('100%')
    .linearGradient({ angle: 150, colors: [[mix('#68F6D1', C.surface, 0.17), 0],
      [C.tone('oral_paper'), 0.45]] })
  }
}
