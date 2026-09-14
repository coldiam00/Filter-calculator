/// Экспорт/импорт параметров производства в Excel (.xlsx), issue #122 (B1).
///
/// Параметров производства ровно один — предельная удельная нагрузка
/// ([AppSettings.velocityCeiling]). Формат файла — пары «ключ-значение»,
/// а не колоночная раскладка: параметры производства разнородны и их мало,
/// колонки дали бы лист с одной строкой и десятком пустых колонок, а пары
/// растут без изменения заголовков (#122, пункт B1).
///
/// Файл отдельный, а не лист в файле пыли (#122, пункт B2): экспорт пыли
/// живёт на экране пыли, и человек, отправляющий коллеге список пыли, не
/// должен вместе с ним отдавать параметры своего производства. Имя листа
/// («Параметры производства») остаётся тем же, если файлы когда-нибудь
/// всё-таки сольют.
///
/// Неизвестный ключ — не ошибка, а пропуск с явным упоминанием в
/// предпросмотре ([SettingsExcelPreview.skipped]): файл из более новой
/// сборки не должен ронять импорт. Значение вне допустимого диапазона —
/// ошибка с номером строки и границами.
library;

import 'package:excel/excel.dart';

import 'settings_store.dart';
import 'xlsx_io.dart';

/// Имя листа в файле экспорта.
const kProductionParamsSheet = 'Параметры производства';

/// Фиксированные русские заголовки колонок листа «Параметры производства».
const kProductionParamsHeaders = [
  'Параметр',
  'Значение',
  'Единица',
  'Примечание',
];

/// Ключ параметра «предельная удельная нагрузка» — совпадает с подписью
/// раздела в настройках.
const kVelocityCeilingParamKey = 'Предельная удельная нагрузка';

/// Единица предельной удельной нагрузки.
const kVelocityCeilingParamUnit = 'м/мин';

/// Пояснение к параметру в колонке «Примечание».
const kVelocityCeilingParamNote = 'Верхний предел допустимой скорости';

/// Сообщение по строке файла: ошибка (блокирует импорт) или пропуск
/// (неизвестный ключ — не ошибка).
class SettingsRowMessage {
  /// Номер строки в файле (1-based, с учётом строки заголовка).
  final int row;

  /// Текст сообщения.
  final String reason;

  const SettingsRowMessage(this.row, this.reason);

  @override
  String toString() => 'Строка $row: $reason';
}

/// Результат разбора файла параметров производства.
class SettingsExcelPreview {
  /// Прочитанное значение предельной удельной нагрузки, м/мин.
  /// null — параметр в файле не задан (применять нечего).
  final double? velocityCeiling;

  /// Ошибки строк (номер строки + причина). Непустой список блокирует
  /// применение: файл применяется целиком или не применяется вовсе.
  final List<SettingsRowMessage> errors;

  /// Пропущенные строки: параметры, которых нет в этой версии.
  final List<SettingsRowMessage> skipped;

  /// Непустых строк данных прочитано.
  final int totalRows;

  const SettingsExcelPreview({
    required this.velocityCeiling,
    required this.errors,
    required this.skipped,
    required this.totalRows,
  });

  /// Есть что применять (в файле есть поддерживаемый параметр).
  bool get hasValues => velocityCeiling != null;
}

/// Экспорт параметров производства в .xlsx (байты файла).
///
/// Функция экспортирует ровно то, что ей дали: ни одного параметра,
/// которого нет у производства, здесь не появляется.
List<int> exportProductionSettingsExcel({required double velocityCeiling}) {
  final excel = Excel.createExcel();
  final sheet = excel[kProductionParamsSheet];
  excel.delete('Sheet1');
  excel.setDefaultSheet(kProductionParamsSheet);

  sheet.appendRow([for (final h in kProductionParamsHeaders) TextCellValue(h)]);
  sheet.appendRow([
    TextCellValue(kVelocityCeilingParamKey),
    DoubleCellValue(velocityCeiling),
    TextCellValue(kVelocityCeilingParamUnit),
    TextCellValue(kVelocityCeilingParamNote),
  ]);
  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('Не удалось собрать файл Excel');
  }
  return bytes;
}

/// Разбор .xlsx с параметрами производства.
///
/// Бросает [FormatException], если файл не читается или первая строка
/// не совпадает с [kProductionParamsHeaders] (не наш формат).
SettingsExcelPreview parseProductionSettingsExcel(List<int> bytes) {
  final excel = decodeXlsx(bytes);
  if (excel.tables.isEmpty) {
    throw const FormatException('В файле нет листов');
  }
  // Лист — по имени, а не по индексу: порядок листов не контракт.
  final sheet = excel.tables[kProductionParamsSheet];
  if (sheet == null) {
    throw const FormatException(
        'В файле нет листа «$kProductionParamsSheet»');
  }
  final rows = sheet.rows;
  if (rows.isEmpty) {
    throw const FormatException('Лист пустой — нет строки заголовков');
  }

  final header = rows.first.map((c) => cellText(c)).toList();
  for (var i = 0; i < kProductionParamsHeaders.length; i++) {
    final got = i < header.length ? header[i] : '';
    if (got != kProductionParamsHeaders[i]) {
      throw FormatException(
          'Не тот формат: колонка ${i + 1} должна быть '
          '«${kProductionParamsHeaders[i]}», в файле — «$got»');
    }
  }

  final errors = <SettingsRowMessage>[];
  final skipped = <SettingsRowMessage>[];
  double? velocityCeiling;
  int? velocityCeilingRow;
  var totalRows = 0;

  for (var r = 1; r < rows.length; r++) {
    final cells = rows[r];
    String cell(int i) => i < cells.length ? cellText(cells[i]) : '';
    // Полностью пустые строки пропускаем молча (хвост таблицы).
    if (List.generate(kProductionParamsHeaders.length, cell)
        .every((s) => s.isEmpty)) {
      continue;
    }
    totalRows++;
    final rowNo = r + 1; // номер строки в файле (1 = заголовок)
    final param = cell(0).trim();

    if (param.isEmpty) {
      errors.add(SettingsRowMessage(rowNo, 'параметр не указан'));
      continue;
    }
    if (param != kVelocityCeilingParamKey) {
      // Файл из более новой сборки не должен ронять импорт (#87 → #122).
      skipped.add(SettingsRowMessage(rowNo,
          'параметр «$param» не поддерживается этой версией, пропущен'));
      continue;
    }
    if (velocityCeilingRow != null) {
      // Два значения одного параметра в одном файле — какое из них
      // настоящее, файл не говорит; молчаливое «последнее выигрывает»
      // скрыло бы расхождение.
      errors.add(SettingsRowMessage(rowNo,
          'параметр «$param» уже задан в строке $velocityCeilingRow'));
      continue;
    }

    final raw = cell(1).trim();
    if (raw.isEmpty) {
      errors.add(SettingsRowMessage(
          rowNo, '$param: значение не указано'));
      continue;
    }
    // Пробелы и неразрывные пробелы — разделители разрядов Excel.
    final v = double.tryParse(raw
        .replaceAll('\u00A0', '')
        .replaceAll(' ', '')
        .replaceAll(',', '.'));
    if (v == null) {
      errors.add(SettingsRowMessage(rowNo, '$param: не число «$raw»'));
      continue;
    }
    final invalid = validateVelocityCeiling(v);
    if (invalid != null) {
      errors.add(SettingsRowMessage(rowNo, '$param: $invalid'));
      continue;
    }
    velocityCeiling = v;
    velocityCeilingRow = rowNo;
  }

  return SettingsExcelPreview(
    velocityCeiling: velocityCeiling,
    errors: errors,
    skipped: skipped,
    totalRows: totalRows,
  );
}

/// Применение разобранного файла: значение уходит в настройки.
///
/// Файл с ошибками строк не применяется вообще — «либо весь импорт,
/// либо ничего»; отсутствие поддерживаемых параметров тоже не применение
/// (нечего записывать).
Future<void> applyProductionSettingsExcel(
  AppSettings settings,
  SettingsExcelPreview preview,
) async {
  if (preview.errors.isNotEmpty) {
    throw ArgumentError('Файл содержит ошибки '
        '(${preview.errors.length} строк) — импорт не применяется '
        'частично: исправьте строки и повторите');
  }
  final v = preview.velocityCeiling;
  if (v == null) {
    throw ArgumentError('В файле нет ни одного поддерживаемого параметра');
  }
  // setVelocityCeiling валидирует диапазон ещё раз — здесь значение уже
  // проверено validateVelocityCeiling.
  await settings.setVelocityCeiling(v);
}
