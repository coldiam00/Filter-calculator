// #204, PR A: широкая раскладка «Расчёта» для компьютера.
//
// Всё — через настоящий экран приложения (buildFilterCalculatorApp →
// HomeScreen): раскладку выбирает его LayoutBuilder по ширине окна.
// Папка данных — временная (подмена path_provider, как в
// app_data_dir_test); в конце каждого теста — drainIo: записи хранилищ
// доведены до конца, папку можно удалить и на Windows-хосте.
//
// Подписи полей проверяются с настоящим Roboto из assets/fonts (как #182):
// тестовый шрифт рисует кириллицу примерно вдвое шире, на нём проверка
// «подпись видна целиком» ничего бы не доказала. Подписи схемы рисует
// CustomPainter шрифтом по умолчанию — в тесте это квадратный FlutterTest,
// шире любого настоящего: геометрия подписей проверяется с запасом.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart' show FilterShape;
import 'package:filter_calculator/main.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/cartridge_diagram.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:filter_calculator/ui/wide_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_harness.dart' show drainIo, pumpReal;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory docs;

  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await loader.load();
  });

  setUp(() {
    docs = Directory.systemTemp.createTempSync('wide204_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') return docs.path;
      return null;
    });
    SharedPreferences.setMockInitialValues({});
    // Кэш строк rootBundle хранит Future прошлого теста, созданный в его
    // fake-async зоне: его подписчики в новом тесте не вызываются никогда,
    // и заводские справочники «не загружаются». Каждый тест — с чистого
    // кэша, как запуск приложения.
    rootBundle.clear();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });

  CalcScreen calcOf(WidgetTester tester) =>
      tester.widget<CalcScreen>(find.byType(CalcScreen, skipOffstage: false));

  List<CatalogStore<Object?>> storesOf(WidgetTester tester) {
    final c = calcOf(tester);
    return [c.materials!, c.dust!, c.cards!];
  }

  /// Хранилища загружены и не пишут; кадры анимаций отрисованы.
  Future<void> settle(WidgetTester tester) async {
    final stores = storesOf(tester);
    bool idle() => stores.every((s) => s.isLoaded && !s.isSaving);
    for (var i = 0; i < 300 && !idle(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(idle(), isTrue, reason: 'хранилища не загрузились');
    await tester.pumpAndSettle();
  }

  /// Окно [size] (логические px) и настоящее приложение.
  Future<void> pumpApp(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildFilterCalculatorApp());
    await settle(tester);
  }

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    final stores = storesOf(tester);
    await drainIo(tester, stores: stores);
  }

  /// Выбрать [item] в списке, который сейчас показывает [shown].
  Future<void> pick(WidgetTester tester, String shown, String item) async {
    // Колонка прокручивается отдельно — список может быть ниже края.
    await tester.ensureVisible(find.text(shown).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(shown).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await settle(tester);
  }

  /// Условия макета: М704, порошковая окраска — самый высокий результат
  /// (все строки скорости и сопротивления заполнены).
  Future<void> mockupConditions(WidgetTester tester) async {
    await pick(tester, 'Выбрать из справочника', 'М704');
    await pick(tester, 'Выбрать из справочника', 'Порошковая окраска');
  }

  Future<void> selectShape(WidgetTester tester, String shape) async {
    await tester.tap(find.text(shape).first);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  group('граница 1280: по ширине окна', () {
    testWidgets('1279 — телефонная раскладка, как была', (tester) async {
      await pumpApp(tester, const Size(1279, 900));
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(ExpansionTile), findsWidgets,
          reason: 'на телефоне секции сворачиваются');
      expect(find.byType(AppBar), findsOneWidget);
      expect(calcOf(tester).wide, isFalse);
      await finish(tester);
    });

    testWidgets('1280 — широкая: панель слева, ни одной свёртки',
        (tester) async {
      await pumpApp(tester, const Size(1280, 900));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(AppBar), findsNothing,
          reason: 'в широком виде иконок в AppBar нет — они на панели');
      // Во всём дереве, включая скрытые формы и «Базу».
      expect(find.byType(ExpansionTile, skipOffstage: false), findsNothing);
      for (final label in [
        'Расчёт',
        'База',
        'Материалы',
        'Пыль',
        'Настройки',
        'О программе',
      ]) {
        expect(
            find.descendant(
                of: find.byType(NavigationRail), matching: find.text(label)),
            findsOneWidget,
            reason: '«$label» на панели слева');
      }
      expect(calcOf(tester).wide, isTrue);
      await finish(tester);
    });

    testWidgets('сузил окно — телефонный вид с теми же данными, расширил — '
        'снова широкий', (tester) async {
      await pumpApp(tester, const Size(1920, 1000));
      await tester.enterText(field('Внешний диаметр гофры (D_out)'), '450');
      await tester.pumpAndSettle();

      await resize(tester, const Size(1000, 1000));
      expect(find.byType(NavigationBar), findsOneWidget);
      final phone = field('Внешний диаметр гофры (D_out)');
      expect(phone, findsOneWidget);
      expect(tester.widget<TextField>(phone).controller!.text, '450',
          reason: 'состояние экрана формы не пересоздаётся при смене '
              'раскладки');

      await resize(tester, const Size(1920, 1000));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(
          tester
              .widget<TextField>(field('Внешний диаметр гофры (D_out)'))
              .controller!
              .text,
          '450');
      await finish(tester);
    });

    testWidgets('панель: «База» переключает раздел, «Материалы» открывает '
        'справочник', (tester) async {
      await pumpApp(tester, const Size(1920, 1000));
      await tester.tap(find.descendant(
          of: find.byType(NavigationRail), matching: find.text('База')));
      await tester.pumpAndSettle();
      expect(
          tester.widget<NavigationRail>(find.byType(NavigationRail))
              .selectedIndex,
          1);
      await tester.tap(find.text('Материалы'));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byType(AppBar), matching: find.text('Материалы')),
          findsOneWidget,
          reason: 'открыт экран справочника материалов');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await finish(tester);
    });
  });

  group('1920×1000: всё видно без прокрутки', () {
    for (final shape in ['Цилиндр', 'Конус', 'Овал']) {
      testWidgets('$shape по умолчанию', (tester) async {
        await pumpApp(tester, const Size(1920, 1000));
        await mockupConditions(tester);
        await selectShape(tester, shape);

        for (final key in kWideColumnKeys) {
          final scrollable = find.descendant(
              of: find.byKey(key), matching: find.byType(Scrollable));
          final position =
              tester.state<ScrollableState>(scrollable.first).position;
          expect(position.maxScrollExtent, 0,
              reason: '$shape: колонка $key не помещается в 1000 px '
                  '(лишние ${position.maxScrollExtent} px)');
        }

        const screen = Rect.fromLTWH(0, 0, 1920, 1000);
        void visible(Finder f, String what) {
          expect(f, findsWidgets, reason: '$shape: нет «$what»');
          for (final e in f.evaluate()) {
            final box = e.renderObject! as RenderBox;
            final r = box.localToGlobal(Offset.zero) & box.size;
            expect(
                screen.contains(r.topLeft) &&
                    screen.contains(r.bottomRight - const Offset(1, 1)),
                isTrue,
                reason: '$shape: «$what» $r за пределами экрана');
          }
        }

        // Каждое поле ввода, схема, итог, все промежуточные величины.
        visible(find.byType(TextField), 'поле ввода');
        visible(find.byType(CartridgeDiagram), 'схема');
        for (final part in [ResultsPart.summary, ResultsPart.details]) {
          visible(
              find.byWidgetPredicate(
                  (w) => w is ResultsView && w.part == part),
              part.name);
        }
        for (final row in [
          'Высота гофры (H)',
          'Число гофр (N)',
          'Площадь фильтрации (A)',
          'Масса полотна',
        ]) {
          visible(find.text(row), row);
        }
        visible(find.text('Агрессивная среда'), 'Агрессивная среда');
        await finish(tester);
      });
    }

    testWidgets('ниже 1000 px колонки прокручиваются каждая отдельно',
        (tester) async {
      await pumpApp(tester, const Size(1920, 640));
      await selectShape(tester, 'Овал');
      ScrollPosition pos(int i) => tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byKey(kWideColumnKeys[i]),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      expect(pos(0).maxScrollExtent, greaterThan(0));
      await tester.drag(
          find.byKey(kWideColumnKeys[0]), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(pos(0).pixels, greaterThan(0));
      expect(pos(1).pixels, 0, reason: 'середина не прокручивается вместе');
      expect(pos(2).pixels, 0, reason: 'правая не прокручивается вместе');
      await finish(tester);
    });
  });

  testWidgets('ввод в широком виде пересчитывает результат и схему — '
      'та же логика, что на телефоне', (tester) async {
    await pumpApp(tester, const Size(1920, 1000));
    CartridgeDiagram diagram() => tester.widget<CartridgeDiagram>(
        find.byType(CartridgeDiagram));
    ResultsView summary() => tester.widget<ResultsView>(find.byWidgetPredicate(
        (w) => w is ResultsView && w.part == ResultsPart.summary));
    final areaBefore = summary().result.area;
    expect(diagram().values['dOut'], 400);

    await tester.enterText(field('Внешний диаметр гофры (D_out)'), '500');
    await tester.pumpAndSettle();

    expect(diagram().values['dOut'], 500, reason: 'схема не пересчиталась');
    expect(diagram().result, same(summary().result),
        reason: 'схема и итог — от одного расчёта');
    final details = tester.widget<ResultsView>(find.byWidgetPredicate(
        (w) => w is ResultsView && w.part == ResultsPart.details));
    expect(details.result, same(summary().result),
        reason: 'промежуточные величины — от того же расчёта');
    expect(summary().result.area, isNot(areaBefore),
        reason: 'итог не пересчитался');
    // Связанные поля тройки β ↔ A ↔ N подставлены тем же механизмом (#63).
    expect(
        tester
            .widget<TextField>(field('Число гофр — всего (N)'))
            .controller!
            .text,
        '${summary().result.pleatCount}');
    await finish(tester);
  });

  group('подписи не наслаиваются и не выходят за пределы', () {
    void expectLabelsFit(Map<String, Rect> rects, Size size, String what) {
      final canvas = Offset.zero & size;
      final entries = rects.entries.toList();
      for (final e in entries) {
        expect(canvas.contains(e.value.topLeft), isTrue,
            reason: '$what: ${e.key} ${e.value} вне холста $size');
        expect(canvas.contains(e.value.bottomRight), isTrue,
            reason: '$what: ${e.key} ${e.value} вне холста $size');
      }
      for (var i = 0; i < entries.length; i++) {
        for (var j = i + 1; j < entries.length; j++) {
          expect(entries[i].value.overlaps(entries[j].value), isFalse,
              reason: '$what: ${entries[i].key} × ${entries[j].key}');
        }
      }
    }

    for (final window in const [
      Size(1280, 1000),
      Size(1536, 864),
      Size(1920, 1000),
    ]) {
      testWidgets('схема на ширине холста при окне ${window.width.toInt()}',
          (tester) async {
        await pumpApp(tester, window);
        await mockupConditions(tester);
        for (final (shape, filterShape) in [
          ('Цилиндр', FilterShape.cylinder),
          ('Конус', FilterShape.cone),
          ('Овал', FilterShape.oval),
        ]) {
          await selectShape(tester, shape);
          final d = tester.widget<CartridgeDiagram>(
              find.byType(CartridgeDiagram));
          expect(d.allowSideBySide, isTrue);
          final section = tester.getSize(find.byKey(kSectionCanvasKey));
          final top = tester.getSize(find.byKey(kTopCanvasKey));
          final what = '$shape, окно ${window.width.toInt()}';
          // Сечение и вид сверху рядом — только при окне 1920.
          final sideBySide = tester.getTopLeft(find.byKey(kSectionCanvasKey))
                  .dy ==
              tester.getTopLeft(find.byKey(kTopCanvasKey)).dy;
          expect(sideBySide, window.width == 1920, reason: what);
          for (final focus in [null, 'thickness', 'height']) {
            final errors = d.result == null
                ? const <String>{}
                : errorDimensionKeys(d.result!, filterShape);
            expectLabelsFit(
                sectionLabelRects(
                    shape: filterShape,
                    values: d.values,
                    size: section,
                    focusedKey: focus,
                    errorKeys: errors),
                section,
                '$what, сечение, фокус $focus');
            final g = topViewGeometry(
                shape: filterShape,
                values: d.values,
                width: top.width,
                result: d.result,
                focusedKey: focus,
                errorKeys: errors);
            expect(g.size, top, reason: '$what: холст вида сверху');
            expectLabelsFit(g.labels, g.size, '$what, вид сверху, фокус $focus');
          }
        }
        await finish(tester);
      });

      testWidgets('подписи полей целиком, Roboto, окно ${window.width.toInt()}',
          (tester) async {
        await pumpApp(tester, window);
        await mockupConditions(tester);
        for (final shape in ['Цилиндр', 'Конус', 'Овал']) {
          await selectShape(tester, shape);
          final decorators = find.descendant(
              of: find.byKey(kWideColumnKeys[0]),
              matching: find.byType(InputDecorator));
          expect(decorators, findsWidgets);
          var checked = 0;
          for (final e in decorators.evaluate()) {
            final decorator = e.widget as InputDecorator;
            final label = decorator.decoration.labelText;
            if (label == null) continue;
            final text = find.descendant(
                of: find.byWidget(decorator), matching: find.text(label));
            expect(text, findsOneWidget, reason: '$shape: подпись «$label»');
            final paragraph = tester.renderObject<RenderParagraph>(text);
            // Проба: подпись нарисована Roboto, а не тестовым шрифтом.
            final style = paragraph.text.style!;
            expect(style.fontFamily, 'Roboto', reason: label);
            expect(paragraph.didExceedMaxLines, isFalse,
                reason: '$shape, окно ${window.width.toInt()}: подпись '
                    '«$label» сокращена многоточием');
            final full =
                paragraph.getMaxIntrinsicWidth(double.infinity);
            expect(full, lessThanOrEqualTo(paragraph.size.width + 0.01),
                reason: '$shape: «$label» не помещается в отведённую '
                    'ширину');
            final drawn = tester.getRect(text);
            final box = tester.getRect(find.byWidget(decorator));
            expect(drawn.left, greaterThanOrEqualTo(box.left), reason: label);
            expect(drawn.right, lessThanOrEqualTo(box.right),
                reason: '$shape: «$label» выходит за поле');
            checked++;
          }
          expect(checked, greaterThanOrEqualTo(10), reason: shape);
        }
        // Самые длинные подписи — в две колонки при окне 1920, где колонка
        // 540 (не поместились бы — блок в одну колонку, тоже допустимо).
        await selectShape(tester, 'Цилиндр');
        if (window.width == 1920) {
          final kEff = tester.getRect(field('Коэфф. использования площади (k_eff)'));
          final gap = tester.getRect(field('Мин. зазор между складками (g)'));
          expect(kEff.top, gap.top,
              reason: 'при колонке 540 гофрировка — в две колонки');
        }
        await finish(tester);
      });
    }

    /// Строки абзаца [p] — той же раскладкой (текст, масштаб, ширина).
    List<ui.LineMetrics> lineMetrics(RenderParagraph p) {
      final tp = TextPainter(
        text: p.text,
        textDirection: p.textDirection,
        textScaler: p.textScaler,
        textAlign: p.textAlign,
        maxLines: p.maxLines,
        ellipsis: p.overflow == TextOverflow.ellipsis ? '\u2026' : null,
      )..layout(maxWidth: p.size.width);
      final lines = tp.computeLineMetrics();
      tp.dispose();
      return lines;
    }

    /// Текст [text] нарисован целиком: не сокращён, все строки абзаца
    /// видны (переносом, не обрезкой), сам абзац — внутри [box].
    void expectWhole(WidgetTester tester, Finder text, Rect box, String what,
        {bool oneLine = false}) {
      final p = tester.renderObject<RenderParagraph>(text);
      expect(p.text.style?.fontFamily, 'Roboto', reason: '$what: Roboto');
      expect(p.didExceedMaxLines, isFalse, reason: '$what: сокращено');
      final lines = lineMetrics(p);
      if (oneLine) {
        expect(lines, hasLength(1), reason: '$what: не одной строкой');
      }
      final height = lines.fold<double>(0, (h, l) => h + l.height);
      expect(height, lessThanOrEqualTo(p.size.height + 0.5),
          reason: '$what: строки обрезаны по высоте');
      final r = tester.getRect(text);
      expect(
          r.left >= box.left - 0.5 &&
              r.right <= box.right + 0.5 &&
              r.top >= box.top - 0.5 &&
              r.bottom <= box.bottom + 0.5,
          isTrue,
          reason: '$what: $r выходит за $box');
    }

    for (final window in const [Size(1920, 1000), Size(1280, 900)]) {
      testWidgets('метки панели слева целиком, окно ${window.width.toInt()} '
          '(ревью #205: «О программе»)', (tester) async {
        await pumpApp(tester, window);
        final rail = find.byType(NavigationRail);
        final box = tester.getRect(rail);
        for (final label in [
          'Расчёт',
          'База',
          'Материалы',
          'Пыль',
          'Настройки',
          'О программе',
        ]) {
          expectWhole(
              tester,
              find.descendant(of: rail, matching: find.text(label)),
              box,
              label);
        }
        await finish(tester);
      });
    }

    testWidgets('пункт панели при крупном шрифте переносится, а не '
        'обрезается', (tester) async {
      // Шрифт Windows (Segoe UI) шире Roboto: «О программе» не входила в
      // строку и обрезалась до «О». Крупный масштаб воспроизводит это с
      // Roboto.
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: kWideRailWidth,
                child: WideRailAction(
                    icon: Icons.info_outline,
                    label: 'О программе',
                    tooltip: 'О калькуляторе',
                    onPressed: () {}),
              ),
            ),
          ),
        ),
      ));
      final text = find.text('О программе');
      final p = tester.renderObject<RenderParagraph>(text);
      expect(lineMetrics(p).length, greaterThan(1),
          reason: 'проба: при этом масштабе подпись не входит в строку');
      expectWhole(tester, text,
          Offset.zero & const Size(kWideRailWidth, 1000), 'О программе');
    });

    for (final window in const [
      Size(1280, 1000),
      Size(1536, 864),
      Size(1920, 1000),
    ]) {
      testWidgets('списки: подсказка целиком, значение одной строкой, окно '
          '${window.width.toInt()} (ревью #205)', (tester) async {
        await pumpApp(tester, window);
        final column = find.byKey(kWideColumnKeys[0]);
        Rect fieldOf(Finder text) => tester.getRect(find
            .ancestor(of: text, matching: find.byType(InputDecorator))
            .first);
        for (final shape in ['Цилиндр', 'Конус', 'Овал']) {
          await selectShape(tester, shape);
          // Ничего не выбрано: подсказки материала и пыли.
          final hints = find.descendant(
              of: column, matching: find.text('Выбрать из справочника'));
          expect(hints, findsNWidgets(2), reason: shape);
          for (var i = 0; i < 2; i++) {
            final h = hints.at(i);
            expectWhole(tester, h, fieldOf(h), '$shape: подсказка $i',
                oneLine: true);
          }
        }
        // Выбранные значения — одной строкой в пределах поля (длинное —
        // многоточием, как #182).
        await mockupConditions(tester);
        await tester.tap(
            find.descendant(of: column, matching: find.text('Импульсная продувка')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Статический (без продувки)').last);
        await tester.pumpAndSettle();
        for (final value in [
          'М704',
          'Порошковая окраска',
          'Статический (без продувки)',
        ]) {
          final t =
              find.descendant(of: column, matching: find.text(value)).first;
          final p = tester.renderObject<RenderParagraph>(t);
          expect(lineMetrics(p), hasLength(1), reason: value);
          final r = tester.getRect(t), f = fieldOf(t);
          expect(r.left >= f.left && r.right <= f.right, isTrue,
              reason: '$value выходит за поле');
        }
        expect(tester.takeException(), isNull);
        await finish(tester);
      });
    }

    testWidgets('шапка на 1280: одна строка, без переполнения; длинное имя '
        'карточки — многоточием', (tester) async {
      await pumpApp(tester, const Size(1280, 900));
      final cards = calcOf(tester).cards!;
      final longName = 'Картридж ${'очень длинное название ' * 6}конец';
      await tester.runAsync(() => cards.add(ProductCard(
            name: longName,
            modeIndex: 0,
            shape: 'cylinder',
            values: const {'height': 600, 'dOut': 400, 'dIn': 260},
          )));
      await settle(tester);
      // Карточку открывают из списка «Карточка» в шапке.
      await tester.tap(find.text('не выбрана'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(longName).last);
      await settle(tester);

      final header = tester.getRect(find.byKey(kWideHeaderKey));
      final shown = find.descendant(
          of: find.byKey(kWideHeaderKey), matching: find.text(longName));
      expect(shown, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(shown);
      expect(paragraph.didExceedMaxLines, isTrue,
          reason: 'длинное имя сокращено многоточием');
      final dropdown = tester.getRect(find.ancestor(
          of: shown, matching: find.byType(InputDecorator)));
      expect(tester.getRect(shown).right, lessThanOrEqualTo(dropdown.right));
      expect(dropdown.width, greaterThanOrEqualTo(240),
          reason: 'списку «Карточка» осталось место');
      // Все элементы строки — внутри шапки, одной строкой.
      final row = tester.renderObject<RenderFlex>(find.byKey(kWideHeaderKey));
      var child = row.firstChild;
      while (child != null) {
        final r = child.localToGlobal(Offset.zero) & child.size;
        expect(r.left >= header.left - 0.01 && r.right <= header.right + 0.01,
            isTrue,
            reason: 'элемент шапки $r вне строки $header');
        child = row.childAfter(child);
      }
      // На 1280 подписи кнопок не помещаются рядом со списком — кнопки с
      // подсказками; действия те же.
      for (final t in ['Новый расчёт', 'Сохранить', 'Загрузить фото']) {
        expect(find.byTooltip(t), findsOneWidget, reason: t);
      }
      expect(tester.takeException(), isNull);
      await finish(tester);
    });

    testWidgets('шапка на 1920: кнопки с подписями', (tester) async {
      await pumpApp(tester, const Size(1920, 1000));
      for (final t in ['Новый расчёт', 'Сохранить', 'Загрузить фото']) {
        expect(
            find.descendant(
                of: find.byKey(kWideHeaderKey), matching: find.text(t)),
            findsOneWidget,
            reason: t);
      }
      await finish(tester);
    });
  });

  testWidgets('тёмная тема: текст широкого вида читается на тёмном фоне '
      '(нет жёстких тёмных цветов)', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpApp(tester, const Size(1920, 1000));
    await mockupConditions(tester);
    final scheme = Theme.of(tester.element(find.byKey(kWideHeaderKey)))
        .colorScheme;
    expect(scheme.brightness, Brightness.dark);
    double lum(Color c) {
      double ch(double v) => v <= 0.03928
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
    }

    double contrast(Color a, Color b) {
      final la = lum(a), lb = lum(b);
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    // Текст на собственной заливке (кнопки, сегменты) — со своей парой
    // цветов темы (onPrimary на primary и т.п.); проверяем текст на
    // поверхностях экрана.
    final onFill = find
        .descendant(
            of: find.byWidgetPredicate(
                (w) => w is ButtonStyleButton || w is IconButton),
            matching: find.byType(RichText))
        .evaluate()
        .map((e) => e.renderObject)
        .toSet();
    var checked = 0;
    for (final root in [
      find.byKey(kWideHeaderKey),
      ...kWideColumnKeys.map(find.byKey),
    ]) {
      for (final e in find
          .descendant(of: root, matching: find.byType(RichText))
          .evaluate()) {
        final p = e.renderObject! as RenderParagraph;
        if (onFill.contains(p)) continue;
        final color = p.text.style?.color;
        if (color == null || color.a == 0) continue;
        // Подложка — самая светлая поверхность тёмной темы.
        expect(contrast(color, scheme.surfaceContainerHighest),
            greaterThanOrEqualTo(3.0),
            reason: '«${p.text.toPlainText()}» — тёмный текст на тёмном '
                'фоне ($color)');
        checked++;
      }
    }
    expect(checked, greaterThan(50));
    await finish(tester);
  });

  testWidgets('широкий вид не держит файлы к концу теста (Windows-хост)',
      (tester) async {
    await pumpApp(tester, const Size(1920, 1000));
    await pumpReal(tester, 2);
    await finish(tester);
    // Папка данных удаляется в tearDown — открытый файл её бы не отпустил.
    expect(docs.existsSync(), isTrue);
  });
}
