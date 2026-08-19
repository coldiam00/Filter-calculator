import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты схемы картриджа (#30): чистая логика коридора пропорций,
/// наборов размеров и маппинга ошибок на размерные линии.
void main() {
  group('коридор соотношения сторон 1:4 … 4:1', () {
    test('внутри коридора — без изменений', () {
      expect(clampToCorridor(1), 1);
      expect(clampToCorridor(2.5), 2.5);
      expect(clampToCorridor(0.25), 0.25);
      expect(clampToCorridor(4), 4);
    });

    test('снаружи — клипится: L=1000, D=100 не нитка', () {
      expect(clampToCorridor(100 / 1000), 0.25); // 1:10 → 1:4
      expect(clampToCorridor(10), 4); // 10:1 → 4:1
      expect(clampToCorridor(0.01), 0.25);
    });
  });

  group('наборы размеров по форме', () {
    test('цилиндр: L, h, D_out, D_in', () {
      final d = sectionDimensions(FilterShape.cylinder);
      expect(d.map((e) => e.label), ['L', 'h', 'D_out', 'D_in']);
      expect(d.map((e) => e.fieldKey),
          ['height', 'capsHeight', 'dOut', 'dIn']);
    });

    test('конус: L, h, D_верх, D_низ, D_in_низ', () {
      final d = sectionDimensions(FilterShape.cone);
      expect(d.map((e) => e.label),
          ['L', 'h', 'D_верх', 'D_низ', 'D_in_низ']);
      expect(d.map((e) => e.fieldKey),
          ['height', 'capsHeight', 'dOutTop', 'dOutBottom', 'dInBottom']);
    });

    test('гофра: H, W_факт, W_in — расчётные; t — поле ввода', () {
      final d = pleatDimensions();
      expect(d.map((e) => e.label), ['H', 'W_факт', 'W_in', 't']);
      expect(d.where((e) => e.fieldKey != null).single.fieldKey, 'thickness');
    });
  });

  group('маппинг ошибок на размеры', () {
    test('D_in ≥ D_out (цилиндр) → красные D_in и D_out', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 200,
        dIn: 260, // больше D_out — ошибка геометрии
        beta: 7,
        flow: 600,
      ));
      expect(r.errors, isNotEmpty);
      final keys = errorDimensionKeys(r, FilterShape.cylinder);
      expect(keys, containsAll(['dIn', 'dOut']));
    });

    test('D_in_низ ≥ D_низ (конус) → красные D_in_низ и D_низ', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cone,
        mode: CalcMode.byBeta,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 300, // больше D_низ — ошибка
        beta: 3,
        flow: 600,
      ));
      final keys = errorDimensionKeys(r, FilterShape.cone);
      expect(keys, containsAll(['dInBottom', 'dOutBottom']));
    });

    test('h ≥ L → красные h и L', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        capsHeight: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 600,
      ));
      expect(r.errors.any((e) => e.contains('h ≥ L')), isTrue);
      final keys = errorDimensionKeys(r, FilterShape.cylinder);
      expect(keys, containsAll(['capsHeight', 'height']));
    });

    test('смыкание складок у сердцевины → красный внутренний диаметр', () {
      // Очень маленький D_in при большой β — W_in < 2t+g.
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 40, // узкая сердцевина
        beta: 10,
        thickness: 0.9,
        flow: 600,
      ));
      expect(r.pleatStatus, PleatStatus.warning);
      expect(errorDimensionKeys(r, FilterShape.cylinder), contains('dIn'));
    });

    testWidgets('рендерится в светлой и тёмной теме (цвета из colorScheme)', (tester) async {
      const values = {
        'height': 600.0, 'dOut': 400.0, 'dIn': 260.0, 'capsHeight': 35.0,
        'thickness': 0.46,
      };
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        capsHeight: 35,
        flow: 600,
        thickness: 0.46,
      ));
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
            body: CartridgeDiagram(
              shape: FilterShape.cylinder,
              values: values,
              result: r,
              focusedKey: 'dOut',
            ),
          ),
        ));
        expect(find.byType(CustomPaint), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    });

    test('корректный расчёт — без красных размеров', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        capsHeight: 35,
        gap: 2,
        flow: 600,
        thickness: 0.46,
        permeability: 215,
      ));
      expect(r.errors, isEmpty);
      expect(errorDimensionKeys(r, FilterShape.cylinder), isEmpty);
    });
  });
}
