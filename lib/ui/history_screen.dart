import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/history_store.dart';

/// Экран истории сохранённых расчётов.
class HistoryScreen extends StatefulWidget {
  /// Открытие записи: переключает на вкладку режима с её значениями.
  final void Function(int modeIndex, Map<String, double> values) onOpen;

  const HistoryScreen({super.key, required this.onOpen});

  @override
  State<HistoryScreen> createState() => HistoryScreenState();
}

class HistoryScreenState extends State<HistoryScreen> {
  final _store = HistoryStore();
  List<HistoryEntry> _items = [];
  bool _loading = true;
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
    return Column(children: [
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: _items.length,
          itemBuilder: (ctx, i) {
            final e = _items[i];
            return Dismissible(
              key: ValueKey(e.id),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 16),
                color: Colors.red.shade100,
                child: const Icon(Icons.delete_outline, color: Colors.red),
              ),
              onDismissed: (_) => _remove(e),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.calculate_outlined),
                  title: Text(e.displayTitle),
                  subtitle: Text(
                      '${e.modeTitle}\n${e.summary} · ${_dateFmt.format(e.createdAt)}'),
                  isThreeLine: true,
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _remove(e),
                  ),
                  onTap: () => widget.onOpen(e.modeIndex, e.values),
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
