import { C, F, R, W, alpha } from '../design/Theme';
import { transcribeAi } from '../services/AiApi';
import { RECORD_SECONDS, SpeechCapture, SpeechPlayer, watchSpeech } from '../services/AiSpeech';
import { DuoIcon, SmallChunkyButton } from './Kit';

@ComponentV2
export struct AiReadButton {
  @Param text: string = '';
  @Param label: string = '朗读';
  @Param path: string = '';
  @Local playing: boolean = false;
  private speaker: SpeechPlayer = new SpeechPlayer();
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    this.unsubscribe = watchSpeech((): void => this.speaker.stop());
  }

  aboutToDisappear(): void {
    this.unsubscribe();
  }

  @Monitor('text', 'path')
  changed(): void {
    this.speaker.stop();
  }

  private toggle(): void {
    if (this.playing) {
      this.speaker.stop();
      return;
    }
    if (!this.text.trim()) {
      return;
    }
    this.playing = true;
    this.speaker.play(this.text, this.path, null, (): void => {
      this.playing = false;
    }, (message: string): void => {
      this.getUIContext().getPromptAction().showToast({ message: message });
    });
  }

  build() {
    Row({ space: 6 }) {
      DuoIcon({ name: this.playing ? 'stop' : 'speaker', color: C.secondary, sz: 18 })
      Text(this.playing ? '停止' : this.label).fontSize(F.caption).fontWeight(W.bold).fontColor(C.ink)
    }.height(40).padding({ left: 14, right: 14 }).backgroundColor(alpha(C.secondary, 0.12))
    .borderRadius(R.large).onClick(() => this.toggle())
  }
}

type MicState = 'idle' | 'starting' | 'recording' | 'ready' | 'uploading' | 'done';

@ComponentV2
export struct AiVoiceInput {
  @Param busy: boolean = false;
  @Param keepReplay: boolean = false;
  @Event onText: (text: string) => void = () => {};
  @Local phase: MicState = 'idle';
  @Local seconds: number = 0;
  @Local replaying: boolean = false;
  @Local message: string = '';
  private capture: SpeechCapture = new SpeechCapture();
  private player: SpeechPlayer = new SpeechPlayer();
  private wav: ArrayBuffer | null = null;
  private timer: number = -1;
  private run: number = 0;
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    this.unsubscribe = watchSpeech((): void => this.cancel());
  }

  aboutToDisappear(): void {
    this.unsubscribe();
  }

  @Monitor('busy')
  onBusy(): void {
    if (this.busy && this.phase !== 'done') {
      this.cancel();
    }
  }

  private cancel(): void {
    this.run++;
    clearInterval(this.timer);
    this.capture.cancel();
    this.player.stop();
    this.phase = 'idle';
    this.message = '';
    this.wav = null;
  }

  private async start(): Promise<void> {
    if (this.busy || (this.phase !== 'idle' && this.phase !== 'done')) {
      return;
    }
    this.cancel();
    const run = this.run;
    this.phase = 'starting';
    try {
      await this.capture.start((): void => {
        this.cancel();
        this.message = '录音中断，请重新录制';
      });
      if (this.run !== run) {
        return;
      }
      this.phase = 'recording';
      this.seconds = 0;
      const start = Date.now();
      this.timer = setInterval((): void => {
        this.seconds = Math.floor((Date.now() - start) / 1000);
        if (this.seconds >= RECORD_SECONDS) {
          this.finish();
        }
      }, 250);
    } catch (e) {
      if (this.run === run) {
        this.phase = 'idle';
        this.message = (e as Error).message;
      }
    }
  }

  private finish(): void {
    clearInterval(this.timer);
    this.wav = this.capture.finish();
    if (this.wav) {
      this.seconds = Math.ceil((this.wav.byteLength - 44) / 32000);
      this.phase = 'ready';
    } else {
      this.phase = 'idle';
      this.message = '这段录音太短，请再说一次';
    }
  }

  private replay(): void {
    if (this.replaying || !this.wav) {
      this.player.stop();
      return;
    }
    this.message = '';
    this.replaying = true;
    this.player.play('', '', this.wav, (): void => {
      this.replaying = false;
    }, (message: string): void => {
      this.message = message;
    });
  }

  private async submit(): Promise<void> {
    if (this.phase !== 'ready' || !this.wav || this.busy) {
      return;
    }
    this.player.stop();
    this.phase = 'uploading';
    this.message = '';
    const run = ++this.run;
    try {
      const result = (await transcribeAi(this.wav)).trim();
      if (!result) {
        throw new Error('没有听清，请重新录音');
      }
      if (run !== this.run) {
        return;
      }
      if (this.keepReplay) {
        this.phase = 'done';
      } else {
        this.cancel();
      }
      this.onText(result);
    } catch (e) {
      if (run === this.run) {
        this.phase = 'ready';
        this.message = (e as Error).message || '没有识别成功，请重试';
      }
    }
  }

  build() {
    Column({ space: 7 }) {
      Row({ space: 8 }) {
        if (this.phase === 'idle') {
          SmallChunkyButton({
            label: '开始录音', icon: 'mic', active: !this.busy,
            bgColor: C.secondary, shadowColor: C.secondaryDark, onTap: () => this.start()
          }).layoutWeight(1)
          Text(`最长 ${RECORD_SECONDS} 秒`).fontSize(F.caption).fontColor(C.inkMuted).padding({ left: 8, right: 8 })
        } else if (this.phase === 'recording' || this.phase === 'starting') {
          SmallChunkyButton({
            label: this.phase === 'starting' ? '准备中…' : `停止录音  ${this.seconds}s`,
            icon: 'stop', bgColor: C.danger, shadowColor: C.dangerDark,
            active: this.phase === 'recording', onTap: () => this.finish()
          }).layoutWeight(1)
        } else if (this.phase === 'uploading') {
          LoadingProgress().width(24).height(24).color(C.secondary)
          Text('正在识别…').fontSize(F.caption).fontColor(C.inkMuted).layoutWeight(1)
        } else {
          SmallChunkyButton({
            label: this.replaying ? '停止' : `回放 ${this.seconds}s`,
            bgColor: C.secondary, shadowColor: C.secondaryDark, onTap: () => this.replay()
          }).layoutWeight(1)
          if (this.phase === 'ready') {
            SmallChunkyButton({
              label: '上传识别', active: !this.busy, bgColor: C.primary, shadowColor: C.primaryDark,
              onTap: () => this.submit()
            }).layoutWeight(1)
          } else {
            SmallChunkyButton({
              label: '重新录音', active: !this.busy, icon: 'mic', bgColor: C.primary, shadowColor: C.primaryDark,
              onTap: () => this.start()
            }).layoutWeight(1)
          }
        }
        if (this.phase !== 'idle') {
          Text(this.phase === 'done' ? '清除' : '取消').fontSize(F.caption).fontColor(C.inkMuted).width(44)
            .height(44).textAlign(TextAlign.Center).onClick(() => this.cancel())
        }
      }.width('100%')
      if (this.message) {
        Text(this.message).fontColor(C.danger).fontSize(F.caption).width('100%')
      } else if (this.phase === 'ready') {
        Text('点「上传识别」后，这段录音会发送给语音服务。')
          .fontColor(C.inkMuted).fontSize(F.caption).width('100%')
      }
    }.width('100%')
  }
}
