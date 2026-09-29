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
/// Метки достоверности (#159) — необязательные колонки
/// [kMaterialExcelProvenanceHeaders] после обязательных, по одной на поле
/// [kProvenanceFields]; текст ячейки — provenance_text.dart. Метки
/// выставляются при РАЗБОРЕ по правилу [resolveMaterialProvenance]:
/// изменённое значение — provisional независимо от колонки, то же
/// значение — метка из колонки или прежняя. Файл без этих колонок
/// (прежний формат, сторонний писатель) читается как раньше.
library;

import 'dart:convert';

import 'package:excel/excel.dart';

import 'catalog_store.dart';
import 'material.dart';
import 'provenance_text.dart';
import 'xlsx_io.dart';

// Обвязка .xlsx (чтение ячейки, декодирование с запасным проходом для
// сторонних писателей, нормализация архива) вынесена в xlsx_io.dart
// (issue #122, пункт A6) и остаётся доступной через этот файл — прежние
// импорты `material_excel.dart` продолжают видеть `normalizeXlsx`.
export 'xlsx_io.dart' show normalizeXlsx;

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

/// Заголовки необязательных колонок меток достоверности (#159): поле
/// [kProvenanceFields] → заголовок. Экспорт пишет их после
/// [kMaterialExcelHeaders] в этом порядке; импорт ищет их по точному
/// тексту среди колонок после обязательных, порядок не важен. Отдельно
/// от [kMaterialExcelHeaders]: те обязательны, эти — нет, и файл прежнего
/// формата (13 колонок) обязан читаться.
const kMaterialExcelProvenanceHeaders = {
  'density': 'Достоверность: плотность',
  't': 'Достоверность: толщина',
  'perm': 'Достоверность: проницаемость',
  'tMax': 'Достоверность: рабочая температура',
  'chemResistant': 'Достоверность: хим. стойкость',
  'cleanClass': 'Достоверность: класс очистки',
  'hMax': 'Достоверность: H_max',
};

/// Заголовок необязательной колонки «эффективность, нижняя граница»
/// (#160). Как колонки меток: ищется по точному тексту после
/// обязательных, порядок не важен. Колонки нет (файл прежнего формата,
/// сторонний) — у записи справочника значение сохраняется, у новой —
/// пусто; колонка есть и ячейка пуста — значение стёрто.
const kMaterialExcelEfficiencyMinHeader = 'Эффективность мин., %';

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

  sheet.appendRow([
    for (final h in kMaterialExcelHeaders) TextCellValue(h),
    for (final h in kMaterialExcelProvenanceHeaders.values) TextCellValue(h),
    TextCellValue(kMaterialExcelEfficiencyMinHeader),
  ]);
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
      for (final f in kMaterialExcelProvenanceHeaders.keys)
        m.provenance[f] == null
            ? null
            : TextCellValue(formatProvenanceText(m.provenance[f]!)),
      m.efficiencyMin == null ? null : DoubleCellValue(m.efficiencyMin!),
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
  sheet.appendRow([
    TextCellValue('Колонки «Достоверность: …» необязательны — по одной на '
        'плотность, толщину, проницаемость, рабочую температуру, хим. '
        'стойкость, класс очистки и H_max. Значения: паспорт / измерено / '
        'предварительное значение / проверено на объекте.')
  ]);
  sheet.appendRow([
    TextCellValue('После значения можно указать объект и дату: проверено на '
        'объекте, объект: «Гофровочное оборудование», дата: «19.08.2026». '
        'Знак » внутри ёлочек пишется дважды: »».')
  ]);
  sheet.appendRow([
    TextCellValue('Пустая ячейка метки: у материала, который уже есть в '
        'справочнике, — прежняя метка; у нового — «не указано».')
  ]);
  sheet.appendRow([
    TextCellValue('Значение изменено относительно справочника — метка поля '
        'становится «предварительное значение», что бы ни стояло в колонке.')
  ]);
  sheet.appendRow([
    TextCellValue('Колонка «$kMaterialExcelEfficiencyMinHeader» необязательна: '
        'нижняя граница эффективности числом, 0–100. Текст колонки '
        '«Эффективность, %» в число не разбирается. Нет колонки в файле — '
        'у материала из справочника значение сохраняется; пустая ячейка — '
        'значение стирается.')
  ]);
  sheet.appendRow([TextCellValue('')]);
  // Заголовки + одна заполненная строка-пример (все значения — в
  // допустимых диапазонах).
  sheet.appendRow([
    for (final h in kMaterialExcelHeaders) TextCellValue(h),
    for (final h in kMaterialExcelProvenanceHeaders.values) TextCellValue(h),
    TextCellValue(kMaterialExcelEfficiencyMinHeader),
  ]);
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
    TextCellValue('паспорт'),
    TextCellValue('измерено'),
    TextCellValue('предварительное значение'),
    TextCellValue('паспорт'),
    TextCellValue('паспорт'),
    null,
    TextCellValue('проверено на объекте, объект: «Гофровочное '
        'оборудование», дата: «19.08.2026»'),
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
  final excel = decodeXlsx(bytes);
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

  final header = rows.first.map((c) => cellText(c)).toList();
  for (var i = 0; i < kMaterialExcelHeaders.length; i++) {
    final got = i < header.length ? header[i] : '';
    if (got != kMaterialExcelHeaders[i]) {
      throw FormatException(
          'Не тот формат: колонка ${i + 1} должна быть '
          '«${kMaterialExcelHeaders[i]}», в файле — «$got»');
    }
  }
  // Колонки меток — по точному тексту среди колонок после обязательных;
  // незнакомые колонки, как и раньше, не читаются.
  final markColumns = <String, int>{};
  for (final e in kMaterialExcelProvenanceHeaders.entries) {
    final at = [
      for (var i = kMaterialExcelHeaders.length; i < header.length; i++)
        if (header[i] == e.value) i,
    ];
    if (at.length > 1) {
      throw FormatException('Колонка «${e.value}» встречается '
          '${at.length} раза — неясно, какую читать');
    }
    if (at.isNotEmpty) markColumns[e.key] = at.single;
  }
  final effMinAt = [
    for (var i = kMaterialExcelHeaders.length; i < header.length; i++)
      if (header[i] == kMaterialExcelEfficiencyMinHeader) i,
  ];
  if (effMinAt.length > 1) {
    throw FormatException('Колонка «$kMaterialExcelEfficiencyMinHeader» '
        'встречается ${effMinAt.length} раза — неясно, какую читать');
  }
  final effMinColumn = effMinAt.isEmpty ? null : effMinAt.single;

  final items = <FilterMaterial>[];
  final errors = <MaterialRowError>[];
  final seenNames = <String>{};
  var totalRows = 0;

  for (var r = 1; r < rows.length; r++) {
    final cells = rows[r];
    String cell(int i) => i < cells.length ? cellText(cells[i]) : '';
    // Полностью пустые строки пропускаем молча (хвост таблицы).
    if ([
      ...List.generate(kMaterialExcelHeaders.length, cell),
      for (final i in markColumns.values) cell(i),
      if (effMinColumn != null) cell(effMinColumn),
    ].every((s) => s.isEmpty)) {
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
    final efficiencyMin = effMinColumn == null
        ? null
        : num(effMinColumn, 'Эффективность мин.', required: false);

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

    final declared = <String, ProvenanceMark>{};
    for (final e in markColumns.entries) {
      final raw = cell(e.value);
      if (raw.isEmpty) continue;
      final mark = parseProvenanceText(raw);
      if (mark == null) {
        rowErrors.add('${kMaterialExcelProvenanceHeaders[e.key]}: '
            'незнакомое значение «$raw» — $kProvenanceTextHelp');
      } else {
        declared[e.key] = mark;
      }
    }

    if (rowErrors.isEmpty) {
      final m = FilterMaterial(
        name: name,
        group: FilterMaterial.normalize(cell(1)),
        density: density!,
        t: t!,
        perm: perm!,
        tMax: tMax,
        minParticle: FilterMaterial.normalize(cell(6)),
        efficiency: FilterMaterial.normalize(cell(7)),
        cleanClass: FilterMaterial.normalize(cell(8)),
        chemResistant: chem,
        process: cell(10).trim(),
        hMax: hMax,
        note: cell(12).trim().isEmpty ? null : cell(12).trim(),
        // Колонки нет — значение записи справочника (до применения), у
        // новой — пусто; колонка есть — ровно её значение, пусто = стёрто.
        efficiencyMin: effMinColumn == null
            ? catalog.find(name)?.efficiencyMin
            : efficiencyMin,
        provenance: const {},
      );
      // Метки — здесь, при разборе, против записи справочника ДО
      // применения (в «заменить» — до замены); apply их не пересчитывает.
      m.provenance = resolveMaterialProvenance(m,
          existing: catalog.find(name), declared: declared);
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
  if (preview.errors.isNotEmpty) {
    throw ArgumentError('Файл содержит ошибки '
        '(${preview.errors.length} строк) — импорт не применяется '
        'частично: исправьте строки и повторите');
  }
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
