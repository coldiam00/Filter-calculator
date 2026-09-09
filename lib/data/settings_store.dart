/// Настройки приложения: параметры производства (#117).
///
/// Хранение — маленький JSON-файл в документах приложения (settings.json),
/// единообразно с рабочими файлами справочников (#22/#23): читаемо,
/// тестируется без моков SharedPreferences, переживает обновления.
///
/// После #117 (шаг 6) константа конструкции C больше не редактируется —
/// она осталась умолчанием входа в ядре (`kDefaultConstructionC`). Здесь
/// хранится единственный редактируемый параметр производства — предельная
/// удельная нагрузка (потолок скорости).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../engine/calculator.dart' show kDefaultVelocityCeiling;
import 'atomic_write.dart';

/// Допустимый диапазон предельной удельной нагрузки, м/мин (#117, шаг 3):
/// та же шкала, что у нормы пыли (0.2–3.0), — это тоже скорость фильтрации.
const kMinVelocityCeiling = 0.2;
const kMaxVelocityCeiling = 3.0;

/// Проверка диапазона 0.2 ≤ нагрузка ≤ 3.0; сообщение об ошибке или null.
/// #104: NaN обязан отклоняться явно — сравнения с NaN всегда false,
/// а jsonEncode(NaN) бросает при сохранении настроек.
String? validateVelocityCeiling(double c) => !c.isFinite
    ? 'Нагрузка: нечисловое значение (NaN/бесконечность)'
    : (c < kMinVelocityCeiling || c > kMaxVelocityCeiling)
        ? 'Вне диапазона $kMinVelocityCeiling–$kMaxVelocityCeiling м/мин'
        : null;

/// Настройки приложения.
class AppSettings extends ChangeNotifier {
  final Future<File> Function() _fileLoader;

  double _velocityCeiling = kDefaultVelocityCeiling;

  bool _loaded = false;

  AppSettings({required Future<File> Function() fileLoader})
      : _fileLoader = fileLoader;

  /// Продакшн-конструктор: settings.json в документах приложения.
  factory AppSettings.production() => AppSettings(
        fileLoader: () async => File(
            '${(await getApplicationDocumentsDirectory()).path}/settings.json'),
      );

  /// Предельная удельная нагрузка (потолок допустимой скорости), м/мин.
  double get velocityCeiling => _velocityCeiling;

  /// Загрузка из файла; отсутствующий/битый/невалидный файл → умолчания.
  ///
  /// #117 (шаг 6): прежние ключи константы C (`constructionC`,
  /// `constructionCByShape`, `constructionCCylinder`/`constructionCCone`)
  /// больше НЕ читаются — сохранённое пользователем значение C не
  /// применяется в расчёте (C стала фиксированным умолчанием ядра).
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _fileLoader();
      if (!file.existsSync()) return;
      final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final c = (j['velocityCeiling'] as num?)?.toDouble();
      if (c != null && validateVelocityCeiling(c) == null) {
        _velocityCeiling = c;
      }
    } catch (_) {
      // Повреждённый файл настроек не должен ронять приложение.
    }
  }

  Future<void> _save() async {
    final file = await _fileLoader();
    // #108: атомарная запись — обрыв не оставляет обрезанный settings.json.
    // «version» не пишем: его никто не читает, а «1» для новой схемы лгал бы.
    await writeTextFileAtomic(
        file,
        jsonEncode({
          'velocityCeiling': _velocityCeiling,
        }));
  }

  /// Установить предельную удельную нагрузку. Валидация 0.2–3.0 блокирует
  /// сохранение.
  Future<void> setVelocityCeiling(double c) async {
    final error = validateVelocityCeiling(c);
    if (error != null) throw ArgumentError(error);
    _velocityCeiling = c;
    await _save();
    notifyListeners();
  }
}
