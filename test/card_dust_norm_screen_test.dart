// #164, часть B: экран считает открытую карточку её нормой по пыли.
//
// Справочник пыли — настоящий assets/dust_factory.json (записи не
// примеры, чтобы их можно было править): «Ручная сварка» 0.9 passport,
// «Ручной ввод» 1.0 provisional, «Порошковая окраска» 1.0 provisional,
// «Роботизированная сварка, непрерывно» 0.55 passport; запасная норма
// 1.2. Потолок скорости 3.0 и ΔP₀ 400 — чтобы v_доп ограничивала именно
// норма пыли: это проверяется по причине ограничения в результате.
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
  const dustAsset = 'assets/dust_factory.json';
  const welding = 'Ручная сварка';
  const manualEntry = 'Ручной ввод';
  const powder = 'Порошковая окраска';
  const robot = 'Роботизированная сварка, непрерывно';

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
    dir = Directory.systemTemp.createTempSync('dust164_');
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
    // Заводской справочник пыли; записи — не примеры (правятся).
    final factory = jsonDecode(File(dustAsset).readAsStringSync())
        as Map<String, dynamic>;
    File('${dir.path}/dust.json').writeAsStringSync(jsonEncode({
      'baseVersion': factory['version'],
      'items': factory['items'],
      'hidden': <String>[],
      'examples': <String>[],
      'examplesRemoved': true,
    }));
    dust = CatalogStore<DustType>(
      factoryLoader: () async => File(dustAsset).readAsStringSync(),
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
    bus = ParamBus()..update('material', 'Полотно', Object());
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
    dir.deleteSync(recursive: true);
  });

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
    'dpAllowed': 400,
  };

  /// Карточка-фикстура (для старых карточек и карточек с нормой).
  ProductCard card(String dustType,
          {DustNormSnapshot? norm, WorkMode workMode = WorkMode.pulse}) =>
      ProductCard(
        name: 'Карточка 164',
        modeIndex: 0,
        shape: 'cylinder',
        entry: 'area',
        material: materials.find('Полотно')!.snapshot(),
        dustType: dustType,
        dustNorm: norm,
        workMode: workMode,
        values: values,
      );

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
      velocityCeiling: () => 3.0,
    ))));
    await tester.pumpAndSettle();
    return key;
  }

  /// Открытие из «Базы» — тем же кодом, что main.dart _openFromBase:
  /// условия в шину (publishCardToBus), потом openFromCard.
  Future<void> openFromBase(WidgetTester tester,
      GlobalKey<CalcScreenState> key, ProductCard c) async {
    publishCardToBus(bus, c, Object());
    key.currentState!.openFromCard(0, cardValuesForOpen(c), c.name);
    await tester.pumpAndSettle();
  }

  Future<void> expand(WidgetTester tester, String title) async {
    await tester.tap(find.text(title).first);
    await tester.pumpAndSettle();
  }

  /// Дождаться конца записи базы карточек, начатой экраном, и проверить
  /// файл ([done] — по его содержимому). Экран пишет в UI-колбэке, то
  /// есть в fake-зоне теста: шаги атомарной записи продвигаются только
  /// чередованием реальной зоны и pump. Недописанная запись держит файл
  /// открытым, и на Windows падает уборка каталога в tearDown. Пока
  /// запись идёт, файл не открываем: на Windows его в этот момент
  /// заменяют (delete + rename), и чтение упало бы на занятом файле —
  /// ждём по очереди записи хранилища.
  Future<void> waitCardsOnDisk(
      WidgetTester tester, bool Function(String json) done) async {
    for (var i = 0; i < 200 && cards.isSaving; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(cards.isSaving, isFalse,
        reason: 'запись базы карточек не завершилась');
    expect(done(File('${dir.path}/cards.json').readAsStringSync()), isTrue);
    await tester.pumpAndSettle();
  }

  Future<void> fillForm(WidgetTester tester) async {
    for (final e in values.entries) {
      bus.update(e.key, e.value, Object());
    }
    await tester.pumpAndSettle();
  }

  Future<void> selectDust(WidgetTester tester, String name) async {
    await expand(tester, 'Условия эксплуатации');
    await tester
        .tap(find.widgetWithText(DropdownButtonFormField<String>, 'Тип пыли'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  Future<ProductCard> saveAs(WidgetTester tester, String name) async {
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Название'), name);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Сохранить')));
    await tester.pumpAndSettle();
    await waitCardsOnDisk(tester, (json) => json.contains(name));
    return cards.find(name)!;
  }

  Future<void> setNorm(WidgetTester tester, String name, double vNorm,
      {ProvenanceMark? mark}) async {
    final d = dust.find(name)!.copy()..vNorm = vNorm;
    if (mark != null) d.provenance = mark;
    await tester.runAsync(() => dust.update(name, d));
    await tester.pumpAndSettle();
  }

  CalcResult result(WidgetTester tester) =>
      tester.widget<ResultsView>(find.byType(ResultsView)).result;

  /// v_доп ограничена нормой пыли и равна [norm].
  void expectDustLimit(WidgetTester tester, double norm) {
    final r = result(tester);
    expect(r.velocityLimit, VelocityLimit.dustNorm);
    expect(r.velocityAllowed, norm);
  }

  Future<String> report(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.share_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Текстовая сводка'));
    await tester.pumpAndSettle();
    expect(sharedText, isNotNull);
    return sharedText!;
  }

  final updateButton = find.byKey(const ValueKey('dustNormUpdate'));
  final noticeText = find.textContaining('Норма по пыли в карточке');

  testWidgets(
      'D1 (дефект): «Ручная сварка» 0.9 → сохранить → в справочнике 1.4 → '
      'открыть: расчёт с 0.9 и уведомление; «Обновить» → 1.4',
      (tester) async {
    final key = await pumpCalc(tester);
    await fillForm(tester);
    await selectDust(tester, welding);
    expectDustLimit(tester, 0.9);
    final saved = await saveAs(tester, 'Сварка');
    expect(saved.dustNorm?.toJson(), {'vNorm': 0.9, 'provenance': 'passport'});

    await setNorm(tester, welding, 1.4);
    await openFromBase(tester, key, saved);
    expectDustLimit(tester, 0.9);
    expect(
        find.text('Норма по пыли в карточке 0.9 м/мин, в справочнике '
            '1.4 м/мин. Расчёт по норме карточки.'),
        findsOneWidget);

    await tester.tap(updateButton);
    await tester.pumpAndSettle();
    expectDustLimit(tester, 1.4);
    expect(noticeText, findsNothing);
    expect(updateButton, findsNothing);
  });

  testWidgets(
      'D2 (дефект): правка справочника при открытой карточке с нормой не '
      'меняет расчёт', (tester) async {
    final c = card(welding, norm: dust.find(welding)!.normSnapshot());
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, c);
    expectDustLimit(tester, 0.9);
    await setNorm(tester, welding, 1.4);
    expectDustLimit(tester, 0.9);
    expect(noticeText, findsOneWidget);
  });

  testWidgets(
      'D3 (дефект): «Ручной ввод» из справочника (1.0) → сохранить → '
      'открыть: расчёт с 1.0, не с запасной 1.2', (tester) async {
    final key = await pumpCalc(tester);
    await fillForm(tester);
    await selectDust(tester, manualEntry);
    expectDustLimit(tester, 1.0);
    final saved = await saveAs(tester, 'Ручной ввод 1.0');
    expect(saved.dustType, manualEntry);

    await openFromBase(tester, key, saved);
    expectDustLimit(tester, 1.0);
    expect(find.textContaining('запасная норма'), findsNothing);
  });

  testWidgets(
      'D4 (охранный): тип не выбран → сохранить → открыть: запасная 1.2, '
      'ключа нормы нет', (tester) async {
    final key = await pumpCalc(tester);
    await fillForm(tester);
    expectDustLimit(tester, kDustNormFallback);
    final saved = await saveAs(tester, 'Без пыли');
    expect(saved.dustType, manualEntry);
    expect(saved.toJson().containsKey('dustNorm'), isFalse);

    await openFromBase(tester, key, saved);
    expectDustLimit(tester, kDustNormFallback);
  });

  testWidgets(
      'D11 (дефект): карточка без типа открыта из «Базы»; событие шины с '
      'другой вкладки не переключает её на «Ручной ввод» 1.0 из справочника',
      (tester) async {
    final key = await pumpCalc(tester);
    await fillForm(tester);
    final saved = await saveAs(tester, 'Без пыли');
    expect(saved.dustType, manualEntry);
    await openFromBase(tester, key, saved);
    expectDustLimit(tester, kDustNormFallback);
    // Другая вкладка меняет общее поле — обычное событие шины.
    bus.update('flow', 610.0, Object());
    await tester.pumpAndSettle();
    expectDustLimit(tester, kDustNormFallback);
  });

  testWidgets(
      'D5 (охранный): старая карточка без ключа + правка справочника → '
      'расчёт меняется, как раньше', (tester) async {
    final c = card(welding);
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, c);
    expectDustLimit(tester, 0.9);
    await setNorm(tester, welding, 1.4);
    expectDustLimit(tester, 1.4);
    expect(updateButton, findsNothing);
  });

  testWidgets(
      'D6 (охранный): статический режим — при расхождении уведомления нет',
      (tester) async {
    final c = card(welding,
        norm: dust.find(welding)!.normSnapshot(), workMode: WorkMode.static_);
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, c);
    await setNorm(tester, welding, 1.4);
    expect(result(tester).velocityLimit, isNot(VelocityLimit.dustNorm));
    expect(noticeText, findsNothing);
    expect(updateButton, findsNothing);
  });

  testWidgets(
      'D7 (дефект): тип карточки удалён из справочника, норма записана → '
      'расчёт по норме карточки, текст не про запасную норму',
      (tester) async {
    // Пользовательский тип: удаление убирает его из справочника совсем
    // (заводской только скрывается).
    final own = DustType(
        name: 'Сварка цеха 3',
        character: 'дым',
        vNorm: 0.65,
        provenance: const ProvenanceMark(Provenance.passport));
    await tester.runAsync(() => dust.add(own));
    final c = card(own.name, norm: own.normSnapshot());
    await tester.runAsync(() async {
      await cards.add(c);
      await dust.remove(own.name);
    });
    expect(dust.find(own.name), isNull);
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, c);
    expectDustLimit(tester, 0.65);
    expect(
        find.text('Типа пыли «Сварка цеха 3» нет в справочнике. '
            'Расчёт по норме карточки 0.65 м/мин.'),
        findsOneWidget);
    expect(find.textContaining('Используется запасная норма'), findsNothing);
  });

  group('отчёт: метка нормы из карточки', () {
    testWidgets(
        'D8a (дефект): passport в карточке, provisional в справочнике → '
        'предупреждения о пыли нет', (tester) async {
      final c = card(welding, norm: dust.find(welding)!.normSnapshot());
      await tester.runAsync(() => cards.add(c));
      final key = await pumpCalc(tester);
      await openFromBase(tester, key, c);
      await setNorm(tester, welding, 0.9,
          mark: const ProvenanceMark(Provenance.provisional));
      expectDustLimit(tester, 0.9);
      expect(await report(tester),
          isNot(contains('норма скорости пыли «$welding»')));
    });

    testWidgets(
        'D8b (дефект): provisional в карточке, passport в справочнике → '
        'предупреждение о пыли есть', (tester) async {
      final c = card(powder, norm: dust.find(powder)!.normSnapshot());
      await tester.runAsync(() => cards.add(c));
      final key = await pumpCalc(tester);
      await openFromBase(tester, key, c);
      await setNorm(tester, powder, 1.0,
          mark: const ProvenanceMark(Provenance.passport));
      expectDustLimit(tester, 1.0);
      expect(
          find.text('Метка нормы по пыли отличается от справочника. '
              'Расчёт по данным карточки.'),
          findsOneWidget);
      expect(await report(tester), contains('норма скорости пыли «$powder»'));
    });
  });

  testWidgets(
      'D9 (охранный): смена типа в списке при открытой карточке → норма '
      'нового типа из справочника', (tester) async {
    final c = card(welding, norm: dust.find(welding)!.normSnapshot());
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, c);
    await selectDust(tester, robot);
    expectDustLimit(tester, 0.55);
    expect(updateButton, findsNothing);
  });

  testWidgets(
      'D10 (охранный): у карточки с нормой тип больше не находится → '
      'перезапись → ключа нормы нет', (tester) async {
    final c = card(welding, norm: dust.find(welding)!.normSnapshot());
    await tester.runAsync(() => cards.add(c));
    final key = await pumpCalc(tester);
    await openFromBase(tester, key, c);
    expectDustLimit(tester, 0.9);
    // Соседняя вкладка прислала тип, которого нет в справочнике.
    bus.update('dustType', 'Особая пыль', Object());
    await tester.pumpAndSettle();
    expectDustLimit(tester, kDustNormFallback);

    await expand(tester, 'Карточка');
    await tester.tap(find.byTooltip('Обновить из текущих данных'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Записать'));
    await tester.pumpAndSettle();
    await waitCardsOnDisk(tester, (json) => json.contains('Особая пыль'));
    final saved = cards.find(c.name)!;
    expect(saved.dustType, 'Особая пыль');
    expect(saved.toJson().containsKey('dustNorm'), isFalse);
  });
}
