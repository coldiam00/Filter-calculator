import 'dart:math' as math;

import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Объединённый ввод β ↔ A ↔ N (#63, часть B).
///
/// Виджет-тесты пишутся циклом `for (final m in kModes)` (требование
/// расширяемости B9): новая форма получит покрытие автоматически.
/// Числа-входы — произвольные валидные значения (не эталоны): тесты
/// самосогласованные (N до и после повторного ввода), эталонные числа
/// Excel здесь не нужны.
void main() {
  // --- Виджет-инфраструктура ---

  Finder field(String label) => find.widgetWithText(TextField, label);

  TextEditingController ctrlOf(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).controller!;

  const betaLabel = 'Отношение H/W (β)';
  const areaLabel = 'Площадь фильтрации целевая (A)';
  const nLabel = 'Число гофр — всего (N)';

  Future<void> pumpMode(WidgetTester tester, ModeDef mode) async {
    tester.view.physicalSize = const Size(900, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ModeScreen(mode: mode, bus: ParamBus())),
    ));
    await tester.pumpAndSettle();
    // Секция «Гофрировка» свёрнута по умолчанию — развернуть.
    await tester.tap(find.text('Гофрировка'));
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String text) async {
    final f = field(label);
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.enterText(f, text);
    await tester.pump();
  }

  /// 4 набора значений на форму (индексно: β, A, N — независимые входы).
  final setsByTitle = <String, List<(String, String, String)>>{
    'Цилиндр': [
      ('5', '8', '100'),
      ('7', '10', '125'),
      ('8.5', '12', '150'),
      ('2.5', '9.5', '90'),
    ],
    'Конус': [
      ('2', '4', '40'),
      ('3', '5.39', '59'),
      ('4', '6', '61'),
      ('5.5', '7', '80'),
    ],
    'Овал': [
      ('5', '8', '135'),
      ('7', '10', '189'),
      ('8.5', '12', '230'),
      ('2.5', '9.5', '68'),
    ],
  };

  group('нет дрейфа: повторный ввод показанного текста даёт то же N (#63)',
      () {
    for (final m in kModes) {
      final sets = setsByTitle[m.title]!;
      for (var i = 0; i < sets.length; i++) {
        final (betaIn, areaIn, nIn) = sets[i];
        testWidgets('${m.title}, набор ${i + 1}: водящие β, A и N',
            (tester) async {
          await pumpMode(tester, m);

          // β водящая: правка β → N и автоподстановка A; повторный
          // ввод показанного текста A → то же N.
          await enter(tester, betaLabel, betaIn);
          final nAfterBeta = ctrlOf(tester, nLabel).text;
          final aShown = ctrlOf(tester, areaLabel).text;
          await enter(tester, areaLabel, aShown);
          expect(ctrlOf(tester, nLabel).text, nAfterBeta,
              reason: 'дрейф при повторном вводе показанного A');

          // A водящая: правка A → N и автоподстановка β; повторный
          // ввод показанного β → то же N.
          await enter(tester, areaLabel, areaIn);
          final nAfterArea = ctrlOf(tester, nLabel).text;
          final bShown = ctrlOf(tester, betaLabel).text;
          await enter(tester, betaLabel, bShown);
          expect(ctrlOf(tester, nLabel).text, nAfterArea,
              reason: 'дрейф при повторном вводе показанного β');

          // N водящее: правка N → автоподстановка β и A; повторный
          // ввод показанных текстов → то же N.
          await enter(tester, nLabel, nIn);
          final bShown2 = ctrlOf(tester, betaLabel).text;
          final aShown2 = ctrlOf(tester, areaLabel).text;
          await enter(tester, areaLabel, aShown2);
          expect(ctrlOf(tester, nLabel).text, nIn,
              reason: 'дрейф при повторном вводе A после водящего N');
          await enter(tester, betaLabel, bShown2);
          expect(ctrlOf(tester, nLabel).text, nIn,
              reason: 'дрейф при повторном вводе β после водящего N');
        });
      }
    }
  });

  group('автоподстановка связанных полей (#63)', () {
    for (final m in kModes) {
      testWidgets('${m.title}: правка водящего обновляет соседние поля '
          'и строку факта ровно один раз, без рекурсии', (tester) async {
        await pumpMode(tester, m);
        final betaC = ctrlOf(tester, betaLabel);
        final areaC = ctrlOf(tester, areaLabel);
        final nC = ctrlOf(tester, nLabel);
        var betaWrites = 0, areaWrites = 0, nWrites = 0;
        betaC.addListener(() => betaWrites++);
        areaC.addListener(() => areaWrites++);
        nC.addListener(() => nWrites++);

        // β водящая → A и N перезаписываются по одному разу.
        // (Водящее поле проверяется текстом: enterText сам пишет
        // контроллер дважды — очистка+вставка, это не счёт экрана.)
        await enter(tester, betaLabel, '8');
        expect(areaWrites, 1, reason: 'A перезаписано не один раз');
        expect(nWrites, 1, reason: 'N перезаписано не один раз');
        expect(betaC.text, '8',
            reason: 'водящее поле перезаписано экраном');
        expect(
            find.textContaining(RegExp(r'N = \d+ гофр · факт: β = ')),
            findsOneWidget);

        // A водящая → β и N по одному разу.
        betaWrites = areaWrites = nWrites = 0;
        await enter(tester, areaLabel, '9');
        expect(betaWrites, 1);
        expect(nWrites, 1);
        expect(areaC.text, '9');

        // N водящее → β и A по одному разу.
        betaWrites = areaWrites = nWrites = 0;
        await enter(tester, nLabel, '140');
        expect(betaWrites, 1);
        expect(areaWrites, 1);
        expect(nC.text, '140');
      });

      testWidgets('${m.title}: поле в фокусе не перезаписывается, '
          'курсор и выделение сохраняются', (tester) async {
        await pumpMode(tester, m);
        // A — неводящее (водящая β): оно перезаписывается расчётом.
        await tester.tap(field(areaLabel));
        await tester.pump();
        final areaC = ctrlOf(tester, areaLabel);
        final textBefore = areaC.text;
        areaC.selection = const TextSelection.collapsed(offset: 1);

        // Правка β (программно, фокус остаётся в A) → пересчёт.
        ctrlOf(tester, betaLabel).text = '8';
        await tester.pump();

        expect(areaC.text, textBefore,
            reason: 'поле в фокусе перезаписано автоподстановкой');
        expect(areaC.selection, const TextSelection.collapsed(offset: 1),
            reason: 'выделение/курсор сброшены');
      });

      testWidgets('${m.title}: после автоподстановки поле A редактируется '
          '(совместимость с форматтером)', (tester) async {
        await pumpMode(tester, m);
        // A уже автоподставлено расчётом (водящая β по умолчанию).
        final areaC = ctrlOf(tester, areaLabel);
        final shown = areaC.text;
        expect(shown, isNotEmpty);

        // Ввод символа изменяет текст (поле не заблокировано #28/#63).
        await enter(tester, areaLabel, '9');
        expect(areaC.text, '9');
        // Backspace изменяет текст ещё раз.
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.pump();
        expect(areaC.text, '');
      });

      testWidgets('${m.title}: после затухания подсветки заливка поля '
          'снова тема, а не прозрачный цвет (#63)', (tester) async {
        await pumpMode(tester, m);
        // Автоподстановка уже произошла, анимация 600 мс завершена
        // (pumpAndSettle). Контроллер стоит на t=1 — fillColor обязан
        // быть null, иначе прозрачный цвет навсегда перекрывает
        // штатную заливку темы (filled: true).
        final deco = tester.widget<TextField>(field(areaLabel)).decoration!;
        expect(deco.fillColor, isNull,
            reason: 'после анимации fillColor не вернулся к теме');
      });

      testWidgets('${m.title}: строка факта — цвет из схемы '
          '(WCAG AA), не blueGrey (#63)', (tester) async {
        await pumpMode(tester, m);
        final fact = tester.widget<Text>(
            find.textContaining(RegExp(r'N = \d+ гофр · факт')));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(fact.style?.color, scheme.onSurfaceVariant);
      });
    }
  });

  group('поле N (#63)', () {
    test('StrictIntegerInputFormatter: только цифры, до 4 знаков', () {
      TextEditingValue apply(String oldText, String newText) =>
          kIntegerInputFormatter.formatEditUpdate(
              TextEditingValue(text: oldText),
              TextEditingValue(text: newText));
      for (final ok in ['', '0', '7', '125', '9999']) {
        expect(apply('', ok).text, ok, reason: ok);
      }
      for (final bad in ['18.5', '1,5', '12345', 'abc', '-1', ' 1']) {
        expect(apply('125', bad).text, '125', reason: bad);
      }
    });

    for (final m in kModes) {
      testWidgets('${m.title}: «18.5» не вводится, «0» — существующий '
          'текст ошибки дословно', (tester) async {
        await pumpMode(tester, m);
        final before = ctrlOf(tester, nLabel).text;

        // Точка отклоняется как символ — значение не меняется.
        await enter(tester, nLabel, '18.5');
        expect(ctrlOf(tester, nLabel).text, isNot('18.5'));
        expect(int.tryParse(ctrlOf(tester, nLabel).text), isNotNull,
            reason: 'в поле N осталось целое (было $before)');

        // «0» → ошибка движка с существующим текстом (не менять).
        await enter(tester, nLabel, '0');
        await tester.pump();
        expect(
            find.text(
                'НЕДОСТИЖИМО: меньше одной гофры на окружности — увеличьте β/площадь или диаметр'),
            findsWidgets);
      });

      testWidgets('${m.title}: граничный текст «увеличьте H или уменьшите '
          'A» выводится дословно', (tester) async {
        await pumpMode(tester, m);
        // Крошечная площадь → K²−0.25 ≤ 0 → существующая ошибка движка.
        await enter(tester, areaLabel, '0.001');
        await tester.pump();
        expect(find.text('НЕДОСТИЖИМО: увеличьте H или уменьшите A'),
            findsWidgets);
      });
    }
  });

  group('шина параметров (#15, #63)', () {
    test('β/A/N — локальные, по шине не ходят; условия — ходят', () {
      for (final key in kPleatTrioKeys) {
        expect(ParamBus.kSharedKeys, isNot(contains(key)), reason: key);
      }
      final bus = ParamBus();
      bus.update('beta', 7, Object());
      expect(bus.getNum('beta'), isNull);
      bus.updateAll(const {'beta': 7, 'pleatCount': 125, 'gap': 2}, Object());
      expect(bus.getNum('beta'), isNull);
      expect(bus.getNum('pleatCount'), isNull);
      expect(bus.getNum('gap'), 2); // условие задачи — синхронизируется
    });
  });

  // --- Вывод N из β/A: допуск соседней ступени (юнит, через движок) ---

  CalcInputs geo(int set, CalcMode mode,
          {double? beta, double? area, int? n}) =>
      switch (set) {
        0 => CalcInputs(
            shape: FilterShape.cylinder,
            mode: mode,
            height: 600,
            dOut: 400,
            dIn: 260,
            beta: beta,
            targetArea: area,
            pleatCount: n,
            thickness: 0.46,
            capsHeight: 35,
            kEff: 1,
            gap: 2,
            constructionC: 135,
          ),
        1 => CalcInputs(
            shape: FilterShape.cylinder,
            mode: mode,
            height: 660,
            dOut: 350,
            dIn: 260,
            beta: beta,
            targetArea: area,
            pleatCount: n,
            thickness: 0.46,
            capsHeight: 35,
            kEff: 1,
            gap: 2,
            constructionC: 135,
          ),
        _ => CalcInputs(
            shape: FilterShape.cone,
            mode: mode,
            height: 1000,
            dOutTop: 338,
            dOutBottom: 225,
            dInBottom: 135.47,
            beta: beta,
            targetArea: area,
            pleatCount: n,
            thickness: 0.9,
            capsHeight: 35,
            kEff: 1,
            gap: 2,
            constructionC: 135,
          ),
      };

  group('допуск floor-границы 1e-9 (#63, правило B)', () {
    test('вывод N из A_факт(N) и β_факт(N) полной точности даёт ровно N '
        '(N = 20…600, три набора геометрии)', () {
      for (var set = 0; set < 3; set++) {
        CalcResult byN(int n) =>
            FilterCalculator.calculate(geo(set, CalcMode.byN, n: n));
        for (var n = 20; n <= 600; n++) {
          final fact = byN(n);
          // Из A_факт полной точности.
          final directA = FilterCalculator.calculate(
              geo(set, CalcMode.byArea, area: fact.area));
          final fromA = derivePleatCount(
            direct: directA,
            runByN: byN,
            drivingKey: 'targetArea',
            userValue: fact.area!,
          );
          expect(fromA, n, reason: 'набор $set, из A_факт($n)');
          // Из β_факт полной точности.
          final directB = FilterCalculator.calculate(
              geo(set, CalcMode.byBeta, beta: fact.betaFact));
          final fromB = derivePleatCount(
            direct: directB,
            runByN: byN,
            drivingKey: 'beta',
            userValue: fact.betaFact!,
          );
          expect(fromB, n, reason: 'набор $set, из β_факт($n)');
        }
      }
    });

    test('допуск не искажает расчёт: 1000 псевдослучайных вводов — '
        'N с допуском совпадает с N без допуска', () {
      final rnd = math.Random(63);
      var checked = 0;
      while (checked < 1000) {
        final set = rnd.nextInt(3);
        final byBeta = rnd.nextBool();
        final userValue =
            byBeta ? 1 + rnd.nextDouble() * 9 : 1 + rnd.nextDouble() * 15;
        final direct = FilterCalculator.calculate(byBeta
            ? geo(set, CalcMode.byBeta, beta: userValue)
            : geo(set, CalcMode.byArea, area: userValue));
        if (direct.pleatCount == null) continue; // НЕДОСТИЖИМО — не считаем
        final derived = derivePleatCount(
          direct: direct,
          runByN: (n) => FilterCalculator.calculate(geo(set, CalcMode.byN, n: n)),
          drivingKey: byBeta ? 'beta' : 'targetArea',
          userValue: userValue,
        );
        expect(derived, direct.pleatCount,
            reason: 'допуск изменил N на случайном вводе '
                '${byBeta ? 'β' : 'A'}=$userValue (набор $set)');
        checked++;
      }
    });
  });

  // --- Отчёт (#63, B6) ---

  group('отчёт', () {
    const m704 = MaterialSnapshot(
        name: 'М704',
        density: 180,
        t: 0.46,
        perm: 215,
        tMax: 130,
        chemResistant: false,
        hMax: 70);
    const gf = MaterialSnapshot(name: 'GF0913', density: 135, t: 0.9, perm: 107);

    final cylValuesBeta = <String, double>{
      'height': 600, 'dOut': 400, 'dIn': 260, 'beta': 7,
      'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
      'flow': 600, 'dpAllowed': 150,
    };
    final cylValuesArea = <String, double>{
      'height': 600, 'dOut': 400, 'dIn': 260, 'targetArea': 10,
      'thickness': 0.46, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
      'flow': 600, 'dpAllowed': 150,
    };
    final coneValuesBeta = <String, double>{
      'height': 1000, 'dOutTop': 338, 'dOutBottom': 225,
      'dInBottom': 135.47, 'beta': 3,
      'thickness': 0.9, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
      'flow': 300, 'dpAllowed': 150,
    };
    final coneValuesArea = <String, double>{
      'height': 1000, 'dOutTop': 338, 'dOutBottom': 225,
      'dInBottom': 135.47, 'targetArea': 5.39,
      'thickness': 0.9, 'capsHeight': 35, 'kEff': 1, 'gap': 2,
      'flow': 300, 'dpAllowed': 150,
    };

    String buildReport(ModeDef mode, CalcMode calcMode,
        Map<String, double> values, MaterialSnapshot mat, WorkMode wm) {
      final r = FilterCalculator.calculate(mode.buildInputs(values,
          driving: switch (calcMode) {
            CalcMode.byArea => 'targetArea',
            CalcMode.byN => 'pleatCount',
            CalcMode.byDensity => 'pleatDensity',
            CalcMode.byBeta => 'beta',
          },
          material: mat,
          workMode: wm,
          constructionC: 135));
      final rep = ReportBuilder(
        mode: mode,
        calcMode: calcMode,
        values: values,
        result: r,
        material: mat,
        workMode: wm,
        dpAllowed: values['dpAllowed'],
        constructionC: 135,
      );
      // Строка даты (индекс 2) volatile — заменяется плейсхолдером,
      // как и в probe при снятии эталона. Все остальные строки
      // сравниваются побайтно.
      final lines = rep.buildText().split('\n');
      lines[2] = '<DATE>';
      return lines.join('\n');
    }

    test('byBeta и byArea: текст побайтно совпадает с эталоном, '
        'снятым с main (d2a06b3), подпись β переснята в #136', () {
      final cases = <(ModeDef, CalcMode, Map<String, double>,
          MaterialSnapshot, WorkMode, String)>[
        (kModes[0], CalcMode.byBeta, cylValuesBeta, m704, WorkMode.pulse,
            _goldenCylBeta),
        (kModes[0], CalcMode.byArea, cylValuesArea, m704, WorkMode.pulse,
            _goldenCylArea),
        (kModes[1], CalcMode.byBeta, coneValuesBeta, gf, WorkMode.static_,
            _goldenConeBeta),
        (kModes[1], CalcMode.byArea, coneValuesArea, gf, WorkMode.static_,
            _goldenConeArea),
      ];
      for (final (mode, calcMode, values, mat, wm, golden) in cases) {
        // trimLeft: константа начинается с \n после triple-quote.
        expect(buildReport(mode, calcMode, values, mat, wm),
            golden.trimLeft(),
            reason: '${mode.title} / $calcMode');
      }
    });

    test('byN: отчёт содержит строку режима и водящее поле N', () {
      final values = <String, double>{...cylValuesBeta, 'pleatCount': 125}
        ..remove('beta');
      final text = buildReport(kModes[0], CalcMode.byN, values, m704,
          WorkMode.pulse);
      expect(text, contains('Цилиндр — режим по числу гофр'));
      expect(text, contains('  Режим ввода: по числу гофр'));
      expect(text, contains('  Число гофр — всего (N): 125 шт'));
      // Неводящие поля тройки в «Исходные данные» не попадают.
      expect(text, isNot(contains('Отношение H/W (β):')));
      expect(text, isNot(contains('Площадь фильтрации целевая (A):')));
      // «Отклонение от цели» в byN не выводится (как в byBeta).
      expect(text, isNot(contains('Отклонение от цели')));
    });
  });
}

// Эталонные тексты отчётов, снятые с main (d2a06b3, код 2.1.1 + byN
// движка) probe-тестом: 4 режима при тех же входах. Строка даты
// заменена <DATE> — volatile; всё остальное побайтно, кроме строки
// подписи β — она переснята в #136 (переименование подписи поля).

const _goldenCylBeta = '''
КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.11
Цилиндр — прямой режим (по β)
<DATE>

ВХОДНЫЕ ДАННЫЕ:
  Высота картриджа (L): 600 мм
  Внешний диаметр гофры (D_out): 400 мм
  Внутренний диаметр гофры (D_in): 260 мм
  Отношение H/W (β): 7.00 —
  Толщина материала (t): 0.46 мм
  Высота крышек суммарная (h): 35.00 мм
  Коэфф. использования площади (k_eff): 1.00 —
  Мин. зазор между складками (g): 2.00 мм
  Расход воздуха (Q): 600 м³/ч
  Материал: М704 (t 0.46 мм, P 215 л/(м²·с), t_max 130 °C, химстойкость: нет)
  Пыль / режим работы: Ручной ввод · Импульсная продувка
  Температура газа: —
  Среда: обычная
  Допустимое ΔP₀: 150 Па
  Константа C: 135 Па/(м/мин)

РЕЗУЛЬТАТ:
  Высота гофры (H): 70.00 мм
  Рабочая высота полотна (L_раб): 565 мм
  Шаг гофры расчётный (W): 10.00 мм
  Число гофр (N): 125 шт
  Шаг гофры фактический (W_факт): 10.05 мм
  β фактический: 6.96
  Длина одной гофры (L_pleat): 140.36 мм
  Общая длина гофры (L_total): 17.545 м
  Площадь фильтрации (A): 9.913 м²
  Эффективная площадь (A_eff): 9.913 м²
  Скорость фильтрации (v): 1.01 м/мин ПЕРЕГРУЗ
  Допустимая скорость (v_доп): 1.00 м/мин — упёрлось в ограничение по ΔP₀ (по норме для этой пыли 1.20 · по предельной нагрузке 1.20)
  Требуемая площадь (A_треб): 10.034 м²
  Допустимый расход (Q_max): 592.8 м³/ч
  Шаг у сердцевины (W_in): 6.53 мм ОК
  Мин. допустимый W_in: 2.92 мм
  ΔP₀ полотна: 15.6 Па
  ΔP₀ конструкции (C=135): 136.2 Па
  ΔP₀ картриджа — итого: 151.8 Па
  Допуск ΔP₀: 150 Па
  Чистый картридж на этой скорости: 151.8 Па из ваших 150
  Масса полотна: 1.784 кг
  Контроль скорости: НЕ ПРИМЕНИМО
  Контроль гофрировки: ОК
  Контроль сопротивления: НЕ ПРИМЕНИМО
  Контроль температуры: —
  Контроль химстойкости: ОК
  Контроль высоты гофры: ОК
''';

const _goldenCylArea = '''
КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.11
Цилиндр — обратный режим (по площади)
<DATE>

ВХОДНЫЕ ДАННЫЕ:
  Высота картриджа (L): 600 мм
  Внешний диаметр гофры (D_out): 400 мм
  Внутренний диаметр гофры (D_in): 260 мм
  Площадь фильтрации целевая (A): 10.00 м²
  Толщина материала (t): 0.46 мм
  Высота крышек суммарная (h): 35.00 мм
  Коэфф. использования площади (k_eff): 1.00 —
  Мин. зазор между складками (g): 2.00 мм
  Расход воздуха (Q): 600 м³/ч
  Материал: М704 (t 0.46 мм, P 215 л/(м²·с), t_max 130 °C, химстойкость: нет)
  Пыль / режим работы: Ручной ввод · Импульсная продувка
  Температура газа: —
  Среда: обычная
  Допустимое ΔP₀: 150 Па
  Константа C: 135 Па/(м/мин)

РЕЗУЛЬТАТ:
  Высота гофры (H): 70.00 мм
  Рабочая высота полотна (L_раб): 565 мм
  Шаг гофры расчётный (W): 9.97 мм
  Число гофр (N): 126 шт
  Шаг гофры фактический (W_факт): 9.97 мм
  β фактический: 7.02
  Длина одной гофры (L_pleat): 140.35 мм
  Общая длина гофры (L_total): 17.685 м
  Площадь фактическая (A_факт): 9.992 м²
  Отклонение от цели: -0.08 %
  Эффективная площадь (A_eff): 9.992 м²
  Скорость фильтрации (v): 1.00 м/мин ПЕРЕГРУЗ
  Допустимая скорость (v_доп): 1.00 м/мин — упёрлось в ограничение по ΔP₀ (по норме для этой пыли 1.20 · по предельной нагрузке 1.20)
  Требуемая площадь (A_треб): 10.034 м²
  Допустимый расход (Q_max): 597.5 м³/ч
  Шаг у сердцевины (W_in): 6.48 мм ОК
  Мин. допустимый W_in: 2.92 мм
  ΔP₀ полотна: 15.5 Па
  ΔP₀ конструкции (C=135): 135.1 Па
  ΔP₀ картриджа — итого: 150.6 Па
  Допуск ΔP₀: 150 Па
  Чистый картридж на этой скорости: 150.6 Па из ваших 150
  Масса полотна: 1.799 кг
  Контроль скорости: НЕ ПРИМЕНИМО
  Контроль гофрировки: ОК
  Контроль сопротивления: НЕ ПРИМЕНИМО
  Контроль температуры: —
  Контроль химстойкости: ОК
  Контроль высоты гофры: ОК
''';

const _goldenConeBeta = '''
КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.11
Конус — прямой режим (по β)
<DATE>

ВХОДНЫЕ ДАННЫЕ:
  Высота конуса по оси (L): 1000 мм
  Внешний диаметр ВЕРХ (D_out_top): 338 мм
  Внешний диаметр НИЗ (D_out_bottom): 225 мм
  Внутренний диаметр НИЗ (D_in_bottom): 135.47 мм
  Отношение H/W (β): 3.00 —
  Толщина материала (t): 0.90 мм
  Высота крышек суммарная (h): 35.00 мм
  Коэфф. использования площади (k_eff): 1.00 —
  Мин. зазор между складками (g): 2.00 мм
  Расход воздуха (Q): 300 м³/ч
  Материал: GF0913 (t 0.90 мм, P 107 л/(м²·с), t_max —, химстойкость: нет)
  Пыль / режим работы: Ручной ввод · Статический
  Температура газа: —
  Среда: обычная
  Допустимое ΔP₀: 150 Па
  Константа C: 135 Па/(м/мин)

РЕЗУЛЬТАТ:
  Высота гофры (H): 44.77 мм
  Образующая конуса (l): 1001.59 мм
  Средний диаметр (D_eff): 281.50 мм
  Рабочая образующая (l_раб): 966.54 мм
  Шаг гофры расчётный (W): 14.92 мм
  Число гофр (N): 59 шт
  Шаг гофры фактический (W_факт): 14.99 мм
  β фактический: 2.99
  Длина одной гофры (L_pleat): 90.78 мм
  Общая длина гофры (L_total): 5.356 м
  Площадь фильтрации (A): 5.177 м²
  Эффективная площадь (A_eff): 5.177 м²
  Скорость фильтрации (v): 0.97 м/мин норма
  Допустимая скорость (v_доп): 0.90 м/мин — упёрлось в ограничение по ΔP₀ (норма по пыли не применяется · по предельной нагрузке 1.20)
  Требуемая площадь (A_треб): 5.538 м²
  Допустимый расход (Q_max): 280.4 м³/ч
  Шаг у сердцевины (W_in): 7.21 мм ОК
  Мин. допустимый W_in: 3.80 мм
  ΔP₀ полотна: 30.1 Па
  ΔP₀ конструкции (C=135): 130.4 Па
  ΔP₀ картриджа — итого: 160.5 Па
  Допуск ΔP₀: 150 Па
  Чистый картридж на этой скорости: 160.5 Па из ваших 150
  Масса полотна: 0.699 кг
  Контроль скорости: ОК
  Контроль гофрировки: ОК
  Контроль сопротивления: НЕ ПРИМЕНИМО
  Контроль температуры: —
  Контроль химстойкости: ОК
  Контроль высоты гофры: —
''';

const _goldenConeArea = '''
КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.11
Конус — обратный режим (по площади)
<DATE>

ВХОДНЫЕ ДАННЫЕ:
  Высота конуса по оси (L): 1000 мм
  Внешний диаметр ВЕРХ (D_out_top): 338 мм
  Внешний диаметр НИЗ (D_out_bottom): 225 мм
  Внутренний диаметр НИЗ (D_in_bottom): 135.47 мм
  Площадь фильтрации целевая (A): 5.39 м²
  Толщина материала (t): 0.90 мм
  Высота крышек суммарная (h): 35.00 мм
  Коэфф. использования площади (k_eff): 1.00 —
  Мин. зазор между складками (g): 2.00 мм
  Расход воздуха (Q): 300 м³/ч
  Материал: GF0913 (t 0.90 мм, P 107 л/(м²·с), t_max —, химстойкость: нет)
  Пыль / режим работы: Ручной ввод · Статический
  Температура газа: —
  Среда: обычная
  Допустимое ΔP₀: 150 Па
  Константа C: 135 Па/(м/мин)

РЕЗУЛЬТАТ:
  Высота гофры (H): 44.77 мм
  Образующая конуса (l): 1001.59 мм
  Средний диаметр (D_eff): 281.50 мм
  Рабочая образующая (l_раб): 966.54 мм
  Шаг гофры расчётный (W): 14.38 мм
  Число гофр (N): 61 шт
  Шаг гофры фактический (W_факт): 14.50 мм
  β фактический: 3.09
  Длина одной гофры (L_pleat): 90.70 мм
  Общая длина гофры (L_total): 5.532 м
  Площадь фактическая (A_факт): 5.347 м²
  Отклонение от цели: -0.79 %
  Эффективная площадь (A_eff): 5.347 м²
  Скорость фильтрации (v): 0.94 м/мин норма
  Допустимая скорость (v_доп): 0.90 м/мин — упёрлось в ограничение по ΔP₀ (норма по пыли не применяется · по предельной нагрузке 1.20)
  Требуемая площадь (A_треб): 5.538 м²
  Допустимый расход (Q_max): 289.7 м³/ч
  Шаг у сердцевины (W_in): 6.98 мм ОК
  Мин. допустимый W_in: 3.80 мм
  ΔP₀ полотна: 29.1 Па
  ΔP₀ конструкции (C=135): 126.2 Па
  ΔP₀ картриджа — итого: 155.4 Па
  Допуск ΔP₀: 150 Па
  Чистый картридж на этой скорости: 155.4 Па из ваших 150
  Масса полотна: 0.722 кг
  Контроль скорости: ОК
  Контроль гофрировки: ОК
  Контроль сопротивления: НЕ ПРИМЕНИМО
  Контроль температуры: —
  Контроль химстойкости: ОК
  Контроль высоты гофры: —
''';
