/// Настройки приложения: константа конструкции C (#26).
///
/// Хранение — маленький JSON-файл в документах приложения (settings.json),
/// единообразно с рабочими файлами справочников (#22/#23): читаемо,
/// тестируется без моков SharedPreferences, переживает обновления.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../engine/calculator.dart' show FilterShape;

/// Значение C по умолчанию — Excel 4.11, лист «Материалы», ячейка D26.
/// ПРЕДВАРИТЕЛЬНОЕ, подлежит калибровке (см. экран «Настройки»).
const kDefaultConstructionC = 135.0;

/// Допустимый диапазон константы конструкции (задание #26).
const kMinConstructionC = 50.0;
const kMaxConstructionC = 400.0;

/// Проверка диапазона 50 ≤ C ≤ 400; сообщение об ошибке или null.
String? validateConstructionC(double c) =>
    (c < kMinConstructionC || c > kMaxConstructionC)
        ? 'C вне диапазона $kMinConstructionC–$kMaxConstructionC Па на м/мин'
        : null;

/// Настройки приложения.
class AppSettings extends ChangeNotifier {
  final Future<File> Function() _fileLoader;

  double _constructionC = kDefaultConstructionC;

  /// Зарезервировано под два значения C по типу изделия (оговорка #26:
  /// цилиндры β 6–7, конусы β 3). null — используется общее [constructionC].
  double? _constructionCCylinder;
  double? _constructionCCone;

  bool _loaded = false;

  AppSettings({required Future<File> Function() fileLoader})
      : _fileLoader = fileLoader;

  /// Продакшн-конструктор: settings.json в документах приложения.
  factory AppSettings.production() => AppSettings(
        fileLoader: () async => File(
            '${(await getApplicationDocumentsDirectory()).path}/settings.json'),
      );

  /// Общая константа конструкции C, Па на м/мин.
  double get constructionC => _constructionC;

  /// C для типа изделия; пока отдельные значения не заданы — одно общее.
  double cFor(FilterShape shape) => switch (shape) {
        FilterShape.cylinder => _constructionCCylinder ?? _constructionC,
        FilterShape.cone => _constructionCCone ?? _constructionC,
      };

  /// Отдельное значение для типа изделия, если задано (null — общее).
  double? cOverrideFor(FilterShape shape) => switch (shape) {
        FilterShape.cylinder => _constructionCCylinder,
        FilterShape.cone => _constructionCCone,
      };

  /// Загрузка из файла; отсутствующий/битый/невалидный файл → умолчания.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _fileLoader();
      if (!file.existsSync()) return;
      final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final c = (j['constructionC'] as num?)?.toDouble();
      if (c != null && validateConstructionC(c) == null) _constructionC = c;
      final cyl = (j['constructionCCylinder'] as num?)?.toDouble();
      final cone = (j['constructionCCone'] as num?)?.toDouble();
      if (cyl != null && validateConstructionC(cyl) == null) {
        _constructionCCylinder = cyl;
      }
      if (cone != null && validateConstructionC(cone) == null) {
        _constructionCCone = cone;
      }
    } catch (_) {
      // Повреждённый файл настроек не должен ронять приложение.
    }
  }

  Future<void> _save() async {
    final file = await _fileLoader();
    await file.writeAsString(jsonEncode({
      'version': 1,
      'constructionC': _constructionC,
      'constructionCCylinder': _constructionCCylinder,
      'constructionCCone': _constructionCCone,
    }));
  }

  /// Установить общее значение C. Валидация 50–400 блокирует сохранение.
  Future<void> setConstructionC(double c) async {
    final error = validateConstructionC(c);
    if (error != null) throw ArgumentError(error);
    _constructionC = c;
    await _save();
    notifyListeners();
  }

  /// Задать/снять отдельное значение C для типа изделия (зарезервировано;
  /// в UI не выставляется, но хранится и учитывается в [cFor]).
  Future<void> setConstructionCFor(FilterShape shape, double? c) async {
    if (c != null) {
      final error = validateConstructionC(c);
      if (error != null) throw ArgumentError(error);
    }
    switch (shape) {
      case FilterShape.cylinder:
        _constructionCCylinder = c;
      case FilterShape.cone:
        _constructionCCone = c;
    }
    await _save();
    notifyListeners();
  }
}
