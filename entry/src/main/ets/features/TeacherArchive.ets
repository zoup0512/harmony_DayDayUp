import { ChunkyButton, ModalCard, TitleBar } from '../components/Kit';
import { C, CONTENT_MAX_W, F, R, W } from '../design/Theme';
import { dateKey } from '../domain/Dates';
import { ORAL_GRADES } from '../domain/OralMath';
import { ParentLock } from '../services/ParentLock';
import { LearnerStore } from '../stores/LearnerStore';
import { HistoryKind, TeacherHistory, TeacherRecord } from '../stores/TeacherHistory';
import { ParentGate } from './Family';
import { Router } from './Router';

@ComponentV2
export struct TeacherArchive {
  @Param kind: HistoryKind = '课堂';
  @Event onClose: () => void = () => {};
  @Event onOpen: (item: TeacherRecord) => void = () => {};
  @Event onRemoved: (id: string) => void = () => {};
  @Local rows: TeacherRecord[] = [];
  @Local errorText: string = '';
  @Local confirm: boolean = false;
  @Local gate: boolean = false;
  private recordId: string = '';
  private owner: string = '';
  private unsubscribe: () => void = () => {};

  aboutToAppear(): void {
    this.owner = LearnerStore.shared.activeId;
    this.unsubscribe = Router.shared.interceptBack((): boolean => {
      this.back();
      return true;
    });
    this.load();
  }

  aboutToDisappear(): void {
    this.unsubscribe();
  }

  private load(): void {
    try {
      this.rows = TeacherHistory.read(this.owner, this.kind);
      this.errorText = '';
    } catch (e) {
      this.errorText = (e as Error).message;
    }
  }

  private back(): void {
    if (this.gate || this.confirm) {
      this.confirm = false;
      this.gate = false;
      return;
    }
    this.onClose();
  }

  private requestDelete(record: string): void {
    this.recordId = record;
    this.confirm = true;
  }

  private remove(): void {
    this.confirm = false;
    if (!ParentLock.isUnlocked()) {
      this.gate = true;
      return;
    }
    try {
      TeacherHistory.remove(this.owner, this.kind, this.recordId);
      this.onRemoved(this.recordId);
      this.load();
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '删除失败，请稍后再试' });
    }
  }

  private label(row: TeacherRecord): string {
    const time = new Date(row.updated);
    const detail = row.writing?.mode ?? (row.turns.length + ' 轮问答');
    return dateKey(time) + ' ' + String(time.getHours()).padStart(2, '0') + ':' +
      String(time.getMinutes()).padStart(2, '0') + ' · ' + ORAL_GRADES[row.grade - 1] + ' · ' + detail;
  }

  build() {
    Stack() {
      Column() {
        TitleBar({ title: this.kind + '记录', sideWidth: 68, onBack: () => this.back() }) {
          if (this.rows.length || this.errorText) {
            Text('清空').fontSize(15).fontColor(C.dangerDark).padding(10)
              .onClick(() => this.requestDelete(''))
          }
        }
        Scroll() {
          Column({ space: 12 }) {
            if (this.errorText) {
              Text(this.errorText).fontColor(C.ink)
              Button('重试').onClick(() => this.load())
            } else if (!this.rows.length) {
              Text('还没有' + this.kind + '记录').fontSize(F.body).fontColor(C.inkMuted).margin({ top: 72 })
            } else {
              Text('本机保留最近 20 条' + this.kind + '记录').fontSize(F.caption).fontColor(C.inkMuted)
              ForEach(this.rows, (row: TeacherRecord) => {
                Row({ space: 8 }) {
                  Column({ space: 8 }) {
                    Text(row.title).fontSize(F.body).fontWeight(W.bold).fontColor(C.ink)
                      .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.label(row)).fontSize(F.caption).fontColor(C.inkMuted)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .accessibilityGroup(true).onClick(() => this.onOpen(row))
                  Text('删除').fontColor(C.inkMuted).fontSize(14).padding(8)
                    .accessibilityText('删除' + row.title).onClick(() => this.requestDelete(row.id))
                }.width('100%').padding(15).borderRadius(R.card).backgroundColor(C.surface)
              }, (row: TeacherRecord) => row.id)
            }
          }.width('100%').constraintSize({ maxWidth: CONTENT_MAX_W }).padding(16)
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      }.width('100%').height('100%').accessibilityLevel(this.gate || this.confirm ? 'no-hide-descendants' : 'auto')
      if (this.confirm) {
        ModalCard({ onBackdrop: () => this.back() }) {
          Text(this.recordId ? '删除这条记录？' : '清空当前孩子的' + this.kind + '记录？')
            .fontWeight(W.bold).fontSize(F.subhead).fontColor(C.ink)
          ChunkyButton({ label: '确认删除', variant: 'danger', onTap: () => this.remove() })
          ChunkyButton({ label: '取消', variant: 'ghost', onTap: () => this.back() })
        }
      }
      if (this.gate) {
        ParentGate({ reason: '删除记录需要家长确认', onCancel: () => this.back(), onUnlocked: () => {
          this.gate = false;
          this.remove();
        } })
      }
    }.width('100%').height('100%').backgroundColor(C.bg)
  }
}
