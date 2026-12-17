import { util } from '@kit.ArkTS';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { AppEnv, Files } from './Files';

const MAX_EDGE = 1600;
const MAX_JPEG_BYTES = 2700000 / 4 * 3;

async function cameraPhoto(path: string): Promise<string> {
  // 系统相机需要已存在、可写的文件。指定私有路径，避免照片自动进入相册。
  const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE);
  fs.closeSync(file);
  const result = await cameraPicker.pick(AppEnv.ctx(), [cameraPicker.PickerMediaType.PHOTO], {
    cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK,
    saveUri: fileUri.getUriFromPath(path)
  });
  return result.resultCode === 0 ? result.resultUri : '';
}

async function albumPhoto(): Promise<string> {
  const picker = new photoAccessHelper.PhotoViewPicker();
  const result = await picker.select({
    MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
    maxSelectNumber: 1,
    isEditSupported: true,
    isPhotoTakingSupported: false
  });
  return result.photoUris[0] ?? '';
}

async function applyOrientation(pixel: image.PixelMap, value: string): Promise<void> {
  // EXIF 方向可能返回数字或位置名称。镜像方向 5 和 7 先水平翻转再旋转。
  const names = ['', 'top-left', 'top-right', 'bottom-right', 'bottom-left',
    'left-top', 'right-top', 'right-bottom', 'left-bottom'];
  const direction = Number(value) || names.indexOf(value.trim().toLowerCase());
  if (direction === 2 || direction === 5 || direction === 7) {
    await pixel.flip(true, false);
  } else if (direction === 4) {
    await pixel.flip(false, true);
  }
  if (direction === 3) {
    await pixel.rotate(180);
  } else if (direction === 5 || direction === 8) {
    await pixel.rotate(270);
  } else if (direction === 6 || direction === 7) {
    await pixel.rotate(90);
  }
}

async function encodePhoto(pixel: image.PixelMap): Promise<string> {
  const packer = image.createImagePacker();
  try {
    for (const quality of [88, 74, 58]) {
      const jpeg = await packer.packToData(pixel, { format: 'image/jpeg', quality: quality, needsPackProperties: false });
      if (jpeg.byteLength <= MAX_JPEG_BYTES) {
        return await new util.Base64Helper().encodeToString(new Uint8Array(jpeg));
      }
    }
    throw new Error('图片过大');
  } finally {
    await packer.release();
  }
}

async function resizePhoto(source: image.ImageSource): Promise<string> {
  const size = (await source.getImageInfo()).size;
  const scale = Math.min(1, MAX_EDGE / Math.max(size.width, size.height));
  const orientation = await source.getImageProperty(image.PropertyKey.ORIENTATION).catch((): string => '');
  const pixel = await source.createPixelMap({
    editable: true,
    desiredSize: {
      width: Math.max(1, Math.round(size.width * scale)),
      height: Math.max(1, Math.round(size.height * scale))
    }
  });
  try {
    await applyOrientation(pixel, orientation);
    return await encodePhoto(pixel);
  } finally {
    await pixel.release();
  }
}

/** 仅在本机处理图片。返回 JPEG 的纯 Base64，取消选择时返回空字符串。 */
export async function pickAiImage(fromCamera: boolean): Promise<string> {
  const path = fromCamera ? AppEnv.cacheDir() + '/ai-' + Files.uuid() + '.jpg' : '';
  let uri = '';
  try {
    uri = fromCamera ? await cameraPhoto(path) : await albumPhoto();
    if (!uri) {
      return '';
    }
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    let source: image.ImageSource | undefined = undefined;
    try {
      source = image.createImageSource(file.fd);
      return await resizePhoto(source);
    } finally {
      if (source) {
        await source.release().catch(() => {});
      }
      fs.closeSync(file);
    }
  } catch (error) {
    if (uri) {
      throw new Error('图片处理失败，请裁小图片或换一张重试');
    }
    throw new Error(fromCamera ? '相机打开失败，请重试或从相册选图' : '相册打开失败，请重试');
  } finally {
    if (path) {
      Files.remove(path);
    }
  }
}
