import { fileUri } from '@kit.CoreFileKit';
import { TitleBar } from '../components/Kit';
import { C, ORAL_GREEN, W } from '../design/Theme';
import { fetchOralQuestions } from '../services/OralApi';
import { printOralSheet, renderOralSheet, shareOralSheet } from '../services/OralPrint';

@ComponentV2
export struct OralPrintPreview {
  @Require @Param topic: string;
  @Require @Param sheetTitle: string;
  @Require @Param count: number;
  @Event onClose: () => void = () => {};
  @Local pages: string[] = [];
  @Local errorText: string = '';
  @Local exporting: boolean = false;
  private closed: boolean = false;

  aboutToAppear(): void {
    this.load();
  }

  aboutToDisappear(): void {
    this.closed = true;
  }

  private async load(): Promise<void> {
    this.errorText = '';
    try {
      const questions = await fetchOralQuestions(this.topic, this.count);
      if (this.closed) {
        return;
      }
      const pages = await renderOralSheet(this.sheetTitle, questions);
      if (!this.closed) {
        this.pages = pages;
      }
    } catch (e) {
      if (!this.closed) {
        this.errorText = '无法生成练习卷，请检查网络后重试';
      }
    }
  }

  private async exportSheet(pdf: boolean): Promise<void> {
    if (this.exporting) {
      return;
    }
    this.exporting = true;
    try {
      if (pdf) {
        await shareOralSheet(this.sheetTitle, this.pages);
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
        Scroll() {
          Column({ space: 12 }) {
            ForEach(this.pages, (path: string, i: number) => {
              Image(fileUri.getUriFromPath(path)).objectFit(ImageFit.Contain)
                .width('100%').aspectRatio(1654 / 2339).backgroundColor(Color.White)
                .accessibilityText(`${this.sheetTitle} 第${i + 1}页`)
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
