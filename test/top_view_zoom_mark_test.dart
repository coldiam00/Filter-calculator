// #196: отметка увеличенного сектора на виде сверху (#194, `zoomMark`).
//
// Охранный, без правки кода: рисунок общего вида сверху снимается с
// настоящего холста (painter из CustomPaint с kTopCanvasKey) на
// записывающий Canvas. Отметка — разомкнутая дуга толщиной 2 цветом
// onSurfaceVariant.
//   - шаг на экране < kDensePitchPx → отметка ровно одна, целиком снаружи
//     наружного контура (и рядом с ним), её угловой размер = угол сектора
//     zoomSectorGeometry(...).degrees;
//   - крупный шаг или нет расчёта → отметки нет.
// Проба «отметка не строится» (условие → if (false)) — в описании PR.
import 'dart:math' as math;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Canvas, который запоминает drawPath; остальное — мимо.
class _PathRecorder implements Canvas {
  final paths = <(Path, Paint)>[];

  @override
  void drawPath(Path path, Paint paint) => paths.add((path, paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  const cylVals = {
    'height': 600.0,
    'dOut': 400.0,
    'dIn': 260.0,
    'capsHeight': 30.0,
    'thickness': 0.6,
  };
  const sparseVals = {'dOut': 160.0, 'dIn': 100.0};

  // Частая гофра: N = 600 на ⌀400 — на телефоне шаг < 3 px.
  final rDense = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byN,
      height: 600,
      dOut: 400,
      dIn: 260,
      pleatCount: 600,
      capsHeight: 30,
      flow: 600,
      thickness: 0.3));
  // Редкая гофра: N = 33 на ⌀160 — шаг крупный на любой ширине.
  final rSparse = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      dOut: 160,
      dIn: 100,
      beta: 2,
      capsHeight: 30,
      gap: 2,
      flow: 600,
      thickness: 0.6));

  final widths = [264.0, 320.0, 360.0, 400.0, 600.0, 800.0, 1000.0];

  /// Вид сверху шириной [width]: отметки сектора (точки дуг) и центр с
  /// радиусом наружного контура.
  Future<({List<List<Offset>> marks, Offset center, double radius})> marksAt(
      WidgetTester tester,
      {required double width,
      required Map<String, double> values,
      CalcResult? result}) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: CartridgeDiagram(
                  shape: FilterShape.cylinder, values: values, result: result),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final canvas = find.byKey(kTopCanvasKey);
    final paint = tester.widget<CustomPaint>(canvas);
    expect(paint.size.width, width);
    final scheme = Theme.of(tester.element(canvas)).colorScheme;
    final rec = _PathRecorder();
    paint.painter!.paint(rec, paint.size);

    final marks = <List<Offset>>[];
    for (final (path, p) in rec.paths) {
      if (p.style != PaintingStyle.stroke ||
          p.strokeWidth != 2 ||
          // Paint хранит цвет во float32 — сравнение по ARGB, не по Color.
          p.color.toARGB32() != scheme.onSurfaceVariant.toARGB32()) {
        continue;
      }
      for (final m in path.computeMetrics()) {
        expect(m.isClosed, isFalse, reason: 'отметка — дуга, не контур');
        marks.add([
          for (var i = 0; i <= 48; i++)
            m.getTangentForOffset(m.length * i / 48)!.position,
        ]);
      }
    }
    final g = topViewGeometry(
        shape: FilterShape.cylinder,
        values: values,
        result: result,
        width: width);
    final outer = g.rings.first.outer;
    expect(outer.width, closeTo(outer.height, 1e-9), reason: 'цилиндр — круг');
    return (marks: marks, center: outer.center, radius: outer.width / 2);
  }

  group('частая гофра — отметка есть', () {
    for (final w in widths) {
      testWidgets('${w.toInt()} px', (tester) async {
        final g = topViewGeometry(
            shape: FilterShape.cylinder,
            values: cylVals,
            result: rDense,
            width: w);
        final (:marks, :center, :radius) =
            await marksAt(tester, width: w, values: cylVals, result: rDense);
        if (!g.zoom) {
          // Шаг на этой ширине уже крупный — сектора, а с ним и отметки, нет.
          expect(g.pitchPx, greaterThanOrEqualTo(kDensePitchPx));
          expect(marks, isEmpty, reason: 'сектора нет — отметки нет');
          return;
        }
        expect(g.pitchPx, lessThan(kDensePitchPx));
        expect(marks, hasLength(1), reason: 'шаг ${g.pitchPx} px');
        final arc = marks.single;

        for (final p in arc) {
          final d = (p - center).distance;
          expect(d, greaterThan(radius),
              reason: 'снаружи наружного контура: $p');
          expect(d, lessThan(radius + 12), reason: 'у контура: $p');
        }

        // Угловой размер — по концам дуги вокруг центра.
        double angle(Offset p) =>
            math.atan2(p.dy - center.dy, p.dx - center.dx);
        var sweep = angle(arc.last) - angle(arc.first);
        if (sweep > math.pi) sweep -= 2 * math.pi;
        if (sweep < -math.pi) sweep += 2 * math.pi;
        final inner = topViewGeometry(
                shape: FilterShape.cylinder,
                values: cylVals,
                result: rDense,
                width: w)
            .rings
            .first
            .inner!;
        final sector = zoomSectorGeometry(
            width: w,
            n: rDense.pleatCount!,
            depthRatio: 1 - inner.width / (2 * radius));
        // Точки пути хранятся во float32 — допуск 0,001°.
        expect(sweep.abs() * 180 / math.pi, closeTo(sector.degrees, 1e-3),
            reason: 'угол отметки = угол увеличенного сектора');
      });
    }

    testWidgets('на телефоне (264 px) сектор и отметка точно есть',
        (tester) async {
      final (:marks, center: _, radius: _) =
          await marksAt(tester, width: 264, values: cylVals, result: rDense);
      expect(marks, hasLength(1));
      expect(find.byKey(kZoomCanvasKey), findsOneWidget);
    });
  });

  group('отметки нет', () {
    for (final w in widths) {
      testWidgets('крупный шаг, ${w.toInt()} px', (tester) async {
        final g = topViewGeometry(
            shape: FilterShape.cylinder,
            values: sparseVals,
            result: rSparse,
            width: w);
        expect(g.zoom, isFalse);
        final (:marks, center: _, radius: _) = await marksAt(tester,
            width: w, values: sparseVals, result: rSparse);
        expect(marks, isEmpty);
        expect(find.byKey(kZoomCanvasKey), findsNothing);
      });
    }

    testWidgets('нет расчёта', (tester) async {
      final (:marks, center: _, radius: _) =
          await marksAt(tester, width: 264, values: cylVals);
      expect(marks, isEmpty);
    });
  });
}
