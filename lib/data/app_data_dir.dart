/// Папка данных приложения (#189): ЕДИНСТВЕННАЯ точка, через которую идут
/// все рабочие файлы — база карточек, справочники, настройки, фото,
/// миграция. Прямых вызовов getApplicationDocumentsDirectory() в lib/
/// вне этого файла нет.
///
/// - Android (и всё, кроме Windows): getApplicationDocumentsDirectory() —
///   РОВНО как до #189. Смена папки на телефоне означает, что у всех
///   пользователей «пропадёт» база (файлы останутся в старом месте).
/// - Windows: `<папка .exe>\base` (решение координатора, #189). Установщик
///   ставит программу в папку пользователя (`%LOCALAPPDATA%\Programs\…`),
///   где запись разрешена без прав администратора; удаление и переустановка
///   `base` не трогают.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Имя подпапки данных рядом с .exe на Windows.
const kWindowsDataDirName = 'base';

/// Папка данных приложения. Платформа и путь .exe внедряются в тестах;
/// по умолчанию — [defaultTargetPlatform] и [Platform.resolvedExecutable].
Future<Directory> appDataDirectory({
  @visibleForTesting TargetPlatform? platform,
  @visibleForTesting String? resolvedExecutable,
}) async {
  if ((platform ?? defaultTargetPlatform) == TargetPlatform.windows) {
    return Directory(windowsDataDirPath(
        resolvedExecutable ?? Platform.resolvedExecutable));
  }
  return getApplicationDocumentsDirectory();
}

/// `<папка exe>\base`. Папка exe — всё до последнего разделителя (любого из
/// двух: путь разбирается одинаково на любом хосте, где идут тесты).
String windowsDataDirPath(String executablePath) {
  final cut = executablePath.lastIndexOf(RegExp(r'[\\/]'));
  final exeDir = cut < 0 ? '.' : executablePath.substring(0, cut);
  return '$exeDir\\$kWindowsDataDirName';
}

/// Проверка папки данных при запуске (#189). null — всё в порядке; иначе
/// текст для пользователя: молча работать без сохранения нельзя.
///
/// Проверяется только Windows: на Android папку выдаёт система, поведение
/// остаётся прежним.
Future<String?> checkAppDataDirectory({
  @visibleForTesting TargetPlatform? platform,
  @visibleForTesting String? resolvedExecutable,
}) async {
  if ((platform ?? defaultTargetPlatform) != TargetPlatform.windows) {
    return null;
  }
  return probeDataDirectory(Directory(windowsDataDirPath(
      resolvedExecutable ?? Platform.resolvedExecutable)));
}

/// Создать [dir] (если нет) и пробно записать в неё файл. null — запись
/// возможна; иначе — понятное сообщение с путём и причиной.
@visibleForTesting
Future<String?> probeDataDirectory(Directory dir) async {
  final probe = File('${dir.path}/.write-test');
  try {
    await dir.create(recursive: true);
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
    return null;
  } catch (e) {
    final reason = e is FileSystemException
        ? (e.osError?.message ?? e.message)
        : e.toString();
    return 'Нет доступа на запись в папку данных:\n${dir.path}\n\n'
        'Карточки, справочники и настройки НЕ будут сохраняться.\n\n'
        'Так бывает, если папку программы скопировали вручную туда, где '
        'запись запрещена (например, в «Program Files»). Установите '
        'программу установщиком — он ставит её в папку пользователя — или '
        'перенесите папку программы туда, где у вас есть права на запись.\n\n'
        'Причина: $reason';
  }
}
