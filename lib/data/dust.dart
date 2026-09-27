/// Модель справочника пыли — Excel 4.11, лист «Пыль».
///
/// Скорость фильтрации — свойство ПРОЦЕССА, а не полотна: одно и то же
/// полотно в порошковой окраске и в сварочном дыму требует скоростей,
/// различающихся вдвое.
library;

import '../engine/calculator.dart' show kDustNormFallback;
import 'material.dart' show Provenance, ProvenanceMark;

/// Тип пыли / процесс — запись справочника.
class DustType {
  /// Процесс / пыль — ключ, уникален.
  String name;

  /// Характер пыли (справочно).
  String character;

  /// Норма скорости фильтрации v_норма, м/мин.
  /// Применяется ТОЛЬКО в импульсном режиме (в статическом лимит — по ΔP₀).
  double vNorm;

  /// Примечание (источник нормы и т.п.).
  String? note;

  /// Метка достоверности нормы: passport — документированный источник
  /// (сварка/резка: Camfil, PORVOO — источники в [note]); provisional —
  /// предварительное значение (жёлтый значок).
  ProvenanceMark provenance;

  DustType({
    required this.name,
    required this.character,
    required this.vNorm,
    this.note,
    this.provenance = const ProvenanceMark(Provenance.provisional),
  });

  factory DustType.fromJson(Map<String, dynamic> j) => DustType(
        name: j['name'] as String,
        character: j['character'] as String,
        vNorm: (j['vNorm'] as num).toDouble(),
        note: j['note'] as String?,
        provenance: ProvenanceMark.fromJson(j['provenance']),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'character': character,
        'vNorm': vNorm,
        'note': note,
        'provenance': provenance.toJson(),
      };

  DustType copy() => DustType.fromJson(toJson());
}

/// Запись типа пыли [name] — та самая, из которой [dustNormOr] берёт
/// норму; null — тип не задан или его нет в справочнике. Одна точка
/// поиска: метка нормы в отчёте (#89) берётся оттуда же, откуда число.
DustType? findDustType(Iterable<DustType> types, String? name) {
  if (name == null) return null;
  final key = normalizeDustName(name);
  for (final d in types) {
    if (normalizeDustName(d.name) == key) return d;
  }
  return null;
}

/// Норма скорости для типа пыли [name]; неизвестный/незаданный тип →
/// запасная норма [kDustNormFallback].
double dustNormOr(Iterable<DustType> types, String? name) =>
    findDustType(types, name)?.vNorm ?? kDustNormFallback;

/// Нормализация имени для проверки дублей.
String normalizeDustName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Валидация записи справочника пыли.
///
/// Жёсткая (блокирует сохранение): name непустое и уникальное без учёта
/// регистра и пробелов; 0.2 ≤ vNorm ≤ 3.0.
///
/// [nameTaken] — проверка дубля имени (после [normalizeDustName]).
({List<String> errors, List<String> warnings}) validateDustType(
  DustType d, {
  required bool Function(String normalizedName) nameTaken,
}) {
  final errors = <String>[];

  final normalized = normalizeDustName(d.name);
  if (normalized.isEmpty) {
    errors.add('Укажите название типа пыли');
  } else if (nameTaken(normalized)) {
    errors.add('Тип пыли «${d.name.trim()}» уже есть в справочнике');
  }
  if (d.vNorm.isNaN || d.vNorm.isInfinite) {
    // #104: NaN проходит диапазонную проверку молча, а jsonEncode(NaN)
    // бросает при сохранении — запись портит хранилище.
    errors.add('v_норма: нечисловое значение (NaN/бесконечность)');
  } else if (d.vNorm < 0.2 || d.vNorm > 3.0) {
    errors.add('v_норма вне диапазона 0.2–3.0 м/мин');
  }

  return (errors: errors, warnings: const <String>[]);
}
