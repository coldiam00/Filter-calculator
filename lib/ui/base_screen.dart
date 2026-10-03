import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/card_exchange.dart';
import '../data/catalog_store.dart';
import '../data/data_backups.dart';
import '../data/device_name.dart';
import '../data/product_card.dart';
import '../data/size_photo_store.dart';
import '../engine/calculator.dart';
import '../share/export_file_name.dart';
import '../share/file_delivery.dart';
import 'fields.dart';
import 'not_in_file_screen.dart';

/// Экран «База» (#80): список карточек продукта с миниатюрами фото.
/// Заменяет вкладку «История»: открытие карточки восстанавливает расчёт
/// целиком, удаление — с подтверждением и чисткой файлов фото.
class BaseScreen extends StatefulWidget {
  final CatalogStore<ProductCard> cards;
  final SizePhotoStore photos;

  /// Открыть карточку в расчётном экране её режима.
  final void Function(ProductCard card) onOpen;

  /// Резервные копии перед импортом (#193); null — рядом с рабочим
  /// файлом базы (в продакшне это папка данных приложения).
  final DataBackups? backups;

  const BaseScreen({
    super.key,
    required this.cards,
    required this.photos,
    required this.onOpen,
    this.backups,
  });

  @override
  State<BaseScreen> createState() => BaseScreenState();
}

class BaseScreenState extends State<BaseScreen> {
  /// Текст поиска (#191): живёт в состоянии экрана, а не в самом поле.
  /// Поле пересоздаётся (пустая база показывает заглушку без него), но
  /// контроллер — тот же, и фильтр читает его же: поле и фильтр не
  /// расходятся ни в каком состоянии.
  final _search = TextEditingController();
  static final _dateFmt = DateFormat('dd.MM.yyyy HH:mm');

  DataBackups get _backups =>
      widget.backups ?? DataBackups.besideFile(widget.cards.workingFile);

  @override
  void initState() {
    super.initState();
    widget.cards.addListener(_onChanged);
    _search.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    widget.cards.removeListener(_onChanged);
    _search.dispose();
    super.dispose();
  }

  void _onChanged() {
    // #191: база опустела — искать нечего, поиск сбрасывается: новая
    // карточка должна быть видна сразу, а не прятаться за старым запросом.
    if (widget.cards.items.isEmpty && _search.text.isNotEmpty) {
      _search.clear(); // перерисовка — через _onSearchChanged
      return;
    }
    if (mounted) setState(() {});
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  /// Публичная перезагрузка — вызывается при открытии вкладки (#13).
  void reload() => _onChanged();

  /// Экспорт всей базы в файл обмена (#106 ч.2): видимые карточки
  /// (скрытые не выгружаются) + только их снимки. Архив пишется во
  /// временный каталог и сразу уходит в «Поделиться» (Windows — сразу в
  /// «Сохранить как», #189) — атомарность там ничего не защищает, обрыв =
  /// неудавшийся экспорт.
  Future<void> _exportBase() async {
    try {
      final cards = widget.cards.items;
      final photoPaths = <String>[];
      for (final c in cards) {
        for (final p in c.photos) {
          final f = await widget.photos.fileFor(p);
          if (f.existsSync()) photoPaths.add(f.path);
        }
      }
      final bytes = await compute(buildExchangeArchiveScopedTask, (
        <Map<String, dynamic>>[for (final c in cards) c.toJson()],
        photoPaths,
        // #193: откуда и когда файл — в manifest.json.
        ExchangeSource(device: currentDeviceName, exportedAt: DateTime.now()),
        // #201: выгружена вся база — на приёмнике есть смысл в «есть
        // здесь, нет в файле».
        ExchangeScope.base,
      ));
      final delivery = await deliverFile(
          bytes: bytes,
          // #193: имя говорит, откуда и когда файл.
          fileName: exportFileName('база', kExchangeFileExtension),
          shareText: 'База карточек (${cards.length})');
      if (mounted) showFileDeliveryResult(context, delivery);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка экспорта: $e')));
      }
    }
  }

  /// Импорт базы из файла обмена (#106 ч.2). Выбор — FileType.any:
  /// FileType.custom с неизвестным системе расширением на Android не
  /// открывает диалог вовсе (file_picker FileUtils/FilePickerPlugin),
  /// а чужой файл всё равно отбивает валидация по manifest.json.
  Future<void> _importBase() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Импорт карточек',
      type: FileType.any,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    try {
      final f = picked.files.first;
      // #113: file_picker может вернуть запись без байтов и без пути —
      // тогда `f.path!` давал «Null check operator used on a null value».
      if (f.bytes == null && f.path == null) {
        throw const FormatException('Не удалось прочитать выбранный файл');
      }
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      final bundle = await compute(parseExchangeArchive, bytes);
      if (!mounted) return;
      // #193: откуда файл — до всякого изменения базы.
      if (await _confirmImport(bundle) != true || !mounted) return;
      // #193: страховка до всякой записи; не создалась — импорта нет.
      final backup = await backupBeforeImport(widget.cards, _backups,
          what: BackupWhat.cards,
          label: bundle.source.isEmpty
              ? 'Импорт карточек (.fcards)'
              : 'Импорт карточек (.fcards), ${sourceText(bundle.source)}');
      final photosDir = await widget.photos.dir();
      // #201: какие карточки были здесь до импорта — «нет в файле»
      // считается только по ним (копии из файла — не «здешние»).
      final idsBefore = {for (final c in widget.cards.items) c.id};
      // #201: «Применить ко всем оставшимся: оставлять более новую».
      var applyNewerToAll = false;
      final report = await mergeCardExchange(
        store: widget.cards,
        photosDir: photosDir,
        bundle: bundle,
        resolveConflict: (existing, incoming) async {
          final answer = await _askConflict(existing, incoming);
          if (answer == null) return CardConflictChoice.keepOwn;
          applyNewerToAll = answer.applyToAll;
          return answer.choice;
        },
        applyNewerToAll: () => applyNewerToAll,
      );
      // Снимки заменённых карточек — в ту же копию, не в корзину.
      await _backups.stashPhotos(backup, photosDir, report.evictedPhotos);
      final notInFile = cardsNotInFile(
          items: widget.cards.items, existedBefore: idsBefore, bundle: bundle);
      if (mounted) _showImportResult(report, notInFile, bundle.source);
    } on BackupException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.message), duration: const Duration(seconds: 8)));
      }
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка импорта: ${e.message}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка импорта: $e')));
      }
    }
  }

  /// «в файле с „ПК“» (#201); устройство не указано — «в файле».
  static String _fileText(ExchangeSource source) =>
      source.device == null ? 'в файле' : 'в файле с „${source.device}“';

  /// Итог импорта. Для файла всей базы (#201) — ещё строка «На этом
  /// устройстве есть N карточек, которых нет в файле…» с «Посмотреть».
  /// Не модальное окно: на компьютере (главная база, #174) при импорте
  /// базы телефона это обычная ситуация. Снекбар с действием не исчезает
  /// сам — его закрывают крестиком или следующим сообщением.
  void _showImportResult(CardImportReport report, List<ProductCard> notInFile,
      ExchangeSource source) {
    final summary = 'Импорт: ${report.summary()}';
    // Итог прошлого импорта мог остаться на экране (снекбар с действием
    // не исчезает сам) — новый итог не ждёт его за ним в очереди.
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (notInFile.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(summary)));
      return;
    }
    final ids = {for (final c in notInFile) c.id};
    messenger.showSnackBar(SnackBar(
      content: Text('$summary\n'
          '${notInFileLine(notInFile.length, _fileText(source))}'),
      action: SnackBarAction(
          label: 'Посмотреть', onPressed: () => _reviewNotInFile(ids, source)),
      showCloseIcon: true,
    ));
  }

  /// «Посмотреть» (#201): список карточек, которых нет в файле; отмеченные
  /// удаляются только после подтверждения и резервной копии.
  Future<void> _reviewNotInFile(Set<String> ids, ExchangeSource source) async {
    // Снекбар живёт дольше экрана: вкладку могли закрыть.
    if (!mounted) return;
    // Между импортом и нажатием карточки могли удалить или изменить —
    // список строится по текущей базе.
    final cards = [
      for (final c in widget.cards.items)
        if (ids.contains(c.id)) c,
    ];
    if (cards.isEmpty) return;
    final fileText = _fileText(source);
    final marked = await Navigator.of(context).push<Set<String>>(
        MaterialPageRoute(
            builder: (_) =>
                NotInFileScreen(cards: cards, fileText: fileText)));
    if (marked == null || marked.isEmpty || !mounted) return;
    try {
      await deleteCardsWithBackup(
        store: widget.cards,
        backups: _backups,
        photosDir: await widget.photos.dir(),
        ids: marked,
        label: 'Удаление карточек, которых нет $fileText '
            '(${marked.length})',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Удалено: ${cardsAccusative(marked.length)}. '
                'Резервная копия — в «Настройках».')));
      }
    } on BackupException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.message), duration: const Duration(seconds: 8)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось удалить карточки: $e')));
      }
    }
  }

  /// Подтверждение импорта (#193): откуда файл и сколько в нём карточек;
  /// перед импортом делается резервная копия базы.
  Future<bool?> _confirmImport(CardExchangeBundle bundle) {
    final source = bundle.source;
    final origin = source.isEmpty
        ? 'Файл прежней версии: устройство и время выгрузки в нём не '
            'указаны.'
        : '${_capitalize(sourceText(source))}.';
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Импорт карточек'),
        content: Text('$origin\n'
            'Карточек в файле: ${bundle.cards.length}.\n\n'
            'Перед импортом будет сделана резервная копия базы — '
            'её можно восстановить в «Настройках».'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Импортировать'),
          ),
        ],
      ),
    );
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// Конфликт «тот же id, содержимое отличается» (#106 ч.2, #193): обе
  /// даты изменения, более новая версия помечена, кнопка по умолчанию
  /// (выделенная, с фокусом — Enter) — оставить более новую. Галочка
  /// «Применить ко всем оставшимся: оставлять более новую» (#201) —
  /// остальные конфликты этого импорта решаются без вопросов.
  Future<({CardConflictChoice choice, bool applyToAll})?> _askConflict(
      ProductCard existing, ProductCard incoming) {
    final fmt = DateFormat('dd.MM.yyyy HH:mm');
    final preferred = defaultConflictChoice(existing, incoming);
    final incomingNewer = preferred == CardConflictChoice.replace;
    final ownNewer = existing.updatedAt.isAfter(incoming.updatedAt);
    var applyToAll = false;
    Widget choice(BuildContext ctx, CardConflictChoice c, String label) {
      void onPressed() =>
          Navigator.pop(ctx, (choice: c, applyToAll: applyToAll));
      return c == preferred
          ? FilledButton(
              autofocus: true, onPressed: onPressed, child: Text(label))
          : TextButton(onPressed: onPressed, child: Text(label));
    }

    return showDialog<({CardConflictChoice choice, bool applyToAll})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('«${existing.name}»: разные версии'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Карточка с тем же идентификатором уже есть, но '
                'содержимое отличается.\n\n'
                'На этом устройстве: изменена '
                '${fmt.format(existing.updatedAt)}'
                '${ownNewer ? ' — новее' : ''}\n'
                'В файле: изменена ${fmt.format(incoming.updatedAt)}'
                '${incomingNewer ? ' — новее' : ''}'),
            const SizedBox(height: 8),
            StatefulBuilder(
              builder: (ctx, setInner) => CheckboxListTile(
                value: applyToAll,
                onChanged: (v) => setInner(() => applyToAll = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'Применить ко всем оставшимся: оставлять более новую'),
              ),
            ),
          ],
        ),
        actions: [
          choice(ctx, CardConflictChoice.keepOwn, 'Оставить свою'),
          choice(ctx, CardConflictChoice.addCopy, 'Добавить копией'),
          choice(ctx, CardConflictChoice.replace, 'Заменить'),
        ],
      ),
    );
  }

  /// Поиск по имени и комментарию — регистронезависимо (образец #29).
  List<ProductCard> get _visible {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return widget.cards.items;
    return widget.cards.items
        .where((c) =>
            c.name.toLowerCase().contains(q) ||
            (c.comment?.toLowerCase().contains(q) ?? false))
        .toList();
  }

  /// Краткая сводка размеров (формат сводки истории).
  String _summary(ProductCard c) {
    String f(String key, String unit) {
      final v = c.values[key];
      return v == null
          ? ''
          : '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1)} $unit';
    }

    final parts = <String>[
      if (c.values.containsKey('height')) 'L ${f('height', 'мм')}',
      if (c.values.containsKey('dOut')) '⌀ ${f('dOut', 'мм')}',
      if (c.values.containsKey('dOutBottom'))
        '⌀ ${f('dOutTop', '')}/${f('dOutBottom', 'мм')}',
      if (c.values.containsKey('flow')) 'Q ${f('flow', 'м³/ч')}',
    ];
    return parts.join(' · ');
  }

  /// Подпись режима карточки (#63): форма + водящее поле из
  /// shape/entry. Карточка неизвестной этой версии формы не
  /// пропадает молча — помечается недоступной.
  String _modeTitle(ProductCard c) {
    final shape = c.shapeEnum;
    if (shape == null) return 'недоступна в этой версии';
    final tabs = kModes.where((m) => m.shape == shape);
    final tab = tabs.isEmpty ? null : tabs.first;
    final entry = switch (c.entryEnum) {
      CardEntry.area => drivingLabel(CalcMode.byArea),
      CardEntry.count => drivingLabel(CalcMode.byN),
      CardEntry.density => drivingLabel(CalcMode.byDensity),
      CardEntry.beta => drivingLabel(CalcMode.byBeta),
    };
    return '${tab?.shortTitle ?? '—'} · $entry';
  }

  Future<void> _remove(ProductCard c) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить карточку «${c.name}»?'),
        content: const Text('Действие необратимо. Фото карточки удаляются.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // #108: отказ записи — понятное сообщение, не молчание.
    try {
      await widget.cards.remove(c.name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось удалить карточку: $e')));
      }
      return;
    }
    await widget.photos.deleteAll(c.photos);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Карточка удалена'), duration: Duration(seconds: 1)),
      );
    }
  }

  /// Миниатюра первого фото карточки; без фото — плейсхолдер.
  Widget _thumb(ProductCard c) {
    const side = 56.0;
    if (c.photos.isEmpty) {
      return Container(
        width: side,
        height: side,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.inventory_2_outlined),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<File>(
        future: widget.photos.fileFor(c.photos.first),
        builder: (ctx, snap) {
          final f = snap.data;
          if (f == null || !f.existsSync()) {
            return Container(
              width: side,
              height: side,
              color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
              child: const Icon(Icons.broken_image_outlined),
            );
          }
          return Image.file(f,
              width: side, height: side, fit: BoxFit.cover);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.cards.isLoaded) {
      return const Center(child: CircularProgressIndicator());
    }
    if (widget.cards.items.isEmpty) {
      // SingleChildScrollView: с плашкой о повреждении (#104) содержимое
      // может не поместиться по высоте — пусть прокручивается.
      return Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.cards.loadError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Text(
                'База повреждена и не читается — показаны заводские данные '
                '(пусто). Файл на устройстве сохранён и не перезаписан, его '
                'можно восстановить вручную.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          // #112: отказ записи — другая ситуация, другой текст; слов
          // «повреждена»/«не читается» здесь нет намеренно.
          if (widget.cards.loadError == null && widget.cards.saveError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Text(
                'База прочитана, но обновить рабочий файл не удалось '
                '(закончилось место?). Данные актуальны; изменения будут '
                'сохранены при следующей успешной записи.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Icon(Icons.inventory_2_outlined,
              size: 64, color: Theme.of(context).hintColor),
          const SizedBox(height: 12),
          const Text('База пуста'),
          const SizedBox(height: 4),
          Text('Сохраняйте карточки кнопкой «Сохранить» на экране расчёта',
              style: Theme.of(context).textTheme.bodySmall),
          // #198: на чистом телефоне базу получают с компьютера (#174) —
          // импорт доступен и без карточек. Тот же путь, что в меню
          // обмена; экспорта нет: выгружать нечего.
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _importBase,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Импорт из файла…'),
          ),
        ]),
        ),
      );
    }
    final items = _visible;
    return Column(children: [
      // #104: рабочий файл базы повреждён — постоянная плашка поверх
      // списка (снекбар при старте исчезает, а причина пустой базы
      // должна оставаться видимой).
      if (widget.cards.loadError != null)
        Container(
          width: double.infinity,
          color: Theme.of(context).colorScheme.errorContainer,
          padding: const EdgeInsets.all(12),
          child: Text(
            'База повреждена и не читается — показаны заводские данные '
            '(пусто). Файл на устройстве сохранён и не перезаписан, его '
            'можно восстановить вручную.',
            style:
                TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
          ),
        ),
      // #112: отказ записи при загрузке — плашка со своей формулировкой
      // (не «повреждена»: файл читается, данные актуальны).
      if (widget.cards.loadError == null && widget.cards.saveError != null)
        Container(
          width: double.infinity,
          color: Theme.of(context).colorScheme.errorContainer,
          padding: const EdgeInsets.all(12),
          child: Text(
            'База прочитана, но обновить рабочий файл не удалось '
            '(закончилось место?). Список актуален; изменения будут '
            'сохранены при следующей успешной записи.',
            style:
                TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Поиск по имени или комментарию',
                isDense: true,
              ),
            ),
          ),
          // Обмен файлом (#106 ч.2): вся база ↔ .fcards.
          PopupMenuButton<String>(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Обмен карточками файлом',
            onSelected: (v) {
              switch (v) {
                case 'export':
                  _exportBase();
                case 'import':
                  _importBase();
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(
                  value: 'export',
                  child: Text('Экспорт базы (файл .fcards)')),
              PopupMenuItem(
                  value: 'import', child: Text('Импорт из файла…')),
            ],
          ),
        ]),
      ),
      Expanded(
        child: items.isEmpty
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Ничего не найдено'),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _search.clear,
                    icon: const Icon(Icons.clear),
                    label: const Text('Сбросить поиск'),
                  ),
                ]),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                itemBuilder: (ctx, i) {
                  final c = items[i];
                  return Card(
                    child: ListTile(
                      leading: _thumb(c),
                      title: Text(c.name),
                      subtitle: Text(
                          '${_modeTitle(c)} · ${_summary(c)} · '
                          'изменена ${_dateFmt.format(c.updatedAt)}'
                          '${c.comment != null && c.comment!.isNotEmpty ? '\n${c.comment}' : ''}'),
                      isThreeLine:
                          c.comment != null && c.comment!.isNotEmpty,
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Удалить карточку',
                        onPressed: () => _remove(c),
                      ),
                      onTap: c.shapeEnum == null
                          ? null // неизвестная форма — недоступна (#63)
                          : () => widget.onOpen(c),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

/// «файл с „ПК“, выгружен 02.10.2026 14:30» (#193). Нет устройства или
/// времени — только то, что есть.
String sourceText(ExchangeSource source) {
  final at = source.exportedAt;
  final when =
      at == null ? null : DateFormat('dd.MM.yyyy HH:mm').format(at);
  if (source.device == null) return when == null ? '' : 'файл выгружен $when';
  return [
    'файл с „${source.device}“',
    if (when != null) 'выгружен $when',
  ].join(', ');
}
