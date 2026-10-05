// #204, PR B: «База» на компьютере — таблица с сортировкой, фильтр по
// форме, поиск, панель выбранной карточки, двойной щелчок → «Расчёт».
//
// Таблица — настоящий BaseScreen(wide: true) с хранилищами во временной
// папке данных (DataDirHarness, как в тестах #193/#198/#201); импорт — тот
// же путь с подменённым FilePicker. Двойной щелчок и граница 1280 — через
// настоящее приложение (HomeScreen). Каждый тест доводит ввод-вывод до
// конца (drainIo): зелёный и на Windows-хосте; пути — не строками.
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/main.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:filter_calculator/ui/wide_layout.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_harness.dart';

/// Карточка формы [modeIndex] на умолчаниях полей формы и с [values]
/// поверх.
ProductCard card(
  String name, {
  required int modeIndex,
  String id = '',
  Map<String, double> values = const {},
  String material = 'М704',
  DateTime? updatedAt,
  String? comment,
  List<String> photos = const [],
}) {
  final mode = kModes[modeIndex];
  return ProductCard(
    name: name,
    id: id.isEmpty ? null : id,
    modeIndex: modeIndex,
    shape: mode.shape.name,
    values: {
      for (final f in mode.fields)
        if (f.key != 'pleatCount') f.key: f.defaultValue,
      ...values,
    },
    material: MaterialSnapshot(
        name: material, density: 180, t: 0.46, perm: 215, tMax: 80),
    comment: comment,
    photos: photos,
    createdAt: DateTime(2026, 9, 1),
    updatedAt: updatedAt,
  );
}

/// Три карточки с разными значениями в каждой колонке таблицы.
final sample = [
  card('Альфа',
      id: 'a',
      modeIndex: 0,
      values: {'height': 600},
      material: 'М704',
      updatedAt: DateTime(2026, 10, 1),
      comment: 'в'),
  card('Бета',
      id: 'b',
      modeIndex: 1,
      values: {'height': 1000},
      material: 'М706',
      updatedAt: DateTime(2026, 10, 3),
      comment: 'а',
      photos: const ['ph_1.jpg']),
  card('Гамма',
      id: 'g',
      modeIndex: 2,
      values: {'height': 660},
      material: 'М701',
      updatedAt: DateTime(2026, 10, 2),
      comment: 'б',
      photos: const ['ph_2.jpg', 'ph_3.jpg']),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DataDirHarness h;

  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await loader.load();
  });

  setUp(() {
    h = DataDirHarness('wide_base204_');
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() {
    FilePicker.platform = CancelPicker();
    h.dispose();
  });

  Future<(CatalogStore<ProductCard>, SizePhotoStore)> stores(
      WidgetTester tester, List<ProductCard> cards) async {
    final store = h.cards();
    final photos = h.photos();
    await tester.runAsync(() async {
      await store.load();
      for (final c in cards) {
        await store.add(c);
      }
    });
    return (store, photos);
  }

  Future<void> pumpBase(WidgetTester tester, CatalogStore<ProductCard> store,
      SizePhotoStore photos,
      {List<ProductCard>? opened,
      Size size = const Size(1600, 1000),
      Brightness brightness = Brightness.light}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(brightness),
      home: Scaffold(
        body: BaseScreen(
          cards: store,
          photos: photos,
          onOpen: (c) => opened?.add(c),
          wide: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Имена в строках таблицы — сверху вниз.
  List<String> rowNames(WidgetTester tester) {
    final rows = find
        .descendant(
            of: find.byKey(kWideBaseTableKey),
            matching: find.byWidgetPredicate((w) =>
                w is Material &&
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('base-row-')))
        .evaluate()
        .toList()
      ..sort((a, b) => (a.renderObject! as RenderBox)
          .localToGlobal(Offset.zero)
          .dy
          .compareTo(
              (b.renderObject! as RenderBox).localToGlobal(Offset.zero).dy));
    final byId = {for (final c in sample) c.id: c.name};
    return [
      for (final e in rows)
        byId[(e.widget.key! as ValueKey<String>)
                .value
                .substring('base-row-'.length)] ??
            '?'
    ];
  }

  Finder row(String id) => find.byKey(ValueKey('base-row-$id'));

  Future<void> sortBy(WidgetTester tester, BaseColumn column) async {
    await tester.tap(find.byKey(ValueKey('base-sort-${column.name}')));
    await tester.pumpAndSettle();
  }

  group('таблица', () {
    testWidgets('сортировка щелчком по каждой колонке, повторный — обратно',
        (tester) async {
      final (store, photos) = await stores(tester, sample);
      await pumpBase(tester, store, photos);

      // По умолчанию — по названию.
      expect(rowNames(tester), ['Альфа', 'Бета', 'Гамма']);

      // Ожидаемый порядок по возрастанию для каждой колонки.
      final areas = {for (final c in sample) c.name: cardResult(c)!.area!};
      final counts = {
        for (final c in sample) c.name: cardResult(c)!.pleatCount!
      };
      final byArea = sample.map((c) => c.name).toList()
        ..sort((a, b) => areas[a]!.compareTo(areas[b]!));
      final byCount = sample.map((c) => c.name).toList()
        ..sort((a, b) => counts[a]!.compareTo(counts[b]!));
      final expected = <BaseColumn, List<String>>{
        BaseColumn.photo: ['Альфа', 'Бета', 'Гамма'], // 0, 1, 2 фото
        BaseColumn.shape: ['Альфа', 'Бета', 'Гамма'], // цилиндр, конус, овал
        BaseColumn.size: ['Альфа', 'Гамма', 'Бета'], // L 600, 660, 1000
        BaseColumn.area: byArea,
        BaseColumn.count: byCount,
        BaseColumn.material: ['Гамма', 'Альфа', 'Бета'], // М701, М704, М706
        BaseColumn.updated: ['Альфа', 'Гамма', 'Бета'], // 1, 2, 3 октября
        BaseColumn.comment: ['Бета', 'Гамма', 'Альфа'], // а, б, в
      };
      // Числа A в таблице — те же, что в итоге карточки, и упорядочены.
      expect(areas.values.toSet(), hasLength(3),
          reason: 'проба: площади разные — порядок проверяем по делу');
      for (final e in expected.entries) {
        await sortBy(tester, e.key);
        expect(rowNames(tester), e.value, reason: '${e.key.label} ↑');
        await sortBy(tester, e.key);
        expect(rowNames(tester), e.value.reversed.toList(),
            reason: '${e.key.label} ↓');
      }
      // Название: первый щелчок — смена колонки, по возрастанию.
      await sortBy(tester, BaseColumn.name);
      expect(rowNames(tester), ['Альфа', 'Бета', 'Гамма']);
      await sortBy(tester, BaseColumn.name);
      expect(rowNames(tester), ['Гамма', 'Бета', 'Альфа']);

      // Числа A в строках — итог той же карточки (cardResult).
      for (final c in sample) {
        expect(
            find.descendant(
                of: row(c.id),
                matching: find.text(areas[c.name]!.toStringAsFixed(3))),
            findsOneWidget,
            reason: 'A карточки «${c.name}» в строке');
      }
      await drainIo(tester, stores: [store]);
    });

    testWidgets('фильтр по форме и поиск со сбросом (#191)', (tester) async {
      final (store, photos) = await stores(tester, sample);
      await pumpBase(tester, store, photos);

      expect(find.text('Все · 3'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Конус'));
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Бета']);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Овал'));
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Гамма']);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Все · 3'));
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Альфа', 'Бета', 'Гамма']);

      // Поиск по имени и по комментарию — тот же, что на телефоне.
      await tester.enterText(find.byType(TextField).first, 'гам');
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Гамма']);
      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Ничего не найдено'), findsOneWidget);
      await tester.tap(find.text('Сбросить поиск').last);
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Альфа', 'Бета', 'Гамма']);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('длинное имя и комментарий — многоточием в ячейке, полный '
        'текст — в панели', (tester) async {
      final longName = 'Картридж ${'с очень длинным названием ' * 6}конец';
      final longComment = 'Комментарий ${'про объект и завод ' * 10}';
      final (store, photos) = await stores(tester, [
        card(longName, id: 'long', modeIndex: 0, comment: longComment),
      ]);
      await pumpBase(tester, store, photos, size: const Size(1280, 900));
      final rowRect = tester.getRect(row('long'));
      for (final text in [longName, longComment]) {
        final cell =
            find.descendant(of: row('long'), matching: find.text(text));
        expect(cell, findsOneWidget);
        final p = tester.renderObject<RenderParagraph>(cell);
        expect(p.didExceedMaxLines, isTrue, reason: 'сокращено многоточием');
        final r = tester.getRect(cell);
        expect(r.right, lessThanOrEqualTo(rowRect.right));
        expect(r.height, lessThan(30), reason: 'одной строкой');
      }
      expect(tester.takeException(), isNull, reason: 'строка не переполнена');

      await tester.tap(row('long'));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      final panel = find.byKey(kWideBasePanelKey);
      expect(find.descendant(of: panel, matching: find.text(longName)),
          findsOneWidget);
      expect(find.descendant(of: panel, matching: find.text(longComment)),
          findsOneWidget);
      await drainIo(tester, stores: [store]);
    });
  });

  group('панель выбранной карточки', () {
    testWidgets('ничего не выбрано → «Выберите карточку»; щелчок → панель '
        'с итогом A·v·N; щелчок не открывает расчёт', (tester) async {
      final opened = <ProductCard>[];
      final (store, photos) = await stores(tester, sample);
      await pumpBase(tester, store, photos, opened: opened);
      expect(find.text('Выберите карточку'), findsOneWidget);

      await tester.tap(row('a'));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      expect(find.text('Выберите карточку'), findsNothing);
      final panel = find.byKey(kWideBasePanelKey);
      expect(find.descendant(of: panel, matching: find.text('Альфа')),
          findsOneWidget);
      final r = cardResult(sample[0])!;
      expect(
          find.descendant(
              of: panel,
              matching: find.text('${r.area!.toStringAsFixed(3)} м² · '
                  '${r.filtrationSpeed!.toStringAsFixed(2)} м/мин · '
                  '${r.pleatCount} шт')),
          findsOneWidget);
      expect(opened, isEmpty, reason: 'одиночный щелчок только выбирает');

      // «Открыть в расчёте» — то же действие, что двойной щелчок.
      await tester.tap(find.text('Открыть в расчёте'));
      await tester.pumpAndSettle();
      expect(opened.map((c) => c.id), ['a']);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('двойной щелчок по строке → «Открыть в расчёте»',
        (tester) async {
      final opened = <ProductCard>[];
      final (store, photos) = await stores(tester, sample);
      await pumpBase(tester, store, photos, opened: opened);
      await tester.tap(row('g'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(row('g'));
      await tester.pumpAndSettle();
      expect(opened.map((c) => c.id), ['g']);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('«Переименовать» — тот же диалог; выбор держится за '
        'карточкой', (tester) async {
      final (store, photos) = await stores(tester, sample);
      await pumpBase(tester, store, photos);
      await tester.tap(row('b'));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Изменить'));
      await tester.pumpAndSettle();
      expect(find.text('Изменить карточку'), findsOneWidget);
      await tester.enterText(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
          'Бета-2');
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Сохранить')));
      // Слушатели оповещаются после записи файла — ждём её конца.
      await pumpUntil(
          tester, () => store.find('Бета-2') != null && !store.isSaving);
      await pumpReal(tester, 2);
      await tester.pumpAndSettle();
      expect(store.find('Бета-2')?.id, 'b');
      expect(
          find.descendant(
              of: find.byKey(kWideBasePanelKey), matching: find.text('Бета-2')),
          findsOneWidget);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('«Удалить» — подтверждение; после удаления — «Выберите '
        'карточку»', (tester) async {
      final (store, photos) = await stores(tester, sample);
      await pumpBase(tester, store, photos);
      await tester.tap(row('a'));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Удалить'));
      await tester.pumpAndSettle();
      expect(find.text('Удалить карточку «Альфа»?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
      await pumpUntil(
          tester, () => store.find('Альфа') == null && !store.isSaving);
      await pumpReal(tester, 2);
      await tester.pumpAndSettle();
      expect(store.find('Альфа'), isNull);
      expect(rowNames(tester), ['Бета', 'Гамма']);
      expect(find.text('Выберите карточку'), findsOneWidget);
      await drainIo(tester, stores: [store]);
    });
  });

  group('импорт и экспорт базы', () {
    List<int> fileFromPc() => buildExchangeArchive([
          card('С компьютера', id: 'pc1', modeIndex: 0).toJson(),
        ], const [], source: ExchangeSource(
            device: 'ПК', exportedAt: DateTime(2026, 10, 3, 9, 15)));

    testWidgets('пустая база: «Импорт из файла…» есть (#198), тот же '
        'диалог и резервная копия (#193); экспорт недоступен', (tester) async {
      final (store, photos) = await stores(tester, const []);
      await pumpBase(tester, store, photos);
      expect(find.text('База пуста'), findsOneWidget);
      final export = tester.widget<ButtonStyleButton>(find.ancestor(
          of: find.text('Экспорт базы (.fcards)'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));
      expect(export.onPressed, isNull, reason: 'выгружать нечего');

      FilePicker.platform = BytesPicker(fileFromPc(), name: 'база.fcards');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Импорт из файла…'));
      await pumpUntil(
          tester, () => find.text('Импортировать').evaluate().isNotEmpty);
      expect(find.textContaining('Файл с „ПК“, выгружен 03.10.2026 09:15'),
          findsOneWidget);
      await tester.tap(find.text('Импортировать'));
      await pumpUntil(
          tester, () => find.textContaining('Импорт: ').evaluate().isNotEmpty);
      await pumpReal(tester, 2);
      await tester.pumpAndSettle();

      expect(store.items.map((c) => c.id), ['pc1']);
      expect(find.text('С компьютера'), findsOneWidget,
          reason: 'карточка в таблице');
      expect(h.backupNames(), hasLength(1), reason: 'копия перед импортом');
      expect(
          tester
              .widget<ButtonStyleButton>(find.ancestor(
                  of: find.text('Экспорт базы (.fcards)'),
                  matching:
                      find.byWidgetPredicate((w) => w is ButtonStyleButton)))
              .onPressed,
          isNotNull);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('непустая база: «Импорт из файла…» и «Экспорт базы» в шапке',
        (tester) async {
      final (store, photos) = await stores(tester, sample);
      await pumpBase(tester, store, photos);
      final header = find.byKey(kWideBaseHeaderKey);
      expect(
          find.descendant(of: header, matching: find.text('Импорт из файла…')),
          findsOneWidget);
      expect(
          find.descendant(
              of: header, matching: find.text('Экспорт базы (.fcards)')),
          findsOneWidget);
      await drainIo(tester, stores: [store]);
    });
  });

  testWidgets('тёмная тема: текст таблицы и панели читается на тёмном фоне',
      (tester) async {
    final (store, photos) = await stores(tester, sample);
    await pumpBase(tester, store, photos, brightness: Brightness.dark);
    await tester.tap(row('a'));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    final scheme =
        Theme.of(tester.element(find.byKey(kWideBaseTableKey))).colorScheme;
    double lum(Color c) {
      double ch(double v) => v <= 0.03928
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
    }

    final onFill = find
        .descendant(
            of: find.byWidgetPredicate(
                (w) => w is ButtonStyleButton || w is IconButton),
            matching: find.byType(RichText))
        .evaluate()
        .map((e) => e.renderObject)
        .toSet();
    var checked = 0;
    for (final e in find.byType(RichText).evaluate()) {
      final p = e.renderObject! as RenderParagraph;
      if (onFill.contains(p)) continue;
      final color = p.text.style?.color;
      if (color == null || color.a == 0) continue;
      final a = lum(color), b = lum(scheme.surfaceContainerHighest);
      final contrast = (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
      expect(contrast, greaterThanOrEqualTo(3.0),
          reason: '«${p.text.toPlainText()}» — тёмный текст на тёмном фоне');
      checked++;
    }
    expect(checked, greaterThan(30));
    await drainIo(tester, stores: [store]);
  });

  group('в приложении', () {
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return h.dir.path;
        }
        return null;
      });
      // Кэш строк rootBundle хранит Future прошлого теста из его
      // fake-async зоны — см. wide_calc_layout_test.dart.
      rootBundle.clear();
    });
    tearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null));

    CalcScreen calcOf(WidgetTester tester) => tester
        .widget<CalcScreen>(find.byType(CalcScreen, skipOffstage: false));

    Future<List<CatalogStore<Object?>>> pumpApp(
        WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildFilterCalculatorApp());
      final calc = tester
          .widget<CalcScreen>(find.byType(CalcScreen, skipOffstage: false));
      final stores = <CatalogStore<Object?>>[
        calc.materials!,
        calc.dust!,
        calc.cards!,
      ];
      await pumpUntil(
          tester, () => stores.every((s) => s.isLoaded && !s.isSaving));
      await tester.runAsync(() async {
        for (final c in sample) {
          await calc.cards!.add(c);
        }
      });
      await pumpUntil(tester, () => stores.every((s) => !s.isSaving));
      await tester.pumpAndSettle();
      return stores;
    }

    Future<void> openBase(WidgetTester tester) async {
      await tester.tap(find.descendant(
          of: find.byType(NavigationRail), matching: find.text('База')));
      await tester.pumpAndSettle();
    }

    testWidgets('двойной щелчок по строке → карточка открыта в «Расчёте»',
        (tester) async {
      final stores = await pumpApp(tester, const Size(1920, 1000));
      await openBase(tester);
      expect(find.byKey(kWideBaseTableKey), findsOneWidget);

      // Одиночный щелчок — только выбор: раздел не меняется.
      await tester.tap(row('b'));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      NavigationRail rail() =>
          tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail().selectedIndex, 1);

      await tester.tap(row('b'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(row('b'));
      await tester.pumpAndSettle();

      expect(rail().selectedIndex, 0, reason: 'открыт «Расчёт»');
      // Форма карточки (конус), её имя в шапке и её значения в полях.
      final header = find.byKey(kWideHeaderKey);
      expect(find.descendant(of: header, matching: find.text('Бета')),
          findsOneWidget);
      expect(
          tester
              .widget<TextField>(
                  find.widgetWithText(TextField, 'Высота конуса по оси (L)'))
              .controller!
              .text,
          '1000');
      await drainIo(tester, stores: stores);
    });

    Future<void> doubleClick(WidgetTester tester, Finder f) async {
      await tester.tap(f);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> select(WidgetTester tester, String id) async {
      await tester.tap(row(id));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
    }

    Future<void> openCalc(WidgetTester tester) async {
      await tester.tap(find.descendant(
          of: find.byType(NavigationRail), matching: find.text('Расчёт')));
      await tester.pumpAndSettle();
    }

    testWidgets('переименование в «Базе» не сбрасывает выбор в «Расчёте»; '
        '«Обновить из текущих данных» пишет в неё (ревью #206)',
        (tester) async {
      final stores = await pumpApp(tester, const Size(1920, 1000));
      final cards = calcOf(tester).cards!;
      await openBase(tester);
      await doubleClick(tester, row('b'));
      final header = find.byKey(kWideHeaderKey);
      expect(find.descendant(of: header, matching: find.text('Бета')),
          findsOneWidget);

      await openBase(tester);
      await select(tester, 'b');
      await tester.tap(find.text('Изменить'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
          'Бета-2');
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Сохранить')));
      await pumpUntil(
          tester, () => cards.find('Бета-2') != null && !cards.isSaving);
      await pumpReal(tester, 2);
      await tester.pumpAndSettle();

      await openCalc(tester);
      expect(find.descendant(of: header, matching: find.text('Бета-2')),
          findsOneWidget,
          reason: 'в «Расчёте» выбрана та же карточка, под новым именем');
      expect(find.descendant(of: header, matching: find.text('не выбрана')),
          findsNothing);

      await tester.enterText(
          find.widgetWithText(TextField, 'Высота конуса по оси (L)'), '1100');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Обновить из текущих данных'));
      await tester.pumpAndSettle();
      expect(find.text('Записать текущие данные в «Бета-2»?'), findsOneWidget);
      await tester.tap(find.text('Записать'));
      await pumpUntil(tester,
          () => cards.find('Бета-2')?.values['height'] == 1100 && !cards.isSaving);
      await pumpReal(tester, 2);
      final updated = cards.find('Бета-2')!;
      expect(updated.id, 'b', reason: 'записано в ту же карточку');
      expect(updated.values['height'], 1100);
      expect(cards.find('Бета'), isNull, reason: 'новой карточки нет');
      expect(cards.items, hasLength(3));
      await drainIo(tester, stores: stores);
    });

    testWidgets('итог A·v·N в панели — из снимка карточки: правка материала '
        'в справочнике его не меняет; совпадает с «Расчётом» после '
        'открытия (ревью #206)', (tester) async {
      final stores = await pumpApp(tester, const Size(1920, 1000));
      final calc = calcOf(tester);
      // Свой материал справочника (пример редактировать нельзя) и карточка
      // с его снимком.
      FilterMaterial mat(double t, double perm) => FilterMaterial(
          name: 'Мат-Т', group: 'Полиэстер', density: 180, t: t, perm: perm);
      await tester.runAsync(() async {
        await calc.materials!.add(mat(0.46, 215));
        await calc.cards!.add(card('Дельта',
            id: 'd',
            modeIndex: 0,
            values: {'thickness': 0.46},
            material: 'Мат-Т'));
      });
      await pumpUntil(tester,
          () => !calc.materials!.isSaving && !calc.cards!.isSaving);
      await pumpReal(tester, 2);
      await tester.pumpAndSettle();
      await openBase(tester);
      await select(tester, 'd');
      final panel = find.byKey(kWideBasePanelKey);
      final totalFinder =
          find.descendant(of: panel, matching: find.textContaining(' м/мин · '));
      expect(totalFinder, findsOneWidget);
      final before = tester.widget<Text>(totalFinder).data!;

      // Справочный «Мат-Т» стал другим: проницаемость и толщина.
      await tester.runAsync(
          () => calc.materials!.update('Мат-Т', mat(1.2, 40)));
      await pumpUntil(tester, () => !calc.materials!.isSaving);
      await pumpReal(tester, 2);
      await tester.pumpAndSettle();
      expect(calc.materials!.find('Мат-Т')!.perm, 40,
          reason: 'проба: справочник действительно изменился');
      expect(tester.widget<Text>(totalFinder).data, before,
          reason: 'итог считается из снимка карточки');

      // Тот же итог в «Расчёте» после «Открыть в расчёте».
      await tester.tap(find.text('Открыть в расчёте'));
      await tester.pumpAndSettle();
      final r = tester
          .widget<ResultsView>(find.byWidgetPredicate(
              (w) => w is ResultsView && w.part == ResultsPart.summary))
          .result;
      expect(
          '${r.area!.toStringAsFixed(3)} м² · '
          '${r.filtrationSpeed!.toStringAsFixed(2)} м/мин · '
          '${r.pleatCount} шт',
          before);
      await drainIo(tester, stores: stores);
    });

    testWidgets('граница: 1279 — телефонный список, 1280 — таблица',
        (tester) async {
      final stores = await pumpApp(tester, const Size(1279, 900));
      await tester.tap(find.text('База').last);
      await tester.pumpAndSettle();
      expect(find.byKey(kWideBaseTableKey), findsNothing);
      expect(find.byTooltip('Обмен карточками файлом'), findsOneWidget,
          reason: 'телефонная «База» прежняя');
      expect(find.widgetWithText(ListTile, 'Альфа'), findsOneWidget);

      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      expect(find.byKey(kWideBaseTableKey), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      expect(find.byType(ExpansionTile, skipOffstage: false), findsNothing);
      await drainIo(tester, stores: stores);
    });
  });
}
