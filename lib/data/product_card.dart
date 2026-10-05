/// Модель карточки продукта — единая сущность «Базы» (#80).
///
/// Карточка = размеры + условия задачи (снимок, как в истории #29) +
/// фото + доп. комментарий. Заменяет двойственность «история +
/// типоразмеры»: записи истории при обновлении удаляются, типоразмеры
/// мигрируют в карточки (см. card_migration.dart).
library;

import 'dart:math' as math;

import '../engine/calculator.dart'
    show FilterShape, WorkMode, kDefaultConstructionC, kDefaultDpAllowed;
import 'dust.dart' show DustNormSnapshot;
import 'material.dart';

/// Генератор идентификаторов карточек (#106): модульный, чтобы две
/// карточки, созданные подряд, не получили одинаковый id.
final _idRng = math.Random();

/// Стабильный id новой карточки (#106): время + случайная часть.
/// Не зависит от имени и не меняется при переименовании/перезаписи.
String _newCardId() =>
    'c${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}'
    '${_idRng.nextInt(0xffffffff).toRadixString(16).padLeft(8, '0')}';

/// Водящее поле четвёрки гофрировки (#63 → #94): по β / по площади /
/// по числу гофр / по плотности. В JSON — строкой (`name`), не
/// индексом: состав режимов меняется, строка устойчива.
enum CardEntry { beta, area, count, density }

/// Карточка продукта в «Базе».
class ProductCard {
  /// Версия формата сериализации карточки.
  /// 2 (#63): добавлены `shape` и `entry` строками; `modeIndex`
  /// сохраняется для обратной совместимости.
  /// 3 (#106): стабильный `id` карточки; `formatVersion` стал несущим —
  /// читается в [sourceFormatVersion], незнакомые ключи — в [extra].
  static const kFormatVersion = 3;

  /// Стабильный идентификатор карточки (#106): ключ слияния при
  /// обмене файлами. Не зависит от имени; выдаётся один раз (старым
  /// карточкам — при загрузке, дальше хранится в файле).
  final String id;

  /// Версия формата, из которой карточка была прочитана (#106):
  /// отсутствие поля → 1. Обратная запись пишет max(kFormatVersion,
  /// sourceFormatVersion) — файл карточки из более новой версии не
  /// «врёт» о себе после пересохранения старой сборкой.
  final int sourceFormatVersion;

  /// Незнакомые ключи исходного JSON (#106): сохраняются и
  /// выписываются обратно — пересохранение карточки из будущей
  /// версии не теряет чужие поля.
  final Map<String, dynamic> extra;

  /// Известные ключи формата — всё остальное уходит в [extra].
  static const _knownKeys = {
    'formatVersion', 'name', 'modeIndex', 'shape', 'entry', 'values',
    'material', 'dustType', 'workMode', 'dpAllowed', 'gasTemperature',
    'aggressive', 'constructionC', 'photos', 'comment', 'createdAt', 'id',
    'dustNorm', 'updatedAt',
  };

  /// Название («ФВ-450 / завод «Север») — ключ, уникально.
  final String name;

  /// Индекс вкладки-режима (kModes). С 2.2.0 — индекс вкладки формы;
  /// источник истины — [shape]/[entry], поле пишется для обратной
  /// совместимости и НЕ переименовывается (З4).
  final int modeIndex;

  /// Форма изделия строкой: «cylinder» / «cone» (#63). Незнакомое
  /// значение (карточка из будущей версии) — null: карточка показывается
  /// как недоступная в этой версии, не роняя приложение.
  /// При чтении формата 1 выводится из [modeIndex] (маппинг 0..3).
  final String? shape;

  /// Водящее поле тройки строкой: «beta» / «area» / «count» (#63).
  /// При чтении формата 1 выводится из [modeIndex].
  final String entry;

  /// Маппинг формата 1 (#63): modeIndex 0..3 вкладок 2.1.1 → форма.
  static const _shapeNameForModeIndex = {
    0: 'cylinder',
    1: 'cylinder',
    2: 'cone',
    3: 'cone',
  };

  /// Маппинг формата 1 (#63): modeIndex 0..3 вкладок 2.1.1 → водящее поле.
  static const _entryForModeIndex = {
    0: 'beta',
    1: 'area',
    2: 'beta',
    3: 'area',
  };

  /// Форма как enum; null — неизвестная этой версии форма.
  FilterShape? get shapeEnum => switch (shape) {
        'cylinder' => FilterShape.cylinder,
        'cone' => FilterShape.cone,
        'oval' => FilterShape.oval,
        _ => null,
      };

  /// Водящее поле как enum; null/незнакомое значение → beta (умолчание).
  CardEntry get entryEnum =>
      CardEntry.values.asNameMap()[entry] ?? CardEntry.beta;

  /// Значения полей режима (размеры, β/A, толщина, k_eff, зазор, расход…).
  /// ΔP₀/температура/C — отдельными полями (как в схеме истории #29).
  final Map<String, double> values;

  /// Снимок материала на момент сохранения.
  final MaterialSnapshot material;

  /// Тип пыли (имя из справочника); «Ручной ввод» — без нормы.
  final String dustType;

  /// Норма скорости по пыли, которой считал экран, с меткой (#164).
  /// null — нормы в карточке нет: карточка прежнего формата (норма из
  /// справочника по [dustType]) или расчёт шёл по запасной норме.
  /// Ключ необязательный, formatVersion не поднимается (как #89).
  final DustNormSnapshot? dustNorm;

  /// Режим работы: импульсный / статический.
  final WorkMode workMode;

  /// Допустимое ΔP₀ чистого картриджа, Па.
  final double dpAllowed;

  /// Температура газа, °C; null — не задана (легально).
  final double? gasTemperature;

  /// Агрессивная среда.
  final bool aggressive;

  /// Константа конструкции C на момент сохранения, Па на м/мин.
  final double constructionC;

  /// Имена файлов фотографий изделия в `size_photos/` (#61, #80).
  final List<String> photos;

  /// Доп. комментарий (объект/завод установки) — опционально.
  final String? comment;

  final DateTime createdAt;

  /// Дата изменения, как записана в карточке (#193); null — ключа нет
  /// (карточка прежнего формата или ещё не менялась этой версией).
  /// Ключ необязательный, formatVersion не поднимается (как #89/#164).
  final DateTime? storedUpdatedAt;

  /// Дата изменения (#193): записанная, а без ключа — [createdAt].
  /// Ставится при создании, «Обновить из текущих данных»,
  /// переименовании и правке фото; импорт сохраняет дату из файла.
  DateTime get updatedAt => storedUpdatedAt ?? createdAt;

  ProductCard({
    required this.name,
    required this.modeIndex,
    required this.values,
    String? shape,
    String? entry,
    this.material = kFactoryM704Snapshot,
    this.dustType = 'Ручной ввод',
    this.dustNorm,
    this.workMode = WorkMode.pulse,
    this.dpAllowed = kDefaultDpAllowed,
    this.gasTemperature,
    this.aggressive = false,
    this.constructionC = kDefaultConstructionC,
    this.photos = const [],
    this.comment,
    String? id,
    int? sourceFormatVersion,
    Map<String, dynamic>? extra,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : storedUpdatedAt = updatedAt,
        shape = shape ?? _shapeNameForModeIndex[modeIndex],
        entry = entry ?? _entryForModeIndex[modeIndex] ?? 'beta',
        id = id ?? _newCardId(),
        sourceFormatVersion = sourceFormatVersion ?? kFormatVersion,
        extra = extra ?? const {},
        createdAt = createdAt ?? DateTime.now();

  /// Копия с заменой полей (#80): перезапись/переименование карточки
  /// обязаны сохранять фото и комментарий — обход полей не зависит
  /// от памяти кодера (образец — #78).
  ProductCard copyWith({
    String? name,
    int? modeIndex,
    Map<String, double>? values,
    String? shape,
    String? entry,
    MaterialSnapshot? material,
    String? dustType,
    DustNormSnapshot? dustNorm,
    WorkMode? workMode,
    double? dpAllowed,
    double? gasTemperature,
    bool? aggressive,
    double? constructionC,
    List<String>? photos,
    String? comment,
    // #212: null в [comment] — «оставить прежний»; стереть комментарий
    // можно только явно этим флагом. Умолчание false — поведение прочих
    // вызовов copyWith не меняется.
    bool clearComment = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      ProductCard(
        name: name ?? this.name,
        modeIndex: modeIndex ?? this.modeIndex,
        values: values ?? this.values,
        shape: shape ?? this.shape,
        entry: entry ?? this.entry,
        material: material ?? this.material,
        dustType: dustType ?? this.dustType,
        dustNorm: dustNorm ?? this.dustNorm,
        workMode: workMode ?? this.workMode,
        dpAllowed: dpAllowed ?? this.dpAllowed,
        gasTemperature: gasTemperature ?? this.gasTemperature,
        aggressive: aggressive ?? this.aggressive,
        constructionC: constructionC ?? this.constructionC,
        photos: photos ?? this.photos,
        comment: clearComment ? null : (comment ?? this.comment),
        // Идентичность (#106) при копировании не меняется: переименование
        // и перезапись — та же карточка.
        id: id,
        sourceFormatVersion: sourceFormatVersion,
        extra: extra,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? storedUpdatedAt,
      );

  factory ProductCard.fromJson(Map<String, dynamic> j) => ProductCard(
        name: j['name'] as String,
        modeIndex: (j['modeIndex'] as num).toInt(),
        // Формат 1: shape/entry отсутствуют — конструктор выводит их
        // из modeIndex маппингом 0..3 (#63). Незнакомое значение shape
        // (карточка из будущей версии) сохраняется строкой как есть —
        // shapeEnum даст null, приложение не падает.
        shape: j['shape'] as String?,
        entry: j['entry'] as String?,
        values: (j['values'] as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toDouble())),
        material: j['material'] != null
            ? MaterialSnapshot.fromJson(j['material'] as Map<String, dynamic>)
            : kFactoryM704Snapshot,
        dustType: j['dustType'] as String? ?? 'Ручной ввод',
        dustNorm: DustNormSnapshot.tryFromJson(j['dustNorm']),
        workMode: (j['workMode'] as String?) == 'static'
            ? WorkMode.static_
            : WorkMode.pulse,
        dpAllowed: (j['dpAllowed'] as num?)?.toDouble() ?? kDefaultDpAllowed,
        gasTemperature: (j['gasTemperature'] as num?)?.toDouble(),
        aggressive: j['aggressive'] as bool? ?? false,
        constructionC: (j['constructionC'] as num?)?.toDouble() ??
            kDefaultConstructionC,
        photos: (j['photos'] as List?)?.cast<String>() ?? const [],
        comment: j['comment'] as String?,
        id: j['id'] as String?,
        sourceFormatVersion: (j['formatVersion'] as num?)?.toInt() ?? 1,
        extra: {
          for (final e in j.entries)
            if (!_knownKeys.contains(e.key)) e.key: e.value,
        },
        createdAt: j['createdAt'] != null
            ? DateTime.parse(j['createdAt'] as String)
            : null,
        // #193: нет ключа или он нечитаем — даты изменения нет, updatedAt
        // отдаёт createdAt; карточка из-за даты не теряется.
        updatedAt: j['updatedAt'] is String
            ? DateTime.tryParse(j['updatedAt'] as String)
            : null,
      );

  Map<String, dynamic> toJson() => {
        // #106: не ниже нашей версии (мы добавили id), но и не ниже
        // исходной — карточка из более новой версии остаётся собой.
        'formatVersion': math.max(kFormatVersion, sourceFormatVersion),
        'id': id,
        'name': name,
        'modeIndex': modeIndex,
        'shape': shape,
        'entry': entry,
        'values': values,
        'material': material.toJson(),
        'dustType': dustType,
        // Нет нормы — нет ключа: карточка прежнего формата его не
        // приобретает (#164).
        if (dustNorm != null) 'dustNorm': dustNorm!.toJson(),
        'workMode': workMode == WorkMode.static_ ? 'static' : 'pulse',
        'dpAllowed': dpAllowed,
        'gasTemperature': gasTemperature,
        'aggressive': aggressive,
        'constructionC': constructionC,
        // Пустой список не пишем — компактность JSON (образец #61).
        if (photos.isNotEmpty) 'photos': photos,
        'comment': comment,
        'createdAt': createdAt.toIso8601String(),
        // Нет даты изменения — нет ключа: карточка прежнего формата его
        // не приобретает (#193, образец dustNorm #164).
        if (storedUpdatedAt != null)
          'updatedAt': storedUpdatedAt!.toIso8601String(),
        // Незнакомые ключи исходного JSON — обратно (#106); столкновение
        // с известными отфильтровано ещё при чтении.
        ...extra,
      };
}

/// Значения для открытия карточки в расчётном экране (#80):
/// к полям ввода добавляются константа C и ΔP₀ на момент сохранения
/// (логика entryValuesForOpen истории, перенесена на карточку).
Map<String, double> cardValuesForOpen(ProductCard c) => {
      ...c.values,
      'constructionC': c.constructionC,
      'dpAllowed': c.dpAllowed,
      if (c.gasTemperature != null) 'gasTemperature': c.gasTemperature!,
    };
