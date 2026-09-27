import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Предупреждение о предварительных значениях — путь через экран (#89):
/// метки материала — из снимка карточки, а не из справочника; признак
/// ручной толщины и метка нормы пыли (живой справочник) доходят до отчёта.
void main() {
  const passport = ProvenanceMark(Provenance.passport);
  const provisional = ProvenanceMark(Provenance.provisional);
  const warningMark = 'предварительных значений';

  late Directory dir;
  late CatalogStore<ProductCard> cards;
  late CatalogStore<FilterMaterial> materials;
  late CatalogStore<DustType> dust;
  String? sharedText;

  CatalogStore<T> store<T>(String file, T Function(Map<String, dynamic>) from,
          Map<String, dynamic> Function(T) to, String Function(T) nameOf) =>
      CatalogStore<T>(
        factoryLoader: () async => '{"version":1,"items":[]}',
        workingFileLoader: () async => File('${dir.path}/$file'),
        fromJson: from,
        toJson: to,
        nameOf: nameOf,
        factoryItemsKey: 'items',
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sharedText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'),
            (call) async {
      sharedText = (call.arguments as Map)['text'] as String?;
      return 'success';
    });
    dir = Directory.systemTemp.createTempSync('provisional89_');
    cards = store('cards.json', ProductCard.fromJson, (c) => c.toJson(),
        (c) => c.name);
    materials = store('materials.json', FilterMaterial.fromJson,
        (m) => m.toJson(), (m) => m.name);
    dust = store('dust.json', DustType.fromJson, (d) => d.toJson(),
        (d) => d.name);
    await cards.load();
    await materials.load();
    await dust.load();
    // Пользовательская запись: все метки provisional (customProvenance).
    await materials.add(FilterMaterial(
      name: 'Полотно',
      group: '',
      density: 180,
      t: 0.46,
      perm: 215,
      tMax: 80,
      chemResistant: false,
      hMax: 70,
    ));
    await dust.add(DustType(
        name: 'Мука', character: '', vNorm: 0.8, provenance: provisional));
    await dust.add(DustType(
        name: 'Сварка', character: '', vNorm: 0.8, provenance: passport));
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
    dir.deleteSync(recursive: true);
  });

  /// Те же числа, что у «Полотна» в справочнике.
  MaterialSnapshot snap([Map<String, ProvenanceMark> marks = const {}]) =>
      MaterialSnapshot(
        name: 'Полотно',
        density: 180,
        t: 0.46,
        perm: 215,
        tMax: 80,
        chemResistant: false,
        hMax: 70,
        provenance: marks,
      );

  const confirmed = <String, ProvenanceMark>{
    'density': passport,
    't': passport,
    'perm': passport,
    'tMax': passport,
    'chemResistant': passport,
    'hMax': passport,
  };

  ProductCard card(MaterialSnapshot m,
          {double thickness = 0.46,
          String dustType = 'Ручной ввод',
          WorkMode workMode = WorkMode.pulse}) =>
      ProductCard(
        name: 'Карточка 89',
        modeIndex: 0,
        shape: 'cylinder',
        entry: 'area',
        material: m,
        dustType: dustType,
        workMode: workMode,
        values: {
          'height': 600,
          'dOut': 400,
          'dIn': 260,
          'targetArea': 10,
          'thickness': thickness,
          'capsHeight': 35,
          'kEff': 1,
          'gap': 2,
          'flow': 600,
          'dpAllowed': 150,
        },
      );

  /// Открыть карточку; потолок 2.0 — выше и нормы 0.8, и запасной 1.2,
  /// чтобы ограничивала норма пыли.
  Future<void> open(WidgetTester tester, ProductCard c) async {
    await tester.runAsync(() => cards.add(c));
    tester.view.physicalSize = const Size(1000, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey<CalcScreenState>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CalcScreen(
      key: key,
      modes: kModes,
      bus: ParamBus()..update('material', 'Полотно', Object()),
      cards: cards,
      materials: materials,
      dust: dust,
      velocityCeiling: () => 2.0,
    ))));
    await tester.pumpAndSettle();
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
  }

  CalcResult result(WidgetTester tester) =>
      tester.widget<ResultsView>(find.byType(ResultsView)).result;

  Future<String> report(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.share_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Текстовая сводка'));
    await tester.pumpAndSettle();
    expect(sharedText, isNotNull);
    return sharedText!;
  }

  group('карточка без меток в снимке', () {
    testWidgets(
        'справочник provisional, снимок без меток: предупреждения нет, '
        'уведомления о расхождении нет', (tester) async {
      await open(tester, card(snap()));
      expect(find.textContaining('отличаются от справочника'), findsNothing);
      expect(result(tester).pressureDropMedia,
          closeTo(15.516510351675006, 1e-9));
      expect(await report(tester), isNot(contains(warningMark)));
    });

    testWidgets('демо-карточка: демо-строка на месте, предупреждения нет',
        (tester) async {
      await tester.runAsync(() => materials.remove('Полотно'));
      await open(tester, card(kFactoryM704Snapshot));
      final text = await report(tester);
      expect(text, contains('Расчёт выполнен на демонстрационных данных'));
      expect(text, isNot(contains(warningMark)));
    });
  });

  testWidgets('метки берутся из снимка карточки, а не из справочника',
      (tester) async {
    // Справочник: всё provisional; снимок: perm provisional, прочее — паспорт.
    await open(tester, card(snap({...confirmed, 'perm': provisional})));
    final text = await report(tester);
    expect(text, contains('замером: проницаемость P.'));
  });

  testWidgets('снимок, снятый со справочника, несёт его метки',
      (tester) async {
    await open(tester, card(materials.find('Полотно')!.snapshot()));
    expect(await report(tester),
        contains('замером: проницаемость P, толщина t, плотность полотна, '
            'H_max материала.'));
  });

  testWidgets('толщина изменена вручную — «введена вручную» при паспорте',
      (tester) async {
    await open(tester, card(snap(confirmed), thickness: 0.9));
    await tester.tap(find.text('Материал').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('толщина изменена вручную'), findsOneWidget);
    expect(await report(tester),
        contains('замером: толщина t (введена вручную).'));
  });

  group('норма пыли — из живого справочника', () {
    testWidgets('предварительная норма ограничила v_доп — в списке',
        (tester) async {
      await open(tester, card(snap(confirmed), dustType: 'Мука'));
      expect(result(tester).velocityLimit, VelocityLimit.dustNorm);
      expect(await report(tester),
          contains('замером: норма скорости пыли «Мука».'));
    });

    testWidgets('паспортная норма ограничила v_доп — молчит', (tester) async {
      await open(tester, card(snap(confirmed), dustType: 'Сварка'));
      expect(result(tester).velocityLimit, VelocityLimit.dustNorm);
      expect(await report(tester), isNot(contains(warningMark)));
    });

    testWidgets('статический режим — молчит', (tester) async {
      await open(tester,
          card(snap(confirmed), dustType: 'Мука', workMode: WorkMode.static_));
      expect(result(tester).velocityLimit, isNot(VelocityLimit.dustNorm));
      expect(await report(tester), isNot(contains(warningMark)));
    });

    testWidgets('«Ручной ввод» — запасная норма без метки — молчит',
        (tester) async {
      await open(tester, card(snap(confirmed)));
      expect(result(tester).velocityLimit, VelocityLimit.dustNorm);
      expect(await report(tester), isNot(contains(warningMark)));
    });

    testWidgets('типа пыли нет в справочнике — молчит', (tester) async {
      await open(tester, card(snap(confirmed), dustType: 'Особая пыль'));
      expect(result(tester).velocityLimit, VelocityLimit.dustNorm);
      expect(find.textContaining('Типа пыли «Особая пыль» нет в справочнике'),
          findsOneWidget);
      expect(await report(tester), isNot(contains(warningMark)));
    });
  });

  test('findDustType: та же запись, из которой dustNormOr берёт норму', () {
    final types = [
      DustType(name: 'Мука', character: '', vNorm: 0.8),
      DustType(name: 'Сварка', character: '', vNorm: 0.9),
    ];
    expect(findDustType(types, '  СВАРКА ')?.name, 'Сварка');
    expect(dustNormOr(types, '  СВАРКА '), 0.9);
    expect(findDustType(types, 'Особая пыль'), isNull);
    expect(dustNormOr(types, 'Особая пыль'), kDustNormFallback);
    expect(findDustType(types, null), isNull);
  });
}
