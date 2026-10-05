// #212: «Изменить карточку» — название и комментарий в одном диалоге.
//
// Общая функция editCard (card_actions.dart) вызывается с «Расчёта»
// (значок в разделе «Карточка») и из панели широкой «Базы» (кнопка
// «Изменить»). Проверяется:
// - только комментарий → сохранён, имя прежнее, updatedAt новее, поиск
//   «Базы» находит карточку по новому комментарию (телефон 320 и 1920);
// - стереть комментарий → в рабочем файле ключа comment нет, в «Базе»
//   строки комментария нет;
// - имя и комментарий сразу → оба сохранены, выбор на «Расчёте» держится,
//   «(изменена)» не появляется;
// - «Сохранить» без изменений → файл не переписан, updatedAt прежний;
// - пустое имя и дубль отклоняются тем же текстом, что раньше;
// - остальные поля карточки побайтно прежние.
//
// Хранилище — во временной папке данных (DataDirHarness); запись в файл
// считается обёрткой над настоящим атомарным писателем. Файловый
// ввод-вывод — в setUp или через tester.runAsync, в конце drainIo.
import 'dart:convert';

import 'package:filter_calculator/data/atomic_write.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final created = DateTime(2026, 9, 1, 10, 0);
  final older = DateTime(2026, 9, 15, 12, 0);

  late DataDirHarness h;
  late CatalogStore<ProductCard> store;
  late SizePhotoStore photos;
  var writes = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    h = DataDirHarness('card_edit212_');
    photos = h.photos();
    writes = 0;
    store = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"sizes":[]}',
      workingFileLoader: () async => h.file('cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'sizes',
      needsWorkingResave: (j) => j['id'] == null,
      writer: (f, contents) {
        writes++;
        return writeTextFileAtomic(f, contents);
      },
    );
    await store.load();
    await store.add(testCard('ФВ-450',
        id: 'fv450',
        createdAt: created,
        updatedAt: older,
        photos: const ['ph_1.jpg']).copyWith(comment: 'Завод «Север»'));
    await store.add(testCard('ФК-1100',
        id: 'fk1100', createdAt: created, updatedAt: older));
  });

  tearDown(() => h.dispose());

  /// toJson карточки без полей, которые правит диалог.
  String rest(ProductCard c) => jsonEncode(c.toJson()
    ..remove('name')
    ..remove('comment')
    ..remove('updatedAt'));

  /// Запись карточки в рабочем файле (по id).
  Map<String, dynamic> inFile(String id) {
    final doc = jsonDecode(h.file('cards.json').readAsStringSync())
        as Map<String, dynamic>;
    return (doc['items'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .firstWhere((e) => e['id'] == id);
  }

  Future<void> pumpMode(WidgetTester tester, String cardName,
      {Size size = const Size(900, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final card = store.find(cardName)!;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first,
          bus: ParamBus(),
          cards: store,
          sizePhotos: photos,
          initialCardName: cardName,
          initialValues: {...card.values, 'dpAllowed': card.dpAllowed},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final header = find.text('Карточка').first;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
  }

  Future<void> pumpBase(WidgetTester tester,
      {required bool wide, required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: BaseScreen(
            cards: store, photos: photos, onOpen: (_) {}, wide: wide),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder dialogField(String label) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(TextField, label));

  /// Открыть диалог с «Расчёта», ввести значения, «Сохранить» и дождаться
  /// записи. [name]/[comment] null — поле не трогать.
  Future<void> editFromCalc(WidgetTester tester,
      {String? name, String? comment}) async {
    await tester.tap(find.byTooltip('Изменить название и комментарий'));
    await tester.pumpAndSettle();
    expect(find.text('Изменить карточку'), findsOneWidget);
    if (name != null) await tester.enterText(dialogField('Название'), name);
    if (comment != null) {
      await tester.enterText(
          dialogField('Комментарий (необязательно)'), comment);
    }
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Сохранить')));
    await tester.pumpAndSettle();
    await pumpUntil(tester, () => !store.isSaving);
    await pumpReal(tester, 2);
    await tester.pumpAndSettle();
  }

  /// Выбранная карточка на «Расчёте»: что показывает список «Карточка».
  Finder selectedInCalc(String name) => find.descendant(
      of: find.byWidgetPredicate((w) => w is DropdownButton<String>),
      matching: find.text(name));

  Future<void> search(WidgetTester tester, String q) async {
    await tester.enterText(
        find.widgetWithText(TextField, 'Поиск по имени или комментарию'), q);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'диалог заполнен текущими значениями; оформление как при '
      'сохранении', (tester) async {
    await pumpMode(tester, 'ФВ-450');
    await tester.tap(find.byTooltip('Изменить название и комментарий'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(dialogField('Название')).controller!.text,
        'ФВ-450');
    expect(
        tester
            .widget<TextField>(dialogField('Комментарий (необязательно)'))
            .controller!
            .text,
        'Завод «Север»');
    expect(find.text('Изменить карточку'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(writes, 1 + 2, reason: 'отмена — без записи');
    await drainIo(tester, stores: [store]);
  });

  for (final (layout, size, wide) in [
    ('телефон 320', const Size(320, 568), false),
    ('широкая 1920', const Size(1920, 1080), true),
  ]) {
    testWidgets(
        'только комментарий → сохранён, имя прежнее, updatedAt '
        'новее, поиск «Базы» находит ($layout)', (tester) async {
      final before = store.find('ФВ-450')!;
      if (wide) {
        // Широкая «База»: кнопка «Изменить» в панели карточки.
        await pumpBase(tester, wide: true, size: size);
        await tester.tap(find.text('ФВ-450'));
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Изменить'));
        await tester.pumpAndSettle();
        await tester.enterText(dialogField('Комментарий (необязательно)'),
            '  Объект «Южный» цех 3  ');
        await tester.tap(find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Сохранить')));
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => !store.isSaving);
        await pumpReal(tester, 2);
        await tester.pumpAndSettle();
      } else {
        await pumpMode(tester, 'ФВ-450', size: const Size(320, 2400));
        await editFromCalc(tester, comment: '  Объект «Южный» цех 3  ');
        expect(selectedInCalc('ФВ-450'), findsOneWidget,
            reason: 'выбор на «Расчёте» сбросился');
        expect(find.textContaining('(изменена)'), findsNothing);
        await pumpBase(tester, wide: false, size: size);
      }

      final after = store.find('ФВ-450')!;
      expect(after.comment, 'Объект «Южный» цех 3', reason: 'trim');
      expect(after.name, 'ФВ-450');
      expect(after.updatedAt.isAfter(older), isTrue);
      expect(after.id, before.id);
      expect(after.createdAt, before.createdAt);
      expect(rest(after), rest(before),
          reason: 'значения, снимки, фото не должны меняться');
      expect(inFile('fv450')['comment'], 'Объект «Южный» цех 3');

      await search(tester, 'южный');
      expect(find.text('ФВ-450'), findsWidgets,
          reason: 'поиск по новому комментарию не нашёл карточку');
      expect(find.text('ФК-1100'), findsNothing);
      if (wide) {
        expect(find.text('Объект «Южный» цех 3'), findsWidgets,
            reason: 'колонка/панель показывают новый комментарий');
      }
      expect(tester.takeException(), isNull);
      await drainIo(tester, stores: [store]);
    });
  }

  testWidgets(
      'стереть комментарий → в файле comment нет, в «Базе» строки '
      'комментария нет', (tester) async {
    final before = store.find('ФВ-450')!;
    await pumpMode(tester, 'ФВ-450');
    await editFromCalc(tester, comment: '   ');

    final after = store.find('ФВ-450')!;
    expect(after.comment, isNull);
    expect(inFile('fv450')['comment'], isNull,
        reason: 'комментарий не стёрт в рабочем файле');
    expect(after.updatedAt.isAfter(older), isTrue);
    expect(rest(after), rest(before));

    await pumpBase(tester, wide: false, size: const Size(900, 1600));
    expect(find.textContaining('Завод «Север»'), findsNothing);
    await drainIo(tester, stores: [store]);
  });

  testWidgets(
      'имя и комментарий сразу → оба сохранены, выбор на «Расчёте» '
      'держится', (tester) async {
    final before = store.find('ФВ-450')!;
    await pumpMode(tester, 'ФВ-450');
    await editFromCalc(tester, name: '  ФВ-450М ', comment: 'Объект «Запад»');

    expect(store.find('ФВ-450'), isNull);
    final after = store.find('ФВ-450М')!;
    expect(after.comment, 'Объект «Запад»');
    expect(after.id, before.id);
    expect(after.updatedAt.isAfter(older), isTrue);
    expect(rest(after), rest(before));
    expect(selectedInCalc('ФВ-450М'), findsOneWidget,
        reason: 'выбор на «Расчёте» не перешёл за карточкой');
    expect(find.textContaining('(изменена)'), findsNothing);
    await drainIo(tester, stores: [store]);
  });

  testWidgets(
      '«Сохранить» без изменений → файл не переписан, updatedAt '
      'прежний', (tester) async {
    final content = h.file('cards.json').readAsStringSync();
    final writesBefore = writes;
    await pumpMode(tester, 'ФВ-450');
    await editFromCalc(tester);

    expect(store.find('ФВ-450')!.updatedAt, older);
    expect(writes, writesBefore, reason: 'файл переписан без изменений');
    expect(h.file('cards.json').readAsStringSync(), content);
    await drainIo(tester, stores: [store]);
  });

  testWidgets('пустое имя и дубль отклоняются, как раньше', (tester) async {
    final writesBefore = writes;
    await pumpMode(tester, 'ФВ-450');

    await editFromCalc(tester, name: '   ', comment: 'новый');
    expect(find.text('Пустое название'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    await editFromCalc(tester, name: 'фк-1100', comment: 'новый');
    expect(find.text('Карточка с таким именем уже есть'), findsOneWidget);

    expect(writes, writesBefore);
    expect(store.find('ФВ-450')!.comment, 'Завод «Север»');
    expect(store.find('ФВ-450')!.updatedAt, older);
    await drainIo(tester, stores: [store]);
  });

  test('copyWith: comment null — прежний; clearComment — стёрт', () {
    final c = testCard('ФВ-450').copyWith(comment: 'x');
    expect(c.copyWith(name: 'y').comment, 'x');
    expect(c.copyWith(comment: null).comment, 'x');
    expect(c.copyWith(clearComment: true).comment, isNull);
    expect(c.copyWith(clearComment: true).toJson()['comment'], isNull);
  });
}
