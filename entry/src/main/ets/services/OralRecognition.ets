import { LengthMetricsUnit } from '@kit.ArkUI';
import { textRecognition } from '@kit.CoreVisionKit';
import { image } from '@kit.ImageKit';
import { InkBounds, InkPoint, readDigits } from '../domain/OralInk';
import { recognizeSign } from '../domain/OralSign';
import { AppEnv, Files } from './Files';

interface DigitModel {
  weights: number[];
}

let weights: number[] | undefined = undefined;

function modelWeights(): number[] {
  if (weights === undefined) {
    try {
      const bytes = AppEnv.ctx().resourceManager.getRawFileContentSync('oral-digits.json');
      weights = (JSON.parse(Files.decodeUtf8(bytes)) as DigitModel).weights ?? [];
    } catch (error) {
      weights = [];
    }
  }
  return weights;
}

// 只重绘有效答案笔画，隔离草稿、点阵、水印和深色模式的影响。
function renderInk(lines: InkPoint[][], box: InkBounds): image.PixelMap {
  const scale = Math.min(128 / box.height, 720 / Math.max(1, box.width));
  const width = Math.max(128, Math.ceil(box.width * scale) + 64);
  const height = 192;
  const ctx = new OffscreenCanvasRenderingContext2D(width, height, new RenderingContextSettings(true),
    LengthMetricsUnit.PX);
  ctx.fillStyle = '#FFFFFF';
  ctx.fillRect(0, 0, width, height);
  ctx.strokeStyle = '#000000';
  ctx.lineWidth = Math.max(4, Math.min(10, 6 * scale));
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  const dx = (width - scale * box.width) / 2 - scale * box.left;
  const dy = (height - scale * box.height) / 2 - scale * box.top;
  for (const line of lines) {
    ctx.beginPath();
    ctx.moveTo(line[0].x * scale + dx, line[0].y * scale + dy);
    for (let i = 1; i < line.length; i++) {
      ctx.lineTo(line[i].x * scale + dx, line[i].y * scale + dy);
    }
    ctx.stroke();
  }
  const pixels = ctx.getImageData(0, 0, width, height);
  return image.createPixelMapSync(pixels.data.buffer, {
    size: { width: width, height: height },
    srcPixelFormat: image.PixelMapFormat.RGBA_8888,
    pixelFormat: image.PixelMapFormat.RGBA_8888
  });
}

// OCR 全局服务串行使用。即使界面已取消等待，也由发起识别的请求负责释放。
let ocrBusy = false;

async function ocrDigits(lines: InkPoint[][], box: InkBounds): Promise<string> {
  let ready = false;
  let pixelMap: image.PixelMap | undefined = undefined;
  try {
    ready = await textRecognition.init();
    if (!ready) {
      return '';
    }
    pixelMap = renderInk(lines, box);
    const result = await textRecognition.recognizeText({ pixelMap: pixelMap },
      { isDirectionDetectionSupported: false });
    const digits = result.value.normalize('NFKC').replace(/\s/g, '');
    return /^[0-9]{1,5}$/.test(digits) ? digits : '';
  } catch (error) {
    return '';
  } finally {
    if (pixelMap) {
      await pixelMap.release().catch(() => {});
    }
    if (ready) {
      await textRecognition.release().catch(() => {});
    }
  }
}

export async function recognizeAnswer(lines: InkPoint[][], comparison: boolean): Promise<string> {
  if (comparison) {
    return recognizeSign(lines);
  }
  const box = new InkBounds(lines);
  if (box.height < 5) {
    return '';
  }
  const local = readDigits(lines, modelWeights());
  const fallback = local.confidence >= 0.5 ? local.text : '';
  if (local.confidence >= 0.96 || ocrBusy || !canIUse('SystemCapability.AI.OCR.TextRecognition')) {
    return fallback;
  }

  // 冷启动慢或服务不可用时，仍可根据当前笔迹作答。
  let timer = -1;
  const timeout = new Promise<string>((resolve: (text: string) => void) => {
    timer = setTimeout(() => resolve(''), 1400);
  });
  ocrBusy = true;
  const recognition = ocrDigits(lines, box).finally(() => {
    ocrBusy = false;
  });
  const ocr = await Promise.race([recognition, timeout]).catch((): string => '');
  clearTimeout(timer);
  if (ocr.length > 0 && ocr.length >= local.text.length) {
    return ocr;
  }
  return fallback;
}
