import { CorrectionItem, CorrectionResult } from '../services/AiApi';
import { OralQuestion } from './OralMath';

export const QUESTIONS_PER_PAGE = 30;

export interface PrintedSheet {
  code: string;
  title: string;
  grade: number;
  date: string;
  questions: OralQuestion[];
}

export interface NumberedQuestion {
  number: number;
  question: string;
}

export interface SheetEntry {
  value: string;
  uncertain: boolean;
}

export function sheetPage(sheet: PrintedSheet, page: number): NumberedQuestion[] {
  const start = page * QUESTIONS_PER_PAGE;
  return sheet.questions.slice(start, start + QUESTIONS_PER_PAGE).map((q: OralQuestion, i: number): NumberedQuestion => {
    const gap = q.comparison || q.inline ? ' □ ' : ' = □ ';
    const label = (q.hint ? q.hint + ' ' : '') + q.left + gap + q.right;
    return { number: start + i + 1, question: label.trim() };
  });
}

function normalized(value: string): string {
  return value.normalize('NFKC').trim().replace(/[−–]/g, '-').replace(/[xX*]/g, '×').replace(/\//g, '÷');
}

function sameQuestion(expected: string, actual: string): boolean {
  const clean = (text: string): string => normalized(text).replace(/\s/g, '').replace(/\(□?\)|○/g, '□');
  return clean(expected) === clean(actual);
}

// 单页使用全卷题号。识别遗漏、重号、题面冲突均需人工核对，绝不按返回顺序补位。
export function matchSheet(page: NumberedQuestion[], items: CorrectionItem[]): SheetEntry[] {
  return page.map((q: NumberedQuestion): SheetEntry => {
    const hits = items.filter((item: CorrectionItem): boolean => item.number === q.number);
    if (hits.length !== 1) {
      return { value: '', uncertain: true };
    }
    const hit = hits[0];
    const value = hit.studentAnswer.trim();
    const conflict = !sameQuestion(q.question, hit.question);
    const unclear = hit.verdict === 'uncertain' || (hit.verdict === 'blank') !== (value.length === 0);
    return { value: value, uncertain: conflict || unclear };
  });
}

function explanation(q: OralQuestion): string {
  const line = q.left + (q.inline || q.comparison ? ' ' : ' = ') + q.answer + ' ' + q.right;
  if (q.comparison) {
    return '把两边化成相同的单位或形式再比较。' + line;
  }
  if (q.hint) {
    return q.hint + '  ' + line;
  }
  if (q.inline) {
    return '把答案代回算式，检查等号两边是否相等。' + line;
  }
  return '填空后验算：' + line;
}

export function gradeSheet(sheet: PrintedSheet, page: number, answers: SheetEntry[]): CorrectionResult {
  const items = sheetPage(sheet, page).map((entry: NumberedQuestion, index: number): CorrectionItem => {
    const q = sheet.questions[entry.number - 1];
    const input = answers[index];
    const value = normalized(input?.value ?? '');
    const valid = q.comparison ? ['<', '>', '='].includes(value) :
      (q.operator ? ['+', '-', '×', '÷'].includes(value) : /^[0-9]{1,6}$/.test(value));
    let verdict = 'uncertain';
    if (input && !input.uncertain) {
      if (!value) {
        verdict = 'blank';
      } else if (valid) {
        const candidate = q.comparison || q.operator ? value : String(Number(value));
        verdict = candidate === q.answer ? 'correct' : 'wrong';
      }
    }
    return {
      number: entry.number, question: entry.question, studentAnswer: input?.value.trim() ?? '',
      verdict: verdict, answer: q.answer, knowledge: sheet.title, explanation: explanation(q)
    };
  });
  return {
    subject: '数学', summary: sheet.title + ' · ' + sheet.code + ' · 第 ' + (page + 1) + ' 页',
    items: items, tip: '已按本机保存的原卷答案核对。待确认的题目可修改识别内容后重新批改。'
  };
}
