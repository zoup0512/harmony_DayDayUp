import { abilityAccessCtrl, ApplicationStateChangeCallback } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { Router } from '../features/Router';
import { LearnerStore } from '../stores/LearnerStore';
import { SettingsStore } from '../stores/SettingsStore';
import { synthesizeAi } from './AiApi';
import { AudioPlayer } from './Audio';
import { AppEnv, Files } from './Files';

export const RECORD_SECONDS: number = 45;
const BYTES_PER_SECOND: number = 16000 * 2;

// PCM 16 kHz / 16-bit little-endian / mono。仅在手动结束或达到上限时封装。
export function speechWav(pcm: Uint8Array): ArrayBuffer {
  const length = Math.min(BYTES_PER_SECOND * RECORD_SECONDS, pcm.byteLength) & ~1;
  const wav = new ArrayBuffer(44 + length);
  const view = new DataView(wav);
  view.setUint32(0, 0x52494646); // RIFF
  view.setUint32(4, 36 + length, true);
  view.setUint32(8, 0x57415645); // WAVE
  view.setUint32(12, 0x666d7420); // fmt
  view.setUint32(16, 16, true);
  view.setUint16(20, 1, true);
  view.setUint16(22, 1, true);
  view.setUint32(24, 16000, true);
  view.setUint32(28, BYTES_PER_SECOND, true);
  view.setUint16(32, 2, true);
  view.setUint16(34, 16, true);
  view.setUint32(36, 0x64617461); // data
  view.setUint32(40, length, true);
  new Uint8Array(wav, 44).set(pcm.subarray(0, length));
  return wav;
}

export function watchSpeech(cancel: () => void): () => void {
  const app = AppEnv.ctx().getApplicationContext();
  const learner = LearnerStore.shared.activeId;
  const state: ApplicationStateChangeCallback = {
    onApplicationBackground: cancel,
    onApplicationForeground: (): void => {}
  };
  app.on('applicationStateChange', state);
  const offRoute = Router.shared.onChange(cancel);
  const offLearner = LearnerStore.shared.onChange((): void => {
    if (LearnerStore.shared.activeId !== learner) {
      cancel();
    }
  });
  return (): void => {
    app.off('applicationStateChange', state);
    offRoute();
    offLearner();
    cancel();
  };
}

async function releaseMic(source: audio.AudioCapturer): Promise<void> {
  try {
    source.off('readData');
    source.off('audioInterrupt');
    await source.stop();
  } catch (e) {
    // 等待授权或启动时取消，设备可能还没有开始采集。
  }
  await source.release().catch((): void => {});
}

export class SpeechCapture {
  private static active: SpeechCapture | null = null;
  private static releasing: Promise<void> = Promise.resolve();
  private source: audio.AudioCapturer | null = null;
  private bytes: Uint8Array = new Uint8Array(0);
  private length: number = 0;
  private generation: number = 0;

  static inUse(): boolean {
    return SpeechCapture.active !== null;
  }

  async start(interrupted: () => void): Promise<void> {
    if (SpeechCapture.inUse()) {
      throw new Error('请先结束当前录音');
    }
    const run = ++this.generation;
    SpeechCapture.active = this;
    SpeechPlayer.stopAll();
    try {
      const permissions = await abilityAccessCtrl.createAtManager()
        .requestPermissionsFromUser(AppEnv.ctx(), ['ohos.permission.MICROPHONE']);
      await SpeechCapture.releasing;
      if (this.generation !== run) {
        return;
      }
      if (permissions.authResults[0] !== 0) {
        throw new Error('请在系统设置里允许使用麦克风');
      }
      const source = await audio.createAudioCapturer({
        streamInfo: {
          samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
          channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
        },
        capturerInfo: { source: audio.SourceType.SOURCE_TYPE_MIC, capturerFlags: 0 }
      });
      if (this.generation !== run) {
        await releaseMic(source);
        return;
      }
      this.source = source;
      this.bytes = new Uint8Array(BYTES_PER_SECOND * RECORD_SECONDS);
      source.on('readData', (chunk: ArrayBuffer): void => {
        if (this.generation !== run) {
          return;
        }
        const count = Math.min(chunk.byteLength, this.bytes.length - this.length);
        this.bytes.set(new Uint8Array(chunk, 0, count), this.length);
        this.length += count;
      });
      source.on('audioInterrupt', (event: audio.InterruptEvent): void => {
        if (run === this.generation && event.forceType === audio.InterruptForceType.INTERRUPT_FORCE &&
          event.hintType !== audio.InterruptHint.INTERRUPT_HINT_RESUME) {
          interrupted();
        }
      });
      await source.start();
    } catch (e) {
      if (run === this.generation) {
        this.cancel();
        throw new Error((e as Error).message?.includes('麦克风') ? '请在系统设置里允许使用麦克风' :
          '暂时无法录音，请检查麦克风权限和占用情况');
      }
    }
  }

  finish(): ArrayBuffer | null {
    const wav = this.length >= BYTES_PER_SECOND / 4 ? speechWav(this.bytes.subarray(0, this.length)) : null;
    this.cancel();
    return wav;
  }

  cancel(): void {
    this.generation++;
    if (SpeechCapture.active === this) {
      SpeechCapture.active = null;
    }
    const source = this.source;
    this.source = null;
    this.bytes = new Uint8Array(0);
    this.length = 0;
    if (source !== null) {
      SpeechCapture.releasing = releaseMic(source);
    }
  }
}

function firstPhrase(text: string): string {
  if (text.length <= 500) {
    return text;
  }
  const prefix = text.slice(0, 500);
  for (let i = prefix.length - 1; i >= 240; i--) {
    if (/[。！？.!?\n]/.test(prefix.charAt(i))) {
      return prefix.slice(0, i + 1);
    }
  }
  const space = prefix.lastIndexOf(' ');
  if (space >= 240) {
    return prefix.slice(0, space);
  }
  const last = prefix.charCodeAt(499);
  return last >= 0xd800 && last <= 0xdbff ? prefix.slice(0, 499) : prefix;
}

// 与课文播放器共用单轨。录音和合成音频只在回放时写入缓存，停播即清理。
export class SpeechPlayer {
  private static current: SpeechPlayer | null = null;
  private run: number = 0;
  private file: string = '';
  private off: () => void = () => {};
  private finished: () => void = () => {};
  private failed: (message: string) => void = () => {};

  static stopAll(): void {
    SpeechPlayer.current?.stop();
    AudioPlayer.shared.stop();
  }

  stop(): void {
    this.run++;
    this.off();
    this.off = (): void => {};
    if (SpeechPlayer.current === this) {
      SpeechPlayer.current = null;
      AudioPlayer.shared.stop();
    }
    if (this.file) {
      Files.remove(this.file);
      this.file = '';
    }
    const done = this.finished;
    this.finished = (): void => {};
    done();
  }

  private playFile(path: string, ended: () => void): void {
    const player = AudioPlayer.shared;
    const completed = player.queueCompletionCount;
    player.playFile(path);
    if (!player.isPlaying) {
      throw new Error('请先开启应用声音');
    }
    this.off = player.onChange((): void => {
      if (!player.isPlaying) {
        this.off();
        if (this.file) {
          Files.remove(this.file);
          this.file = '';
        }
        if (player.queueCompletionCount > completed) {
          ended();
        } else {
          this.stop();
        }
      }
    });
  }

  private playWav(wav: ArrayBuffer, ended: () => void): void {
    const dir = AppEnv.cacheDir() + '/ai-voice';
    Files.mkdirs(dir);
    Files.listNames(dir).forEach((file: string): void => Files.remove(dir + '/' + file));
    this.file = dir + '/' + Files.uuid() + '.wav';
    Files.writeBytes(this.file, wav);
    this.playFile(this.file, ended);
  }

  private async speak(text: string, run: number): Promise<void> {
    try {
      const piece = firstPhrase(text);
      const rest = text.slice(piece.length).trim();
      const wav = await synthesizeAi(piece);
      if (this.run === run) {
        this.playWav(wav, (): void => {
          if (rest && this.run === run) {
            this.speak(rest, run);
          } else {
            this.stop();
          }
        });
      }
    } catch (e) {
      if (this.run === run) {
        this.fail((e as Error).message || '朗读失败，请重试');
      }
    }
  }

  private fail(message: string): void {
    this.stop();
    this.failed(message);
  }

  play(text: string, path: string, wav: ArrayBuffer | null, ended: () => void, failed: (message: string) => void): void {
    if (SpeechCapture.inUse() || SettingsStore.shared.isMuted) {
      ended();
      failed(SpeechCapture.inUse() ? '请先结束录音' : '请先开启应用声音');
      return;
    }
    SpeechPlayer.stopAll();
    SpeechPlayer.current = this;
    this.finished = ended;
    this.failed = failed;
    const local = path ? AudioPlayer.shared.resolve(path) : null;
    try {
      if (wav) {
        this.playWav(wav, (): void => this.stop());
      } else if (local) {
        this.playFile(local, (): void => this.stop());
      } else {
        this.speak(text.trim(), ++this.run);
      }
    } catch (e) {
      this.fail('暂时无法播放，请重试');
    }
  }
}
