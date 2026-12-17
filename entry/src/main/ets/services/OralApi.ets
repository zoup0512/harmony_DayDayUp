import { http } from '@kit.NetworkKit';
import { DEBUG } from 'BuildProfile';
import { OralBook, OralQuestion, OralTopic, OralUnit } from '../domain/OralMath';
import { AssetDownloader } from './AssetDownloader';
import { AppEnv, Files } from './Files';

interface OralPaper {
  topic: string;
  questions: OralQuestion[];
}

function apiRoot(): string {
  // 真机联调可通过 hdc rport 将本机服务映射到设备的回环地址。
  const local = DEBUG && Files.exists(AppEnv.cacheDir() + '/oral-local');
  const site = local ? 'http://127.0.0.1:8182' : AssetDownloader.shared.siteBaseURL;
  return site + '/api/oral/v1/';
}

async function requestText(path: string): Promise<string> {
  const client = http.createHttp();
  try {
    const response = await client.request(apiRoot() + path, {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 6000,
      readTimeout: 10000,
      usingCache: false
    });
    if (response.responseCode !== 200 || typeof response.result !== 'string') {
      throw new Error('口算服务暂不可用');
    }
    return response.result;
  } finally {
    client.destroy();
  }
}

function validTopic(topic: OralTopic): boolean {
  return typeof topic?.id === 'string' && /^[A-Za-z0-9_-]{1,80}$/.test(topic.id) &&
    typeof topic.title === 'string' && topic.title.length > 0 && typeof topic.example === 'string';
}

export async function fetchOralBook(index: number): Promise<OralBook> {
  const grade = Math.floor(index % 12 / 2) + 1;
  const term = index % 2 + 1;
  const edition = Math.floor(index / 12);
  const json = await requestText(`book?grade=${grade}&term=${term}&edition=${edition}`);
  const book = JSON.parse(json) as OralBook;
  if (typeof book?.title !== 'string' || !Array.isArray(book.units) ||
    !book.units.every((u: OralUnit): boolean => typeof u?.title === 'string' &&
      Array.isArray(u.topics) && u.topics.length > 0 && u.topics.every(validTopic))) {
    throw new Error('口算目录格式错误');
  }
  return book;
}

function validQuestion(q: OralQuestion): boolean {
  if (typeof q?.left !== 'string' || typeof q.right !== 'string' || typeof q.comparison !== 'boolean' ||
    typeof q.answer !== 'string' || (q.hint !== undefined && typeof q.hint !== 'string')) {
    return false;
  }
  if (q.comparison) {
    return ['<', '=', '>'].includes(q.answer);
  }
  if (q.operator) {
    return q.inline === true && ['+', '-', '×', '÷'].includes(q.answer);
  }
  return /^[0-9]{1,6}$/.test(q.answer);
}

export async function fetchOralQuestions(topic: string, count: number): Promise<OralQuestion[]> {
  const json = await requestText(`questions?topic=${encodeURIComponent(topic)}&count=${count}`);
  const paper = JSON.parse(json) as OralPaper;
  if (paper?.topic !== topic || !Array.isArray(paper.questions) ||
    paper.questions.length !== count || !paper.questions.every(validQuestion)) {
    throw new Error('题单不完整，请重新获取');
  }
  return paper.questions;
}
