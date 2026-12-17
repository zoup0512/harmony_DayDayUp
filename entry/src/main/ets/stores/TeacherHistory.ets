import { AiAnswer } from '../services/AiApi';
import { Files } from '../services/Files';
import { LearnerStore } from './LearnerStore';

export type HistoryKind = '课堂' | '闪电写手' | '单元作文';

export interface LessonTurn {
  input: string;
  reply: AiAnswer;
}

export interface WritingSettings {
  details: string;
  genre: string;
  wordCount: number;
  english: boolean;
  upper: boolean;
  mode: string;
}

export interface TeacherRecord {
  id: string;
  grade: number;
  updated: number;
  title: string;
  turns: LessonTurn[];
  textbook?: string;
  writing?: WritingSettings;
}

function validTurn(turn: LessonTurn): boolean {
  const reply = turn?.reply;
  return typeof turn?.input === 'string' && typeof reply?.question === 'string' &&
    typeof reply.subject === 'string' && typeof reply.knowledge === 'string' &&
    typeof reply.answer === 'string' && typeof reply.tip === 'string' &&
    Array.isArray(reply.steps) && reply.steps.every((step: string): boolean => typeof step === 'string');
}

function validRecord(item: TeacherRecord, kind: HistoryKind): boolean {
  if (typeof item?.id !== 'string' || !item.id || !Number.isFinite(item.updated) ||
    !Number.isInteger(item.grade) || item.grade < 1 || item.grade > 6 || typeof item.title !== 'string' ||
    !Array.isArray(item.turns) || !item.turns.length || !item.turns.every(validTurn)) {
    return false;
  }
  if (kind === '课堂') {
    return item.textbook === undefined || typeof item.textbook === 'string';
  }
  const w = item.writing;
  return !!w && typeof w.details === 'string' && typeof w.genre === 'string' &&
    typeof w.english === 'boolean' && typeof w.upper === 'boolean' &&
    Number.isInteger(w.wordCount) && w.wordCount >= 30 && w.wordCount <= 1200 &&
    ['思路', '审题', '范文', '选材', '素材'].includes(w.mode);
}

// 仅持久化问答文本，不保留照片或录音。不同孩子、不同功能的历史分开清理。
export class TeacherHistory {
  private static path(id: string, kind: HistoryKind): string {
    if (LearnerStore.shared.find(id) === null) {
      throw new Error('学习档案已变更，请重新选择');
    }
    const name = kind === '课堂' ? 'teacher' : (kind === '单元作文' ? 'unit-writing' : 'writing');
    return LearnerStore.shared.dirOf(id) + '/ai-' + name + '.json';
  }

  static read(id: string, kind: HistoryKind): TeacherRecord[] {
    const path = TeacherHistory.path(id, kind);
    if (!Files.exists(path)) {
      return [];
    }
    try {
      const rows = JSON.parse(Files.readText(path) ?? 'null') as TeacherRecord[];
      if (Array.isArray(rows) && rows.every((row: TeacherRecord): boolean => validRecord(row, kind))) {
        return rows;
      }
    } catch (e) {
      // 不用空列表覆盖读取失败的历史。
    }
    throw new Error('暂时无法读取历史记录，请稍后重试');
  }

  static save(id: string, kind: HistoryKind, item: TeacherRecord): void {
    if (id !== LearnerStore.shared.activeId || !validRecord(item, kind)) {
      throw new Error('这次记录未能保存');
    }
    const rows = TeacherHistory.read(id, kind).filter((row: TeacherRecord): boolean => row.id !== item.id);
    rows.unshift(item);
    Files.writeTextAtomic(TeacherHistory.path(id, kind), JSON.stringify(rows.slice(0, 20)));
  }

  static remove(id: string, kind: HistoryKind, recordId: string): void {
    if (id !== LearnerStore.shared.activeId) {
      throw new Error('学习档案已变更');
    }
    const rows = recordId ? TeacherHistory.read(id, kind).filter((row: TeacherRecord): boolean =>
      row.id !== recordId) : [];
    Files.writeTextAtomic(TeacherHistory.path(id, kind), JSON.stringify(rows));
  }

  static clear(id: string): void {
    if (LearnerStore.shared.find(id) === null) {
      return;
    }
    const kinds: HistoryKind[] = ['课堂', '单元作文', '闪电写手'];
    for (const kind of kinds) {
      const path = TeacherHistory.path(id, kind);
      Files.remove(path);
      Files.remove(path + '.tmp');
    }
  }
}
