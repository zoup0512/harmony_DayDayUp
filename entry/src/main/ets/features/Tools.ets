import { C, F, W, mix } from '../design/Theme';
import { DuoIcon, TabHeader, TitleBar } from '../components/Kit';
import { Haptics } from '../services/Feedback';
import { connectFamilyAccess, familyAccess, forgetFamilyAccess } from '../services/AiApi';
import { ParentLock } from '../services/ParentLock';
import { ParentGate } from './Family';
import { AppRoute, RouteName, Router } from './Router';

@ComponentV2
export struct ToolsTab {
  @Local collapsed: boolean = false;
  private scroller: Scroller = new Scroller();

  @Builder
  oralIcon() {
    Stack() {
      Row({ space: 2 }) {
        Text('+').fontSize(16).fontWeight(W.heavy).fontColor(Color.White)
        Text('−').fontSize(15).fontWeight(W.heavy).fontColor(Color.White)
      }.translate({ y: -4 })
      Path().commands(this.smile()).width(12).height(6)
        .stroke(Color.White).strokeWidth(2).strokeLineCap(LineCapStyle.Round)
        .fill(Color.Transparent).translate({ y: 6 })
    }
    .width(30).height(30).borderRadius(8)
    .linearGradient({ angle: 145, colors: [['#4EDFAA', 0], ['#10BD7C', 0.52], ['#31D697', 1]] })
  }

  private smile(): string {
    const p = this.getUIContext().vp2px(1);
    return `M ${p} ${p} Q ${6 * p} ${9 * p} ${11 * p} ${p}`;
  }

  private open(route: RouteName): void {
    Haptics.tap();
    Router.shared.push(new AppRoute(route));
  }

  @Builder
  featured(title: string, subtitle: string, icon: string, tint: string, route: RouteName) {
    Column({ space: 5 }) {
      Text(title).fontSize(20).fontWeight(W.heavy).fontColor(C.ink)
      Text(subtitle).fontSize(F.caption).fontColor(C.inkMuted).maxLines(1).minFontSize(10).maxFontSize(F.caption)
      Row() {
        Blank()
        DuoIcon({ name: icon, sz: 36, color: tint })
      }.width('100%')
    }
    .padding(14).layoutWeight(1).alignItems(HorizontalAlign.Start).borderRadius(19)
    .linearGradient({ angle: 135, colors: [[mix(tint, C.surface, 0.23), 0], [mix(tint, C.surface, 0.09), 1]] })
    .accessibilityGroup(true).onClick(() => this.open(route))
  }

  @Builder
  tool(title: string, subtitle: string, icon: string, tint: string, route: RouteName) {
    Row({ space: 10 }) {
      if (route === 'oralPractice') {
        this.oralIcon()
      } else {
        DuoIcon({ name: icon, sz: 30, color: tint })
      }
      Column({ space: 5 }) {
        Text(title).fontSize(16).fontWeight(W.bold).fontColor(C.ink)
        Text(subtitle).fontSize(F.caption).fontColor(C.inkMuted)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
    }
    .padding({ top: 15, bottom: 15, left: 13, right: 8 }).layoutWeight(1)
    .borderRadius(16).backgroundColor(C.surface)
    .shadow({ radius: 18, offsetY: 3, color: '#080C1F29' })
    .accessibilityGroup(true).onClick(() => this.open(route))
  }

  @Builder
  label(text: string) {
    Text(text).fontSize(F.body).fontWeight(W.medium).fontColor(C.inkMuted)
      .margin({ top: 5, left: 4 })
  }

  build() {
    Column() {
      TabHeader({ title: '工具', collapsed: this.collapsed, transparent: true }) {
        Row({ space: 5 }) {
          DuoIcon({ name: 'gear', sz: 17, color: C.inkMuted })
          Text('学习服务').fontColor(C.inkMuted).fontSize(F.caption)
        }.height(44).accessibilityGroup(true).onClick(() => this.open('aiAccess'))
      }
      Scroll(this.scroller) {
        Column({ space: 11 }) {
          Row({ space: 12 }) {
            this.featured('拍题答疑', '分步讲解，随时追问', 'bubbleText', '#1596D2', 'aiSolve')
            this.featured('作业批改', '口算、作文、综合', 'seal', '#12B684', 'aiCorrection')
          }.width('100%')
          this.label('作业辅助')
          Row({ space: 12 }) {
            this.tool('AI 老师', '互动讲题', 'books', '#138DB6', 'aiTeacher')
            this.tool('闪电写手', '中英文写作', 'sparkles', '#ED8539', 'aiWriting')
          }.width('100%')
          Row({ space: 12 }) {
            this.tool('拍照翻译', '中英互译', 'textBook', '#25AD90', 'aiTranslate')
            this.tool('单元作文', '审题与选材', 'pencil', '#4186E4', 'unitWriting')
          }.width('100%')
          this.label('学习提升')
          Row({ space: 12 }) {
            this.tool('AI 学习本', '整理错题', 'book', '#0CAD82', 'aiNotes')
            Blank().layoutWeight(1)
          }.width('100%')
          this.label('专项练习')
          Row({ space: 12 }) {
            this.tool('口算练习', '计时巩固训练', '', C.primary, 'oralPractice')
            this.tool('口语练习', '跟读和对话', 'mic', '#DC6151', 'aiSpeak')
          }.width('100%')
        }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      }.layoutWeight(1).width('100%').align(Alignment.Top)
      .onDidScroll(() => {
        this.collapsed = this.scroller.currentOffset().yOffset > 12;
      })
    }
    .width('100%').height('100%')
    .linearGradient({ angle: 168, colors: [[mix('#94C6FF', C.surface, 0.12), 0],
      [mix('#68F6D1', C.surface, 0.14), 0.13], [C.tone('oral_paper'), 0.33]] })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}

@ComponentV2
export struct AiAccessPage {
  @Local locked: boolean = true;
  @Local paired: boolean = false;
  @Local busy: boolean = false;
  @Local entry: string = '';
  @Local message: string = '';

  aboutToAppear(): void {
    this.locked = !ParentLock.isUnlocked();
    if (!this.locked) {
      this.load();
    }
  }

  private async load(): Promise<void> {
    try {
      this.paired = (await familyAccess()).length > 0;
    } catch (e) {
      this.message = '无法读取设备配对状态，请重试';
    }
  }

  private async pair(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const remaining = await connectFamilyAccess(this.entry.trim());
      this.paired = true;
      this.entry = '';
      this.message = `连接成功，家庭今日还可使用 ${remaining} 次`;
    } catch (e) {
      this.message = (e as Error).message;
    } finally {
      this.busy = false;
    }
  }

  private async disconnect(): Promise<void> {
    this.busy = true;
    try {
      await forgetFamilyAccess();
      this.entry = '';
      this.paired = false;
      this.message = '本机已解除配对';
    } catch (e) {
      this.message = '操作失败，请重试';
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column() {
      TitleBar({ title: '学习服务', onBack: () => Router.shared.pop() })
      if (this.locked) {
        Stack() {
          ParentGate({
            reason: '配置学习服务需要家长确认',
            onUnlocked: () => {
              this.locked = false;
              this.load();
            },
            onCancel: () => Router.shared.pop()
          })
        }.layoutWeight(1).width('100%')
      } else {
        Scroll() {
          Column({ space: 16 }) {
            Text(this.paired ? '本机已配对' : '连接家庭学习服务').fontSize(F.heading)
              .fontWeight(W.bold).fontColor(C.ink)
            Text('答疑、批改、写作和语音使用 DeepSeek。提交时会发送本次题目、所选图片、年级和相关对话。朗读会发送待朗读的文本，点“上传识别”才会提交录音。学习记录按孩子保存在本机。')
              .fontSize(F.body).fontColor(C.inkMuted).lineHeight(25)
            Text('由家长输入服务器设置的家庭访问码，供本机所有孩子使用。DeepSeek 密钥仅由服务器保管。')
              .fontSize(F.caption).fontColor(C.inkMuted).lineHeight(20)
            TextInput({ text: this.entry, placeholder: this.paired ? '输入新访问码以更换配对' : '家庭访问码' })
              .type(InputType.Password).maxLength(128).enabled(!this.busy)
              .onChange((s: string) => { this.entry = s; })
            Button(this.busy ? '请稍候…' : '验证并配对').width('100%').height(48)
              .backgroundColor(C.secondary).fontColor(Color.White).enabled(!this.busy && this.entry.trim().length > 0)
              .onClick(() => this.pair())
            if (this.message) {
              Text(this.message).fontSize(14).fontColor(C.ink)
            }
            if (this.paired) {
              Button('解除本机配对').width('100%').fontColor(C.danger).backgroundColor(C.surface)
                .enabled(!this.busy).onClick(() => this.disconnect())
            }
          }.alignItems(HorizontalAlign.Start).padding(20).width('100%')
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      }
    }.width('100%').height('100%').backgroundColor(C.bg)
  }
}
