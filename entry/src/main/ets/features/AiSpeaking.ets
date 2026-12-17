import { AiReadButton, AiVoiceInput } from '../components/AiVoice';
import { ChunkyButton, DuoIcon, SmallChunkyButton, TitleBar } from '../components/Kit';
import { C, CONTENT_MAX_W, F, R, W, alpha } from '../design/Theme';
import { ORAL_GRADES } from '../domain/OralMath';
import { GRADED_ENGLISH, ROLE_PLAYS, SPEAKING_SCENES, SpeakingLesson, SpeakingLine, SpeakingScene,
  SpokenWord, WordMatch, matchWords } from '../domain/Speaking';
import { Book, Passage, PassageSentence } from '../models/Types';
import { AiAnswer, askAi } from '../services/AiApi';
import { SpeechPlayer, watchSpeech } from '../services/AiSpeech';
import { DataLoader } from '../services/DataLoader';
import { Files } from '../services/Files';
import { LearnerStore } from '../stores/LearnerStore';
import { ProgressStore } from '../stores/ProgressStore';
import { SpeakingHistory, SpeakingRecord, SpeakingTurn } from '../stores/SpeakingHistory';
import { Router } from './Router';

type SpeakingMode = '跟读' | '分角色' | 'AI 对话' | '记录';
const MODES: SpeakingMode[] = ['跟读', '分角色', 'AI 对话', '记录'];

function choices(labels: string[]): SelectOption[] {
  return labels.map((label: string): SelectOption => {
    return { value: label };
  });
}

function readingLessons(grade: number): SpeakingLesson[] {
  const lessons: SpeakingLesson[] = [];
  const active = ProgressStore.shared.activeBookId;
  const books = DataLoader.loadSiteIndex().books.filter((b: Book): boolean => b.subject === 'english' && b.grade === grade);
  books.sort((a: Book, b: Book): number => Number(b.id === active) - Number(a.id === active));
  books.forEach((book: Book): void => {
    const downloaded = DataLoader.loadPassages(book.id);
    downloaded?.passages?.forEach((passage: Passage): void => {
      const lines: SpeakingLine[] = [];
      passage.sentences?.forEach((sentence: PassageSentence): void => {
        const text = sentence.text?.trim() ?? '';
        if (/[a-z]/i.test(text) && text.length <= 500) {
          lines.push({ text: text, path: sentence.audio ?? '' });
        }
      });
      if (lines.length > 0) {
        lessons.push({ title: book.semesterName + ' · ' + passage.title, lines: lines });
      }
    });
  });
  lessons.push(GRADED_ENGLISH[grade - 1]);
  return lessons;
}

function feedback(reply: AiAnswer): string {
  return reply.steps.concat([reply.tip]).filter((part: string): boolean => part.trim().length > 0).join('\n');
}

function recordTime(time: number): string {
  const date = new Date(time);
  return `${date.getMonth() + 1}月${date.getDate()}日 ${date.getHours()}:${String(date.getMinutes()).padStart(2, '0')}`;
}

@ComponentV2
export struct AiSpeakingPage {
  @Local mode: SpeakingMode = '跟读';
  @Local grade: number = 3;
  @Local lessons: SpeakingLesson[] = [GRADED_ENGLISH[2]];
  @Local lessonIndex: number = 0;
  @Local lineIndex: number = 0;
  @Local role: number = 0;
  @Local revision: number = 0;
  @Local attempt: SpeakingRecord | null = null;
  @Local comparison: WordMatch | null = null;
  @Local sceneIndex: number = 0;
  @Local turns: SpeakingTurn[] = [];
  @Local helpIndex: number = -1;
  @Local draft: string = '';
  @Local history: SpeakingRecord[] = [];
  @Local busy: boolean = false;
  @Local errorText: string = '';
  private learnerId: string = '';
  private chatId: string = '';
  private request: number = 0;
  private showLatest: boolean = false;
  private scroller: Scroller = new Scroller();
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    const store = ProgressStore.shared;
    const book = DataLoader.loadSiteIndex().books.find((b: Book): boolean => b.id === store.activeBookId);
    const grade = book?.grade ?? store.selectedGrade;
    this.grade = grade >= 1 && grade <= 6 ? grade : 3;
    this.lessons = readingLessons(this.grade);
    this.unsubscribe = watchSpeech((): void => this.cancelRequest());
  }

  aboutToDisappear(): void {
    this.unsubscribe();
  }

  private cancelRequest(): void {
    this.request++;
    this.busy = false;
    this.errorText = '';
  }

  private current(run: number): boolean {
    return run === this.request && this.learnerId === LearnerStore.shared.activeId;
  }

  private resetLine(index: number): void {
    this.cancelRequest();
    SpeechPlayer.stopAll();
    this.lineIndex = index;
    this.attempt = null;
    this.comparison = null;
    this.revision++;
    this.showLatest = false;
    this.scroller.scrollEdge(Edge.Top);
  }

  private resetChat(scene: number): void {
    this.resetLine(0);
    this.helpIndex = -1;
    this.sceneIndex = scene;
    this.turns = [];
    this.draft = '';
    this.chatId = Files.uuid();
  }

  private switchMode(mode: SpeakingMode): void {
    this.mode = mode;
    this.lessonIndex = 0;
    this.role = 0;
    this.resetChat(0);
    if (mode === '记录') {
      try {
        this.history = SpeakingHistory.read(this.learnerId);
      } catch (e) {
        this.history = [];
        this.errorText = '暂时无法读取练习记录';
      }
    } else if (mode === '跟读') {
      this.lessons = readingLessons(this.grade);
    } else if (mode === '分角色') {
      this.lessons = ROLE_PLAYS;
    }
  }

  private lesson(): SpeakingLesson {
    return this.lessons[this.lessonIndex];
  }

  private line(): SpeakingLine {
    return this.lesson().lines[this.lineIndex];
  }

  private myTurn(): boolean {
    return this.mode === '跟读' || this.lineIndex % 2 === this.role;
  }

  private persist(record: SpeakingRecord): void {
    try {
      SpeakingHistory.save(this.learnerId, record);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '练习记录保存失败，请检查存储空间' });
    }
  }

  private evaluate(transcript: string): void {
    this.cancelRequest();
    const line = this.line();
    const record: SpeakingRecord = {
      id: Files.uuid(), title: this.lesson().title.replace(/^复习 · /, ''), grade: this.grade, time: Date.now(),
      reference: line.text, path: line.path ?? '', heard: transcript, help: '', turns: []
    };
    this.comparison = matchWords(line.text, transcript);
    this.attempt = record;
    this.persist(record);
  }

  private async coach(): Promise<void> {
    const entry = this.attempt;
    if (!entry || this.busy) {
      return;
    }
    const run = ++this.request;
    this.busy = true;
    this.errorText = '';
    try {
      const reply = await askAi({
        task: 'speak', mode: '纠音', grade: entry.grade,
        text: entry.heard.slice(0, 3000), context: entry.reference
      });
      if (this.current(run)) {
        const updated: SpeakingRecord = {
          id: entry.id, title: entry.title, time: entry.time, grade: entry.grade, reference: entry.reference,
          path: entry.path, heard: entry.heard, turns: [], help: feedback(reply)
        };
        if (!updated.help) {
          throw new Error('没有收到练习提示，请重试');
        }
        this.attempt = updated;
        this.persist(updated);
      }
    } catch (e) {
      if (this.current(run)) {
        this.errorText = (e as Error).message || '暂时无法获取提示';
      }
    } finally {
      if (this.current(run)) {
        this.busy = false;
      }
    }
  }

  private scene(): SpeakingScene {
    return SPEAKING_SCENES[this.sceneIndex];
  }

  private async send(): Promise<void> {
    const text = this.draft.trim();
    if (this.busy || !text) {
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    const run = ++this.request;
    const scene = this.scene();
    const recent = this.turns.slice(-8).map((turn: SpeakingTurn): string =>
      '学生：' + turn.learner + '\n老师：' + turn.teacher).join('\n');
    this.busy = true;
    this.errorText = '';
    try {
      const reply = await askAi({
        task: 'speak', mode: '对话', text: text, grade: this.grade,
        context: '场景：' + scene.goal + '\n老师：' + scene.opening + '\n' + recent.slice(-3600)
      });
      if (!this.current(run)) {
        return;
      }
      if (!reply.answer.trim()) {
        throw new Error('没有收到英文回答，请重试');
      }
      const turn: SpeakingTurn = { learner: text, teacher: reply.answer, help: feedback(reply) };
      this.helpIndex = -1;
      this.showLatest = true;
      this.turns = this.turns.concat([turn]).slice(-20);
      this.draft = '';
      this.persist({
        id: this.chatId, title: scene.title, grade: this.grade, time: Date.now(), reference: scene.opening,
        path: '', heard: '', help: '', turns: this.turns
      });
      this.scroller.scrollEdge(Edge.Bottom);
    } catch (e) {
      if (this.current(run)) {
        this.errorText = (e as Error).message || '对话失败，请重试';
      }
    } finally {
      if (this.current(run)) {
        this.busy = false;
      }
    }
  }

  private review(record: SpeakingRecord): void {
    this.grade = record.grade;
    if (record.turns.length > 0) {
      this.mode = 'AI 对话';
      this.resetChat(Math.max(0, SPEAKING_SCENES.findIndex((scene: SpeakingScene): boolean =>
        scene.title === record.title)));
      this.chatId = record.id;
      this.showLatest = true;
      this.turns = record.turns;
    } else {
      this.mode = '跟读';
      this.resetLine(0);
      const retry: SpeakingLesson = {
        title: '复习 · ' + record.title, lines: [{ text: record.reference, path: record.path }]
      };
      this.lessons = [retry].concat(readingLessons(this.grade));
      this.lessonIndex = 0;
      this.attempt = record;
      this.comparison = matchWords(record.reference, record.heard);
    }
  }

  @Builder
  header() {
    Row({ space: 4 }) {
      ForEach(MODES, (mode: SpeakingMode) => {
        Text(mode).fontSize(15).fontWeight(W.bold).fontColor(C.ink).height(40)
          .textAlign(TextAlign.Center).layoutWeight(1).borderRadius(R.control)
          .backgroundColor(mode === this.mode ? C.surface : Color.Transparent)
          .accessibilityText(mode + (mode === this.mode ? '，已选中' : ''))
          .onClick(() => {
            if (this.mode !== mode) {
              this.switchMode(mode);
            }
          })
      }, (mode: SpeakingMode) => mode)
    }.width('100%').padding(4).backgroundColor(C.bgSofter).borderRadius(R.card)
  }

  @Builder
  selectTopic() {
    Row({ space: 8 }) {
      Select(choices(ORAL_GRADES)).selected(this.grade - 1).value(ORAL_GRADES[this.grade - 1])
        .font({ size: 14, weight: W.bold }).fontColor(C.ink).backgroundColor(C.surface)
        .onSelect((index: number) => {
          if (index >= 0 && index < ORAL_GRADES.length && index + 1 !== this.grade) {
            this.grade = index + 1;
            this.switchMode(this.mode);
          }
        })
      if (this.mode === 'AI 对话') {
        Select(choices(SPEAKING_SCENES.map((s: SpeakingScene): string => s.title)))
          .selected(this.sceneIndex).value(this.scene().title).layoutWeight(1)
          .font({ size: 14, weight: W.bold }).fontColor(C.ink).backgroundColor(C.surface)
          .onSelect((index: number) => {
            if (index >= 0 && index < SPEAKING_SCENES.length && index !== this.sceneIndex) {
              this.resetChat(index);
            }
          })
      } else {
        Select(choices(this.lessons.map((lesson: SpeakingLesson): string => lesson.title)))
          .selected(this.lessonIndex).value(this.lesson().title).layoutWeight(1)
          .font({ size: 14, weight: W.bold }).fontColor(C.ink).backgroundColor(C.surface)
          .onSelect((index: number) => {
            if (index >= 0 && index < this.lessons.length && index !== this.lessonIndex) {
              this.lessonIndex = index;
              this.resetLine(0);
            }
          })
      }
    }.width('100%')
  }

  @Builder
  wordRow(list: SpokenWord[]) {
    Text() {
      ForEach(list, (word: SpokenWord) => {
        Span(word.text + ' ').fontWeight(W.bold)
          .fontColor(word.matched ? C.ink : C.tone('option_wrong_ink'))
      }, (word: SpokenWord, index: number) => `${index}-${word.text}-${word.matched}`)
    }.fontSize(F.subhead).lineHeight(27).width('100%')
  }

  @Builder
  scoreCard(result: WordMatch) {
    Column({ space: 10 }) {
      Row() {
        Text('词序匹配').fontSize(F.body).fontWeight(W.heavy).fontColor(C.ink)
        Blank()
        Text(`${result.score}%`).fontSize(F.heading).fontWeight(W.black).fontColor(C.tone('oral_unit'))
      }.width('100%')
      this.wordRow(result.target)
      Text('识别结果').fontSize(F.caption).fontWeight(W.bold).fontColor(C.inkMuted)
      if (result.heard.length > 0) {
        this.wordRow(result.heard)
      } else {
        Text(this.attempt?.heard ?? '').fontSize(F.body).fontColor(C.ink)
      }
      if (result.missing.length > 0) {
        Text('可能漏读或读错顺序  ' + result.missing.join(' · ')).fontSize(F.body).fontColor(C.tone('option_wrong_ink'))
      }
      if (result.extras.length > 0) {
        Text('可能多读  ' + result.extras.join(' · ')).fontSize(F.body).fontColor(C.tone('option_wrong_ink'))
      }
      Text('按语音识别出的英文单词和顺序比对，识别有误时可以重录。')
        .lineHeight(19).fontSize(F.caption).fontColor(C.inkMuted)
      if (this.attempt?.help) {
        Divider().color(C.border)
        Text(this.attempt?.help ?? '').fontSize(F.body).fontColor(C.ink).lineHeight(25)
      } else {
        SmallChunkyButton({
          label: this.busy ? '正在分析…' : (this.errorText ? '重新获取' : '看 AI 纠音建议'),
          active: !this.busy, icon: 'sparkles', bgColor: C.secondary, shadowColor: C.secondaryDark,
          onTap: () => this.coach()
        }).width('100%')
      }
    }.alignItems(HorizontalAlign.Start).padding(16).width('100%').backgroundColor(C.surface).borderRadius(R.card)
  }

  @Builder
  practice() {
    if (this.mode === '分角色') {
      Row({ space: 10 }) {
        ForEach(['A', 'B'], (letter: string, index: number) => {
          Text('我读 ' + letter).fontColor(C.ink).fontWeight(W.bold).fontSize(F.body)
            .layoutWeight(1).height(40).textAlign(TextAlign.Center)
            .backgroundColor(this.role === index ? alpha(C.primary, 0.18) : C.surface).borderRadius(R.control)
            .onClick(() => {
              if (this.role !== index) {
                this.role = index;
                this.resetLine(0);
              }
            })
        }, (letter: string) => letter)
      }.width('100%')
      if (this.lineIndex > 0) {
        Text('上一句   ' + this.lesson().lines[this.lineIndex - 1].text)
          .fontColor(C.inkMuted).fontSize(F.body).lineHeight(22).width('100%')
      }
    }
    Column({ space: 14 }) {
      Row() {
        Text(this.mode === '分角色' ?
          (this.lineIndex % 2 === 0 ? 'A' : 'B') + (this.myTurn() ? ' · 轮到你了' : ' · 听搭档读') : '听一听，跟着读')
          .fontWeight(W.bold).fontSize(F.body).fontColor(C.ink)
        Blank()
        Text(`${this.lineIndex + 1} / ${this.lesson().lines.length}`).fontSize(F.caption).fontColor(C.inkMuted)
      }.width('100%')
      Text(this.line().text).fontWeight(W.heavy).fontSize(24).fontColor(C.ink).lineHeight(34)
        .width('100%').textAlign(TextAlign.Start)
      AiReadButton({ text: this.line().text, path: this.line().path ?? '', label: this.myTurn() ? '听示范' : '听搭档读' })
      if (this.myTurn()) {
        Divider().color(C.border)
        ForEach([this.revision], (revision: number) => {
          AiVoiceInput({
            keepReplay: true, busy: this.busy,
            onText: (value: string) => {
              if (revision === this.revision) {
                this.evaluate(value);
              }
            }
          })
        }, (revision: number) => revision.toString())
      }
    }.alignItems(HorizontalAlign.Start).padding(18).width('100%').borderRadius(R.large)
    .backgroundColor(C.surface).border({ width: 1, color: C.border, radius: R.large })
    if (this.comparison !== null) {
      ForEach([this.comparison], (result: WordMatch) => {
        this.scoreCard(result)
      }, (_result: WordMatch) => this.attempt?.id ?? '')
    }
    Row({ space: 10 }) {
      ChunkyButton({
        label: '上一句', variant: this.lineIndex > 0 ? 'ghost' : 'disabled',
        onTap: () => this.resetLine(this.lineIndex - 1)
      }).layoutWeight(1)
      ChunkyButton({
        label: this.lineIndex + 1 < this.lesson().lines.length ? '下一句' : '从头练',
        onTap: () => this.resetLine((this.lineIndex + 1) % this.lesson().lines.length)
      }).layoutWeight(1)
    }.width('100%')
  }

  @Builder
  teacher(text: string, tip: string, index: number) {
    Column({ space: 10 }) {
      Text(text).fontWeight(W.bold).fontSize(F.subhead).lineHeight(26).fontColor(C.ink)
      Row() {
        AiReadButton({ text: text, label: '听回答' })
        if (tip) {
          Blank()
          Text(this.helpIndex === index ? '收起建议' : '看中文建议')
            .fontSize(14).fontWeight(W.bold).fontColor(C.tone('oral_unit')).height(40)
            .onClick(() => { this.helpIndex = this.helpIndex === index ? -1 : index; })
        }
      }.width('100%')
      if (tip && this.helpIndex === index) {
        Divider().color(C.border)
        Text(tip).fontSize(15).lineHeight(22).fontColor(C.inkLight)
      }
    }.padding(14).alignItems(HorizontalAlign.Start).width('100%').backgroundColor(C.surface).borderRadius(R.card)
  }

  @Builder
  conversation() {
    Row({ space: 8 }) {
      Text(this.scene().goal).fontSize(F.body).fontWeight(W.bold).fontColor(C.ink).layoutWeight(1)
      Text('重新开始').fontSize(F.caption).fontColor(C.inkMuted).height(40)
        .onClick(() => this.resetChat(this.sceneIndex))
    }.width('100%')
    ForEach([this.scene().opening], (opening: string) => {
      this.teacher(opening, '', -1)
    }, (opening: string) => opening)
    ForEach(this.turns, (pair: SpeakingTurn, index: number) => {
      Row() {
        Blank()
        Text(pair.learner).fontSize(F.body).fontWeight(W.bold).lineHeight(24).fontColor(C.ink)
          .constraintSize({ maxWidth: '90%' }).padding(14).borderRadius(R.card).backgroundColor(alpha(C.primary, 0.18))
      }.width('100%')
      this.teacher(pair.teacher, pair.help, index)
    }, (pair: SpeakingTurn, index: number) => `${index}-${pair.learner}-${pair.teacher}`)
    Column({ space: 10 }) {
      ForEach([this.revision], (revision: number) => {
        AiVoiceInput({ busy: this.busy, onText: (value: string) => {
          if (revision === this.revision) {
            this.draft = value.slice(0, 1000);
            this.errorText = '';
          }
        } })
      }, (revision: number) => revision.toString())
      TextArea({ text: this.draft, placeholder: '输入英文，或录音识别后修改' }).fontSize(F.body)
        .enabled(!this.busy).height(80).padding(12).maxLength(1000).borderRadius(R.control)
        .backgroundColor(C.surfaceAlt).fontColor(C.ink).placeholderColor(C.inkMuted)
        .onChange((value: string) => { this.draft = value; })
      ChunkyButton({
        label: this.busy ? '等待回复…' : (this.errorText ? '重新发送' : '发送'), icon: 'rocket',
        variant: this.busy || !this.draft.trim() ? 'disabled' : 'primary', onTap: () => this.send()
      })
    }.padding(14).width('100%').backgroundColor(C.surface).borderRadius(R.card)
  }

  @Builder
  records() {
    if (this.history.length === 0 && !this.errorText) {
      Text('跟读或完成一轮对话后，可以来这里复习。').fontSize(F.body).fontColor(C.inkMuted).margin({ top: 50 })
    } else {
      Text('本机保留最近 60 次练习的文字记录，每段对话保留最近 20 轮。')
        .fontSize(F.caption).lineHeight(19).fontColor(C.inkMuted).width('100%')
      ForEach(this.history, (entry: SpeakingRecord) => {
        Row({ space: 10 }) {
          Column({ space: 8 }) {
            Text(recordTime(entry.time) + ' · ' + entry.title).fontSize(F.caption).fontWeight(W.bold)
              .fontColor(C.inkMuted).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(entry.turns.length ? entry.turns[entry.turns.length - 1].learner : entry.reference)
              .fontSize(F.body).fontColor(C.ink).fontWeight(W.bold).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(entry.turns.length ? '继续对话' : `词序匹配 ${matchWords(entry.reference, entry.heard).score}% · 再练一次`)
              .fontSize(F.caption).fontColor(C.tone('oral_unit')).fontWeight(W.bold)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          DuoIcon({ name: 'chevronRight', color: C.inkMuted, sz: 16 })
        }.padding(16).width('100%').backgroundColor(C.surface).borderRadius(R.card)
        .onClick(() => this.review(entry))
      }, (entry: SpeakingRecord) => entry.id)
    }
  }

  build() {
    Column() {
      TitleBar({ title: '英语口语', onBack: () => Router.shared.pop() })
      Column({ space: 12 }) {
        this.header()
        if (this.mode !== '记录') {
          this.selectTopic()
        }
        Scroll(this.scroller) {
          Column({ space: 12 }) {
            if (this.mode === '记录') {
              this.records()
            } else if (this.mode === 'AI 对话') {
              this.conversation()
            } else {
              this.practice()
            }
            if (this.errorText) {
              Text(this.errorText).fontColor(C.danger).fontSize(F.caption).width('100%')
            }
          }.width('100%').padding({ bottom: 24 })
          .onAreaChange(() => {
            if (this.showLatest) {
              this.showLatest = false;
              this.scroller.scrollEdge(Edge.Bottom);
            }
          })
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).layoutWeight(1)
      .padding({ top: 12, left: 16, right: 16 })
    }.width('100%').height('100%').backgroundColor(C.bg)
  }
}
