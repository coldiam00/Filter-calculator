// #93: защита раскладки подписей схемы профиля гофры от регресса.
//
// Раскладка по макету docs/Раскладка-профиля-гофры.svg: H — слева,
// W_факт — сверху, W_in — снизу, t — справа выноской с жирной точкой
// на последней грани. Тесты фиксируют: непересечение подписей друг
// с другом и с зигзагом, стороны размещения, точку t НА пути зигзага,
// выноску от точки к подписи, отсутствие среза по краю (#76) и минимум
// 4 периода зигзага.
import 'dart:math' as math;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final rOk = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder, mode: CalcMode.byBeta,
      height: 600, dOut: 400, dIn: 260, beta: 7, capsHeight: 35,
      gap: 2, flow: 600, thickness: 0.46, permeability: 215));
  final rWarn = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder, mode: CalcMode.byBeta,
      height: 600, dOut: 400, dIn: 40, beta: 10, thickness: 0.9,
      flow: 600));

  /// Расстояние от точки до ломаной (по сегментам).
  double distToPolyline(Offset p, List<Offset> line) {
    var best = double.infinity;
    for (var i = 0; i + 1 < line.length; i++) {
      final a = line[i], b = line[i + 1];
      final ab = b - a;
      final t = ab.distance == 0
          ? 0.0
          : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) /
                  (ab.distance * ab.distance))
              .clamp(0.0, 1.0);
      best = math.min(best, (a + ab * t - p).distance);
    }
    return best;
  }

  Rect zigzagBounds(List<Offset> points) {
    var r = Rect.fromPoints(points[0], points[1]);
    for (final p in points.skip(2)) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r;
  }

  final widths = [320.0, 360.0, 400.0, 600.0, 800.0];
  final states = <String, (CalcResult, String?)>{
    'обычное': (rOk, null),
    'фокус t': (rOk, 'thickness'),
    'warning (W_in красный)': (rWarn, null),
    'warning + фокус t': (rWarn, 'thickness'),
  };

  group('подписи не пересекаются ни между собой, ни с зигзагом', () {
    for (final w in widths) {
      for (final s in states.entries) {
        test('${s.key}, ${w.toInt()}пт', () {
          final size = Size(w, 150);
          final g = pleatGeometry(
              size: size,
              result: s.value.$1,
              thickness: 0.46,
              focusedKey: s.value.$2);
          final canvas = Offset.zero & size;
          final zz = zigzagBounds(g.zigzag);
          final entries = g.labels.entries.toList();
          for (final e in entries) {
            expect(canvas.contains(e.value.topLeft), isTrue,
                reason: '${e.key} topLeft вне $size (#76)');
            expect(canvas.contains(e.value.bottomRight), isTrue,
                reason: '${e.key} bottomRight вне $size (#76)');
            expect(e.value.overlaps(zz), isFalse,
                reason: '${e.key} ${e.value} наезжает на зигзаг $zz');
          }
          for (var i = 0; i < entries.length; i++) {
            for (var j = i + 1; j < entries.length; j++) {
              expect(entries[i].value.overlaps(entries[j].value), isFalse,
                  reason: '${entries[i].key} × ${entries[j].key}: '
                      '${entries[i].value} × ${entries[j].value}');
            }
          }
        });
      }
    }
  });

  group('стороны размещения (макет #93)', () {
    for (final w in widths) {
      test('H слева, W_факт сверху, W_in снизу, t справа, ${w.toInt()}пт',
          () {
        final g = pleatGeometry(
            size: Size(w, 150), result: rOk, thickness: 0.46);
        final zz = zigzagBounds(g.zigzag);
        expect(g.labels['H']!.right, lessThanOrEqualTo(zz.left),
            reason: 'H обязан быть левее зигзага');
        expect(g.labels['W_факт']!.bottom, lessThanOrEqualTo(zz.top),
            reason: 'W_факт обязан быть выше зигзага');
        expect(g.labels['W_in']!.top, greaterThanOrEqualTo(zz.bottom),
            reason: 'W_in обязан быть ниже зигзага');
        expect(g.labels['t']!.left, greaterThanOrEqualTo(zz.right),
            reason: 't обязан быть правее зигзага');
      });
    }
  });

  group('выноска t', () {
    for (final w in widths) {
      test('точка на пути зигзага, выноска к подписи, ${w.toInt()}пт', () {
        final g = pleatGeometry(
            size: Size(w, 150), result: rOk, thickness: 0.46);
        // Жирная точка лежит НА пути зигзага (≤2 px), а не рядом.
        expect(distToPolyline(g.tDot, g.zigzag), lessThanOrEqualTo(2),
            reason: 'точка t ${g.tDot} не на зигзаге');
        // Ломаная выноски: от точки через колено к полочке у подписи.
        final label = g.labels['t']!;
        expect(g.tElbow.dy, lessThan(g.tDot.dy),
            reason: 'выноска идёт вправо-вверх');
        expect(g.tElbow.dx, greaterThan(g.tDot.dx));
        expect(g.tStubEnd.dx, greaterThan(g.tElbow.dx));
        expect(g.tStubEnd.dy, g.tElbow.dy,
            reason: 'полочка горизонтальна');
        expect(label.left - g.tStubEnd.dx, inInclusiveRange(2, 10),
            reason: 'подпись t сразу за полочкой');
        expect((label.center.dy - g.tStubEnd.dy).abs(), lessThanOrEqualTo(4),
            reason: 'подпись t по высоте полочки');
        // Точка на ПОСЛЕДНЕЙ грани: правее центра зигзага.
        final zz = zigzagBounds(g.zigzag);
        expect(g.tDot.dx, greaterThan((zz.left + zz.right) / 2));
      });
    }
  });

  group('зигзаг', () {
    test('не менее 4 полных периодов на всех ширинах', () {
      for (final w in widths) {
        final g = pleatGeometry(
            size: Size(w, 150), result: rOk, thickness: 0.46);
        expect(g.periods, greaterThanOrEqualTo(4),
            reason: '${w.toInt()}пт: периодов ${g.periods}');
        // Период = вершина + корень: 1 + 2·periods точек ломаной.
        expect(g.zigzag.length, 1 + 2 * g.periods);
      }
    });

    test('мелкая гофра (β=1) тоже даёт ≥4 периодов', () {
      final rFlat = FilterCalculator.calculate(const CalcInputs(
          shape: FilterShape.cylinder, mode: CalcMode.byBeta,
          height: 600, dOut: 400, dIn: 260, beta: 1, capsHeight: 35,
          gap: 2, flow: 600, thickness: 0.46, permeability: 215));
      final g = pleatGeometry(
          size: const Size(360, 150), result: rFlat, thickness: 0.46);
      expect(g.periods, greaterThanOrEqualTo(4));
      final zz = zigzagBounds(g.zigzag);
      expect(zz.right, lessThanOrEqualTo(360),
          reason: 'зигзаг не вылезает за холст');
    });
  });
}
