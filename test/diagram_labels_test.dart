import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты раскладки подписей размеров схемы картриджа (#58):
/// Rect всех подписей попарно не пересекаются и целиком внутри холста
/// на матрице ширин × наборов значений × состояний (обычное/фокус/ошибка);
/// регрессия поведения — тап по размеру фокусирует поле ввода.
void main() {
  const sectionSize = Size(360, 190); // высота холста задана в CartridgeDiagram
  const pleatSize = Size(360, 150);

  const cylShort = {
    'height': 600.0, 'dOut': 325.0, 'dIn': 215.0, 'capsHeight': 35.0,
    'thickness': 0.46,
  };
  const cylLong = {
    'height': 1250.0, 'dOut': 800.0, 'dIn': 560.0, 'capsHeight': 40.0,
    'thickness': 0.6,
  };
  const coneVals = {
    'height': 1000.0, 'dOutTop': 338.0, 'dOutBottom': 225.0,
    'dInBottom': 135.47, 'capsHeight': 35.0, 'thickness': 0.6,
  };

  CalcResult calc(CalcInputs i) => FilterCalculator.calculate(i);

  final rCylOk = calc(const CalcInputs(
      shape: FilterShape.cylinder, mode: CalcMode.byBeta,
      height: 600, dOut: 325, dIn: 215, beta: 7, capsHeight: 35,
      gap: 2, flow: 600, thickness: 0.46, permeability: 215));
  final rCylErr = calc(const CalcInputs(
      shape: FilterShape.cylinder, mode: CalcMode.byBeta,
      height: 600, dOut: 200, dIn: 260, beta: 7, flow: 600));
  final rConeErr = calc(const CalcInputs(
      shape: FilterShape.cone, mode: CalcMode.byBeta,
      height: 1000, dOutTop: 338, dOutBottom: 225, dInBottom: 300,
      beta: 3, flow: 600));
  final rWarn = calc(const CalcInputs(
      shape: FilterShape.cylinder, mode: CalcMode.byBeta,
      height: 600, dOut: 400, dIn: 40, beta: 10, thickness: 0.9,
      flow: 600));

  void expectLabelsFit(Map<String, Rect> rects, Size size, String what) {
    final canvas = Offset.zero & size;
    final entries = rects.entries.toList();
    for (final e in entries) {
      expect(canvas.contains(e.value.topLeft), isTrue,
          reason: '$what: ${e.key} topLeft ${e.value.topLeft} вне $size');
      expect(canvas.contains(e.value.bottomRight), isTrue,
          reason: '$what: ${e.key} bottomRight ${e.value.bottomRight} вне $size');
    }
    for (var i = 0; i < entries.length; i++) {
      for (var j = i + 1; j < entries.length; j++) {
        expect(entries[i].value.overlaps(entries[j].value), isFalse,
            reason: '$what: ${entries[i].key} × ${entries[j].key} '
                '${entries[i].value} × ${entries[j].value}');
      }
    }
  }

  group('сечение: подписи внутри холста и без попарных пересечений', () {
    final widths = [360.0, 400.0, 600.0];
    final cases = <String, (FilterShape, Map<String, double>, String?, Set<String>)>{
      'цилиндр короткие обычное': (FilterShape.cylinder, cylShort, null, {}),
      'цилиндр длинные обычное': (FilterShape.cylinder, cylLong, null, {}),
      'цилиндр короткие фокус D_out': (
        FilterShape.cylinder, cylShort, 'dOut', {}),
      'цилиндр короткие фокус h': (
        FilterShape.cylinder, cylShort, 'capsHeight', {}),
      'цилиндр ошибка D_in≥D_out': (
        FilterShape.cylinder, cylShort, null,
        errorDimensionKeys(rCylErr, FilterShape.cylinder)),
      'конус обычное': (FilterShape.cone, coneVals, null, {}),
      'конус фокус D_in_низ': (
        FilterShape.cone, coneVals, 'dInBottom', {}),
      'конус ошибка D_in_низ≥D_низ': (
        FilterShape.cone, coneVals, null,
        errorDimensionKeys(rConeErr, FilterShape.cone)),
    };
    for (final w in widths) {
      for (final c in cases.entries) {
        test('${c.key}, ${w.toInt()}пт', () {
          final rects = sectionLabelRects(
            shape: c.value.$1,
            values: c.value.$2,
            size: Size(w, sectionSize.height),
            focusedKey: c.value.$3,
            errorKeys: c.value.$4,
          );
          expectLabelsFit(rects, Size(w, sectionSize.height), c.key);
        });
      }
    }
  });

  group('гофра: подписи внутри холста и без попарных пересечений', () {
    final widths = [360.0, 400.0, 600.0];
    final cases = <String, (CalcResult?, String?)>{
      'обычное': (rCylOk, null),
      'фокус t': (rCylOk, 'thickness'),
      'смыкание складок (warning, W_in красный)': (rWarn, null),
      'warning + фокус t': (rWarn, 'thickness'),
    };
    for (final w in widths) {
      for (final c in cases.entries) {
        test('${c.key}, ${w.toInt()}пт', () {
          final rects = pleatLabelRects(
            size: Size(w, pleatSize.height),
            result: c.value.$1,
            thickness: 0.46,
            focusedKey: c.value.$2,
          );
          expectLabelsFit(rects, Size(w, pleatSize.height), c.key);
        });
      }
    }

    test('warning-пояснение не пересекает подписи', () {
      // Строка «W_in < 2t + g …» рисуется в (16, bottom+56) высотой ~16
      // (раскладка #93). Проверяем через геометрию: подписи выше неё.
      final rects = pleatLabelRects(
          size: pleatSize, result: rWarn, thickness: 0.9);
      // bottom = высота - резерв warning (74): см. layout.
      final bottom = pleatSize.height - 74;
      final warnRow = Rect.fromLTWH(16, bottom + 56, 200, 16);
      for (final e in rects.entries) {
        expect(e.value.overlaps(warnRow), isFalse,
            reason: '${e.key} пересекает строку предупреждения');
      }
    });
  });

  group('регрессия поведения', () {
    Future<void> pumpDiagram(
      WidgetTester tester, {
      required void Function(String) onTap,
      String? focusedKey,
    }) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CartridgeDiagram(
            shape: FilterShape.cylinder,
            values: cylShort,
            result: rCylOk,
            focusedKey: focusedKey,
            onDimensionTap: onTap,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('тап по подписи D_out фокусирует поле dOut', (tester) async {
      final tapped = <String>[];
      await pumpDiagram(tester, onTap: tapped.add);
      final rect = sectionLabelRects(
          shape: FilterShape.cylinder,
          values: cylShort,
          size: const Size(400, 190))['dOut']!;
      final origin = tester.getTopLeft(find.byType(CustomPaint).first);
      await tester.tapAt(origin + rect.center);
      expect(tapped, ['dOut']);
    });

    testWidgets('тап по подписи t фокусирует поле thickness', (tester) async {
      final tapped = <String>[];
      await pumpDiagram(tester, onTap: tapped.add);
      final rect = pleatLabelRects(
          size: const Size(400, 150), result: rCylOk, thickness: 0.46)['t']!;
      final origin = tester.getTopLeft(find.byType(CustomPaint).last);
      await tester.tapAt(origin + rect.center);
      expect(tapped, ['thickness']);
    });

    testWidgets('расчётные размеры (W_факт) не интерактивны', (tester) async {
      final tapped = <String>[];
      await pumpDiagram(tester, onTap: tapped.add);
      // Тап в зону размерной линии W_факт (расчётная величина, fieldKey=null).
      final rect = pleatLabelRects(
          size: const Size(400, 150), result: rCylOk, thickness: 0.46)['W_факт']!;
      final origin = tester.getTopLeft(find.byType(CustomPaint).last);
      await tester.tapAt(origin + rect.center);
      expect(tapped, isEmpty);
    });
  });
}
