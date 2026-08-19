import 'package:flutter/foundation.dart';

/// Общая шина УСЛОВИЙ ЗАДАЧИ между вкладками режимов (#28).
///
/// Все 4 экрана живут одновременно (IndexedStack). Между вкладками
/// синхронизируются только условия задачи (материал, режим работы, тип
/// пыли, допустимое ΔP₀, расход, температура, среда, k_eff, g, h):
/// цилиндр и конус — разные изделия, размерные поля (height, β,
/// targetArea, диаметры) по шине НЕ ходят. Подстановка из истории
/// заполняет локальные поля конкретного режима отдельно от шины
/// (_pendingValues в main.dart).
class ParamBus extends ChangeNotifier {
  /// Ключи условий задачи — единственные, кто синхронизируется.
  static const kSharedKeys = <String>{
    'material', // имя материала (String)
    'workMode', // режим работы (WorkMode)
    'dustType', // имя типа пыли (String)
    'aggressive', // агрессивная среда (bool)
    'thickness',
    'capsHeight',
    'kEff',
    'gap',
    'flow',
    'dpAllowed',
    'gasTemperature',
  };

  final Map<String, Object> _values = {};

  /// Источник последнего изменения (экран), чтобы не зациклиться.
  Object? lastSource;

  /// Ключ синхронизируется между вкладками (условие задачи).
  static bool isShared(String key) => kSharedKeys.contains(key);

  /// Текущее значение ключа, если было задано.
  Object? get(String key) => _values[key];

  /// Числовое значение ключа, если было задано.
  double? getNum(String key) => _values[key] as double?;

  /// Снимок всех значений (для сохранения в историю).
  Map<String, Object> get snapshot => Map.unmodifiable(_values);

  /// Записать одно значение от экрана [source].
  /// Размерные (локальные) ключи молча не распространяются.
  void update(String key, Object value, Object source) {
    if (!kSharedKeys.contains(key)) {
      lastSource = source;
      return;
    }
    if (_values[key] == value) {
      lastSource = source;
      return;
    }
    _values[key] = value;
    lastSource = source;
    notifyListeners();
  }

  /// Записать пакет значений (открытие расчёта из истории).
  /// История хранит только числа: в шину уходят условия задачи,
  /// локальные поля режима заполняются вне шины (_pendingValues).
  void updateAll(Map<String, double> values, Object source) {
    _values
      ..clear()
      ..addEntries(values.entries
          .where((e) => kSharedKeys.contains(e.key)));
    lastSource = source;
    notifyListeners();
  }
}
