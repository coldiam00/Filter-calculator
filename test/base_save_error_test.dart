import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Отказ записи при загрузке базы (ревью #112): UI показывает плашку
/// про неудавшееся СОХРАНЕНИЕ, а не про повреждение — поля loadError
/// и saveError разведены, формулировки не смешиваются.
void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('bse_'));
  tearDown(() async => dir.delete(recursive: true));

  testWidgets('writer бросает при миграции id → в «Базе» плашка про '
      'неудавшееся сохранение, а не про повреждение', (tester) async {
    final file = File('${dir.path}/cards.json');
    file.writeAsStringSync(jsonEncode({
      'baseVersion': 1,
      'items': [
        {
          'formatVersion': 2,
          'name': 'ФВ-450',
          'modeIndex': 0,
          'values': <String, dynamic>{},
        },
      ],
      'hidden': <String>[],
    }));
    final store = CatalogStore<ProductCard>(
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
    await store.load();
    expect(store.saveError, isNotNull);
    expect(store.loadError, isNull);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BaseScreen(
          cards: store,
          photos: SizePhotoStore(dirLoader: () async => dir),
          onOpen: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('обновить рабочий файл не удалось'),
        findsOneWidget);
    expect(find.textContaining('повреждена'), findsNothing);
    // Список при этом показывает карточку — данные актуальны.
    expect(find.text('ФВ-450'), findsWidgets);
  });
}
