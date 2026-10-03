/// Имя устройства в файлах обмена (#193, раздел C): «ПК» на Windows,
/// «Телефон» на Android; в настройках можно переименовать («Ноутбук
/// цеха»). Идёт в имя файла экспорта и в manifest.json файла `.fcards`.
library;

import 'package:flutter/foundation.dart';

/// Имя по умолчанию для платформы.
String defaultDeviceName(TargetPlatform platform) =>
    platform == TargetPlatform.windows ? 'ПК' : 'Телефон';

/// Символы, недопустимые в имени файла Windows, и управляющие.
final _forbidden = RegExp(r'[\\/:*?"<>|\x00-\x1F]');

/// Имя, заданное пользователем, после очистки: недопустимые в имени файла
/// символы — «-», пробелы по краям и повторные — убраны; пустое — null
/// (значит «по умолчанию»).
String? normalizeDeviceName(String? name) {
  if (name == null) return null;
  final s = name
      .replaceAll(_forbidden, '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return s.isEmpty ? null : s;
}

/// Имя, заданное в настройках; null — по умолчанию для платформы.
/// Ставит AppSettings при загрузке и сохранении.
String? _customDeviceName;

/// Задать имя устройства из настроек (null — по умолчанию).
void setCustomDeviceName(String? name) =>
    _customDeviceName = normalizeDeviceName(name);

/// Имя устройства сейчас: из настроек, иначе по платформе
/// ([defaultTargetPlatform] — в тестах подменяется).
String get currentDeviceName =>
    _customDeviceName ?? defaultDeviceName(defaultTargetPlatform);
