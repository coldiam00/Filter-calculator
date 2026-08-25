// #96: EXIF-поворот запекается в пиксели при сохранении фото.
//
// Детерминированная замена проверки «на реальном фото с телефона»
// (снято автором issue 25.08.2026): собираем заведомо неквадратное
// изображение 40×20, проставляем EXIF Orientation = 6 (поворот на 90°)
// средствами package:image и прогоняем через encodeSizePhoto — стороны
// результата обязаны поменяться местами (20×40). Порядок операций
// важен: bakeOrientation ДО copyResize, иначе выбор «ужимать по ширине
// или по высоте» делается по неповёрнутым сторонам.
//
// Нюанс платформы: в image 4.3.0 JpegDecoder УЖЕ запекает поворот при
// декоде (getImageFromJpeg, _jpeg_quantize_io.dart) и снимает флаг —
// поэтому bakeOrientation в encodeSizePhoto для JPEG сегодня no-op,
// но остаётся гарантией порядка для форматов и версий пакета, где флаг
// переживает декод. Тест фиксирует наблюдаемый контракт: EXIF-повёрнутый
// снимок с телефона выходит из encodeSizePhoto правильной стороной вверх.
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('encodeSizePhoto: EXIF Orientation=6 → стороны меняются местами',
      () {
    final im = img.Image(width: 40, height: 20);
    img.fill(im, color: img.ColorRgb8(200, 100, 50));
    im.exif.imageIfd.orientation = 6; // поворот на 90° (телефон, вертикаль)
    final src = img.encodeJpg(im);

    // Предпосылка: поворот реально записан в APP1 закодированного JPEG —
    // TIFF-запись big-endian: тег 0x0112, тип SHORT, count 1, значение 6.
    const tagEntry = [0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x06];
    var found = false;
    for (var i = 0; i + tagEntry.length <= src.length; i++) {
      var eq = true;
      for (var j = 0; j < tagEntry.length; j++) {
        if (src[i + j] != tagEntry[j]) { eq = false; break; }
      }
      if (eq) { found = true; break; }
    }
    expect(found, isTrue,
        reason: 'EXIF Orientation=6 должен быть записан в байты JPEG');

    final out = img.decodeImage(encodeSizePhoto(src))!;
    expect(out.width, 20);
    expect(out.height, 40);
    // Флаг поворота снят — PDF и просмотрщики без EXIF покажут снимок
    // правильной стороной вверх.
    expect(out.exif.imageIfd.hasOrientation, isFalse);
  });
}
