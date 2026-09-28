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
  /// предварительное значение (жёлтый значок); null — «не указано»:
  /// новая запись из файла без метки (#159). Умолчание конструктора —
  /// provisional: null появляется только из импорта.
  ProvenanceMark? provenance;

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
        // null — «не указано» (#159); ProvenanceMark.fromJson(null) упал бы.
        provenance: j['provenance'] == null
            ? null
            : ProvenanceMark.fromJson(j['provenance']),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'character': character,
        'vNorm': vNorm,
        'note': note,
        'provenance': provenance?.toJson(),
      };

  DustType copy() => DustType.fromJson(toJson());

  /// Норма с меткой — то, что уезжает в карточку (#164).
  DustNormSnapshot normSnapshot() =>
      DustNormSnapshot(vNorm: vNorm, provenance: provenance);
}

/// Норма скорости по пыли, записанная в карточку (#164): число, которым
/// считал экран, и его метка — «метка оттуда же, откуда число» (#89).
/// Метка null — «не указано» (#159). Запасной нормы здесь не бывает:
/// у карточки, считавшей по запасной, нормы нет вовсе.
class DustNormSnapshot {
  final double vNorm;
  final ProvenanceMark? provenance;

  const DustNormSnapshot({required this.vNorm, this.provenance});

  /// null — значение не разбирается как норма (не объект, нет числа
  /// vNorm): карточка читается как без нормы, чтение базы не падает
  /// (#87, #106).
  static DustNormSnapshot? tryFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final v = json['vNorm'];
    if (v is! num) return null;
    final p = json['provenance'];
    return DustNormSnapshot(
      vNorm: v.toDouble(),
      provenance: p is String || p is Map<String, dynamic>
          ? ProvenanceMark.fromJson(p)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'vNorm': vNorm,
        'provenance': provenance?.toJson(),
      };

  @override
  bool operator ==(Object other) =>
      other is DustNormSnapshot &&
      other.vNorm == vNorm &&
      other.provenance == provenance;

  @override
  int get hashCode => Object.hash(vNorm, provenance);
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

/// Метка достоверности записи [incoming], пришедшей со стороны (импорт
/// Excel; дальше — форма редактирования, #166), — одна на запись (#159).
/// Правило то же, что у материалов ([resolveMaterialProvenance]), но
/// сравнивается только норма vNorm: характер и примечание метку не
/// трогают.
///
///  - запись [existing] есть, vNorm изменилась → provisional без объекта
///    и даты, что бы ни было заявлено в [declared];
///  - заявлено → заявленная метка;
///  - запись есть, vNorm та же → прежняя метка;
///  - записи нет → null («не указано»).
ProvenanceMark? resolveDustProvenance(
  DustType incoming, {
  DustType? existing,
  ProvenanceMark? declared,
}) {
  if (existing != null && existing.vNorm != incoming.vNorm) {
    return const ProvenanceMark(Provenance.provisional);
  }
  return declared ?? existing?.provenance;
}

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
