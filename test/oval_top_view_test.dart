import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119, часть 2, раздел C: вид сверху овала — раскладка подписей (внутри
/// холста, попарно без пересечений), тап по каждой из четырёх осей ведёт в
/// своё поле, подсветка ошибочных осей доходит до реальных размерных линий.
void main() {
  const topSize = Size(360, 160); // высота холста вида сверху в CartridgeDiagram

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
          final rects = ovalTopLabelRects(
            values: c.value.$1,
            size: Size(w, topSize.height),
            focusedKey: c.value.$2,
            errorKeys: c.value.$3,
          );
          expectLabelsFit(rects, Size(w, topSize.height), c.key);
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
      final rects = ovalTopLabelRects(
          values: {'aOut': 289.0, 'bOut': 365.0, 'aIn': 212.8, 'bIn': 288.8},
          size: topSize,
          errorKeys: keys);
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
      final rects = ovalTopLabelRects(
          values: {'aOut': 365.0, 'bOut': 289.0, 'aIn': 288.8, 'bIn': 0.0},
          size: topSize,
          errorKeys: keys);
      for (final k in keys) {
        expect(rects.containsKey(k), isTrue, reason: 'ключ $k без линии');
      }
    });
  });

  group('тап по каждой оси вида сверху ведёт в своё поле', () {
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
            result: FilterCalculator.calculate(const CalcInputs(
              shape: FilterShape.oval,
              mode: CalcMode.byBeta,
              height: 660,
              capsHeight: 26,
              aOut: 365,
              bOut: 289,
              aIn: 288.8,
              bIn: 212.8,
              beta: 7,
            )),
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
        final rect = ovalTopLabelRects(
            values: dfo, size: const Size(400, 160))[key]!;
        // Вид сверху — единственный CustomPaint высотой 160 (сечение 190,
        // гофра 150; Material Scaffold-а — полный лист).
        final finder = find.byWidgetPredicate(
            (w) => w is CustomPaint && w.size.height == 160);
        final origin = tester.getTopLeft(finder);
        await tester.tapAt(origin + rect.center);
        expect(tapped, [key]);
      });
    }
  });
}
