/// Общая обвязка чтения/записи .xlsx для обменных файлов (#62, #122).
///
/// Вынесена из `material_excel.dart` (issue #122, пункт A6), чтобы
/// Excel-обмен справочника пыли пользовался ТЕМ ЖЕ кодом, а не копией:
/// обход дефектов пакета excel 4.x на файлах сторонних писателей (#65)
/// и чтение текста ячейки. Поведение при выносе не изменилось.
library;

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';

/// Текст ячейки: числа — в строку, null — пусто.
String cellText(Data? cell) {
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
Excel decodeXlsx(List<int> bytes) {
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
