import 'dart:io';
import 'dart:math' as math;

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Плотность гофр на 10 см — четвёртый вход связки (#94): UI и отчёт.
///
/// Матрица «нет дрейфа» по четверной связке циклом по [kModes] и
/// [kPleatGroupKeys] (контрольный список #94), согласованность
/// N ↔ плотность, опора замера в строке факта и в отчёте, миграция
/// карточек entry: "count".
void main() {
  // --- Виджет-инфраструктура (паттерн unified_pleat_input_test) ---

  Finder field(String label) => find.widgetWithText(TextField, label);

  TextEditingController ctrlOf(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).controller!;

  const betaLabel = 'Отношение H/W (β)';
  const areaLabel = 'Площадь фильтрации целевая (A)';
  const nLabel = 'Число гофр — всего (N)';
  const densityLabel = 'Плотность гофр (на 10 см)';

  const labelOf = {
    'beta': betaLabel,
    'targetArea': areaLabel,
    'pleatCount': nLabel,
    'pleatDensity': densityLabel,
  };

  Future<void> pumpMode(WidgetTester tester, ModeDef mode,
      {CatalogStore<ProductCard>? cards, String? initialCardName}) async {
    tester.view.physicalSize = const Size(900, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: mode,
          bus: ParamBus(),
          cards: cards,
          initialCardName: initialCardName,
          initialValues: initialCardName == null
              ? null
              : {
                  ...cards!.find(initialCardName)!.values,
                  'dpAllowed': cards.find(initialCardName)!.dpAllowed,
                },
        ),
      ),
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

  group('матрица «нет дрейфа» по четверной связке (#94)', () {
    // Водящее → (ввод, ожидаемое N). Значения — из эталонов 4.11
    // (calc_by_n_test): Цилиндр β=7→125; Конус β=3→59, A=5.39→61.
    // Цилиндр A=10→124: считается на UI-дефолтах (t=0.6, крышки 30),
    // а не на эталонных входах (t=0.46, крышки 35) — эталонные 126
    // относятся к другой геометрии. Плотность подобрана к тому же N
    // (round к ближайшему).
    final inputsByTitle = <String, Map<String, (String, String)>>{
      'Цилиндр': {
        'beta': ('7', '125'),
        'targetArea': ('10', '124'),
        'pleatCount': ('125', '125'),
        'pleatDensity': ('9.947', '125'),
      },
      'Конус': {
        'beta': ('3', '59'),
        'targetArea': ('5.39', '61'),
        'pleatCount': ('59', '59'),
        'pleatDensity': ('8.35', '59'),
      },
      'Овал': {
        'beta': ('7', '189'),
        'targetArea': ('10', '207'),
        'pleatCount': ('125', '125'),
        'pleatDensity': ('10', '103'),
      },
    };

    for (final m in kModes) {
      for (final drive in kPleatGroupKeys) {
        final (input, expectedN) = inputsByTitle[m.title]![drive]!;
        testWidgets('${m.title}: водящее $drive → 12 сочетаний держат N',
            (tester) async {
          await pumpMode(tester, m);
          await enter(tester, labelOf[drive]!, input);
          // Санити: N сошёлся с эталоном, водящее не перезаписано.
          expect(ctrlOf(tester, nLabel).text, expectedN,
              reason: '$drive → N');
          expect(ctrlOf(tester, labelOf[drive]!).text, input,
              reason: 'водящее $drive перезаписано автоподстановкой');
          // Вводим обратно каждое из трёх показанных значений —
          // N обязано остаться тем же во всех сочетаниях.
          for (final other in kPleatGroupKeys) {
            if (other == drive) continue;
            final shown = ctrlOf(tester, labelOf[other]!).text;
            await enter(tester, labelOf[other]!, shown);
            expect(ctrlOf(tester, nLabel).text, expectedN,
                reason: '${m.title}/$drive: дрейф после ввода '
                    'показанного $other ($shown)');
          }
        });
      }
    }
  });

  group('согласованность N ↔ плотность (#94)', () {
    testWidgets('правка N обновляет плотность, правка плотности — N',
        (tester) async {
      await pumpMode(tester, kModes.first); // Цилиндр, ⌀400
      await enter(tester, nLabel, '150');
      // Плотность выведена расчётом и согласована с N на опорном ⌀400.
      final densityShown =
          double.parse(ctrlOf(tester, densityLabel).text);
      expect((densityShown * math.pi * 400 / 100).round(), 150);
      // Водящее N не перезаписано.
      expect(ctrlOf(tester, nLabel).text, '150');
      // Правка плотности обновляет N; водящая плотность не перезаписана.
      await enter(tester, densityLabel, '8');
      expect(ctrlOf(tester, nLabel).text,
          '${(8 * math.pi * 400 / 100).round()}');
      expect(ctrlOf(tester, densityLabel).text, '8');
    });
  });

  group('опора замера в строке факта (#94)', () {
    testWidgets('цилиндр: «на ⌀400»; плотность в строке факта',
        (tester) async {
      await pumpMode(tester, kModes.first);
      await enter(tester, betaLabel, '7');
      expect(find.textContaining('плотность = 9.947 шт/10 см (на ⌀400)'),
          findsWidgets);
    });

    testWidgets('конус: «у нижней крышки, ⌀225», не D_eff', (tester) async {
      await pumpMode(tester, kModes[1]);
      await enter(tester, betaLabel, '3');
      expect(
          find.textContaining(
              'плотность = 8.347 шт/10 см (у нижней крышки, ⌀225)'),
          findsWidgets);
    });
  });

  group('отчёт (#94)', () {
    const coneValues = {
      'height': 1000.0, 'dOutTop': 338.0, 'dOutBottom': 225.0,
      'dInBottom': 135.47, 'pleatDensity': 8.35,
      'thickness': 0.9, 'capsHeight': 35.0, 'kEff': 1.0, 'gap': 2.0,
      'flow': 300.0, 'dpAllowed': 150.0,
    };

    test('byDensity конус: строка плотности с опорой + строка режима', () {
      final mode = kModes[1];
      final r = FilterCalculator.calculate(
          mode.buildInputs(coneValues, driving: 'pleatDensity'));
      final text = ReportBuilder(
        mode: mode,
        calcMode: CalcMode.byDensity,
        values: coneValues,
        result: r,
      ).buildText();
      expect(
          text,
          contains('  Плотность гофр (на 10 см, у нижней крышки ⌀225): '
              '8.35 шт/10 см'));
      expect(text, contains('  Режим ввода: по плотности гофр'));
      // Неводящие поля четвёрки в «Исходные данные» не попадают.
      expect(text, isNot(contains('  Число гофр — всего (N):')));
      expect(text, isNot(contains('  Отношение H/W (β):')));
      // Полное N — в результатах, строка #63 не тронута.
      expect(text, contains('  Число гофр (N): 59 шт'));
    });

    test('byDensity цилиндр: опора «на ⌀400»', () {
      const values = {
        'height': 600.0, 'dOut': 400.0, 'dIn': 260.0,
        'pleatDensity': 9.947,
        'thickness': 0.46, 'capsHeight': 35.0, 'kEff': 1.0, 'gap': 2.0,
        'flow': 600.0, 'dpAllowed': 150.0,
      };
      final mode = kModes.first;
      final r = FilterCalculator.calculate(
          mode.buildInputs(values, driving: 'pleatDensity'));
      final text = ReportBuilder(
        mode: mode,
        calcMode: CalcMode.byDensity,
        values: values,
        result: r,
      ).buildText();
      // _num отчёта — 2 знака после запятой (существующий формат,
      // не трогаем): 9.947 выводится как 9.95.
      expect(
          text,
          contains(
              '  Плотность гофр (на 10 см, на ⌀400): 9.95 шт/10 см'));
      expect(text, contains('  Режим ввода: по плотности гофр'));
    });
  });

  group('карточки «Базы» (#94)', () {
    late Directory dir;
    late CatalogStore<ProductCard> store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('pd94_');
      store = CatalogStore<ProductCard>(
        factoryLoader: () async => '{"version":1,"sizes":[]}',
        workingFileLoader: () async => File('${dir.path}/cards.json'),
        fromJson: ProductCard.fromJson,
        toJson: (c) => c.toJson(),
        nameOf: (c) => c.name,
        factoryItemsKey: 'sizes',
      );
      await store.load();
    });
    tearDown(() async => dir.delete(recursive: true));

    test('entry "count" читается по-прежнему; "density" — round-trip',
        () {
      final count = ProductCard.fromJson({
        'name': 'К', 'modeIndex': 0, 'entry': 'count',
        'values': <String, dynamic>{},
      });
      expect(count.entryEnum, CardEntry.count);
      final c = ProductCard(
          name: 'Д', modeIndex: 0, entry: 'density', values: {});
      final back = ProductCard.fromJson(c.toJson());
      expect(back.entryEnum, CardEntry.density);
      expect(back.entry, 'density');
    });

    testWidgets('миграция: карточка entry "count" открывается, водящим '
        'становится плотность, pleatCount в values не потерян',
        (tester) async {
      final card = ProductCard(
        name: 'ФВ-старая',
        modeIndex: 0,
        entry: 'count',
        values: {
          'height': 600, 'capsHeight': 35, 'dOut': 400, 'dIn': 260,
          'pleatCount': 125,
          'thickness': 0.6, 'kEff': 1, 'gap': 2, 'flow': 600,
        },
      );
      await tester.runAsync(() => store.add(card));
      await pumpMode(tester, kModes.first,
          cards: store, initialCardName: 'ФВ-старая');
      // Карточка открылась: N водящее, плотность вывелась прогоном
      // движка (не хранилась в карточке).
      expect(ctrlOf(tester, nLabel).text, '125');
      final densityShown = double.parse(ctrlOf(tester, densityLabel).text);
      expect((densityShown * math.pi * 400 / 100).round(), 125);
      // Водящим становится плотность — правкой поля.
      await enter(tester, densityLabel, '9.5');
      expect(ctrlOf(tester, densityLabel).text, '9.5');
      expect(ctrlOf(tester, nLabel).text,
          '${(9.5 * math.pi * 400 / 100).round()}');
      // Сохраняем: entry = density, pleatCount в values не потерян.
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Название'), 'ФВ-новая');
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Сохранить')));
      await tester.pumpAndSettle();
      final saved = store.find('ФВ-новая')!;
      expect(saved.entry, 'density');
      expect(saved.values['pleatCount'], isNotNull);
      expect(saved.values['pleatDensity'], 9.5);
    });
  });
}
