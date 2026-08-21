import 'dart:io';

import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// #79: пакетное добавление фото — порядок, прогресс, частичная ошибка.
/// Существующие тесты (size_photos_test.dart, size_photos_isolate_test.dart)
/// не тронуты (З1).
void main() {
  File jpegFixture(Directory dir, String tag, int w, int h) {
    final im = img.Image(width: w, height: h);
    img.fill(im, color: img.ColorRgb8(10, 100, 200));
    return File('${dir.path}/$tag.jpg')..writeAsBytesSync(img.encodeJpg(im));
  }

  test('addAll: пачка добавляется целиком, порядок = порядок выбора, '
      'прогресс N из M', () async {
    final dir = Directory.systemTemp.createTempSync('ph79_');
    final store = SizePhotoStore(dirLoader: () async => dir);
    final a = jpegFixture(dir, 'a', 100, 80);
    final b = jpegFixture(dir, 'b', 120, 90);
    final c = jpegFixture(dir, 'c', 640, 480);

    final progress = <(int, int)>[];
    final report = await store.addAll(
      [a.path, b.path, c.path],
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(report.failed, isEmpty);
    expect(report.added, hasLength(3));
    // Прогресс: (1,3), (2,3), (3,3).
    expect(progress, [(1, 3), (2, 3), (3, 3)]);
    // Порядок имён соответствует порядку источников: контролируем по
    // размерам пережатых файлов (b и c разной ширины/высоты).
    final dims = [
      for (final n in report.added)
        img.decodeImage((await store.fileFor(n)).readAsBytesSync())!
    ];
    expect(dims.map((d) => (d.width, d.height)).toList(),
        [(100, 80), (120, 90), (640, 480)]);
    // Файлы реально на диске.
    for (final n in report.added) {
      expect((await store.fileFor(n)).existsSync(), isTrue);
    }
  });

  test('addAll: битый файл не роняет пачку — сводка «добавлено N, '
      'пропущено K»', () async {
    final dir = Directory.systemTemp.createTempSync('ph79_');
    final store = SizePhotoStore(dirLoader: () async => dir);
    final a = jpegFixture(dir, 'a', 100, 80);
    final bad = File('${dir.path}/bad.jpg')..writeAsStringSync('not a jpeg');
    final c = jpegFixture(dir, 'c', 640, 480);

    final progress = <(int, int)>[];
    final report = await store.addAll(
      [a.path, bad.path, c.path],
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(report.added, hasLength(2)); // a и c добавились
    expect(report.failed.keys, [bad.path]);
    expect(report.failed[bad.path], isA<FormatException>());
    expect(progress, [(1, 3), (2, 3), (3, 3)]); // прогресс дошёл до конца
    // Порядок оставшихся = порядок выбора (a, затем c).
    final dims = [
      for (final n in report.added)
        img.decodeImage((await store.fileFor(n)).readAsBytesSync())!
    ];
    expect(dims.map((d) => (d.width, d.height)).toList(), [(100, 80), (640, 480)]);
  });

  test('addAll: пустой список — пустой отчёт без колбэков', () async {
    final dir = Directory.systemTemp.createTempSync('ph79_');
    final store = SizePhotoStore(dirLoader: () async => dir);
    var callbacks = 0;
    final report =
        await store.addAll([], onProgress: (_, __) => callbacks++);
    expect(report.added, isEmpty);
    expect(report.failed, isEmpty);
    expect(callbacks, 0);
  });
}
