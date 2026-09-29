import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Скрытая заводская запись пыли на экране расчёта (#171): для экрана её
/// «нет в справочнике» — список без выбора (а не assertion при сборке),
/// предупреждение и расчёт по запасной норме или по норме карточки.
/// Одно правило поиска для значения списка, предупреждения и расчёта.
void main() {
  const factoryAssetPath = 'assets/dust_factory.json';
  const hiddenName = 'Ручная сварка';
  const values = <String, double>{
    'height': 600,
    'dOut': 400,
    'dIn': 260,
    'targetArea': 10,
    'thickness': 0.46,
    'capsHeight': 35,
    'kEff': 1,
    'gap': 2,
    'flow': 600,
    'dpAllowed': 150,
  };

  late Directory dir;
  late CatalogStore<ProductCard> cards;
  late CatalogStore<FilterMaterial> materials;
  late CatalogStore<DustType> dust;
  late ParamBus bus;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('hidden_dust_');
    bus = ParamBus()..update('material', 'Полотно', Object());
    cards = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"items":[]}',
      workingFileLoader: () async => File('${dir.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
    );
    materials = CatalogStore<FilterMaterial>(
      factoryLoader: () async => '{"version":1,"items":[]}',
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    // Рабочий файл без примеров: заводские записи — не примеры, поэтому
    // remove() их только скрывает (запись остаётся в хранилище).
    final factory = File(factoryAssetPath).readAsStringSync();
    final factoryDoc = jsonDecode(factory) as Map<String, dynamic>;
    File('${dir.path}/dust.json').writeAsStringSync(jsonEncode({
      'baseVersion': factoryDoc['version'],
      'items': factoryDoc['items'],
      'hidden': <String>[],
      'examples': <String>[],
      'examplesRemoved': true,
    }));
    dust = CatalogStore<DustType>(
      factoryLoader: () async => factory,
      workingFileLoader: () async => File('${dir.path}/dust.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
    );
    await cards.load();
    await dust.load();
    await materials.load();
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
    await dust.remove(hiddenName);
    // Предусловие: запись скрыта, но find() её по-прежнему видит.
    expect(dust.isHidden(hiddenName), isTrue);
    expect(dust.find(hiddenName), isNotNull);
    expect(dust.items.map((d) => d.name), isNot(contains(hiddenName)));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<GlobalKey<CalcScreenState>> pumpCalc(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey<CalcScreenState>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CalcScreen(
      key: key,
      modes: kModes,
      bus: bus,
      cards: cards,
      materials: materials,
      dust: dust,
      velocityCeiling: () => 2.0,
    ))));
    await tester.pumpAndSettle();
    return key;
  }

  /// Открытие из «Базы» — тем же кодом, что main.dart _openFromBase.
  Future<void> openFromBase(
      WidgetTester tester, GlobalKey<CalcScreenState> key, ProductCard c) async {
    await tester.runAsync(() => cards.add(c));
    publishCardToBus(bus, c, Object());
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
  }

  ProductCard card({DustNormSnapshot? norm}) => ProductCard(
        name: 'Карточка 171',
        modeIndex: 0,
        shape: 'cylinder',
        entry: 'area',
        material: materials.find('Полотно')!.snapshot(),
        dustType: hiddenName,
        dustNorm: norm,
        workMode: WorkMode.pulse,
        values: values,
      );

  /// Экран построился, список пыли без выбора, предупреждение с [tail].
  Future<void> expectNotInCatalog(WidgetTester tester, String tail) async {
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Условия эксплуатации'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Выбрать из справочника'), findsOneWidget);
    expect(
        find.text('Типа пыли «$hiddenName» нет в справочнике. $tail'),
        findsOneWidget);
  }

  /// v_доп ограничена нормой пыли и равна [norm].
  void expectDustLimit(WidgetTester tester, double norm) {
    final r = tester.widget<ResultsView>(find.byType(ResultsView)).result;
    expect(r.velocityLimit, VelocityLimit.dustNorm);
    expect(r.velocityAllowed, closeTo(norm, 1e-9));
  }

  const fallbackTail = 'Используется запасная норма $kDustNormFallback м/мин.';

  testWidgets('без карточки: скрытый тип из шины → запасная норма',
      (tester) async {
    bus.update('dustType', hiddenName, Object());
    await pumpCalc(tester);
    for (final e in values.entries) {
      bus.update(e.key, e.value, Object());
    }
    await tester.pumpAndSettle();
    await expectNotInCatalog(tester, fallbackTail);
    expectDustLimit(tester, kDustNormFallback);
  });

  testWidgets('карточка с нормой и скрытым типом → норма карточки',
      (tester) async {
    final key = await pumpCalc(tester);
    await openFromBase(
        tester,
        key,
        card(
            norm: const DustNormSnapshot(
                vNorm: 0.9,
                provenance: ProvenanceMark(Provenance.passport))));
    await expectNotInCatalog(tester, 'Расчёт по норме карточки 0.9 м/мин.');
    expectDustLimit(tester, 0.9);
  });

  testWidgets('старая карточка без нормы и скрытым типом → запасная норма',
      (tester) async {
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, card());
    await expectNotInCatalog(tester, fallbackTail);
    expectDustLimit(tester, kDustNormFallback);
  });
}
