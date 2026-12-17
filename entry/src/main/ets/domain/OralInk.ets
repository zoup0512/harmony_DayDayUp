export interface InkPoint {
  x: number;
  y: number;
}

export class InkBounds {
  left: number = Infinity;
  right: number = -Infinity;
  top: number = Infinity;
  bottom: number = -Infinity;

  constructor(lines: InkPoint[][]) {
    for (const line of lines) {
      for (const p of line) {
        this.left = Math.min(this.left, p.x);
        this.right = Math.max(this.right, p.x);
        this.top = Math.min(this.top, p.y);
        this.bottom = Math.max(this.bottom, p.y);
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

// 笔尖落下或抬起时常伴随短小的误触。按最长笔画定阈值，保留 4、5、7 的短横。
export function answerStrokes(ink: InkPoint[][]): InkPoint[][] {
  const spans = ink.map((line: InkPoint[]): number => {
    const box = new InkBounds([line]);
    return line.length > 1 ? Math.hypot(box.width, box.height) : 0;
  });
  const limit = Math.max(4, Math.min(10, Math.max(...spans) * 0.06));
  return ink.filter((_line: InkPoint[], i: number): boolean => spans[i] >= limit);
}

export interface DigitReading {
  text: string;
  confidence: number;
}

const GRID = 10;
const FEATURES = GRID * GRID + 1;
const HIDDEN = 64;
const CLASSES = 11; // 0–9 和非数字笔迹
const QUANTIZATION = 32;

// 将线段投影到 10×10 的网格。取到附近格点的最大覆盖度，不受快写和慢写的采样密度影响。
function rasterize(strokes: InkPoint[][], box: InkBounds): Float32Array {
  const features = new Float32Array(FEATURES);
  const scaleX = 8 / Math.max(box.width, box.height * 0.46);
  const scaleY = 8 / box.height;
  const center = (box.left + box.right) / 2;
  for (const stroke of strokes) {
    for (let i = 1; i < stroke.length; i++) {
      const a = stroke[i - 1];
      const b = stroke[i];
      const x = 4.5 + (a.x - center) * scaleX;
      const y = 0.5 + (a.y - box.top) * scaleY;
      const dx = (b.x - a.x) * scaleX;
      const dy = (b.y - a.y) * scaleY;
      const steps = Math.max(1, Math.ceil(Math.hypot(dx, dy) * 8));
      for (let step = 0; step <= steps; step++) {
        const u = x + dx * step / steps;
        const v = y + dy * step / steps;
        const col = Math.floor(u);
        const row = Math.floor(v);
        for (let cx = col; cx <= col + 1; cx++) {
          for (let cy = row; cy <= row + 1; cy++) {
            const index = cy * GRID + cx;
            const coverage = (1 - Math.abs(u - cx)) * (1 - Math.abs(v - cy));
            features[index] = Math.max(features[index], coverage);
          }
        }
      }
    }
  }
  features[GRID * GRID] = Math.min(box.width / box.height, 1.5);
  return features;
}

// oral-digits.json 中每层按输出节点存储权重，随后是该层偏置。
function dense(input: Float32Array, weights: number[], offset: number, count: number): Float32Array {
  const result = new Float32Array(count);
  const bias = offset + input.length * count;
  for (let i = 0; i < count; i++) {
    let sum = weights[bias + i];
    for (let j = 0; j < input.length; j++) {
      sum += input[j] * weights[offset++];
    }
    result[i] = sum / QUANTIZATION;
  }
  return result;
}

// 斜写的 0 和 8 常混淆，沿字高中段横切。0 的两侧始终分离，8 在腰部交叉。
function openCenter(line: InkPoint[], box: InkBounds): boolean {
  for (const ratio of [0.4, 0.5, 0.6]) {
    const y = box.top + box.height * ratio;
    let left = Infinity;
    let right = -Infinity;
    for (let i = 1; i < line.length; i++) {
      const a = line[i - 1];
      const b = line[i];
      if ((a.y < y) !== (b.y < y)) {
        const x = a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y);
        left = Math.min(left, x);
        right = Math.max(right, x);
      }
    }
    if (right - left < box.width * 0.4) {
      return false;
    }
  }
  return true;
}

// 瘦长的 6 在网格上可能只剩一竖。检查末尾是否绕回，与下半段形成闭环。
function lowerLoop(line: InkPoint[], box: InkBounds): boolean {
  const end = line[line.length - 1];
  if (box.width < box.height * 0.12 || end.y < box.top + box.height * 0.60 ||
    line[0].y > box.top + box.height * 0.25) {
    return false;
  }
  let area = 0;
  for (let i = line.length - 2; i >= 0; i--) {
    const a = line[i];
    const b = line[i + 1];
    if (a.y < box.top + box.height / 2) {
      break;
    }
    area += (a.x - end.x) * (b.y - end.y) - (b.x - end.x) * (a.y - end.y);
    if (Math.abs(area) > box.width * box.height * 0.14 &&
      Math.hypot(a.x - end.x, a.y - end.y) < box.height * 0.13) {
      return true;
    }
  }
  return false;
}

function classify(strokes: InkPoint[][], weights: number[]): DigitReading {
  const box = new InkBounds(strokes);
  if (box.height < 5 || box.width > 1.65 * box.height) {
    return { text: '', confidence: 0 };
  }
  const pixels = rasterize(strokes, box);
  const hidden = dense(pixels, weights, 0, HIDDEN);
  for (let i = 0; i < hidden.length; i++) {
    hidden[i] = Math.max(0, hidden[i]);
  }
  const scores = dense(hidden, weights, (FEATURES + 1) * HIDDEN, CLASSES);
  let best = 0;
  for (let i = 1; i < scores.length; i++) {
    if (scores[i] > scores[best]) {
      best = i;
    }
  }
  if (best === 10) {
    return { text: '', confidence: 0 };
  }
  if (best === 1 && strokes.length === 1 && lowerLoop(strokes[0], box)) {
    return { text: '6', confidence: 0.92 };
  }
  if ((best === 8 || best === 0) && strokes.length === 1 && Math.abs(scores[0] - scores[8]) < 8 &&
    openCenter(strokes[0], box)) {
    return { text: '0', confidence: 0.98 };
  }
  let total = 0;
  for (const score of scores) {
    total += Math.exp(score - scores[best]);
  }
  return { text: best.toString(), confidence: 1 / total };
}

function sharesColumn(a: InkBounds, b: InkBounds): boolean {
  const overlap = a.right - b.left;
  if (a.width < a.height * 0.2 || b.width < b.height * 0.2) {
    return overlap >= -0.06 * Math.min(a.height, b.height);
  }
  return overlap >= Math.min(a.width, b.width) * 0.25;
}

// 相邻两位的收笔、起笔偶尔交叠。只在中心横向分离且两笔各自能独立成字时分开。
function readGroup(group: InkPoint[][], weights: number[]): DigitReading {
  const together = classify(group, weights);
  if (group.length !== 2 || together.text === '4' || together.text === '9') {
    return together;
  }
  const a = new InkBounds([group[0]]);
  const b = new InkBounds([group[1]]);
  const span = Math.max(a.width, b.width);
  if (a.right - b.left > 0.35 * span || Math.min(a.height, b.height) < Math.max(a.height, b.height) * 0.46) {
    return together;
  }
  const first = classify([group[0]], weights);
  const second = classify([group[1]], weights);
  const confidence = Math.min(first.confidence, second.confidence);
  if (confidence < 0.96) {
    return together;
  }
  return { text: first.text + second.text, confidence: confidence };
}

// 横向独立的笔画各占一位；同列的笔画合并后再识别，允许先写竖再补横。
export function readDigits(strokes: InkPoint[][], weights: number[]): DigitReading {
  if (strokes.length === 0 || weights.length !== (FEATURES + 1) * HIDDEN + (HIDDEN + 1) * CLASSES) {
    return { text: '', confidence: 0 };
  }
  const boxes = strokes.map((line: InkPoint[]): InkBounds => new InkBounds([line]));
  const order = strokes.map((_line: InkPoint[], i: number): number => i);
  order.sort((a: number, b: number): number => boxes[a].left - boxes[b].left);
  const groups: InkPoint[][][] = [];
  let previous: InkBounds | undefined = undefined;
  for (const i of order) {
    const box = boxes[i];
    if (!previous || !sharesColumn(previous, box)) {
      groups.push([]);
    }
    groups[groups.length - 1].push(strokes[i]);
    previous = box;
  }
  let text = '';
  let confidence = 1;
  for (const group of groups) {
    const digit = readGroup(group, weights);
    text += digit.text;
    confidence = Math.min(confidence, digit.confidence);
  }
  return { text: confidence > 0 ? text : '', confidence: confidence };
}
