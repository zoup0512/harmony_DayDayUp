import { dateKey } from '../domain/Dates';
import { PrintedSheet } from '../domain/OralCorrection';
import { OralQuestion } from '../domain/OralMath';
import { CorrectionItem, CorrectionResult } from '../services/AiApi';
import { Files } from '../services/Files';
import { LearnerStore } from './LearnerStore';

export interface CorrectionRecord {
  id: string;
  date: string;
  mode: string;
  grade: number;
  sheetCode: string;
  page: number;
  result: CorrectionResult;
  revisions: string[];
}

interface HistoryData {
  sheets: PrintedSheet[];
  records: CorrectionRecord[];
}

function validGrade(grade: number): boolean {
  return Number.isInteger(grade) && grade >= 1 && grade <= 6;
}

function validSheet(sheet: PrintedSheet): boolean {
  return typeof sheet?.code === 'string' && typeof sheet.title === 'string' && validGrade(sheet.grade) &&
    typeof sheet.date === 'string' && Array.isArray(sheet.questions) && sheet.questions.length > 0 &&
    sheet.questions.every((q: OralQuestion): boolean => typeof q?.left === 'string' && typeof q.right === 'string' &&
      typeof q.comparison === 'boolean' && typeof q.answer === 'string' && q.answer.length > 0);
}

function validRecord(record: CorrectionRecord): boolean {
  const result = record?.result;
  return typeof record?.id === 'string' && typeof record.date === 'string' && validGrade(record.grade) &&
    typeof record.mode === 'string' && typeof record.sheetCode === 'string' && Number.isInteger(record.page) &&
    typeof result?.subject === 'string' && typeof result.summary === 'string' && typeof result.tip === 'string' &&
    Array.isArray(result.items) && result.items.length > 0 &&
    result.items.every((item: CorrectionItem): boolean => Number.isInteger(item?.number) &&
      typeof item.question === 'string' && typeof item.studentAnswer === 'string' && typeof item.answer === 'string' &&
      typeof item.explanation === 'string' && typeof item.knowledge === 'string' && typeof item.verdict === 'string') &&
    Array.isArray(record.revisions) && record.revisions.length === result.items.length &&
    record.revisions.every((value: string): boolean => typeof value === 'string');
}

export class CorrectionHistory {
  private static path(id: string): string {
    if (!LearnerStore.shared.find(id)) {
      throw new Error('学习档案已变更，请重新选择');
    }
    return LearnerStore.shared.dirOf(id) + '/corrections.json';
  }

  static read(id: string): HistoryData {
    const path = CorrectionHistory.path(id);
    if (!Files.exists(path)) {
      return { sheets: [], records: [] };
    }
    try {
      const data = JSON.parse(Files.readText(path) ?? 'null') as HistoryData;
      if (Array.isArray(data?.sheets) && data.sheets.every(validSheet) &&
        Array.isArray(data.records) && data.records.every(validRecord)) {
        return data;
      }
    } catch (e) {
      // 读取失败时保留原记录，防止新结果覆盖整份历史。
    }
    throw new Error('暂时无法读取批改记录');
  }

  static newSheet(title: string, grade: number, questions: OralQuestion[]): PrintedSheet {
    return {
      code: Files.uuid().slice(0, 8).toUpperCase(), title: title, grade: grade, date: dateKey(), questions: questions
    };
  }

  static saveSheet(id: string, sheet: PrintedSheet): void {
    const data = CorrectionHistory.read(id);
    data.sheets = data.sheets.filter((item: PrintedSheet): boolean => item.code !== sheet.code);
    data.sheets.unshift(sheet);
    data.sheets = data.sheets.slice(0, 30);
    Files.writeTextAtomic(CorrectionHistory.path(id), JSON.stringify(data));
  }

  static save(id: string, record: CorrectionRecord): void {
    const data = CorrectionHistory.read(id);
    data.records = data.records.filter((item: CorrectionRecord): boolean => item.id !== record.id);
    data.records.unshift(record);
    data.records = data.records.slice(0, 20);
    Files.writeTextAtomic(CorrectionHistory.path(id), JSON.stringify(data));
  }

  static clear(id: string): void {
    if (LearnerStore.shared.find(id)) {
      const path = CorrectionHistory.path(id);
      Files.remove(path);
      Files.remove(path + '.tmp');
    }
  }
}
