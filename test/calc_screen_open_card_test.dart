import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Открытие карточки из «Базы» на едином экране расчёта (#88):
/// селектор переключается на форму карточки, локальные поля и водящее
/// поле подставляются из карточки (миграция механики #63/#80).
void main() {
  Finder field(String label) => find.widgetWithText(TextField, label);

  TextEditingController ctrlOf(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).controller!;

  late Directory dir;
  late CatalogStore<ProductCard> store;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('calc88_');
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

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  /// Конусная карточка с водящим полем N (entry=count).
  ProductCard coneCard() => ProductCard(
        name: 'ФК-1100',
        modeIndex: 1,
        shape: 'cone',
        entry: 'count',
        values: const {
          'height': 1100,
          'dOutTop': 338,
          'dOutBottom': 225,
          'dInBottom': 135.47,
          'beta': 3,
          'targetArea': 5.39,
          'pleatCount': 59,
          'thickness': 0.6,
          'capsHeight': 30,
          'kEff': 1,
          'gap': 2,
          'flow': 300,
          'dpAllowed': 150,
        },
      );

  Future<GlobalKey<CalcScreenState>> pumpCalc(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final key = GlobalKey<CalcScreenState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CalcScreen(
          key: key,
          modes: kModes,
          bus: ParamBus(),
          constructionCFor: (_) => 135,
          cards: store,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return key;
  }

  testWidgets('карточка конуса: селектор → Конус, значения и водящее N',
      (tester) async {
    final card = coneCard();
    // Реальная файловая IO — только через runAsync: тело testWidgets
    // живёт в FakeAsync, голый await на IO-фьючерсе дедлокится.
    await tester.runAsync(() => store.add(card));
    final key = await pumpCalc(tester);

    // До открытия — цилиндр.
    expect(field('Внешний диаметр гофры (D_out)'), findsOneWidget);

    key.currentState!
        .openFromCard(1, Map<String, double>.from(card.values), card.name);
    await tester.pumpAndSettle();

    // Селектор переключился на форму карточки.
    expect(field('Внешний диаметр ВЕРХ (D_out_top)'), findsOneWidget);
    expect(field('Внешний диаметр гофры (D_out)'), findsNothing);

    // Значения подставлены из карточки.
    expect(ctrlOf(tester, 'Высота конуса по оси (L)').text, '1100');

    // Водящее поле из карточки (entry=count): сводка секции
    // «Гофрировка» ведётся по N (mode_screen: drivingSummary).
    expect(find.textContaining('N=59 шт'), findsOneWidget);
  });

  testWidgets('карточка цилиндра: открытие после конуса возвращает Цилиндр',
      (tester) async {
    final cone = coneCard();
    final cyl = ProductCard(
      name: 'ФВ-650',
      modeIndex: 0,
      shape: 'cylinder',
      entry: 'area',
      values: const {
        'height': 650,
        'dOut': 400,
        'dIn': 260,
        'beta': 7,
        'targetArea': 12,
        'pleatCount': 0,
        'thickness': 0.6,
        'capsHeight': 30,
        'kEff': 1,
        'gap': 2,
        'flow': 3000,
        'dpAllowed': 150,
      },
    );
    await tester.runAsync(() async {
      await store.add(cone);
      await store.add(cyl);
    });
    final key = await pumpCalc(tester);

    key.currentState!
        .openFromCard(1, Map<String, double>.from(cone.values), cone.name);
    await tester.pumpAndSettle();
    expect(field('Внешний диаметр ВЕРХ (D_out_top)'), findsOneWidget);

    key.currentState!
        .openFromCard(0, Map<String, double>.from(cyl.values), cyl.name);
    await tester.pumpAndSettle();
    expect(field('Внешний диаметр гофры (D_out)'), findsOneWidget);
    expect(ctrlOf(tester, 'Высота картриджа (L)').text, '650');
    // Водящее поле A (entry=area): сводка по целевой площади.
    expect(find.textContaining('A=12 м²'), findsOneWidget);
  });
}
