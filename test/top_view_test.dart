// #194: вид сверху с реальным ходом гофры вместо фрагмента профиля.
//
// Защищает: число складок на рисунке = N результата (все три формы);
// увеличенный сектор — только при шаге на экране мельче порога; тап по
// H / W_факт / W_in ничего не делает, по t и контурам — ведёт в поле;
// без расчёта — контуры без гофры и «N — нет расчёта»; у конуса два
// кольца (низ сплошной, верх штриховой); подписи с числами по #177 не
// налезают друг на друга и не выходят за холст, включая 320 px (#58);
// подсветка ошибок, в том числе контроль W_in.
import 'dart:math' show cos, sin;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CalcResult calc(CalcInputs i) => FilterCalculator.calculate(i);

  const cylVals = {
    'height': 600.0,
    'dOut': 400.0,
    'dIn': 260.0,
    'capsHeight': 30.0,
    'thickness': 0.6,
  };
  const coneVals = {
    'height': 1000.0,
    'dOutTop': 338.0,
    'dOutBottom': 225.0,
    'dInBottom': 135.47,
    'capsHeight': 35.0,
    'thickness': 0.6,
  };
  const ovalVals = {
    'height': 660.0,
    'capsHeight': 26.0,
    'aOut': 365.0,
    'bOut': 289.0,
    'aIn': 288.8,
    'bIn': 212.8,
    'thickness': 0.5,
  };

  final rCyl = calc(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      dOut: 400,
      dIn: 260,
      beta: 7,
      capsHeight: 30,
      gap: 2,
      flow: 600,
      thickness: 0.6,
      permeability: 215));
  final rCone = calc(const CalcInputs(
      shape: FilterShape.cone,
      mode: CalcMode.byBeta,
      height: 1000,
      dOutTop: 338,
      dOutBottom: 225,
      dInBottom: 135.47,
      beta: 3,
      capsHeight: 35,
      flow: 600,
      thickness: 0.6));
  final rOval = calc(const CalcInputs(
      shape: FilterShape.oval,
      mode: CalcMode.byBeta,
      height: 660,
      capsHeight: 26,
      aOut: 365,
      bOut: 289,
      aIn: 288.8,
      bIn: 212.8,
      beta: 7,
      thickness: 0.5));
  // Частая гофра: N = 600 на ⌀400 — на телефоне шаг < 3 px.
  final rDense = calc(const CalcInputs(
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
  final rSparse = calc(const CalcInputs(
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
  final rWarn = calc(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      dOut: 400,
      dIn: 40,
      beta: 10,
      thickness: 0.9,
      flow: 600));

  // 264 — холст на телефоне 320 px (ListView 12+12, Card 4+4, отступ
  // 12+12); 320…800 — ширины бывшего pleat_label_layout_test; 1000 —
  // широкий экран.
  final widths = [264.0, 320.0, 360.0, 400.0, 600.0, 800.0, 1000.0];

  group('число складок на рисунке = N результата', () {
    for (final (name, shape, values, r) in [
      ('цилиндр', FilterShape.cylinder, cylVals, rCyl),
      ('конус', FilterShape.cone, coneVals, rCone),
      ('овал', FilterShape.oval, ovalVals, rOval),
      ('цилиндр, частая гофра N=600', FilterShape.cylinder, cylVals, rDense),
    ]) {
      test(name, () {
        expect(r.pleatCount, isNotNull);
        for (final w in widths) {
          final g = topViewGeometry(
              shape: shape, values: values, result: r, width: w);
          expect(g.peaks, r.pleatCount, reason: '$name, $w: вершин ≠ N');
          expect(g.roots, r.pleatCount, reason: '$name, $w: корней ≠ N');
        }
      });
    }
  });

  group('увеличенный сектор — только при шаге мельче порога', () {
    test('решение по шагу на экране: < $kDensePitchPx px — сектор', () {
      for (final w in widths) {
        for (final r in [rCyl, rDense, rSparse]) {
          final g = topViewGeometry(
              shape: FilterShape.cylinder,
              values: cylVals,
              result: r,
              width: w);
          expect(g.zoom, g.pitchPx! < kDensePitchPx,
              reason: '$w: шаг ${g.pitchPx}');
        }
      }
    });

    test('N=600 на телефоне — сектор есть; N=33 — нет ни на одной ширине', () {
      expect(
          topViewGeometry(
                  shape: FilterShape.cylinder,
                  values: cylVals,
                  result: rDense,
                  width: 264)
              .zoom,
          isTrue);
      for (final w in widths) {
        expect(
            topViewGeometry(
                    shape: FilterShape.cylinder,
                    values: const {'dOut': 160, 'dIn': 100},
                    result: rSparse,
                    width: w)
                .zoom,
            isFalse,
            reason: '$w');
      }
    });

    test('в секторе складки различимы: шаг на дуге ≥ 8 px', () {
      for (final n in [125, 600, 5000]) {
        final z = zoomSectorGeometry(width: 264, n: n, depthRatio: 0.35);
        expect(z.degrees, lessThanOrEqualTo(kZoomSectorDeg + 1e-9));
        final pitch = z.radius * 2 * 3.141592653589793 / n;
        expect(pitch, greaterThanOrEqualTo(8 - 1e-9), reason: 'N=$n');
        expect(z.folds, greaterThanOrEqualTo(1));
      }
    });

    Future<void> pump(WidgetTester tester, CalcResult r) async {
      tester.view.physicalSize = const Size(320, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: CartridgeDiagram(
                    shape: FilterShape.cylinder,
                    values: cylVals,
                    result: r,
                  ),
                ),
              ),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('частая гофра на телефоне — холст сектора и подпись',
        (tester) async {
      await pump(tester, rDense);
      expect(find.byKey(kZoomCanvasKey), findsOneWidget);
      expect(find.textContaining('Увеличенный сектор'), findsOneWidget);
      expect(tester.getSize(find.byKey(kTopCanvasKey)).width, 264);
    });

    testWidgets('редкая гофра — сектора нет', (tester) async {
      await pump(tester, rSparse);
      expect(find.byKey(kZoomCanvasKey), findsNothing);
      expect(find.textContaining('Увеличенный сектор'), findsNothing);
    });
  });

  group('точка t — на грани складки', () {
    for (final (shape, values, r) in [
      (FilterShape.cylinder, cylVals, rCyl),
      (FilterShape.cone, coneVals, rCone),
      (FilterShape.oval, ovalVals, rOval),
    ]) {
      test('$shape', () {
        for (final w in widths) {
          final g = topViewGeometry(
              shape: shape, values: values, result: r, width: w);
          // Расстояние до ломаной зигзага (замкнутой).
          final zz = [...g.zigzag, g.zigzag.first];
          var best = double.infinity;
          for (var i = 0; i + 1 < zz.length; i++) {
            final a = zz[i], ab = zz[i + 1] - zz[i];
            final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
            final k = len2 == 0
                ? 0.0
                : (((g.tDot - a).dx * ab.dx + (g.tDot - a).dy * ab.dy) / len2)
                    .clamp(0.0, 1.0);
            best = best < (a + ab * k - g.tDot).distance
                ? best
                : (a + ab * k - g.tDot).distance;
          }
          expect(best, lessThanOrEqualTo(1),
              reason: '$shape $w: t не на грани');
        }
      });
    }
  });

  group('нет расчёта', () {
    test('контуры без гофры, без сектора', () {
      for (final shape in FilterShape.values) {
        final values = switch (shape) {
          FilterShape.cylinder => cylVals,
          FilterShape.cone => coneVals,
          FilterShape.oval => ovalVals,
        };
        final g = topViewGeometry(shape: shape, values: values, width: 360);
        expect(g.peaks, 0, reason: '$shape');
        expect(g.zoom, isFalse);
        expect(g.rings.any((r) => r.pleated), isFalse);
        expect(g.texts['H'], 'H', reason: 'расчётная без числа (#177)');
        expect(g.texts['W_факт'], 'W_факт');
        expect(g.texts['W_in'], 'W_in');
      }
      expect(pleatCountCaption(null), 'N — нет расчёта');
    });

    testWidgets('подпись «N — нет расчёта»', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child:
                CartridgeDiagram(shape: FilterShape.cylinder, values: cylVals),
          ),
        ),
      ));
      expect(
          find.text('Вид сверху — ход гофры · N — нет расчёта · '
              'схематично, не в масштабе'),
          findsOneWidget);
      expect(find.textContaining('N = '), findsNothing);
    });

    testWidgets('с расчётом — «N = …» и «мм» один раз под схемой',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CartridgeDiagram(
                shape: FilterShape.cylinder, values: cylVals, result: rCyl),
          ),
        ),
      ));
      expect(
          find.text('Вид сверху — ход гофры · N = ${rCyl.pleatCount} · '
              'схематично, не в масштабе'),
          findsOneWidget);
      expect(find.text('Размеры — в мм'), findsOneWidget);
      expect(find.textContaining('Фрагмент профиля'), findsNothing);
    });
  });

  group('у конуса два кольца', () {
    test('низ — сплошной, верх — штриховой; оба с гофрой и подписаны', () {
      final n = rCone.pleatCount!;
      final h = rCone.pleatHeight!;
      for (final w in widths) {
        final g = topViewGeometry(
            shape: FilterShape.cone, values: coneVals, result: rCone, width: w);
        expect(g.rings, hasLength(2));
        final low = g.rings.singleWhere((r) => r.tag == 'низ');
        final high = g.rings.singleWhere((r) => r.tag == 'верх');
        expect(low.dashed, isFalse);
        expect(high.dashed, isTrue);
        // Одно и то же N на обоих кольцах: вершина + корень на складку.
        expect(low.zigzag, hasLength(2 * n), reason: '$w: низ');
        expect(high.zigzag, hasLength(2 * n), reason: '$w: верх');
        // D_верх > D_низ — верхнее кольцо больше нижнего.
        expect(high.outer.width, greaterThan(low.outer.width));
        // Внутренний контур верха = D_верх − 2·H (H из результата ядра),
        // в тех же пропорциях, что наружный D_верх.
        expect(high.inner!.width / high.outer.width,
            closeTo((338 - 2 * h) / 338, 1e-9),
            reason: '$w: D_in_верх ≠ D_верх − 2·pleatHeight');
        expect(g.labels.keys, containsAll(['низ', 'верх']));
        expect(g.texts['dOutTop'], 'D_верх = 338');
        expect(g.texts['dOutBottom'], 'D_низ = 225');
        expect(g.texts['dInBottom'], 'D_in_низ = 135.47');
        // D_in_верх числом не подписывается: ядро его не выдаёт.
        expect(g.texts.values.where((t) => t.contains('D_in_верх')), isEmpty);
      }
    });

    test('нет расчёта — верх только наружным контуром, без гофры', () {
      final g = topViewGeometry(
          shape: FilterShape.cone, values: coneVals, width: 360);
      final high = g.rings.singleWhere((r) => r.tag == 'верх');
      expect(high.inner, isNull);
      expect(high.pleated, isFalse);
    });

    test('D_верх − 2·H ≤ 0 — верх только наружным контуром, без ошибки', () {
      // H = pleatHeight ≈ 44.8 мм, D_верх = 80 → D_верх − 2·H < 0.
      final g = topViewGeometry(
          shape: FilterShape.cone,
          values: {...coneVals}..['dOutTop'] = 80.0,
          result: rCone,
          width: 360);
      expect(rCone.pleatHeight! * 2, greaterThan(80));
      final high = g.rings.singleWhere((r) => r.tag == 'верх');
      expect(high.inner, isNull);
      expect(high.pleated, isFalse);
      expect(g.red, isEmpty);
    });

    test('цилиндр и овал — одно кольцо', () {
      for (final (shape, values) in [
        (FilterShape.cylinder, cylVals),
        (FilterShape.oval, ovalVals),
      ]) {
        final g = topViewGeometry(shape: shape, values: values, width: 360);
        expect(g.rings, hasLength(1), reason: '$shape');
      }
    });
  });

  group('числа у обозначений (#177)', () {
    test('входные — как в полях, расчётные — как в результатах', () {
      final g = topViewGeometry(
          shape: FilterShape.cylinder,
          values: cylVals,
          result: rCyl,
          width: 360);
      expect(g.texts['dOut'], 'D_out = 400');
      expect(g.texts['dIn'], 'D_in = 260');
      expect(g.texts['thickness'], 't = 0.6');
      expect(g.texts['H'], 'H = ${rCyl.pleatHeight!.toStringAsFixed(2)}');
      expect(
          g.texts['W_факт'], 'W_факт = ${rCyl.pitchFact!.toStringAsFixed(2)}');
      expect(g.texts['W_in'], 'W_in = ${rCyl.pitchInner!.toStringAsFixed(2)}');
    });

    test('пустое поле — только обозначение, без «= 0»', () {
      final g = topViewGeometry(
          shape: FilterShape.cylinder, values: const {'dOut': 400}, width: 360);
      expect(g.texts['dIn'], 'D_in');
      expect(g.texts['thickness'], 't');
    });

    test('овал: оси A, A_in, B, B_in', () {
      final g = topViewGeometry(
          shape: FilterShape.oval, values: ovalVals, result: rOval, width: 360);
      expect(g.texts['aOut'], 'A = 365');
      expect(g.texts['aIn'], 'A_in = 288.8');
      expect(g.texts['bOut'], 'B = 289');
      expect(g.texts['bIn'], 'B_in = 212.8');
    });
  });

  group('подсветка ошибок', () {
    test('смыкание у сердцевины: красные W_in и D_in', () {
      expect(rWarn.pleatStatus, PleatStatus.warning);
      final g = topViewGeometry(
          shape: FilterShape.cylinder,
          values: const {'dOut': 400, 'dIn': 40, 'thickness': 0.9},
          result: rWarn,
          width: 360,
          errorKeys: errorDimensionKeys(rWarn, FilterShape.cylinder));
      expect(g.red, containsAll(['W_in', 'dIn']));
    });

    test('корректный расчёт — ничего красного', () {
      final g = topViewGeometry(
          shape: FilterShape.cylinder,
          values: cylVals,
          result: rCyl,
          width: 360,
          errorKeys: errorDimensionKeys(rCyl, FilterShape.cylinder));
      expect(g.red, isEmpty);
    });

    testWidgets('строка пояснения W_in < 2t + g под видом сверху',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CartridgeDiagram(
                shape: FilterShape.cylinder,
                values: const {'dOut': 400, 'dIn': 40, 'thickness': 0.9},
                result: rWarn),
          ),
        ),
      ));
      expect(find.text('W_in < 2t + g — складки сомкнуты у сердцевины'),
          findsOneWidget);
    });
  });

  group('подписи внутри холста и без наложений (#58), 264…1000 px', () {
    final cases = <String,
        (FilterShape, Map<String, double>, CalcResult?, String?, Set<String>)>{
      'цилиндр': (FilterShape.cylinder, cylVals, rCyl, null, {}),
      'цилиндр без расчёта': (FilterShape.cylinder, cylVals, null, null, {}),
      'цилиндр фокус t': (FilterShape.cylinder, cylVals, rCyl, 'thickness', {}),
      'цилиндр частая гофра': (
        FilterShape.cylinder,
        cylVals,
        rDense,
        'dOut',
        {}
      ),
      'цилиндр смыкание (W_in, D_in красные)': (
        FilterShape.cylinder,
        const {'dOut': 400, 'dIn': 40, 'thickness': 0.9},
        rWarn,
        null,
        errorDimensionKeys(rWarn, FilterShape.cylinder)
      ),
      'цилиндр длинные числа': (
        FilterShape.cylinder,
        const {'dOut': 1000.55, 'dIn': 999.45, 'thickness': 0.55},
        rCyl,
        null,
        {}
      ),
      'конус': (FilterShape.cone, coneVals, rCone, null, {}),
      'конус фокус D_in_низ': (
        FilterShape.cone,
        coneVals,
        rCone,
        'dInBottom',
        {}
      ),
      'конус без расчёта': (FilterShape.cone, coneVals, null, null, {}),
      'овал': (FilterShape.oval, ovalVals, rOval, null, {}),
      'овал ошибка всех осей': (
        FilterShape.oval,
        ovalVals,
        null,
        null,
        {'aOut', 'bOut', 'aIn', 'bIn'}
      ),
      'овал вытянутый 10:1': (
        FilterShape.oval,
        const {'aOut': 1000, 'bOut': 100, 'aIn': 900, 'bIn': 50},
        null,
        'bIn',
        {}
      ),
    };
    for (final w in widths) {
      for (final c in cases.entries) {
        test('${c.key}, ${w.toInt()} px', () {
          final (shape, values, r, focus, errors) = c.value;
          final g = topViewGeometry(
              shape: shape,
              values: values,
              result: r,
              width: w,
              focusedKey: focus,
              errorKeys: errors);
          expect(g.size.width, w);
          final canvas = Offset.zero & g.size;
          final entries = g.labels.entries.toList();
          for (final e in entries) {
            expect(canvas.contains(e.value.topLeft), isTrue,
                reason: '${e.key} ${e.value} вне ${g.size}');
            expect(canvas.contains(e.value.bottomRight), isTrue,
                reason: '${e.key} ${e.value} вне ${g.size}');
          }
          for (var i = 0; i < entries.length; i++) {
            for (var j = i + 1; j < entries.length; j++) {
              expect(entries[i].value.overlaps(entries[j].value), isFalse,
                  reason: '${entries[i].key} × ${entries[j].key}: '
                      '${entries[i].value} × ${entries[j].value}');
            }
          }
          // Подписи не заходят на зигзаг ни одного кольца.
          for (final ring in g.rings.where((r) => r.pleated)) {
            var zz = Rect.fromPoints(ring.zigzag[0], ring.zigzag[1]);
            for (final p in ring.zigzag.skip(2)) {
              zz = zz.expandToInclude(Rect.fromPoints(p, p));
            }
            for (final e in entries) {
              expect(e.value.overlaps(zz), isFalse,
                  reason: '${e.key} ${e.value} наезжает на зигзаг '
                      '«${ring.tag}» $zz');
            }
          }
          // Выноски ведут к своим подписям.
          for (final e in g.leaders.entries) {
            final label = g.labels[e.key]!;
            expect((e.value.last.dx - label.left).abs(), lessThanOrEqualTo(4),
                reason: '${e.key}: выноска не у подписи');
            expect(e.value.last.dy, closeTo(label.center.dy, 0.5));
          }
        });
      }
    }

    test('сечение на 264 и 320 px — подписи с числами не налезают', () {
      for (final w in [264.0, 320.0]) {
        for (final (shape, values) in [
          (FilterShape.cylinder, cylVals),
          (FilterShape.cone, coneVals),
          (FilterShape.oval, ovalVals),
        ]) {
          final size = Size(w, 190);
          final rects =
              sectionLabelRects(shape: shape, values: values, size: size);
          final canvas = Offset.zero & size;
          final entries = rects.entries.toList();
          for (final e in entries) {
            expect(canvas.contains(e.value.topLeft), isTrue);
            expect(canvas.contains(e.value.bottomRight), isTrue,
                reason: '$shape $w ${e.key}');
          }
          for (var i = 0; i < entries.length; i++) {
            for (var j = i + 1; j < entries.length; j++) {
              expect(entries[i].value.overlaps(entries[j].value), isFalse,
                  reason: '$shape $w ${entries[i].key} × ${entries[j].key}');
            }
          }
        }
      }
    });
  });

  group('тап по подписям вида сверху', () {
    Future<List<String>> tapLabel(WidgetTester tester, FilterShape shape,
        Map<String, double> values, CalcResult r, String key) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final tapped = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CartridgeDiagram(
              shape: shape,
              values: values,
              result: r,
              onDimensionTap: tapped.add,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final g = topViewGeometry(
          shape: shape,
          values: values,
          result: r,
          width: 400,
          errorKeys: errorDimensionKeys(r, shape));
      final origin = tester.getTopLeft(find.byKey(kTopCanvasKey));
      await tester.tapAt(origin + g.labels[key]!.center);
      return tapped;
    }

    testWidgets('t → поле толщины', (tester) async {
      expect(
          await tapLabel(
              tester, FilterShape.cylinder, cylVals, rCyl, 'thickness'),
          ['thickness']);
    });

    for (final key in ['H', 'W_факт', 'W_in']) {
      testWidgets('$key — расчётная, тап ничего не делает', (tester) async {
        expect(await tapLabel(tester, FilterShape.cylinder, cylVals, rCyl, key),
            isEmpty);
      });
    }

    testWidgets('тап по верхнему кольцу конуса — поле D_верх', (tester) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final tapped = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CartridgeDiagram(
              shape: FilterShape.cone,
              values: coneVals,
              result: rCone,
              onDimensionTap: tapped.add,
            ),
          ),
        ),
      ));
      final g = topViewGeometry(
          shape: FilterShape.cone, values: coneVals, result: rCone, width: 400);
      final high = g.rings.singleWhere((r) => r.tag == 'верх');
      // Середина полосы верхнего кольца, слева вверху — там нет подписей.
      final r = (high.outer.width + high.inner!.width) / 4;
      const a = 200 * 3.141592653589793 / 180;
      final at = high.outer.center + Offset(r * cos(a), r * sin(a));
      await tester.tapAt(tester.getTopLeft(find.byKey(kTopCanvasKey)) + at);
      expect(tapped, ['dOutTop']);
    });

    testWidgets('метки «низ»/«верх» конуса не интерактивны', (tester) async {
      for (final key in ['низ', 'верх']) {
        expect(await tapLabel(tester, FilterShape.cone, coneVals, rCone, key),
            isEmpty);
      }
    });

    for (final (shape, values, r, key) in [
      (FilterShape.cylinder, cylVals, rCyl, 'dOut'),
      (FilterShape.cylinder, cylVals, rCyl, 'dIn'),
      (FilterShape.cone, coneVals, rCone, 'dOutTop'),
      (FilterShape.cone, coneVals, rCone, 'dOutBottom'),
      (FilterShape.cone, coneVals, rCone, 'dInBottom'),
      (FilterShape.oval, ovalVals, rOval, 'aOut'),
      (FilterShape.oval, ovalVals, rOval, 'aIn'),
      (FilterShape.oval, ovalVals, rOval, 'bOut'),
      (FilterShape.oval, ovalVals, rOval, 'bIn'),
    ]) {
      testWidgets('$shape: $key → своё поле', (tester) async {
        expect(await tapLabel(tester, shape, values, r, key), [key]);
      });
    }

    testWidgets('тап по точке t на грани — поле толщины', (tester) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final tapped = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CartridgeDiagram(
              shape: FilterShape.cylinder,
              values: cylVals,
              result: rCyl,
              onDimensionTap: tapped.add,
            ),
          ),
        ),
      ));
      final g = topViewGeometry(
          shape: FilterShape.cylinder,
          values: cylVals,
          result: rCyl,
          width: 400);
      await tester.tapAt(tester.getTopLeft(find.byKey(kTopCanvasKey)) + g.tDot);
      expect(tapped, ['thickness']);
    });
  });
}
