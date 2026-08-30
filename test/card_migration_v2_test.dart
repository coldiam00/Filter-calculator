import 'dart:convert';

import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

/// Миграция «Базы» на формат 2 (#63, B7): карточки 2.1.1
/// (formatVersion 1 или без него) читаются через маппинг modeIndex,
/// попадают на правильную вкладку с правильным водящим полем и без
/// потери значений; round-trip формата 2; неизвестная форма не роняет
/// чтение и не пропадает молча.
void main() {
  const legacyValues = {
    'height': 600.0,
    'capsHeight': 35.0,
    'dOut': 400.0,
    'dIn': 260.0,
    'dOutTop': 338.0,
    'dOutBottom': 225.0,
    'dInBottom': 135.47,
    'beta': 7.0,
    'targetArea': 10.0,
    'thickness': 0.46,
    'kEff': 1.0,
    'gap': 2.0,
    'flow': 600.0,
  };

  /// JSON карточки 2.1.1: без shape/entry, formatVersion 1 или вовсе
  /// без версии (записи самых первых сборок).
  Map<String, dynamic> legacyJson(int modeIndex, {bool withVersion = true}) =>
      {
        if (withVersion) 'formatVersion': 1,
        'name': 'Карточка $modeIndex',
        'modeIndex': modeIndex,
        'values': legacyValues,
        'dustType': 'Ручной ввод',
        'workMode': 'pulse',
        'dpAllowed': 150,
        'aggressive': false,
        'constructionC': 135,
        'createdAt': '2026-08-01T10:00:00.000',
      };

  group('чтение карточек 2.1.1 (формат 1)', () {
    // Маппинг #63: 0 → (cylinder, beta), 1 → (cylinder, area),
    // 2 → (cone, beta), 3 → (cone, area).
    final expected = {
      0: (FilterShape.cylinder, CardEntry.beta),
      1: (FilterShape.cylinder, CardEntry.area),
      2: (FilterShape.cone, CardEntry.beta),
      3: (FilterShape.cone, CardEntry.area),
    };

    for (final withVersion in [true, false]) {
      for (final modeIndex in [0, 1, 2, 3]) {
        test('modeIndex $modeIndex '
            '${withVersion ? '(formatVersion: 1)' : '(без версии)'}',
            () {
          final c = ProductCard.fromJson(legacyJson(modeIndex,
              withVersion: withVersion));
          final (shape, entry) = expected[modeIndex]!;
          // Правильная форма и водящее поле.
          expect(c.shapeEnum, shape);
          expect(c.entryEnum, entry);
          // Попадает на правильную вкладку: kModes.indexWhere по форме.
          final tab = kModes.indexWhere((m) => m.shape == c.shapeEnum);
          expect(tab, greaterThanOrEqualTo(0));
          expect(tab, shape == FilterShape.cylinder ? 0 : 1);
          // modeIndex сохранён (З4: поле не удалено).
          expect(c.modeIndex, modeIndex);
          // Значения не потеряны.
          expect(c.values, legacyValues);
          expect(c.name, 'Карточка $modeIndex');
        });
      }
    }

    test('вкладка содержит поле водящего режима карточки', () {
      // Водящее поле из entry присутствует среди полей вкладки формы —
      // открытие восстановит его (логика экрана, #63).
      for (final modeIndex in [0, 1, 2, 3]) {
        final c = ProductCard.fromJson(legacyJson(modeIndex));
        final tab = kModes.firstWhere((m) => m.shape == c.shapeEnum);
        final drivingKey = switch (c.entryEnum) {
          CardEntry.area => 'targetArea',
          CardEntry.count => 'pleatCount',
          CardEntry.density => 'pleatDensity',
          CardEntry.beta => 'beta',
        };
        expect(tab.fields.any((f) => f.key == drivingKey), isTrue,
            reason: 'modeIndex $modeIndex');
      }
    });
  });

  group('формат 2', () {
    test('round-trip: карточка 2.2.0 читается без потерь', () {
      final c = ProductCard(
        name: 'ФВ-450',
        modeIndex: 1,
        shape: 'cone',
        entry: 'count',
        values: const {
          'height': 1000,
          'dOutTop': 338,
          'dOutBottom': 225,
          'dInBottom': 135.47,
          'pleatCount': 61,
        },
        dustType: 'Цементная',
        workMode: WorkMode.static_,
        dpAllowed: 200,
        gasTemperature: 80,
        aggressive: true,
        constructionC: 160,
        photos: const ['ph_1.jpg'],
        comment: 'Завод «Север»',
      );
      final json = c.toJson();
      // В JSON — строки, не индексы (#63).
      expect(json['formatVersion'], 2);
      expect(json['shape'], 'cone');
      expect(json['entry'], 'count');
      expect(json['modeIndex'], 1); // пишется для обратной совместимости

      final restored = ProductCard.fromJson(
          jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(restored.name, c.name);
      expect(restored.modeIndex, c.modeIndex);
      expect(restored.shape, 'cone');
      expect(restored.entry, 'count');
      expect(restored.shapeEnum, FilterShape.cone);
      expect(restored.entryEnum, CardEntry.count);
      expect(restored.values, c.values);
      expect(restored.dustType, c.dustType);
      expect(restored.workMode, WorkMode.static_);
      expect(restored.dpAllowed, 200);
      expect(restored.gasTemperature, 80);
      expect(restored.aggressive, isTrue);
      expect(restored.constructionC, 160);
      expect(restored.photos, ['ph_1.jpg']);
      expect(restored.comment, c.comment);
    });

    test('неизвестная форма: чтение не падает, карточка не пропадает, '
        'но не открывается ни на одной вкладке (#63)', () {
      // Карточка из будущей версии (овал) — shape неизвестен этой сборке.
      final json = legacyJson(0)
        ..['formatVersion'] = 2
        ..['shape'] = 'oval'
        ..['entry'] = 'beta';
      final c = ProductCard.fromJson(json); // не бросает
      expect(c.shape, 'oval'); // строка сохранена (round-trip не теряет)
      expect(c.shapeEnum, isNull);
      // Ни одна вкладка её не принимает (как в фильтре _shapeCards).
      expect(kModes.any((m) => m.shape == c.shapeEnum), isFalse);
      // Обратная запись сохраняет неизвестное значение.
      expect(c.toJson()['shape'], 'oval');
    });
  });
}
