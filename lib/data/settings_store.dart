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
import 'atomic_write.dart';

/// Значение C по умолчанию — Excel 4.11, лист «Материалы», ячейка D26.
/// ПРЕДВАРИТЕЛЬНОЕ, подлежит калибровке (см. экран «Настройки»).
const kDefaultConstructionC = 135.0;

/// Допустимый диапазон константы конструкции (задание #26).
const kMinConstructionC = 50.0;
const kMaxConstructionC = 400.0;

/// Проверка диапазона 50 ≤ C ≤ 400; сообщение об ошибке или null.
/// #104: NaN обязан отклоняться явно — сравнения с NaN всегда false,
/// а jsonEncode(NaN) бросает при сохранении настроек.
String? validateConstructionC(double c) => !c.isFinite
    ? 'C: нечисловое значение (NaN/бесконечность)'
    : (c < kMinConstructionC || c > kMaxConstructionC)
        ? 'C вне диапазона $kMinConstructionC–$kMaxConstructionC Па на м/мин'
        : null;

/// Настройки приложения.
class AppSettings extends ChangeNotifier {
  final Future<File> Function() _fileLoader;

  double _constructionC = kDefaultConstructionC;

  /// Отдельные значения C по форме изделия (оговорка #26: цилиндры β 6–7,
  /// конусы β 3). Ключ — `FilterShape.name`. Пустое значение для формы —
  /// общее [constructionC] как запасной вариант.
  ///
  /// #87: хранение обобщено до карты, чтобы новая форма НЕ требовала
  /// правки SettingsStore — здесь compile-time ловушка сознательно не
  /// нужна (в отличие от геометрии): отсутствие калиброванного C для
  /// формы — не ошибка, работает общий C.
  final Map<String, double> _constructionCByShape = {};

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
  double cFor(FilterShape shape) =>
      _constructionCByShape[shape.name] ?? _constructionC;

  /// Отдельное значение для типа изделия, если задано (null — общее).
  double? cOverrideFor(FilterShape shape) => _constructionCByShape[shape.name];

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
      // Отдельные значения по формам (#87): карта «имя формы → C».
      // Ключи форм, незнакомых этой версии, сохраняются как есть —
      // пересохранение файла их не теряет.
      final byShape = j['constructionCByShape'];
      if (byShape is Map) {
        byShape.forEach((key, value) {
          final v = (value as num?)?.toDouble();
          if (key is String && v != null && validateConstructionC(v) == null) {
            _constructionCByShape[key] = v;
          }
        });
      }
      // Обратная совместимость с форматом 2.2.x: плоские ключи
      // constructionCCylinder/constructionCCone подхватываются в карту.
      const legacyKeys = {
        'constructionCCylinder': 'cylinder',
        'constructionCCone': 'cone',
      };
      for (final e in legacyKeys.entries) {
        final v = (j[e.key] as num?)?.toDouble();
        if (v != null &&
            validateConstructionC(v) == null &&
            !_constructionCByShape.containsKey(e.value)) {
          _constructionCByShape[e.value] = v;
        }
      }
    } catch (_) {
      // Повреждённый файл настроек не должен ронять приложение.
    }
  }

  Future<void> _save() async {
    final file = await _fileLoader();
    // #108: атомарная запись — обрыв не оставляет обрезанный settings.json.
    await writeTextFileAtomic(
        file,
        jsonEncode({
          'version': 1,
          'constructionC': _constructionC,
          'constructionCByShape': _constructionCByShape,
          // Плоские ключи формата 2.2.x продолжаем писать: откат на старую
          // версию приложения не потеряет калибровки цилиндра/конуса.
          'constructionCCylinder': _constructionCByShape['cylinder'],
          'constructionCCone': _constructionCByShape['cone'],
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
  /// #87: ключ карты — `shape.name`, новая форма не требует правки здесь.
  Future<void> setConstructionCFor(FilterShape shape, double? c) async {
    if (c != null) {
      final error = validateConstructionC(c);
      if (error != null) throw ArgumentError(error);
      _constructionCByShape[shape.name] = c;
    } else {
      _constructionCByShape.remove(shape.name);
    }
    await _save();
    notifyListeners();
  }
}
