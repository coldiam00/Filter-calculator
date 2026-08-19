import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/history_store.dart';

/// Экран истории сохранённых расчётов (#29: поиск по имени,
/// «создать на основе» с условиями, бейдж мигрированных записей 1.x).
class HistoryScreen extends StatefulWidget {
  /// «Создать на основе»: открывает расчёт с предзаполненными
  /// значениями записи, включая условия (#29).
  final void Function(HistoryEntry entry) onOpen;

  const HistoryScreen({super.key, required this.onOpen});

  @override
  State<HistoryScreen> createState() => HistoryScreenState();
}

class HistoryScreenState extends State<HistoryScreen> {
  final _store = HistoryStore();
  List<HistoryEntry> _items = [];
  bool _loading = true;
  String _search = '';
  static final _dateFmt = DateFormat('dd.MM.yyyy HH:mm');

  @override
  void initState() {
    super.initState();
    reload();
  }

  /// Публичная перезагрузка — вызывается при открытии вкладки.
  Future<void> reload() async {
    final items = await _store.load();
    if (mounted) {
      setState(() {
        _items = items;
        _loading = false;
      });
    }
  }

  /// Поиск по имени (и названию режима) — регистронезависимо (#29).
  List<HistoryEntry> get _visible {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _items;
    return _items
        .where((e) =>
            e.name.toLowerCase().contains(q) ||
            e.modeTitle.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _remove(HistoryEntry e) async {
    await _store.remove(e.id);
    await reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Удалено'), duration: Duration(seconds: 1)),
      );
    }
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить историю?'),
        content: const Text('Все сохранённые расчёты будут удалены.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Очистить')),
        ],
      ),
    );
    if (ok == true) {
      await _store.clear();
      await reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.history, size: 64, color: Theme.of(context).hintColor),
          const SizedBox(height: 12),
          const Text('История пуста'),
          const SizedBox(height: 4),
          Text('Сохраняйте расчёты кнопкой «Сохранить»',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
    }
    final items = _visible;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Поиск по имени',
            isDense: true,
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
      ),
      Expanded(
        child: items.isEmpty
            ? const Center(child: Text('Ничего не найдено'))
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                itemBuilder: (ctx, i) {
                  final e = items[i];
                  return Dismissible(
                    key: ValueKey(e.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 16),
                      color: Colors.red.shade100,
                      child:
                          const Icon(Icons.delete_outline, color: Colors.red),
                    ),
                    onDismissed: (_) => _remove(e),
                    child: Card(
                      child: ListTile(
                        leading: const Icon(Icons.calculate_outlined),
                        title: Row(children: [
                          Expanded(child: Text(e.displayTitle)),
                          if (e.legacy)
                            Tooltip(
                              message: 'Запись мигрирована из версии 1.x: '
                                  'материал М704, импульсный режим, ΔP₀ 150, C 135',
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Theme.of(ctx)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text('расчёт версии 1.x',
                                    style:
                                        Theme.of(ctx).textTheme.labelSmall),
                              ),
                            ),
                        ]),
                        subtitle: Text(
                            '${e.modeTitle}\n${e.summary} · ${_dateFmt.format(e.createdAt)}'),
                        isThreeLine: true,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            icon: const Icon(Icons.open_in_new),
                            tooltip: 'Создать на основе',
                            onPressed: () => widget.onOpen(e),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _remove(e),
                          ),
                        ]),
                        onTap: () => widget.onOpen(e),
                      ),
                    ),
                  );
                },
              ),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: OutlinedButton.icon(
            onPressed: _clearAll,
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('Очистить историю'),
          ),
        ),
      ),
    ]);
  }
}
