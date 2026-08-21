import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/card_migration.dart';
import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Миграция 2.1.x → 2.2.0 (#80): типоразмеры → карточки, история
/// удаляется. Одноразовость, сохранность файлов фото.
void main() {
  int modeIndexForShape(FilterShape shape) =>
      shape == FilterShape.cylinder ? 0 : 2;

  /// Старый рабочий файл типоразмеров 2.1.0 с записью (фото + note).
  File writeLegacySizes(Directory dir) {
    const size = CartridgeSize(
      name: 'ФВ-450',
      shape: FilterShape.cylinder,
      height: 600,
      capsHeight: 35,
      dOut: 400,
      dIn: 260,
      note: 'Завод «Север»',
      photos: ['ph_1.jpg', 'ph_2.jpg'],
    );
    final f = File('${dir.path}/sizes.json')
      ..writeAsStringSync(jsonEncode({
        'baseVersion': 1,
        'items': [size.toJson()],
        'hidden': <String>[],
      }));
    // Файлы фото «на диске».
    for (final n in size.photos) {
      File('${dir.path}/size_photos/$n')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
    }
    return f;
  }

  test('типоразмеры с фото и note → карточки; история стёрта; '
      'файлы фото на месте', () async {
    final dir = Directory.systemTemp.createTempSync('mig80_');
    writeLegacySizes(dir);
    SharedPreferences.setMockInitialValues({
      kLegacyHistoryPrefsKey: '[{"id":"x"}]', // записи истории 2.x
    });

    await migrateToCardsOnFirstRun(
      sizesFileLoader: () async => File('${dir.path}/sizes.json'),
      cardsFileLoader: () async => File('${dir.path}/cards.json'),
      modeIndexForShape: modeIndexForShape,
    );

    // Карточка создана из типоразмера.
    final cards = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"sizes":[]}',
      workingFileLoader: () async => File('${dir.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'sizes',
    );
    await cards.load();
    final card = cards.find('ФВ-450');
    expect(card, isNotNull);
    expect(card!.modeIndex, 0); // цилиндр → Цилиндр β
    expect(card.values, {
      'height': 600.0,
      'capsHeight': 35.0,
      'dOut': 400.0,
      'dIn': 260.0,
    });
    expect(card.photos, ['ph_1.jpg', 'ph_2.jpg']);
    expect(card.comment, 'Завод «Север»');
    // Условия — дефолты карточки.
    expect(card.dustType, 'Ручной ввод');
    expect(card.workMode, WorkMode.pulse);
    expect(card.dpAllowed, 150);
    expect(card.constructionC, 135);

    // Файлы фото не перемещались и не удалялись.
    for (final n in card.photos) {
      expect(File('${dir.path}/size_photos/$n').existsSync(), isTrue);
    }
    // Старый sizes.json не тронут.
    expect(File('${dir.path}/sizes.json').existsSync(), isTrue);

    // История стёрта.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kLegacyHistoryPrefsKey), isNull);
  });

  test('одноразовость: cards.json есть → ничего не делаем', () async {
    final dir = Directory.systemTemp.createTempSync('mig80_');
    writeLegacySizes(dir);
    SharedPreferences.setMockInitialValues({
      kLegacyHistoryPrefsKey: '[{"id":"x"}]',
    });
    // cards.json уже существует (миграция выполнялась ранее).
    File('${dir.path}/cards.json').writeAsStringSync(
        '{"baseVersion":1,"items":[],"hidden":[]}');

    await migrateToCardsOnFirstRun(
      sizesFileLoader: () async => File('${dir.path}/sizes.json'),
      cardsFileLoader: () async => File('${dir.path}/cards.json'),
      modeIndexForShape: modeIndexForShape,
    );

    // Карточки не перезаписаны типоразмерами.
    expect(File('${dir.path}/cards.json').readAsStringSync(),
        contains('"items":[]'));
    // История не тронута повторным запуском (она уже стёрта первым;
    // здесь — остаётся как есть, миграция не запускалась).
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kLegacyHistoryPrefsKey), isNotNull);
  });

  test('нет ни типоразмеров, ни истории → пустая база, краша нет', () async {
    final dir = Directory.systemTemp.createTempSync('mig80_');
    SharedPreferences.setMockInitialValues({});

    await migrateToCardsOnFirstRun(
      sizesFileLoader: () async => File('${dir.path}/sizes.json'),
      cardsFileLoader: () async => File('${dir.path}/cards.json'),
      modeIndexForShape: modeIndexForShape,
    );

    final doc = jsonDecode(File('${dir.path}/cards.json').readAsStringSync())
        as Map<String, dynamic>;
    expect(doc['items'], isEmpty);
  });
}
