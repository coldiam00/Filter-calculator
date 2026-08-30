/// Находка №2 аудита #104: битый рабочий JSON не должен ронять старт
/// приложения и оставлять «Базу» в вечном спиннере; пользователь видит
/// понятное сообщение, файл не затирается.
///
/// Сюда же — разбор данных будущих версий (неизвестный тег provenance)
/// и миграция 2.1.x → 2.2.0 с битым legacy-файлом.
///
/// Каждый тест красный до правки (#104).
library;

import 'dart:io';

import 'package:filter_calculator/data/card_migration.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CatalogStore<FilterMaterial> _store(Directory tmp,
        {String factory = '{"version": 1, "items": []}'}) =>
    CatalogStore(
      factoryLoader: () async => factory,
      workingFileLoader: () async => File('${tmp.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('corrupt');
  });
  tearDown(() async => tmp.delete(recursive: true));

  group('CatalogStore.load переживает битый рабочий файл (#104)', () {
    test('обрезанный JSON: заводской слой + loadError, файл в карантине',
        () async {
      const broken = '{"baseVersion": 1, "items": [{"name": "М704", "gro';
      await File('${tmp.path}/materials.json').writeAsString(broken);
      final c = _store(tmp);
      // До правки (#104): FormatException улетал в unhandled async — старт
      // приложения ломался, «База» крутила вечный спиннер.
      await c.load();
      expect(c.isLoaded, isTrue);
      expect(c.loadError, isNotNull);
      expect(c.items, isEmpty); // заводской слой пуст в фикстуре
      // #108: файл отведён в сторону (рабочий путь свободен), содержимое
      // цело — восстановимо вручную.
      expect(File('${tmp.path}/materials.json').existsSync(), isFalse);
      final quarantined = tmp
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('.broken-'))
          .toList();
      expect(quarantined, hasLength(1));
      expect(await quarantined.single.readAsString(), broken);
    });

    test('валидный JSON не той формы: то же поведение', () async {
      await File('${tmp.path}/materials.json')
          .writeAsString('{"baseVersion": 1, "items": "не-список"}');
      final c = _store(tmp);
      await c.load();
      expect(c.isLoaded, isTrue);
      expect(c.loadError, isNotNull);
    });

    test('после отступления на заводской слой запись работает', () async {
      await File('${tmp.path}/materials.json').writeAsString('{битый');
      final c = _store(tmp);
      await c.load();
      await c.add(FilterMaterial(
          name: 'Новый', group: '—', density: 100, t: 0.5, perm: 100));
      expect(c.items.single.name, 'Новый');
    });

    test('запись будущей версии (незнакомый тег provenance) читается',
        () async {
      // Даунгрейд: файл писала более новая версия приложения.
      // До правки Provenance.values.byName бросал ArgumentError.
      final json = '{"version": 2, "items": []}';
      await File('${tmp.path}/materials.json').writeAsString(
          '{"baseVersion": 2, "items": [{"name": "М", "group": "—", '
          '"density": 100, "t": 0.5, "perm": 100, "minParticle": "—", '
          '"efficiency": "—", "cleanClass": "—", "process": "", '
          '"provenance": {"density": "laserVerified"}}], "hidden": []}');
      final c = _store(tmp, factory: json);
      await c.load();
      expect(c.loadError, isNull);
      expect(c.items.single.provenance['density']?.tag,
          Provenance.provisional);
    });
  });

  group('миграция 2.1.x → 2.2.0 переживает битый legacy-файл (#104)',
      () {
    test('обрезанный sizes.json: пустая база создаётся, старт не роняется',
        () async {
      final sizesFile = File('${tmp.path}/sizes.json');
      await sizesFile.writeAsString('{"items": [{"name": "ФВ-450", "sh');
      // До правки: FormatException → cards.json не создавался никогда,
      // _cards.load() не выполнялся — вечный спиннер «Базы».
      await migrateToCardsOnFirstRun(
        sizesFileLoader: () async => sizesFile,
        cardsFileLoader: () async => File('${tmp.path}/cards.json'),
        modeIndexForShape: (_) => 0,
      );
      expect(await File('${tmp.path}/cards.json').exists(), isTrue);
      // Legacy-файл не тронут (read-only, страховка на откат).
      expect(await sizesFile.readAsString(),
          '{"items": [{"name": "ФВ-450", "sh');
    });

    test('одна битая запись не роняет остальные', () async {
      final sizesFile = File('${tmp.path}/sizes.json');
      await sizesFile.writeAsString('{"items": ['
          '{"name": "Хороший", "shape": "cylinder", "height": 600, '
          '"capsHeight": 30, "dOut": 400, "dIn": 260},'
          '{"name broken": true}'
          ']}');
      await migrateToCardsOnFirstRun(
        sizesFileLoader: () async => sizesFile,
        cardsFileLoader: () async => File('${tmp.path}/cards.json'),
        modeIndexForShape: (_) => 0,
      );
      final cards = CatalogStore<ProductCard>(
        factoryLoader: () async => '{"version": 1, "sizes": []}',
        workingFileLoader: () async => File('${tmp.path}/cards.json'),
        fromJson: ProductCard.fromJson,
        toJson: (c) => c.toJson(),
        nameOf: (c) => c.name,
        factoryItemsKey: 'sizes',
      );
      await cards.load();
      expect(cards.items.map((c) => c.name), ['Хороший']);
    });
  });

  group('UI: «База» показывает понятное сообщение (#104)', () {
    testWidgets('плашка о повреждении вместо молчаливой пустоты',
        (tester) async {
      final cards = CatalogStore<ProductCard>(
        factoryLoader: () async => '{"version": 1, "sizes": []}',
        workingFileLoader: () async => File('${tmp.path}/cards.json'),
        fromJson: ProductCard.fromJson,
        toJson: (c) => c.toJson(),
        nameOf: (c) => c.name,
        factoryItemsKey: 'sizes',
      );
      // Файловый ввод-вывод внутри testWidgets — только через runAsync
      // (fake-async зона теста иначе не даёт завершиться реальным future).
      await tester.runAsync(() async {
        await File('${tmp.path}/cards.json').writeAsString('{обрыв записи');
        await cards.load();
      });
      await tester.pumpWidget(MaterialApp(
          home: BaseScreen(
              cards: cards,
              photos: SizePhotoStore(
                  dirLoader: () async => Directory('${tmp.path}/ph')),
              onOpen: (_) {})));
      expect(find.textContaining('повреждена и не читается'), findsOneWidget);
    });
  });
}
