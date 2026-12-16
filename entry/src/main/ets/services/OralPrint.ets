import { LengthMetricsUnit } from '@kit.ArkUI';
import { print } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { OralQuestion } from '../domain/OralMath';
import { AppEnv, Files } from './Files';

// A4，200 dpi。固定像素尺寸，避免画布随手机屏幕密度成倍放大。
const PAGE_W = 1654;
const PAGE_H = 2339;
const MAX_ROWS = 15;

async function renderPages(dir: string, title: string, questions: OralQuestion[]): Promise<string[]> {
  const ctx = new OffscreenCanvasRenderingContext2D(PAGE_W, PAGE_H, new RenderingContextSettings(true),
    LengthMetricsUnit.PX);
  const columns = questions.length <= MAX_ROWS ? 1 : 2;
  const pages = Math.ceil(questions.length / (MAX_ROWS * columns));
  const rows = Math.ceil(questions.length / (pages * columns));
  const perPage = rows * columns;
  const uris: string[] = [];
  const packer = image.createImagePacker();
  try {
    for (let page = 0; page < pages; page++) {
      ctx.fillStyle = '#FFFFFF';
      ctx.fillRect(0, 0, PAGE_W, PAGE_H);
      ctx.textAlign = 'center';
      ctx.fillStyle = '#111111';
      ctx.font = 'bold 60px sans-serif';
      ctx.fillText(title, PAGE_W / 2, 166, PAGE_W - 240);
      ctx.textAlign = 'left';
      ctx.font = '38px sans-serif';
      ctx.fillText('姓名 ______________      日期 ______________      用时 __________', 120, 288);
      ctx.fillRect(120, 338, PAGE_W - 240, 3);
      ctx.fillText(`第 ${page + 1} / ${pages} 页`, PAGE_W - 340, PAGE_H - 104);

      const start = page * perPage;
      const count = Math.min(perPage, questions.length - start);
      for (let i = 0; i < count; i++) {
        const question = questions[start + i];
        const x = 120 + (i % columns) * 730;
        const y = 454 + Math.floor(i / columns) * (1770 / rows);
        ctx.font = '34px sans-serif';
        ctx.fillStyle = '#666666';
        ctx.fillText(`${start + i + 1}.`, x, y);
        ctx.font = columns === 1 ? '60px sans-serif' : '46px sans-serif';
        ctx.fillStyle = '#111111';
        const blank = question.comparison ? '  ◯  ' : ' = （　　　）';
        ctx.fillText(question.left + blank + question.right, x + 88, y, columns === 1 ? 1320 : 590);
      }

      const pixel = ctx.getPixelMap(0, 0, PAGE_W, PAGE_H);
      try {
        const path = `${dir}/口算练习-${page + 1}.png`;
        Files.writeBytes(path, await packer.packToData(pixel, { format: 'image/png', quality: 100 }));
        uris.push(fileUri.getUriFromPath(path));
      } finally {
        await pixel.release();
      }
    }
  } finally {
    await packer.release();
  }
  return uris;
}

/** 系统预览仍需读取缓存图片，等打印任务结束再清理本次题单。 */
export async function printOralSheet(title: string, questions: OralQuestion[]): Promise<void> {
  if (questions.length === 0) {
    throw new Error('没有可打印的题目');
  }
  // 系统首次弹出打印服务授权时取消，部分设备不会发出任务取消事件。
  const root = `${AppEnv.cacheDir()}/oral-print`;
  for (const name of Files.listNames(root)) {
    const path = root + '/' + name;
    try {
      if (Date.now() - fs.statSync(path).mtime * 1000 > 86400000) {
        Files.remove(path);
      }
    } catch (e) {
      // 旧任务可能刚好完成并移除了缓存。
    }
  }
  const dir = `${root}/${Files.uuid()}`;
  const cleanup = (): void => Files.remove(dir);
  try {
    const uris = await renderPages(dir, title, questions);
    const task = await print.print(uris, AppEnv.ctx());
    task.on('succeed', cleanup);
    task.on('fail', cleanup);
    task.on('cancel', cleanup);
  } catch (error) {
    cleanup();
    throw error as Error;
  }
}
