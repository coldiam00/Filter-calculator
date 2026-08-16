import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Одна сохранённая запись истории расчёта.
class HistoryEntry {
  final String id;
  final DateTime createdAt;

  /// Имя, заданное пользователем (объект, классификация фильтра).
  final String name;
  final String modeTitle;
  final int modeIndex;
  final Map<String, double> values;

  const HistoryEntry({
    required this.id,
    required this.createdAt,
    this.name = '',
    required this.modeTitle,
    required this.modeIndex,
    required this.values,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'name': name,
        'modeTitle': modeTitle,
        'modeIndex': modeIndex,
        'values': values,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: j['id'] as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
        name: j['name'] as String? ?? '',
        modeTitle: j['modeTitle'] as String,
        modeIndex: j['modeIndex'] as int,
        values: (j['values'] as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toDouble())),
      );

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
