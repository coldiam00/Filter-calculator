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
  /// null — запись сохранена более новой версией приложения с формой,
  /// неизвестной этой сборке (#87): разбор не падает, запись недоступна
  /// (не подставляется в расчёт).
  final FilterShape? shape;

  /// Высота картриджа L и высота крышек суммарная h, мм.
  final double height, capsHeight;

  /// Цилиндр: внешний/внутренний диаметры гофры, мм.
  final double? dOut, dIn;

  /// Конус: внешний диаметр верх/низ, внутренний диаметр низ, мм.
  final double? dOutTop, dOutBottom, dInBottom;

  /// Овал: большая/малая оси наружные и по корням складок, мм.
  final double? aOut, bOut, aIn, bIn;

  /// Овал: измеренный наружный периметр, мм (null — по Раманужану).
  final double? pOutMeasured;

  final String? note;

  /// Имена файлов фотографий изделия (#61) — в директории приложения
  /// `size_photos/`. Отсутствие поля в JSON (записи 2.0.0) = пустой список.
  final List<String> photos;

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
    this.aOut,
    this.bOut,
    this.aIn,
    this.bIn,
    this.pOutMeasured,
    this.note,
    this.photos = const [],
  });

  /// Копия с другим списком фото (#61). Название не `copyWith` сознательно:
  /// существующие тесты валидации объявляют свое расширение `copyWith`
  /// (sizes_catalog_test.dart), и инстанс-метод его бы перекрыл (З1).
  CartridgeSize withPhotos(List<String> photos) => CartridgeSize(
        name: name,
        shape: shape,
        height: height,
        capsHeight: capsHeight,
        dOut: dOut,
        dIn: dIn,
        dOutTop: dOutTop,
        dOutBottom: dOutBottom,
        dInBottom: dInBottom,
        aOut: aOut,
        bOut: bOut,
        aIn: aIn,
        bIn: bIn,
        pOutMeasured: pOutMeasured,
        note: note,
        photos: photos,
      );

  factory CartridgeSize.fromJson(Map<String, dynamic> j) => CartridgeSize(
        name: j['name'] as String,
        // Форма — строкой; незнакомое значение (запись из будущей версии)
        // → null, а не исключение (#87). Образец — ProductCard.shapeEnum.
        shape: switch (j['shape'] as String?) {
          'cylinder' => FilterShape.cylinder,
          'cone' => FilterShape.cone,
          'oval' => FilterShape.oval,
          _ => null,
        },
        height: (j['height'] as num).toDouble(),
        capsHeight: (j['capsHeight'] as num).toDouble(),
        dOut: (j['dOut'] as num?)?.toDouble(),
        dIn: (j['dIn'] as num?)?.toDouble(),
        dOutTop: (j['dOutTop'] as num?)?.toDouble(),
        dOutBottom: (j['dOutBottom'] as num?)?.toDouble(),
        dInBottom: (j['dInBottom'] as num?)?.toDouble(),
        aOut: (j['aOut'] as num?)?.toDouble(),
        bOut: (j['bOut'] as num?)?.toDouble(),
        aIn: (j['aIn'] as num?)?.toDouble(),
        bIn: (j['bIn'] as num?)?.toDouble(),
        pOutMeasured: (j['pOutMeasured'] as num?)?.toDouble(),
        note: j['note'] as String?,
        photos: (j['photos'] as List?)?.cast<String>() ?? const [],
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'shape': shape?.name,
        'height': height,
        'capsHeight': capsHeight,
        'dOut': dOut,
        'dIn': dIn,
        'dOutTop': dOutTop,
        'dOutBottom': dOutBottom,
        'dInBottom': dInBottom,
        'aOut': aOut,
        'bOut': bOut,
        'aIn': aIn,
        'bIn': bIn,
        'pOutMeasured': pOutMeasured,
        'note': note,
        // Пустой список не пишем — JSON записей без фото остаётся
        // байт-совместимым с форматом 2.0.0.
        if (photos.isNotEmpty) 'photos': photos,
      };
}

/// Размерные поля типоразмера (ключи полей [ModeDef] соответствующей формы).
/// Для формы, неизвестной этой версии (#87, shape == null), — пустая карта:
/// размеры такой записи не подставляются в расчёт.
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
      FilterShape.oval => {
          'height': s.height,
          'capsHeight': s.capsHeight,
          if (s.aOut != null) 'aOut': s.aOut!,
          if (s.bOut != null) 'bOut': s.bOut!,
          if (s.aIn != null) 'aIn': s.aIn!,
          if (s.bIn != null) 'bIn': s.bIn!,
          if (s.pOutMeasured != null) 'pOutMeasured': s.pOutMeasured!,
        },
      null => const {},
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
    case FilterShape.oval:
      if (s.aOut == null || s.bOut == null || s.aIn == null || s.bIn == null) {
        errors.add('Для овала обязательны A, B, A_in и B_in');
      } else if (s.aIn! >= s.aOut!) {
        errors.add('A_in должен быть меньше A_out');
      } else if (s.bIn! >= s.bOut!) {
        errors.add('B_in должен быть меньше B_out');
      } else if (s.bOut! > s.aOut!) {
        errors.add('B должен быть меньше A — A это большая ось, B малая; '
            'похоже, размеры переставлены местами');
      }
    case null:
      // Запись из будущей версии (#87): не редактируется этой сборкой.
      errors.add('Форма типоразмера не поддерживается этой версией приложения');
  }
  return errors;
}
