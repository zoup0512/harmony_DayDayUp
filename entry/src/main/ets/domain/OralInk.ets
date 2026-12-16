// 口算手写：按字的包围盒归一化，按弧长取样，双向比较点集。无需联网或题目答案。
export interface InkPoint {
  x: number;
  y: number;
}

const SAMPLE_COUNT = 32;
const MAX_MATCH_COST = 0.105;
const MAX_STROKES_PER_DIGIT = 3;

function distanceSquared(a: InkPoint, b: InkPoint): number {
  const dx = a.x - b.x;
  const dy = a.y - b.y;
  return dx * dx + dy * dy;
}

class Glyph {
  strokes: InkPoint[][];
  left: number = Infinity;
  right: number = -Infinity;
  top: number = Infinity;
  bottom: number = -Infinity;
  length: number = 0;
  points: InkPoint[] = [];

  constructor(strokes: InkPoint[][]) {
    this.strokes = strokes;
    for (const stroke of strokes) {
      for (const p of stroke) {
        this.left = Math.min(this.left, p.x);
        this.right = Math.max(this.right, p.x);
        this.top = Math.min(this.top, p.y);
        this.bottom = Math.max(this.bottom, p.y);
      }
    }
    if (this.height <= 0 || !Number.isFinite(this.height) || !Number.isFinite(this.width)) {
      return;
    }
    // 横向放大设上限，避免把数字 1 的轻微抖动拉成曲线。
    const scale = 0.7 / Math.max(this.width, this.height * 0.25);
    const paths: InkPoint[][] = [];
    for (const stroke of strokes) {
      const path: InkPoint[] = [];
      for (const p of stroke) {
        const point: InkPoint = { x: (p.x - this.left - this.width / 2) * scale, y: (p.y - this.top) / this.height };
        if (path.length > 0) {
          this.length += Math.sqrt(distanceSquared(path[path.length - 1], point));
        }
        path.push(point);
      }
      paths.push(path);
    }
    this.resample(paths);
  }

  private resample(paths: InkPoint[][]): void {
    // 抬笔的间隙不计入长度，慢写、快写和反向写得到相近的点集。
    const step = this.length / SAMPLE_COUNT;
    let next = step / 2;
    for (const path of paths) {
      for (let i = 1; i < path.length; i++) {
        const a = path[i - 1];
        const b = path[i];
        const span = Math.sqrt(distanceSquared(a, b));
        while (next < span) {
          const t = next / span;
          this.points.push({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
          next += step;
        }
        next -= span;
      }
    }
  }

  get width(): number {
    return this.right - this.left;
  }

  get height(): number {
    return this.bottom - this.top;
  }
}

// 样字用方格上的折线控制点表示，每对数为 (x, y)，可另起一笔。
class Pattern {
  symbol: string;
  glyph: Glyph;

  constructor(symbol: string, first: number[], second: number[] = []) {
    this.symbol = symbol;
    const paths: InkPoint[][] = [];
    for (const line of [first, second]) {
      const path: InkPoint[] = [];
      for (let i = 0; i < line.length; i += 2) {
        path.push({ x: line[i], y: line[i + 1] });
      }
      paths.push(path);
    }
    this.glyph = new Glyph(paths);
  }
}

const DIGITS: Pattern[] = [
  new Pattern('0', [4, 0, 1, 1, 0, 5, 1, 9, 4, 10, 6, 9, 7, 5, 6, 1, 4, 0]),
  new Pattern('0', [6, 0, 3, 1, 1, 4, 0, 8, 1, 10, 4, 9, 6, 6, 7, 2, 6, 0]),
  new Pattern('0', [0, 0, 7, 0, 7, 10, 0, 10, 0, 0]),
  new Pattern('0', [3, 1, 1, 4, 0, 8, 1, 10, 3, 9, 3, 2, 2, 0, 1, 1]),
  new Pattern('1', [0, 0, 0, 10]),
  new Pattern('1', [0, 2, 1, 0, 1, 10]),
  new Pattern('1', [0, 2, 3, 0, 3, 10]),
  new Pattern('1', [0, 2, 3, 0, 3, 10], [0, 10, 6, 10]),
  new Pattern('2', [0, 1, 2, 0, 4, 0, 5, 2, 0, 10, 8, 10]),
  new Pattern('2', [0, 2, 2, 0, 5, 0, 7, 2, 6, 5, 0, 10, 7, 10]),
  new Pattern('2', [0, 0, 5, 0, 6, 1, 5, 4, 1, 10, 8, 9]),
  new Pattern('2', [3, 0, 5, 1, 5, 3, 0, 10, 3, 9, 7, 8]),
  new Pattern('3', [0, 1, 2, 0, 5, 0, 7, 2, 6, 4, 3, 5, 6, 5, 7, 7, 6, 9, 3, 10, 0, 9]),
  new Pattern('3', [0, 0, 6, 0, 6, 2, 2, 5, 6, 5, 7, 7, 5, 9, 0, 10]),
  new Pattern('3', [0, 0, 7, 0, 0, 5, 7, 5, 0, 10]),
  new Pattern('3', [0, 0, 7, 0, 7, 5, 0, 5, 7, 5, 7, 10, 0, 10]),
  new Pattern('4', [5, 10, 5, 0, 0, 7, 7, 7]),
  new Pattern('4', [4, 0, 0, 6, 7, 6], [5, 0, 5, 10]),
  new Pattern('4', [0, 0, 0, 6, 7, 6], [5, 0, 5, 10]),
  new Pattern('5', [7, 0, 1, 0, 0, 5, 3, 4, 6, 5, 7, 7, 6, 9, 3, 10, 0, 9]),
  new Pattern('6', [6, 0, 3, 2, 1, 4, 0, 7, 1, 9, 3, 10, 6, 9, 7, 7, 6, 5, 3, 5, 0, 6]),
  new Pattern('6', [6, 0, 2, 3, 0, 7, 1, 9, 3, 10, 6, 9, 7, 8, 6, 7, 3, 6, 0, 7]),
  new Pattern('7', [0, 0, 7, 0, 2, 10]),
  new Pattern('7', [0, 1, 5, 0, 3, 5, 2, 10]),
  new Pattern('7', [0, 0, 7, 0, 2, 10], [2, 5, 6, 5]),
  new Pattern('8', [3, 0, 1, 1, 1, 3, 7, 7, 6, 9, 3, 10, 0, 9, 0, 7, 6, 3, 6, 1, 3, 0]),
  new Pattern('9', [7, 2, 2, 0, 0, 1, 1, 3, 3, 3, 6, 1, 4, 10]),
  new Pattern('9', [7, 2, 5, 0, 2, 0, 0, 2, 1, 4, 3, 5, 5, 4, 7, 2, 7, 10]),
  new Pattern('9', [6, 2, 4, 0, 1, 0, 0, 2, 1, 4, 3, 5, 6, 2, 5, 7, 2, 10]),
  new Pattern('9', [6, 2, 4, 0, 1, 1, 0, 3, 1, 5, 4, 5, 6, 3, 6, 0, 6, 6, 4, 9, 1, 10]),
  new Pattern('9', [7, 2, 3, 0, 1, 1, 0, 3, 2, 4, 4, 4, 6, 2, 6, 10])
];

const ANGLES: Pattern[] = [
  new Pattern('<', [7, 0, 0, 5, 7, 10]),
  new Pattern('>', [0, 0, 7, 5, 0, 10]),
  new Pattern('<', [7, 0, 0, 3, 7, 10]),
  new Pattern('<', [7, 0, 0, 7, 7, 10]),
  new Pattern('>', [0, 0, 7, 3, 0, 10]),
  new Pattern('>', [0, 0, 7, 7, 0, 10])
];

function rmsGap(source: InkPoint[], target: InkPoint[]): number {
  let total = 0;
  for (const p of source) {
    let nearest = Infinity;
    for (const q of target) {
      nearest = Math.min(nearest, distanceSquared(p, q));
    }
    // 有区域偏离样字超过字高的四分之一，不让其余重合部分掩盖它。
    if (nearest > 0.25 * 0.25) {
      return Infinity;
    }
    total += nearest;
  }
  return Math.sqrt(total / source.length);
}

class Match {
  text: string;
  cost: number;

  constructor(text: string = '', cost: number = Infinity) {
    this.text = text;
    this.cost = cost;
  }
}

function match(glyph: Glyph, patterns: Pattern[]): Match {
  const best = new Match();
  if (glyph.points.length === 0) {
    return best;
  }
  for (const pattern of patterns) {
    const sample = pattern.glyph;
    const gap = (rmsGap(glyph.points, sample.points) + rmsGap(sample.points, glyph.points)) / 2;
    // 形状相似时再看总笔长，降低重复描画、乱划的得分。
    const cost = gap + 0.03 * Math.abs(glyph.length - sample.length);
    if (cost < best.cost && cost < MAX_MATCH_COST) {
      best.text = pattern.symbol;
      best.cost = cost;
    }
  }
  return best;
}

function compareSign(parts: Glyph[]): string {
  if (parts.length === 1) {
    return match(parts[0], ANGLES).text;
  }
  if (parts.length !== 2) {
    return '';
  }
  const a = parts[0];
  const b = parts[1];
  // 等号允许两横略有倾斜，但需横向重叠且上下分开。
  if (a.height < 0.3 * a.width && b.height < 0.3 * b.width) {
    const overlap = Math.min(a.right, b.right) - Math.max(a.left, b.left);
    const gap = Math.abs(a.top + a.bottom - b.top - b.bottom) / 2;
    return overlap >= Math.min(a.width, b.width) / 2 && gap > (a.height + b.height) / 2 ? '=' : '';
  }
  return match(new Glyph([a.strokes[0], b.strokes[0]]), ANGLES).text;
}

function sharesColumn(a: Glyph, b: Glyph): boolean {
  // 4、9 的竖笔有时只挨到前一笔的边缘；两个宽字则允许少量交叠。
  if (a.width < 0.2 * a.height || b.width < 0.2 * b.height) {
    return a.right + 0.06 * Math.min(a.height, b.height) >= b.left;
  }
  return a.right - b.left >= 0.25 * Math.min(a.width, b.width);
}

function matchDigit(glyph: Glyph): Match {
  if (glyph.points.length === 0 || glyph.width > 1.5 * glyph.height) {
    return new Match();
  }
  // 轻微弯曲或倾斜的短直笔，横向归一化后容易与 7 混淆。
  if (glyph.strokes.length === 1 && ((glyph.width < 0.16 * glyph.height && glyph.length < 1.6) ||
    (glyph.width < 0.4 * glyph.height && glyph.length < 1.32))) {
    return new Match('1', 0.015);
  }
  return match(glyph, DIGITS);
}

/** 比较题只识别单个符号。数字题只要有一位无法识别，整次返回空串。 */
export function recognizeInk(strokes: InkPoint[][], comparison: boolean): string {
  const parts: Glyph[] = [];
  for (const stroke of strokes) {
    if (stroke.some((p: InkPoint): boolean => p.x !== stroke[0].x || p.y !== stroke[0].y)) {
      parts.push(new Glyph([stroke]));
    }
  }
  if (comparison) {
    return compareSign(parts);
  }

  // 一位可有多笔（如 4、5），相邻两位也会交叠。保留每个前缀代价最小的完整切分。
  parts.sort((a: Glyph, b: Glyph): number => a.left - b.left);
  const results: Match[] = [new Match('', 0)];
  for (let end = 1; end <= parts.length; end++) {
    const best = new Match();
    const group: InkPoint[][] = [];
    for (let start = end - 1; start >= 0 && start >= end - MAX_STROKES_PER_DIGIT; start--) {
      if (start + 1 < end && !sharesColumn(parts[start], parts[start + 1])) {
        break;
      }
      group.push(parts[start].strokes[0]);
      if (results[start].cost === Infinity) {
        continue;
      }
      const digit = matchDigit(group.length === 1 ? parts[start] : new Glyph(group));
      // 多笔合写的误差按笔数加权，每拆出一位也有少量代价。
      const total = results[start].cost + digit.cost * (group.length + 1) / 2 + 0.025;
      if (total < best.cost) {
        best.cost = total;
        best.text = results[start].text + digit.text;
      }
    }
    results.push(best);
  }
  return results[parts.length].text;
}
