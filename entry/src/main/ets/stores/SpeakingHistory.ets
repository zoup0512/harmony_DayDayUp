import { Files } from '../services/Files';
import { LearnerStore } from './LearnerStore';

export interface SpeakingTurn {
  learner: string;
  teacher: string;
  help: string;
}

export interface SpeakingRecord {
  id: string;
  time: number;
  title: string;
  grade: number;
  reference: string;
  path: string;
  heard: string;
  help: string;
  turns: SpeakingTurn[];
}

function valid(record: SpeakingRecord): boolean {
  return typeof record?.id === 'string' && typeof record.title === 'string' && Number.isFinite(record.time) &&
    Number.isInteger(record.grade) && record.grade >= 1 && record.grade <= 6 &&
    typeof record.reference === 'string' && typeof record.heard === 'string' && typeof record.path === 'string' &&
    typeof record.help === 'string' && Array.isArray(record.turns) &&
    record.turns.every((turn: SpeakingTurn): boolean => typeof turn?.learner === 'string' &&
      typeof turn.teacher === 'string' && typeof turn.help === 'string');
}

// 只保存文字。每段对话更新同一条记录，最多保留最近 60 次练习。
export class SpeakingHistory {
  private static path(id: string): string {
    return LearnerStore.shared.dirOf(id) + '/speaking.json';
  }

  static read(id: string): SpeakingRecord[] {
    const path = SpeakingHistory.path(id);
    if (!Files.exists(path)) {
      return [];
    }
    try {
      const entries = JSON.parse(Files.readText(path) ?? 'null') as SpeakingRecord[];
      if (Array.isArray(entries) && entries.every(valid)) {
        return entries;
      }
    } catch (e) {
      // 原文件不可读时保留原件。
    }
    throw new Error('暂时无法读取口语练习记录');
  }

  static save(id: string, record: SpeakingRecord): void {
    if (LearnerStore.shared.activeId !== id || !valid(record)) {
      throw new Error('请重新打开练习');
    }
    const entries = SpeakingHistory.read(id).filter((entry: SpeakingRecord): boolean => entry.id !== record.id);
    entries.unshift(record);
    Files.writeTextAtomic(SpeakingHistory.path(id), JSON.stringify(entries.slice(0, 60)));
  }

  static clear(id: string): void {
    const path = SpeakingHistory.path(id);
    Files.remove(path);
    Files.remove(path + '.tmp');
  }
}
