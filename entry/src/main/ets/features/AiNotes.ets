import { CardBox, ChunkyButton, DuoIcon, ModalCard, Pill, SmallChunkyButton, TitleBar } from '../components/Kit';
import { AiReadButton } from '../components/AiVoice';
import { C, CONTENT_MAX_W, F, R, W, alpha } from '../design/Theme';
import { bookIdFromLessonId, subjectOf } from '../domain/Catalog';
import { SRS } from '../domain/Economy';
import { instructionText, readableWordOrderAnswer } from '../domain/Grade';
import { renderMathText } from '../domain/MathText';
import { oralBookIndex, oralTopicTitle } from '../domain/OralMath';
import { Book, MistakeEntry, Question } from '../models/Types';
import { AiAnswer, askAi } from '../services/AiApi';
import { DataLoader } from '../services/DataLoader';
import { ParentLock } from '../services/ParentLock';
import { LearnerStore } from '../stores/LearnerStore';
import { OralHistory, OralRecord, OralResponse } from '../stores/OralHistory';
import { ProgressStore } from '../stores/ProgressStore';
import { StudyNote, StudyNotes } from '../stores/StudyNotes';
import { ParentGate } from './Family';
import { AppRoute, Router } from './Router';

type NotebookTab = '我的收藏' | '课程错题' | '口算跳过';
const TABS: NotebookTab[] = ['我的收藏', '课程错题', '口算跳过'];

interface ReviewItem extends StudyNote {
  due?: boolean;
}

// 保留题型和选项，答疑、举一反三都只传题面。
function questionText(q: Question): string {
  let text = instructionText(q.type) + '\n' + q.question;
  if (q.type === 'word_order') {
    return text + '\n' + (q.options ?? []).join(' / ');
  }
  if (q.type === 'matching' || q.type === 'choice') {
    (q.options ?? []).forEach((option: string, i: number): void => {
      const label = q.type === 'matching' && i >= 4 ? String(i - 3) : String.fromCharCode(65 + i);
      text += '\n' + label + '. ' + option.replace(/^[A-D][.、]\s*/, '');
    });
  }
  return text;
}

function courseQuestions(due: MistakeEntry[]): ReviewItem[] {
  const books = DataLoader.loadSiteIndex().books;
  const key = (e: MistakeEntry): string => e.lessonId + '#' + e.question.id;
  const dueSet = new Set<string>(due.map(key));
  const others = ProgressStore.shared.progress.mistakesBank.filter((e: MistakeEntry): boolean => !dueSet.has(key(e)));
  return due.concat(others).map((e: MistakeEntry): ReviewItem => {
    const q = e.question;
    const bookId = bookIdFromLessonId(e.lessonId);
    const book = books.find((b: Book): boolean => b.id === bookId);
    const answer: AiAnswer = {
      subject: book ? subjectOf(book).label : '其他',
      knowledge: q.knowledge_point || e.lessonTitle || DataLoader.lessonTitle(e.lessonId) || '课程练习',
      question: questionText(q),
      steps: q.explanation ? [q.explanation] : [],
      answer: q.type === 'word_order' ? readableWordOrderAnswer(q.answer) : q.answer,
      tip: ''
    };
    return {
      id: key(e), solution: answer, mastered: SRS.isGraduated(e), due: dueSet.has(key(e)),
      grade: Math.min(6, Math.max(1, book?.grade ?? ProgressStore.shared.selectedGrade))
    };
  });
}

function skippedQuestions(id: string): StudyNote[] {
  const result: StudyNote[] = [];
  OralHistory.read(id).forEach((record: OralRecord, index: number): void => {
    const book = record.book ?? oralBookIndex(record.topicId);
    record.answers.forEach((response: OralResponse, i: number): void => {
      if (response.value !== '') {
        return;
      }
      const q = response.question;
      const gap = q.comparison || q.inline ? ' □ ' : ' = □ ';
      const answer: AiAnswer = {
        subject: '数学', knowledge: record.title ?? oralTopicTitle(record.topicId),
        question: (q.hint ? q.hint + '\n' : '') + q.left + gap + q.right,
        answer: q.answer, steps: [], tip: ''
      };
      result.push({
        id: `${record.date}-${index}-${i}`, grade: Math.floor((book % 12) / 2) + 1, solution: answer, mastered: false
      });
    });
  });
  return result;
}

@ComponentV2
export struct AiNotesPage {
  @Local tab: NotebookTab = '我的收藏';
  @Local rows: ReviewItem[] = [];
  @Local loadError: string = '';
  @Local dueCount: number = 0;
  @Local subject: string = '';
  @Local keyword: string = '';
  @Local pendingOnly: boolean = false;
  @Local limit: number = 24;
  @Local selected: StudyNote | null = null;
  @Local variant: AiAnswer | null = null;
  @Local revealed: boolean = false;
  @Local busy: boolean = false;
  @Local askError: string = '';
  @Local confirming: boolean = false;
  @Local gate: boolean = false;
  private learnerId: string = '';
  private route: AppRoute | null = null;
  private requestId: number = 0;
  private unsubscribe: () => void = () => {};
  private unsubscribeBack: () => void = () => {};
  private unsubscribeProgress: () => void = () => {};

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    this.route = Router.shared.top;
    this.reload();
    this.unsubscribe = Router.shared.onChange((): void => {
      if (this.active()) {
        this.reload();
      } else {
        this.cancelRequest();
      }
    });
    this.unsubscribeProgress = ProgressStore.shared.onChange((): void => {
      if (this.active() && this.tab === '课程错题') {
        this.reload();
      }
    });
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => this.active() && this.back());
  }

  aboutToDisappear(): void {
    this.cancelRequest();
    this.unsubscribe();
    this.unsubscribeProgress();
    this.unsubscribeBack();
  }

  private active(): boolean {
    return Router.shared.top === this.route && LearnerStore.shared.activeId === this.learnerId;
  }

  private reload(): void {
    this.loadError = '';
    try {
      if (this.tab === '课程错题') {
        const due = ProgressStore.shared.dueMistakes;
        this.dueCount = due.length;
        this.rows = courseQuestions(due);
      } else if (this.tab === '口算跳过') {
        this.rows = skippedQuestions(this.learnerId);
      } else {
        this.rows = StudyNotes.read(this.learnerId);
      }
    } catch (e) {
      this.rows = [];
      this.dueCount = 0;
      this.loadError = '暂时无法读取题目，请重试';
    }
  }

  private switchTab(tab: NotebookTab): void {
    this.tab = tab;
    this.subject = '';
    this.keyword = '';
    this.pendingOnly = false;
    this.limit = 24;
    this.reload();
  }

  private subjects(): string[] {
    return Array.from(new Set<string>(this.rows.map((note: StudyNote): string => note.solution.subject)));
  }

  private filtered(): ReviewItem[] {
    const key = this.keyword.trim().toLowerCase();
    return this.rows.filter((note: StudyNote): boolean =>
      (!this.pendingOnly || !note.mastered) && (!this.subject || this.subject === note.solution.subject) &&
        (note.solution.knowledge.toLowerCase().includes(key) || note.solution.question.toLowerCase().includes(key)));
  }

  private cancelRequest(): void {
    this.requestId++;
    this.busy = false;
  }

  private back(): boolean {
    if (this.gate) {
      this.gate = false;
    } else if (this.confirming) {
      this.confirming = false;
    } else if (this.selected !== null) {
      this.cancelRequest();
      this.askError = '';
      this.revealed = false;
      if (this.variant !== null) {
        this.variant = null;
      } else {
        this.selected = null;
      }
    } else {
      return false;
    }
    return true;
  }

  private resetToSaved(): void {
    this.cancelRequest();
    this.selected = null;
    this.variant = null;
    this.revealed = false;
    this.askError = '';
    this.switchTab('我的收藏');
  }

  private solve(text: string = ''): void {
    this.resetToSaved();
    Router.shared.push(AppRoute.item('aiSolve', '', text.slice(0, 3000)));
  }

  private async similar(note: StudyNote): Promise<void> {
    if (this.busy || !this.active()) {
      return;
    }
    const request = ++this.requestId;
    this.askError = '';
    this.busy = true;
    try {
      const result = await askAi({
        task: 'similar', grade: note.grade, text: note.solution.question.slice(0, 3000),
        context: note.solution.knowledge.slice(0, 4000)
      });
      if (request === this.requestId && this.active()) {
        if (result.question.trim() === note.solution.question.trim() ||
          result.question.trim() === this.variant?.question.trim()) {
          this.askError = '这道题和上一题重复了，请重新出题';
          return;
        }
        this.revealed = false;
        this.variant = result;
      }
    } catch (e) {
      if (request === this.requestId && this.active()) {
        this.askError = (e as Error).message || '出题失败，请再试一次';
      }
    } finally {
      if (request === this.requestId) {
        this.busy = false;
      }
    }
  }

  private save(answer: AiAnswer, grade: number): void {
    if (!this.active()) {
      return;
    }
    try {
      StudyNotes.save(this.learnerId, answer, grade);
      this.resetToSaved();
      this.getUIContext().getPromptAction().showToast({ message: '已加入我的收藏' });
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: (e as Error).message });
    }
  }

  private mark(note: StudyNote, mastered: boolean): void {
    if (!this.active()) {
      return;
    }
    try {
      StudyNotes.mark(this.learnerId, note.id, mastered);
      this.back();
      this.reload();
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: (e as Error).message });
    }
  }

  private remove(): void {
    this.confirming = false;
    if (!this.active() || !this.selected || this.tab !== '我的收藏' || this.variant !== null) {
      return;
    }
    if (!ParentLock.isUnlocked()) {
      this.gate = true;
      return;
    }
    try {
      StudyNotes.remove(this.learnerId, this.selected.id);
      this.back();
      this.reload();
      if (!this.subjects().includes(this.subject)) {
        this.subject = '';
      }
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: (e as Error).message });
    }
  }

  @Builder
  filters() {
    Row({ space: 5 }) {
      ForEach(TABS, (tab: NotebookTab) => {
        Text(tab).fontSize(F.body).fontWeight(W.bold).fontColor(C.ink).height(42)
          .layoutWeight(1).textAlign(TextAlign.Center).borderRadius(R.control)
          .backgroundColor(this.tab === tab ? C.surface : Color.Transparent)
          .accessibilityText(tab + (this.tab === tab ? '，已选中' : ''))
          .onClick(() => this.switchTab(tab))
      }, (tab: NotebookTab) => tab)
    }.width('100%').backgroundColor(C.bgSofter).padding(4).borderRadius(R.card)
    if (this.rows.length > 0) {
      Row({ space: 10 }) {
        TextInput({ text: this.keyword, placeholder: '搜知识点或题目' })
          .layoutWeight(1).height(44).backgroundColor(C.surface).fontColor(C.ink)
          .placeholderColor(C.inkMuted).border({ width: 1, color: C.border, radius: R.control })
          .onChange((text: string) => {
            this.keyword = text;
            this.limit = 24;
          })
        if (this.tab !== '口算跳过') {
          Row({ space: 5 }) {
            DuoIcon({ name: this.pendingOnly ? 'checkCircle' : 'cycle', color: this.pendingOnly ? C.primary : C.inkMuted })
            Text('只看待练').fontSize(F.caption).fontWeight(W.bold).fontColor(C.ink)
          }.height(44).onClick(() => {
            this.pendingOnly = !this.pendingOnly;
            this.limit = 24;
          })
        }
      }.width('100%')
      if (this.subjects().length > 1 || this.subject.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach([''].concat(this.subjects()), (name: string) => {
              Text(name || '全部').fontSize(F.caption).fontWeight(W.bold).fontColor(C.ink)
                .height(36).padding({ left: 14, right: 14 }).borderRadius(18)
                .backgroundColor(name === this.subject ? alpha(C.secondary, 0.2) : C.surface)
                .border({ width: 1, color: name === this.subject ? C.secondary : C.border, radius: 18 })
                .onClick(() => {
                  this.subject = name;
                  this.limit = 24;
                })
            }, (name: string) => 'subject-' + name)
          }
        }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start).scrollBar(BarState.Off)
      }
    }
  }

  @Builder
  empty() {
    Column({ space: 14 }) {
      DuoIcon({ name: this.loadError ? 'warn' : 'book', sz: 44, color: C.secondary })
      if (this.loadError) {
        Text(this.loadError).fontSize(F.body).fontColor(C.ink)
        ChunkyButton({ label: '重新读取', onTap: () => this.reload() })
      } else if (this.rows.length > 0) {
        Text('没找到符合条件的题目').fontSize(F.body).fontColor(C.ink)
        ChunkyButton({ label: '清除筛选', variant: 'ghost', onTap: () => this.switchTab(this.tab) })
      } else if (this.tab === '我的收藏') {
        Text('还没有收藏的题目').fontSize(F.subhead).fontWeight(W.heavy).fontColor(C.ink)
        Text('在答疑结果里点「加入学习本」，下次就能遮住答案自己练。')
          .fontSize(F.body).fontColor(C.inkMuted).textAlign(TextAlign.Center)
        ChunkyButton({ label: '去答疑', icon: 'sparkles', onTap: () => this.solve() })
      } else if (this.tab === '课程错题') {
        Text('课程中答错的题会出现在这里').fontSize(F.body).fontColor(C.inkMuted)
      } else {
        Text('最近的口算练习里没有跳过的题').fontSize(F.body).fontColor(C.inkMuted)
        ChunkyButton({ label: '练口算', onTap: () => Router.shared.push(new AppRoute('oralPractice')) })
      }
    }.width('100%').padding(18).margin({ top: 28 })
  }

  @Builder
  noteRow(note: ReviewItem) {
    Row({ space: 10 }) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(note.solution.subject + ' · ' + note.solution.knowledge)
            .fontSize(F.caption).fontWeight(W.bold).fontColor(C.inkMuted).layoutWeight(1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (note.mastered) {
            Pill('已掌握', C.ink, alpha(C.primary, 0.18))
          } else if (note.due) {
            Pill('到期', C.ink, alpha(C.fox, 0.18))
          } else if (this.tab === '我的收藏') {
            Pill('待练', C.ink, alpha(C.secondary, 0.16))
          }
        }.width('100%')
        Text(renderMathText(note.solution.question)).fontSize(F.body).fontWeight(W.bold).fontColor(C.ink)
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      DuoIcon({ name: 'chevronRight', sz: 15, color: C.inkMuted })
    }.padding(14).width('100%').backgroundColor(C.surface)
    .border({ width: 1, color: C.border, radius: R.card })
    .onClick(() => {
      this.selected = this.rows.find((row: ReviewItem): boolean => row.id === note.id) ?? null;
      this.revealed = false;
    })
  }

  @Builder
  notebook() {
    Column({ space: 12 }) {
      this.filters()
      if (this.tab === '课程错题' && this.dueCount > 0) {
        ChunkyButton({
          label: `复习到期错题（${Math.min(this.dueCount, 15)} 题）`, icon: 'cycle',
          onTap: () => Router.shared.push(new AppRoute('reviewRunner'))
        })
      }
      Scroll() {
        Column({ space: 10 }) {
          if (this.filtered().length === 0) {
            this.empty()
          } else {
            ForEach(this.filtered().slice(0, this.limit), (note: ReviewItem) => {
              this.noteRow(note)
            }, (note: ReviewItem) => `${this.tab}-${note.id}-${note.mastered}-${note.due}-${note.solution.knowledge}`)
            if (this.filtered().length > this.limit) {
              ChunkyButton({ label: '加载更多', variant: 'ghost', onTap: () => { this.limit += 24; } })
            }
          }
        }.width('100%').padding({ bottom: 20 })
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).layoutWeight(1)
    .padding({ left: 16, right: 16, top: 14 })
  }

  @Builder
  explanation(answer: AiAnswer) {
    Column({ space: 12 }) {
      Row() {
        Text('参考答案').fontSize(F.caption).fontWeight(W.heavy).fontColor(C.inkMuted).layoutWeight(1)
        AiReadButton({ text: [answer.answer].concat(answer.steps).join('。'), label: '听讲解' })
      }.width('100%')
      Text(renderMathText(answer.answer)).fontSize(F.subhead).fontWeight(W.heavy).fontColor(C.ink)
      ForEach(answer.steps, (step: string) => {
        Text(renderMathText(step)).fontSize(F.body).lineHeight(25).fontColor(C.ink)
      }, (step: string, index: number) => index + '-' + step)
      if (answer.tip.length > 0) {
        Divider().color(C.border)
        Text(renderMathText(answer.tip)).fontSize(F.body).fontWeight(W.medium).lineHeight(24).fontColor(C.inkLight)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(alpha(C.primary, 0.1))
    .padding(16).borderRadius(R.card)
  }

  @Builder
  detail(note: StudyNote, answer: AiAnswer) {
    Scroll() {
      Column({ space: 14 }) {
        CardBox() {
          Text(`${note.grade} 年级 · ${answer.subject} · ${answer.knowledge}`)
            .fontSize(F.caption).fontWeight(W.bold).fontColor(C.inkMuted)
          Text(renderMathText(answer.question)).fontSize(F.subhead).lineHeight(28)
            .fontWeight(W.heavy).fontColor(C.ink).margin({ top: 12 })
        }
        if (this.revealed) {
          this.explanation(answer)
          if (this.tab === '我的收藏' && this.variant === null) {
            Row({ space: 10 }) {
              ChunkyButton({ label: '再练练', variant: 'ghost', onTap: () => this.mark(note, false) }).layoutWeight(1)
              ChunkyButton({ label: '已掌握', onTap: () => this.mark(note, true) }).layoutWeight(1)
            }.width('100%')
          }
        } else {
          ChunkyButton({ label: '查看答案', onTap: () => { this.revealed = true; } })
        }
        if (this.variant !== null || this.tab !== '我的收藏') {
          ChunkyButton({
            label: '加入学习本', icon: 'bookmark', variant: 'ghost', onTap: () => this.save(answer, note.grade)
          })
        }
        if (this.askError.length > 0) {
          Text(this.askError).fontSize(F.caption).fontColor(C.danger)
        }
        if (this.busy) {
          Row({ space: 10 }) {
            LoadingProgress().width(24).height(24).color(C.secondary)
            Text('正在生成同类题…').fontSize(F.body).fontColor(C.inkMuted)
          }.height(44)
        } else {
          Row({ space: 10 }) {
            SmallChunkyButton({
              label: this.askError ? '重新出题' : (this.variant ? '换一题' : '举一反三'),
              icon: 'sparkles', bgColor: C.secondary, shadowColor: C.secondaryDark, onTap: () => this.similar(note)
            }).layoutWeight(1)
            SmallChunkyButton({
              label: '问老师', icon: 'bubble', bgColor: C.primary, shadowColor: C.primaryDark,
              onTap: () => {
                const route = AppRoute.item('aiTeacher', '', answer.question.slice(0, 3000));
                route.grade = note.grade;
                Router.shared.push(route);
              }
            }).layoutWeight(1)
          }.width('100%')
          if (this.tab === '我的收藏' && this.variant === null) {
            Row({ space: 6 }) {
              DuoIcon({ name: 'trash', sz: 14, color: C.danger })
              Text('删除收藏').fontSize(F.caption).fontWeight(W.bold).fontColor(C.danger)
            }.height(44).onClick(() => { this.confirming = true; })
          }
        }
      }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).padding(16)
    }.width('100%').layoutWeight(1).align(Alignment.Top)
  }

  build() {
    Stack() {
      Column() {
        TitleBar({
          title: this.variant ? '举一反三' : (this.selected ? '原题复习' : 'AI 学习本'),
          sideWidth: 72, onBack: () => Router.shared.handleBack()
        }) {
          if (!this.selected) {
            Text('去答疑').fontSize(F.body).fontWeight(W.bold).fontColor(C.secondary)
              .height(44).onClick(() => this.solve())
          }
        }
        if (this.selected === null) {
          this.notebook()
        } else if (this.variant === null) {
          this.detail(this.selected, this.selected.solution)
        } else {
          ForEach([this.variant], (answer: AiAnswer) => {
            this.detail(this.selected as StudyNote, answer)
          }, (answer: AiAnswer) => answer.question)
        }
      }.width('100%').height('100%')
      .accessibilityLevel(this.confirming || this.gate ? 'no-hide-descendants' : 'auto')
      if (this.confirming) {
        ModalCard({ onBackdrop: () => this.back() }) {
          Text('删除这道收藏题？').fontSize(F.heading).fontWeight(W.heavy).fontColor(C.ink)
          ChunkyButton({ label: '确认删除', variant: 'danger', onTap: () => this.remove() })
          ChunkyButton({ label: '取消', variant: 'ghost', onTap: () => this.back() })
        }
      }
      if (this.gate) {
        ParentGate({
          reason: '删除收藏题需要家长确认',
          onUnlocked: () => {
            this.gate = false;
            this.remove();
          },
          onCancel: () => this.back()
        })
      }
    }.width('100%').height('100%').backgroundColor(C.bg)
    .onVisibleAreaChange([0], (visible: boolean) => {
      if (visible && this.active()) {
        this.reload();
      }
    })
  }
}
