import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/card_migration.dart';
import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #87, часть B: безопасный разбор формы из JSON.
///
/// Хранение константы C по формам изделия (бывшая часть B3) удалено
/// в #117 (шаг 6): C снова одно фиксированное умолчание ядра.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('незнакомая форма из JSON (#87, B2)', () {
    Map<String, dynamic> sizeJson(String shape) => {
          'name': 'ФВ-450',
          'shape': shape,
          'height': 600,
          'capsHeight': 35,
          'dOut': 400,
          'dIn': 260,
        };

    test('типоразмер с незнакомым shape не бросает исключение', () {
      final s = CartridgeSize.fromJson(sizeJson('obround'));
      expect(s.shape, isNull); // недоступна в этой версии
      expect(s.name, 'ФВ-450'); // запись не потеряна
      // Размеры не подставляются в расчёт, валидация — понятная ошибка.
      expect(sizeValues(s), isEmpty);
      expect(
        validateCartridgeSize(s, nameTaken: (_) => false),
        contains(contains('не поддерживается этой версией')),
      );
    });

    test('знакомые формы разбираются как раньше', () {
      expect(
          CartridgeSize.fromJson(sizeJson('cylinder')).shape,
          FilterShape.cylinder);
      expect(
          CartridgeSize.fromJson(sizeJson('cone')).shape, FilterShape.cone);
    });

    test('карточка с незнакомым shape не бросает исключение', () {
      final c = ProductCard.fromJson({
        'name': 'Карточка из будущего',
        'modeIndex': 0,
        'shape': 'obround',
        'entry': 'beta',
        'values': <String, dynamic>{'height': 600},
      });
      expect(c.shape, 'obround'); // строка сохранена как есть
      expect(c.shapeEnum, isNull); // недоступна в этой версии
    });

    test('миграция sizes.json с незнакомой формой не падает и не теряет запись',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('migration_shape_');
      final sizesFile = File('${dir.path}/sizes.json')
        ..writeAsStringSync(jsonEncode({
          'items': [sizeJson('obround')],
        }));
      final cardsFile = File('${dir.path}/cards.json');

      await migrateToCardsOnFirstRun(
        sizesFileLoader: () async => sizesFile,
        cardsFileLoader: () async => cardsFile,
        modeIndexForShape: (shape) =>
            shape == FilterShape.cylinder ? 0 : 2,
      );

      final doc =
          jsonDecode(cardsFile.readAsStringSync()) as Map<String, dynamic>;
      final cards = (doc['items'] as List<dynamic>)
          .map((e) => ProductCard.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(cards, hasLength(1));
      expect(cards.single.shape, 'obround'); // строка формы доехала
      expect(cards.single.shapeEnum, isNull); // недоступна в этой версии
    });
  });
}
