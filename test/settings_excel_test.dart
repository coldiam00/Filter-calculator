import 'dart:io';

import 'package:excel/excel.dart';
import 'package:filter_calculator/data/settings_excel.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты экспорта/импорта параметров производства в Excel (#122, пункт B1).
///
/// Файл — пары «ключ-значение», лист «Параметры производства». Настройки —
/// settings.json во временном каталоге.
void main() {
  Directory tempDir() =>
      Directory.systemTemp.createTempSync('settings_excel_test_');

  AppSettings makeSettings(Directory dir) => AppSettings(
      fileLoader: () async => File('${dir.path}/settings.json'));

  /// Собрать .xlsx вручную из строк (для тестов парсинга).
  List<int> buildExcel(List<List<CellValue?>> rows, {String? sheetName}) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    final sheet = excel[sheetName ?? kProductionParamsSheet];
    sheet.appendRow([for (final h in kProductionParamsHeaders) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow(r);
    }
    return excel.encode()!;
  }

  List<CellValue?> row(String param, String value,
          {String unit = 'м/мин', String note = ''}) =>
      [
        TextCellValue(param),
        TextCellValue(value),
        TextCellValue(unit),
        note.isEmpty ? null : TextCellValue(note),
      ];

  group('круговой обмен', () {
    test('экспорт → импорт → значение возвращается побитно, включая '
        'умолчание 1.2', () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      expect(s.velocityCeiling, kDefaultVelocityCeiling);
      expect(s.velocityCeiling, 1.2);

      final bytes =
          exportProductionSettingsExcel(velocityCeiling: s.velocityCeiling);
      final preview = parseProductionSettingsExcel(bytes);
      expect(preview.errors, isEmpty);
      expect(preview.skipped, isEmpty);
      expect(preview.velocityCeiling, 1.2); // побитно, а не closeTo

      await applyProductionSettingsExcel(s, preview);
      expect(s.velocityCeiling, 1.2);
      expect(s.velocityCeiling, kDefaultVelocityCeiling);
    });

    test('круговой обмен для значения, отличного от умолчания', () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      await s.setVelocityCeiling(0.75);

      final bytes =
          exportProductionSettingsExcel(velocityCeiling: s.velocityCeiling);
      final s2 = makeSettings(tempDir());
      await s2.load();
      await applyProductionSettingsExcel(s2, parseProductionSettingsExcel(bytes));
      expect(s2.velocityCeiling, 0.75);

      // Для любого значения из диапазона: файл — источник истины.
      for (final v in [0.2, 0.5, 1.0, 1.2, 2.35, 3.0]) {
        final p = parseProductionSettingsExcel(
            exportProductionSettingsExcel(velocityCeiling: v));
        expect(p.velocityCeiling, v, reason: '$v');
      }
    });

    test('содержимое файла: пары «ключ-значение» и заголовки с единицей',
        () {
      final bytes = exportProductionSettingsExcel(velocityCeiling: 1.2);
      final excel = Excel.decodeBytes(bytes);
      expect(excel.tables.keys.toList(), [kProductionParamsSheet]);
      final rows = excel.tables[kProductionParamsSheet]!.rows;
      expect(rows.first.map((c) => c?.value?.toString()).toList(),
          kProductionParamsHeaders);
      expect(rows[1].map((c) => c?.value?.toString()).toList(),
          ['Предельная удельная нагрузка', '1.2', 'м/мин',
           'Верхний предел допустимой скорости']);
    });
  });

  group('неизвестные ключи и ошибки', () {
    test('неизвестный ключ не роняет импорт, а называется пропущенным',
        () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      final bytes = buildExcel([
        row('Предельная удельная нагрузка', '0,9'),
        row('Класс помещения', 'F9'),
        row('Что-то из будущей версии', '1'),
      ]);
      final preview = parseProductionSettingsExcel(bytes);
      expect(preview.errors, isEmpty);
      expect(preview.totalRows, 3);
      expect(preview.velocityCeiling, 0.9);
      expect(preview.skipped, hasLength(2));
      expect(preview.skipped.first.row, 3);
      expect(preview.skipped.first.reason,
          contains('параметр «Класс помещения» не поддерживается этой '
              'версией, пропущен'));
      expect(preview.skipped[1].row, 4);

      // Пропуск не мешает применению: поддерживаемый параметр доезжает.
      await applyProductionSettingsExcel(s, preview);
      expect(s.velocityCeiling, 0.9);
    });

    test('значение вне 0.2–3.0 — ошибка с номером строки и границами',
        () async {
      final bytes = buildExcel([
        row('Предельная удельная нагрузка', '0,1'),
      ]);
      final preview = parseProductionSettingsExcel(bytes);
      expect(preview.hasValues, isFalse);
      expect(preview.errors.single.row, 2);
      expect(preview.errors.single.reason,
          contains('Вне диапазона 0.2–3.0 м/мин'));
    });

    test('NaN и бесконечность отклоняются явно (#104)', () async {
      final preview = parseProductionSettingsExcel(buildExcel([
        row('Предельная удельная нагрузка', 'NaN'),
      ]));
      expect(preview.errors.single.row, 2);
      expect(preview.errors.single.reason,
          contains('нечисловое значение (NaN/бесконечность)'));

      final inf = parseProductionSettingsExcel(buildExcel([
        row('Предельная удельная нагрузка', 'Infinity'),
      ]));
      expect(inf.errors, hasLength(1));
    });

    test('не число, пустое значение и пустое имя параметра — ошибки строк',
        () async {
      final preview = parseProductionSettingsExcel(buildExcel([
        row('Предельная удельная нагрузка', 'много'),
        row('Предельная удельная нагрузка', ''),
        row('', '1,0'),
      ]));
      expect(preview.errors.map((e) => e.row), [2, 3, 4]);
      expect(preview.errors[0].reason, contains('не число «много»'));
      expect(preview.errors[1].reason, contains('значение не указано'));
      expect(preview.errors[2].reason, contains('параметр не указан'));
    });

    test('два значения одного параметра в одном файле — ошибка строки',
        () async {
      final preview = parseProductionSettingsExcel(buildExcel([
        row('Предельная удельная нагрузка', '0,9'),
        row('Предельная удельная нагрузка', '1,1'),
      ]));
      expect(preview.velocityCeiling, 0.9);
      expect(preview.errors.single.row, 3);
      expect(preview.errors.single.reason,
          contains('уже задан в строке 2'));
    });

    test('файл с ошибками не применяется: настройка остаётся прежней',
        () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      await s.setVelocityCeiling(0.8);

      final preview = parseProductionSettingsExcel(buildExcel([
        row('Предельная удельная нагрузка', '1,5'),
        row('Предельная удельная нагрузка', '7'), // вне диапазона
      ]));
      expect(preview.errors, hasLength(1));
      await expectLater(
          applyProductionSettingsExcel(s, preview), throwsArgumentError);
      expect(s.velocityCeiling, 0.8); // ни одна строка не применилась
    });

    test('файл без поддерживаемых параметров: применять нечего', () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      final preview = parseProductionSettingsExcel(buildExcel([
        row('Класс помещения', 'F9'),
      ]));
      expect(preview.hasValues, isFalse);
      expect(preview.errors, isEmpty);
      expect(preview.skipped, hasLength(1));
      await expectLater(
          applyProductionSettingsExcel(s, preview), throwsArgumentError);
      expect(s.velocityCeiling, kDefaultVelocityCeiling);
    });
  });

  group('формат файла', () {
    test('чужой заголовок — FormatException с указанием колонки', () {
      final excel = Excel.createExcel();
      excel.delete('Sheet1');
      excel[kProductionParamsSheet]
          .appendRow([TextCellValue('Параметр'), TextCellValue('Значение')]);
      expect(
          () => parseProductionSettingsExcel(excel.encode()!),
          throwsA(predicate((e) =>
              e is FormatException &&
              e.message.contains('колонка 3') &&
              e.message.contains(kProductionParamsHeaders[2]))));
    });

    test('нет листа «Параметры производства» — FormatException', () {
      final excel = Excel.createExcel();
      excel['Лист1'].appendRow([TextCellValue('что-то')]);
      expect(() => parseProductionSettingsExcel(excel.encode()!),
          throwsA(isA<FormatException>()));
    });

    test('лист ищется по имени, а не по индексу', () {
      final excel = Excel.createExcel();
      excel.delete('Sheet1');
      excel['Как заполнять'].appendRow([TextCellValue('подсказка')]);
      final sheet = excel[kProductionParamsSheet];
      sheet.appendRow([for (final h in kProductionParamsHeaders) TextCellValue(h)]);
      sheet.appendRow(row('Предельная удельная нагрузка', '1,3'));
      final preview = parseProductionSettingsExcel(excel.encode()!);
      expect(preview.errors, isEmpty);
      expect(preview.velocityCeiling, 1.3);
    });

    test('пустые строки в хвосте не считаются данными и ошибками', () {
      final preview = parseProductionSettingsExcel(buildExcel([
        row('Предельная удельная нагрузка', '1,0'),
        [null, null, null, null],
        List<CellValue?>.filled(4, null),
      ]));
      expect(preview.totalRows, 1);
      expect(preview.errors, isEmpty);
    });

    test('битый файл (не xlsx) — понятная FormatException, не краш', () {
      expect(() => parseProductionSettingsExcel([0, 1, 2, 3, 4, 5]),
          throwsA(isA<FormatException>()));
    });
  });
}
