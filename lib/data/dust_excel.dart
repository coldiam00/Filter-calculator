/// Экспорт/импорт справочника пыли в Excel (.xlsx), issue #122.
///
/// Формат файла: один лист «Пыль», первая строка — русские заголовки
/// [kDustExcelHeaders] (фиксированные, порядок = колонки листа «Пыль»
/// Excel 4.11). Экспорт = эталон формата импорта.
///
/// Числа парсятся с запятой и точкой (русская локаль Excel). Пустая ячейка
/// опционального поля = null, обязательного = ошибка строки. Битые строки
/// не роняют остальные: они попадают в отчёт [DustExcelPreview.errors].
///
/// Метки достоверности в файл НЕ выносятся (решение #122, пункт A2): любая
/// запись, которой коснулся импорт, получает provisional — число приехало из
/// пользовательского файла, называть его паспортным не за что. Так же
/// устроен импорт материалов ([FilterMaterial.customProvenance]).
///
/// Применение — либо целиком, либо никак (#122, пункт A4): файл с ошибками
/// строк НЕ применяется частично, см. [applyDustExcelImport].
library;

import 'dart:convert';

import 'package:excel/excel.dart';

import 'catalog_store.dart';
import 'dust.dart';
import 'material.dart' show Provenance, ProvenanceMark;
import 'xlsx_io.dart';

/// Фиксированные русские заголовки колонок листа «Пыль».
/// Заголовки несут единицы измерения — голых имён полей в файле нет.
const kDustExcelHeaders = [
  'Процесс / пыль',
  'Характер пыли',
  'Норма скорости v_норма, м/мин',
  'Примечание',
];

/// Имя листа в файле экспорта.
const kDustExcelSheet = 'Пыль';

/// Имя листа-подсказки в файле экспорта: правила, диапазоны и одна
/// заполненная строка-пример.
const kDustExcelHelpSheet = 'Как заполнять';

/// Режим применения импорта.
enum DustImportMode {
  /// Совпадающие по имени — обновить, новые — добавить.
  merge,

  /// Заменить весь справочник содержимым файла.
  replace,
}

/// Ошибка одной строки файла импорта.
class DustRowError {
  /// Номер строки в файле (1-based, с учётом строки заголовка).
  final int row;

  /// Причина (текст валидатора / парсера).
  final String reason;

  const DustRowError(this.row, this.reason);

  @override
  String toString() => 'Строка $row: $reason';
}

/// Результат разбора файла: валидные записи + построчные ошибки +
/// предпросмотр последствий для текущего справочника.
class DustExcelPreview {
  /// Валидные записи из файла (готовы к применению).
  final List<DustType> items;

  /// Ошибки строк (номер строки + причина).
  final List<DustRowError> errors;

  /// Непустых строк данных прочитано.
  final int totalRows;

  /// Сколько записей добавится (имён нет в справочнике).
  final int added;

  /// Сколько записей обновится (имена совпали, пользовательские записи).
  final int updated;

  /// Сколько примеров будет вытеснено (имена совпали, записи-примеры).
  final int examplesEjected;

  /// Сколько существующих записей будет удалено в режиме «заменить».
  final int removedOnReplace;

  const DustExcelPreview({
    required this.items,
    required this.errors,
    required this.totalRows,
    required this.added,
    required this.updated,
    required this.examplesEjected,
    required this.removedOnReplace,
  });
}

/// Экспорт всех переданных записей [items] в .xlsx (байты файла).
///
/// Функция экспортирует ровно то, что ей дали: фильтр «без примеров»
/// ставится НА МЕСТЕ ВЫЗОВА, в экране (#116, часть 2 → #122, пункт A7).
List<int> exportDustExcel(List<DustType> items) {
  final excel = Excel.createExcel();
  final sheet = excel[kDustExcelSheet];
  excel.delete('Sheet1');
  excel.setDefaultSheet(kDustExcelSheet);

  sheet.appendRow([for (final h in kDustExcelHeaders) TextCellValue(h)]);
  for (final d in items) {
    sheet.appendRow([
      TextCellValue(d.name),
      TextCellValue(d.character),
      DoubleCellValue(d.vNorm),
      d.note == null ? null : TextCellValue(d.note!),
    ]);
  }
  _appendHelpSheet(excel);
  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('Не удалось собрать файл Excel');
  }
  return bytes;
}

/// Лист «Как заполнять»: правила, жёсткий диапазон нормы и одна
/// заполненная строка-пример. Лист — второй (после «Пыль»), поэтому
/// импорт, читающий лист по ИМЕНИ, его не видит.
///
/// Мягких («типичных») значений у нормы пыли в коде нет — в справку
/// выносится только жёсткий предел [validateDustType] (#122, пункт A3).
void _appendHelpSheet(Excel excel) {
  final sheet = excel[kDustExcelHelpSheet];
  sheet.appendRow([TextCellValue('Как заполнять справочник пыли')]);
  sheet.appendRow([TextCellValue('')]);
  sheet.appendRow([
    TextCellValue('Обязательные колонки: Процесс / пыль, '
        'Норма скорости v_норма, м/мин.')
  ]);
  sheet.appendRow([
    TextCellValue('«Характер пыли» и «Примечание» необязательны: пустая '
        'ячейка характера записывается как «—», пустое примечание — как '
        'пустое.')
  ]);
  sheet.appendRow([
    TextCellValue('Жёсткие диапазоны (вне их — ошибка импорта): '
        'норма скорости 0.2–3.0 м/мин.')
  ]);
  sheet.appendRow([
    TextCellValue('Имя процесса уникально: дубль внутри файла — ошибка '
        'строки, совпадение со справочником — не ошибка (в режиме '
        '«объединить» это обновление).')
  ]);
  sheet.appendRow([
    TextCellValue('Норма применяется только в импульсном режиме; '
        'в статическом лимит задаёт допуск ΔP₀.')
  ]);
  sheet.appendRow([TextCellValue('')]);
  // Заголовки + одна заполненная строка-пример (норма в допустимом
  // диапазоне). Строка лежит на листе-подсказке и в импорт не попадает.
  sheet.appendRow([for (final h in kDustExcelHeaders) TextCellValue(h)]);
  sheet.appendRow([
    TextCellValue('Пример процесса'),
    TextCellValue('Среднедисперсная, сухая'),
    DoubleCellValue(1.0),
    TextCellValue('Пример заполнения'),
  ]);
}

/// Разбор .xlsx и предпросмотр последствий для [catalog].
///
/// Бросает [FormatException], если файл не читается или первая строка
/// не совпадает с [kDustExcelHeaders] (не наш формат).
DustExcelPreview parseDustExcel(
  List<int> bytes,
  CatalogStore<DustType> catalog,
) {
  final excel = decodeXlsx(bytes);
  if (excel.tables.isEmpty) {
    throw const FormatException('В файле нет листов');
  }
  // Лист — по имени «Пыль», а не по индексу: экспорт пишет второй лист
  // «Как заполнять», и порядок листов не контракт.
  final sheet = excel.tables[kDustExcelSheet];
  if (sheet == null) {
    throw const FormatException('В файле нет листа «Пыль»');
  }
  final rows = sheet.rows;
  if (rows.isEmpty) {
    throw const FormatException('Лист пустой — нет строки заголовков');
  }

  final header = rows.first.map((c) => cellText(c)).toList();
  for (var i = 0; i < kDustExcelHeaders.length; i++) {
    final got = i < header.length ? header[i] : '';
    if (got != kDustExcelHeaders[i]) {
      throw FormatException(
          'Не тот формат: колонка ${i + 1} должна быть '
          '«${kDustExcelHeaders[i]}», в файле — «$got»');
    }
  }

  final items = <DustType>[];
  final errors = <DustRowError>[];
  final seenNames = <String>{};
  var totalRows = 0;

  for (var r = 1; r < rows.length; r++) {
    final cells = rows[r];
    String cell(int i) => i < cells.length ? cellText(cells[i]) : '';
    // Полностью пустые строки пропускаем молча (хвост таблицы).
    if (List.generate(kDustExcelHeaders.length, cell).every((s) => s.isEmpty)) {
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
          .replaceAll('\u00A0', '')
          .replaceAll(' ', '')
          .replaceAll(',', '.'));
      if (v == null) rowErrors.add('$label: не число «$raw»');
      return v;
    }

    final name = cell(0).trim();
    final character = cell(1).trim();
    final vNorm = num(2, 'v_норма', required: true);
    final note = cell(3).trim();

    if (rowErrors.isEmpty) {
      final d = DustType(
        name: name,
        // Правило ЗАПИСИ (пусто → «—») — здесь, в точке записи, а не
        // в конструкторе модели (#124).
        character: character.isEmpty ? '—' : character,
        vNorm: vNorm!,
        note: note.isEmpty ? null : note,
        // Метка достоверности в файл не выносится: импорт = пользовательский
        // файл, поэтому provisional — и для новой записи, и для обновлённой.
        provenance: const ProvenanceMark(Provenance.provisional),
      );
      // Дубль внутри самого файла — ошибка; совпадение со справочником —
      // не ошибка (в режиме «объединить» это обновление).
      final issues = validateDustType(d,
          nameTaken: (normalized) => seenNames.contains(normalized));
      if (issues.errors.isEmpty) {
        items.add(d);
        seenNames.add(normalizeDustName(d.name));
      } else {
        rowErrors.addAll(issues.errors);
      }
    }
    for (final reason in rowErrors) {
      errors.add(DustRowError(rowNo, reason));
    }
  }

  var added = 0, updated = 0, examplesEjected = 0;
  for (final d in items) {
    if (catalog.find(d.name) != null) {
      if (catalog.isExample(d.name)) {
        examplesEjected++;
      } else {
        updated++;
      }
    } else {
      added++;
    }
  }
  final importedNames = {for (final d in items) normalizeDustName(d.name)};
  final removedOnReplace = catalog.allItems
      .where((d) => !importedNames.contains(normalizeDustName(d.name)))
      .length;

  return DustExcelPreview(
    items: items,
    errors: errors,
    totalRows: totalRows,
    added: added,
    updated: updated,
    examplesEjected: examplesEjected,
    removedOnReplace: removedOnReplace,
  );
}

/// Применение импорта. Возвращает число удалённых записей
/// (для режима «заменить», иначе 0).
///
/// Файл с ошибками строк не применяется вообще (#122, пункт A4):
/// «либо весь импорт, либо ничего». Иначе справочник оказался бы в
/// состоянии, которого человек не видел в предпросмотре: часть строк
/// применилась, часть нет, и какая из них где — уже не восстановить.
Future<int> applyDustExcelImport(
  CatalogStore<DustType> catalog,
  DustExcelPreview preview,
  DustImportMode mode,
) async {
  if (preview.errors.isNotEmpty) {
    throw ArgumentError('Файл содержит ошибки '
        '(${preview.errors.length} строк) — импорт не применяется '
        'частично: исправьте строки и повторите');
  }
  switch (mode) {
    case DustImportMode.merge:
      for (final d in preview.items) {
        if (catalog.find(d.name) != null) {
          if (catalog.isExample(d.name)) {
            // Variant D: пример вытесняется, создаётся пользовательская
            // запись. Проверка сериализуемости ДО удаления примера — иначе
            // справочник останется наполовину изменённым.
            catalog.checkSerializable(d);
            await catalog.remove(d.name);
            await catalog.add(d);
          } else {
            await catalog.update(d.name, d);
          }
        } else {
          await catalog.add(d);
        }
      }
      return 0;
    case DustImportMode.replace:
      final removed = preview.removedOnReplace;
      // Полная замена справочника — заявление «справочник теперь мой».
      // examples: [] и examplesRemoved: true — ни скрытые записи, ни
      // примеры не возвращаются ни при каком обновлении (#116).
      await catalog.importJson(jsonEncode({
        'baseVersion': catalog.baseVersion,
        'items': [for (final d in preview.items) d.toJson()],
        'hidden': <String>[],
        'examples': <String>[],
        'examplesRemoved': true,
      }));
      return removed;
  }
}
