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

void main() {
  late Directory dir;
  late CatalogStore<ProductCard> cards;
  late CatalogStore<FilterMaterial> materials;
  late CatalogStore<DustType> dust;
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
    dir = Directory.systemTemp.createTempSync('snapshot161_');
    cards = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"items":[]}',
      workingFileLoader: () async => File('${dir.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'items',
    );
    materials = CatalogStore<FilterMaterial>(
      factoryLoader: () async => '{"version":1,"items":[]}',
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
      factoryItemsKey: 'items',
    );
    await cards.load();
    dust = CatalogStore<DustType>(
      factoryLoader: () async => '{"version":1,"items":[]}',
      workingFileLoader: () async => File('${dir.path}/dust.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
      factoryItemsKey: 'items',
    );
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
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
    dir.deleteSync(recursive: true);
  });

  ProductCard card({double thickness = 0.46}) => ProductCard(
        name: 'Карточка 161',
        modeIndex: 0,
        shape: 'cylinder',
        entry: 'area',
        material: materials.find('Полотно')!.snapshot(),
        gasTemperature: 90,
        aggressive: true,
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

  Future<GlobalKey<CalcScreenState>> pumpCalc(WidgetTester tester,
      {ParamBus? bus, bool withDust = true}) async {
    tester.view.physicalSize = const Size(1000, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey<CalcScreenState>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CalcScreen(
      key: key,
      modes: kModes,
      bus: bus ?? (ParamBus()..update('material', 'Полотно', Object())),
      cards: cards,
      materials: materials,
      dust: withDust ? dust : null,
      velocityCeiling: () => 1.2,
      reportClock: () => DateTime(2026, 10, 4, 19, 5),
    ))));
    await tester.pumpAndSettle();
    return key;
  }

  Future<void> expand(WidgetTester tester, String title) async {
    await tester.tap(find.text(title).first);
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

  testWidgets('толщина карточки сохраняется при открытии через UI',
      (tester) async {
    final c = card(thickness: 0.9);
    await tester.runAsync(() => cards.add(c));
    await pumpCalc(tester);
    await expand(tester, 'Карточка');
    await tester
        .tap(find.widgetWithText(DropdownButtonFormField<String>, 'Карточка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(c.name).last);
    await tester.pumpAndSettle();
    await expand(tester, 'Материал');
    final field = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Толщина материала (t)'));
    expect(field.controller!.text, '0.9');
    expect(find.textContaining('толщина изменена вручную'), findsOneWidget);
  });

  testWidgets('неизвестный материал: полный расчёт и отчёт по снимку',
      (tester) async {
    final c = card();
    await tester.runAsync(() async {
      await cards.add(c);
      await materials.remove('Полотно');
    });
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    final r = result(tester);
    expect(r.pressureDropMedia, closeTo(15.516510351675006, 1e-9));
    expect(r.mediaMass, closeTo(1.7985343425606963, 1e-9));
    expect(r.temperatureStatus, CheckStatus.notApplicable);
    expect(r.chemStatus, CheckStatus.notApplicable);
    expect(r.hMaxStatus, CheckStatus.ok);
    final text = await report(tester);
    expect(text, contains('Полотно'));
    expect(
        text, contains('Масса полотна: ${r.mediaMass!.toStringAsFixed(3)} кг'));
    expect(text,
        contains('ΔP₀ полотна: ${r.pressureDropMedia!.toStringAsFixed(1)} Па'));
    expect(text, isNot(contains('Расчёт выполнен на демонстрационных данных')));
  });

  testWidgets('правка справочника после открытия не меняет расчёт и отчёт',
      (tester) async {
    final c = card();
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    final before = result(tester);
    final text = await report(tester);
    // Принципиально ПОСЛЕ открытия: справочник действительно изменён.
    await tester.runAsync(() => materials.update(
        'Полотно',
        FilterMaterial(
          name: 'Полотно',
          group: '',
          density: 350,
          t: 0.8,
          perm: 100,
          tMax: 150,
          chemResistant: true,
          hMax: 20,
        )));
    await tester.pumpAndSettle();
    final after = result(tester);
    expect(after.pressureDropMedia, before.pressureDropMedia);
    expect(after.mediaMass, before.mediaMass);
    expect(after.temperatureStatus, before.temperatureStatus);
    expect(after.chemStatus, before.chemStatus);
    expect(after.hMaxStatus, before.hMaxStatus);
    expect(await report(tester), text);
    await expand(tester, 'Материал');
    expect(
        tester
            .widget<TextField>(
                find.widgetWithText(TextField, 'Толщина материала (t)'))
            .controller!
            .text,
        '0.46');
  });

  testWidgets('выбор другого материала в UI заменяет снимок карточки',
      (tester) async {
    final c = card();
    await tester.runAsync(() async {
      await cards.add(c);
      await materials.add(FilterMaterial(
          name: 'Другой',
          group: '',
          density: 360,
          t: 0.46,
          perm: 107.5,
          tMax: 150,
          chemResistant: true,
          hMax: 20));
    });
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    final before = result(tester);
    await expand(tester, 'Материал');
    await tester
        .tap(find.widgetWithText(DropdownButtonFormField<String>, 'Материал'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Другой').last);
    await tester.pumpAndSettle();
    final after = result(tester);
    // Одинаковая толщина: изменения обязаны прийти именно из снимка.
    expect(after.mediaMass, closeTo(before.mediaMass! * 2, 1e-9));
    expect(
        after.pressureDropMedia, closeTo(before.pressureDropMedia! * 2, 1e-9));
    expect(after.temperatureStatus, CheckStatus.ok);
    expect(after.chemStatus, CheckStatus.ok);
    expect(after.hMaxStatus, CheckStatus.warning);
    expect(await report(tester), contains('Другой'));
  });

  testWidgets('заводской снимок М704 остаётся demo без записи справочника',
      (tester) async {
    final c = card().copyWith(material: kFactoryM704Snapshot);
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    expect(await report(tester),
        contains('Расчёт выполнен на демонстрационных данных'));
  });

  testWidgets('своя запись М704 с заводскими числами не делает отчёт demo',
      (tester) async {
    final own = FilterMaterial(
      name: 'М704',
      group: '',
      density: 180,
      t: 0.46,
      perm: 215,
      tMax: 80,
      chemResistant: false,
      hMax: 70,
    );
    final c = card().copyWith(material: own.snapshot());
    await tester.runAsync(() async {
      await materials.add(own);
      await cards.add(c);
    });
    expect(materials.isExample(own.name), isFalse);
    expect(own.snapshot(), kFactoryM704Snapshot);
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    expect(await report(tester),
        isNot(contains('Расчёт выполнен на демонстрационных данных')));
  });

  testWidgets('без справочника пыли нет предупреждения о запасной норме',
      (tester) async {
    final c = card().copyWith(dustType: 'Особая пыль');
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester, withDust: false);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    expect(find.textContaining('Типа пыли «Особая пыль» нет в справочнике'),
        findsNothing);
    expect(find.textContaining('Используется запасная норма'), findsNothing);
  });

  testWidgets('одно имя М704 не делает изменённый снимок demo', (tester) async {
    final c = card(thickness: 0.9).copyWith(
        material: const MaterialSnapshot(
            name: 'М704',
            density: 200,
            t: 0.46,
            perm: 215,
            tMax: 80,
            chemResistant: false,
            hMax: 70));
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    final text = await report(tester);
    expect(text, contains('Толщина материала (t): 0.90 мм'));
    expect(text, isNot(contains('Расчёт выполнен на демонстрационных данных')));
  });

  testWidgets('расхождение видно; явное обновление сохраняет ручную толщину',
      (tester) async {
    final c = card(thickness: 0.9);
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    final before = result(tester);
    await tester.runAsync(() => materials.update(
        'Полотно',
        FilterMaterial(
            name: 'Полотно',
            group: '',
            density: 360,
            t: 0.8,
            perm: 107.5,
            tMax: 150,
            chemResistant: true,
            hMax: 20)));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Данные материала отличаются от справочника. Расчёт по данным карточки.'),
        findsOneWidget);
    expect(result(tester).mediaMass, before.mediaMass);
    await expand(tester, 'Материал');
    expect(find.textContaining('P = 215'), findsOneWidget);
    await tester.tap(find.text('Обновить из справочника'));
    await tester.pumpAndSettle();
    expect(find.text('Обновить из справочника'), findsNothing);
    expect(find.textContaining('P = 107.5'), findsOneWidget);
    expect(result(tester).mediaMass, closeTo(before.mediaMass! * 2, 1e-9));
    expect(result(tester).temperatureStatus, CheckStatus.ok);
    expect(
        tester
            .widget<TextField>(
                find.widgetWithText(TextField, 'Толщина материала (t)'))
            .controller!
            .text,
        '0.9');
    expect(find.textContaining('толщина изменена вручную'), findsOneWidget);
    expect(await report(tester), contains('P 108'));
  });

  testWidgets('удаление материала после открытия показывает отсутствие',
      (tester) async {
    final c = card();
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    await expand(tester, 'Материал');
    final text = await report(tester);
    await tester.runAsync(() => materials.remove('Полотно'));
    await tester.pumpAndSettle();
    expect(find.text('Материала нет в справочнике, расчёт по данным карточки.'),
        findsOneWidget);
    expect(find.text('Обновить из справочника'), findsNothing);
    expect(find.textContaining('P = 215'), findsOneWidget);
    expect(await report(tester), text);
  });

  testWidgets('обычный расчёт подхватывает справочник и бережёт ручную толщину',
      (tester) async {
    await pumpCalc(tester);
    await expand(tester, 'Материал');
    await tester
        .tap(find.widgetWithText(DropdownButtonFormField<String>, 'Материал'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Полотно').last);
    await tester.pumpAndSettle();
    final before = result(tester);
    final changed = materials.find('Полотно')!.copy()
      ..density = 360
      ..perm = 107.5
      ..t = 0.8;
    await tester.runAsync(() => materials.update('Полотно', changed));
    await tester.pumpAndSettle();
    expect(result(tester).mediaMass, closeTo(before.mediaMass! * 2, 1e-9));
    final thickness = find.widgetWithText(TextField, 'Толщина материала (t)');
    expect(tester.widget<TextField>(thickness).controller!.text, '0.8');
    await tester.enterText(thickness, '0.9');
    await tester.pumpAndSettle();
    await tester.runAsync(() => materials.update(
        'Полотно',
        changed.copy()
          ..density = 180
          ..t = 0.7));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(thickness).controller!.text, '0.9');
    expect(result(tester).mediaMass, closeTo(before.mediaMass!, 1e-9));
    expect(find.text('Обновить из справочника'), findsNothing);
  });

  testWidgets('обновление обычной формы не меняет карточку через шину',
      (tester) async {
    final c = card();
    await tester.runAsync(() => cards.add(c));
    final bus = ParamBus()
      ..update('material', 'Полотно', Object())
      ..update('thickness', 0.46, Object());
    final key = await pumpCalc(tester, bus: bus);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    final text = await report(tester);
    await tester.runAsync(() => materials.update(
        'Полотно', materials.find('Полотно')!.copy()..t = 0.8));
    await tester.pumpAndSettle();
    expect(await report(tester), text);
    await tester.tap(find.text('Обновить из справочника'));
    await tester.pumpAndSettle();
    await expand(tester, 'Материал');
    expect(
        tester
            .widget<TextField>(
                find.widgetWithText(TextField, 'Толщина материала (t)'))
            .controller!
            .text,
        '0.8');
    expect(find.textContaining('толщина изменена вручную'), findsNothing);
  });

  testWidgets('неизвестный тип пыли явно предупреждает о запасной норме',
      (tester) async {
    final c = card().copyWith(dustType: 'Особая пыль');
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Типа пыли «Особая пыль» нет в справочнике. Используется запасная норма 1.2 м/мин.'),
        findsOneWidget);
    expect(result(tester).velocityAllowed, 1.2);
    await tester.runAsync(() =>
        dust.add(DustType(name: 'Особая пыль', character: '', vNorm: 0.6)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Используется запасная норма'), findsNothing);
    expect(result(tester).velocityAllowed, 0.6);
  });
}
