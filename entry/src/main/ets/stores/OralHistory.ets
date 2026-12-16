import { DEFAULT_ORAL_BOOK, ORAL_BOOKS, OralBook, OralQuestion, OralTopic, OralUnit } from '../domain/OralMath';
import { Files } from '../services/Files';
import { LearnerStore } from './LearnerStore';

export const ORAL_COUNTS: number[] = [10, 20, 30, 60, 100];

export interface OralResponse {
  question: OralQuestion;
  value: string; // 跳过的题保留空字符串
}

export interface OralRecord {
  topicId: string;
  date: string;
  elapsedMs: number;
  answers: OralResponse[];
}

export function oralBookFor(topicId: string): OralBook {
  return ORAL_BOOKS.find((book: OralBook): boolean =>
    book.units.some((unit: OralUnit): boolean =>
      unit.topics.some((topic: OralTopic): boolean => topic.id === topicId))) ?? DEFAULT_ORAL_BOOK;
}

export function oralTopicTitle(topicId: string): string {
  for (const unit of oralBookFor(topicId).units) {
    const topic = unit.topics.find((t: OralTopic): boolean => t.id === topicId);
    if (topic) {
      return topic.title === '单元练习' ? unit.title + ' · 单元练习' : topic.title;
    }
  }
  return '口算练习';
}

export function oralTime(ms: number): string {
  const seconds = Math.floor(ms / 1000);
  return Math.floor(seconds / 60).toString().padStart(2, '0') + ':' + (seconds % 60).toString().padStart(2, '0');
}

export function oralAccuracy(record: OralRecord): string {
  const right = record.answers.filter((a: OralResponse): boolean => a.value === a.question.answer).length;
  return Math.round(100 * right / record.answers.length) + '%';
}

// 每个孩子单独保留最近 20 张答题卡，原始笔迹仅用于本次结算。
export class OralHistory {
  private static path(id: string): string {
    return LearnerStore.shared.dirOf(id) + '/oral-practice.json';
  }

  static read(id: string): OralRecord[] {
    const raw = Files.readText(OralHistory.path(id));
    if (raw === null) {
      return [];
    }
    try {
      const records = JSON.parse(raw) as OralRecord[];
      return records.filter((r: OralRecord): boolean => typeof r?.topicId === 'string' &&
        typeof r.date === 'string' && Number.isFinite(r.elapsedMs) && Array.isArray(r.answers) &&
        ORAL_COUNTS.includes(r.answers.length) && r.answers.every((a: OralResponse): boolean =>
          typeof a?.value === 'string' && typeof a.question?.left === 'string' &&
          typeof a.question.right === 'string' && typeof a.question.answer === 'string')).slice(0, 20);
    } catch (e) {
      return [];
    }
  }

  static save(id: string, record: OralRecord): void {
    const recent = OralHistory.read(id).slice(0, 19);
    recent.unshift(record);
    Files.writeTextAtomic(OralHistory.path(id), JSON.stringify(recent));
  }

  static clear(id: string): void {
    Files.remove(OralHistory.path(id));
  }
}
