import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/card_migration.dart';
import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #87, часть B: безопасный разбор формы из JSON и обобщённое
/// хранение константы C по формам.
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
      final s = CartridgeSize.fromJson(sizeJson('oval'));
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
        'shape': 'oval',
        'entry': 'beta',
        'values': <String, dynamic>{'height': 600},
      });
      expect(c.shape, 'oval'); // строка сохранена как есть
      expect(c.shapeEnum, isNull); // недоступна в этой версии
    });

    test('миграция sizes.json с незнакомой формой не падает и не теряет запись',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('migration_shape_');
      final sizesFile = File('${dir.path}/sizes.json')
        ..writeAsStringSync(jsonEncode({
          'items': [sizeJson('oval')],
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
      expect(cards.single.shape, 'oval'); // строка формы доехала
      expect(cards.single.shapeEnum, isNull); // недоступна в этой версии
    });
  });

  group('константа C по формам (#87, B3)', () {
    Directory tempDir() => Directory.systemTemp.createTempSync('settings_c_');
    AppSettings makeSettings(Directory dir) => AppSettings(
        fileLoader: () async => File('${dir.path}/settings.json'));

    test('C при смене формы берётся из настроек этой формы', () async {
      final s = makeSettings(tempDir());
      await s.load();
      await s.setConstructionC(135);
      await s.setConstructionCFor(FilterShape.cylinder, 140);
      await s.setConstructionCFor(FilterShape.cone, 90);

      expect(s.cFor(FilterShape.cylinder), 140);
      expect(s.cFor(FilterShape.cone), 90);

      // Снятие override → запасной общий C, а не ошибка.
      await s.setConstructionCFor(FilterShape.cone, null);
      expect(s.cFor(FilterShape.cone), 135);
      expect(s.cOverrideFor(FilterShape.cone), isNull);
    });

    test('формат 2.2.x (плоские ключи) подхватывается в карту', () async {
      final dir = tempDir();
      File('${dir.path}/settings.json').writeAsStringSync(jsonEncode({
        'version': 1,
        'constructionC': 135,
        'constructionCCylinder': 142,
        'constructionCCone': 95,
      }));
      final s = makeSettings(dir);
      await s.load();
      expect(s.cFor(FilterShape.cylinder), 142);
      expect(s.cFor(FilterShape.cone), 95);
      expect(s.cOverrideFor(FilterShape.cylinder), 142);
    });

    test('C формы, незнакомой этой версии, переживает load → save', () async {
      final dir = tempDir();
      final file = File('${dir.path}/settings.json')
        ..writeAsStringSync(jsonEncode({
          'version': 1,
          'constructionC': 135,
          'constructionCByShape': {'oval': 77},
        }));
      final s = makeSettings(dir);
      await s.load();
      // Пересохранение (любая запись настроек) не теряет чужой ключ.
      await s.setConstructionC(136);
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect((j['constructionCByShape'] as Map)['oval'], 77);
    });
  });
}
