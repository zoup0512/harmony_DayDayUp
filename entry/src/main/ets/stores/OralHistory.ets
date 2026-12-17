import { InkPoint } from '../domain/OralInk';
import { ORAL_EDITIONS, OralQuestion, oralBookIndex, oralTopicTitle } from '../domain/OralMath';
import { Files } from '../services/Files';
import { LearnerStore } from './LearnerStore';

export const ORAL_COUNTS: number[] = [10, 20, 30, 60, 100];

export interface OralSelection {
  topicId: string;
  count: number;
  title: string;
  book: number;
}

export interface OralResponse {
  question: OralQuestion;
  value: string; // 跳过的题保留空字符串
  ink?: InkPoint[][];
}

export interface OralRecord {
  topicId: string;
  title?: string;
  book?: number;
  date: string;
  time?: string;
  elapsedMs: number;
  answers: OralResponse[];
}

export function oralTime(ms: number): string {
  const seconds = Math.floor(ms / 1000);
  return Math.floor(seconds / 60).toString().padStart(2, '0') + ':' + (seconds % 60).toString().padStart(2, '0');
}

export function oralAccuracy(record: OralRecord): string {
  const right = record.answers.filter((a: OralResponse): boolean => a.value === a.question.answer).length;
  return Math.round(100 * right / record.answers.length) + '%';
}

function validBook(book: number): boolean {
  return Number.isInteger(book) && book >= 0 && book < ORAL_EDITIONS.length * 12;
}

function validResponse(a: OralResponse): boolean {
  if (typeof a?.value !== 'string' || typeof a.question?.left !== 'string' ||
    typeof a.question.right !== 'string' || typeof a.question.answer !== 'string') {
    return false;
  }
  // 笔迹损坏时仍用已保存的答案还原答题卡。
  const ink = a.ink;
  if (ink !== undefined && (!Array.isArray(ink) || ink.length > 24 ||
    !ink.every((line: InkPoint[]): boolean => Array.isArray(line) && line.length >= 2 && line.length <= 120 &&
      line.every((p: InkPoint): boolean => Number.isFinite(p?.x) && Number.isFinite(p?.y))))) {
    a.ink = undefined;
  }
  return true;
}

// 每题最多保留 120 个采样点，保留每一笔的起点和终点，供答题卡缩略图使用。
function compactAnswer(answer: OralResponse): OralResponse {
  const result: OralResponse = { question: answer.question, value: answer.value };
  const lines = answer.ink;
  if (!lines || lines.length === 0 || lines.length > 24) {
    return result;
  }
  const limit = Math.floor(120 / lines.length);
  const ink: InkPoint[][] = [];
  for (const line of lines) {
    const count = Math.min(limit, line.length);
    if (count < 2) {
      continue;
    }
    const samples: InkPoint[] = [];
    for (let i = 0; i < count; i++) {
      const p = line[Math.round(i * (line.length - 1) / (count - 1))];
      samples.push({ x: Math.round(p.x), y: Math.round(p.y) });
    }
    ink.push(samples);
  }
  result.ink = ink;
  return result;
}

// 每个孩子单独保留最近 20 张答题卡。开始练习时就更新选择，中途退出也能回到同一专题。
export class OralHistory {
  private static path(id: string): string {
    return LearnerStore.shared.dirOf(id) + '/oral-practice.json';
  }

  private static selectionPath(id: string): string {
    return LearnerStore.shared.dirOf(id) + '/oral-selection.json';
  }

  static markStarted(id: string, topicId: string, count: number, title: string, book: number): void {
    const selection: OralSelection = { topicId: topicId, count: count, title: title, book: book };
    Files.writeTextAtomic(OralHistory.selectionPath(id), JSON.stringify(selection));
  }

  static lastStarted(id: string): OralSelection | undefined {
    const raw = Files.readText(OralHistory.selectionPath(id));
    if (raw !== null) {
      try {
        const last = JSON.parse(raw) as OralSelection;
        if (typeof last?.topicId === 'string' && last.topicId.length > 0 &&
          typeof last.title === 'string' && validBook(last.book) &&
          ORAL_COUNTS.includes(last.count)) {
          return last;
        }
      } catch (e) {
        // 旧版本只有答题卡，可用最近一条恢复选择。
      }
    }
    const record = OralHistory.read(id)[0];
    if (!record) {
      return undefined;
    }
    return {
      topicId: record.topicId, count: record.answers.length,
      title: record.title ?? oralTopicTitle(record.topicId), book: record.book ?? oralBookIndex(record.topicId)
    };
  }

  static read(id: string): OralRecord[] {
    const raw = Files.readText(OralHistory.path(id));
    if (raw === null) {
      return [];
    }
    try {
      const records = JSON.parse(raw) as OralRecord[];
      return records.filter((r: OralRecord): boolean => typeof r?.topicId === 'string' &&
        typeof r.date === 'string' && Number.isFinite(r.elapsedMs) && r.elapsedMs >= 0 &&
        (r.title === undefined || typeof r.title === 'string') && (r.time === undefined || typeof r.time === 'string') &&
        (r.book === undefined || validBook(r.book)) && Array.isArray(r.answers) &&
        ORAL_COUNTS.includes(r.answers.length) && r.answers.every(validResponse)).slice(0, 20);
    } catch (e) {
      return [];
    }
  }

  static save(id: string, record: OralRecord): void {
    const recent = OralHistory.read(id).slice(0, 19);
    const now = new Date();
    recent.unshift({
      topicId: record.topicId, title: record.title, book: record.book, date: record.date,
      time: now.getHours().toString().padStart(2, '0') + ':' + now.getMinutes().toString().padStart(2, '0'),
      elapsedMs: record.elapsedMs, answers: record.answers.map(compactAnswer)
    });
    Files.writeTextAtomic(OralHistory.path(id), JSON.stringify(recent));
  }

  static removeSelected(id: string, snapshot: OralRecord[], indices: number[]): OralRecord[] {
    const current = OralHistory.read(id);
    // 确认弹窗期间若记录发生变化，不能再用原来的下标删除。
    if (indices.some((index: number): boolean =>
      !current[index] || JSON.stringify(current[index]) !== JSON.stringify(snapshot[index]))) {
      throw new Error('练习记录已改变，请重新选择');
    }
    const kept = current.filter((_record: OralRecord, index: number): boolean => !indices.includes(index));
    Files.writeTextAtomic(OralHistory.path(id), JSON.stringify(kept));
    return kept;
  }

  static clear(id: string): void {
    Files.remove(OralHistory.path(id));
    Files.remove(OralHistory.selectionPath(id));
  }
}
