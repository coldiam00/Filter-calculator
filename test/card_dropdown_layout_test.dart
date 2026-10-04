// #184: список «Карточка» на экране расчёта на 320 px не переполняется.
//
// Без isExpanded список берёт ширину самого широкого пункта. На main
// (343962e) замер дал: выбранная карточка «ФВ-450 / завод «Север» —
// сменный картридж» — переполнение на 135 px, подсказка пустой базы
// «База пуста — сохраните текущий расчёт» — на 92 px. Правка по образцу
// #56 / #182: isExpanded + selectedItemBuilder (и подсказка) одной строкой
// с многоточием.
//
// Проверка — по отрисовке, а не по параметрам Text (ревью #183):
// нет исключения о переполнении, имя занимает одну строку и сокращено,
// правый край текста — в пределах поля, высота закрытого поля — как у
// поля с короткой однострочной подсказкой.
//
// Хранилище карточек — во временной папке (DataDirHarness): загрузка
// в setUp (реальная зона), запись карточки — через runAsync, в конце
// drainIo — иначе на Windows папку не удалить.
//
// Шрифт — настоящий Roboto, как в conditions_dropdowns_layout_test.
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const longName = 'ФВ-450 / завод «Север» — сменный картридж';
  const emptyHint = 'База пуста — сохраните текущий расчёт';

  late DataDirHarness h;
  late CatalogStore<ProductCard> cards;

  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await loader.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    h = DataDirHarness('card_dropdown_');
    cards = h.cards();
    await cards.load();
  });

  tearDown(() => h.dispose());

  Finder cardDropdown() =>
      find.byWidgetPredicate((w) => w is DropdownButton<String>);

  /// Экран расчёта 320×568 с раскрытым разделом «Карточка».
  Future<void> pumpCard(WidgetTester tester, Brightness brightness,
      {String? selected, Key? key}) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(brightness),
      home: Scaffold(
          body: ModeScreen(
              key: key,
              mode: kModes.first,
              bus: ParamBus(),
              cards: cards,
              initialCardName: selected)),
    ));
    await tester.pumpAndSettle();

    // Заголовок раздела (подпись поля появится только после раскрытия).
    final header = find.text('Карточка').first;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    await tester.ensureVisible(cardDropdown());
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

  Finder fieldOf(Finder text) =>
      find.ancestor(of: text, matching: find.byType(InputDecorator)).first;

  /// [text] в закрытом поле: одна строка, сокращён многоточием, правый
  /// край — в пределах поля. По отрисовке, а не по параметру Text.
  void expectEllipsized(WidgetTester tester, Finder text, String value) {
    final paragraph = tester.renderObject<RenderParagraph>(text);
    final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: value.length));
    expect(boxes.map((b) => b.top).toSet(), hasLength(1),
        reason: '«$value» обязано занимать одну строку');
    expect(paragraph.didExceedMaxLines, isTrue,
        reason: '«$value» на 320 px обязано быть сокращено');
    final drawnRight =
        boxes.map((b) => b.right).reduce((a, b) => a > b ? a : b);
    expect(drawnRight, lessThanOrEqualTo(paragraph.size.width),
        reason: 'текст рисуется за краем абзаца — не сокращён');
    expect(tester.getRect(text).right,
        lessThanOrEqualTo(tester.getRect(fieldOf(text)).right),
        reason: '«$value» выходит за правый край поля');
  }

  /// Высота закрытого поля с короткой однострочной подсказкой
  /// («Выбрать карточку») — эталон «одной строки».
  Future<double> oneLineFieldHeight(
      WidgetTester tester, Brightness brightness) async {
    await pumpCard(tester, brightness, key: const ValueKey('reference'));
    final hint = find.descendant(
        of: cardDropdown(), matching: find.text('Выбрать карточку'));
    expect(hint, findsOneWidget);
    final boxes = tester
        .renderObject<RenderParagraph>(hint)
        .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 16));
    expect(boxes.map((b) => b.top).toSet(), hasLength(1));
    return tester.getRect(fieldOf(hint)).height;
  }

  for (final brightness in Brightness.values) {
    testWidgets(
        'выбрана карточка с длинным именем — закрытый список без '
        'переполнения, имя одной строкой (${brightness.name})', (tester) async {
      await tester.runAsync(() => cards.add(testCard(longName)));

      await pumpCard(tester, brightness, selected: longName);
      final shown =
          find.descendant(of: cardDropdown(), matching: find.text(longName));
      expect(shown, findsOneWidget,
          reason: 'закрытый список обязан показывать выбранную карточку');
      expect(Theme.of(tester.element(shown)).brightness, brightness);
      expectRoboto(tester, shown);
      expect(tester.takeException(), isNull,
          reason: 'список «Карточка» переполнен на 320 px');
      expectEllipsized(tester, shown, longName);
      final height = tester.getRect(fieldOf(shown)).height;

      // Та же база, ничего не выбрано — поле с короткой подсказкой.
      expect(await oneLineFieldHeight(tester, brightness), height,
          reason: 'закрытое поле с длинным именем выше одной строки');
      expect(tester.takeException(), isNull);

      await drainIo(tester, stores: [cards]);
    });

    testWidgets(
        'пустая база — подсказка одной строкой без переполнения '
        '(${brightness.name})', (tester) async {
      await pumpCard(tester, brightness);
      final hint =
          find.descendant(of: cardDropdown(), matching: find.text(emptyHint));
      expect(hint, findsOneWidget);
      expectRoboto(tester, hint);
      expect(tester.takeException(), isNull,
          reason: 'подсказка пустой базы переполняет поле на 320 px');
      expectEllipsized(tester, hint, emptyHint);

      await drainIo(tester, stores: [cards]);
    });
  }
}
