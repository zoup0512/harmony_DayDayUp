import { InkPoint } from './OralInk';

function distance(a: InkPoint, b: InkPoint): number {
  return Math.hypot(a.x - b.x, a.y - b.y);
}

// 到有向直线的带符号距离。基线自上而下时，右侧为正。
function signedOffset(a: InkPoint, b: InkPoint, p: InkPoint): number {
  return ((p.x - a.x) * (b.y - a.y) - (p.y - a.y) * (b.x - a.x)) / distance(a, b);
}

function straight(line: InkPoint[]): boolean {
  const start = line[0];
  const end = line[line.length - 1];
  const length = distance(start, end);
  if (length < 4) {
    return false;
  }
  // 限制单点和整体偏移，稀疏采样时允许个别笔迹稍有弯曲。
  let travelled = 0;
  let deviation = 0;
  for (let i = 1; i < line.length; i++) {
    const drift = Math.abs(signedOffset(start, end, line[i])) / length;
    deviation += drift;
    if (drift > 0.21) {
      return false;
    }
    travelled += distance(line[i - 1], line[i]);
  }
  return travelled < length * 1.4 && deviation < Math.max(line.length, 10) * 0.09;
}

function equalsSign(a: InkPoint, b: InkPoint, c: InkPoint, d: InkPoint): boolean {
  const dx = b.x - a.x;
  const otherDx = d.x - c.x;
  const shorter = Math.min(Math.abs(dx), Math.abs(otherDx));
  if (shorter === 0 || Math.max(Math.abs(dx), Math.abs(otherDx)) > 2 * shorter) {
    return false;
  }
  const slope = (b.y - a.y) / dx;
  const otherSlope = (d.y - c.y) / otherDx;
  const overlap = Math.min(Math.max(a.x, b.x), Math.max(c.x, d.x)) -
    Math.max(Math.min(a.x, b.x), Math.min(c.x, d.x));
  const firstGap = signedOffset(a, b, c);
  const secondGap = signedOffset(a, b, d);
  const gap = Math.abs(firstGap + secondGap) / 2;
  return Math.abs(slope) < 0.6 && Math.abs(otherSlope) < 0.6 && Math.abs(slope - otherSlope) < 0.23 &&
    overlap > shorter * 0.48 && firstGap * secondGap > 0 && gap > shorter * 0.08 && gap < shorter * 0.95;
}

/** 单笔取距首尾连线最远的折点，双笔先将距离最近的一对端点拼成折角。 */
export function recognizeSign(lines: InkPoint[][]): string {
  if (lines.length < 1 || lines.length > 2 || lines.some((line: InkPoint[]): boolean => line.length < 2)) {
    return '';
  }
  let line = lines[0];
  if (lines.length === 2) {
    const other = lines[1];
    if (!straight(line) || !straight(other)) {
      return '';
    }
    const a = line[0];
    const b = line[line.length - 1];
    const c = other[0];
    const d = other[other.length - 1];
    if (equalsSign(a, b, c, d)) {
      return '=';
    }
    const nearA = Math.min(distance(a, c), distance(a, d));
    const nearB = Math.min(distance(b, c), distance(b, d));
    if (Math.min(nearA, nearB) > Math.min(distance(a, b), distance(c, d)) * 0.37) {
      return '';
    }
    const joint = nearA < nearB ? a : b;
    const nearC = distance(joint, c) < distance(joint, d);
    const otherJoint = nearC ? c : d;
    const middle: InkPoint = { x: (joint.x + otherJoint.x) / 2, y: (joint.y + otherJoint.y) / 2 };
    line = [nearA < nearB ? b : a, middle, nearC ? d : c];
  }

  const start = line[0];
  const end = line[line.length - 1];
  const height = distance(start, end);
  if (height < 4 || Math.abs(end.x - start.x) > 0.86 * Math.abs(end.y - start.y)) {
    return '';
  }
  let apex = 0;
  let turn = 0;
  for (let i = 1; i < line.length - 1; i++) {
    const side = signedOffset(start, end, line[i]);
    if (Math.abs(side) > Math.abs(turn)) {
      turn = side;
      apex = i;
    }
  }
  // 尖点投影须落在两端之间，排除带起笔的数字 1。
  const tip = line[apex];
  const projection = ((tip.x - start.x) * (end.x - start.x) +
    (tip.y - start.y) * (end.y - start.y)) / (height * height);
  if (Math.abs(turn) < height * 0.29 || Math.abs(turn) > height * 4.0 ||
    projection < -0.15 || projection > 1.15 ||
    !straight(line.slice(0, apex + 1)) || !straight(line.slice(apex))) {
    return '';
  }
  return turn * (end.y - start.y) > 0 ? '>' : '<';
}
