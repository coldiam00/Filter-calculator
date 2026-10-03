// #201: импорт базы на непустое устройство (решения координатора
// 04.10.2026; правило «главная база — на компьютере», #174).
//
// A. «Применить ко всем оставшимся: оставлять более новую» в диалоге
//    конфликта: остальные конфликты — без вопросов, по датам; равные даты —
//    своя; «Добавить копией» автоматически не выбирается; итог с числами.
// B. «Есть на устройстве, нет в файле»: ключ scope в manifest.json; только
//    для файла всей базы — строка в итоге импорта и «Посмотреть» → список,
//    все галочки сняты; «Удалить отмеченные» → подтверждение → копия
//    cards.json (#193) → удаление, снимки удалённых — в копию; отказ
//    копии — ничего не удалено. Сравнение по id.
//
// Дефектные (красные на main: галочки, scope и строки нет вовсе) — все,
// кроме помеченных «охранный». Пробы «снял защиту → покраснел» — в
// описании PR.
//
// Производственный путь: тапы по настоящим экранам «База» и расчёта,
// выбор/сохранение файла — подменённый FilePicker. Пути сравниваются по
// именам и содержимому, не строками целиком; ввод-вывод экрана доводится
// до конца (drainIo) — тест зелёный и на Windows-хосте.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/data_backups.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_harness.dart';

void main() {
  late DataDirHarness h;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    h = DataDirHarness('import201_');
  });
  tearDown(() {
    FilePicker.platform = CancelPicker();
    h.dispose();
  });

  final older = DateTime(2026, 9, 20, 8, 15);
  final newer = DateTime(2026, 10, 2, 14, 30);
  const applyAll = 'Применить ко всем оставшимся: оставлять более новую';

  /// Файл .fcards «с компьютера».
  List<int> fileOf(List<ProductCard> cards,
          {ExchangeScope? scope, String? device = 'ПК'}) =>
      buildExchangeArchive([for (final c in cards) c.toJson()], const [],
          source: ExchangeSource(
              device: device, exportedAt: DateTime(2026, 10, 3, 9, 15)),
          scope: scope);

  Map<String, dynamic> manifestOf(List<int> bytes) {
    final a = ZipDecoder().decodeBytes(bytes);
    return jsonDecode(
            utf8.decode(a.findFile('manifest.json')!.content as List<int>))
        as Map<String, dynamic>;
  }

  Future<CatalogStore<ProductCard>> seed(
      WidgetTester tester, List<ProductCard> cards) async {
    final s = h.cards();
    await tester.runAsync(() async {
      await s.load();
      for (final c in cards) {
        await s.add(c);
      }
    });
    return s;
  }

  Future<void> pumpBase(WidgetTester tester, CatalogStore<ProductCard> s,
      {SizePhotoStore? photos, DataBackups? backups}) async {
    tallViewport(tester);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: BaseScreen(
                cards: s,
                photos: photos ?? h.photos(),
                backups: backups,
                onOpen: (_) {}))));
    await tester.pumpAndSettle();
  }

  /// Меню обмена → «Импорт из файла…» → «Импортировать».
  Future<void> startImport(WidgetTester tester, List<int> bytes) async {
    FilePicker.platform = BytesPicker(bytes, name: 'база.fcards');
    await tester.tap(find.byTooltip('Обмен карточками файлом'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Импорт из файла…'));
    await pumpUntil(
        tester, () => find.text('Импортировать').evaluate().isNotEmpty);
    await tester.tap(find.text('Импортировать'));
  }

  Future<void> waitImportResult(WidgetTester tester) async {
    await pumpUntil(
        tester,
        () =>
            find.textContaining('Импорт: ').evaluate().isNotEmpty ||
            find.textContaining('не выполнен').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
  }

  Future<void> waitConflict(WidgetTester tester, String name) async {
    await pumpUntil(tester,
        () => find.text('«$name»: разные версии').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('«$name»: разные версии'), findsOneWidget);
  }

  group('A. «Применить ко всем»: слияние', () {
    Future<CatalogStore<ProductCard>> storeWith(List<ProductCard> c) async {
      final s = h.cards();
      await s.load();
      for (final x in c) {
        await s.add(x);
      }
      return s;
    }

    Future<CardImportReport> merge(
            CatalogStore<ProductCard> s, List<ProductCard> incoming) =>
        mergeCardExchange(
          store: s,
          photosDir: h.photosDir..createSync(recursive: true),
          bundle: CardExchangeBundle(incoming, {}, []),
          resolveConflict: (_, __) =>
              throw StateError('спрашивать не о чем: применено ко всем'),
          applyNewerToAll: () => true,
        );

    test(
        'без вопросов, по датам: в файле новее → заменить, своя новее и '
        'равные даты → своя; копий нет; итог с числами', () async {
      final s = await storeWith([
        testCard('К1', id: 'c1', updatedAt: older),
        testCard('К2', id: 'c2', updatedAt: newer),
        testCard('К3', id: 'c3', updatedAt: older),
      ]);
      final r = await merge(s, [
        testCard('К1', id: 'c1', height: 700, updatedAt: newer),
        testCard('К2', id: 'c2', height: 700, updatedAt: older),
        testCard('К3', id: 'c3', height: 700, updatedAt: older),
      ]);
      expect(s.find('К1')!.values['height'], 700, reason: 'в файле новее');
      expect(s.find('К2')!.values['height'], 600, reason: 'своя новее');
      expect(s.find('К3')!.values['height'], 600, reason: 'даты равны');
      expect(s.items, hasLength(3), reason: 'копией не добавлено ничего');
      expect(r.copies, 0);
      expect((r.replaced, r.autoReplaced), (1, 1));
      expect((r.keptOwn, r.autoKeptOwn), (2, 2));
      expect(
          r.summary(), 'заменено 1 (новее в файле), оставлено 2 (своя новее)');
    });

    test('итог без «применить ко всем» прежний (охранный)', () {
      final r = CardImportReport()
        ..replaced = 1
        ..keptOwn = 2;
      expect(r.summary(), 'заменено 1, оставлено своё 2');
    });
  });

  group('A. «Применить ко всем»: диалог на экране «База»', () {
    /// К1: в файле новее; К2: своя новее; К3: даты равны. Все три —
    /// конфликты (высота в файле другая).
    Future<CatalogStore<ProductCard>> seedThree(WidgetTester tester) =>
        seed(tester, [
          testCard('К1', id: 'c1', updatedAt: older),
          testCard('К2', id: 'c2', updatedAt: newer),
          testCard('К3', id: 'c3', updatedAt: older),
        ]);
    List<int> threeConflicts() => fileOf([
          testCard('К1', id: 'c1', height: 700, updatedAt: newer),
          testCard('К2', id: 'c2', height: 700, updatedAt: older),
          testCard('К3', id: 'c3', height: 700, updatedAt: older),
        ]);

    testWidgets(
        'галочка → оставшиеся конфликты без диалогов, по датам; '
        'итог «заменено N (новее в файле), оставлено M (своя новее)»',
        (tester) async {
      final s = await seedThree(tester);
      await pumpBase(tester, s);
      await startImport(tester, threeConflicts());
      await waitConflict(tester, 'К1');
      expect(find.text(applyAll), findsOneWidget);
      await tester.tap(find.text(applyAll));
      await tester.pump();
      await tester.tap(find.text('Заменить'));
      await waitImportResult(tester);

      expect(find.textContaining('разные версии'), findsNothing,
          reason: 'больше не спрашивали');
      expect(
          find.text('Импорт: заменено 1 (новее в файле), '
              'оставлено 2 (своя новее)'),
          findsOneWidget);
      expect(s.find('К1')!.values['height'], 700);
      expect(s.find('К2')!.values['height'], 600);
      expect(s.find('К3')!.values['height'], 600, reason: 'даты равны — своя');
      expect(s.items, hasLength(3));
      expect(h.backupNames(), hasLength(1), reason: 'копия до импорта');
      await drainIo(tester, stores: [s]);
    });

    testWidgets(
        'галочка и «Добавить копией» — копия только у этого '
        'конфликта; остальные копией не добавляются', (tester) async {
      final s = await seedThree(tester);
      await pumpBase(tester, s);
      await startImport(tester, threeConflicts());
      await waitConflict(tester, 'К1');
      await tester.tap(find.text(applyAll));
      await tester.pump();
      await tester.tap(find.text('Добавить копией'));
      await waitImportResult(tester);

      expect(find.textContaining('разные версии'), findsNothing);
      expect(find.text('Импорт: копий 1, оставлено 2 (своя новее)'),
          findsOneWidget);
      expect(s.items.map((c) => c.name),
          unorderedEquals(['К1', 'К2', 'К3', 'К1 (2)']));
      expect(s.find('К1')!.values['height'], 600);
      await drainIo(tester, stores: [s]);
    });

    testWidgets('без галочки — диалог на каждый конфликт (охранный)',
        (tester) async {
      final s = await seedThree(tester);
      await pumpBase(tester, s);
      await startImport(tester, threeConflicts());
      await waitConflict(tester, 'К1');
      await tester.tap(find.text('Заменить'));
      await waitConflict(tester, 'К2');
      await tester.tap(find.text('Оставить свою'));
      await waitConflict(tester, 'К3');
      await tester.tap(find.text('Оставить свою'));
      await waitImportResult(tester);
      expect(find.text('Импорт: заменено 1, оставлено своё 2'), findsOneWidget);
      await drainIo(tester, stores: [s]);
    });
  });

  group('B. scope в manifest.json', () {
    test(
        'ключ необязательный, версия обмена прежняя; незнакомое значение и '
        'старый файл — scope нет', () {
      final m = manifestOf(fileOf([testCard('A')], scope: ExchangeScope.base));
      expect(m['scope'], 'base');
      expect(m['exchangeVersion'], 1);
      expect(kExchangeFormatVersion, 1);
      expect(
          manifestOf(
              fileOf([testCard('A')], scope: ExchangeScope.card))['scope'],
          'card');
      expect(manifestOf(fileOf([testCard('A')])).containsKey('scope'), isFalse);

      expect(
          parseExchangeArchive(Uint8List.fromList(
                  fileOf([testCard('A')], scope: ExchangeScope.base)))
              .scope,
          ExchangeScope.base);
      expect(
          parseExchangeArchive(Uint8List.fromList(
                  fileOf([testCard('A')], scope: ExchangeScope.card)))
              .scope,
          ExchangeScope.card);
      expect(
          parseExchangeArchive(Uint8List.fromList(fileOf([testCard('A')])))
              .scope,
          isNull);
      final odd = Archive()
        ..addFile(ArchiveFile.string('manifest.json',
            '{"exchangeVersion":1,"cardCount":1,"scope":"всё"}'))
        ..addFile(ArchiveFile.string(
            'cards.json',
            jsonEncode({
              'items': [testCard('A').toJson()]
            })));
      expect(
          parseExchangeArchive(Uint8List.fromList(ZipEncoder().encode(odd)!))
              .scope,
          isNull);
    });

    group('экспорт пишет scope', () {
      final windows = TargetPlatformVariant.only(TargetPlatform.windows);
      late Directory out;
      late _SaveAsPicker picker;
      setUp(() {
        out = Directory('${h.dir.path}/out')..createSync();
        picker = _SaveAsPicker((name) => '${out.path}/$name');
        FilePicker.platform = picker;
      });

      testWidgets('«База» → экспорт базы: scope "base"', (tester) async {
        final s = await seed(tester, [testCard('ФВ-450')]);
        await pumpBase(tester, s);
        await tester.tap(find.byTooltip('Обмен карточками файлом'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Экспорт базы (файл .fcards)'));
        await pumpUntil(tester, () => picker.answers.isNotEmpty);
        await pumpReal(tester, 4);
        final m = manifestOf(File(picker.answers.single!).readAsBytesSync());
        expect(m['scope'], 'base');
        expect(m['exchangeVersion'], 1);
        await drainIo(tester, stores: [s]);
      }, variant: windows);

      testWidgets('карточка с экрана расчёта: scope "card"', (tester) async {
        final s = await seed(tester, [testCard('ФВ-450')]);
        tallViewport(tester);
        final c = s.find('ФВ-450')!;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: ModeScreen(
              mode: kModes.first,
              bus: ParamBus(),
              cards: s,
              sizePhotos: h.photos(),
              initialCardName: 'ФВ-450',
              initialValues: {...c.values, 'dpAllowed': c.dpAllowed},
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Карточка').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Сохранить карточку (файл .fcards)'));
        await pumpUntil(tester, () => picker.answers.isNotEmpty);
        await pumpReal(tester, 4);
        final m = manifestOf(File(picker.answers.single!).readAsBytesSync());
        expect(m['scope'], 'card');
        await drainIo(tester, stores: [s]);
      }, variant: windows);
    });
  });

  group('B. «Есть на устройстве, нет в файле»', () {
    test('сравнение по id, не по имени; копии из файла не считаются', () {
      final device = [
        testCard('ФВ-450', id: 'c1'),
        testCard('Тёзка', id: 'c2'), // в файле то же имя, другой id
        testCard('Переименована здесь', id: 'c3'), // в файле c3 под др. именем
      ];
      final bundle = CardExchangeBundle([
        testCard('ФВ-450', id: 'c1'),
        testCard('Тёзка', id: 'f2'),
        testCard('Имя на ПК', id: 'c3'),
      ], {}, [], scope: ExchangeScope.base);
      final copy = testCard('Копия из файла', id: 'new');
      expect(
          cardsNotInFile(
                  items: [...device, copy],
                  existedBefore: {'c1', 'c2', 'c3'},
                  bundle: bundle)
              .map((c) => c.id),
          ['c2']);
    });

    /// Устройство: c1 (в файле такая же), «Лишняя» x1 и «Старая» x2 — со
    /// снимками. Файл с ПК: c1 и новая n1.
    const photoX1 = 'ph_1727000000005_55555_eeeeee.jpg';
    const photoX2 = 'ph_1727000000006_66666_ffffff.jpg';
    Future<CatalogStore<ProductCard>> seedDevice(WidgetTester tester) async {
      final s = h.cards();
      h.photos();
      await tester.runAsync(() async {
        File('${h.photosDir.path}/$photoX1').writeAsBytesSync(jpegBytes(5));
        File('${h.photosDir.path}/$photoX2').writeAsBytesSync(jpegBytes(6));
        await s.load();
        await s.add(testCard('ФВ-450', id: 'c1'));
        await s.add(testCard('Лишняя',
            id: 'x1',
            photos: const [photoX1],
            createdAt: DateTime(2026, 8, 1, 9, 0),
            updatedAt: older));
        await s.add(
            testCard('Старая', id: 'x2', height: 900, photos: const [photoX2]));
      });
      return s;
    }

    List<ProductCard> pcCards() =>
        [testCard('ФВ-450', id: 'c1'), testCard('Новая с ПК', id: 'n1')];

    testWidgets('старый файл без scope — строки нет', (tester) async {
      final s = await seedDevice(tester);
      await pumpBase(tester, s);
      await startImport(tester, fileOf(pcCards()));
      await waitImportResult(tester);
      expect(find.text('Импорт: добавлено 1, без изменений 1'), findsOneWidget);
      expect(find.textContaining('На этом устройстве есть'), findsNothing,
          reason: 'старый файл: что выгружено — неизвестно');
      expect(find.text('Посмотреть'), findsNothing);
      await drainIo(tester, stores: [s]);
    });

    testWidgets('файл одной карточки — строки нет', (tester) async {
      final s = await seedDevice(tester);
      await pumpBase(tester, s);
      await startImport(tester,
          fileOf([testCard('Ещё одна', id: 'n2')], scope: ExchangeScope.card));
      await waitImportResult(tester);
      expect(s.items.map((c) => c.id), contains('n2'));
      expect(find.text('Импорт: добавлено 1'), findsOneWidget);
      expect(find.textContaining('На этом устройстве есть'), findsNothing,
          reason: 'файл одной карточки');
      expect(find.text('Посмотреть'), findsNothing);
      await drainIo(tester, stores: [s]);
    });

    testWidgets(
        'файл базы → строка с верным N и устройством; «Посмотреть» → '
        'список, галочки сняты; «Оставить все» — ничего не удалено',
        (tester) async {
      final s = await seedDevice(tester);
      await pumpBase(tester, s);
      await startImport(tester, fileOf(pcCards(), scope: ExchangeScope.base));
      await waitImportResult(tester);
      expect(
          find.text('Импорт: добавлено 1, без изменений 1\n'
              'На этом устройстве есть 2 карточки, которых нет в файле '
              'с „ПК“'),
          findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing, reason: 'не модально');
      final cardsBefore = h.file('cards.json').readAsBytesSync();

      await tester.tap(find.text('Посмотреть'));
      await tester.pumpAndSettle();
      expect(find.text('Нет в файле'), findsOneWidget);
      final tiles = tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .toList();
      expect(tiles, hasLength(2));
      expect(tiles.map((t) => t.value), everyElement(isFalse),
          reason: 'все галочки по умолчанию сняты');
      expect(tiles.map((t) => (t.title as Text).data),
          unorderedEquals(['Лишняя', 'Старая']));
      expect(
          find.text('Цилиндр · создана 01.08.2026 09:00 · '
              'изменена 20.09.2026 08:15'),
          findsOneWidget,
          reason: 'имя, форма, создана, изменена');
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Удалить отмеченные'))
              .onPressed,
          isNull,
          reason: 'ничего не отмечено — удалять нечего');

      await tester.tap(find.text('Оставить все'));
      await tester.pumpAndSettle();
      await pumpReal(tester, 2);
      expect(find.text('Нет в файле'), findsNothing);
      expect(
          s.items.map((c) => c.id), unorderedEquals(['c1', 'x1', 'x2', 'n1']));
      expect(h.file('cards.json').readAsBytesSync(), cardsBefore);
      expect(h.backupNames(), hasLength(1), reason: 'только копия импорта');
      expect(File('${h.photosDir.path}/$photoX1').existsSync(), isTrue);
      await drainIo(tester, stores: [s]);
    });

    testWidgets(
        '«Удалить отмеченные» → подтверждение с числом → копия '
        'cards.json, карточка удалена, её снимок в копии, остальные не '
        'тронуты', (tester) async {
      final s = await seedDevice(tester);
      await pumpBase(tester, s);
      await startImport(tester, fileOf(pcCards(), scope: ExchangeScope.base));
      await waitImportResult(tester);
      final cardsBefore = h.file('cards.json').readAsBytesSync();

      await tester.tap(find.text('Посмотреть'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Лишняя'));
      await tester.pump();
      await tester.tap(find.text('Удалить отмеченные'));
      await tester.pumpAndSettle();
      expect(find.text('Удалить 1 карточку?'), findsOneWidget);
      expect(h.backupNames(), hasLength(1),
          reason: 'до подтверждения — ничего');
      await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
      await pumpUntil(
          tester, () => find.textContaining('Удалено: ').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(
          find.text('Удалено: 1 карточку. Резервная копия — в «Настройках».'),
          findsOneWidget);

      expect(s.items.map((c) => c.id), unorderedEquals(['c1', 'x2', 'n1']),
          reason: 'удалена только отмеченная');
      expect(find.text('Лишняя'), findsNothing);
      expect(find.text('Старая'), findsOneWidget);

      final del = h.backupNames().where((n) => n.contains('удаление')).toList();
      expect(del, hasLength(1), reason: 'копия перед удалением');
      final backupDir = Directory('${h.backupsDir.path}/${del.single}');
      expect(
          File('${backupDir.path}/cards.json').readAsBytesSync(), cardsBefore,
          reason: 'в копии — база до удаления байт-в-байт');
      final meta = jsonDecode(
              File('${backupDir.path}/$kBackupMetaFile').readAsStringSync())
          as Map<String, dynamic>;
      expect(meta['label'], contains('нет в файле с „ПК“'));
      expect(
          File('${backupDir.path}/$kBackupPhotosDir/$photoX1')
              .readAsBytesSync(),
          jpegBytes(5),
          reason: 'снимок удалённой карточки — в копию');
      expect(File('${h.photosDir.path}/$photoX1').existsSync(), isFalse);
      expect(File('${h.photosDir.path}/$photoX2').existsSync(), isTrue,
          reason: 'снимки остальных не тронуты');
      await drainIo(tester, stores: [s]);
    });

    testWidgets('«Отмена» в подтверждении — ничего не удалено (охранный)',
        (tester) async {
      final s = await seedDevice(tester);
      await pumpBase(tester, s);
      await startImport(tester, fileOf(pcCards(), scope: ExchangeScope.base));
      await waitImportResult(tester);
      await tester.tap(find.text('Посмотреть'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Лишняя'));
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Старая'));
      await tester.pump();
      await tester.tap(find.text('Удалить отмеченные'));
      await tester.pumpAndSettle();
      expect(find.text('Удалить 2 карточки?'), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(find.text('Нет в файле'), findsOneWidget, reason: 'список открыт');
      await pumpReal(tester, 2);
      expect(s.items, hasLength(4));
      expect(h.backupNames(), hasLength(1));
      await drainIo(tester, stores: [s]);
    });

    testWidgets('отказ копии → ничего не удалено, сообщение', (tester) async {
      final s = await seedDevice(tester);
      var failCopy = false;
      final backups = DataBackups(
          dataDir: () async => h.dir,
          copyFile: (src, target) {
            if (failCopy) {
              throw FileSystemException('Нет места на устройстве', target);
            }
            src.copySync(target);
          });
      await pumpBase(tester, s, backups: backups);
      await startImport(tester, fileOf(pcCards(), scope: ExchangeScope.base));
      await waitImportResult(tester);
      final cardsBefore = h.file('cards.json').readAsBytesSync();

      failCopy = true;
      await tester.tap(find.text('Посмотреть'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Лишняя'));
      await tester.pump();
      await tester.tap(find.text('Удалить отмеченные'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
      await pumpUntil(tester,
          () => find.textContaining('не выполнено').evaluate().isNotEmpty);
      await tester.pumpAndSettle();

      expect(find.textContaining('Удаление не выполнено'), findsOneWidget);
      expect(find.textContaining('Нет места на устройстве'), findsOneWidget);
      expect(
          s.items.map((c) => c.id), unorderedEquals(['c1', 'x1', 'x2', 'n1']));
      expect(find.text('Лишняя'), findsOneWidget);
      expect(h.file('cards.json').readAsBytesSync(), cardsBefore);
      expect(
          File('${h.photosDir.path}/$photoX1').readAsBytesSync(), jpegBytes(5));
      expect(h.backupNames().where((n) => n.contains('удаление')), isEmpty,
          reason: 'недоделанная копия убрана');
      await drainIo(tester, stores: [s]);
    });
  });
}

/// Подменный «Сохранить как» (Windows): путь по имени файла.
class _SaveAsPicker extends FilePicker {
  final String? Function(String? fileName) answer;
  final answers = <String?>[];
  _SaveAsPicker(this.answer);

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    final path = answer(fileName);
    answers.add(path);
    return path;
  }
}
