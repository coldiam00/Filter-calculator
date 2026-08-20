/// Экспорт/импорт справочника материалов в Excel (.xlsx), issue #62.
///
/// Формат файла: один лист «Материалы», первая строка — русские заголовки
/// [kMaterialExcelHeaders] (фиксированные, порядок = колонки B..N листа
/// «Материалы» Excel 4.11). Экспорт = эталон формата импорта.
///
/// Числа парсятся с запятой и точкой (русская локаль Excel). Пустая ячейка
/// опционального поля = null, обязательного = ошибка строки. Битые строки
/// не роняют остальные: они попадают в отчёт [MaterialExcelPreview.errors].
///
/// Импортированные записи получают provenance = пользовательская правка
/// ([FilterMaterial.customProvenance]) — маркеры «изменён» работают как
/// при ручной правке.
library;

import 'dart:convert';

import 'package:excel/excel.dart';

import 'catalog_store.dart';
import 'material.dart';

/// Фиксированные русские заголовки колонок (порядок = Excel 4.11, B..N).
/// Подписи совпадают с подписями полей в UI материалов.
const kMaterialExcelHeaders = [
  'Название',
  'Группа',
  'Плотность полотна, г/м²',
  'Толщина полотна, мм',
  'Воздухопроницаемость при 200 Па, л/(м²·с)',
  'Рабочая температура до, °C',
  'Мин. размер частиц, мкм',
  'Эффективность, %',
  'Класс очистки',
  'Хим. стойкость',
  'Процесс применения',
  'H_max гофры, мм',
  'Примечание',
];

/// Имя листа в файле экспорта.
const kMaterialExcelSheet = 'Материалы';

/// Режим применения импорта.
enum MaterialImportMode {
  /// Совпадающие по имени — обновить, новые — добавить.
  merge,

  /// Заменить весь справочник содержимым файла.
  replace,
}

/// Ошибка одной строки файла импорта.
class MaterialRowError {
  /// Номер строки в файле (1-based, с учётом строки заголовка).
  final int row;

  /// Причина (текст валидатора / парсера).
  final String reason;

  const MaterialRowError(this.row, this.reason);

  @override
  String toString() => 'Строка $row: $reason';
}

/// Результат разбора файла: валидные записи + построчные ошибки +
/// предпросмотр последствий для текущего справочника.
class MaterialExcelPreview {
  /// Валидные записи из файла (готовы к применению).
  final List<FilterMaterial> items;

  /// Ошибки строк (номер строки + причина).
  final List<MaterialRowError> errors;

  /// Непустых строк данных прочитано.
  final int totalRows;

  /// Сколько записей добавится (имён нет в справочнике).
  final int added;

  /// Сколько записей обновится (имена совпали).
  final int updated;

  /// Сколько существующих записей будет удалено в режиме «заменить».
  final int removedOnReplace;

  const MaterialExcelPreview({
    required this.items,
    required this.errors,
    required this.totalRows,
    required this.added,
    required this.updated,
    required this.removedOnReplace,
  });
}

/// Экспорт всех записей [items] в .xlsx (байты файла).
List<int> exportMaterialsExcel(List<FilterMaterial> items) {
  final excel = Excel.createExcel();
  final sheet = excel[kMaterialExcelSheet];
  excel.delete('Sheet1');
  excel.setDefaultSheet(kMaterialExcelSheet);

  sheet.appendRow([for (final h in kMaterialExcelHeaders) TextCellValue(h)]);
  for (final m in items) {
    sheet.appendRow([
      TextCellValue(m.name),
      TextCellValue(m.group),
      DoubleCellValue(m.density),
      DoubleCellValue(m.t),
      DoubleCellValue(m.perm),
      m.tMax == null ? null : DoubleCellValue(m.tMax!),
      TextCellValue(m.minParticle),
      TextCellValue(m.efficiency),
      TextCellValue(m.cleanClass),
      TextCellValue(m.chemResistant == null
          ? '—'
          : (m.chemResistant! ? 'Да' : 'Нет')),
      TextCellValue(m.process),
      m.hMax == null ? null : DoubleCellValue(m.hMax!),
      m.note == null ? null : TextCellValue(m.note!),
    ]);
  }
  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('Не удалось собрать файл Excel');
  }
  return bytes;
}

/// Разбор .xlsx и предпросмотр последствий для [catalog].
///
/// Бросает [FormatException], если файл не читается или первая строка
/// не совпадает с [kMaterialExcelHeaders] (не наш формат).
MaterialExcelPreview parseMaterialsExcel(
  List<int> bytes,
  CatalogStore<FilterMaterial> catalog,
) {
  final Excel excel;
  try {
    excel = Excel.decodeBytes(bytes);
  } catch (e) {
    throw FormatException('Файл не читается как .xlsx: $e');
  }
  if (excel.tables.isEmpty) {
    throw const FormatException('В файле нет листов');
  }
  final sheet = excel.tables.values.first;
  final rows = sheet.rows;
  if (rows.isEmpty) {
    throw const FormatException('Лист пустой — нет строки заголовков');
  }

  final header = rows.first.map((c) => _cellText(c)).toList();
  for (var i = 0; i < kMaterialExcelHeaders.length; i++) {
    final got = i < header.length ? header[i] : '';
    if (got != kMaterialExcelHeaders[i]) {
      throw FormatException(
          'Не тот формат: колонка ${i + 1} должна быть '
          '«${kMaterialExcelHeaders[i]}», в файле — «$got»');
    }
  }

  final items = <FilterMaterial>[];
  final errors = <MaterialRowError>[];
  final seenNames = <String>{};
  var totalRows = 0;

  for (var r = 1; r < rows.length; r++) {
    final cells = rows[r];
    String cell(int i) => i < cells.length ? _cellText(cells[i]) : '';
    // Полностью пустые строки пропускаем молча (хвост таблицы).
    if (List.generate(kMaterialExcelHeaders.length, cell)
        .every((s) => s.isEmpty)) {
      continue;
    }
    totalRows++;
    final rowNo = r + 1; // номер строки в файле (1 = заголовок)

    final rowErrors = <String>[];
    double? num(int i, String label, {required bool required}) {
      final raw = cell(i);
      if (raw.isEmpty) {
        if (required) rowErrors.add('$label: обязательное поле пустое');
        return null;
      }
      // Пробелы и неразрывные пробелы — разделители разрядов Excel.
      final v = double.tryParse(raw
          .replaceAll(' ', '')
          .replaceAll(' ', '')
          .replaceAll(',', '.'));
      if (v == null) rowErrors.add('$label: не число «$raw»');
      return v;
    }

    final name = cell(0).trim();
    final density = num(2, 'Плотность', required: true);
    final t = num(3, 'Толщина', required: true);
    final perm = num(4, 'Проницаемость', required: true);
    final tMax = num(5, 'Рабочая температура', required: false);
    final hMax = num(11, 'H_max', required: false);

    bool? chem;
    final chemRaw = cell(9).trim();
    if (chemRaw.isNotEmpty && chemRaw != '—') {
      final norm = chemRaw.toLowerCase();
      if (norm == 'да') {
        chem = true;
      } else if (norm == 'нет') {
        chem = false;
      } else {
        rowErrors.add('Хим. стойкость: ожидается Да/Нет/—, в файле «$chemRaw»');
      }
    }

    if (rowErrors.isEmpty) {
      // provenance не передаём: импорт = пользовательская правка
      // (customProvenance по умолчанию), маркер «изменён» сработает.
      final m = FilterMaterial(
        name: name,
        group: cell(1).trim().isEmpty ? '—' : cell(1).trim(),
        density: density!,
        t: t!,
        perm: perm!,
        tMax: tMax,
        minParticle: cell(6).trim().isEmpty ? '—' : cell(6).trim(),
        efficiency: cell(7).trim().isEmpty ? '—' : cell(7).trim(),
        cleanClass: cell(8).trim().isEmpty ? '—' : cell(8).trim(),
        chemResistant: chem,
        process: cell(10).trim(),
        hMax: hMax,
        note: cell(12).trim().isEmpty ? null : cell(12).trim(),
      );
      // Дубль внутри самого файла — ошибка; совпадение со справочником —
      // не ошибка (в режиме «объединить» это обновление).
      final issues = validateMaterial(m,
          nameTaken: (normalized) => seenNames.contains(normalized));
      if (issues.isValid) {
        items.add(m);
        seenNames.add(normalizeMaterialName(m.name));
      } else {
        rowErrors.addAll(issues.errors);
      }
    }
    for (final reason in rowErrors) {
      errors.add(MaterialRowError(rowNo, reason));
    }
  }

  var added = 0, updated = 0;
  for (final m in items) {
    if (catalog.find(m.name) != null) {
      updated++;
    } else {
      added++;
    }
  }
  final importedNames = {for (final m in items) normalizeMaterialName(m.name)};
  final removedOnReplace = catalog.allItems
      .where((m) => !importedNames.contains(normalizeMaterialName(m.name)))
      .length;

  return MaterialExcelPreview(
    items: items,
    errors: errors,
    totalRows: totalRows,
    added: added,
    updated: updated,
    removedOnReplace: removedOnReplace,
  );
}

/// Применение импорта. Возвращает число удалённых записей
/// (для режима «заменить», иначе 0).
Future<int> applyMaterialsExcelImport(
  CatalogStore<FilterMaterial> catalog,
  MaterialExcelPreview preview,
  MaterialImportMode mode,
) async {
  switch (mode) {
    case MaterialImportMode.merge:
      for (final m in preview.items) {
        if (catalog.find(m.name) != null) {
          await catalog.update(m.name, m);
        } else {
          await catalog.add(m);
        }
      }
      return 0;
    case MaterialImportMode.replace:
      final removed = preview.removedOnReplace;
      await catalog.importJson(jsonEncode({
        'baseVersion': catalog.baseVersion,
        'items': [for (final m in preview.items) m.toJson()],
        'hidden': <String>[],
      }));
      return removed;
  }
}

/// Текст ячейки: числа — в строку, null — пусто.
String _cellText(Data? cell) {
  final v = cell?.value;
  if (v == null) return '';
  if (v is IntCellValue) return '${v.value}';
  if (v is DoubleCellValue) return '${v.value}';
  if (v is BoolCellValue) return v.value ? 'Да' : 'Нет';
  return v.toString().trim();
}
