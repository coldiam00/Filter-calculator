import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Тесты группировки «Промежуточных величин» по смысловым блокам (#57).
///
/// Проверяют: порядок label-ов соответствует целевой структуре issue,
/// ни одна строка не потеряна/не задублирована во всех 4 режимах,
/// цветовой статус W_in (зелёный/красный) сохранён.
void main() {
  const headers = [
    'Геометрия картриджа',
    'Шаг и число гофр',
    'Площади',
    'Эксплуатация',
  ];

  const geometryCyl = [
    'Высота гофры (H)',
    'Рабочая высота полотна (L_раб)',
    'Длина одной гофры (L_pleat)',
    'Общая длина гофры (L_total)',
  ];
  const geometryCone = [
    'Высота гофры (H)',
    'Образующая конуса (l)',
    'Средний диаметр (D_eff)',
    'Рабочая образующая (l_раб)',
    'Длина одной гофры (L_pleat)',
    'Общая длина гофры (L_total)',
  ];
  const pitch = [
    'Шаг гофры расчётный (W)',
    'Число гофр (N)',
    'Шаг гофры фактический (W_факт)',
    'β фактический',
    'Шаг у сердцевины (W_in)',
    'Мин. допустимый W_in (2t+g)',
  ];
  const exploit = [
    'Допустимый расход (Q_max)',
    'Масса полотна',
  ];

  List<String> expected({
    required bool isCone,
    required CalcMode mode,
  }) =>
      [
        headers[0],
        ...(isCone ? geometryCone : geometryCyl),
        headers[1],
        ...pitch,
        headers[2],
        mode == CalcMode.byArea
            ? 'Площадь фактическая (A_факт)'
            : 'Площадь фильтрации (A)',
        if (mode == CalcMode.byArea) 'Отклонение от цели',
        'Эффективная площадь (A_eff)',
        'Требуемая площадь (A_треб)',
        headers[3],
        ...exploit,
      ];

  /// Отрисовывает ResultsView с раскрытой детализацией и возвращает
  /// тексты всех Text-виджетов внутри ExpansionTile (в порядке дерева).
  Future<List<String>> detailTexts(
    WidgetTester tester,
    CalcResult r, {
    required bool isCone,
    required CalcMode mode,
  }) async {
    SharedPreferences.setMockInitialValues(
        {kResultsDetailsExpandedKey: true});
    // Широкая поверхность: вся карточка результатов помещается без скролла.
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ResultsView(result: r, isCone: isCone, mode: mode),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    // С сохранённым prefs=true блок раскрывается сам при восстановлении
    // состояния (#66) — тап не нужен (он бы свернул блок обратно).
    return tester
        .widgetList<Text>(find.descendant(
            of: find.byType(ExpansionTile), matching: find.byType(Text)))
        .map((t) => t.data!)
        .toList();
  }

  /// Из потока текстов оставляет только заголовки групп и label-ы строк.
  List<String> labelsOnly(List<String> texts, List<String> expected) {
    final known = expected.toSet();
    return texts
        .where((t) => t != 'Промежуточные величины' && known.contains(t))
        .toList();
  }

  CalcResult cylBeta() => FilterCalculator.calculate(const CalcInputs(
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

  CalcResult cylArea() => FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byArea,
        height: 600,
        dOut: 400,
        dIn: 260,
        targetArea: 10,
        capsHeight: 35,
        gap: 2,
        flow: 600,
        thickness: 0.46,
        permeability: 215,
      ));

  CalcResult coneBeta() => FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cone,
        mode: CalcMode.byBeta,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
        beta: 3,
        thickness: 0.6,
        gap: 2,
        flow: 300,
      ));

  CalcResult coneArea() => FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cone,
        mode: CalcMode.byArea,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
        targetArea: 5.39,
        thickness: 0.6,
        gap: 2,
        flow: 350,
      ));

  group('порядок и состав строк (#57)', () {
    testWidgets('цилиндр β: порядок соответствует целевой структуре',
        (tester) async {
      final want = expected(isCone: false, mode: CalcMode.byBeta);
      final texts =
          await detailTexts(tester, cylBeta(), isCone: false, mode: CalcMode.byBeta);
      expect(labelsOnly(texts, want), want);
    });

    testWidgets('цилиндр S: есть «Отклонение от цели», порядок тот же',
        (tester) async {
      final want = expected(isCone: false, mode: CalcMode.byArea);
      final texts =
          await detailTexts(tester, cylArea(), isCone: false, mode: CalcMode.byArea);
      expect(labelsOnly(texts, want), want);
    });

    testWidgets('конус β: конусная геометрия, порядок тот же',
        (tester) async {
      final want = expected(isCone: true, mode: CalcMode.byBeta);
      final texts =
          await detailTexts(tester, coneBeta(), isCone: true, mode: CalcMode.byBeta);
      expect(labelsOnly(texts, want), want);
    });

    testWidgets('конус S: конусная геометрия + отклонение, порядок тот же',
        (tester) async {
      final want = expected(isCone: true, mode: CalcMode.byArea);
      final texts =
          await detailTexts(tester, coneArea(), isCone: true, mode: CalcMode.byArea);
      expect(labelsOnly(texts, want), want);
    });

    testWidgets('W_in и его допуск идут подряд', (tester) async {
      final texts =
          await detailTexts(tester, cylBeta(), isCone: false, mode: CalcMode.byBeta);
      final i = texts.indexOf('Шаг у сердцевины (W_in)');
      expect(i, greaterThan(-1));
      // Между label-ами лежат значение/единица строки W_in —
      // следующий label в потоке должен быть допуском.
      final rest = texts.sublist(i + 1);
      final j = rest.indexOf('Мин. допустимый W_in (2t+g)');
      expect(j, greaterThan(-1));
      final between = rest.sublist(0, j);
      for (final label in [...pitch, ...geometryCyl, ...exploit]) {
        expect(between.contains(label), isFalse,
            reason: 'между W_in и допуском чужой label: $label');
      }
    });

    testWidgets('подзаголовки групп — цвет colorScheme.primary',
        (tester) async {
      await detailTexts(tester, cylBeta(), isCone: false, mode: CalcMode.byBeta);
      final primary = ThemeData.light().colorScheme.primary;
      for (final h in headers) {
        final t = tester.widget<Text>(find.text(h));
        expect(t.style?.color, primary, reason: h);
      }
    });
  });

  group('цветовой статус W_in (#57)', () {
    Future<Color?> pitchInnerColor(WidgetTester tester, PleatStatus s) async {
      final texts = await detailTexts(
        tester,
        CalcResult(pleatStatus: s, pitchInner: 12.34),
        isCone: false,
        mode: CalcMode.byBeta,
      );
      expect(texts, contains('Шаг у сердцевины (W_in)'));
      final value = tester.widget<Text>(find.text('12.34'));
      return value.style?.color;
    }

    testWidgets('ok — зелёный', (tester) async {
      expect(await pitchInnerColor(tester, PleatStatus.ok),
          const Color(0xFF2E7D32));
    });

    testWidgets('warning — красный', (tester) async {
      expect(await pitchInnerColor(tester, PleatStatus.warning),
          const Color(0xFFC62828));
    });
  });
}
