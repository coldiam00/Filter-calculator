// #96: фотографии изделия в PDF-отчёте.
//
// Фиксирует требования issue #96:
//  1) расчёт с фото → в PDF есть раздел «Фотографии изделия», байты
//     исходных JPEG присутствуют в выходном PDF дословно (пакет кладёт
//     JPEG без перекодирования — вторая потеря качества исключена);
//  2) расчёт без фото → раздела в документе нет вовсе;
//  3) порядок снимков в PDF = порядку списка (тому же, что в ленте
//     на экране: карточка + черновик);
//  4) битый или удалённый файл не роняет генерацию — снимок
//     пропускается, остальной документ строится.
// Текстовая сводка фото не содержит (голдены #63 побайтовые) — раздел
// существует только в PDF, тест полноты из #92 односторонний и его
// это не ломает.
import 'dart:io';
import 'dart:typed_data';

import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'pdf_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const m704 = MaterialSnapshot(
      name: 'М704',
      density: 180,
      t: 0.46,
      perm: 215,
      tMax: 130,
      chemResistant: false,
      hMax: 70);

  const cylBeta = <String, double>{
    'height': 600, 'dOut': 400, 'dIn': 260, 'beta': 7,
    'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 600, 'dpAllowed': 150,
  };

  ReportBuilder reportFor({List<File> photos = const []}) {
    final r = FilterCalculator.calculate(
        kModes[0].buildInputs(cylBeta, driving: 'beta',
            material: m704, workMode: WorkMode.pulse));
    return ReportBuilder(
      mode: kModes[0],
      calcMode: CalcMode.byBeta,
      values: cylBeta,
      result: r,
      material: m704,
      workMode: WorkMode.pulse,
      dpAllowed: cylBeta['dpAllowed'],
      constructionC: 135,
      photos: photos,
    );
  }

  /// JPEG-фикстура [w]×[h] сплошного цвета во временном файле.
  /// Размеры и цвета разные — байты файлов гарантированно различны.
  File jpegFixture(Directory dir, String tag, int w, int h,
      int r, int g, int b) {
    final im = img.Image(width: w, height: h);
    img.fill(im, color: img.ColorRgb8(r, g, b));
    return File('${dir.path}/$tag.jpg')..writeAsBytesSync(img.encodeJpg(im));
  }

  /// Индекс первого вхождения [pattern] в [haystack]; -1 — не найдено.
  int indexOfBytes(Uint8List haystack, List<int> pattern) {
    outer:
    for (var i = 0; i + pattern.length <= haystack.length; i++) {
      for (var j = 0; j < pattern.length; j++) {
        if (haystack[i + j] != pattern[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  test('расчёт с двумя фото: раздел в PDF, байты JPEG — дословно', () async {
    final dir = Directory.systemTemp.createTempSync('ph96_');
    final p1 = jpegFixture(dir, 'a', 320, 200, 200, 40, 40);
    final p2 = jpegFixture(dir, 'b', 200, 320, 40, 200, 40);

    final pdf = await reportFor(photos: [p1, p2]).buildPdf();
    final text = PdfTextExtract.parse(pdf);

    expect(text.all, contains('Фотографии изделия'));
    expect(indexOfBytes(pdf, p1.readAsBytesSync()), greaterThanOrEqualTo(0),
        reason: 'байты первого JPEG должны войти в PDF без перекодирования');
    expect(indexOfBytes(pdf, p2.readAsBytesSync()), greaterThanOrEqualTo(0),
        reason: 'байты второго JPEG должны войти в PDF без перекодирования');
  });

  test('расчёт без фото: раздела «Фотографии изделия» нет вовсе', () async {
    final pdf = await reportFor().buildPdf();
    final text = PdfTextExtract.parse(pdf);
    expect(text.all, isNot(contains('Фотографии изделия')));
  });

  test('порядок снимков в PDF = порядку списка (как в ленте)', () async {
    final dir = Directory.systemTemp.createTempSync('ph96_');
    // Порядок «карточка, затем черновик» передаёт _share; здесь проверяем,
    // что ReportBuilder сохраняет порядок полученного списка.
    final p1 = jpegFixture(dir, 'a', 300, 200, 220, 30, 30);
    final p2 = jpegFixture(dir, 'b', 300, 200, 30, 220, 30);
    final p3 = jpegFixture(dir, 'c', 300, 200, 30, 30, 220);

    final pdf = await reportFor(photos: [p1, p2, p3]).buildPdf();
    final i1 = indexOfBytes(pdf, p1.readAsBytesSync());
    final i2 = indexOfBytes(pdf, p2.readAsBytesSync());
    final i3 = indexOfBytes(pdf, p3.readAsBytesSync());

    expect(i1, greaterThanOrEqualTo(0));
    expect(i2, greaterThan(i1));
    expect(i3, greaterThan(i2));
  });

  test('битый или удалённый файл пропускается, отчёт строится', () async {
    final dir = Directory.systemTemp.createTempSync('ph96_');
    final good = jpegFixture(dir, 'good', 320, 200, 200, 40, 40);
    final missing = File('${dir.path}/no_such_photo.jpg');
    final garbage = File('${dir.path}/garbage.jpg')
      ..writeAsBytesSync(Uint8List.fromList('not a jpeg'.codeUnits));

    final pdf =
        await reportFor(photos: [good, missing, garbage]).buildPdf();
    final text = PdfTextExtract.parse(pdf);

    // Документ построился целиком: валидный снимок на месте, раздел есть.
    expect(text.all, contains('Фотографии изделия'));
    expect(text.all, contains('Контроль высоты гофры'));
    expect(indexOfBytes(pdf, good.readAsBytesSync()), greaterThanOrEqualTo(0));
    expect(indexOfBytes(pdf, garbage.readAsBytesSync()), -1);
  });

  test('все файлы битые → раздел не выводится, отчёт строится', () async {
    final dir = Directory.systemTemp.createTempSync('ph96_');
    final garbage = File('${dir.path}/garbage.jpg')
      ..writeAsBytesSync(Uint8List.fromList('not a jpeg'.codeUnits));

    final pdf = await reportFor(photos: [garbage]).buildPdf();
    final text = PdfTextExtract.parse(pdf);

    expect(text.all, isNot(contains('Фотографии изделия')));
    expect(text.all, contains('Контроль высоты гофры')); // документ цел
  });
}
