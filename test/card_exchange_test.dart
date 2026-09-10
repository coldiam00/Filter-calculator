import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Обмен карточками файлом (#106, часть 2): контейнер .fcards,
/// атомарный разбор, слияние по id, фото через staging.
void main() {
  late Directory dir;
  late Directory photosDir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cex_');
    photosDir = Directory('${dir.path}/size_photos')..createSync();
    file = File('${dir.path}/cards.json');
  });
  tearDown(() async => dir.delete(recursive: true));

  CatalogStore<ProductCard> store() => CatalogStore<ProductCard>(
        factoryLoader: () async => '{"version":1,"sizes":[]}',
        workingFileLoader: () async => file,
        fromJson: ProductCard.fromJson,
        toJson: (c) => c.toJson(),
        nameOf: (c) => c.name,
        factoryItemsKey: 'sizes',
        needsWorkingResave: (j) => j['id'] == null,
      );

  /// JPEG-фикстура: разные теги → разные байты.
  List<int> jpegBytes(int seed) {
    final im = img.Image(width: 8 + seed, height: 6);
    img.fill(im, color: img.ColorRgb8(seed * 10 % 255, 20, 30));
    return img.encodeJpg(im);
  }

  ProductCard card(String name,
          {String shape = 'cylinder',
          List<String> photos = const [],
          String comment = 'c'}) =>
      ProductCard(
        name: name,
        modeIndex: shape == 'cone' ? 2 : 0,
        shape: shape,
        values: const {'height': 600},
        photos: photos,
        comment: comment,
      );

  Future<void> seedStore(List<ProductCard> cards) async {
    final s = store();
    await s.load();
    for (final c in cards) {
      await s.add(c);
    }
  }

  /// Экспорт: архив из карточек + их файлов снимков.
  Uint8List exportBytes(List<ProductCard> cards) {
    final paths = <String>[];
    for (final c in cards) {
      for (final p in c.photos) {
        final f = File('${photosDir.path}/$p');
        if (f.existsSync()) paths.add(f.path);
      }
    }
    return buildExchangeArchive(
        [for (final c in cards) c.toJson()], paths);
  }

  Future<CardConflictChoice> neverConflict(ProductCard a, ProductCard b) =>
      throw StateError('конфликта быть не должно');

  group('контейнер', () {
    test('разбор не по имени файла: байты без расширения читаются; '
        'чужой файл и обрезанный архив — FormatException', () {
      final good = buildExchangeArchive([card('A').toJson()], []);
      // Имя файла не участвует — только содержимое.
      expect(parseExchangeArchive(good).cards.single.name, 'A');
      expect(() => parseExchangeArchive(Uint8List.fromList(
              utf8.encode('not a zip at all'))),
          throwsFormatException);
      expect(() => parseExchangeArchive(good.sublist(0, good.length ~/ 2)),
          throwsFormatException);
      // ZIP, но без manifest.json — чужой архив.
      final foreign = buildForeignZip();
      expect(() => parseExchangeArchive(Uint8List.fromList(foreign)),
          throwsFormatException);
    });

    test('манифест из будущей версии — понятный отказ', () {
      final future = buildZipWithManifest('"exchangeVersion": 99');
      expect(
          () => parseExchangeArchive(Uint8List.fromList(future)),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message',
                  contains('более новой версии'))));
    });
  });

  group('круговой тест', () {
    test('экспорт → чистая база → импорт: поля совпадают, байты фото '
        'дословно', () async {
      final c1 = card('ФВ-450', photos: ['a.jpg', 'b.jpg']);
      final c2 = card('КС-600', shape: 'cone', photos: ['c.jpg']);
      File('${photosDir.path}/a.jpg').writeAsBytesSync(jpegBytes(1));
      File('${photosDir.path}/b.jpg').writeAsBytesSync(jpegBytes(2));
      File('${photosDir.path}/c.jpg').writeAsBytesSync(jpegBytes(3));
      final bytes = exportBytes([c1, c2]);

      // Чистая база в ДРУГОМ каталоге.
      final dir2 = Directory.systemTemp.createTempSync('cex2_');
      try {
        final photos2 = Directory('${dir2.path}/size_photos');
        final file2 = File('${dir2.path}/cards.json');
        final s2 = CatalogStore<ProductCard>(
          factoryLoader: () async => '{"version":1,"sizes":[]}',
          workingFileLoader: () async => file2,
          fromJson: ProductCard.fromJson,
          toJson: (c) => c.toJson(),
          nameOf: (c) => c.name,
          factoryItemsKey: 'sizes',
          needsWorkingResave: (j) => j['id'] == null,
        );
        await s2.load();
        final report = await mergeCardExchange(
          store: s2,
          photosDir: photos2,
          bundle: parseExchangeArchive(bytes),
          resolveConflict: neverConflict,
        );
        expect(report.added, 2);
        expect(report.missingPhotos, 0);
        // Карточки совпадают по всем полям (toJson целиком).
        expect(s2.items.map((c) => c.toJson()).toList(),
            [c1.toJson(), c2.toJson()]);
        // Байты каждого снимка — дословно (перекодирования нет, #96).
        for (final (name, seed) in [('a.jpg', 1), ('b.jpg', 2), ('c.jpg', 3)]) {
          expect(File('${photos2.path}/$name').readAsBytesSync(), jpegBytes(seed));
        }
      } finally {
        dir2.deleteSync(recursive: true);
      }
    });

    test('повторный импорт в ту же базу: всё «без изменений», '
        'конфликтов нет', () async {
      final c1 = card('ФВ-450', photos: ['a.jpg']);
      File('${photosDir.path}/a.jpg').writeAsBytesSync(jpegBytes(1));
      await seedStore([c1]);
      final bytes = exportBytes([c1]);
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: parseExchangeArchive(bytes),
        resolveConflict: neverConflict,
      );
      expect(report.skippedIdentical, 1);
      expect(report.added, 0);
      expect(s.items.length, 1);
    });
  });

  group('слияние по id', () {
    test('тот же id, содержимое отличается → диалог: заменить', () async {
      final local = card('ФВ-450', comment: 'здесь');
      await seedStore([local]);
      final incoming = local.copyWith(comment: 'приехало');
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle([incoming], const {}, const []),
        resolveConflict: (a, b) async => CardConflictChoice.replace,
      );
      expect(report.replaced, 1);
      expect(s.items.single.comment, 'приехало');
      expect(s.items.single.id, local.id); // id не меняется
    });

    test('конфликт → оставить своё и добавить копией (новый id, '
        'свободное имя)', () async {
      final local = card('ФВ-450', comment: 'здесь');
      await seedStore([local]);
      final incoming = local.copyWith(comment: 'приехало');
      final s = store();
      await s.load();
      var r = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle([incoming], const {}, const []),
        resolveConflict: (a, b) async => CardConflictChoice.keepOwn,
      );
      expect(r.keptOwn, 1);
      expect(s.items.single.comment, 'здесь');

      r = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle([incoming], const {}, const []),
        resolveConflict: (a, b) async => CardConflictChoice.addCopy,
      );
      expect(r.copies, 1);
      expect(s.items.length, 2);
      final copy = s.items.firstWhere((c) => c.comment == 'приехало');
      expect(copy.id, isNot(local.id)); // копия — другая карточка
      expect(copy.name, 'ФВ-450 (2)'); // свободное имя
    });

    test('разные id, одинаковое имя → обе живут, приезжая переименована',
        () async {
      final local = card('ФВ-450');
      await seedStore([local]);
      final incoming = card('ФВ-450', comment: 'другая');
      expect(incoming.id, isNot(local.id));
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle([incoming], const {}, const []),
        resolveConflict: neverConflict,
      );
      expect(report.added, 1);
      expect(report.renamed, 1);
      expect(s.items.map((c) => c.name),
          containsAll(['ФВ-450', 'ФВ-450 (2)']));
    });

    test('незнакомая форма импортируется и остаётся недоступной', () async {
      final unknown = ProductCard(
          name: 'Будущая форма', modeIndex: 0, shape: 'obround', values: const {});
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle([unknown], const {}, const []),
        resolveConflict: neverConflict,
      );
      expect(report.added, 1);
      expect(report.unavailable, 1);
      expect(s.items.single.shapeEnum, isNull); // не открывается (#87)
    });

    test('replace: имя приезжей занято другой карточкой → свободное '
        'имя, коллизии [KS, KS] нет (ревью #114)', () async {
      final fv = card('FV');
      final ks = card('KS', shape: 'cone');
      await seedStore([fv, ks]);
      // Отправитель переименовал FV → KS (тот же id).
      final incoming = fv.copyWith(name: 'KS');
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle([incoming], const {}, const []),
        resolveConflict: (a, b) async => CardConflictChoice.replace,
      );
      expect(report.replaced, 1);
      expect(report.renamed, 1);
      final names = s.items.map((c) => c.name).toSet();
      expect(names.length, s.items.length); // имена уникальны
      expect(names, containsAll(['KS', 'KS (2)']));
    });

    test('две новые одноимённые карточки в одном файле → обе, '
        'имена уникальны (ревью #114)', () async {
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle(
            [card('Дубль'), card('Дубль', comment: 'вторая')],
            const {},
            const []),
        resolveConflict: neverConflict,
      );
      expect(report.added, 2);
      expect(s.items.map((c) => c.name),
          containsAll(['Дубль', 'Дубль (2)']));
    });
  });

  group('фото', () {
    test('обход пути: имя с «..» не выходит за size_photos '
        '(ревью #114, фикстура собрана python zipfile — пакет archive '
        'нормализует имена при записи)', () async {
      final bytes =
          File('test/fixtures/traversal.fcards').readAsBytesSync();
      final bundle = parseExchangeArchive(bytes);
      // Ссылка с «..» признана битой, обычный снимок жив.
      expect(bundle.brokenPhotos, ['../cards.json']);
      expect(bundle.photos.keys, ['ok.jpg']);
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: bundle,
        resolveConflict: neverConflict,
      );
      expect(report.added, 1);
      expect(report.missingPhotos, 1);
      expect(s.items.single.photos, ['ok.jpg']);
      // За пределами size_photos ничего не появилось: рабочий файл
      // остался базой карточек, посторонних файлов нет.
      expect(photosDir.listSync().length, 1);
      final outside = dir
          .listSync()
          .map((e) => e.path.split(RegExp(r'[\\/]')).last)
          .toSet();
      expect(outside, containsAll(['cards.json', 'size_photos']));
      expect(outside.length, 2);
      expect(jsonDecode(file.readAsStringSync())['items'], isList);
    });

    test('битый/отсутствующий снимок: карточка без него, остальные целы',
        () async {
      final c = card('ФВ', photos: ['good.jpg', 'gone.jpg', 'bad.jpg']);
      File('${photosDir.path}/good.jpg').writeAsBytesSync(jpegBytes(1));
      // gone.jpg не пишем вовсе; bad.jpg — мусор, не JPEG.
      File('${photosDir.path}/bad.jpg')
          .writeAsBytesSync([0, 1, 2, 3, 4, 5]);
      final bytes = exportBytes([c]);
      final s = store();
      await s.load();
      final report = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: parseExchangeArchive(bytes),
        resolveConflict: neverConflict,
      );
      expect(report.added, 1);
      expect(report.missingPhotos, 2);
      // good.jpg уже занят исходным файлом → приезжий получил
      // свободное имя, байты на месте, оригинал не тронут.
      final imported = s.items.single.photos;
      expect(imported.single, 'good_2.jpg');
      expect(File('${photosDir.path}/${imported.single}').readAsBytesSync(),
          jpegBytes(1));
    });

    test('имя снимка занято чужим файлом → свободное имя, ссылки '
        'переписаны', () async {
      // В базе уже лежит ДРУГОЙ снимок a.jpg (другие байты).
      File('${photosDir.path}/a.jpg').writeAsBytesSync(jpegBytes(9));
      final local = card('Местная', photos: ['a.jpg']);
      await seedStore([local]);
      // Приезжает карточка со СВОИМ a.jpg (другие байты).
      final dir2 = Directory.systemTemp.createTempSync('cex3_');
      try {
        File('${dir2.path}/a.jpg').writeAsBytesSync(jpegBytes(1));
        final incoming = card('Приезжая', photos: ['a.jpg']);
        final bytes = buildExchangeArchive(
            [incoming.toJson()], ['${dir2.path}/a.jpg']);
        final s = store();
        await s.load();
        await mergeCardExchange(
          store: s,
          photosDir: photosDir,
          bundle: parseExchangeArchive(bytes),
          resolveConflict: neverConflict,
        );
        final imported = s.items.firstWhere((c) => c.name == 'Приезжая');
        expect(imported.photos.single, isNot('a.jpg')); // свободное имя
        // Местный снимок не перезаписан.
        expect(File('${photosDir.path}/a.jpg').readAsBytesSync(),
            jpegBytes(9));
        expect(
            File('${photosDir.path}/${imported.photos.single}')
                .readAsBytesSync(),
            jpegBytes(1));
      } finally {
        dir2.deleteSync(recursive: true);
      }
    });

    test('обрыв записи карточек: фото-сирот в size_photos нет '
        '(staging очищен)', () async {
      final c = card('ФВ', photos: ['a.jpg']);
      File('${photosDir.path}/a.jpg').writeAsBytesSync(jpegBytes(1));
      final bytes = exportBytes([c]);
      // Стор с writer, который бросает, — importJson не запишется.
      final s = CatalogStore<ProductCard>(
        factoryLoader: () async => '{"version":1,"sizes":[]}',
        workingFileLoader: () async => file,
        fromJson: ProductCard.fromJson,
        toJson: (c) => c.toJson(),
        nameOf: (c) => c.name,
        factoryItemsKey: 'sizes',
        needsWorkingResave: (j) => j['id'] == null,
        writer: (f, contents) async =>
            throw const FileSystemException('диск переполнен'),
      );
      await s.load();
      await expectLater(
        mergeCardExchange(
          store: s,
          photosDir: photosDir,
          bundle: parseExchangeArchive(bytes),
          resolveConflict: neverConflict,
        ),
        throwsA(isA<FileSystemException>()),
      );
      // Ни файлов-сирот, ни временных подкаталогов.
      final leftover = photosDir
          .listSync()
          .map((e) => e.path.split(Platform.pathSeparator).last)
          .toList();
      expect(leftover, ['a.jpg']); // только исходный файл экспорта
    });
  });
}

/// ZIP без manifest.json (чужой архив).
List<int> buildForeignZip() => buildZipWithManifest(null);

List<int> buildZipWithManifest(String? manifestEntry) {
  // Собираем минимальный ZIP через тот же пакет archive.
  final archive = Archive();
  if (manifestEntry != null) {
    archive.addFile(ArchiveFile.string(
        'manifest.json', '{$manifestEntry, "cardCount": 0}'));
  }
  archive.addFile(ArchiveFile.string('cards.json', '{"items": []}'));
  return ZipEncoder().encode(archive)!;
}
