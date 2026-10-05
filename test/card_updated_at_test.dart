// #193, раздел B: дата изменения карточки (`updatedAt`).
//
// Ключ необязательный, formatVersion не поднимается (как dustNorm/#89,
// #164): карточка без ключа читается, её дата изменения = createdAt, и
// после круга через JSON ключа она не приобретает.
//
// Дефектные (красные на main: даты изменения нет, конфликт показывал
// только createdAt и по умолчанию предлагал «Заменить»):
//   - дата ставится при создании, «Обновить из текущих данных»,
//     переименовании, удалении фото (производственный путь — экран расчёта);
//   - импорт сохраняет дату из файла (новая, заменённая, копия);
//   - диалог конфликта: обе даты, более новая помечена и выбрана по
//     умолчанию (кнопка с фокусом — Enter), в обе стороны;
//   - круг «телефон → ПК → телефон» без потерь;
//   - «База» показывает «изменена …».
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_harness.dart';

void main() {
  late DataDirHarness h;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    h = DataDirHarness('updated193_');
  });
  tearDown(() {
    FilePicker.platform = CancelPicker();
    h.dispose();
  });

  ProductCard roundTrip(ProductCard c) => ProductCard.fromJson(
      jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);

  final created = DateTime(2026, 9, 1, 10, 0);
  final older = DateTime(2026, 9, 20, 8, 15);
  final newer = DateTime(2026, 10, 2, 14, 30);

  group('формат', () {
    test('карточка без updatedAt читается, дата изменения = createdAt', () {
      final json = testCard('ФВ-450', createdAt: created).toJson();
      expect(json.containsKey('updatedAt'), isFalse);
      final c = ProductCard.fromJson(json);
      expect(c.storedUpdatedAt, isNull);
      expect(c.updatedAt, created);
    });

    test('после круга ключа не приобретает; formatVersion прежний (охранный)',
        () {
      final c = roundTrip(testCard('ФВ-450', createdAt: created));
      expect(c.toJson().containsKey('updatedAt'), isFalse);
      expect(c.toJson()['formatVersion'], 3);
    });

    test('с ключом — дата выходит точно, в extra не уходит', () {
      final c = roundTrip(
          testCard('ФВ-450', createdAt: created, updatedAt: newer));
      expect(c.updatedAt, newer);
      expect(c.toJson()['updatedAt'], newer.toIso8601String());
      expect(c.extra.containsKey('updatedAt'), isFalse);
      expect(c.toJson()['formatVersion'], 3);
    });

    test('нечитаемое значение — как отсутствие ключа, карточка не теряется',
        () {
      final json = testCard('ФВ-450', createdAt: created).toJson()
        ..['updatedAt'] = 'вчера';
      expect(ProductCard.fromJson(json).updatedAt, created);
    });

    test('copyWith сохраняет дату, если не задана новая', () {
      final c = testCard('ФВ-450', createdAt: created, updatedAt: older);
      expect(c.copyWith(comment: 'x').storedUpdatedAt, older);
      expect(c.copyWith(updatedAt: newer).storedUpdatedAt, newer);
    });
  });

  group('экран расчёта ставит дату', () {
    late CatalogStore<ProductCard> store;
    late SizePhotoStore photos;

    Future<void> seed(WidgetTester tester, ProductCard c) =>
        tester.runAsync(() async {
          await store.load();
          await store.add(c);
        });

    Future<void> pumpMode(WidgetTester tester, {String? cardName}) async {
      tallViewport(tester);
      final card = cardName == null ? null : store.find(cardName);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ModeScreen(
            mode: kModes.first,
            bus: ParamBus(),
            cards: store,
            sizePhotos: photos,
            initialCardName: cardName,
            initialValues: card == null
                ? null
                : {...card.values, 'dpAllowed': card.dpAllowed},
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> expandCard(WidgetTester tester) async {
      await tester.tap(find.text('Карточка').first);
      await tester.pumpAndSettle();
    }

    setUp(() {
      store = h.cards();
      photos = h.photos();
    });

    testWidgets('создание: updatedAt записан и равен createdAt',
        (tester) async {
      await tester.runAsync(store.load);
      await pumpMode(tester);
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Название'), 'ФВ-450');
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Сохранить')));
      await tester.pumpAndSettle();
      final c = store.find('ФВ-450')!;
      expect(c.storedUpdatedAt, isNotNull);
      expect(c.storedUpdatedAt, c.createdAt);
      expect(c.toJson().containsKey('updatedAt'), isTrue);
    });

    testWidgets('переименование: дата изменения обновлена, createdAt прежний',
        (tester) async {
      await seed(tester,
          testCard('ФВ-450', createdAt: created, updatedAt: older));
      await pumpMode(tester, cardName: 'ФВ-450');
      await expandCard(tester);
      await tester.tap(find.byTooltip('Изменить название и комментарий'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'ФВ-450'), 'ФВ-450М');
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Сохранить')));
      await tester.pumpAndSettle();
      final c = store.find('ФВ-450М')!;
      expect(c.updatedAt.isAfter(older), isTrue);
      expect(c.createdAt, created);
    });

    testWidgets('«Обновить из текущих данных»: дата изменения обновлена',
        (tester) async {
      await seed(tester,
          testCard('ФВ-450', createdAt: created, updatedAt: older));
      await pumpMode(tester, cardName: 'ФВ-450');
      await expandCard(tester);
      await tester.tap(find.byTooltip('Обновить из текущих данных'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Записать'));
      await tester.pumpAndSettle();
      final c = store.find('ФВ-450')!;
      expect(c.updatedAt.isAfter(older), isTrue);
      expect(c.createdAt, created);
    });

    testWidgets('удаление фото карточки: дата изменения обновлена',
        (tester) async {
      const photo = 'ph_1727000000000_11111_aaaaaa.jpg';
      File('${h.photosDir.path}/$photo').writeAsBytesSync(jpegBytes(3));
      await seed(
          tester,
          testCard('ФВ-450',
              createdAt: created, updatedAt: older, photos: const [photo]));
      await pumpMode(tester, cardName: 'ФВ-450');
      await expandCard(tester);
      await pumpReal(tester, 2); // миниатюра — FutureBuilder
      await tester.tap(find.byType(Image).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Удалить фото'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      // Запись карточки и удаление файла снимка — до конца, затем снять
      // экран (миниатюры): иначе файл открыт к уборке.
      await pumpUntil(tester,
          () => !File('${h.photosDir.path}/$photo').existsSync());
      await drainIo(tester, stores: [store]);
      expect(File('${h.photosDir.path}/$photo').existsSync(), isFalse);
      final c = store.find('ФВ-450')!;
      expect(c.photos, isEmpty);
      expect(c.updatedAt.isAfter(older), isTrue);
    });
  });

  group('импорт', () {
    Future<CatalogStore<ProductCard>> storeWith(List<ProductCard> cards) async {
      final s = h.cards();
      await s.load();
      for (final c in cards) {
        await s.add(c);
      }
      return s;
    }

    Future<CardImportReport> merge(CatalogStore<ProductCard> s,
            List<ProductCard> incoming,
            {CardConflictChoice Function(ProductCard, ProductCard)?
                choose}) =>
        mergeCardExchange(
          store: s,
          photosDir: h.photosDir..createSync(recursive: true),
          bundle: CardExchangeBundle(incoming, const {}, const []),
          resolveConflict: (a, b) async =>
              (choose ?? defaultConflictChoice)(a, b),
        );

    test('импорт сохраняет дату из файла: новая и заменённая карточки',
        () async {
      final s = await storeWith(
          [testCard('ФВ-450', id: 'c1', createdAt: created, updatedAt: older)]);
      await merge(s, [
        testCard('ФВ-450', id: 'c1', height: 700, updatedAt: newer),
        testCard('ФВ-600', id: 'c2', updatedAt: older),
      ]);
      expect(s.find('ФВ-450')!.storedUpdatedAt, newer);
      expect(s.find('ФВ-600')!.storedUpdatedAt, older);
      // и в файле базы тоже
      final again = h.cards();
      await again.load();
      expect(again.find('ФВ-450')!.updatedAt, newer);
    });

    test('«добавить копией» — копия с датой из файла', () async {
      final s = await storeWith(
          [testCard('ФВ-450', id: 'c1', updatedAt: older)]);
      await merge(s, [testCard('ФВ-450', id: 'c1', height: 700, updatedAt: newer)],
          choose: (_, __) => CardConflictChoice.addCopy);
      expect(s.find('ФВ-450 (2)')!.storedUpdatedAt, newer);
    });

    test('по умолчанию — более новая: в файле новее → «заменить», своя '
        'новее → «оставить свою», без ключа — по createdAt', () {
      final own = testCard('A', id: 'c1', updatedAt: older);
      expect(defaultConflictChoice(own, testCard('A', id: 'c1', updatedAt: newer)),
          CardConflictChoice.replace);
      expect(defaultConflictChoice(
              testCard('A', id: 'c1', updatedAt: newer), own),
          CardConflictChoice.keepOwn);
      expect(defaultConflictChoice(own, own), CardConflictChoice.keepOwn,
          reason: 'даты равны — ничего не менять');
      expect(
          defaultConflictChoice(own, testCard('A', id: 'c1', createdAt: newer)),
          CardConflictChoice.replace,
          reason: 'нет ключа — дата изменения = createdAt');
    });

    test('отличается только дата изменения — не конфликт, «без изменений»',
        () async {
      final s = await storeWith(
          [testCard('ФВ-450', id: 'c1', updatedAt: older)]);
      final r = await merge(s, [testCard('ФВ-450', id: 'c1', updatedAt: newer)],
          choose: (_, __) => throw StateError('спрашивать не о чем'));
      expect(r.skippedIdentical, 1);
    });

    test('круг «телефон → ПК → телефон» без потерь', () async {
      // Телефон: две карточки.
      final phoneDir = DataDirHarness('phone193_');
      addTearDown(phoneDir.dispose);
      final phone = phoneDir.cards();
      await phone.load();
      await phone.add(testCard('ФВ-450', id: 'c1', updatedAt: older));
      await phone.add(testCard('ФВ-600', id: 'c2', updatedAt: older));
      CardExchangeBundle export(CatalogStore<ProductCard> s) =>
          parseExchangeArchive(buildExchangeArchive(
              [for (final c in s.items) c.toJson()], const []));
      Future<void> import(CatalogStore<ProductCard> s, Directory photosDir,
              CardExchangeBundle b) =>
          mergeCardExchange(
              store: s,
              photosDir: photosDir..createSync(recursive: true),
              bundle: b,
              resolveConflict: (a, b) async => defaultConflictChoice(a, b));

      // → ПК (пустая база), там ФВ-450 правится.
      final pc = h.cards();
      await pc.load();
      await import(pc, h.photosDir, export(phone));
      final edited = pc.find('ФВ-450')!.copyWith(
          values: {'height': 750, 'dOut': 400, 'flow': 3000},
          updatedAt: newer);
      await pc.update('ФВ-450', edited);

      // → обратно на телефон: правка ПК новее — принята по умолчанию.
      await import(phone, phoneDir.photosDir, export(pc));
      String dump(CatalogStore<ProductCard> s) => jsonEncode(
          [for (final c in s.items) c.toJson()]..sort((a, b) =>
              (a['id'] as String).compareTo(b['id'] as String)));
      expect(dump(phone), dump(pc), reason: 'телефон = ПК, ничего не потеряно');
      expect(phone.find('ФВ-450')!.values['height'], 750);
      expect(phone.find('ФВ-450')!.updatedAt, newer);
      expect(phone.items, hasLength(2));
    });
  });

  group('диалог конфликта на экране «База»', () {
    Future<CatalogStore<ProductCard>> seed(
        WidgetTester tester, DateTime ownUpdated) async {
      final s = h.cards();
      await tester.runAsync(() async {
        await s.load();
        await s.add(testCard('ФВ-450', id: 'c1', updatedAt: ownUpdated));
      });
      return s;
    }

    Future<void> openConflict(WidgetTester tester, CatalogStore<ProductCard> s,
        DateTime fileUpdated) async {
      FilePicker.platform = BytesPicker(buildExchangeArchive([
        testCard('ФВ-450', id: 'c1', height: 700, updatedAt: fileUpdated)
            .toJson()
      ], const []));
      tallViewport(tester);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: BaseScreen(
                  cards: s, photos: h.photos(), onOpen: (_) {}))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Обмен карточками файлом'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Импорт из файла…'));
      await pumpUntil(
          tester, () => find.text('Импортировать').evaluate().isNotEmpty);
      await tester.tap(find.text('Импортировать'));
      await pumpUntil(
          tester, () => find.text('Заменить').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
    }

    String? filledLabel(WidgetTester tester) {
      final filled = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(FilledButton));
      if (filled.evaluate().length != 1) return null;
      return ((tester.widget<FilledButton>(filled).child) as Text).data;
    }

    testWidgets('в файле новее: обе даты, «новее» у файла, по умолчанию '
        '«Заменить» — Enter заменяет', (tester) async {
      final s = await seed(tester, older);
      await openConflict(tester, s, newer);
      expect(find.textContaining('На этом устройстве: изменена 20.09.2026 08:15'),
          findsOneWidget);
      expect(find.textContaining('В файле: изменена 02.10.2026 14:30 — новее'),
          findsOneWidget);
      expect(find.textContaining('08:15 — новее'), findsNothing);
      expect(filledLabel(tester), 'Заменить');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await pumpUntil(tester, () => s.find('ФВ-450')!.values['height'] == 700);
      expect(s.find('ФВ-450')!.values['height'], 700);
      expect(s.find('ФВ-450')!.updatedAt, newer);
    });

    testWidgets('своя новее: «новее» у своей, по умолчанию «Оставить свою» — '
        'Enter оставляет', (tester) async {
      final s = await seed(tester, newer);
      await openConflict(tester, s, older);
      expect(find.textContaining('На этом устройстве: изменена 02.10.2026 '
          '14:30 — новее'), findsOneWidget);
      expect(find.textContaining('В файле: изменена 20.09.2026 08:15'),
          findsOneWidget);
      expect(filledLabel(tester), 'Оставить свою');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await pumpUntil(tester,
          () => find.textContaining('Импорт: ').evaluate().isNotEmpty);
      expect(find.textContaining('оставлено своё 1'), findsOneWidget);
      expect(s.find('ФВ-450')!.values['height'], 600);
    });
  });

  testWidgets('«База»: строка «изменена …» — дата изменения, без ключа — '
      'createdAt', (tester) async {
    final s = h.cards();
    await tester.runAsync(() async {
      await s.load();
      await s.add(testCard('С датой', createdAt: created, updatedAt: newer));
      await s.add(testCard('Без даты', createdAt: created));
    });
    tallViewport(tester);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: BaseScreen(cards: s, photos: h.photos(), onOpen: (_) {}))));
    await tester.pumpAndSettle();
    expect(find.textContaining('изменена 02.10.2026 14:30'), findsOneWidget);
    expect(find.textContaining('изменена 01.09.2026 10:00'), findsOneWidget);
  });
}
