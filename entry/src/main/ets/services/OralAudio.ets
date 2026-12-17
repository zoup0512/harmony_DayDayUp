import { audio } from '@kit.AudioKit';
import { media } from '@kit.MediaKit';
import { taskpool } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { SettingsStore } from '../stores/SettingsStore';
import { AppEnv, Files } from './Files';
import { renderSfxWav } from './SfxSynth';

export const ORAL_MUSIC = 'cstf.oralMusic';

export function oralMusicOn(): boolean {
  const saved = SettingsStore.shared.getString(ORAL_MUSIC);
  return saved === '' ? !SettingsStore.shared.isMuted : saved === 'on';
}

@Concurrent
function renderLoop(): ArrayBuffer {
  return renderSfxWav('oralLoop', 0);
}

// 独立的循环音轨，离开练习页或暂停时释放。迟到的合成结果不能重新启动播放器。
export class OralAudio {
  private player: media.AVPlayer | null = null;
  private file: fs.File | null = null;
  private generation: number = 0;
  private running: boolean = false;

  setActive(active: boolean): void {
    if (active === this.running) {
      return;
    }
    this.running = active;
    const generation = ++this.generation;
    if (active) {
      this.start(generation);
      return;
    }
    const player = this.player;
    this.player = null;
    player?.release().catch(() => {});
    if (this.file !== null) {
      const file = this.file;
      this.file = null;
      fs.close(file).catch(() => {});
    }
  }

  private async start(generation: number): Promise<void> {
    try {
      const path = AppEnv.cacheDir() + '/oral-loop-v1.wav';
      if (!Files.exists(path)) {
        const bytes = await taskpool.execute(renderLoop) as ArrayBuffer;
        if (generation !== this.generation) {
          return;
        }
        Files.writeBytes(path, bytes);
      }
      const player = await media.createAVPlayer();
      if (generation !== this.generation) {
        await player.release();
        return;
      }
      this.player = player;
      const cancel = (): void => {
        if (generation === this.generation) {
          this.setActive(false);
        }
      };
      player.on('error', cancel);
      player.on('stateChange', (state: string) => {
        if (generation !== this.generation) {
          return;
        }
        if (state === 'initialized') {
          player.audioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_MUSIC, rendererFlags: 0 };
          player.prepare().catch(cancel);
        } else if (state === 'prepared') {
          player.loop = true;
          player.play().catch(cancel);
        }
      });
      this.file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      player.fdSrc = { fd: this.file.fd };
    } catch (e) {
      if (generation === this.generation) {
        this.setActive(false);
      }
    }
  }
}
