/// Действия с карточкой «Базы», общие для экрана расчёта и широкой
/// «Базы» (#204): экспорт одной карточки файлом и переименование. Те же
/// диалоги и сообщения, что были на экране расчёта (#60, #106, #193).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/card_exchange.dart';
import '../data/catalog_store.dart';
import '../data/device_name.dart';
import '../data/product_card.dart';
import '../data/size_photo_store.dart';
import '../share/export_file_name.dart';
import '../share/file_delivery.dart';

void _showError(BuildContext context, String error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
}

/// Экспорт карточки в файл обмена (#106 ч.2): карточка + только её
/// снимки, дальше — тот же «Поделиться», что у PDF (Windows — «Сохранить
/// как…», #189).
Future<void> exportCardFile(
    BuildContext context, ProductCard c, SizePhotoStore photos) async {
  try {
    final photoPaths = <String>[];
    for (final p in c.photos) {
      final f = await photos.fileFor(p);
      if (f.existsSync()) photoPaths.add(f.path);
    }
    final bytes = await compute(buildExchangeArchiveScopedTask, (
      <Map<String, dynamic>>[c.toJson()],
      photoPaths,
      // #193: откуда и когда файл — в manifest.json.
      ExchangeSource(device: currentDeviceName, exportedAt: DateTime.now()),
      // #201: одна карточка — «нет в файле» на приёмнике не считается.
      ExchangeScope.card,
    ));
    final delivery = await deliverFile(
        bytes: bytes,
        // #193: имя говорит, откуда и когда файл.
        fileName: exportFileName('карточка', kExchangeFileExtension),
        shareText: 'Карточка «${c.name}»');
    if (context.mounted) showFileDeliveryResult(context, delivery);
  } catch (e) {
    if (context.mounted) _showError(context, 'Ошибка экспорта: $e');
  }
}

/// Переименовать карточку (#60 → #80): диалог с текущим именем. Фото и
/// комментарий не трогаются (#78, copyWith); пустое имя и дубль
/// блокируются. [onRenamed] — после записи, до сообщения (экран обновляет
/// свой выбор); не вызывается, если [context] уже не смонтирован (#104).
Future<void> renameCard(BuildContext context,
    CatalogStore<ProductCard> store, ProductCard c,
    {void Function(ProductCard renamed)? onRenamed}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => CardNameDialog(
      title: 'Переименовать карточку',
      initialValue: c.name,
      confirmLabel: 'Переименовать',
      helperText: 'Данные карточки не изменятся — только название',
    ),
  );
  if (name == null) return; // отмена
  // #193: переименование — изменение карточки.
  final renamed = c.copyWith(name: name.trim(), updatedAt: DateTime.now());
  if (normalizeEntryName(renamed.name).isEmpty) {
    if (context.mounted) _showError(context, 'Пустое название');
    return;
  }
  if (store.nameExists(normalizeEntryName(renamed.name), except: c.name)) {
    if (context.mounted) {
      _showError(context, 'Карточка с таким именем уже есть');
    }
    return; // конфликт имён — блокируем
  }
  // #108: отказ записи — понятное сообщение, не молчание.
  try {
    await store.update(c.name, renamed);
  } catch (e) {
    if (context.mounted) {
      _showError(context, 'Не удалось переименовать карточку: $e');
    }
    return;
  }
  if (!context.mounted) return; // #104: пересоздание экрана во время записи
  onRenamed?.call(renamed);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
        content: Text('Карточка переименована в «${renamed.name}»'),
        duration: const Duration(seconds: 2)),
  );
}

/// Диалог ввода имени карточки (#27 → #80).
class CardNameDialog extends StatefulWidget {
  const CardNameDialog({
    super.key,
    this.title = 'Сохранить размеры как типоразмер',
    this.initialValue,
    this.confirmLabel = 'Сохранить',
    this.helperText =
        'Сохранятся высота, крышки и диаметры текущего расчёта',
  });

  final String title;
  final String? initialValue;
  final String confirmLabel;
  final String helperText;

  @override
  State<CardNameDialog> createState() => _CardNameDialogState();
}

class _CardNameDialogState extends State<CardNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'Название',
          hintText: 'Например: ФВ-450',
          helperText: widget.helperText,
        ),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
