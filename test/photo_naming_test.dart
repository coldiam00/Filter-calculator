import 'dart:io';

import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Имена файлов фото, устойчивые к столкновению (#106, часть 1):
/// у двух устройств имена совпасть не могут — иначе при импорте
/// карточка молча показала бы чужой снимок. Уже сохранённые файлы
/// не переименовываются (миграции имён нет).
void main() {
  late Directory dir;
  late SizePhotoStore photos;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('phn_');
    photos = SizePhotoStore(dirLoader: () async => dir);
  });
  tearDown(() async => dir.delete(recursive: true));

  File jpegFixture(String tag) {
    final im = img.Image(width: 40, height: 30);
    img.fill(im, color: img.ColorRgb8(10, 20, 30));
    return File('${dir.path}/src_$tag.jpg')
      ..writeAsBytesSync(img.encodeJpg(im));
  }

  test('имя несёт случайную часть; два снимка подряд — разные имена',
      () async {
    final a = await photos.add(jpegFixture('a').path);
    final b = await photos.add(jpegFixture('b').path);
    // Формат: ph_<мс>_<длина%100000>_<hex6>.jpg — три части после ph_.
    expect(
        RegExp(r'^ph_\d+_\d+_[0-9a-f]{6}\.jpg$').hasMatch(a), isTrue,
        reason: a);
    expect(a, isNot(b));
  });
}
