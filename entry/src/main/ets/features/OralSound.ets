import { C, W, alpha, ORAL_GREEN } from '../design/Theme';
import { AudioPlayer } from '../services/Audio';
import { ORAL_MUSIC, oralMusicOn } from '../services/OralAudio';
import { SettingsStore } from '../stores/SettingsStore';
import { Router } from './Router';

@ComponentV2
export struct OralSound {
  @Event onMenuChange: (visible: boolean) => void = () => {};
  @Local opened: boolean = false;
  @Local effects: boolean = true;
  @Local music: boolean = true;
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    this.sync();
    this.unsubscribe = Router.shared.onChange(() => this.sync());
  }

  aboutToDisappear(): void {
    this.unsubscribe();
  }

  private sync(): void {
    this.effects = !SettingsStore.shared.isMuted;
    this.music = oralMusicOn();
  }

  private setMusic(on: boolean): void {
    this.music = on;
    SettingsStore.shared.setString(ORAL_MUSIC, on ? 'on' : 'off');
  }

  @Builder
  setting(title: string, on: boolean, change: (value: boolean) => void) {
    Row() {
      Text(title).fontSize(16).fontColor(C.tone('oral_ink')).fontWeight(W.medium).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: on }).selectedColor(ORAL_GREEN)
        .onChange((value: boolean) => change(value)).accessibilityText(title)
    }.width('100%').height(52)
  }

  @Builder
  menu() {
    Column() {
      this.setting('音效音乐', this.effects, (on: boolean) => {
        this.setMusic(this.music);
        this.effects = on;
        SettingsStore.shared.setMuted(!on);
        if (!on) {
          AudioPlayer.shared.stop();
        }
      })
      Divider().color(alpha(C.ink, 0.08))
      this.setting('背景音乐', this.music, (on: boolean) => this.setMusic(on))
    }.width(214).padding({ left: 15, right: 15, top: 2, bottom: 2 })
  }

  build() {
    Stack() {
      SymbolGlyph(this.effects || this.music ? $r('sys.symbol.speaker_wave_2') : $r('sys.symbol.speaker_slash'))
        .fontColor([C.tone('oral_ink')]).fontSize(22)
    }
    .width(44).height(44).accessibilityText('声音设置')
    .onClick(() => {
      this.opened = true;
      this.onMenuChange(true);
    })
    .bindPopup(this.opened, {
      builder: this.menu, placement: Placement.BottomRight, popupColor: C.surface, enableArrow: false,
      autoCancel: true, mask: true, targetSpace: 4,
      onStateChange: (state: PopupStateChangeParam) => {
        if (!state.isVisible && this.opened) {
          this.opened = false;
          this.onMenuChange(false);
        }
      }
    })
  }
}
