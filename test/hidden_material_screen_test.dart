// #173: скрытый материал на экране расчёта. Экран решает «есть ли
// материал в справочнике» одним правилом — по видимым записям, из
// которых строится список (как тип пыли в #171).
//
// Скрытой бывает только заводская запись, которая не пример:
// CatalogStore.remove пример и пользовательскую запись удаляет. Поэтому
// справочник — заводской assets/materials_factory.json в рабочем файле
// без примеров (examples: []), и М704 скрывается через remove.
// Предусловие проверяется в каждом тесте: isHidden, find видит, items — нет.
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
import 'package:filter_calculator/ui/mode_screen.dart' show publishCardToBus;
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const factoryAssetPath = 'assets/materials_factory.json';
  const m704 = 'М704';
  const demoLine = 'Расчёт выполнен на демонстрационных данных';
  const notInCatalog =
      'Материала нет в справочнике, расчёт по данным карточки.';
  const differs =
      'Данные материала отличаются от справочника. Расчёт по данным карточки.';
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
  String? sharedText;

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
    dir = Directory.systemTemp.createTempSync('hidden_mat_');
    bus = ParamBus();
    cards = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"items":[]}',
      workingFileLoader: () async => File('${dir.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'items',
    );
    dust = CatalogStore<DustType>(
      factoryLoader: () async => '{"version":1,"items":[]}',
      workingFileLoader: () async => File('${dir.path}/dust.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
      factoryItemsKey: 'items',
    );
    // Рабочий файл без примеров: заводские записи — не примеры, поэтому
    // правятся через update, а remove их только скрывает.
    final factory = File(factoryAssetPath).readAsStringSync();
    final factoryDoc = jsonDecode(factory) as Map<String, dynamic>;
    File('${dir.path}/materials.json').writeAsStringSync(jsonEncode({
      'baseVersion': factoryDoc['version'],
      'items': factoryDoc['items'],
      'hidden': <String>[],
      'examples': <String>[],
      'examplesRemoved': true,
    }));
    materials = CatalogStore<FilterMaterial>(
      factoryLoader: () async => factory,
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await cards.load();
    await dust.load();
    await materials.load();
    expect(materials.isExample(m704), isFalse);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
    dir.deleteSync(recursive: true);
  });

  /// Правка справочника вне экрана — в реальной зоне, до конца записи.
  Future<void> catalogEdit(
      WidgetTester tester, Future<void> Function() op) async {
    await tester.runAsync(op);
    expect(materials.isSaving, isFalse);
    expect(cards.isSaving, isFalse);
    await tester.pumpAndSettle();
  }

  /// М704 с изменённой плотностью — заводская запись, правленная через
  /// update (так записи и становятся скрываемыми в жизни).
  Future<void> modifyM704(WidgetTester tester, {double density = 200}) =>
      catalogEdit(
          tester,
          () => materials.update(
              m704, materials.find(m704)!.copy()..density = density));

  /// Скрыть М704 и проверить предусловие: скрыт, find видит, items — нет.
  Future<void> hideM704(WidgetTester tester) async {
    await catalogEdit(tester, () => materials.remove(m704));
    expect(materials.isHidden(m704), isTrue);
    expect(materials.find(m704), isNotNull);
    expect(materials.items.map((m) => m.name), isNot(contains(m704)));
  }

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
      velocityCeiling: () => 1.2,
    ))));
    await tester.pumpAndSettle();
    return key;
  }

  ProductCard card(MaterialSnapshot snapshot) => ProductCard(
        name: 'Карточка 173',
        modeIndex: 0,
        shape: 'cylinder',
        entry: 'area',
        material: snapshot,
        values: values,
      );

  /// Открытие из «Базы» — тем же кодом, что main.dart _openFromBase.
  Future<void> openFromBase(WidgetTester tester, GlobalKey<CalcScreenState> key,
      ProductCard c) async {
    await catalogEdit(tester, () => cards.add(c));
    publishCardToBus(bus, c, Object());
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
  }

  Future<void> expandMaterial(WidgetTester tester) async {
    await tester.tap(find.text('Материал').first);
    await tester.pumpAndSettle();
  }

  /// Выбранное значение списка «Материал».
  String? selectedInList(WidgetTester tester) => tester
      .widget<DropdownButtonFormField<String>>(
          find.widgetWithText(DropdownButtonFormField<String>, 'Материал'))
      .initialValue;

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

  testWidgets(
      'H1 (дефект): без карточки выбранный материал скрыт → экран строится, '
      'материал снят с выбора, как удалённый', (tester) async {
    await modifyM704(tester);
    bus.update('material', m704, Object());
    for (final e in values.entries) {
      bus.update(e.key, e.value, Object());
    }
    await pumpCalc(tester);
    await expandMaterial(tester);
    expect(selectedInList(tester), m704);
    expect(result(tester).mediaMass, isNotNull);

    await hideM704(tester);
    expect(tester.takeException(), isNull);
    expect(selectedInList(tester), isNull);
    // Снимка нет — масса полотна не считается, как без материала.
    expect(result(tester).mediaMass, isNull);
    // Новых сообщений для этого случая нет.
    expect(find.text(notInCatalog), findsNothing);
    expect(find.text('Обновить из справочника'), findsNothing);
  });

  testWidgets(
      'H2 (дефект): карточка открыта, её материал скрыт → «нет в '
      'справочнике», кнопки «Обновить» нет, расчёт по снимку карточки',
      (tester) async {
    await modifyM704(tester);
    final snapshot = materials.find(m704)!.snapshot();
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, card(snapshot));
    expect(find.text(notInCatalog), findsNothing);
    expect(find.text(differs), findsNothing);
    final before = result(tester);
    expect(before.mediaMass, isNotNull);

    await hideM704(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(notInCatalog), findsOneWidget);
    expect(find.text('Обновить из справочника'), findsNothing);
    final after = result(tester);
    expect(after.mediaMass, before.mediaMass);
    expect(after.pressureDropMedia, before.pressureDropMedia);
    await expandMaterial(tester);
    expect(selectedInList(tester), isNull);
    expect(find.textContaining('P = 215'), findsOneWidget);
  });

  testWidgets(
      'H3 (охранный): нескрытый изменённый материал при открытой карточке → '
      '«отличаются от справочника» и кнопка «Обновить»', (tester) async {
    await modifyM704(tester);
    final snapshot = materials.find(m704)!.snapshot();
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, card(snapshot));
    final before = result(tester);

    await modifyM704(tester, density: 360);
    expect(materials.isHidden(m704), isFalse);
    expect(find.text(differs), findsOneWidget);
    expect(find.text(notInCatalog), findsNothing);
    expect(find.text('Обновить из справочника'), findsOneWidget);
    expect(result(tester).mediaMass, before.mediaMass);

    await tester.tap(find.text('Обновить из справочника'));
    await tester.pumpAndSettle();
    expect(find.text(differs), findsNothing);
    expect(
        result(tester).mediaMass, closeTo(before.mediaMass! * 360 / 200, 1e-9));
  });

  testWidgets(
      'H4 (дефект): скрытая запись со снимком, равным заводскому М704 → '
      'в отчёте строка о демонстрационных данных', (tester) async {
    // Запись не правлена: её снимок ровно заводской пример.
    expect(materials.find(m704)!.snapshot(), kFactoryM704Snapshot);
    final key = await pumpCalc(tester);
    await hideM704(tester);
    await openFromBase(tester, key, card(kFactoryM704Snapshot));
    expect(tester.takeException(), isNull);
    expect(find.text(notInCatalog), findsOneWidget);
    expect(await report(tester), contains(demoLine));
  });
}
