/// Действия с карточкой «Базы», общие для экрана расчёта и широкой
/// «Базы» (#204): экспорт одной карточки файлом и правка названия и
/// комментария (#212). Те же диалоги и сообщения, что были на экране
/// расчёта (#60, #106, #193).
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

/// Изменить карточку (#60 → #80 → #212): название и комментарий в одном
/// диалоге. Значения, снимки, фото, id и createdAt не трогаются (copyWith).
/// Пустое имя и дубль блокируются. Комментарий: пробелы по краям
/// обрезаются, пустой — отсутствует (null), как при сохранении. Если
/// ничего не изменилось — файл не пишется и updatedAt не сдвигается
/// (иначе импорт ложно посчитает карточку более новой, #193/#201).
/// [onEdited] — после записи, до сообщения (экран обновляет свой выбор);
/// не вызывается, если [context] уже не смонтирован (#104).
Future<void> editCard(
    BuildContext context, CatalogStore<ProductCard> store, ProductCard c,
    {void Function(ProductCard edited)? onEdited}) async {
  final result = await showDialog<({String name, String comment})>(
    context: context,
    builder: (ctx) =>
        CardEditDialog(initialName: c.name, initialComment: c.comment),
  );
  if (result == null) return; // отмена
  final name = result.name.trim();
  final comment = _normalizeComment(result.comment);
  if (normalizeEntryName(name).isEmpty) {
    if (context.mounted) _showError(context, 'Пустое название');
    return;
  }
  if (store.nameExists(normalizeEntryName(name), except: c.name)) {
    if (context.mounted) {
      _showError(context, 'Карточка с таким именем уже есть');
    }
    return; // конфликт имён — блокируем
  }
  if (name == c.name && comment == _normalizeComment(c.comment)) {
    return; // ничего не изменилось: без записи и без новой даты
  }
  // #193: правка карточки — изменение карточки.
  final edited = c.copyWith(
      name: name,
      comment: comment,
      clearComment: comment == null,
      updatedAt: DateTime.now());
  // #108: отказ записи — понятное сообщение, не молчание.
  try {
    await store.update(c.name, edited);
  } catch (e) {
    if (context.mounted) {
      _showError(context, 'Не удалось сохранить карточку: $e');
    }
    return;
  }
  if (!context.mounted) return; // #104: пересоздание экрана во время записи
  onEdited?.call(edited);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
        content: Text('Карточка «${edited.name}» сохранена'),
        duration: const Duration(seconds: 2)),
  );
}

/// Комментарий карточки: пробелы по краям обрезаны, пустой — null.
String? _normalizeComment(String? v) {
  final t = v?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

/// Диалог «Изменить карточку» (#212): название и комментарий, оформлены
/// как в диалоге сохранения карточки. Возвращает введённое как есть
/// (обрезка и проверки — в [editCard]).
class CardEditDialog extends StatefulWidget {
  const CardEditDialog(
      {super.key, required this.initialName, this.initialComment});

  final String initialName;
  final String? initialComment;

  @override
  State<CardEditDialog> createState() => _CardEditDialogState();
}

class _CardEditDialogState extends State<CardEditDialog> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.initialName);
  late final TextEditingController _commentController =
      TextEditingController(text: widget.initialComment);

  @override
  void dispose() {
    _nameController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(
      context, (name: _nameController.text, comment: _commentController.text));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Изменить карточку'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _nameController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Название',
            hintText: 'Например: ФВ-450 / завод «Север»',
            helperText: 'Размеры, условия и фото карточки не изменятся',
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _commentController,
          decoration: const InputDecoration(
            labelText: 'Комментарий (необязательно)',
            hintText: 'Объект, завод установки',
          ),
          onSubmitted: (_) => _submit(),
        ),
      ]),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
