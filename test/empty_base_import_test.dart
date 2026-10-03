// #198: пустая «База» — «Импорт из файла…» (решение #174 от 03.10.2026:
// главная база на компьютере, телефон получает базу с компьютера).
//
// Производственный путь: тап по кнопке настоящего экрана «База», выбор
// файла — подменённый FilePicker, дальше тот же диалог источника и
// подтверждения (#193), резервная копия, импорт.
//
// Дефектные (красные на main: у пустой базы кнопки нет вовсе):
//   - чистый телефон (рабочего файла нет) → карточки и снимок появились,
//     резервная копия создана;
//   - база опустела после удаления всех карточек → то же, копия хранит
//     прежний cards.json байт-в-байт.
// Охранные:
//   - «Отмена» в подтверждении на пустой базе ничего не меняет;
//   - в непустой базе меню обмена прежнее, отдельной кнопки нет;
//   - на пустой базе экспорта нет; плашка о повреждении (#104) на месте.
// Пробы «снял защиту → покраснел» — в описании PR.
//
// Пути сравниваются по именам и содержимому, не строками целиком: тест
// зелёный и на Windows-хосте. Ввод-вывод экрана доводится до конца
// (drainIo) — иначе открытый файл не даст убрать папку на Windows.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/data_backups.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'backup_harness.dart';

void main() {
  late DataDirHarness h;

  setUp(() => h = DataDirHarness('empty_base198_'));
  tearDown(() {
    FilePicker.platform = CancelPicker();
    h.dispose();
  });

  const photo = 'ph_1727000000002_33333_cccccc.jpg';

  /// Файл .fcards «с компьютера»: две карточки, у первой снимок.
  List<int> baseFromPc() {
    final src = Directory('${h.dir.path}/pc')..createSync();
    final p = File('${src.path}/$photo')..writeAsBytesSync(jpegBytes(3));
    final bytes = buildExchangeArchive([
      testCard('ФВ-450', id: 'pc1', photos: const [photo]).toJson(),
      testCard('ФВ-600', id: 'pc2', height: 800).toJson(),
    ], [
      p.path
    ], source: ExchangeSource(
        device: 'ПК', exportedAt: DateTime(2026, 10, 3, 9, 15)));
    src.deleteSync(recursive: true);
    return bytes;
  }

  Future<void> pumpBase(WidgetTester tester, CatalogStore<ProductCard> store,
      SizePhotoStore photos) async {
    tallViewport(tester);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: BaseScreen(cards: store, photos: photos, onOpen: (_) {}))));
    await tester.pumpAndSettle();
  }

  /// Кнопка «Импорт из файла…» на пустой базе → подтверждение.
  Future<void> tapImportOnEmpty(WidgetTester tester, List<int> bytes) async {
    FilePicker.platform = BytesPicker(bytes, name: 'база.fcards');
    expect(find.text('База пуста'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Импорт из файла…'));
    await pumpUntil(
        tester, () => find.text('Импортировать').evaluate().isNotEmpty);
  }

  /// Подтвердить и дождаться итога импорта.
  Future<void> confirmImport(WidgetTester tester) async {
    await tester.tap(find.text('Импортировать'));
    await pumpUntil(
        tester,
        () =>
            find.textContaining('Импорт: ').evaluate().isNotEmpty ||
            find.textContaining('не выполнен').evaluate().isNotEmpty);
    await pumpReal(tester, 2);
  }

  group('пустая база → «Импорт из файла…»', () {
    testWidgets('чистый телефон: подтверждение с источником → карточки и '
        'снимок появились, резервная копия создана', (tester) async {
      final store = h.cards();
      final photos = h.photos();
      await tester.runAsync(store.load);
      expect(store.items, isEmpty);
      await pumpBase(tester, store, photos);

      await tapImportOnEmpty(tester, baseFromPc());
      // Тот же диалог, что в меню обмена (#193): откуда файл и сколько.
      expect(find.textContaining('Файл с „ПК“, выгружен 03.10.2026 09:15'),
          findsOneWidget);
      expect(find.textContaining('Карточек в файле: 2'), findsOneWidget);
      await confirmImport(tester);

      expect(find.textContaining('Импорт: '), findsOneWidget);
      expect(find.text('База пуста'), findsNothing);
      expect(find.text('ФВ-450'), findsOneWidget, reason: 'карточки в списке');
      expect(find.text('ФВ-600'), findsOneWidget);
      expect(store.items.map((c) => c.id), unorderedEquals(['pc1', 'pc2']));
      expect(File('${h.photosDir.path}/$photo').readAsBytesSync(),
          jpegBytes(3),
          reason: 'снимок из файла лёг в size_photos');

      final names = h.backupNames();
      expect(names, hasLength(1), reason: 'копия перед импортом');
      expect(names.single, endsWith('_база'));
      final meta = jsonDecode(File(
                  '${h.backupsDir.path}/${names.single}/$kBackupMetaFile')
              .readAsStringSync()) as Map;
      expect(meta['label'], contains('файл с „ПК“'));
      // Миниатюры и запись базы — до конца: иначе файл открыт к уборке.
      await drainIo(tester, stores: [store]);
    });

    testWidgets('база опустела после удаления: копия хранит прежний '
        'cards.json байт-в-байт', (tester) async {
      final store = h.cards();
      final photos = h.photos();
      await tester.runAsync(() async {
        await store.load();
        await store.add(testCard('Старая', id: 'old'));
        await store.remove('Старая');
      });
      expect(store.items, isEmpty);
      final before = h.file('cards.json').readAsBytesSync();
      await pumpBase(tester, store, photos);

      await tapImportOnEmpty(tester, baseFromPc());
      await confirmImport(tester);

      expect(store.items, hasLength(2));
      expect(find.text('ФВ-450'), findsOneWidget);
      final names = h.backupNames();
      expect(names, hasLength(1));
      expect(
          File('${h.backupsDir.path}/${names.single}/cards.json')
              .readAsBytesSync(),
          before);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('«Отмена» в подтверждении ничего не меняет', (tester) async {
      final store = h.cards();
      final photos = h.photos();
      await tester.runAsync(store.load);
      final existed = h.file('cards.json').existsSync();
      final before = existed ? h.file('cards.json').readAsBytesSync() : null;
      await pumpBase(tester, store, photos);

      await tapImportOnEmpty(tester, baseFromPc());
      await tester.tap(find.text('Отмена'));
      await pumpReal(tester, 4);

      expect(find.text('Импортировать'), findsNothing, reason: 'диалог закрыт');
      expect(find.text('База пуста'), findsOneWidget);
      expect(store.items, isEmpty);
      expect(h.backupNames(), isEmpty, reason: 'копии нет — импорта нет');
      expect(h.file('cards.json').existsSync(), existed);
      if (before != null) {
        expect(h.file('cards.json').readAsBytesSync(), before);
      }
      expect(h.photosDir.listSync(), isEmpty, reason: 'снимки не легли');
      await drainIo(tester, stores: [store]);
    });
  });

  group('охранные', () {
    testWidgets('непустая база: меню обмена прежнее, отдельной кнопки нет',
        (tester) async {
      final store = h.cards();
      final photos = h.photos();
      await tester.runAsync(() async {
        await store.load();
        await store.add(testCard('ФВ-450', id: 'c1'));
      });
      await pumpBase(tester, store, photos);

      expect(find.byType(TextField), findsOneWidget, reason: 'поиск на месте');
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.text('Импорт из файла…'), findsNothing,
          reason: 'импорт только в меню');
      await tester.tap(find.byTooltip('Обмен карточками файлом'));
      await tester.pumpAndSettle();
      final items = tester
          .widgetList<PopupMenuItem<String>>(
              find.byType(PopupMenuItem<String>))
          .map((i) => (i.value, (i.child as Text).data))
          .toList();
      expect(items, [
        ('export', 'Экспорт базы (файл .fcards)'),
        ('import', 'Импорт из файла…'),
      ]);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('пустая база: экспорта нет', (tester) async {
      final store = h.cards();
      final photos = h.photos();
      await tester.runAsync(store.load);
      await pumpBase(tester, store, photos);

      expect(find.widgetWithText(OutlinedButton, 'Импорт из файла…'),
          findsOneWidget);
      expect(find.byTooltip('Обмен карточками файлом'), findsNothing);
      expect(find.textContaining('Экспорт'), findsNothing);
      await drainIo(tester, stores: [store]);
    });

    testWidgets('повреждённая пустая база: плашка #104 на месте, кнопка '
        'импорта под «База пуста»', (tester) async {
      h.file('cards.json').writeAsStringSync('{не json');
      final store = h.cards();
      final photos = h.photos();
      await tester.runAsync(store.load);
      expect(store.loadError, isNotNull);
      await pumpBase(tester, store, photos);

      expect(find.textContaining('База повреждена и не читается'),
          findsOneWidget);
      expect(find.text('База пуста'), findsOneWidget);
      final button =
          find.widgetWithText(OutlinedButton, 'Импорт из файла…');
      expect(button, findsOneWidget);
      expect(
          tester.getTopLeft(button).dy >
              tester.getBottomLeft(find.text('База пуста')).dy,
          isTrue,
          reason: 'кнопка под «База пуста»');
      await drainIo(tester, stores: [store]);
    });
  });
}
