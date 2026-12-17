import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { DEBUG } from 'BuildProfile';
import { AssetDownloader } from './AssetDownloader';
import { AppEnv, Files } from './Files';

export interface AiRequest {
  task: string;
  text: string;
  grade: number;
  imageBase64?: string;
  context?: string;
  language?: string;
  mode?: string;
  genre?: string;
  wordCount?: number;
}

export interface AiAnswer {
  question: string;
  subject: string;
  knowledge: string;
  steps: string[];
  answer: string;
  tip: string;
}

export interface CorrectionItem {
  number: number;
  question: string;
  studentAnswer: string;
  answer: string;
  verdict: string;
  explanation: string;
  knowledge: string;
}

export interface CorrectionResult {
  subject: string;
  summary: string;
  items: CorrectionItem[];
  tip: string;
}

interface Transcription {
  text: string;
}

interface AiFailure {
  error: string;
}

interface AiStatus {
  remaining: number;
}

function accessAlias(): asset.AssetMap {
  const attributes: asset.AssetMap = new Map<asset.Tag, asset.Value>();
  attributes.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto('cstf.ai.family'));
  return attributes;
}

// 设备只保存本家庭的学习服务访问码。与孩子的学习存档分开。
async function saveAccess(code: string): Promise<void> {
  const entry = accessAlias();
  entry.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(code));
  entry.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
  entry.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
  await asset.add(entry);
}

export async function familyAccess(): Promise<string> {
  // 调试机可从应用私有缓存一次性配对，避免把访问码写进安装包。
  if (DEBUG) {
    const path = AppEnv.cacheDir() + '/ai-pair';
    const pairing = Files.readText(path)?.trim();
    if (pairing && /^[A-Za-z0-9_-]{24,128}$/.test(pairing)) {
      await saveAccess(pairing);
      Files.remove(path);
    }
  }
  const query = accessAlias();
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  try {
    const entries = await asset.query(query);
    const secret = entries[0]?.get(asset.Tag.SECRET);
    return secret instanceof Uint8Array ? Files.decodeUtf8(secret) : '';
  } catch (e) {
    if ((e as BusinessError).code === asset.ErrorCode.NOT_FOUND) {
      return '';
    }
    throw new Error('无法读取学习服务访问码，请重新配对');
  }
}

export async function forgetFamilyAccess(): Promise<void> {
  await asset.remove(accessAlias());
}

function friendlyMessage(code: number, body: string): string {
  let reason = '';
  try {
    reason = (JSON.parse(body) as AiFailure).error;
  } catch (e) {
    // 网关超时可能只返回 HTML。
  }
  if (code === 401) return '访问码已失效，请家长在工具页重新配对';
  if (reason === 'invalid_audio' || reason === 'no_speech') return '未能识别清晰语音，请重新录制';
  if (reason === 'speech_too_long') return '朗读内容过长，请选择较短的一段';
  if (code === 413) return '图片过大，请只拍需要解答的部分';
  if (code === 400 || code === 415) return '请检查文字或重新选图';
  if (code === 422) return '请换一个学习问题再试';
  if (reason === 'daily_limit') return '家庭今日使用次数已达上限，明天再试吧';
  if (code === 429) return '现在使用的人有点多，请稍后重试';
  if (code === 504) return '等待回答超时，请重试';
  if (reason === 'provider_account') return 'DeepSeek 账户暂不可用，请家长检查服务端密钥和余额';
  if (reason === 'not_configured') return '学习服务尚未配置，请家长检查服务器设置';
  if (reason === 'invalid_answer') return '回答不完整，请重试';
  return '学习服务暂不可用，请稍后重试';
}

async function currentToken(): Promise<string> {
  const token = await familyAccess();
  if (!token) {
    throw new Error('请先让家长在「工具 → 学习服务」中配对');
  }
  return token;
}

async function send(path: string, token: string, payload?: string | ArrayBuffer): Promise<ArrayBuffer> {
  const client = http.createHttp();
  let response: http.HttpResponse;
  try {
    const local = DEBUG && Files.exists(AppEnv.cacheDir() + '/ai-local');
    const site = local ? 'http://127.0.0.1:8183' : AssetDownloader.shared.siteBaseURL;
    response = await client.request(site + '/api/ai/v1/' + path, {
      method: payload === undefined ? http.RequestMethod.GET : http.RequestMethod.POST,
      header: { 'Content-Type': path === 'asr' ? 'audio/wav' : 'application/json', 'Authorization': 'Bearer ' + token },
      extraData: payload,
      connectTimeout: 8000,
      readTimeout: 65000,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      maxLimit: 13 * 1024 * 1024,
      usingCache: false
    });
  } catch (e) {
    throw new Error('无法连接学习服务，请检查网络后重试');
  } finally {
    client.destroy();
  }
  if (!(response.result instanceof ArrayBuffer)) {
    throw new Error('学习服务返回格式异常');
  }
  if (response.responseCode !== 200) {
    throw new Error(friendlyMessage(response.responseCode, Files.decodeUtf8(new Uint8Array(response.result))));
  }
  return response.result;
}

async function readJson(path: string, token: string, payload?: string | ArrayBuffer): Promise<string> {
  const data = await send(path, token, payload);
  return Files.decodeUtf8(new Uint8Array(data));
}

export async function connectFamilyAccess(code: string): Promise<number> {
  if (!/^[A-Za-z0-9_-]{24,128}$/.test(code) || code.startsWith('sk-')) {
    throw new Error('请填写家庭访问码，DeepSeek 密钥仅在服务器设置');
  }
  const body = await readJson('status', code);
  try {
    const result = JSON.parse(body) as AiStatus;
    if (Number.isInteger(result.remaining) && result.remaining >= 0) {
      await saveAccess(code);
      return result.remaining;
    }
  } catch (e) {
    throw new Error('配对失败，请检查学习服务和本机安全存储');
  }
  throw new Error('学习服务返回异常，请稍后重试');
}

export async function askAi(request: AiRequest): Promise<AiAnswer> {
  const body = await readJson(request.task, await currentToken(), JSON.stringify(request));
  try {
    const result = JSON.parse(body) as AiAnswer;
    if (typeof result?.question === 'string' && typeof result.answer === 'string' &&
      typeof result.knowledge === 'string' && typeof result.subject === 'string' && typeof result.tip === 'string' &&
      Array.isArray(result.steps) && result.steps.every((item: string): boolean => typeof item === 'string')) {
      return result;
    }
  } catch (e) {
    throw new Error('没有收到完整回答，请重试');
  }
  throw new Error('没有收到完整回答，请重试');
}

function validCorrection(item: CorrectionItem): boolean {
  return Number.isInteger(item?.number) && item.number > 0 && item.number <= 100 &&
    ['correct', 'wrong', 'uncertain', 'blank'].includes(item.verdict) &&
    typeof item.question === 'string' && typeof item.studentAnswer === 'string' && typeof item.answer === 'string' &&
    typeof item.explanation === 'string' && typeof item.knowledge === 'string';
}

export async function correctAi(input: AiRequest): Promise<CorrectionResult> {
  const body = await readJson('correct', await currentToken(), JSON.stringify(input));
  try {
    const result = JSON.parse(body) as CorrectionResult;
    if (typeof result?.subject === 'string' && typeof result.summary === 'string' && typeof result.tip === 'string' &&
      Array.isArray(result.items) && result.items.length > 0 && result.items.every(validCorrection)) {
      return result;
    }
  } catch (e) {
    throw new Error('未收到有效的批改结果，请重试');
  }
  throw new Error('未能识别出完整题目，请换一页或补充题目');
}

export async function transcribeAi(wav: ArrayBuffer): Promise<string> {
  const body = await readJson('asr', await currentToken(), wav);
  try {
    const result = JSON.parse(body) as Transcription;
    if (typeof result?.text === 'string' && result.text.trim()) {
      return result.text.trim();
    }
  } catch (e) {
    throw new Error('识别结果异常，请重试');
  }
  throw new Error('没有听清，请再读一次');
}

export async function synthesizeAi(text: string): Promise<ArrayBuffer> {
  const wav = await send('tts', await currentToken(), JSON.stringify({ text: text }));
  if (wav.byteLength <= 44 || new DataView(wav).getUint32(0) !== 0x52494646) {
    throw new Error('暂时无法朗读，请稍后再试');
  }
  return wav;
}
