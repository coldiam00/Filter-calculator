/// Выдача файла пользователю (#189): ОДИН помощник на все экспорты —
/// отчёты, справочники, базу карточек, параметры производства.
///
/// - Android: системное «Поделиться» (share_plus) — без изменений:
///   временный файл в getTemporaryDirectory() и Share.shareXFiles,
///   текст — Share.share.
/// - Windows: «Поделиться» на десктопе — другое действие. Вместо него
///   системный диалог «Сохранить как» (FilePicker.platform.saveFile), имя
///   файла по умолчанию — то же, что на телефоне, затем сообщение
///   «Сохранено: <путь>». Байты пишутся сразу в выбранный файл: временных
///   файлов на Windows нет вовсе, копить нечего. Отмена диалога — ничего
///   не происходит, ошибки нет.
///
/// Платформа — [defaultTargetPlatform]: в тестах подменяется через
/// debugDefaultTargetPlatformOverride, без зависимости от ОС хоста.
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Как файл уходит от приложения к пользователю.
enum FileDeliveryMode {
  /// Системное «Поделиться» (телефон).
  share,

  /// Диалог «Сохранить как» / буфер обмена (Windows).
  save,
}

/// Способ выдачи для платформы: Windows — сохранение, остальное — шаринг
/// (как до #189).
FileDeliveryMode fileDeliveryModeFor(TargetPlatform platform) =>
    platform == TargetPlatform.windows
        ? FileDeliveryMode.save
        : FileDeliveryMode.share;

/// Способ выдачи на текущей платформе.
FileDeliveryMode get currentFileDeliveryMode =>
    fileDeliveryModeFor(defaultTargetPlatform);

/// Итог выдачи.
class FileDelivery {
  /// false — пользователь отменил «Сохранить как»: ничего не показывать.
  final bool done;

  /// Что сказать пользователю («Сохранено: <путь>»); null — нечего
  /// (шаринг на телефоне сам показывает системный лист).
  final String? message;

  const FileDelivery._(this.done, this.message);

  static const shared = FileDelivery._(true, null);
  static const cancelled = FileDelivery._(false, null);
}

/// Выдать двоичный файл: Android — «Поделиться» ([shareText] — подпись,
/// как раньше), Windows — «Сохранить как» с именем [fileName].
Future<FileDelivery> deliverFile({
  required List<int> bytes,
  required String fileName,
  required String shareText,
}) async {
  if (currentFileDeliveryMode == FileDeliveryMode.save) {
    return _saveAs(bytes, fileName, shareText);
  }
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes);
  await Share.shareXFiles([XFile(file.path)], text: shareText);
  return FileDelivery.shared;
}

/// Выдать текст как файл: Android — «Поделиться» текстом (как раньше),
/// Windows — «Сохранить как» в [fileName] (UTF-8).
Future<FileDelivery> deliverTextAsFile({
  required String text,
  required String subject,
  required String fileName,
}) async {
  if (currentFileDeliveryMode == FileDeliveryMode.save) {
    return _saveAs(utf8.encode(text), fileName, subject);
  }
  await Share.share(text, subject: subject);
  return FileDelivery.shared;
}

/// Выдать короткий текст: Android — «Поделиться» (как раньше), Windows —
/// в буфер обмена с сообщением [copiedMessage].
Future<FileDelivery> deliverTextToClipboard({
  required String text,
  String? subject,
  required String copiedMessage,
}) async {
  if (currentFileDeliveryMode == FileDeliveryMode.save) {
    await Clipboard.setData(ClipboardData(text: text));
    return FileDelivery._(true, copiedMessage);
  }
  await Share.share(text, subject: subject);
  return FileDelivery.shared;
}

Future<FileDelivery> _saveAs(
    List<int> bytes, String fileName, String what) async {
  final ext = _extensionOf(fileName);
  final picked = await FilePicker.platform.saveFile(
    dialogTitle: 'Сохранить как — $what',
    fileName: fileName,
    type: ext == null ? FileType.any : FileType.custom,
    allowedExtensions: ext == null ? null : [ext],
    lockParentWindow: true,
  );
  if (picked == null || picked.isEmpty) return FileDelivery.cancelled;
  // Диалог Windows не дописывает расширение сам: «отчёт» без «.pdf» не
  // откроется двойным щелчком.
  final path =
      ext != null && _extensionOf(picked) == null ? '$picked.$ext' : picked;
  await File(path).writeAsBytes(bytes, flush: true);
  return FileDelivery._(true, 'Сохранено: $path');
}

/// Расширение без точки по последнему сегменту пути; null — нет.
String? _extensionOf(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot <= 0 || dot == name.length - 1 ? null : name.substring(dot + 1);
}

/// Сообщение по итогам выдачи: «Сохранено: <путь>» (Windows) и [note] —
/// одним снекбаром. Отмена — ничего. На телефоне — только [note], как
/// было до #189.
void showFileDeliveryResult(BuildContext context, FileDelivery delivery,
    {String? note}) {
  if (!delivery.done) return;
  final text = [
    if (delivery.message != null) delivery.message!,
    if (note != null) note,
  ].join('\n');
  if (text.isEmpty) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
