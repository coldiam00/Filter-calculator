// #101: раскладка фотографий в PDF — не более двух снимков на страницу
// на самых частых пропорциях телефона, без растяжения мелких снимков.
//
// До правки photoMaxH считался как (высота листа − поля)/2: из бюджета
// не были вычтены footer (есть на каждой странице), заголовок раздела
// и отступы между снимками, поэтому пара максимальных снимков не
// помещалась никогда (2 × (380.94 + 8) = 777.9 pt против ≈ 752 pt
// полезной высоты) и на 4:3 / 3:4 / 16:9 выходило по снимку на
// страницу. Кроме того, scale = min(maxW/iw, maxH/ih) не имел верхней
// границы — снимок уже полезной ширины листа растягивался и мылся.
// Тесты фиксируют:
//  1) три снимка 1920×1440 (4:3) → раздел укладывается в две страницы,
//     а не три; то же для 1440×1920 (3:4) и 1920×1080 (16:9);
//  2) снимок меньше полезной ширины листа не увеличивается:
//     нарисованная ширина ≤ ширины в пикселях.
// Размеры рисуются из контент-потоков страниц (см. pdf_text.dart,
// imagePlacements) — это фактическая раскладка MultiPage, а не
// пересчёт бюджета в тесте.
import 'dart:io';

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
    final r = FilterCalculator.calculate(kModes[0].buildInputs(cylBeta,
        driving: 'beta', material: m704, workMode: WorkMode.pulse));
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
  File jpegFixture(Directory dir, String tag, int w, int h) {
    final im = img.Image(width: w, height: h);
    img.fill(im, color: img.ColorRgb8(w % 256, h % 256, (w + h) % 256));
    return File('${dir.path}/$tag.jpg')..writeAsBytesSync(img.encodeJpg(im));
  }

  /// Страницы (0-based), на которых нарисованы растровые изображения.
  List<int> photoPages(PdfTextExtract pdf) => [
        for (var i = 0; i < pdf.imagePlacements.length; i++)
          if (pdf.imagePlacements[i].isNotEmpty) i,
      ];

  for (final (label, w, h) in [
    ('4:3', 1920, 1440),
    ('3:4', 1440, 1920),
    ('16:9', 1920, 1080),
  ]) {
    test('три снимка $label ($w×$h): раздел укладывается в две страницы',
        () async {
      final dir = Directory.systemTemp.createTempSync('ph101_');
      final photos = [
        jpegFixture(dir, 'a', w, h),
        jpegFixture(dir, 'b', w, h),
        jpegFixture(dir, 'c', w, h),
      ];

      final pdf = PdfTextExtract.parse(
          await reportFor(photos: photos).buildPdf());
      final pages = photoPages(pdf);

      final total = pdf.imagePlacements.fold<int>(
          0, (acc, p) => acc + p.length);
      expect(total, 3, reason: 'все три снимка должны быть нарисованы');
      expect(pages.length, lessThanOrEqualTo(2),
          reason: 'снимки разъехались по ${pages.length} страницам — '
              'пара максимальных снимков не помещается (#101)');
    });
  }

  test('снимок уже полезной ширины листа не растягивается', () async {
    final dir = Directory.systemTemp.createTempSync('ph101_');
    // 320×240 уже полезной ширины A4 (~516 pt): до правки scale не имел
    // верхней границы и снимок растягивался до ширины листа.
    final small = jpegFixture(dir, 'small', 320, 240);

    final pdf =
        PdfTextExtract.parse(await reportFor(photos: [small]).buildPdf());
    final drawn =
        pdf.imagePlacements.expand((p) => p).toList();

    expect(drawn, hasLength(1));
    expect(drawn.single.$1, lessThanOrEqualTo(320.0),
        reason: 'нарисованная ширина (${drawn.single.$1} pt) превышает '
            'ширину снимка в пикселях — снимок растянут и мылится');
    expect(drawn.single.$1, greaterThan(0));
  });
}
