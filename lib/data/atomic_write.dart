/// Атомарная запись текстовых файлов состояния (#108).
///
/// Один механизм на все три точки записи: CatalogStore (база карточек и
/// справочники), AppSettings (настройки), миграция 2.1.x.
library;

import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

/// Сигнатура записывающей операции; в CatalogStore подменяется в тестах
/// для инъекции отказа на конкретном шаге.
typedef AtomicWriter = Future<void> Function(File file, String contents);

/// Переименование временного файла поверх рабочего; подменяется в тестах
/// для инъекции отказа «файл занят» (#189).
typedef RenameOp = Future<void> Function(File source, String targetPath);

Future<void> _rename(File source, String targetPath) =>
    source.rename(targetPath);

/// Коды Windows «файл занят» (#189): рабочий файл открыт антивирусом,
/// индексатором или OneDrive — ERROR_ACCESS_DENIED (5),
/// ERROR_SHARING_VIOLATION (32). Обычно это доли секунды.
const kBusyRenameErrorCodes = {5, 32};

/// Паузы между повторами rename при «файл занят» (#189): суммарно ~1,5 с,
/// потом ошибка уходит пользователю, как и раньше.
const kBusyRenameRetryDelays = [
  Duration(milliseconds: 50),
  Duration(milliseconds: 100),
  Duration(milliseconds: 200),
  Duration(milliseconds: 400),
  Duration(milliseconds: 800),
];

bool _isBusy(FileSystemException e) =>
    e is! PathExistsException &&
    kBusyRenameErrorCodes.contains(e.osError?.errorCode);

/// Атомарно записать [contents] в [file].
///
/// Содержимое пишется во временный файл **в том же каталоге** (rename
/// атомарен только внутри одной файловой системы), затем временный файл
/// переименовывается поверх рабочего. Ни в один момент времени рабочий
/// файл не содержит частичных данных: обрыв на любом шаге оставляет либо
/// прежнее содержимое целиком, либо новое целиком.
///
/// Отказ (нет места, нет прав, ошибка ввода-вывода) пробрасывается
/// вызывающему — «сохранил» без сохранения недопустим. Рабочий файл при
/// этом остаётся прежним, а временный убирается: мусора не остаётся ни
/// после успеха, ни после отказа.
///
/// Windows (#189): rename, на который «файл занят» (коды
/// [kBusyRenameErrorCodes]), повторяется с паузами
/// [kBusyRenameRetryDelays]; не помогло — ошибка пробрасывается, как любая
/// другая.
Future<void> writeTextFileAtomic(File file, String contents) =>
    writeTextFileAtomicWith(file, contents);

/// [writeTextFileAtomic] с внедряемыми rename, платформой и паузами —
/// для тестов повтора (#189). [retryBusy] по умолчанию — только Windows:
/// коды 5/32 — коды Windows (на Linux/Android это EIO/EPIPE, повторять там
/// нечего, поведение остаётся прежним).
@visibleForTesting
Future<void> writeTextFileAtomicWith(
  File file,
  String contents, {
  RenameOp rename = _rename,
  bool? retryBusy,
  List<Duration> retryDelays = kBusyRenameRetryDelays,
}) async {
  final tmp = File('${file.path}.tmp');
  final retry = retryBusy ?? Platform.isWindows;
  Future<void> renameWithRetry() async {
    for (var attempt = 0;; attempt++) {
      try {
        return await rename(tmp, file.path);
      } on FileSystemException catch (e) {
        if (!retry || !_isBusy(e) || attempt >= retryDelays.length) rethrow;
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  try {
    await file.parent.create(recursive: true);
    await tmp.writeAsString(contents, flush: true);
    try {
      await renameWithRetry();
    } on PathExistsException {
      // Страховка на SDK, где rename не заменяет существующий файл: короткое
      // окно «рабочего файла нет». На текущем SDK (Dart 3.13) rename поверх
      // существующего заменяет файл и на Windows (замер #189), и на
      // Android/Linux — ветка не срабатывает, но остаётся на случай другого
      // SDK. Только PathExistsException: любая другая ошибка rename не даёт
      // права удалять рабочий файл.
      if (file.existsSync()) await file.delete();
      await renameWithRetry();
    }
  } catch (_) {
    // Временный файл не должен оставаться мусором (#108, п. контроля).
    try {
      if (tmp.existsSync()) await tmp.delete();
    } catch (_) {
      // Уборка не удалась — исходная ошибка информативнее, пробрасываем её.
    }
    rethrow;
  }
}
