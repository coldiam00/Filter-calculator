import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// #77: обработка фото вне главного изолята (ANR-фикс).
/// Существующие тесты SizePhotoStore (size_photos_test.dart) не тронуты (З1).
void main() {
  /// JPEG-фикстура [w]×[h] во временном файле.
  File jpegFixture(Directory dir, int w, int h) {
    final im = img.Image(width: w, height: h);
    img.fill(im, color: img.ColorRgb8(120, 60, 30));
    return File('${dir.path}/src_${w}x$h.jpg')
      ..writeAsBytesSync(img.encodeJpg(im));
  }

  test('add не блокирует цикл событий: обработка в фоновом изоляте',
      () async {
    final dir = Directory.systemTemp.createTempSync('ph77_');
    final store = SizePhotoStore(dirLoader: () async => dir);
    // Тяжёлый кадр 48 Мп — декод на главном изоляте занял бы секунды.
    final src = jpegFixture(dir, 8000, 6000);

    var ticks = 0;
    final timer =
        Timer.periodic(const Duration(milliseconds: 5), (_) => ticks++);
    final name = await store.add(src.path);
    timer.cancel();

    // Если бы декод/ресайз шёл на главном изоляте, таймер за всё время
    // add() не сработал бы ни разу.
    expect(ticks, greaterThan(0),
        reason: 'цикл событий блокировался — обработка не в фоновом изоляте');
    // И результат корректный: длинная сторона ≤ 1920.
    final f = await store.fileFor(name);
    final decoded = img.decodeImage(f.readAsBytesSync())!;
    expect(decoded.width, SizePhotoStore.maxSide);
    expect(decoded.height, 1440); // пропорции сохранены
  });

  test('encodeSizePhoto: сжатие до maxSide и FormatException на мусоре', () {
    final dir = Directory.systemTemp.createTempSync('ph77_');
    final src = jpegFixture(dir, 2500, 1000);
    final jpg = encodeSizePhoto(src.readAsBytesSync());
    final decoded = img.decodeImage(jpg)!;
    expect(decoded.width, SizePhotoStore.maxSide);

    expect(() => encodeSizePhoto(Uint8List.fromList('not a jpeg'.codeUnits)),
        throwsA(isA<FormatException>()));
  });
}
