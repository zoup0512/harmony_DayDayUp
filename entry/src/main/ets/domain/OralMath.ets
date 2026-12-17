export interface OralQuestion {
  left: string;
  right: string;
  comparison: boolean;
  answer: string;
  inline?: boolean; // 算式内部留空时，左右两段已包含等号或不等号。
  operator?: boolean;
  hint?: string;
}

export interface OralTopic {
  id: string;
  title: string;
  example: string;
}

export interface OralUnit {
  title: string;
  topics: OralTopic[];
}

export interface OralBook {
  title: string;
  units: OralUnit[];
}

export const ORAL_GRADES: string[] = ['一年级', '二年级', '三年级', '四年级', '五年级', '六年级'];
export const ORAL_TERMS: string[] = ['上学期', '下学期'];
export const ORAL_EDITIONS: string[] = [
  '人教版', '人教版(新)', '北师大版', '苏教版', '西师版', '沪教版', '冀教版', '北京版', '青岛六三', '青岛五四'
];

// 每版 12 册，依次排列一上、一下、二上……保留首版默认的三年级上册。
export const DEFAULT_ORAL_BOOK = 4;

export function oralBookTitle(book: number): string {
  return ORAL_GRADES[Math.floor(book % 12 / 2)] + '(' + ORAL_TERMS[book % 2].charAt(0) + ')' +
    ORAL_EDITIONS[Math.floor(book / 12)];
}

// 旧答题卡只存了 topicId，离线查看时仍需显示原来的教材和标题。
interface LegacyTopic {
  id: string;
  book: number;
  title: string;
}

const legacyTopics: LegacyTopic[] = [
  { id: 'within-ten', book: 0, title: '10以内加减法' },
  { id: 'carry', book: 0, title: '进位加法' },
  { id: 'borrow', book: 1, title: '退位减法' },
  { id: 'add-digit', book: 1, title: '两位数加减一位数' },
  { id: 'within-hundred', book: 2, title: '100以内加减法' },
  { id: 'times-table', book: 2, title: '乘法口诀' },
  { id: 'divide-table', book: 3, title: '用乘法口诀求商' },
  { id: 'hundreds', book: 3, title: '整百数加减法' },
  { id: 'time-convert', book: 4, title: '时、分、秒的换算' },
  { id: 'time-calc', book: 4, title: '时、分、秒的计算' },
  { id: 'time-mix', book: 4, title: '时、分、秒 · 单元练习' },
  { id: 'two-digit', book: 4, title: '两位数加减两位数' },
  { id: 'tens-add', book: 4, title: '几百几十加几百几十' },
  { id: 'tens-sub', book: 4, title: '几百几十减几百几十' },
  { id: 'tens-mix', book: 4, title: '万以内的加法和减法（一） · 单元练习' },
  { id: 'times-digit', book: 4, title: '两位数乘一位数' },
  { id: 'divide-digit', book: 5, title: '两位数除以一位数' },
  { id: 'times-tens', book: 5, title: '两位数乘整十数' },
  { id: 'times-hundreds', book: 6, title: '整百数乘两位数' },
  { id: 'divide-tens', book: 6, title: '除数是整十数' },
  { id: 'add-group', book: 7, title: '凑整简算' },
  { id: 'decimal-compare', book: 7, title: '小数的大小比较' },
  { id: 'decimal-product', book: 8, title: '小数乘整数' },
  { id: 'decimal-divide', book: 8, title: '除数是小数' },
  { id: 'volume', book: 9, title: '容积单位换算' },
  { id: 'fraction-compare', book: 9, title: '同分母分数比较大小' },
  { id: 'fraction-product', book: 10, title: '分数乘整数' },
  { id: 'fraction-divide', book: 10, title: '整数除以分数' },
  { id: 'discount', book: 11, title: '计算折后价' },
  { id: 'ratio', book: 11, title: '求比值' }
];

export function oralBookIndex(topicId: string): number {
  return legacyTopics.find((topic: LegacyTopic) => topic.id === topicId)?.book ?? DEFAULT_ORAL_BOOK;
}

export function oralTopicTitle(topicId: string): string {
  return legacyTopics.find((topic: LegacyTopic) => topic.id === topicId)?.title ?? '口算练习';
}
