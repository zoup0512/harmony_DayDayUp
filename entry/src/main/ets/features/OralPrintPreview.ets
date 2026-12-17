import { fileUri } from '@kit.CoreFileKit';
import { TitleBar } from '../components/Kit';
import { C, ORAL_GREEN, W } from '../design/Theme';
import { PrintedSheet } from '../domain/OralCorrection';
import { fetchOralQuestions } from '../services/OralApi';
import { printOralSheet, renderOralSheet, shareOralSheet } from '../services/OralPrint';
import { CorrectionHistory } from '../stores/CorrectionHistory';
import { LearnerStore } from '../stores/LearnerStore';

@ComponentV2
export struct OralPrintPreview {
  @Param topic: string = '';
  @Param sheetTitle: string = '';
  @Param count: number = 0;
  @Param grade: number = 3;
  @Param original: PrintedSheet | null = null;
  @Event onClose: () => void = () => {};
  @Local pages: string[] = [];
  @Local errorText: string = '';
  @Local exporting: boolean = false;
  @Local sheet: PrintedSheet | null = null;
  private learnerId: string = '';
  private closed: boolean = false;

  aboutToAppear(): void {
    this.learnerId = LearnerStore.shared.activeId;
    this.load();
  }

  aboutToDisappear(): void {
    this.closed = true;
  }

  private async load(): Promise<void> {
    this.errorText = '';
    try {
      const sheet = this.original ?? CorrectionHistory.newSheet(this.sheetTitle, this.grade,
        await fetchOralQuestions(this.topic, this.count));
      if (this.closed) {
        return;
      }
      const pages = await renderOralSheet(sheet.title, sheet.questions, sheet.code);
      if (!this.closed) {
        this.sheet = sheet;
        this.pages = pages;
      }
    } catch (e) {
      if (!this.closed) {
        this.errorText = '无法生成练习卷，请检查网络后重试';
      }
    }
  }

  private async exportSheet(pdf: boolean): Promise<void> {
    const sheet = this.sheet;
    if (this.exporting || !sheet || this.learnerId !== LearnerStore.shared.activeId) {
      return;
    }
    this.exporting = true;
    // 在交给系统打印或分享前记下题单，避免切到后台后丢失原卷。
    try {
      CorrectionHistory.saveSheet(this.learnerId, sheet);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '原卷未能保存，之后只能使用普通批改' });
    }
    try {
      if (pdf) {
        await shareOralSheet(sheet.title + '-' + sheet.code, this.pages);
      } else {
        await printOralSheet(this.pages);
      }
    } catch (e) {
      console.warn('[OralPrint] ' + (e as Error).message);
      if (!this.closed) {
        this.getUIContext().getPromptAction().showToast({
          message: pdf ? '未能导出 PDF，请重试' : '未能打印，请检查系统打印服务'
        });
      }
    } finally {
      if (!this.closed) {
        this.exporting = false;
      }
    }
  }

  build() {
    Column() {
      TitleBar({ title: '打印预览', onBack: () => this.onClose() })
      if (this.pages.length > 0) {
        Text('卷号 ' + this.sheet?.code + ' · 打印或导出后可在作业批改中选择原卷')
          .fontColor(C.inkMuted).fontSize(13).padding({ left: 16, right: 16, top: 10 })
        Scroll() {
          Column({ space: 12 }) {
            ForEach(this.pages, (path: string, i: number) => {
              Image(fileUri.getUriFromPath(path)).objectFit(ImageFit.Contain)
                .width('100%').aspectRatio(1654 / 2339).backgroundColor(Color.White)
                .accessibilityText(`${this.sheet?.title} 第${i + 1}页`)
            }, (path: string) => path)
          }.width('100%').padding(12).constraintSize({ maxWidth: 850 })
        }.width('100%').align(Alignment.Top).layoutWeight(1)
        Row({ space: 12 }) {
          Button('打印', { type: ButtonType.Normal }).fontSize(16).fontColor(C.tone('oral_ink'))
            .height(50).borderRadius(13).backgroundColor(C.tone('oral_paper')).layoutWeight(1)
            .onClick(() => this.exportSheet(false))
          Button('导出 PDF', { type: ButtonType.Normal }).fontSize(16).fontColor(Color.White).fontWeight(W.bold)
            .height(50).borderRadius(13).backgroundColor(ORAL_GREEN).layoutWeight(2)
            .onClick(() => this.exportSheet(true))
        }.enabled(!this.exporting).padding(16).width('100%').backgroundColor(C.surface)
      } else {
        Column({ space: 16 }) {
          if (this.errorText.length > 0) {
            Text(this.errorText).fontSize(15).fontColor(C.tone('oral_hint'))
            Button('重新生成').backgroundColor(ORAL_GREEN).onClick(() => this.load())
          } else {
            LoadingProgress().width(32).height(32).color(ORAL_GREEN)
            Text('正在生成练习卷').fontSize(15).fontColor(C.tone('oral_hint'))
          }
        }.justifyContent(FlexAlign.Center).layoutWeight(1)
      }
    }.width('100%').height('100%').backgroundColor(C.tone('oral_paper'))
  }
}
