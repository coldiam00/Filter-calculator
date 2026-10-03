import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/catalog_store.dart';
import '../data/data_backups.dart';
import '../data/size_photo_store.dart';

/// «Настройки» → «Резервные копии» (#193, раздел A): список копий,
/// сделанных перед импортом (дата, что импортировалось), и
/// «Восстановить» с подтверждением. Восстановление само сначала делает
/// копию текущего состояния.
class BackupsScreen extends StatefulWidget {
  final DataBackups backups;

  /// Хранилища, рабочие файлы которых могут быть в копии: после
  /// восстановления перечитываются (база, материалы, пыль).
  final List<CatalogStore<Object?>> stores;

  /// Снимки карточек: восстановление возвращает перенесённые в копию.
  final SizePhotoStore? photos;

  const BackupsScreen({
    super.key,
    required this.backups,
    required this.stores,
    this.photos,
  });

  @override
  State<BackupsScreen> createState() => _BackupsScreenState();
}

class _BackupsScreenState extends State<BackupsScreen> {
  static final _dateFmt = DateFormat('dd.MM.yyyy HH:mm:ss');
  late Future<List<BackupEntry>> _list;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _list = widget.backups.list();
  }

  void _refresh() {
    final list = widget.backups.list();
    setState(() {
      _list = list;
    });
  }

  /// Что вернёт восстановление — словами.
  static String _subject(BackupEntry e) {
    final parts = <String>[
      if (e.files.containsKey('cards.json')) 'базу карточек',
      if (e.files.containsKey('materials.json')) 'справочник материалов',
      if (e.files.containsKey('dust.json')) 'справочник пыли',
    ];
    return parts.isEmpty ? 'данные' : parts.join(', ');
  }

  Future<void> _restore(BackupEntry e) async {
    final when = _dateFmt.format(e.createdAt);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Восстановить резервную копию?'),
        content: Text('${_subject(e)[0].toUpperCase()}'
            '${_subject(e).substring(1)} вернётся к состоянию на $when '
            '(«${e.label}»).\n\n'
            'Текущее состояние сначала будет сохранено отдельной '
            'резервной копией — восстановление тоже можно отменить.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Восстановить')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    String message;
    try {
      await widget.backups
          .restore(e, photosDir: await widget.photos?.dir());
      for (final s in widget.stores) {
        final name =
            (await s.workingFile()).path.split(RegExp(r'[\\/]')).last;
        if (e.files.containsKey(name)) await s.load();
      }
      message = 'Восстановлено состояние на $when. Прежнее состояние '
          'сохранено в резервной копии.';
    } on BackupException catch (err) {
      message = err.message;
    } catch (err) {
      message = 'Не удалось восстановить резервную копию: $err';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _refresh();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(message), duration: const Duration(seconds: 6)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Резервные копии')),
      body: FutureBuilder<List<BackupEntry>>(
        future: _list,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snap.data ?? const <BackupEntry>[];
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(
              'Копия делается автоматически перед каждым импортом карточек '
              'и справочников. Хранятся последние $kBackupsKeep.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (snap.hasError)
              Text('Список не прочитался: ${snap.error}',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
            if (items.isEmpty && !snap.hasError)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Text('Резервных копий пока нет.',
                    textAlign: TextAlign.center),
              ),
            for (final e in items)
              Card(
                child: ListTile(
                  title: Text(_dateFmt.format(e.createdAt)),
                  subtitle: Text(e.photos.isEmpty
                      ? e.label
                      : '${e.label}\nСнимков в копии: ${e.photos.length}'),
                  isThreeLine: e.photos.isNotEmpty,
                  trailing: TextButton(
                    onPressed: _busy ? null : () => _restore(e),
                    child: const Text('Восстановить'),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
