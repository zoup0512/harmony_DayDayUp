import { AiAnswer } from '../services/AiApi';
import { Files } from '../services/Files';
import { LearnerStore } from './LearnerStore';

export interface StudyNote {
  id: string;
  grade: number;
  solution: AiAnswer;
  mastered: boolean;
}

function validNote(note: StudyNote): boolean {
  const a = note?.solution;
  return typeof note?.id === 'string' && note.id.length > 0 && typeof note.mastered === 'boolean' &&
    Number.isInteger(note.grade) && note.grade >= 1 && note.grade <= 6 &&
    typeof a?.question === 'string' && a.question.trim().length > 0 && typeof a.subject === 'string' &&
    typeof a.knowledge === 'string' && typeof a.answer === 'string' && typeof a.tip === 'string' &&
    Array.isArray(a.steps) && a.steps.every((step: string): boolean => typeof step === 'string');
}

// 每次更新前读取当前孩子的最新内容，避免从答疑页返回时用旧列表覆盖新题。
export class StudyNotes {
  private static path(id: string): string {
    if (LearnerStore.shared.find(id) === null) {
      throw new Error('学习档案已变更，请重新选择');
    }
    return LearnerStore.shared.dirOf(id) + '/study-notes.json';
  }

  static read(id: string): StudyNote[] {
    const path = StudyNotes.path(id);
    if (!Files.exists(path)) {
      return [];
    }
    try {
      const notes = JSON.parse(Files.readText(path) ?? 'null') as StudyNote[];
      if (Array.isArray(notes) && notes.every(validNote)) {
        return notes;
      }
    } catch (e) {
      // 读取异常时禁止把空数组当成原数据写回。
    }
    throw new Error('暂时无法读取学习本，请稍后重试');
  }

  private static write(id: string, notes: StudyNote[]): void {
    try {
      Files.writeTextAtomic(StudyNotes.path(id), JSON.stringify(notes));
    } catch (e) {
      throw new Error('学习本保存失败，请检查存储空间后重试');
    }
  }

  static save(learnerId: string, answer: AiAnswer, grade: number): void {
    const notes = StudyNotes.read(learnerId);
    const index = notes.findIndex((n: StudyNote): boolean => n.grade === grade &&
      n.solution.subject === answer.subject && n.solution.question.trim() === answer.question.trim());
    const note: StudyNote = {
      id: index < 0 ? Files.uuid() : notes[index].id,
      grade: grade,
      solution: answer,
      mastered: index >= 0 && notes[index].mastered
    };
    if (!validNote(note)) {
      throw new Error('题目不完整，请重新获取');
    }
    if (index >= 0) {
      notes.splice(index, 1);
    }
    notes.unshift(note);
    StudyNotes.write(learnerId, notes);
  }

  static mark(id: string, noteId: string, mastered: boolean): void {
    const notes = StudyNotes.read(id);
    const note = notes.find((n: StudyNote): boolean => n.id === noteId);
    if (!note) {
      throw new Error('这道题已移除，请重新选择');
    }
    note.mastered = mastered;
    StudyNotes.write(id, notes);
  }

  static remove(id: string, noteId: string): void {
    const kept = StudyNotes.read(id).filter((note: StudyNote): boolean => note.id !== noteId);
    StudyNotes.write(id, kept);
  }

  static clear(id: string): void {
    if (LearnerStore.shared.find(id) !== null) {
      const path = StudyNotes.path(id);
      Files.remove(path);
      Files.remove(path + '.tmp');
    }
  }
}
