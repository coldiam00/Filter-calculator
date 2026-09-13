import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119: карточка и типоразмер овала загружаются, валидируются своей
/// веткой и подставляют размеры; старые карточки читаются как раньше
/// (форма «овал» — расширение, а не ломка формата).
void main() {
  group('карточка овала', () {
    test('shapeEnum понимает «oval»', () {
      final c = ProductCard.fromJson(const {
        'name': 'DFO Ultra-Web',
        'modeIndex': 2,
        'shape': 'oval',
        'entry': 'area',
        'values': <String, dynamic>{
          'height': 660,
          'aOut': 365,
          'bOut': 289,
          'aIn': 288.8,
          'bIn': 212.8,
        },
      });
      expect(c.shapeEnum, FilterShape.oval);
      expect(c.entryEnum, CardEntry.area);
      // Значения размеров доехали для открытия в расчёте.
      final open = cardValuesForOpen(c);
      expect(open['aOut'], 365);
      expect(open['bIn'], 212.8);
    });

    test('карточка овала переживает round-trip без потерь', () {
      final c = ProductCard.fromJson(const {
        'name': 'DFO',
        'modeIndex': 2,
        'shape': 'oval',
        'entry': 'beta',
        'values': <String, dynamic>{'aOut': 365, 'bOut': 289},
      });
      final restored = ProductCard.fromJson(c.toJson());
      expect(restored.shape, 'oval');
      expect(restored.shapeEnum, FilterShape.oval);
      expect(restored.values['aOut'], 365);
    });
  });

  group('типоразмер овала', () {
    test('fromJson разбирает «oval» и sizeValues подставляет размеры', () {
      final s = CartridgeSize.fromJson(const {
        'name': 'DFO 366×290×660',
        'shape': 'oval',
        'height': 660,
        'capsHeight': 26,
        'aOut': 365,
        'bOut': 289,
        'aIn': 288.8,
        'bIn': 212.8,
      });
      expect(s.shape, FilterShape.oval);
      expect(sizeValues(s), {
        'height': 660.0,
        'capsHeight': 26.0,
        'aOut': 365.0,
        'bOut': 289.0,
        'aIn': 288.8,
        'bIn': 212.8,
      });
    });

    test('валидация овала: корректный набор чист, ошибки называются', () {
      CartridgeSize oval({double? aOut, double? bOut, double? aIn,
          double? bIn}) =>
          CartridgeSize(
            name: 'Овал',
            shape: FilterShape.oval,
            height: 660,
            capsHeight: 26,
            aOut: aOut,
            bOut: bOut,
            aIn: aIn,
            bIn: bIn,
          );

      expect(
        validateCartridgeSize(oval(aOut: 365, bOut: 289, aIn: 288.8, bIn: 212.8),
            nameTaken: (_) => false),
        isEmpty,
        reason: 'полный набор овала валиден',
      );

      expect(
        validateCartridgeSize(oval(aOut: 365, bOut: 289, aIn: null, bIn: 212.8),
            nameTaken: (_) => false),
        contains('Для овала обязательны A, B, A_in и B_in'),
      );

      expect(
        validateCartridgeSize(oval(aOut: 289, bOut: 289, aIn: 300, bIn: 212.8),
            nameTaken: (_) => false),
        contains('A_in должен быть меньше A_out'),
      );

      expect(
        validateCartridgeSize(oval(aOut: 365, bOut: 212.8, aIn: 288.8, bIn: 289),
            nameTaken: (_) => false),
        contains('B_in должен быть меньше B_out'),
      );
    });

    test('round-trip типоразмера овала сохраняет оси и измеренный периметр',
        () {
      final s = CartridgeSize.fromJson(const {
        'name': 'Овал с замером',
        'shape': 'oval',
        'height': 660,
        'capsHeight': 26,
        'aOut': 365,
        'bOut': 289,
        'aIn': 288.8,
        'bIn': 212.8,
        'pOutMeasured': 1032.0,
      });
      final restored = CartridgeSize.fromJson(s.toJson());
      expect(restored.shape, FilterShape.oval);
      expect(restored.aOut, 365);
      expect(restored.pOutMeasured, 1032.0);
      expect(sizeValues(restored)['pOutMeasured'], 1032.0);
    });
  });

  group('старые карточки читаются как раньше (формат не сломан)', () {
    test('цилиндр и конус round-trip без изменений', () {
      for (final shape in ['cylinder', 'cone']) {
        final c = ProductCard.fromJson({
          'name': 'Старая $shape',
          'modeIndex': 0,
          'shape': shape,
          'entry': 'beta',
          'values': <String, dynamic>{'height': 600, 'dOut': 400, 'dIn': 260},
        });
        expect(c.shape, shape);
        expect(c.toJson()['shape'], shape);
        expect(c.shapeEnum, isNotNull);
      }
    });

    test('карточка без shape (формат 1) выводит форму из modeIndex', () {
      final c = ProductCard.fromJson(const {
        'name': 'Формат 1',
        'modeIndex': 0,
        'values': <String, dynamic>{'height': 600},
      });
      expect(c.shapeEnum, FilterShape.cylinder);
    });
  });
}
