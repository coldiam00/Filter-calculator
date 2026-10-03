/// Резервные копии перед импортом (#193, раздел A).
///
/// До сервера (#175) база на телефоне и на компьютере — две копии, связь
/// только через файлы. Импорт, меняющий данные, без страховки
/// недопустим: перед ним рабочие файлы, которые он перезапишет,
/// копируются в `<папка данных>/backups/<ГГГГ-ММ-ДД_ЧЧ-ММ-СС>_<что>/`.
///
/// - Копия — только тех рабочих файлов, которые меняет импорт: `.fcards` —
///   база карточек, справочник материалов — `materials.json`, пыли —
///   `dust.json`. Восстановление копии материалов не откатывает карточки,
///   сделанные после неё.
/// - Тот же механизм страхует удаление карточек, которых нет в файле всей
///   базы (#201): копия `cards.json`, снимки удалённых — в копию.
/// - Снимки, на которые после импорта не ссылается ни одна карточка (фото
///   заменённых карточек), не удаляются, а переносятся в ту же копию
///   ([stashPhotos]); восстановление возвращает их на место.
/// - Хранятся последние [kBackupsKeep] копий, старые удаляются.
/// - Копия не создалась → [BackupException], импорт не выполняется.
/// - Восстановление ([restore]) само сначала делает копию текущего
///   состояния — его тоже можно отменить.
///
/// Папка данных — та же, что у рабочих файлов (app_data_dir.dart, #189):
/// на Windows `base\backups`, на Android — каталог приложения.
///
/// Ввод-вывод создания копии — синхронный: файлы маленькие (JSON), а импорт
/// не должен начинаться, пока копия не легла на диск целиком.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'app_data_dir.dart';
import 'atomic_write.dart';
import 'catalog_store.dart';

/// Подпапка резервных копий в папке данных.
const kBackupsDirName = 'backups';

/// Сколько последних копий хранить.
const kBackupsKeep = 10;

/// Описание копии внутри её папки.
const kBackupMetaFile = 'backup.json';

/// Подпапка перенесённых в копию снимков.
const kBackupPhotosDir = 'photos';

/// Что импортировалось — последняя часть имени папки копии.
abstract final class BackupWhat {
  static const cards = 'база';
  static const materials = 'материалы';
  static const dust = 'пыль';
  static const restore = 'восстановление';

  /// Удаление карточек, которых нет в файле всей базы (#201).
  static const delete = 'удаление';
}

/// Резервная копия не создалась (нет места, нет прав) — действие,
/// которое она страховала, не выполняется. [toString] — текст для
/// пользователя.
class BackupException implements Exception {
  final String message;
  const BackupException(this.message);

  @override
  String toString() => message;
}

/// Операция копирования файла; подменяется в тестах для инъекции отказа
/// («нет места»).
typedef BackupCopyOp = void Function(File source, String targetPath);

void _copySync(File source, String targetPath) => source.copySync(targetPath);

/// Одна резервная копия.
class BackupEntry {
  /// Папка копии.
  final Directory dir;

  /// Когда сделана.
  final DateTime createdAt;

  /// Что импортировалось ([BackupWhat]).
  final String what;

  /// Подпись для списка: «Импорт справочника материалов (Excel,
  /// объединить)».
  final String label;

  /// Рабочие файлы копии: имя → был ли файл (false — файла не было,
  /// восстановление его удаляет).
  final Map<String, bool> files;

  BackupEntry({
    required this.dir,
    required this.createdAt,
    required this.what,
    required this.label,
    required this.files,
  });

  /// Имя папки копии (последний сегмент пути, по обоим разделителям).
  String get name => dir.path.split(RegExp(r'[\\/]')).last;

  /// Снимки, перенесённые в копию.
  List<String> get photos {
    final d = Directory('${dir.path}/$kBackupPhotosDir');
    if (!d.existsSync()) return const [];
    return [
      for (final f in d.listSync().whereType<File>())
        f.path.split(RegExp(r'[\\/]')).last,
    ]..sort();
  }
}

/// Резервные копии в папке данных.
class DataBackups {
  DataBackups({
    required Future<Directory> Function() dataDir,
    this.keep = kBackupsKeep,
    DateTime Function()? now,
    @visibleForTesting BackupCopyOp copyFile = _copySync,
  })  : _dataDir = dataDir,
        _now = now ?? DateTime.now,
        _copyFile = copyFile;

  /// Продакшн: папка данных приложения (#189).
  factory DataBackups.production() => DataBackups(dataDir: appDataDirectory);

  /// Копии рядом с рабочим файлом справочника: его папка и есть папка
  /// данных (в продакшне — та же, что у [DataBackups.production]).
  factory DataBackups.besideFile(Future<File> Function() workingFile) =>
      DataBackups(dataDir: () async => (await workingFile()).parent);

  final Future<Directory> Function() _dataDir;
  final DateTime Function() _now;
  final BackupCopyOp _copyFile;

  /// Сколько копий хранить.
  final int keep;

  static final _stampFmt = DateFormat('yyyy-MM-dd_HH-mm-ss');

  /// Папка данных.
  Future<Directory> dataDir() => _dataDir();

  /// Папка копий (может не существовать).
  Future<Directory> root() async =>
      Directory('${(await _dataDir()).path}/$kBackupsDirName');

  /// Создать копию рабочих файлов [files] (имена в папке данных). Файла
  /// нет — в копии отмечено «не было». Отказ → [BackupException], папка
  /// недоделанной копии убирается.
  Future<BackupEntry> create({
    required String what,
    required String label,
    required List<String> files,
    String Function(String reason)? failure,
  }) async {
    final createdAt = _now();
    Directory? dir;
    try {
      final data = await _dataDir();
      final rootDir = Directory('${data.path}/$kBackupsDirName');
      rootDir.createSync(recursive: true);
      final stamp = _stampFmt.format(createdAt);
      dir = Directory('${rootDir.path}/${stamp}_$what');
      for (var i = 2; dir!.existsSync(); i++) {
        dir = Directory('${rootDir.path}/${stamp}_${what}_$i');
      }
      dir.createSync();
      final present = <String, bool>{};
      for (final name in files) {
        final src = File('${data.path}/$name');
        if (src.existsSync()) {
          _copyFile(src, '${dir.path}/$name');
          present[name] = true;
        } else {
          present[name] = false;
        }
      }
      File('${dir.path}/$kBackupMetaFile').writeAsStringSync(
          jsonEncode({
            'createdAt': createdAt.toIso8601String(),
            'what': what,
            'label': label,
            'files': present,
          }),
          flush: true);
      final entry = BackupEntry(
          dir: dir,
          createdAt: createdAt,
          what: what,
          label: label,
          files: present);
      _prune(rootDir, keepDir: dir);
      return entry;
    } catch (e) {
      try {
        if (dir != null && dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {
        // Уборка не удалась — исходная причина информативнее.
      }
      final reason = _reason(e);
      throw BackupException(failure != null
          ? failure(reason)
          : 'Не удалось создать резервную копию данных ($reason).');
    }
  }

  /// Перенести снимки [names] из [photosDir] в копию [entry] (#193):
  /// импорт их больше не использует, но удалять их нельзя. Снимок, который
  /// перенести не удалось, остаётся на месте — не удаляется никогда.
  Future<void> stashPhotos(
      BackupEntry entry, Directory photosDir, Iterable<String> names) async {
    final list = names.toList();
    if (list.isEmpty) return;
    final dest = Directory('${entry.dir.path}/$kBackupPhotosDir');
    for (final name in list) {
      final src = File('${photosDir.path}/$name');
      if (!src.existsSync()) continue;
      try {
        dest.createSync(recursive: true);
        try {
          src.renameSync('${dest.path}/$name');
        } on FileSystemException {
          // Другой том/занят: копия, затем удаление оригинала.
          src.copySync('${dest.path}/$name');
          src.deleteSync();
        }
      } catch (_) {
        // Остаётся в size_photos сиротой — потери нет.
      }
    }
  }

  /// Копии, новые сверху. Папка без читаемого описания пропускается —
  /// восстановить из неё нечего.
  Future<List<BackupEntry>> list() async {
    final rootDir = await root();
    if (!rootDir.existsSync()) return const [];
    final out = <BackupEntry>[];
    for (final d in rootDir.listSync().whereType<Directory>()) {
      final e = _read(d);
      if (e != null) out.add(e);
    }
    out.sort((a, b) {
      final byTime = b.createdAt.compareTo(a.createdAt);
      return byTime != 0 ? byTime : b.name.compareTo(a.name);
    });
    return out;
  }

  /// Восстановить рабочие файлы из копии [entry]. Сначала — копия
  /// текущего состояния тех же файлов (не создалась → [BackupException],
  /// ничего не меняется). [photosDir] — каталог снимков карточек: снимки
  /// из копии возвращаются туда, а снимки, на которые после
  /// восстановления не ссылается ни одна карточка, переносятся в копию
  /// текущего состояния. Возвращает копию текущего состояния.
  ///
  /// Хранилища в памяти вызывающий перечитывает сам (CatalogStore.load).
  Future<BackupEntry> restore(BackupEntry entry,
      {Directory? photosDir, String cardsFile = 'cards.json'}) async {
    final data = await _dataDir();
    // Содержимое копии читается целиком ДО любых изменений.
    final contents = <String, String?>{
      for (final e in entry.files.entries)
        e.key: e.value
            ? File('${entry.dir.path}/${e.key}').readAsStringSync()
            : null,
    };
    final when = DateFormat('dd.MM.yyyy HH:mm:ss').format(entry.createdAt);
    final before = await create(
      what: BackupWhat.restore,
      label: 'Перед восстановлением копии от $when',
      files: entry.files.keys.toList(),
      failure: (reason) => 'Восстановление не выполнено: не удалось '
          'сохранить резервную копию текущего состояния ($reason). '
          'Данные не изменены.',
    );
    final photosNow = contents.containsKey(cardsFile)
        ? _photosOf(File('${data.path}/$cardsFile'))
        : const <String>{};
    for (final e in contents.entries) {
      final target = File('${data.path}/${e.key}');
      final text = e.value;
      if (text != null) {
        await writeTextFileAtomic(target, text);
      } else if (target.existsSync()) {
        target.deleteSync();
      }
    }
    if (photosDir != null) {
      // Снимки из копии — обратно (имена случайные, совпадение имени —
      // тот же снимок; существующий файл не перезаписывается).
      for (final name in entry.photos) {
        final dest = File('${photosDir.path}/$name');
        if (dest.existsSync()) continue;
        photosDir.createSync(recursive: true);
        File('${entry.dir.path}/$kBackupPhotosDir/$name').copySync(dest.path);
      }
      if (contents.containsKey(cardsFile)) {
        final photosAfter = _photosOf(File('${data.path}/$cardsFile'));
        await stashPhotos(before, photosDir,
            photosNow.where((p) => !photosAfter.contains(p)));
      }
    }
    return before;
  }

  /// Оставить [keep] новейших копий; [keepDir] (только что созданная) не
  /// удаляется никогда. Отказ удаления — не повод срывать импорт.
  void _prune(Directory rootDir, {required Directory keepDir}) {
    try {
      final all = <BackupEntry>[];
      for (final d in rootDir.listSync().whereType<Directory>()) {
        final e = _read(d);
        if (e != null) all.add(e);
      }
      all.sort((a, b) {
        final byTime = b.createdAt.compareTo(a.createdAt);
        return byTime != 0 ? byTime : b.name.compareTo(a.name);
      });
      final keepName = keepDir.path.split(RegExp(r'[\\/]')).last;
      var kept = 0;
      for (final e in all) {
        if (e.name == keepName) continue;
        if (kept < keep - 1) {
          kept++;
          continue;
        }
        try {
          e.dir.deleteSync(recursive: true);
        } catch (_) {
          // Не удалилась — попробуем при следующей копии.
        }
      }
    } catch (_) {
      // Список не прочитался — копия всё равно создана.
    }
  }

  BackupEntry? _read(Directory d) {
    try {
      final meta = jsonDecode(
              File('${d.path}/$kBackupMetaFile').readAsStringSync())
          as Map<String, dynamic>;
      return BackupEntry(
        dir: d,
        createdAt: DateTime.parse(meta['createdAt'] as String),
        what: meta['what'] as String,
        label: meta['label'] as String? ?? meta['what'] as String,
        files: (meta['files'] as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, v as bool)),
      );
    } catch (_) {
      return null;
    }
  }

  /// Имена снимков, на которые ссылаются карточки рабочего файла базы.
  static Set<String> _photosOf(File cards) {
    try {
      if (!cards.existsSync()) return const {};
      final doc =
          jsonDecode(cards.readAsStringSync()) as Map<String, dynamic>;
      return {
        for (final c in doc['items'] as List<dynamic>)
          ...((c as Map<String, dynamic>)['photos'] as List<dynamic>? ??
                  const [])
              .cast<String>(),
      };
    } catch (_) {
      return const {};
    }
  }

  static String _reason(Object e) => e is FileSystemException
      ? (e.osError?.message ?? e.message)
      : e.toString();
}

/// Текст отказа импорта, для которого не создалась резервная копия.
String importBackupFailure(String reason) =>
    'Импорт не выполнен: не удалось создать резервную копию данных '
    '($reason). Данные не изменены. Освободите место на устройстве и '
    'повторите импорт.';

/// Копия рабочего файла [store] перед импортом (#193). Отказ —
/// [BackupException] с текстом [importBackupFailure]: импорт не
/// выполняется.
Future<BackupEntry> backupBeforeImport(
  CatalogStore<Object?> store,
  DataBackups backups, {
  required String what,
  required String label,
}) async {
  final file = await store.workingFile();
  return backups.create(
    what: what,
    label: label,
    files: [file.path.split(RegExp(r'[\\/]')).last],
    failure: importBackupFailure,
  );
}
