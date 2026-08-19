/// Модель библиотеки типоразмеров картриджей (#27).
///
/// Заводская библиотека ПУСТАЯ (номенклатура компании неизвестна) —
/// наполняется пользователем кнопкой «Сохранить размеры как типоразмер»
/// на экране расчёта.
library;

import '../engine/calculator.dart' show FilterShape;
import 'catalog_store.dart' show normalizeEntryName;

/// Типоразмер картриджа — запись библиотеки.
class CartridgeSize {
  /// Название («ФВ-450») — ключ, уникально.
  final String name;

  /// Форма изделия: цилиндр или конус.
  final FilterShape shape;

  /// Высота картриджа L и высота крышек суммарная h, мм.
  final double height, capsHeight;

  /// Цилиндр: внешний/внутренний диаметры гофры, мм.
  final double? dOut, dIn;

  /// Конус: внешний диаметр верх/низ, внутренний диаметр низ, мм.
  final double? dOutTop, dOutBottom, dInBottom;

  final String? note;

  const CartridgeSize({
    required this.name,
    required this.shape,
    required this.height,
    required this.capsHeight,
    this.dOut,
    this.dIn,
    this.dOutTop,
    this.dOutBottom,
    this.dInBottom,
    this.note,
  });

  factory CartridgeSize.fromJson(Map<String, dynamic> j) => CartridgeSize(
        name: j['name'] as String,
        shape: FilterShape.values.byName(j['shape'] as String),
        height: (j['height'] as num).toDouble(),
        capsHeight: (j['capsHeight'] as num).toDouble(),
        dOut: (j['dOut'] as num?)?.toDouble(),
        dIn: (j['dIn'] as num?)?.toDouble(),
        dOutTop: (j['dOutTop'] as num?)?.toDouble(),
        dOutBottom: (j['dOutBottom'] as num?)?.toDouble(),
        dInBottom: (j['dInBottom'] as num?)?.toDouble(),
        note: j['note'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'shape': shape.name,
        'height': height,
        'capsHeight': capsHeight,
        'dOut': dOut,
        'dIn': dIn,
        'dOutTop': dOutTop,
        'dOutBottom': dOutBottom,
        'dInBottom': dInBottom,
        'note': note,
      };
}

/// Размерные поля типоразмера (ключи полей [ModeDef] соответствующей формы).
Map<String, double> sizeValues(CartridgeSize s) => switch (s.shape) {
      FilterShape.cylinder => {
          'height': s.height,
          'capsHeight': s.capsHeight,
          if (s.dOut != null) 'dOut': s.dOut!,
          if (s.dIn != null) 'dIn': s.dIn!,
        },
      FilterShape.cone => {
          'height': s.height,
          'capsHeight': s.capsHeight,
          if (s.dOutTop != null) 'dOutTop': s.dOutTop!,
          if (s.dOutBottom != null) 'dOutBottom': s.dOutBottom!,
          if (s.dInBottom != null) 'dInBottom': s.dInBottom!,
        },
    };

/// Совпадают ли текущие размеры [values] с типоразмером [size]?
/// Чистая логика маркера «(изменён)»: любое расхождение размерного
/// поля → размеры изменены; возврат к значениям типоразмера снимает метку.
bool sizeMatchesValues(CartridgeSize size, Map<String, double> values) {
  for (final e in sizeValues(size).entries) {
    if (values[e.key] != e.value) return false;
  }
  return true;
}

/// Нормализация имени для проверки дублей.
String normalizeSizeName(String name) => normalizeEntryName(name);

/// Валидация типоразмера (задание #27; других правил не вводить).
///
/// Жёсткая (блокирует сохранение): name непустое и уникальное без учёта
/// регистра и пробелов; height > 0; capsHeight ≥ 0 и < height; для
/// цилиндра dOut/dIn обязательны и dIn < dOut; для конуса
/// dOutTop/dOutBottom/dInBottom обязательны.
///
/// [nameTaken] — проверка дубля имени (после [normalizeSizeName]).
List<String> validateCartridgeSize(
  CartridgeSize s, {
  required bool Function(String normalizedName) nameTaken,
}) {
  final errors = <String>[];

  final normalized = normalizeSizeName(s.name);
  if (normalized.isEmpty) {
    errors.add('Укажите название типоразмера');
  } else if (nameTaken(normalized)) {
    errors.add('Типоразмер «${s.name.trim()}» уже есть в библиотеке');
  }
  if (s.height <= 0) {
    errors.add('Высота должна быть больше нуля');
  }
  if (s.capsHeight < 0) {
    errors.add('Высота крышек не может быть отрицательной');
  }
  if (s.capsHeight >= s.height) {
    errors.add('Высота крышек должна быть меньше высоты картриджа');
  }
  switch (s.shape) {
    case FilterShape.cylinder:
      if (s.dOut == null || s.dIn == null) {
        errors.add('Для цилиндра обязательны D_out и D_in');
      } else if (s.dIn! >= s.dOut!) {
        errors.add('D_in должен быть меньше D_out');
      }
    case FilterShape.cone:
      if (s.dOutTop == null || s.dOutBottom == null || s.dInBottom == null) {
        errors.add(
            'Для конуса обязательны D_out верх, D_out низ и D_in низ');
      }
  }
  return errors;
}
