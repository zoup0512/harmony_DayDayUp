import { ChunkyButton, DuoIcon, TitleBar } from '../components/Kit';
import { C, CONTENT_MAX_W, F, R, W, alpha, mix } from '../design/Theme';
import { dateKey } from '../domain/Dates';
import { gradeSheet, matchSheet, NumberedQuestion, PrintedSheet, QUESTIONS_PER_PAGE, SheetEntry, sheetPage } from '../domain/OralCorrection';
import { ORAL_GRADES, OralQuestion } from '../domain/OralMath';
import { AiAnswer, AiRequest, CorrectionItem, CorrectionResult, correctAi } from '../services/AiApi';
import { pickAiImage } from '../services/AiImage';
import { Files } from '../services/Files';
import { CorrectionHistory, CorrectionRecord } from '../stores/CorrectionHistory';
import { LearnerStore } from '../stores/LearnerStore';
import { ProgressStore } from '../stores/ProgressStore';
import { StudyNotes } from '../stores/StudyNotes';
import { activeBook } from './Books';
import { OralPrintPreview } from './OralPrintPreview';
import { AppRoute, Router } from './Router';

function gradeOptions(): SelectOption[] {
  return ORAL_GRADES.map((label: string): SelectOption => {
    return { value: label };
  });
}

function pageOptions(sheet: PrintedSheet): SelectOption[] {
  const options: SelectOption[] = [];
  for (let i = 0; i < sheet.questions.length; i += QUESTIONS_PER_PAGE) {
    const end = Math.min(i + QUESTIONS_PER_PAGE, sheet.questions.length);
    options.push({ value: '第 ' + (options.length + 1) + ' 页 · ' + (i + 1) + '–' + end + ' 题' });
  }
  return options;
}

function verdictLabel(verdict: string, essay: boolean): string {
  if (verdict === 'correct') return essay ? '亮点' : '正确';
  if (verdict === 'wrong') return essay ? '建议修改' : '错误';
  if (verdict === 'blank') return '未作答';
  return '待确认';
}

function verdictColor(verdict: string): string {
  if (verdict === 'correct') return C.primary;
  if (verdict === 'wrong') return C.danger;
  return C.fox;
}

function totals(items: CorrectionItem[]): string {
  const count = (value: string): number => items.filter((item: CorrectionItem): boolean => item.verdict === value).length;
  return '正确 ' + count('correct') + '    错误 ' + count('wrong') + '    未答 ' + count('blank') +
    '    待确认 ' + count('uncertain');
}

function itemLabel(item: CorrectionItem): string {
  return item.question || item.knowledge || '第 ' + item.number + ' 项';
}

@ComponentV2
export struct AiCorrectionPage {
  @Local mode: string = '口算';
  @Local grade: number = 3;
  @Local sheets: PrintedSheet[] = [];
  @Local records: CorrectionRecord[] = [];
  @Local selected: PrintedSheet | null = null;
  @Local preview: PrintedSheet | null = null;
  @Local page: number = 0;
  @Local entries: SheetEntry[] = [];
  @Local record: CorrectionRecord | null = null;
  @Local revisions: string[] = [];
  @Local editIndex: number = -1;
  @Local revisionText: string = '';
  @Local needsReview: boolean = false;
  @Local photo: string = '';
  @Local draft: string = '';
  @Local busy: boolean = false;
  @Local errorText: string = '';
  @Local historyError: string = '';
  private learnerId: string = '';
  private route: AppRoute | null = null;
  private scroller: Scroller = new Scroller();
  private requestId: number = 0;
  private unsubscribeBack: () => void = () => {};
  private unsubscribeLearner: () => void = () => {};

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    this.route = Router.shared.top;
    const store = ProgressStore.shared;
    const grade = store.activeBookId ? activeBook(store)?.grade ?? 3 : store.selectedGrade;
    this.grade = grade >= 1 && grade <= 6 ? grade : 3;
    this.loadHistory();
    this.unsubscribeBack = Router.shared.interceptBack((): boolean => this.active() && this.back());
    this.unsubscribeLearner = LearnerStore.shared.onChange((): void => {
      if (this.learnerId !== LearnerStore.shared.activeId) {
        this.requestId++;
        this.setPaper(null, 0);
        this.preview = null;
        this.record = null;
        this.records = [];
        this.sheets = [];
        this.entries = [];
        this.revisions = [];
        this.revisionText = '';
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
    return this.learnerId === LearnerStore.shared.activeId && Router.shared.top === this.route;
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private loadHistory(): void {
    try {
      const history = CorrectionHistory.read(this.learnerId);
      this.sheets = history.sheets;
      this.records = history.records;
      this.historyError = '';
    } catch (e) {
      this.historyError = '无法读取本机记录，请稍后重试';
    }
  }

  private closePreview(): void {
    this.preview = null;
    this.loadHistory();
  }

  private back(): boolean {
    if (this.preview) {
      this.closePreview();
    } else if (this.editIndex >= 0) {
      this.editIndex = -1;
    } else if (this.entries.length) {
      this.entries = [];
      this.scroller.scrollEdge(Edge.Top);
    } else if (this.record) {
      this.record = null;
      this.scroller.scrollEdge(Edge.Top);
    } else {
      return false;
    }
    return true;
  }

  private setPaper(sheet: PrintedSheet | null, page: number): void {
    this.selected = sheet;
    this.page = page;
    this.errorText = '';
    this.photo = '';
    this.draft = '';
  }

  private paperOptions(): SelectOption[] {
    const options: SelectOption[] = [{ value: '普通作业' }];
    this.sheets.forEach((sheet: PrintedSheet): void => {
      options.push({ value: sheet.code + ' · ' + sheet.title + ' · ' + sheet.date });
    });
    return options;
  }

  private paperIndex(): number {
    return this.sheets.findIndex((sheet: PrintedSheet): boolean => sheet.code === this.selected?.code) + 1;
  }

  private async choosePhoto(camera: boolean): Promise<void> {
    if (this.busy || !this.active()) return;
    this.getUIContext().getFocusController().clearFocus();
    this.busy = true;
    const request = ++this.requestId;
    try {
      const photo = await pickAiImage(camera);
      if (request === this.requestId && this.active() && photo) {
        this.photo = photo;
        this.errorText = '';
      }
    } catch (e) {
      if (request === this.requestId && this.active()) this.toast((e as Error).message);
    } finally {
      if (request === this.requestId) this.busy = false;
    }
  }

  private canSubmit(): boolean {
    return !this.busy && (this.photo.length > 0 || (!this.selected && this.draft.trim().length > 0));
  }

  private async submit(): Promise<void> {
    if (!this.active() || !this.canSubmit()) return;
    this.getUIContext().getFocusController().clearFocus();
    const sheet = this.selected;
    const page = sheet ? sheetPage(sheet, this.page) : [];
    const input: AiRequest = {
      task: 'correct', mode: this.mode, grade: sheet?.grade ?? this.grade,
      text: sheet ? '' : this.draft.trim().slice(0, 3000)
    };
    if (this.photo) input.imageBase64 = this.photo;
    // 只传当前页印刷题号和题面，标准答案始终留在本机。
    if (sheet) input.context = JSON.stringify(page);
    this.busy = true;
    this.errorText = '';
    const request = ++this.requestId;
    try {
      const result = await correctAi(input);
      if (request !== this.requestId || !this.active()) return;
      if (sheet) {
        this.entries = matchSheet(page, result.items);
        this.scroller.scrollEdge(Edge.Top);
      } else {
        this.finish(result);
      }
    } catch (e) {
      if (request === this.requestId && this.active()) {
        this.errorText = (e as Error).message || '批改失败，请重试';
      }
    } finally {
      if (request === this.requestId) this.busy = false;
    }
  }

  private enterByHand(): void {
    if (!this.selected) return;
    this.entries = sheetPage(this.selected, this.page).map((): SheetEntry => {
      return { value: '', uncertain: false };
    });
    this.scroller.scrollEdge(Edge.Top);
  }

  private setEntry(index: number, value: string): void {
    const entries = this.entries.slice();
    entries[index] = { value: value, uncertain: false };
    this.entries = entries;
  }

  private showResult(record: CorrectionRecord): void {
    this.record = record;
    this.revisions = record.revisions;
    this.entries = [];
    this.needsReview = false;
    this.editIndex = -1;
    this.scroller.scrollEdge(Edge.Top);
  }

  private persist(record: CorrectionRecord): void {
    try {
      CorrectionHistory.save(this.learnerId, record);
      this.loadHistory();
    } catch (e) {
      this.toast('批改记录未能保存，请检查存储空间');
    }
  }

  private finish(result: CorrectionResult): void {
    if (!this.active()) return;
    const previous = this.record;
    const record: CorrectionRecord = {
      id: previous?.id ?? Files.uuid(), date: dateKey(), mode: this.mode,
      grade: this.selected?.grade ?? this.grade, sheetCode: this.selected?.code ?? '', page: this.page,
      result: result, revisions: result.items.map((item: CorrectionItem, index: number): string =>
        previous?.result.items[index]?.studentAnswer === item.studentAnswer ? previous?.revisions[index] ?? '' : '')
    };
    this.photo = '';
    this.draft = '';
    this.errorText = '';
    this.persist(record);
    this.showResult(record);
  }

  private original(record: CorrectionRecord): PrintedSheet | undefined {
    return this.sheets.find((sheet: PrintedSheet): boolean => sheet.code === record.sheetCode);
  }

  private reviseSheet(record: CorrectionRecord): void {
    const sheet = this.original(record);
    if (!sheet) return;
    this.mode = '口算';
    this.setPaper(sheet, record.page);
    this.entries = record.result.items.map((item: CorrectionItem): SheetEntry => {
      return { value: item.studentAnswer, uncertain: item.verdict === 'uncertain' };
    });
    this.scroller.scrollEdge(Edge.Top);
  }

  private nextPage(record: CorrectionRecord): void {
    const sheet = this.original(record);
    if (!sheet) return;
    this.record = null;
    this.mode = '口算';
    this.setPaper(sheet, record.page + 1);
    this.scroller.scrollEdge(Edge.Top);
  }

  private printMistakes(record: CorrectionRecord): void {
    const sheet = this.original(record);
    if (!sheet) return;
    const retry: OralQuestion[] = [];
    for (const item of record.result.items) {
      const q = sheet.questions[item.number - 1];
      if (q && (item.verdict === 'wrong' || item.verdict === 'blank')) retry.push(q);
    }
    if (!retry.length) {
      this.toast('本页没有错题或未答题');
      return;
    }
    this.preview = CorrectionHistory.newSheet('口算错题重练', sheet.grade, retry);
  }

  private saveRevision(record: CorrectionRecord): void {
    if (!this.active() || this.editIndex < 0) return;
    const value = this.revisionText.trim();
    if (!value) {
      this.toast('请先写下订正内容');
      return;
    }
    const changed = record.revisions.slice();
    changed[this.editIndex] = value;
    this.revisions = changed;
    record.revisions = changed;
    this.persist(record);
    this.editIndex = -1;
  }

  private saveNote(record: CorrectionRecord, index: number = -1): void {
    if (!this.active()) return;
    const result = record.result;
    const item = result.items[index];
    const essay = record.mode === '作文';
    const firstLine = result.items[0]?.studentAnswer || result.summary;
    const notes = (row: CorrectionItem, i: number): string => {
      const revision = record.revisions[i] ? '我的订正  ' + record.revisions[i] : '';
      const original = row.studentAnswer ? '原作答  ' + row.studentAnswer : '';
      const parts = [original, index < 0 ? row.answer : '', row.explanation, revision];
      return parts.filter((line: string): boolean => !!line).join('\n');
    };
    const note: AiAnswer = {
      subject: result.subject, knowledge: item?.knowledge || record.mode + '批改',
      question: item ? itemLabel(item) + (essay ? '\n' + item.studentAnswer : '') : '作文点评 · ' + firstLine.slice(0, 120),
      steps: item ? [notes(item, index)] : result.items.map(notes),
      answer: item ? item.answer || item.explanation : result.summary, tip: result.tip
    };
    try {
      StudyNotes.save(this.learnerId, note, record.grade);
      this.toast('已加入学习本');
    } catch (e) {
      this.toast((e as Error).message || '保存失败，请重试');
    }
  }

  private askTeacher(item: CorrectionItem): void {
    if (!this.active()) return;
    const content = ['请讲讲这道题或这处修改。', itemLabel(item), '我的作答：' + item.studentAnswer].join('\n');
    const route = AppRoute.item('aiTeacher', '', content.slice(0, 3000));
    route.grade = this.record?.grade ?? this.grade;
    Router.shared.push(route);
  }

  @Builder
  pickButton(camera: boolean) {
    Row({ space: 6 }) {
      SymbolGlyph(camera ? $r('sys.symbol.camera_fill') : $r('sys.symbol.picture_fill'))
        .fontSize(22).fontColor([camera ? C.secondary : C.primaryDark])
      Text(camera ? '拍照' : '从相册选').fontColor(C.ink).fontSize(F.body).fontWeight(W.bold)
    }.layoutWeight(1).height(50).borderRadius(R.control).justifyContent(FlexAlign.Center)
    .backgroundColor(alpha(camera ? C.secondary : C.primary, 0.13))
    .accessibilityGroup(true).onClick(() => this.choosePhoto(camera))
  }

  @Builder
  sourcePicker() {
    Row() {
      Text(this.mode === '作文' ? '作文点评' : '作业内容').fontSize(F.subhead).fontWeight(W.bold)
        .fontColor(C.ink).layoutWeight(1)
      if (this.selected) {
        Text(ORAL_GRADES[this.selected.grade - 1]).fontSize(14).fontColor(C.inkMuted)
      } else {
        Select(gradeOptions()).selected(this.grade - 1).value(ORAL_GRADES[this.grade - 1])
          .font({ size: 14, weight: W.bold }).fontColor(C.ink).backgroundColor(C.surfaceAlt)
          .onSelect((index: number) => {
            if (index >= 0 && index < 6) this.grade = index + 1;
          })
      }
    }.width('100%')
    if (this.mode === '口算') {
      if (this.sheets.length > 0) {
        Row({ space: 8 }) {
          Text('对照原卷').fontColor(C.inkMuted).fontSize(14)
          Select(this.paperOptions()).selected(this.paperIndex())
            .value(this.selected ? this.selected.code + ' · ' + this.selected.title : '普通作业')
            .font({ size: 14 }).layoutWeight(1).backgroundColor(C.surfaceAlt).fontColor(C.ink)
            .onSelect((index: number) => {
              if (index !== this.paperIndex()) this.setPaper(this.sheets[index - 1] ?? null, 0);
            })
        }.width('100%')
      } else {
        Text('在口算练习中打印或导出试卷后，可按卷号对照批改。')
          .fontSize(13).fontColor(C.inkMuted).lineHeight(20)
      }
      if (this.selected) {
        Row({ space: 6 }) {
          Select(pageOptions(this.selected)).selected(this.page).value(pageOptions(this.selected)[this.page].value)
            .layoutWeight(1).font({ size: 14 }).fontColor(C.ink).backgroundColor(C.surfaceAlt)
            .onSelect((index: number) => {
              if (index >= 0 && index !== this.page) this.setPaper(this.selected, index);
            })
          Button('重印原卷').fontSize(14).fontColor(C.ink).backgroundColor(C.surfaceAlt)
            .onClick(() => { this.preview = this.selected; })
        }.width('100%')
      }
    }
  }

  @Builder
  composer() {
    Row({ space: 6 }) {
      ForEach(['口算', '作文', '综合'], (tab: string) => {
        Text(tab).fontSize(16).fontWeight(W.bold).fontColor(C.ink)
          .textAlign(TextAlign.Center).height(44).layoutWeight(1).borderRadius(R.control)
          .backgroundColor(this.mode === tab ? C.surface : Color.Transparent)
          .accessibilityText(tab + (this.mode === tab ? '，已选' : ''))
          .onClick(() => {
            if (this.mode !== tab) {
              this.mode = tab;
              this.selected = null;
              this.page = 0;
              this.errorText = '';
            }
          })
      }, (tab: string) => tab)
    }.width('100%').padding(4).borderRadius(R.card).backgroundColor(alpha(C.secondary, 0.13)).enabled(!this.busy)
    Column({ space: 12 }) {
      this.sourcePicker()
      if (this.photo) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Image('data:image/jpeg;base64,' + this.photo).width('100%').height(186)
            .objectFit(ImageFit.Contain).accessibilityText('待批改的作业')
          DuoIcon({ name: 'xmarkCircle', sz: 24, color: C.ink }).padding(10).backgroundColor(C.surface)
            .borderRadius(22).accessibilityText('移除图片').onClick(() => {
              this.photo = '';
              this.errorText = '';
            })
        }.width('100%').borderRadius(R.control).backgroundColor(C.surfaceAlt)
      }
      Row({ space: 10 }) {
        this.pickButton(true)
        this.pickButton(false)
      }.width('100%')
      if (this.selected) {
        Button('按题号手动填写 · 本机批改').fontSize(15).width('100%').height(44).borderRadius(R.control)
          .backgroundColor(C.surfaceAlt).fontColor(C.ink).onClick(() => this.enterByHand())
      } else {
        TextArea({ text: this.draft, placeholder: this.mode === '作文' ? '输入作文、题目或写作要求' :
          '可直接输入题目和作答，每题一行' })
          .fontSize(16).fontColor(C.ink).placeholderColor(C.inkMuted).width('100%').height(this.photo ? 80 : 120)
          .maxLength(3000).padding(12).backgroundColor(C.surfaceAlt).borderRadius(R.control)
          .onChange((value: string) => {
            this.draft = value;
            this.errorText = '';
          })
      }
      Text(this.selected ? '识别时仅将照片和本页题面发送给 DeepSeek。请拍全题号，遮住姓名和班级。' :
        '每次提交一页，最多 30 题。照片和文字将发送给 DeepSeek，请遮住姓名和班级。')
        .fontSize(13).fontColor(C.inkMuted).lineHeight(20)
      if (this.errorText) {
        Text(this.errorText).fontColor(C.dangerDark).fontSize(14)
      }
      if (this.busy) {
        Row({ space: 8 }) {
          LoadingProgress().width(22).height(22).color(C.secondary)
          Text('正在处理…').fontColor(C.ink).fontSize(15)
        }.width('100%').height(54).justifyContent(FlexAlign.Center)
      } else {
        ChunkyButton({ label: this.selected ? '识别本页作答' : (this.mode === '作文' ? '开始点评' : '开始批改'),
          icon: 'checkCircle', variant: this.canSubmit() ? 'primary' : 'disabled', onTap: () => this.submit() })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(C.surface)
    .padding(16).borderRadius(R.large).enabled(!this.busy)
  }

  @Builder
  recentResults() {
    if (this.historyError) {
      Text(this.historyError).fontSize(14).fontColor(C.inkMuted).onClick(() => this.loadHistory())
    } else if (this.records.length) {
      Text('最近批改').width('100%').fontSize(F.body).fontWeight(W.bold).fontColor(C.ink)
      ForEach(this.records, (record: CorrectionRecord) => {
        Row({ space: 10 }) {
          Column({ space: 5 }) {
            Text(record.mode + ' · ' + ORAL_GRADES[record.grade - 1] + ' · ' + record.date)
              .fontColor(C.inkMuted).fontSize(13)
            Text(record.result.summary || itemLabel(record.result.items[0])).fontSize(15).fontColor(C.ink)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          DuoIcon({ name: 'chevronRight', sz: 16, color: C.inkMuted })
        }.width('100%').padding(14).backgroundColor(C.surface).borderRadius(R.card)
        .enabled(!this.busy).onClick(() => this.showResult(record))
      }, (record: CorrectionRecord) => record.id)
    }
  }

  @Builder
  sheetEditor(sheet: PrintedSheet) {
    Column({ space: 10 }) {
      Text(sheet.code + ' · 第 ' + (this.page + 1) + ' 页').fontSize(F.subhead).fontWeight(W.bold).fontColor(C.ink)
      Text('只填空格中的数字或符号。漏识别或重复的题号会标为待确认，请核对后再提交。')
        .fontSize(14).lineHeight(21).fontColor(C.inkMuted)
      if (this.photo) {
        Image('data:image/jpeg;base64,' + this.photo).width('100%').height(240).objectFit(ImageFit.Contain)
      }
    }.alignItems(HorizontalAlign.Start).width('100%').padding(14).backgroundColor(C.surface).borderRadius(R.card)
    Column({ space: 8 }) {
      ForEach(sheetPage(sheet, this.page), (row: NumberedQuestion, index: number) => {
        Column({ space: 4 }) {
          Row({ space: 8 }) {
            Text(String(row.number) + '.').fontColor(C.inkMuted).fontSize(14)
            Text(row.question).layoutWeight(1).fontSize(F.body).fontColor(C.ink)
            TextInput({ text: this.entries[index]?.value ?? '', placeholder: '未填' })
              .width(92).height(44).fontSize(16).maxLength(12).textAlign(TextAlign.Center)
              .fontColor(C.ink).placeholderColor(C.inkMuted).backgroundColor(C.surfaceAlt)
              .accessibilityText('第 ' + row.number + ' 题答案')
              .onChange((value: string) => {
                if (this.entries[index] && this.entries[index].value !== value) this.setEntry(index, value);
              })
          }.width('100%')
          if (this.entries[index]?.uncertain) {
            Row() {
              Text('待确认').fontSize(14).fontColor(C.ink).layoutWeight(1)
              Button(this.entries[index].value ? '确认作答' : '确认为空白')
                .fontSize(14).fontColor(C.ink).backgroundColor(alpha(C.fox, 0.15))
                .onClick(() => this.setEntry(index, this.entries[index].value))
            }.width('100%')
          }
          Divider().color(C.border)
        }.width('100%')
      }, (row: NumberedQuestion) => String(row.number))
      ChunkyButton({ label: '按原卷答案批改', icon: 'check', onTap: () => {
        this.getUIContext().getFocusController().clearFocus();
        this.finish(gradeSheet(sheet, this.page, this.entries));
      } })
    }.width('100%').padding(14).backgroundColor(C.surface).borderRadius(R.card)
  }

  @Builder
  resultSummary(record: CorrectionRecord) {
    Column({ space: 12 }) {
      Row() {
        Text(record.mode === '作文' ? '作文总评' : '批改结果').fontColor(C.ink).fontWeight(W.heavy)
          .fontSize(F.subhead).layoutWeight(1)
        Button('再批一份').fontSize(14).backgroundColor(C.surfaceAlt).fontColor(C.ink)
          .onClick(() => {
            this.record = null;
            this.editIndex = -1;
          })
      }.width('100%')
      if (record.mode !== '作文') {
        Text(totals(record.result.items)).fontSize(15).fontColor(C.ink).fontWeight(W.bold)
      }
      if (record.result.summary) {
        Text(record.result.summary).fontSize(16).fontColor(C.ink).lineHeight(25)
      }
      if (record.result.tip) {
        Text(record.result.tip).fontSize(14).lineHeight(22).fontColor(C.inkMuted)
      }
      if (record.mode === '作文') {
        Button('将整篇点评加入学习本').width('100%').fontColor(C.ink).fontSize(15)
          .backgroundColor(alpha(C.primary, 0.13)).onClick(() => this.saveNote(record))
      } else {
        if (this.original(record)) {
          Row({ space: 8 }) {
            Button('核对作答').layoutWeight(1).fontColor(C.ink).fontSize(14).backgroundColor(C.surfaceAlt)
              .onClick(() => this.reviseSheet(record))
            Button('错题组卷').layoutWeight(1).fontColor(C.ink).fontSize(14).backgroundColor(C.surfaceAlt)
              .onClick(() => this.printMistakes(record))
          }.width('100%')
          if ((record.page + 1) * QUESTIONS_PER_PAGE < (this.original(record)?.questions.length ?? 0)) {
            Button('继续批改下一页').width('100%').fontColor(C.ink).fontSize(15)
              .backgroundColor(alpha(C.secondary, 0.15)).onClick(() => this.nextPage(record))
          }
        }
        Row() {
          Text('只看错题、未答和待确认').fontColor(C.ink).fontSize(14).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.needsReview })
            .selectedColor(C.primary).onChange((value: boolean) => {
              this.needsReview = value;
              this.editIndex = -1;
            })
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).backgroundColor(C.surface).borderRadius(R.large)
  }

  @Builder
  revisionEditor(record: CorrectionRecord, index: number) {
    if (this.revisions[index]) {
      Text('我的订正  ' + this.revisions[index]).fontSize(15).lineHeight(23).fontColor(C.ink)
        .width('100%').padding(10).borderRadius(R.control).backgroundColor(alpha(C.primary, 0.11))
    }
    if (this.editIndex === index) {
      TextArea({ text: this.revisionText, placeholder: record.mode === '作文' ? '写下修改后的句子' : '写下订正过程和答案' })
        .fontSize(16).fontColor(C.ink).placeholderColor(C.inkMuted).height(96).maxLength(1500)
        .borderRadius(R.control).backgroundColor(C.surfaceAlt).padding(12)
        .onChange((value: string) => { this.revisionText = value; })
      Row({ space: 10 }) {
        Button('取消').layoutWeight(1).fontColor(C.ink).backgroundColor(C.surfaceAlt)
          .onClick(() => { this.editIndex = -1; })
        Button('保存订正').layoutWeight(1).fontColor(C.ink).backgroundColor(alpha(C.primary, 0.2))
          .onClick(() => this.saveRevision(record))
      }.width('100%')
    }
  }

  @Builder
  resultRow(record: CorrectionRecord, item: CorrectionItem, index: number) {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(String(item.number) + '. ' + itemLabel(item)).fontColor(C.ink).fontSize(16).fontWeight(W.bold)
          .lineHeight(24).layoutWeight(1)
        Text(verdictLabel(item.verdict, record.mode === '作文')).fontColor(C.ink).fontSize(13).fontWeight(W.bold)
          .padding({ left: 9, right: 9, top: 5, bottom: 5 }).borderRadius(16)
          .backgroundColor(alpha(verdictColor(item.verdict), 0.17))
      }.width('100%')
      if (item.studentAnswer) {
        Text((record.mode === '作文' ? '原句  ' : '作答  ') + item.studentAnswer)
          .fontColor(C.inkMuted).fontSize(15).lineHeight(23)
      }
      if (item.answer) {
        Text((record.mode === '作文' ? '修改示例  ' : '参考答案  ') + item.answer).fontColor(C.ink)
          .fontSize(16).lineHeight(24).copyOption(CopyOptions.LocalDevice)
      }
      if (item.explanation) {
        Text(item.explanation).fontSize(15).lineHeight(23).fontColor(C.inkMuted)
      }
      this.revisionEditor(record, index)
      Row({ space: 6 }) {
        Button(this.revisions[index] ? '修改' : '订正').fontSize(14).fontColor(C.ink).layoutWeight(1)
          .backgroundColor(C.surfaceAlt).onClick(() => {
            this.revisionText = this.revisions[index] ?? '';
            this.editIndex = index;
          })
        Button('加入学习本').fontSize(14).fontColor(C.ink).layoutWeight(1.5)
          .backgroundColor(C.surfaceAlt).onClick(() => this.saveNote(record, index))
        Button('问老师').fontSize(14).fontColor(C.ink).layoutWeight(1)
          .backgroundColor(alpha(C.secondary, 0.16)).onClick(() => this.askTeacher(item))
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(C.surface).borderRadius(R.card)
  }

  @Builder
  results(record: CorrectionRecord) {
    this.resultSummary(record)
    if (this.needsReview && this.allCorrect(record)) {
      Text('这一页全部答对了！').fontColor(C.ink).fontSize(16).padding(18)
    }
    ForEach(record.result.items, (item: CorrectionItem, index: number) => {
      if (!this.needsReview || item.verdict !== 'correct') {
        this.resultRow(record, item, index)
      }
    }, (item: CorrectionItem, index: number) => record.id + '-' + index)
  }

  private allCorrect(record: CorrectionRecord): boolean {
    return record.result.items.every((item: CorrectionItem): boolean => item.verdict === 'correct');
  }

  @Builder
  notebook() {
    Text('学习本').fontColor(C.ink).fontSize(15).fontWeight(W.bold).padding(8).enabled(!this.busy)
      .onClick(() => Router.shared.push(new AppRoute('aiNotes')))
  }

  @Builder
  bodyContent() {
    Column() {
      TitleBar({ title: this.entries.length ? '核对作答' : '作业批改', sideWidth: 72, onBack: () => {
        if (!this.back()) Router.shared.pop();
      }, trailing: (): void => { this.notebook(); } })
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.entries.length && this.selected) {
            this.sheetEditor(this.selected)
          } else if (this.record) {
            this.results(this.record)
          } else {
            this.composer()
            this.recentResults()
          }
        }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).padding(16)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%')
    .linearGradient({ angle: 160, colors: [[mix(C.secondary, C.surface, 0.14), 0],
      [mix(C.primary, C.surface, 0.09), 0.3], [C.tone('oral_paper'), 0.63]] })
    .accessibilityLevel(this.preview ? 'no-hide-descendants' : 'auto')
    .hitTestBehavior(this.preview ? HitTestMode.None : HitTestMode.Default)
  }

  build() {
    Stack() {
      this.bodyContent()
      if (this.preview) {
        OralPrintPreview({ original: this.preview, onClose: () => this.closePreview() })
      }
    }.width('100%').height('100%')
  }
}
