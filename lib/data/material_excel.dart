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

import 'package:archive/archive.dart';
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

/// Имя листа-подсказки в файле экспорта (#116, часть 2): правила
/// заполнения, диапазоны и одна строка-пример.
const kMaterialExcelHelpSheet = 'Как заполнять';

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

  /// Сколько записей обновится (имена совпали, пользовательские записи).
  final int updated;

  /// Сколько примеров будет вытеснено (имена совпали, записи-примеры).
  final int examplesEjected;

  /// Сколько существующих записей будет удалено в режиме «заменить».
  final int removedOnReplace;

  const MaterialExcelPreview({
    required this.items,
    required this.errors,
    required this.totalRows,
    required this.added,
    required this.updated,
    required this.examplesEjected,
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
  _appendHelpSheet(excel);
  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('Не удалось собрать файл Excel');
  }
  return bytes;
}

/// Лист «Как заполнять» (#116, часть 2): правила, диапазоны и одна
/// заполненная строка-пример. Лист — второй (после «Материалы»), поэтому
/// импорт, читающий первый лист, его не видит.
void _appendHelpSheet(Excel excel) {
  final sheet = excel[kMaterialExcelHelpSheet];
  sheet.appendRow([TextCellValue('Как заполнять справочник материалов')]);
  sheet.appendRow([TextCellValue('')]);
  sheet.appendRow([
    TextCellValue(
        'Обязательные колонки: Название, Плотность, Толщина, Проницаемость.')
  ]);
  sheet.appendRow([
    TextCellValue('«Хим. стойкость» принимает только: Да / Нет / —.')
  ]);
  sheet.appendRow([
    TextCellValue('Жёсткие диапазоны (вне их — ошибка импорта): '
        'плотность 0–2000, толщина 0–5, проницаемость 0–2000, '
        'температура 0–400, H_max 0–500.')
  ]);
  sheet.appendRow([
    TextCellValue('Типичные значения (вне их — только предупреждение): '
        'плотность 100–400, толщина 0,3–1,5, проницаемость 50–500, '
        'H_max 20–80.')
  ]);
  sheet.appendRow([TextCellValue('')]);
  // Заголовки + одна заполненная строка-пример (все значения — в
  // допустимых диапазонах).
  sheet.appendRow([for (final h in kMaterialExcelHeaders) TextCellValue(h)]);
  sheet.appendRow([
    TextCellValue('Пример полотна'),
    TextCellValue('Синтетика'),
    DoubleCellValue(200),
    DoubleCellValue(0.5),
    DoubleCellValue(150),
    DoubleCellValue(130),
    TextCellValue('—'),
    TextCellValue('—'),
    TextCellValue('—'),
    TextCellValue('Да'),
    TextCellValue('Окраска'),
    DoubleCellValue(50),
    null,
  ]);
}

/// Разбор .xlsx и предпросмотр последствий для [catalog].
///
/// Бросает [FormatException], если файл не читается или первая строка
/// не совпадает с [kMaterialExcelHeaders] (не наш формат).
MaterialExcelPreview parseMaterialsExcel(
  List<int> bytes,
  CatalogStore<FilterMaterial> catalog,
) {
  final excel = _decodeXlsx(bytes);
  if (excel.tables.isEmpty) {
    throw const FormatException('В файле нет листов');
  }
  // Лист — по имени «Материалы», а не по индексу (#116, часть 2): экспорт
  // теперь пишет второй лист «Как заполнять», и порядок листов не контракт.
  final sheet = excel.tables[kMaterialExcelSheet];
  if (sheet == null) {
    throw const FormatException('В файле нет листа «Материалы»');
  }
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

  var added = 0, updated = 0, examplesEjected = 0;
  for (final m in items) {
    if (catalog.find(m.name) != null) {
      if (catalog.isExample(m.name)) {
        examplesEjected++;
      } else {
        updated++;
      }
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
    examplesEjected: examplesEjected,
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
          if (catalog.isExample(m.name)) {
            // Variant D: пример вытесняется, создаётся пользовательская запись.
            // Проверка сериализуемости ДО удаления примера — иначе
            // справочник останется наполовину изменённым.
            catalog.checkSerializable(m);
            await catalog.remove(m.name);
            await catalog.add(m);
          } else {
            await catalog.update(m.name, m);
          }
        } else {
          await catalog.add(m);
        }
      }
      return 0;
    case MaterialImportMode.replace:
      final removed = preview.removedOnReplace;
      // Полная замена справочника — заявление «справочник теперь мой».
      // examples: [] и examplesRemoved: true — примеры не возвращаются
      // ни при каком обновлении (#116, ревью #125).
      await catalog.importJson(jsonEncode({
        'baseVersion': catalog.baseVersion,
        'items': [for (final m in preview.items) m.toJson()],
        'hidden': <String>[],
        'examples': <String>[],
        'examplesRemoved': true,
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

/// Декодирование .xlsx с запасным проходом для сторонних писателей
/// (#65): если пакет excel падает, нормализуем архив в памяти
/// ([normalizeXlsx]) и пробуем ещё раз. Исходный файл не изменяется;
/// если не помогло — понятная [FormatException], без краша.
Excel _decodeXlsx(List<int> bytes) {
  try {
    return Excel.decodeBytes(bytes);
  } catch (_) {
    try {
      return Excel.decodeBytes(normalizeXlsx(bytes));
    } catch (e) {
      throw FormatException('Файл не читается как .xlsx: $e');
    }
  }
}

/// Нормализация .xlsx в памяти перед декодированием (issue #65).
///
/// Пакет excel 4.x падает на двух стандартных вариантах разметки,
/// которые пишут сторонние инструменты (openpyxl и др.):
///
/// 1. Абсолютные `Target="/xl/…"` в файлах rels — пакет строит путь как
///    `'xl/$target'` и получает `xl//xl/…`. Переписываем на относительные
///    относительно каталога, которому принадлежит rels-файл.
/// 2. Пустые inline-строки `<c t="inlineStr"></c>` (без дочернего `<t>`) —
///    пакет делает `findAllElements('t').first` на пустом. Убираем атрибут
///    `t="inlineStr"` у ячеек без содержимого — пустая ячейка валидна.
///
/// Если правок не потребовалось — возвращаются исходные байты.
/// Исходный файл пользователя не изменяется (работаем с копией в памяти).
List<int> normalizeXlsx(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  // archive 3.x: content у ArchiveFile только для чтения — собираем
  // новый архив, подменяя изменённые файлы.
  final out = Archive();
  var changed = false;
  for (final file in archive.files) {
    if (!file.isFile) {
      out.addFile(file);
      continue;
    }
    final name = file.name;
    String? fixed;
    if (name.endsWith('.rels')) {
      // Базовый каталог rels: "xl/_rels/workbook.xml.rels" → "xl",
      // "_rels/.rels" → "".
      final relsDir = name.substring(0, name.lastIndexOf('/')); // …/_rels
      final base = relsDir.contains('/')
          ? relsDir.substring(0, relsDir.lastIndexOf('/'))
          : '';
      final content = utf8.decode(file.content as List<int>);
      fixed = content.replaceAllMapped(
        RegExp(r'Target="(/[^"]*)"'),
        (m) => 'Target="${_relativeTo(m[1]!, base)}"',
      );
      if (fixed == content) fixed = null;
    } else if (name.startsWith('xl/worksheets/') && name.endsWith('.xml')) {
      final content = utf8.decode(file.content as List<int>);
      fixed = content.replaceAllMapped(
        RegExp(r'(<c\b[^>]*?)\s*t="inlineStr"([^>]*?)(/>|>\s*</c>)'),
        (m) => '${m[1]}${m[2]}${m[3]}',
      );
      if (fixed == content) fixed = null;
    }
    if (fixed != null) {
      final data = utf8.encode(fixed);
      out.addFile(ArchiveFile(name, data.length, data));
      changed = true;
    } else {
      out.addFile(file);
    }
  }
  if (!changed) return bytes;
  final encoded = ZipEncoder().encode(out);
  if (encoded == null) {
    throw const FormatException('Не удалось пересобрать .xlsx');
  }
  return encoded;
}

/// Путь [abs] (начинается с «/») относительно каталога [base].
/// "/xl/worksheets/sheet1.xml" при base="xl" → "worksheets/sheet1.xml".
String _relativeTo(String abs, String base) {
  final parts = abs.split('/').where((s) => s.isNotEmpty).toList();
  final baseParts = base.isEmpty ? const <String>[] : base.split('/');
  var common = 0;
  while (common < baseParts.length &&
      common < parts.length &&
      parts[common] == baseParts[common]) {
    common++;
  }
  return [
    ...List.filled(baseParts.length - common, '..'),
    ...parts.sublist(common),
  ].join('/');
}
