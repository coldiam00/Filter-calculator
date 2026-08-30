/// Файловое хранилище фотографий типоразмеров (#61).
///
/// Фото живут в подпапке `size_photos/` документов приложения, в записях
/// [CartridgeSize.photos] хранятся только имена файлов. При сохранении
/// снимок ужимается: длинная сторона ≤ 1920px, JPEG ~80% — библиотека
/// не раздувается. Всё локально, офлайн.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// Генератор случайной части имён файлов (#106): модульный.
final _nameRng = math.Random();

/// Декод/ресайз/пережатие одного фото (#77). Top-level — выполняется
/// в фоновом изоляте через [compute], чтобы декод кадров 12–50 Мп
/// не блокировал UI-поток (ANR). Неподдерживаемый формат — FormatException.
Uint8List encodeSizePhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Не распознан формат изображения');
  }
  // #96: EXIF-поворот запекается в пиксели ДО ресайза. Иначе выбор
  // «ужимать по ширине или по высоте» делается по неповёрнутым сторонам,
  // а PDF (и любой просмотрщик без EXIF) кладёт вертикальный снимок набок.
  final oriented = img.bakeOrientation(decoded);
  final resized = oriented.width > oriented.height
      ? (oriented.width > SizePhotoStore.maxSide
          ? img.copyResize(oriented, width: SizePhotoStore.maxSide)
          : oriented)
      : (oriented.height > SizePhotoStore.maxSide
          ? img.copyResize(oriented, height: SizePhotoStore.maxSide)
          : oriented);
  return img.encodeJpg(resized, quality: SizePhotoStore.jpegQuality);
}

class SizePhotoStore {
  /// Длинная сторона после сжатия, px (обоснование — #61).
  static const maxSide = 1920;

  /// Качество JPEG при пережатии.
  static const jpegQuality = 80;

  final Future<Directory> Function() _dirLoader;

  SizePhotoStore({required Future<Directory> Function() dirLoader})
      : _dirLoader = dirLoader;

  /// Продакшн: `<документы приложения>/size_photos/`.
  factory SizePhotoStore.production() => SizePhotoStore(
        dirLoader: () async => Directory(
            '${(await getApplicationDocumentsDirectory()).path}/size_photos'),
      );

  Future<Directory> _dir() async {
    final d = await _dirLoader();
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// Каталог хранилища (создаётся при необходимости) — #106 ч.2.
  Future<Directory> dir() => _dir();

  /// Файл миниатюры/просмотра по имени из [CartridgeSize.photos].
  Future<File> fileFor(String name) async =>
      File('${(await _dir()).path}/$name');

  /// Копирует [sourcePath] в хранилище с пережатием; возвращает имя файла.
  /// Обработка — в фоновом изоляте (#77). Неподдерживаемый формат
  /// источника — FormatException.
  ///
  /// Имя файла (#106): время + длина + СЛУЧАЙНАЯ часть. До #106 имена
  /// двух инженеров на разных устройствах могли совпасть — при импорте
  /// карточка молча показала бы чужой снимок (тихая подмена хуже
  /// падения). Уже сохранённые файлы не переименовываются.
  Future<String> add(String sourcePath) async {
    final bytes = await File(sourcePath).readAsBytes();
    final jpg = await compute(encodeSizePhoto, bytes);
    final name = 'ph_${DateTime.now().millisecondsSinceEpoch}'
        '_${jpg.length % 100000}'
        '_${_nameRng.nextInt(0xffffff).toRadixString(16).padLeft(6, '0')}'
        '.jpg';
    final f = File('${(await _dir()).path}/$name');
    await f.writeAsBytes(jpg);
    return name;
  }

  /// Пакетное добавление (#79): файлы обрабатываются последовательно,
  /// порядок результата = порядок [paths]; ошибка одного файла не роняет
  /// остальные — он попадает в [SizePhotoAddReport.failed].
  /// [onProgress] — после каждого файла: (обработано, всего).
  Future<SizePhotoAddReport> addAll(List<String> paths,
      {void Function(int done, int total)? onProgress}) async {
    final added = <String>[];
    final failed = <String, Object>{};
    for (var i = 0; i < paths.length; i++) {
      try {
        added.add(await add(paths[i]));
      } catch (e) {
        failed[paths[i]] = e;
      }
      onProgress?.call(i + 1, paths.length);
    }
    return SizePhotoAddReport(added, failed);
  }

  /// Удаляет файлы по именам (удаление фото / типоразмера).
  /// Отсутствующие файлы игнорируются.
  Future<void> deleteAll(Iterable<String> names) async {
    final dir = await _dir();
    for (final n in names) {
      final f = File('${dir.path}/$n');
      if (f.existsSync()) await f.delete();
    }
  }
}

/// Итог пакетного добавления фото (#79).
class SizePhotoAddReport {
  /// Имена добавленных файлов — в порядке исходного списка.
  final List<String> added;

  /// Путь → ошибка для файлов, которые не удалось обработать.
  final Map<String, Object> failed;

  SizePhotoAddReport(this.added, this.failed);
}
