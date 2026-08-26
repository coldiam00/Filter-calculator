// #99: текстовая сводка при ошибке не скрывает результат.
//
// До правки buildText() при непустых result.errors делал ранний return
// сразу после блока ОШИБКИ:, и блок РЕЗУЛЬТАТ: не печатался — при этом
// PDF (#92) в том же случае печатает и ошибки, и таблицу результата.
// Тесты фиксируют:
//  1) расчёт с ошибкой: в buildText() есть и текст ошибки, и все строки
//     результата (набор подписей совпадает с успешным расчётом того же
//     режима — значения различаются, «—» вместо чисел, состав строк нет);
//  2) текст и PDF на одном и том же расчёте с ошибкой содержат один и
//     тот же набор строк: совпадение проверяется множествами в обе
//     стороны, а не наличием пары проб.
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

  // Недостижимая целевая площадь (как в calculator_test и #92): движок
  // отвечает НЕДОСТИЖИМО, поля результата — null.
  const cylErr = <String, double>{
    'height': 660, 'dOut': 350, 'dIn': 260, 'targetArea': 0.1,
    'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 600, 'dpAllowed': 150,
  };
  // Тот же режим (byArea) с достижимой целью — эталон состава строк
  // результата (как в report_pdf_test).
  const cylOk = <String, double>{
    'height': 600, 'dOut': 400, 'dIn': 260, 'targetArea': 10,
    'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
    'flow': 600, 'dpAllowed': 150,
  };

  ReportBuilder reportFor(Map<String, double> values) {
    final r = FilterCalculator.calculate(kModes[0].buildInputs(values,
        driving: 'targetArea', material: m704, workMode: WorkMode.pulse));
    return ReportBuilder(
      mode: kModes[0],
      calcMode: CalcMode.byArea,
      values: values,
      result: r,
      material: m704,
      workMode: WorkMode.pulse,
      dpAllowed: values['dpAllowed'],
      constructionC: 135,
    );
  }

  /// Подписи строк блока «РЕЗУЛЬТАТ:» текстовой сводки (порядок
  /// сохраняется). Возвращает пустой список, если блока нет — так
  /// регрессия «результат скрыт» ловится самим сравнением.
  List<String> resultLabels(String text) {
    final lines = text.split('\n');
    final start = lines.indexOf('РЕЗУЛЬТАТ:');
    if (start < 0) return const [];
    return [
      for (final line in lines.sublist(start + 1))
        if (line.startsWith('  ')) line.trim().split(': ').first,
    ];
  }

  test('расчёт с ошибкой: в тексте и ошибка, и все строки результата', () {
    final err = reportFor(cylErr);
    final ok = reportFor(cylOk);
    expect(err.result.errors, isNotEmpty); // предпосылка теста

    final text = err.buildText();
    expect(text, contains('ОШИБКИ:'));
    for (final e in err.result.errors) {
      expect(text, contains('  $e'));
    }
    // Блок результата не скрыт: состав и порядок строк — как у успешного
    // расчёта того же режима (все строки _resultRows()).
    expect(resultLabels(text), resultLabels(ok.buildText()),
        reason: 'при ошибке блок РЕЗУЛЬТАТ обязан содержать все строки');
    expect(resultLabels(text), isNotEmpty);
  });

  test('текст и PDF на расчёте с ошибкой содержат один набор строк',
      () async {
    final rep = reportFor(cylErr);
    final text = rep.buildText();
    final pdf = PdfTextExtract.parse(await rep.buildPdf());

    // Вперёд: каждая строка текста (подпись и значение по отдельности,
    // заголовки разделов — по соответствию регистра/словаря, дата
    // volatile) присутствует в извлечённом тексте PDF.
    const heads = {
      'ВХОДНЫЕ ДАННЫЕ:': 'Входные данные',
      'РЕЗУЛЬТАТ:': 'Результат',
      'ОШИБКИ:': 'Ошибки',
    };
    final textParts = <String>{};
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (RegExp(r'^\d{2}\.\d{2}\.\d{4}').hasMatch(line)) continue; // дата
      if (line == 'КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.11') {
        textParts.add('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ');
        continue;
      }
      if (heads.containsKey(line)) {
        textParts.add(heads[line]!);
        continue;
      }
      final i = line.indexOf(': ');
      if (i > 0) {
        textParts.add(line.substring(0, i)); // подпись
        textParts.add(line.substring(i + 2)); // значение
      } else {
        textParts.add(line); // строка ошибки
      }
    }
    final missing = textParts.where((p) => !pdf.all.contains(p)).toList();
    expect(missing, isEmpty, reason: 'в PDF не хватает строк текста');

    // Назад: в PDF каждая подпись результата встречается ровно один
    // раз — ни пропавших, ни задвоенных строк относительно текста;
    // вместе с совпадением состава (resultLabels) это фиксирует
    // равенство множеств строк двух форматов.
    final labels = resultLabels(text);
    for (final l in labels) {
      expect(RegExp(RegExp.escape(l)).allMatches(pdf.all), hasLength(1),
          reason: 'строка «$l» в PDF должна быть ровно одна');
    }
    for (final e in rep.result.errors) {
      expect(pdf.all, contains(e));
      expect(text, contains(e));
    }
  });
}
