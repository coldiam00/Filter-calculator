// #182: выпадающие списки раздела «Условия эксплуатации» («Режим работы»
// и «Тип пыли») на 320 px не переполняются.
//
// Без isExpanded выпадающий список берёт ширину самого широкого пункта:
// «Статический (без продувки)» не влезал на доли пикселя, заводские типы
// пыли («Роботизированная сварка, непрерывно») — заметно сильнее. Правка
// по образцу списка материала (#56): isExpanded + selectedItemBuilder с
// многоточием.
//
// Три теста, каждый в светлой и тёмной темах:
// (а) статический режим, список пыли неактивен, выбран самый длинный
//     заводской тип — закрытые списки без переполнения, выбранное имя
//     одной строкой и сокращено многоточием (по отрисовке);
// (б) то же в импульсном режиме (список пыли активен);
// (в) открытый список пыли: пункты не переполняются, самый длинный
//     выбирается касанием и показывается в закрытом списке.
//
// Шрифт — настоящий Roboto из assets/fonts, как в dp_allowed_hint_test:
// тестовый шрифт по умолчанию рисует кириллицу примерно вдвое шире, и на
// 320 px на нём переполняется всё. Проба доказывает, что текст списков
// отрисован Roboto.
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const factoryAssetPath = 'assets/dust_factory.json';
  // Самое длинное имя заводского справочника пыли.
  const longestDust = 'Роботизированная сварка, непрерывно';
  const staticLabel = 'Статический (без продувки)';

  late Directory dir;
  late CatalogStore<DustType> dust;

  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await loader.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('conditions_dropdowns_');
    // Рабочего файла нет — первый запуск: справочник = копия заводского.
    final factory = File(factoryAssetPath).readAsStringSync();
    dust = CatalogStore<DustType>(
      factoryLoader: () async => factory,
      workingFileLoader: () async => File('${dir.path}/dust.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
    );
    await dust.load();
    // Предусловие: выбранное имя — самое длинное среди видимых записей.
    final names = dust.items.map((d) => d.name).toList();
    expect(names, contains(longestDust));
    for (final n in names) {
      expect(n.length, lessThanOrEqualTo(longestDust.length),
          reason: '«$n» длиннее «$longestDust» — тест выбирает не то имя');
    }
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Finder dustDropdown() =>
      find.byWidgetPredicate((w) => w is DropdownButton<String>);

  /// Экран расчёта 320×568 с раскрытым разделом «Условия эксплуатации».
  /// [bus] — режим и тип пыли заданы заранее тем же путём, что при
  /// открытии карточки из «Базы» (publishCardToBus).
  Future<void> pumpConditions(
      WidgetTester tester, Brightness brightness, ParamBus bus) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(brightness),
      home: Scaffold(
          body: ModeScreen(mode: kModes.first, bus: bus, dust: dust)),
    ));
    await tester.pumpAndSettle();

    final header = find.text('Условия эксплуатации').first;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    await tester.ensureVisible(dustDropdown());
    await tester.pumpAndSettle();
  }

  /// Проба: текст [finder] отрисован Roboto, а не квадратным тестовым
  /// шрифтом (у того строка из N глифов ровно N·(fontSize + разрядка)).
  void expectRoboto(WidgetTester tester, Finder finder) {
    final style = DefaultTextStyle.of(tester.element(finder)).style;
    final probe = TextPainter(
      text: TextSpan(text: 'ММММММММ', style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(probe.width, lessThan(8 * style.fontSize! * 0.95),
        reason: 'текст отрисован тестовым шрифтом, а не Roboto — '
            'проверка переполнения ничего не доказывает');
    probe.dispose();
  }

  /// Выбранное имя в закрытом списке уместилось в поле одной строкой и
  /// сокращено многоточием — по отрисовке, а не по параметру Text:
  /// текст с overflow: visible рисуется за краем без исключения, и
  /// takeException() его не видит (ревью #183).
  void expectEllipsized(WidgetTester tester, Finder text) {
    final paragraph = tester.renderObject<RenderParagraph>(text);
    final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: longestDust.length));
    expect(boxes.map((b) => b.top).toSet(), hasLength(1),
        reason: 'выбранное имя обязано занимать одну строку');
    expect(paragraph.didExceedMaxLines, isTrue,
        reason: 'самое длинное имя на 320 px обязано быть сокращено');
    final drawnRight =
        boxes.map((b) => b.right).reduce((a, b) => a > b ? a : b);
    expect(drawnRight, lessThanOrEqualTo(paragraph.size.width),
        reason: 'текст рисуется за краем абзаца — не сокращён');
    final field = find
        .ancestor(of: text, matching: find.byType(InputDecorator))
        .first;
    expect(tester.getRect(text).right,
        lessThanOrEqualTo(tester.getRect(field).right),
        reason: 'выбранное имя выходит за правый край поля');
  }

  /// Закрытые списки показывают выбранное: режим и самый длинный тип пыли.
  void expectClosedSelection(WidgetTester tester, String modeLabel) {
    final dustText = find.descendant(
        of: dustDropdown(), matching: find.text(longestDust));
    expect(dustText, findsOneWidget,
        reason: 'закрытый список пыли обязан показывать выбранный тип');
    expect(
        find.descendant(
            of: find.byWidgetPredicate((w) => w is DropdownButton<WorkMode>),
            matching: find.text(modeLabel)),
        findsOneWidget);
    expectRoboto(tester, dustText);
    expectEllipsized(tester, dustText);
  }

  for (final brightness in Brightness.values) {
    testWidgets('статический режим, выбран самый длинный тип пыли — '
        'закрытые списки без переполнения (${brightness.name})',
        (tester) async {
      final bus = ParamBus()
        ..update('workMode', WorkMode.static_, Object())
        ..update('dustType', longestDust, Object());
      await pumpConditions(tester, brightness, bus);

      // Проба: список пыли неактивен — именно этот вид и проверяем.
      final dd = tester.widget<DropdownButton<String>>(dustDropdown());
      expect(dd.onChanged, isNull,
          reason: 'в статическом режиме список пыли неактивен');
      expect(Theme.of(tester.element(dustDropdown())).brightness, brightness);
      expectClosedSelection(tester, staticLabel);

      expect(tester.takeException(), isNull,
          reason: 'раздел «Условия эксплуатации» переполнен на 320 px');
    });

    testWidgets('импульсный режим, выбран самый длинный тип пыли — '
        'закрытые списки без переполнения (${brightness.name})',
        (tester) async {
      final bus = ParamBus()
        ..update('workMode', WorkMode.pulse, Object())
        ..update('dustType', longestDust, Object());
      await pumpConditions(tester, brightness, bus);

      final dd = tester.widget<DropdownButton<String>>(dustDropdown());
      expect(dd.onChanged, isNotNull,
          reason: 'в импульсном режиме список пыли активен');
      expect(Theme.of(tester.element(dustDropdown())).brightness, brightness);
      expectClosedSelection(tester, 'Импульсная продувка');

      expect(tester.takeException(), isNull,
          reason: 'раздел «Условия эксплуатации» переполнен на 320 px');
    });

    testWidgets('открытый список пыли на 320 px: пункты не переполняются, '
        'самый длинный выбирается (${brightness.name})', (tester) async {
      final bus = ParamBus()..update('workMode', WorkMode.pulse, Object());
      await pumpConditions(tester, brightness, bus);

      await tester.tap(dustDropdown());
      await tester.pumpAndSettle();

      // Пункт в открытом меню (в закрытом поле имена тоже есть — .last).
      final item = find.text(longestDust).last;
      await tester.scrollUntilVisible(item, 50,
          scrollable: find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .last);
      await tester.pumpAndSettle();
      expectRoboto(tester, item);
      expect(tester.getRect(item).right, lessThanOrEqualTo(320),
          reason: 'пункт меню вылез за экран');
      expect(tester.takeException(), isNull,
          reason: 'пункты открытого списка пыли переполнены на 320 px');

      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(bus.get('dustType'), longestDust);
      expectClosedSelection(tester, 'Импульсная продувка');

      expect(tester.takeException(), isNull,
          reason: 'закрытый список пыли переполнен после выбора');
    });
  }
}
