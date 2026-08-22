import 'dart:convert';

import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Модель карточки продукта (#80): JSON round-trip, copyWith сохраняет
/// фото и комментарий (образец #78), значения для открытия.
void main() {
  ProductCard sample() => ProductCard(
        name: 'ФВ-450',
        modeIndex: 0,
        values: const {
          'height': 600,
          'capsHeight': 30,
          'dOut': 400,
          'dIn': 260,
          'beta': 7,
        },
        dustType: 'Цементная',
        workMode: WorkMode.static_,
        dpAllowed: 200,
        gasTemperature: 80,
        aggressive: true,
        constructionC: 160,
        photos: const ['ph_1.jpg', 'ph_2.jpg'],
        comment: 'Завод «Север», линия 2',
      );

  test('JSON round-trip сохраняет всё, включая фото и комментарий', () {
    final c = sample();
    final restored =
        ProductCard.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(restored.name, c.name);
    expect(restored.modeIndex, c.modeIndex);
    expect(restored.values, c.values);
    expect(restored.material.name, c.material.name);
    expect(restored.dustType, c.dustType);
    expect(restored.workMode, WorkMode.static_);
    expect(restored.dpAllowed, 200);
    expect(restored.gasTemperature, 80);
    expect(restored.aggressive, isTrue);
    expect(restored.constructionC, 160);
    expect(restored.photos, ['ph_1.jpg', 'ph_2.jpg']);
    expect(restored.comment, c.comment);
  });

  test('пустые photos не пишутся в JSON (компактность, образец #61)', () {
    final c = ProductCard(name: 'X', modeIndex: 0, values: const {});
    expect(c.toJson().containsKey('photos'), isFalse);
    final restored = ProductCard.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(restored.photos, isEmpty);
    expect(restored.comment, isNull);
  });

  test('copyWith: перезапись размеров и переименование сохраняют '
      'фото и комментарий', () {
    final c = sample();
    final overwritten = c.copyWith(values: const {'height': 650});
    expect(overwritten.values, {'height': 650});
    expect(overwritten.photos, c.photos);
    expect(overwritten.comment, c.comment);

    final renamed = c.copyWith(name: 'ФВ-450М');
    expect(renamed.name, 'ФВ-450М');
    expect(renamed.photos, c.photos);
    expect(renamed.comment, c.comment);
  });

  test('cardValuesForOpen добавляет C, ΔP₀ и температуру к полям', () {
    final open = cardValuesForOpen(sample());
    expect(open['height'], 600);
    expect(open['constructionC'], 160);
    expect(open['dpAllowed'], 200);
    expect(open['gasTemperature'], 80);

    final noTemp = cardValuesForOpen(
        ProductCard(name: 'X', modeIndex: 0, values: const {}));
    expect(noTemp.containsKey('gasTemperature'), isFalse);
    expect(noTemp['dpAllowed'], 150); // дефолт
    expect(noTemp['constructionC'], 135);
  });
}
