import { LengthMetricsUnit } from '@kit.ArkUI';
import { print } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { pdfService } from '@kit.PDFKit';
import { systemShare } from '@kit.ShareKit';
import { dateKey } from '../domain/Dates';
import { OralQuestion } from '../domain/OralMath';
import { AppEnv, Files } from './Files';

const PAGE_W = 1654;
const PAGE_H = 2339;
const ROWS = 18;
const A4_W = 595;
const A4_H = 842;

function exerciseLine(q: OralQuestion): string {
  const blank = q.comparison ? ' ○ ' : (q.inline ? '（　）' : ' =（　）');
  return q.left + blank + q.right;
}

function drawSheet(ctx: OffscreenCanvasRenderingContext2D, title: string, questions: OralQuestion[],
  page: number, pages: number, columns: number): void {
  ctx.fillStyle = '#FFFFFF';
  ctx.fillRect(0, 0, PAGE_W, PAGE_H);
  ctx.textAlign = 'left';
  ctx.fillStyle = '#111111';
  ctx.font = 'bold 52px sans-serif';
  ctx.fillText(title, 92, 126, 800);
  ctx.font = '32px sans-serif';
  ctx.fillText(`口算练习   共 ${questions.length} 题`, 92, 203);
  ctx.fillText('姓名 __________     班级 __________', 950, 120);
  ctx.fillText('用时 __________     得分 __________', 950, 200);
  ctx.fillRect(92, 253, PAGE_W - 184, 2);
  ctx.fillRect(92, PAGE_H - 150, PAGE_W - 184, 2);
  ctx.fillText(`第 ${page + 1} / ${pages} 页`, PAGE_W - 310, PAGE_H - 82);

  const start = page * ROWS * columns;
  const count = Math.min(ROWS * columns, questions.length - start);
  const cell = (PAGE_W - 184) / columns;
  for (let i = 0; i < count; i++) {
    const q = questions[start + i];
    const x = 92 + (i % columns) * cell;
    const y = 360 + Math.floor(i / columns) * 104;
    if (q.hint) {
      ctx.font = '24px sans-serif';
      ctx.fillStyle = '#555555';
      ctx.fillText(q.hint, x, y - 42, cell - 22);
    }
    ctx.font = '37px sans-serif';
    ctx.fillStyle = '#111111';
    ctx.fillText(exerciseLine(q), x, y, cell - 25);
  }
}

// 预览、导出和打印共享这份画布快照，避免再次请求时换题。
export async function renderOralSheet(title: string, questions: OralQuestion[]): Promise<string[]> {
  const root = `${AppEnv.cacheDir()}/oral-print`;
  for (const name of Files.listNames(root)) {
    const path = root + '/' + name;
    try {
      if (Date.now() - fs.statSync(path).mtime * 1000 > 86400000) {
        Files.remove(path);
      }
    } catch (e) {
      // 系统可能已回收缓存文件。
    }
  }
  const dir = root + '/' + Files.uuid();
  const ctx = new OffscreenCanvasRenderingContext2D(PAGE_W, PAGE_H, new RenderingContextSettings(true),
    LengthMetricsUnit.PX);
  const columns = questions.some((q: OralQuestion): boolean => exerciseLine(q).length > 17) ? 3 : 4;
  const pages = Math.ceil(questions.length / (ROWS * columns));
  const files: string[] = [];
  const packer = image.createImagePacker();
  try {
    for (let i = 0; i < pages; i++) {
      drawSheet(ctx, title, questions, i, pages, columns);
      const pixel = ctx.getPixelMap(0, 0, PAGE_W, PAGE_H);
      try {
        const path = `${dir}/${i + 1}.png`;
        Files.writeBytes(path, await packer.packToData(pixel, { format: 'image/png', quality: 100 }));
        files.push(path);
      } finally {
        await pixel.release();
      }
    }
    return files;
  } catch (error) {
    Files.remove(dir);
    throw error as Error;
  } finally {
    await packer.release();
  }
}

export async function printOralSheet(paths: string[]): Promise<void> {
  await print.print(paths.map((path: string): string => fileUri.getUriFromPath(path)), AppEnv.ctx());
}

function createPdf(paths: string[], destination: string): void {
  const doc = new pdfService.PdfDocument();
  try {
    if (!doc.createDocument(A4_W, A4_H)) {
      throw new Error('无法创建练习卷');
    }
    for (let i = paths.length - 1; i >= 0; i--) {
      const page = i === paths.length - 1 ? doc.getPage(0) : doc.insertBlankPage(0, A4_W, A4_H);
      try {
        page.addImageObject(paths[i], 0, 0, A4_W, A4_H);
      } finally {
        page.release();
      }
    }
    if (!doc.saveDocument(destination)) {
      throw new Error('保存 PDF 失败');
    }
  } finally {
    doc.releaseDocument();
  }
}

export async function shareOralSheet(title: string, paths: string[]): Promise<void> {
  const filename = `口算练习-${title.replace(/[\\/:*?"<>|]/g, '-')}-${dateKey()}.pdf`;
  const path = Files.parent(paths[0]) + '/' + filename;
  if (!Files.exists(path)) {
    try {
      createPdf(paths, path);
    } catch (error) {
      Files.remove(path);
      throw error as Error;
    }
  }
  const data = new systemShare.SharedData({
    utd: utd.UniformDataType.PDF,
    uri: fileUri.getUriFromPath(path),
    title: filename
  });
  await new systemShare.ShareController(data).show(AppEnv.ctx(), {
    previewMode: systemShare.SharePreviewMode.DETAIL,
    selectionMode: systemShare.SelectionMode.SINGLE
  });
}
