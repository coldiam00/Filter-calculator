import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Импорт баз с телефона на Windows (#189, раздел F; #106, #159, #164).
///
/// 1. Архив, выгруженный кодом «как на телефоне», импортируется в
///    каталог-заглушку `base` без потерь: фото дословно, метки
///    достоверности материала (#159), норма пыли с меткой (#164).
///    Охранный: проба — снять копирование dustNorm/provenance при импорте.
/// 2. Имена записей с «..», «\», «C:\…», «\\srv\…», «/abs» не выходят за
///    base — ни через разбор архива (фикстура windows_paths.fcards), ни
///    при записи, если такое имя пришло в bundle мимо разбора (красный на
///    main: «../../x.jpg» уходил из size_photos за пределы base).
/// 3. Имена снимков, различающиеся только регистром, не затирают друг
///    друга (на Windows «A.jpg» и «a.jpg» — один файл; красный на main).
///
/// Фикстура test/fixtures/windows_paths.fcards собрана python zipfile —
/// пакет archive заменяет «\» на «/» при записи имён:
///   zipfile.ZipFile(...).writestr('photos/..\\evil1.jpg', jpg) и т. п.
void main() {
  late Directory root; // «папка программы»
  late Directory base; // <exe>\base
  late Directory photosDir;
  late File cardsFile;

  setUp(() {
    root = Directory.systemTemp.createTempSync('win189_');
    base = Directory('${root.path}/base')..createSync();
    photosDir = Directory('${base.path}/size_photos')..createSync();
    cardsFile = File('${base.path}/cards.json');
  });
  tearDown(() => root.deleteSync(recursive: true));

  CatalogStore<ProductCard> store() => CatalogStore<ProductCard>(
        factoryLoader: () async => '{"version":1,"sizes":[]}',
        workingFileLoader: () async => cardsFile,
        fromJson: ProductCard.fromJson,
        toJson: (c) => c.toJson(),
        nameOf: (c) => c.name,
        factoryItemsKey: 'sizes',
        needsWorkingResave: (j) => j['id'] == null,
      );

  Uint8List jpeg(int seed) {
    final im = img.Image(width: 8 + seed, height: 6);
    img.fill(im, color: img.ColorRgb8(seed * 10 % 255, 20, 30));
    return Uint8List.fromList(img.encodeJpg(im));
  }

  Future<CardConflictChoice> noConflict(ProductCard a, ProductCard b) =>
      throw StateError('конфликта быть не должно');

  /// Все файлы под root относительно root, с «/».
  Set<String> filesUnderRoot() => root
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => f.path
          .substring(root.path.length + 1)
          .replaceAll(r'\', '/'))
      .toSet();

  test('архив «как с телефона» → base: фото, метки достоверности (#159), '
      'норма пыли (#164) — без потерь', () async {
    // «Телефон»: свой каталог снимков, имена — как даёт SizePhotoStore.add.
    final phone = Directory('${root.path}/phone/app_flutter/size_photos')
      ..createSync(recursive: true);
    const p1 = 'ph_1727000000000_12345_a1b2c3.jpg';
    const p2 = 'ph_1727000000001_23456_d4e5f6.jpg';
    File('${phone.path}/$p1').writeAsBytesSync(jpeg(1));
    File('${phone.path}/$p2').writeAsBytesSync(jpeg(2));

    const marks = {
      'perm': ProvenanceMark(Provenance.measured,
          object: 'Стенд ΔP', date: '19.08.2026'),
      't': ProvenanceMark(Provenance.passport),
      'tMax': ProvenanceMark(Provenance.provisional),
    };
    final c1 = ProductCard(
      name: 'ФВ-450',
      modeIndex: 0,
      values: const {'height': 600, 'dOut': 145, 'dIn': 90},
      material: const MaterialSnapshot(
          name: 'Полиэстер 300',
          density: 300,
          t: 0.7,
          perm: 180,
          tMax: 130,
          chemResistant: true,
          hMax: 50,
          provenance: marks),
      dustType: 'Цемент',
      dustNorm: const DustNormSnapshot(
          vNorm: 0.85,
          provenance: ProvenanceMark(Provenance.fieldVerified,
              object: 'Цех 2', date: '01.09.2026')),
      gasTemperature: 85,
      aggressive: true,
      photos: const [p1, p2],
      comment: 'Карточка с телефона',
    );
    final c2 = ProductCard(
        name: 'КС-600',
        modeIndex: 2,
        values: const {'height': 800},
        dustNorm: const DustNormSnapshot(vNorm: 1.1));

    final bytes = buildExchangeArchive(
        [c1.toJson(), c2.toJson()],
        ['${phone.path}/$p1', '${phone.path}/$p2']);

    // «Windows»: пустая база в base.
    final s = store();
    await s.load();
    final report = await mergeCardExchange(
      store: s,
      photosDir: photosDir,
      bundle: parseExchangeArchive(bytes),
      resolveConflict: noConflict,
    );
    expect(report.added, 2);
    expect(report.missingPhotos, 0);

    // Перечитываем базу с диска — как после перезапуска программы.
    final reloaded = store();
    await reloaded.load();
    final got1 = reloaded.items.firstWhere((c) => c.id == c1.id);
    final got2 = reloaded.items.firstWhere((c) => c.id == c2.id);

    // Все поля карточки, кроме имён снимков, — дословно.
    expect(jsonEncode(canonicalCardJson(got1)),
        jsonEncode(canonicalCardJson(c1)));
    expect(jsonEncode(canonicalCardJson(got2)),
        jsonEncode(canonicalCardJson(c2)));
    // Явно: метки (в == снимка материала НЕ входят — проверяем отдельно).
    expect(got1.material.provenance, marks);
    expect(got1.dustNorm, c1.dustNorm);
    expect(got1.dustNorm!.provenance!.tag, Provenance.fieldVerified);
    expect(got2.dustNorm, const DustNormSnapshot(vNorm: 1.1));
    // Фото: те же байты, в base\size_photos.
    expect(got1.photos, hasLength(2));
    for (var i = 0; i < 2; i++) {
      expect(File('${photosDir.path}/${got1.photos[i]}').readAsBytesSync(),
          jpeg(i + 1));
    }
    // За пределами base\ — ничего, кроме «телефона» этого теста.
    expect(
        filesUnderRoot().where((p) => !p.startsWith('phone/')),
        unorderedEquals([
          'base/cards.json',
          for (final p in got1.photos) 'base/size_photos/$p',
        ]));
  });

  test('фикстура: имена с «..», «\\», «C:\\», «\\\\srv», «/abs» не выходят '
      'за base, обычный снимок импортирован', () async {
    final bundle = parseExchangeArchive(
        File('test/fixtures/windows_paths.fcards').readAsBytesSync());
    expect(bundle.photos.keys, ['ok.jpg']);
    expect(
        bundle.brokenPhotos,
        unorderedEquals([
          r'..\evil1.jpg',
          r'C:\evil2.jpg',
          r'\\srv\share\evil3.jpg',
          '/abs/evil4.jpg',
          r'sub\evil5.jpg',
          'C:evil6.jpg',
        ]));
    final s = store();
    await s.load();
    final report = await mergeCardExchange(
      store: s,
      photosDir: photosDir,
      bundle: bundle,
      resolveConflict: noConflict,
    );
    expect(report.added, 1);
    expect(report.missingPhotos, 6);
    expect(s.items.single.photos, ['ok.jpg']);
    expect(filesUnderRoot(),
        unorderedEquals(['base/cards.json', 'base/size_photos/ok.jpg']));
  });

  test('имя с обходом пути, пришедшее в bundle мимо разбора, — запись не '
      'выходит за size_photos', () async {
    final bundle = CardExchangeBundle(
      [
        ProductCard(
            name: 'Обход',
            modeIndex: 0,
            values: const {'height': 600},
            photos: const [
              '../../escape.jpg',
              r'..\..\escape2.jpg',
              'C:/escape3.jpg',
              'ok.jpg'
            ]),
      ],
      {
        '../../escape.jpg': jpeg(1),
        r'..\..\escape2.jpg': jpeg(2),
        'C:/escape3.jpg': jpeg(3),
        'ok.jpg': jpeg(4),
      },
      const [],
    );
    final s = store();
    await s.load();
    final report = await mergeCardExchange(
      store: s,
      photosDir: photosDir,
      bundle: bundle,
      resolveConflict: noConflict,
    );
    expect(report.missingPhotos, 3);
    expect(s.items.single.photos, ['ok.jpg']);
    expect(filesUnderRoot(),
        unorderedEquals(['base/cards.json', 'base/size_photos/ok.jpg']));
  });

  test('снимки «A.jpg» и «a.jpg» с разным содержимым — оба целы (на '
      'Windows это один файл)', () async {
    final bundle = CardExchangeBundle(
      [
        ProductCard(
            name: 'Регистр',
            modeIndex: 0,
            values: const {'height': 600},
            photos: const ['A.jpg', 'a.jpg']),
      ],
      {'A.jpg': jpeg(1), 'a.jpg': jpeg(2)},
      const [],
    );
    final s = store();
    await s.load();
    await mergeCardExchange(
      store: s,
      photosDir: photosDir,
      bundle: bundle,
      resolveConflict: noConflict,
    );
    final names = s.items.single.photos;
    expect(names, hasLength(2));
    expect(names.map((n) => n.toLowerCase()).toSet(), hasLength(2),
        reason: 'имена не должны совпадать без учёта регистра');
    expect(File('${photosDir.path}/${names[0]}').readAsBytesSync(), jpeg(1));
    expect(File('${photosDir.path}/${names[1]}').readAsBytesSync(), jpeg(2));
  });
}
