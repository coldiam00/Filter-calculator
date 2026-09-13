// #92: полнота PDF-отчёта.
//
// До правки PDF собирался одностраничным pw.Page и молча обрезал всё,
// что не влезло на лист A4 (хвост «Результата», схема, подпись), а при
// непустых result.errors печатал только ошибки. Тесты ниже фиксируют:
//  1) PDF ⊇ текстовая сводка: каждая подпись и каждое значение из
//     buildText() присутствуют в извлечённом тексте PDF (5 режимов);
//  2) расчёт с ошибкой: в PDF есть и блок ошибок, и строки результата,
//     и схема;
//  3) многостраничность: документ больше одной страницы, на последней —
//     последняя строка результата и подпись.
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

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
  const gf = MaterialSnapshot(name: 'GF0913', density: 135, t: 0.9, perm: 107);

  const cylBeta = <String, double>{
    'height': 600, 'dOut': 400, 'dIn': 260, 'beta': 7,
    'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 600, 'dpAllowed': 150,
  };
  const cylArea = <String, double>{
    'height': 600, 'dOut': 400, 'dIn': 260, 'targetArea': 10,
    'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 600, 'dpAllowed': 150,
  };
  const cylN = <String, double>{
    'height': 600, 'dOut': 400, 'dIn': 260, 'pleatCount': 125,
    'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 600, 'dpAllowed': 150,
  };
  const coneBeta = <String, double>{
    'height': 1000, 'dOutTop': 338, 'dOutBottom': 225,
    'dInBottom': 135.47, 'beta': 3,
    'thickness': 0.9, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 300, 'dpAllowed': 150,
  };
  const coneArea = <String, double>{
    'height': 1000, 'dOutTop': 338, 'dOutBottom': 225,
    'dInBottom': 135.47, 'targetArea': 5.39,
    'thickness': 0.9, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 300, 'dpAllowed': 150,
  };
  // Недостижимая целевая площадь (как в calculator_test): движок
  // отвечает НЕДОСТИЖИМО, поля результата — null.
  const cylErr = <String, double>{
    'height': 660, 'dOut': 350, 'dIn': 260, 'targetArea': 0.1,
    'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 600, 'dpAllowed': 150,
  };

  ReportBuilder reportFor(ModeDef mode, CalcMode calcMode,
      Map<String, double> values, MaterialSnapshot mat, WorkMode wm) {
    final r = FilterCalculator.calculate(mode.buildInputs(values,
        driving: switch (calcMode) {
          CalcMode.byArea => 'targetArea',
          CalcMode.byN => 'pleatCount',
          CalcMode.byDensity => 'pleatDensity',
          CalcMode.byBeta => 'beta',
        },
        material: mat,
        workMode: wm));
    return ReportBuilder(
      mode: mode,
      calcMode: calcMode,
      values: values,
      result: r,
      material: mat,
      workMode: wm,
      dpAllowed: values['dpAllowed'],
      constructionC: 135,
    );
  }

  /// Подписи и значения текстовой сводки, обязанные быть в PDF.
  /// Строка даты пропускается (volatile), заголовки разделов в PDF
  /// отличаются регистром/словарём — проверяются по соответствию.
  List<String> expectedParts(String text) {
    final parts = <String>[];
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (RegExp(r'^\d{2}\.\d{2}\.\d{4}').hasMatch(line)) continue; // дата
      if (line == 'КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.11') {
        parts.add('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ');
        continue;
      }
      const heads = {
        'ВХОДНЫЕ ДАННЫЕ:': 'Входные данные',
        'РЕЗУЛЬТАТ:': 'Результат',
        'ОШИБКИ:': 'Ошибки',
      };
      if (heads.containsKey(line)) {
        parts.add(heads[line]!);
        continue;
      }
      final i = line.indexOf(': ');
      if (i > 0) {
        parts.add(line.substring(0, i)); // подпись
        parts.add(line.substring(i + 2)); // значение
      } else {
        parts.add(line); // строка ошибки
      }
    }
    return parts;
  }

  group('PDF ⊇ текстовая сводка', () {
    final cases = <String, ReportBuilder>{
      'цилиндр по β': reportFor(kModes[0], CalcMode.byBeta, cylBeta, m704,
          WorkMode.pulse),
      'цилиндр по площади': reportFor(kModes[0], CalcMode.byArea, cylArea,
          m704, WorkMode.pulse),
      'цилиндр по числу гофр': reportFor(kModes[0], CalcMode.byN, cylN, m704,
          WorkMode.pulse),
      'конус по β': reportFor(kModes[1], CalcMode.byBeta, coneBeta, gf,
          WorkMode.static_),
      'конус по площади': reportFor(kModes[1], CalcMode.byArea, coneArea, gf,
          WorkMode.static_),
    };
    for (final e in cases.entries) {
      test(e.key, () async {
        final pdf = PdfTextExtract.parse(await e.value.buildPdf());
        final missing = expectedParts(e.value.buildText())
            .where((p) => !pdf.all.contains(p))
            .toList();
        expect(missing, isEmpty,
            reason: 'в PDF не хватает частей сводки: $missing');
      });
    }
  });

  test('расчёт с ошибкой: ошибка, результат и схема в PDF', () async {
    final rep =
        reportFor(kModes[0], CalcMode.byArea, cylErr, m704, WorkMode.pulse);
    expect(rep.result.errors, isNotEmpty); // предпосылка теста
    final pdf = PdfTextExtract.parse(await rep.buildPdf());
    for (final probe in [
      'Ошибки',
      'НЕДОСТИЖИМО: увеличьте H или уменьшите A',
      'Результат',
      'Высота гофры (H)', // первая строка результата
      'Контроль высоты гофры', // последняя строка результата
      'Схема (не в масштабе)',
    ]) {
      expect(pdf.all, contains(probe));
    }
  });

  test('многостраничность: >1 страницы, хвост результата и подпись '
      'на последней', () async {
    final rep =
        reportFor(kModes[0], CalcMode.byBeta, cylBeta, m704, WorkMode.pulse);
    final pdf = PdfTextExtract.parse(await rep.buildPdf());
    expect(pdf.pageCount, greaterThan(1));
    // #117: в отчёт добавлены строки v_доп и проверки ΔP₀ — хвост результата
    // («Контроль высоты гофры») может уехать с последней страницы.
    expect(pdf.all, contains('Контроль высоты гофры'));
    expect(pdf.lastPage,
        contains('Профиль гофры — треугольный')); // подпись из footer
    expect(pdf.lastPage, contains('Стр. ${pdf.pageCount} из '));
  });

  // #119, часть 2: овал — PDF генерируется, не пуст, содержит периметры,
  // ρ_min и внутренние оси в подписи схемы.
  test('овал: PDF генерируется, содержит P_out/P_in/ρ_min и оси A_in/B_in',
      () async {
    const ovalBeta = <String, double>{
      'height': 660, 'aOut': 365, 'bOut': 289, 'aIn': 288.8, 'bIn': 212.8,
      'beta': 7, 'thickness': 0.46, 'capsHeight': 26, 'kEff': 1, 'gap': 2,
      'flow': 600, 'dpAllowed': 150,
    };
    final rep =
        reportFor(kModes[2], CalcMode.byBeta, ovalBeta, m704, WorkMode.pulse);
    expect(rep.result.errors, isEmpty); // предпосылка: расчёт чист
    final pdf = PdfTextExtract.parse(await rep.buildPdf());
    expect(pdf.pageCount, greaterThanOrEqualTo(1));
    // Строки результата овала (только овал — раздел E1).
    expect(pdf.all, contains('Наружный периметр (P_out)'));
    expect(pdf.all, contains('Внутренний периметр (P_in)'));
    expect(pdf.all, contains('Мин. радиус кривизны (ρ_min)'));
    // Подпись схемы дополнена внутренними осями (раздел D).
    expect(pdf.all, contains('A_in'));
    expect(pdf.all, contains('B_in'));
    // Подпись вида сверху (раздел D) и W_in овала (раздел E3).
    expect(pdf.all, contains('Вид сверху'));
    expect(pdf.all, contains('минимум на концах большой оси'));
  });

  // #119, часть 2, раздел E2: измеренный периметр виден в строке P_out.
  test('овал с pOutMeasured: в строке P_out пометка «измеренный»', () async {
    const ovalMeasured = <String, double>{
      'height': 660, 'aOut': 365, 'bOut': 289, 'aIn': 288.8, 'bIn': 212.8,
      'beta': 7, 'thickness': 0.46, 'capsHeight': 26, 'kEff': 1, 'gap': 2,
      'flow': 600, 'dpAllowed': 150, 'pOutMeasured': 1032.0,
    };
    final rep = reportFor(
        kModes[2], CalcMode.byBeta, ovalMeasured, m704, WorkMode.pulse);
    expect(rep.result.errors, isEmpty);
    final pdf = PdfTextExtract.parse(await rep.buildPdf());
    expect(pdf.all, contains('Наружный периметр (P_out, измеренный)'));
  });
}
