import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119, часть 2, раздел C: вид сверху овала — раскладка подписей (внутри
/// холста, попарно без пересечений), тап по каждой из четырёх осей ведёт в
/// своё поле, подсветка ошибочных осей доходит до реальных размерных линий.
/// С #194 вид сверху общий для всех форм (с ходом гофры), высота холста —
/// из раскладки по ширине.
void main() {
  const topWidth = 360.0; // ширина холста вида сверху в проверках геометрии

  const dfo = {
    'aOut': 365.0, 'bOut': 289.0, 'aIn': 288.8, 'bIn': 212.8,
  };
  const nearCircle = {
    'aOut': 365.0, 'bOut': 360.0, 'aIn': 350.0, 'bIn': 345.0,
  };
  const elongated = {
    'aOut': 800.0, 'bOut': 200.0, 'aIn': 700.0, 'bIn': 100.0,
  };
  const extreme = {
    'aOut': 1000.0, 'bOut': 100.0, 'aIn': 900.0, 'bIn': 50.0,
  };

  void expectLabelsFit(Map<String, Rect> rects, Size size, String what) {
    final canvas = Offset.zero & size;
    final entries = rects.entries.toList();
    for (final e in entries) {
      expect(canvas.contains(e.value.topLeft), isTrue,
          reason: '$what: ${e.key} topLeft вне холста');
      expect(canvas.contains(e.value.bottomRight), isTrue,
          reason: '$what: ${e.key} bottomRight вне холста');
    }
    for (var i = 0; i < entries.length; i++) {
      for (var j = i + 1; j < entries.length; j++) {
        expect(entries[i].value.overlaps(entries[j].value), isFalse,
            reason: '$what: ${entries[i].key} × ${entries[j].key} '
                '${entries[i].value} × ${entries[j].value}');
      }
    }
  }

  group('вид сверху: подписи внутри холста и без попарных пересечений', () {
    final widths = [360.0, 400.0, 600.0];
    final cases = <String, (Map<String, double>, String?, Set<String>)>{
      'DFO обычное': (dfo, null, {}),
      'почти круглый (A≈B)': (nearCircle, null, {}),
      'вытянутый (4:1)': (elongated, null, {}),
      'экстремально вытянутый (10:1 → клип 4:1)': (extreme, null, {}),
      'фокус A': (dfo, 'aOut', {}),
      'фокус B_in': (dfo, 'bIn', {}),
      'ошибка A/A_in': (dfo, null, {'aOut', 'aIn'}),
      'ошибка все четыре оси': (dfo, null, {'aOut', 'bOut', 'aIn', 'bIn'}),
    };
    for (final w in widths) {
      for (final c in cases.entries) {
        test('${c.key}, ${w.toInt()}пт', () {
          final g = topViewGeometry(
            shape: FilterShape.oval,
            values: c.value.$1,
            width: w,
            focusedKey: c.value.$2,
            errorKeys: c.value.$3,
          );
          expectLabelsFit(g.labels, g.size, c.key);
        });
      }
    }
  });

  group('подсветка ошибочных осей доходит до размерных линий', () {
    CalcInputs oval(double aOut, double bOut, double aIn, double bIn) =>
        CalcInputs(
          shape: FilterShape.oval,
          mode: CalcMode.byBeta,
          height: 660,
          capsHeight: 26,
          aOut: aOut,
          bOut: bOut,
          aIn: aIn,
          bIn: bIn,
          beta: 7,
        );

    test('переставленные оси → aOut и bOut', () {
      final r = FilterCalculator.calculate(oval(289, 365, 212.8, 288.8));
      final keys = errorDimensionKeys(r, FilterShape.oval);
      expect(keys, containsAll(['aOut', 'bOut']));
      // Каждому ключу ошибки соответствует реальная размерная линия.
      final rects = topViewGeometry(
          shape: FilterShape.oval,
          values: {'aOut': 289.0, 'bOut': 365.0, 'aIn': 212.8, 'bIn': 288.8},
          width: topWidth,
          errorKeys: keys).labels;
      for (final k in keys) {
        expect(rects.containsKey(k), isTrue, reason: 'ключ $k без линии');
      }
    });

    test('несогласованные оси → все четыре оси', () {
      final r = FilterCalculator.calculate(oval(366, 290, 290, 290));
      final keys = errorDimensionKeys(r, FilterShape.oval);
      expect(keys, containsAll(['aOut', 'bOut', 'aIn', 'bIn']));
    });

    test('ось ≤ 0 (размеры должны быть > 0) → все четыре оси', () {
      final r = FilterCalculator.calculate(oval(365, 289, 288.8, 0));
      expect(r.errors, contains('ОШИБКА: размеры должны быть > 0'));
      final keys = errorDimensionKeys(r, FilterShape.oval);
      expect(keys, containsAll(['aOut', 'bOut', 'aIn', 'bIn']));
      // Каждый ключ имеет реальную размерную линию вида сверху.
      final rects = topViewGeometry(
          shape: FilterShape.oval,
          values: {'aOut': 365.0, 'bOut': 289.0, 'aIn': 288.8, 'bIn': 0.0},
          width: topWidth,
          errorKeys: keys).labels;
      for (final k in keys) {
        expect(rects.containsKey(k), isTrue, reason: 'ключ $k без линии');
      }
    });
  });

  group('тап по каждой оси вида сверху ведёт в своё поле', () {
    final rDfo = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.oval,
      mode: CalcMode.byBeta,
      height: 660,
      capsHeight: 26,
      aOut: 365,
      bOut: 289,
      aIn: 288.8,
      bIn: 212.8,
      beta: 7,
    ));

    Future<void> pumpOval(
      WidgetTester tester, {
      required void Function(String) onTap,
    }) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CartridgeDiagram(
            shape: FilterShape.oval,
            values: dfo,
            result: rDfo,
            onDimensionTap: onTap,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    for (final key in ['aOut', 'aIn', 'bOut', 'bIn']) {
      testWidgets(key, (tester) async {
        final tapped = <String>[];
        await pumpOval(tester, onTap: tapped.add);
        final rect = topViewGeometry(
            shape: FilterShape.oval,
            values: dfo,
            width: 400,
            result: rDfo)
            .labels[key]!;
        // Холст вида сверху — по ключу (#194: высота из раскладки).
        final origin = tester.getTopLeft(find.byKey(kTopCanvasKey));
        await tester.tapAt(origin + rect.center);
        expect(tapped, [key]);
      });
    }
  });
}
