export interface OralQuestion {
  left: string;
  right: string;
  comparison: boolean;
  answer: string;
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

function randomInt(min: number, max: number): number {
  return min + Math.floor(Math.random() * (max - min + 1));
}

function numeric(left: string, answer: number, right: string = ''): OralQuestion {
  return { left: left, right: right, comparison: false, answer: String(answer) };
}

function compare(left: string, a: number, right: string, b: number): OralQuestion {
  const answer = a === b ? '=' : (a < b ? '<' : '>');
  return { left: left, right: right, comparison: true, answer: answer };
}

function seconds(unit: string): number {
  if (unit === '时' || unit === 'h') {
    return 3600;
  }
  return unit === '分' || unit === 'min' ? 60 : 1;
}

function convertTime(value: number, from: string, to: string, extra: number = 0): OralQuestion {
  const left = `${value}${from}` + (extra > 0 ? `${extra}${to}` : '');
  return numeric(left, value * seconds(from) / seconds(to) + extra, to);
}

function compareTime(a: number, from: string, b: number, to: string): OralQuestion {
  return compare(`${a}${from}`, a * seconds(from), `${b}${to}`, b * seconds(to));
}

function timeExamples(): OralQuestion[] {
  return [
    convertTime(2, 'h', 'min', 52),
    compareTime(1, '时', 21, '分'),
    compareTime(66, '分', 2, '时'),
    compareTime(419, 'min', 7, 'h'),
    convertTime(21600, 's', 'h'),
    convertTime(1, 'h', 's'),
    convertTime(53, '分', '秒', 39),
    convertTime(38, '分', '秒', 29),
    compareTime(839, '秒', 13, '分'),
    compareTime(5, '分', 301, '秒')
  ];
}

// 每组轮换复名数、大小比较和双向换算。由整单位反推原题，保证填空只需整数。
function timeConversion(index: number): OralQuestion {
  const units = Math.random() < 0.5 ? ['秒', '分', '时'] : ['s', 'min', 'h'];
  const level = randomInt(1, 2);
  const major = units[level];
  const minor = units[level - 1];
  const value = randomInt(1, level === 2 ? 12 : 59);
  switch (index % 5) {
    case 0:
      return convertTime(value, major, minor, randomInt(1, 59));
    case 1:
    case 3: {
      const other = value * 60 + (Math.random() < 0.2 ? 0 : randomInt(-59, 59));
      return index % 5 === 1 ? compareTime(value, major, other, minor) : compareTime(other, minor, value, major);
    }
    case 2:
      return Math.random() < 0.5 ? convertTime(value * 60, minor, major) : convertTime(value, major, minor);
    default:
      return Math.random() < 0.5 ? convertTime(randomInt(1, 9) * 3600, units[0], units[2]) :
        convertTime(randomInt(1, 2), units[2], units[0]);
  }
}

function timeCalculation(): OralQuestion {
  const hours = Math.random() < 0.5;
  const major = hours ? '时' : '分';
  const minor = hours ? '分' : '秒';
  const whole = randomInt(1, hours ? 12 : 59);
  const inMajor = Math.random() < 0.5;
  const part = inMajor ? randomInt(1, Math.min(whole, 9)) * 60 : randomInt(1, 59);
  const subtract = Math.random() < 0.5;
  const total = whole * 60 + (subtract ? -part : part);
  const left = `${whole}${major} ${subtract ? '-' : '+'} ${part}${minor}`;
  return numeric(left, inMajor ? total / 60 : total, inMajor ? major : minor);
}

function sumOrDifference(a: number, b: number, subtract: boolean): OralQuestion {
  if (subtract) {
    return numeric(`${Math.max(a, b)} - ${Math.min(a, b)}`, Math.abs(a - b));
  }
  return numeric(`${a} + ${b}`, a + b);
}

function withinHundred(subtract: boolean, tens: boolean = false): OralQuestion {
  const a = randomInt(10, 89);
  const b = randomInt(tens ? 1 : 10, subtract ? a : 99 - a);
  const factor = tens ? 10 : 1;
  return sumOrDifference(a * factor, b * factor, subtract);
}

function product(a: number, b: number): OralQuestion {
  return numeric(`${a} × ${b}`, a * b);
}

function division(quotient: number, divisor: number): OralQuestion {
  return numeric(`${quotient * divisor} ÷ ${divisor}`, quotient);
}

function smallSum(limit: number): OralQuestion {
  const total = randomInt(1, limit);
  const part = randomInt(0, total);
  return Math.random() < 0.5 ? sumOrDifference(total, part, true) : sumOrDifference(total - part, part, false);
}

function crossTen(subtract: boolean): OralQuestion {
  const a = randomInt(2, 9);
  const b = randomInt(11 - a, 9);
  return sumOrDifference(subtract ? a + b : a, b, subtract);
}

function decimalComparison(): OralQuestion {
  const a = randomInt(10, 990);
  const b = a + randomInt(-9, 9);
  return compare(String(a / 100), a, String(b / 100), b);
}

function fractionComparison(): OralQuestion {
  const denominator = randomInt(3, 12);
  const a = randomInt(1, denominator - 1);
  const b = randomInt(1, denominator - 1);
  return compare(`${a}/${denominator}`, a, `${b}/${denominator}`, b);
}

function fractionCalculation(divide: boolean): OralQuestion {
  const denominator = randomInt(2, 12);
  const numerator = randomInt(1, denominator - 1);
  const factor = randomInt(2, 12);
  const fraction = `${numerator}/${denominator}`;
  if (divide) {
    return numeric(`${factor * numerator} ÷ (${fraction})`, factor * denominator);
  }
  return numeric(`${fraction} × ${factor * denominator}`, factor * numerator);
}

type OralGenerator = (index: number) => OralQuestion;

const generators: Map<string, OralGenerator> = new Map<string, OralGenerator>();

function topic(id: string, title: string, example: string, generate: OralGenerator): OralTopic {
  generators.set(id, generate);
  return { id: id, title: title, example: example };
}

function unit(title: string, topics: OralTopic[]): OralUnit {
  return { title: title, topics: topics };
}

function book(title: string, units: OralUnit[]): OralBook {
  return { title: title + '人教版', units: units };
}

export const ORAL_BOOKS: OralBook[] = [
  book('一年级(上)', [
    unit('10以内的加法和减法', [
      topic('within-ten', '10以内加减法', '7 - 3 = ( )', (): OralQuestion => smallSum(10))
    ]),
    unit('20以内的进位加法', [
      topic('carry', '进位加法', '8 + 5 = ( )', (): OralQuestion => crossTen(false))
    ])
  ]),
  book('一年级(下)', [
    unit('20以内的退位减法', [
      topic('borrow', '退位减法', '13 - 5 = ( )', (): OralQuestion => crossTen(true))
    ]),
    unit('100以内的加法和减法', [
      topic('add-digit', '两位数加减一位数', '23 + 6 = ( )', (): OralQuestion =>
        sumOrDifference(randomInt(10, 90), randomInt(1, 9), Math.random() < 0.5))
    ])
  ]),
  book('二年级(上)', [
    unit('100以内的加法和减法', [
      topic('within-hundred', '100以内加减法', '54 - 26 = ( )', (): OralQuestion => smallSum(100))
    ]),
    unit('表内乘法', [
      topic('times-table', '乘法口诀', '6 × 8 = ( )', (): OralQuestion => product(randomInt(1, 9), randomInt(1, 9)))
    ])
  ]),
  book('二年级(下)', [
    unit('表内除法', [
      topic('divide-table', '用乘法口诀求商', '42 ÷ 7 = ( )', (): OralQuestion => division(randomInt(1, 9), randomInt(1, 9)))
    ]),
    unit('万以内数的认识', [
      topic('hundreds', '整百数加减法', '800 - 300 = ( )', (): OralQuestion =>
        sumOrDifference(randomInt(1, 49) * 100, randomInt(1, 50) * 100, Math.random() < 0.5))
    ])
  ]),
  book('三年级(上)', [
    unit('时、分、秒', [
      topic('time-convert', '时、分、秒的换算', '360秒 = ( ) 分', timeConversion),
      topic('time-calc', '时、分、秒的计算', '3分 - 60秒 = ( ) 分', timeCalculation),
      topic('time-mix', '单元练习', '6时 = ( ) 分', (i: number): OralQuestion =>
        i % 3 === 0 ? timeCalculation() : timeConversion(i))
    ]),
    unit('万以内的加法和减法（一）', [
      topic('two-digit', '两位数加减两位数', '86 + 12 = ( )', (): OralQuestion => withinHundred(Math.random() < 0.5)),
      topic('tens-add', '几百几十加几百几十', '430 + 20 = ( )', (): OralQuestion => withinHundred(false, true)),
      topic('tens-sub', '几百几十减几百几十', '760 - 340 = ( )', (): OralQuestion => withinHundred(true, true)),
      topic('tens-mix', '单元练习', '230 + 340 = ( )', (i: number): OralQuestion =>
        withinHundred(Math.random() < 0.5, i % 2 === 0))
    ]),
    unit('多位数乘一位数', [
      topic('times-digit', '两位数乘一位数', '23 × 3 = ( )', (): OralQuestion => product(randomInt(10, 99), randomInt(2, 9)))
    ])
  ]),
  book('三年级(下)', [
    unit('除数是一位数的除法', [
      topic('divide-digit', '两位数除以一位数', '84 ÷ 4 = ( )', (): OralQuestion => {
        const divisor = randomInt(2, 9);
        return division(randomInt(5, Math.floor(99 / divisor)), divisor);
      })
    ]),
    unit('两位数乘两位数', [
      topic('times-tens', '两位数乘整十数', '14 × 20 = ( )', (): OralQuestion => product(randomInt(10, 99), randomInt(1, 9) * 10))
    ])
  ]),
  book('四年级(上)', [
    unit('三位数乘两位数', [
      topic('times-hundreds', '整百数乘两位数', '300 × 18 = ( )', (): OralQuestion => product(randomInt(1, 4) * 100, randomInt(10, 24)))
    ]),
    unit('除数是两位数的除法', [
      topic('divide-tens', '除数是整十数', '240 ÷ 60 = ( )', (): OralQuestion => division(randomInt(2, 11), randomInt(1, 9) * 10))
    ])
  ]),
  book('四年级(下)', [
    unit('运算律', [
      topic('add-group', '凑整简算', '25 + 67 + 75 = ( )', (): OralQuestion => {
        const a = randomInt(11, 89);
        const b = randomInt(11, 89);
        return numeric(`${a} + ${b} + ${100 - a}`, 100 + b);
      })
    ]),
    unit('小数的意义和性质', [
      topic('decimal-compare', '小数的大小比较', '2.36 ○ 2.4', decimalComparison)
    ])
  ]),
  book('五年级(上)', [
    unit('小数乘法', [
      topic('decimal-product', '小数乘整数', '2.3 × 20 = ( )', (): OralQuestion => {
        const tenths = randomInt(0, 9) * 10 + randomInt(1, 9);
        const tens = randomInt(1, 9);
        return numeric(`${tenths / 10} × ${tens * 10}`, tenths * tens);
      })
    ]),
    unit('小数除法', [
      topic('decimal-divide', '除数是小数', '4.8 ÷ 0.6 = ( )', (): OralQuestion => {
        const a = randomInt(2, 20);
        const b = randomInt(1, 9);
        return numeric(`${a * b / 10} ÷ ${b / 10}`, a);
      })
    ])
  ]),
  book('五年级(下)', [
    unit('长方体和正方体', [
      topic('volume', '容积单位换算', '3升 = ( ) 毫升', (): OralQuestion => {
        const a = randomInt(1, 99);
        return numeric(`${a / 10}升`, a * 100, '毫升');
      })
    ]),
    unit('分数的意义和性质', [
      topic('fraction-compare', '同分母分数比较大小', '2/5 ○ 3/5', fractionComparison)
    ])
  ]),
  book('六年级(上)', [
    unit('分数乘法', [
      topic('fraction-product', '分数乘整数', '2/3 × 9 = ( )', (): OralQuestion => fractionCalculation(false))
    ]),
    unit('分数除法', [
      topic('fraction-divide', '整数除以分数', '6 ÷ (2/3) = ( )', (): OralQuestion => fractionCalculation(true))
    ])
  ]),
  book('六年级(下)', [
    unit('百分数（二）', [
      topic('discount', '计算折后价', '80元打八折 = ( ) 元', (): OralQuestion => {
        const price = randomInt(2, 99);
        const rate = randomInt(1, 9);
        return numeric(`${price * 10}元打${'一二三四五六七八九'.charAt(rate - 1)}折`, price * rate, '元');
      })
    ]),
    unit('比例', [
      topic('ratio', '求比值', '45∶9 = ( )', (): OralQuestion => {
        const a = randomInt(2, 20);
        const b = randomInt(2, 20);
        return numeric(`${a * b}∶${b}`, a);
      })
    ])
  ])
];

// 首次进入与参考练习一致，默认三年级上册。
export const DEFAULT_ORAL_BOOK: OralBook = ORAL_BOOKS[4];

export function makeOralQuestions(topicId: string, count: number, demo: boolean = false): OralQuestion[] {
  const generate = generators.get(topicId);
  if (generate === undefined || !Number.isFinite(count) || count < 1) {
    return [];
  }
  const size = Math.floor(count);
  const questions: OralQuestion[] = demo && topicId === 'time-convert' ? timeExamples().slice(0, size) : [];
  const seen = new Set<string>(questions.map((q: OralQuestion): string => q.left + '|' + q.right));
  const offset = randomInt(0, 9);
  for (let i = questions.length; i < size; i++) {
    let question = generate(i + offset);
    // 乘法口诀等小题库可选题数少于 100，限制重抽次数。
    for (let retry = 0; retry < 8 && seen.has(question.left + '|' + question.right); retry++) {
      question = generate(i + offset);
    }
    seen.add(question.left + '|' + question.right);
    questions.push(question);
  }
  return questions;
}
