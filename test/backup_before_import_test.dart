// #193, раздел A: резервная копия перед любым импортом, меняющим данные.
//
// Производственный путь: тап по пунктам меню настоящих экранов («База»,
// справочники материалов и пыли), выбор файла — подменённый FilePicker,
// восстановление — «Настройки» → «Резервные копии» → «Восстановить».
//
// Дефектные (красные на main: копий нет вовсе):
//   - импорт .fcards «заменить» → копия создана, cards.json в ней байт-в-байт
//     прежний, снимок заменённой карточки перенесён в копию, а не брошен;
//   - импорт справочников (Excel «заменить»/«объединить», JSON) → копия;
//   - восстановление возвращает состояние байт-в-байт (и снимок на место),
//     а само сначала делает копию текущего состояния;
//   - отказ записи копии → импорт не выполнен, данные прежние, сообщение;
//   - хранится не больше 10 копий.
// Охранные пробы «снял защиту → покраснел» — в описании PR.
//
// Пути сравниваются по именам и содержимому, не строками целиком: тест
// зелёный и на Windows-хосте (листинг склеивает пути через «\»).
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/data_backups.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/dust_excel.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_excel.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:filter_calculator/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'backup_harness.dart';

void main() {
  late DataDirHarness h;

  setUp(() => h = DataDirHarness('backup193_'));
  tearDown(() {
    FilePicker.platform = CancelPicker();
    h.dispose();
  });

  const oldPhoto = 'ph_1727000000000_11111_aaaaaa.jpg';
  const newPhoto = 'ph_1727000000001_22222_bbbbbb.jpg';

  /// База «до импорта»: карточка c1 со снимком [oldPhoto] и карточка c2.
  Future<(CatalogStore<ProductCard>, SizePhotoStore)> seedBase(
      WidgetTester tester) async {
    final store = h.cards();
    final photos = h.photos();
    await tester.runAsync(() async {
      File('${h.photosDir.path}/$oldPhoto').writeAsBytesSync(jpegBytes(1));
      await store.load();
      await store.add(testCard('ФВ-450', id: 'c1', photos: const [oldPhoto]));
      await store.add(testCard('ФВ-600', id: 'c2', height: 800));
    });
    return (store, photos);
  }

  /// Файл .fcards «с телефона»: c1 изменена (высота 700, другой снимок).
  List<int> incomingFile() {
    final src = Directory('${h.dir.path}/phone')..createSync();
    final p = File('${src.path}/$newPhoto')..writeAsBytesSync(jpegBytes(2));
    final bytes = buildExchangeArchive([
      testCard('ФВ-450',
              id: 'c1',
              height: 700,
              photos: const [newPhoto],
              updatedAt: DateTime(2026, 10, 2, 14, 30))
          .toJson(),
    ], [
      p.path
    ], source: ExchangeSource(
        device: 'Телефон', exportedAt: DateTime(2026, 10, 2, 14, 35)));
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

  /// «База» → «Импорт из файла…» → «Импортировать» → в конфликте [choice].
  Future<void> importViaBase(WidgetTester tester, List<int> bytes,
      {String choice = 'Заменить'}) async {
    FilePicker.platform = BytesPicker(bytes, name: 'база.fcards');
    await tester.tap(find.byTooltip('Обмен карточками файлом'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Импорт из файла…'));
    await pumpUntil(
        tester, () => find.text('Импортировать').evaluate().isNotEmpty);
    await tester.tap(find.text('Импортировать'));
    await pumpUntil(
        tester,
        () =>
            find.text(choice).evaluate().isNotEmpty ||
            find.textContaining('Импорт: ').evaluate().isNotEmpty ||
            find.textContaining('не выполнен').evaluate().isNotEmpty);
    if (find.text(choice).evaluate().isNotEmpty) {
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(find.text(choice), findsNothing, reason: 'диалог закрыт');
    }
    await pumpUntil(
        tester,
        () =>
            find.textContaining('Импорт: ').evaluate().isNotEmpty ||
            find.textContaining('не выполнен').evaluate().isNotEmpty);
    await pumpReal(tester, 2);
  }

  group('импорт .fcards', () {
    testWidgets('«заменить» → копия создана, cards.json в ней байт-в-байт '
        'прежний; снимок заменённой карточки — в копии, не удалён',
        (tester) async {
      final (store, photos) = await seedBase(tester);
      final before = h.file('cards.json').readAsBytesSync();
      final oldPhotoBytes =
          File('${h.photosDir.path}/$oldPhoto').readAsBytesSync();
      await pumpBase(tester, store, photos);

      await importViaBase(tester, incomingFile());

      expect(store.find('ФВ-450')!.values['height'], 700,
          reason: 'импорт выполнен');
      final names = h.backupNames();
      expect(names, hasLength(1));
      expect(names.single,
          matches(RegExp(r'^\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d_база$')));
      final copy = Directory('${h.backupsDir.path}/${names.single}');
      expect(File('${copy.path}/cards.json').readAsBytesSync(), before,
          reason: 'копия — байт-в-байт состояние до импорта');
      expect(
          File('${copy.path}/$kBackupPhotosDir/$oldPhoto').readAsBytesSync(),
          oldPhotoBytes,
          reason: 'снимок заменённой карточки перенесён в копию');
      expect(File('${h.photosDir.path}/$oldPhoto').existsSync(), isFalse,
          reason: 'из size_photos перенесён, а не скопирован');
      final meta = jsonDecode(
          File('${copy.path}/$kBackupMetaFile').readAsStringSync()) as Map;
      expect(meta['label'], contains('файл с „Телефон“'));
      // Миниатюры и запись базы — до конца: иначе файл открыт к уборке.
      await drainIo(tester, stores: [store]);
    });

    testWidgets('«оставить свою» тоже под страховкой: копия до импорта есть',
        (tester) async {
      final (store, photos) = await seedBase(tester);
      final before = h.file('cards.json').readAsBytesSync();
      await pumpBase(tester, store, photos);
      await importViaBase(tester, incomingFile(), choice: 'Оставить свою');
      final names = h.backupNames();
      expect(names, hasLength(1));
      expect(
          File('${h.backupsDir.path}/${names.single}/cards.json')
              .readAsBytesSync(),
          before);
      expect(File('${h.photosDir.path}/$oldPhoto').existsSync(), isTrue,
          reason: 'снимок своей карточки на месте');
      // Миниатюры и запись базы — до конца: иначе файл открыт к уборке.
      await drainIo(tester, stores: [store]);
    });

    testWidgets('отказ записи копии → импорт не выполнен, база прежняя, '
        'понятное сообщение', (tester) async {
      final (store, photos) = await seedBase(tester);
      final before = h.file('cards.json').readAsBytesSync();
      // «backups» занят обычным файлом — папку копии не создать (как при
      // нехватке места: копия не ложится на диск).
      h.backupsDir.parent.createSync(recursive: true);
      File(h.backupsDir.path).writeAsStringSync('не папка');
      await pumpBase(tester, store, photos);

      await importViaBase(tester, incomingFile());

      expect(find.textContaining('Импорт не выполнен: не удалось создать '
          'резервную копию'), findsOneWidget);
      expect(find.textContaining('Данные не изменены'), findsOneWidget);
      expect(h.file('cards.json').readAsBytesSync(), before,
          reason: 'файл базы не тронут');
      expect(store.find('ФВ-450')!.values['height'], 600,
          reason: 'база в памяти прежняя');
      expect(File('${h.photosDir.path}/$oldPhoto').existsSync(), isTrue);
      expect(File('${h.photosDir.path}/$newPhoto').existsSync(), isFalse,
          reason: 'снимки файла не легли в size_photos');
      // Миниатюры и запись базы — до конца: иначе файл открыт к уборке.
      await drainIo(tester, stores: [store]);
    });
  });

  group('справочники', () {
    Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
      tallViewport(tester);
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
    }

    Future<void> tapMenu(WidgetTester tester, String item) async {
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item).last);
      await tester.pumpAndSettle();
    }

    final incomingMaterial = FilterMaterial(
        name: 'Материал из файла', group: '—', density: 210, t: 0.5,
        perm: 120);

    testWidgets('материалы, Excel «заменить всё» → копия materials.json '
        'байт-в-байт', (tester) async {
      final store = h.materials();
      await tester.runAsync(() async {
        await store.load();
        await store.add(FilterMaterial(
            name: 'Свой материал', group: '—', density: 200, t: 0.5,
            perm: 100));
      });
      final before = h.file('materials.json').readAsBytesSync();
      FilePicker.platform =
          BytesPicker(exportMaterialsExcel([incomingMaterial]));
      await pumpScreen(tester, MaterialsScreen(catalog: store));
      await tapMenu(tester, 'Импорт Excel (.xlsx)');
      await tester.tap(find.text('Заменить всё'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Заменить'));
      await pumpUntil(
          tester, () => find.textContaining('Импортировано').evaluate().isNotEmpty);

      expect(store.find('Свой материал'), isNull, reason: 'импорт выполнен');
      final names = h.backupNames();
      expect(names.single, endsWith('_материалы'));
      expect(
          File('${h.backupsDir.path}/${names.single}/materials.json')
              .readAsBytesSync(),
          before);
    });

    testWidgets('пыль, Excel «объединить» → копия dust.json байт-в-байт',
        (tester) async {
      final store = h.dust();
      await tester.runAsync(store.load);
      final before = h.file('dust.json').readAsBytesSync();
      FilePicker.platform = BytesPicker(exportDustExcel(
          [DustType(name: 'Пыль из файла', character: 'Мелкая', vNorm: 0.8)]));
      await pumpScreen(tester, DustScreen(catalog: store));
      await tapMenu(tester, 'Импорт Excel (.xlsx)');
      await tester.tap(find.text('Объединить'));
      await pumpUntil(
          tester, () => find.textContaining('Импортировано').evaluate().isNotEmpty);

      expect(store.find('Пыль из файла'), isNotNull);
      final names = h.backupNames();
      expect(names.single, endsWith('_пыль'));
      expect(
          File('${h.backupsDir.path}/${names.single}/dust.json')
              .readAsBytesSync(),
          before);
    });

    testWidgets('материалы, JSON «заменить» → копия; нечитаемый JSON — '
        'без копии и без изменений', (tester) async {
      final store = h.materials();
      await tester.runAsync(store.load);
      final before = h.file('materials.json').readAsBytesSync();
      await pumpScreen(tester, MaterialsScreen(catalog: store));

      await tapMenu(tester, 'Импорт JSON (заменить)');
      await tester.enterText(find.byType(TextField).last, '{не json');
      await tester.tap(find.text('Импорт'));
      await pumpReal(tester, 4);
      expect(h.backupNames(), isEmpty);
      expect(h.file('materials.json').readAsBytesSync(), before);

      await tapMenu(tester, 'Импорт JSON (заменить)');
      await tester.enterText(
          find.byType(TextField).last,
          jsonEncode({
            'items': [incomingMaterial.toJson()],
          }));
      await tester.tap(find.text('Импорт'));
      await pumpUntil(tester,
          () => find.text('Справочник импортирован').evaluate().isNotEmpty);
      expect(h.backupNames().single, endsWith('_материалы'));
      expect(
          File('${h.backupsDir.path}/${h.backupNames().single}/materials.json')
              .readAsBytesSync(),
          before);
    });

    testWidgets('пыль: отказ записи копии → импорт не выполнен, справочник '
        'прежний', (tester) async {
      final store = h.dust();
      await tester.runAsync(store.load);
      final before = h.file('dust.json').readAsBytesSync();
      File(h.backupsDir.path).writeAsStringSync('не папка');
      FilePicker.platform = BytesPicker(exportDustExcel(
          [DustType(name: 'Пыль из файла', character: 'Мелкая', vNorm: 0.8)]));
      await pumpScreen(tester, DustScreen(catalog: store));
      await tapMenu(tester, 'Импорт Excel (.xlsx)');
      await tester.tap(find.text('Объединить'));
      await pumpUntil(tester,
          () => find.textContaining('не выполнен').evaluate().isNotEmpty);

      expect(find.textContaining('Импорт не выполнен'), findsOneWidget);
      expect(store.find('Пыль из файла'), isNull);
      expect(h.file('dust.json').readAsBytesSync(), before);
    });
  });

  group('восстановление', () {
    testWidgets('«Настройки» → «Резервные копии» → «Восстановить»: база '
        'байт-в-байт, снимок на месте; перед этим — копия текущего '
        'состояния', (tester) async {
      final (store, photos) = await seedBase(tester);
      final before = h.file('cards.json').readAsBytesSync();
      final oldPhotoBytes =
          File('${h.photosDir.path}/$oldPhoto').readAsBytesSync();
      await pumpBase(tester, store, photos);
      await importViaBase(tester, incomingFile());
      final afterImport = h.file('cards.json').readAsBytesSync();
      expect(afterImport, isNot(before));

      final settings =
          AppSettings(fileLoader: () async => h.file('settings.json'));
      await tester.runAsync(settings.load);
      await tester.pumpWidget(MaterialApp(
          home: SettingsScreen(
              settings: settings,
              backups: DataBackups.besideFile(store.workingFile),
              stores: [store],
              photos: photos)));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Резервные копии'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Резервные копии'));
      await pumpUntil(
          tester, () => find.text('Восстановить').evaluate().isNotEmpty);
      await tester.pumpAndSettle(); // переход на экран копий завершён
      expect(find.textContaining('Импорт карточек (.fcards)'), findsOneWidget,
          reason: 'в списке видно, что импортировалось');
      await tester.tap(find.text('Восстановить'));
      await tester.pumpAndSettle();
      expect(find.text('Восстановить резервную копию?'), findsOneWidget,
          reason: 'с подтверждением');
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Восстановить')));
      await pumpUntil(tester,
          () => find.textContaining('Восстановлено').evaluate().isNotEmpty);

      expect(h.file('cards.json').readAsBytesSync(), before,
          reason: 'база байт-в-байт как до импорта');
      expect(File('${h.photosDir.path}/$oldPhoto').readAsBytesSync(),
          oldPhotoBytes,
          reason: 'снимок вернулся из копии');
      expect(store.find('ФВ-450')!.values['height'], 600,
          reason: 'хранилище перечитано');

      final names = h.backupNames();
      expect(names, hasLength(2));
      final pre = names.firstWhere((n) => n.endsWith('_восстановление'));
      expect(
          File('${h.backupsDir.path}/$pre/cards.json').readAsBytesSync(),
          afterImport,
          reason: 'восстановление само сначала сохранило текущее состояние');
      expect(
          File('${h.backupsDir.path}/$pre/$kBackupPhotosDir/$newPhoto')
              .existsSync(),
          isTrue,
          reason: 'снимок, ставший ничьим, — в копию, не удалён');
      expect(File('${h.photosDir.path}/$newPhoto').existsSync(), isFalse);
      // Миниатюры и запись базы — до конца: иначе файл открыт к уборке.
      await drainIo(tester, stores: [store]);
    });

    test('отказ копии текущего состояния → восстановление не выполнено, '
        'данные прежние', () async {
      final store = h.cards();
      await store.load();
      await store.add(testCard('ФВ-450', id: 'c1'));
      final ok = DataBackups(dataDir: () async => h.dir);
      final entry = await backupBeforeImport(store, ok,
          what: BackupWhat.cards, label: 'Импорт карточек (.fcards)');
      await store.add(testCard('ФВ-600', id: 'c2'));
      final now = h.file('cards.json').readAsBytesSync();
      final failing = DataBackups(
          dataDir: () async => h.dir,
          copyFile: (_, __) =>
              throw const FileSystemException('No space left on device'));
      await expectLater(
          failing.restore(entry, photosDir: h.photosDir),
          throwsA(isA<BackupException>().having((e) => e.message, 'message',
              contains('Восстановление не выполнено'))));
      expect(h.file('cards.json').readAsBytesSync(), now);
    });
  });

  group('хранилище копий', () {
    test('хранится не больше 10: старые удаляются, новейшие остаются', () async {
      h.file('cards.json').writeAsStringSync('{"items":[]}');
      var t = DateTime(2026, 10, 3, 9, 0, 0);
      final b = DataBackups(
          dataDir: () async => h.dir,
          now: () => t = t.add(const Duration(minutes: 1)));
      for (var i = 0; i < 12; i++) {
        await b.create(
            what: BackupWhat.cards, label: 'копия $i', files: ['cards.json']);
      }
      final list = await b.list();
      expect(list, hasLength(kBackupsKeep));
      expect(h.backupNames(), hasLength(kBackupsKeep));
      expect(list.first.label, 'копия 11', reason: 'новые сверху');
      expect(list.last.label, 'копия 2', reason: 'две старейшие удалены');
      expect(h.backupNames().first, '2026-10-03_09-03-00_база');
    });

    test('отказ записи (нет места) → BackupException, недоделанной папки '
        'нет', () async {
      h.file('cards.json').writeAsStringSync('{"items":[]}');
      final b = DataBackups(
          dataDir: () async => h.dir,
          copyFile: (_, __) =>
              throw const FileSystemException('No space left on device'));
      await expectLater(
          b.create(
              what: BackupWhat.cards,
              label: 'x',
              files: ['cards.json'],
              failure: importBackupFailure),
          throwsA(isA<BackupException>().having(
              (e) => e.message, 'message',
              allOf(contains('Импорт не выполнен'),
                  contains('No space left on device')))));
      expect(h.backupNames(), isEmpty);
    });

    test('две копии в одну секунду — разные папки', () async {
      h.file('dust.json').writeAsStringSync('{}');
      final t = DateTime(2026, 10, 3, 9, 0, 0);
      final b = DataBackups(dataDir: () async => h.dir, now: () => t);
      await b.create(what: BackupWhat.dust, label: 'a', files: ['dust.json']);
      await b.create(what: BackupWhat.dust, label: 'b', files: ['dust.json']);
      expect(h.backupNames(),
          ['2026-10-03_09-00-00_пыль', '2026-10-03_09-00-00_пыль_2']);
    });

    test('файла не было → восстановление его убирает', () async {
      final b = DataBackups(dataDir: () async => h.dir);
      final e = await b.create(
          what: BackupWhat.materials, label: 'x', files: ['materials.json']);
      expect(e.files, {'materials.json': false});
      h.file('materials.json').writeAsStringSync('{"items":[]}');
      await b.restore(e);
      expect(h.file('materials.json').existsSync(), isFalse);
    });
  });
}
