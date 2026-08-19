import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/calculator.dart' show WorkMode;
import 'material.dart';

/// Одна сохранённая запись истории расчёта.
///
/// Схема 2 (#29): снимок условий на момент расчёта — материал, тип пыли,
/// режим работы, ΔP₀, температура, среда, типоразмер и константа C
/// (иначе калибратор #26 переписывал бы старые расчёты при открытии).
/// Записи 1.1.0 (без новых полей) мигрируются при загрузке: материал —
/// заводской М704, режим pulse, пыль «Ручной ввод», ΔP₀ = 150, C = 135;
/// удалённые поля vTarget/vMax/radialTolerance выбрасываются, capsHeight = 0
/// остаётся 0; такие записи помечены [legacy] («расчёт версии 1.x»).
class HistoryEntry {
  /// Версия схемы сериализации (#29).
  static const kSchemaVersion = 2;

  /// Ключи значений 1.1.0, выбрасываемые при миграции (#21 их убрал).
  static const _droppedValueKeys = {'vTarget', 'vMax', 'radialTolerance'};

  final String id;
  final DateTime createdAt;

  /// Имя, заданное пользователем (объект, классификация фильтра).
  final String name;
  final String modeTitle;
  final int modeIndex;
  final Map<String, double> values;

  /// Снимок материала на момент расчёта.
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

  /// Имя типоразмера из библиотеки, если был выбран.
  final String? sizeName;

  /// Константа конструкции C на момент расчёта, Па на м/мин.
  final double constructionC;

  /// true — запись мигрирована из 1.1.0 (бейдж «расчёт версии 1.x»).
  final bool legacy;

  HistoryEntry({
    required this.id,
    required this.createdAt,
    this.name = '',
    required this.modeTitle,
    required this.modeIndex,
    required this.values,
    this.material = kFactoryM704Snapshot,
    this.dustType = 'Ручной ввод',
    this.workMode = WorkMode.pulse,
    this.dpAllowed = 150,
    this.gasTemperature,
    this.aggressive = false,
    this.sizeName,
    this.constructionC = 135,
    this.legacy = false,
  });

  Map<String, dynamic> toJson() => {
        'schemaVersion': kSchemaVersion,
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'name': name,
        'modeTitle': modeTitle,
        'modeIndex': modeIndex,
        'values': values,
        'material': material.toJson(),
        'dustType': dustType,
        'workMode': workMode == WorkMode.static_ ? 'static' : 'pulse',
        'dpAllowed': dpAllowed,
        'gasTemperature': gasTemperature,
        'aggressive': aggressive,
        'sizeName': sizeName,
        'constructionC': constructionC,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> j) {
    final version = (j['schemaVersion'] as num?)?.toInt() ?? 1;
    final values = (j['values'] as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, (v as num).toDouble()));
    // Миграция 1.1.0: удалённые из ядра 2.0 поля выбрасываются.
    values.removeWhere((k, _) => _droppedValueKeys.contains(k));
    final wm = j['workMode'] as String?;
    return HistoryEntry(
      id: j['id'] as String,
      createdAt: DateTime.parse(j['createdAt'] as String),
      name: j['name'] as String? ?? '',
      modeTitle: j['modeTitle'] as String,
      modeIndex: j['modeIndex'] as int,
      values: values,
      material: j['material'] != null
          ? MaterialSnapshot.fromJson(j['material'] as Map<String, dynamic>)
          : kFactoryM704Snapshot,
      dustType: j['dustType'] as String? ?? 'Ручной ввод',
      workMode: (wm == 'static' || wm == 'static_')
          ? WorkMode.static_
          : WorkMode.pulse,
      dpAllowed: (j['dpAllowed'] as num?)?.toDouble() ?? 150,
      gasTemperature: (j['gasTemperature'] as num?)?.toDouble(),
      aggressive: j['aggressive'] as bool? ?? false,
      sizeName: j['sizeName'] as String?,
      constructionC: (j['constructionC'] as num?)?.toDouble() ?? 135,
      legacy: version < kSchemaVersion,
    );
  }

  /// Заголовок для списка: имя, если задано, иначе режим.
  String get displayTitle => name.isNotEmpty ? name : modeTitle;

  /// Краткая сводка для списка: ключевые размеры.
  String get summary {
    String f(String key, String unit) {
      final v = values[key];
      return v == null ? '' : '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1)} $unit';
    }

    final parts = <String>[
      if (values.containsKey('height')) 'L ${f('height', 'мм')}',
      if (values.containsKey('dOut')) '⌀ ${f('dOut', 'мм')}',
      if (values.containsKey('dOutBottom'))
        '⌀ ${f('dOutTop', '')}/${f('dOutBottom', 'мм')}',
      if (values.containsKey('flow')) 'Q ${f('flow', 'м³/ч')}',
    ];
    return parts.join(' · ');
  }
}

/// Значения для открытия записи истории в расчётном экране (#29):
/// к полям ввода добавляются константа C и ΔP₀ на момент расчёта.
Map<String, double> entryValuesForOpen(HistoryEntry e) => {
      ...e.values,
      'constructionC': e.constructionC,
      'dpAllowed': e.dpAllowed,
      if (e.gasTemperature != null) 'gasTemperature': e.gasTemperature!,
    };

/// Хранилище истории на shared_preferences (JSON, офлайн).
class HistoryStore {
  static const _key = 'calc_history_v1';
  static const _maxEntries = 100;

  Future<List<HistoryEntry>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => HistoryEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> add(HistoryEntry entry) async {
    final items = await load();
    items.insert(0, entry);
    if (items.length > _maxEntries) items.removeRange(_maxEntries, items.length);
    await _save(items);
  }

  Future<void> remove(String id) async {
    final items = await load();
    items.removeWhere((e) => e.id == id);
    await _save(items);
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }

  Future<void> _save(List<HistoryEntry> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(items.map((e) => e.toJson()).toList()));
  }
}
