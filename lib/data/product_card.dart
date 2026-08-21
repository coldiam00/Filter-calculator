/// Модель карточки продукта — единая сущность «Базы» (#80).
///
/// Карточка = размеры + условия задачи (снимок, как в истории #29) +
/// фото + доп. комментарий. Заменяет двойственность «история +
/// типоразмеры»: записи истории при обновлении удаляются, типоразмеры
/// мигрируют в карточки (см. card_migration.dart).
library;

import '../engine/calculator.dart' show WorkMode;
import 'material.dart';

/// Карточка продукта в «Базе».
class ProductCard {
  /// Версия формата сериализации карточки.
  static const kFormatVersion = 1;

  /// Название («ФВ-450 / завод «Север») — ключ, уникально.
  final String name;

  /// Индекс вкладки-режима (kModes): 0..3.
  final int modeIndex;

  /// Значения полей режима (размеры, β/A, толщина, k_eff, зазор, расход…).
  /// ΔP₀/температура/C — отдельными полями (как в схеме истории #29).
  final Map<String, double> values;

  /// Снимок материала на момент сохранения.
  final MaterialSnapshot material;

  /// Тип пыли (имя из справочника); «Ручной ввод» — без нормы.
  final String dustType;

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

  ProductCard({
    required this.name,
    required this.modeIndex,
    required this.values,
    this.material = kFactoryM704Snapshot,
    this.dustType = 'Ручной ввод',
    this.workMode = WorkMode.pulse,
    this.dpAllowed = 150,
    this.gasTemperature,
    this.aggressive = false,
    this.constructionC = 135,
    this.photos = const [],
    this.comment,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  /// Копия с заменой полей (#80): перезапись/переименование карточки
  /// обязаны сохранять фото и комментарий — обход полей не зависит
  /// от памяти кодера (образец — #78).
  ProductCard copyWith({
    String? name,
    int? modeIndex,
    Map<String, double>? values,
    MaterialSnapshot? material,
    String? dustType,
    WorkMode? workMode,
    double? dpAllowed,
    double? gasTemperature,
    bool? aggressive,
    double? constructionC,
    List<String>? photos,
    String? comment,
    DateTime? createdAt,
  }) =>
      ProductCard(
        name: name ?? this.name,
        modeIndex: modeIndex ?? this.modeIndex,
        values: values ?? this.values,
        material: material ?? this.material,
        dustType: dustType ?? this.dustType,
        workMode: workMode ?? this.workMode,
        dpAllowed: dpAllowed ?? this.dpAllowed,
        gasTemperature: gasTemperature ?? this.gasTemperature,
        aggressive: aggressive ?? this.aggressive,
        constructionC: constructionC ?? this.constructionC,
        photos: photos ?? this.photos,
        comment: comment ?? this.comment,
        createdAt: createdAt ?? this.createdAt,
      );

  factory ProductCard.fromJson(Map<String, dynamic> j) => ProductCard(
        name: j['name'] as String,
        modeIndex: (j['modeIndex'] as num).toInt(),
        values: (j['values'] as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toDouble())),
        material: j['material'] != null
            ? MaterialSnapshot.fromJson(j['material'] as Map<String, dynamic>)
            : kFactoryM704Snapshot,
        dustType: j['dustType'] as String? ?? 'Ручной ввод',
        workMode: (j['workMode'] as String?) == 'static'
            ? WorkMode.static_
            : WorkMode.pulse,
        dpAllowed: (j['dpAllowed'] as num?)?.toDouble() ?? 150,
        gasTemperature: (j['gasTemperature'] as num?)?.toDouble(),
        aggressive: j['aggressive'] as bool? ?? false,
        constructionC: (j['constructionC'] as num?)?.toDouble() ?? 135,
        photos: (j['photos'] as List?)?.cast<String>() ?? const [],
        comment: j['comment'] as String?,
        createdAt: j['createdAt'] != null
            ? DateTime.parse(j['createdAt'] as String)
            : null,
      );

  Map<String, dynamic> toJson() => {
        'formatVersion': kFormatVersion,
        'name': name,
        'modeIndex': modeIndex,
        'values': values,
        'material': material.toJson(),
        'dustType': dustType,
        'workMode': workMode == WorkMode.static_ ? 'static' : 'pulse',
        'dpAllowed': dpAllowed,
        'gasTemperature': gasTemperature,
        'aggressive': aggressive,
        'constructionC': constructionC,
        // Пустой список не пишем — компактность JSON (образец #61).
        if (photos.isNotEmpty) 'photos': photos,
        'comment': comment,
        'createdAt': createdAt.toIso8601String(),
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
