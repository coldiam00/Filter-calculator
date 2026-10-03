// Общее для тестов #193: временная «папка данных», хранилища поверх неё,
// подменный выбор файла, чередование реальной и fake-зоны.
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Временная папка данных: рабочие файлы, size_photos, backups.
class DataDirHarness {
  final Directory dir;
  DataDirHarness(String prefix)
      : dir = Directory.systemTemp.createTempSync(prefix);

  /// Уборка. Открытый файл в папке к концу теста — ошибка теста, а не
  /// повод повторять удаление: на Windows такой файл не удалить и не
  /// перенести (#193, ревью #197). На Linux открытые файлы видны в
  /// /proc/self/fd — там тест падает с их списком, как упал бы на Windows.
  void dispose() {
    final open = openFiles();
    if (open.isNotEmpty) {
      throw TestFailure('К концу теста открыты файлы в папке данных '
          '(на Windows папку не удалить): ${open.join(', ')}');
    }
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  /// Открытые этим процессом файлы внутри [dir] (только Linux; на других
  /// ОС — пусто).
  List<String> openFiles() {
    final fds = Directory('/proc/self/fd');
    if (!Platform.isLinux || !fds.existsSync()) return const [];
    final root = dir.resolveSymbolicLinksSync();
    final out = <String>[];
    for (final fd in fds.listSync()) {
      try {
        final target = Link(fd.path).targetSync();
        if (target.startsWith(root)) out.add(target);
      } catch (_) {
        // Дескриптор закрылся между листингом и чтением — не открыт.
      }
    }
    return out;
  }

  File file(String name) => File('${dir.path}/$name');
  Directory get photosDir => Directory('${dir.path}/size_photos');
  Directory get backupsDir => Directory('${dir.path}/backups');

  /// Папки резервных копий (имена), по алфавиту = по времени.
  List<String> backupNames() => !backupsDir.existsSync()
      ? const []
      : (backupsDir
              .listSync()
              .whereType<Directory>()
              .map((d) => d.path.split(RegExp(r'[\\/]')).last)
              .toList()
            ..sort());

  CatalogStore<ProductCard> cards() => CatalogStore<ProductCard>(
        factoryLoader: () async => '{"version":1,"sizes":[]}',
        workingFileLoader: () async => file('cards.json'),
        fromJson: ProductCard.fromJson,
        toJson: (c) => c.toJson(),
        nameOf: (c) => c.name,
        factoryItemsKey: 'sizes',
        needsWorkingResave: (j) => j['id'] == null,
      );

  CatalogStore<FilterMaterial> materials() => CatalogStore<FilterMaterial>(
        factoryLoader: () async =>
            File('assets/materials_factory.json').readAsStringSync(),
        workingFileLoader: () async => file('materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  CatalogStore<DustType> dust() => CatalogStore<DustType>(
        factoryLoader: () async =>
            File('assets/dust_factory.json').readAsStringSync(),
        workingFileLoader: () async => file('dust.json'),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
      );

  SizePhotoStore photos() {
    photosDir.createSync(recursive: true);
    return SizePhotoStore(dirLoader: () async => photosDir);
  }
}

/// Маленький настоящий JPEG (размер зависит от [seed]).
Uint8List jpegBytes(int seed) {
  final im = img.Image(width: 8 + seed, height: 6);
  img.fill(im, color: img.ColorRgb8(seed * 10 % 255, 20, 30));
  return Uint8List.fromList(img.encodeJpg(im));
}

/// Цилиндрическая карточка для тестов.
ProductCard testCard(String name,
        {String? id,
        double height = 600,
        List<String> photos = const [],
        DateTime? createdAt,
        DateTime? updatedAt}) =>
    ProductCard(
      name: name,
      modeIndex: 0,
      shape: 'cylinder',
      values: {'height': height, 'dOut': 400, 'flow': 3000},
      photos: photos,
      id: id,
      createdAt: createdAt ?? DateTime(2026, 9, 1, 10, 0),
      updatedAt: updatedAt,
    );

/// Подменный выбор файла: отдаёт [bytes] под именем [name].
class BytesPicker extends FilePicker {
  final List<int> bytes;
  final String name;
  BytesPicker(this.bytes, {this.name = 'file.bin'});

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([
        PlatformFile(
            name: name, size: bytes.length, bytes: Uint8List.fromList(bytes)),
      ]);
}

/// Выбор файла отменён (состояние после теста).
class CancelPicker extends FilePicker {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      null;
}

/// Высокий экран: все элементы списков построены.
void tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Чередование реальной зоны (dart:io/compute в UI-колбэках) и pump.
Future<void> pumpReal(WidgetTester tester, [int times = 12]) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
}

/// Довести до конца ввод-вывод, начатый экраном: снять дерево виджетов,
/// дождаться чтения картинок (Image.file миниатюр) и записей хранилищ.
/// Без этого файл остаётся открытым к уборке — на Windows его не удалить.
Future<void> drainIo(WidgetTester tester,
    {List<CatalogStore<Object?>> stores = const []}) async {
  await tester.pumpWidget(const SizedBox());
  await pumpUntil(
      tester,
      () =>
          PaintingBinding.instance.imageCache.pendingImageCount == 0 &&
          stores.every((s) => !s.isSaving));
  await pumpReal(tester, 2);
}

/// Ждать, пока [done] станет истинным (реальная зона + pump), до 10 с.
Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
  final sw = Stopwatch()..start();
  while (!done() && sw.elapsed < const Duration(seconds: 10)) {
    await pumpReal(tester, 1);
  }
}
