import 'package:flutter/foundation.dart';

/// Общая шина параметров ввода между вкладками режимов.
///
/// Все 4 экрана живут одновременно (IndexedStack). Изменение поля в одной
/// вкладке пишется в шину; остальные вкладки, у которых есть поле с таким же
/// ключом, подхватывают значение. Уникальные ключи (dOut/dIn цилиндра против
/// dOutTop/dOutBottom/dInBottom конуса) естественным образом не пересекаются.
class ParamBus extends ChangeNotifier {
  final Map<String, double> _values = {};

  /// Источник последнего изменения (экран), чтобы не зациклиться.
  Object? lastSource;

  /// Текущее значение ключа, если было задано.
  double? get(String key) => _values[key];

  /// Снимок всех значений (для сохранения в историю).
  Map<String, double> get snapshot => Map.unmodifiable(_values);

  /// Записать одно значение от экрана [source].
  void update(String key, double value, Object source) {
    if (_values[key] == value) {
      lastSource = source;
      return;
    }
    _values[key] = value;
    lastSource = source;
    notifyListeners();
  }

  /// Записать пакет значений (открытие расчёта из истории).
  void updateAll(Map<String, double> values, Object source) {
    _values
      ..clear()
      ..addAll(values);
    lastSource = source;
    notifyListeners();
  }
}
