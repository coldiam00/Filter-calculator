import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/dust_excel.dart';
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Виджет-тесты Excel-обмена на экране пыли (#122, пункт A7):
/// пункты меню, фильтр «без примеров» НА МЕСТЕ ВЫЗОВА (перехват канала
/// шаринга, а не вызов экспортёра), предпросмотр импорта и его отказ при
/// ошибках строк.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const factoryAssetPath = 'assets/dust_factory.json';

  late Directory tmpDir;
  late CatalogStore<DustType> mixedStore; // примеры + своя запись
  late CatalogStore<DustType> freshStore; // только примеры

  CatalogStore<DustType> makeStore(String prefix) => CatalogStore<DustType>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${Directory.systemTemp
            .createTempSync(prefix).path}/dust.json'),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
      );

  setUp(() async {
    tmpDir = Directory.systemTemp.createTempSync('dust_menu_');
    mixedStore = makeStore('dust_menu_mixed_');
    await mixedStore.load();
    await mixedStore.add(
        DustType(name: 'Своя пыль', character: 'Мелкая', vNorm: 0.9));
    freshStore = makeStore('dust_menu_fresh_');
    await freshStore.load();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
    // Фейк на месте выбора файла — «пользователь отменил»: следующий тест
    // не должен молча получить байты предыдущего.
    FilePicker.platform = _CancelledPicker();
    await tmpDir.delete(recursive: true);
  });

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Чередование реальной зоны (dart:io в UI-колбэках) и pump.
  Future<void> pumpReal(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  Future<void> openMenu(WidgetTester tester, CatalogStore<DustType> store) async {
    await tester.pumpWidget(MaterialApp(home: DustScreen(catalog: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
  }

  /// .xlsx с листом «Пыль» — для импорта через меню.
  List<int> dustFile(List<List<CellValue?>> rows) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    final sheet = excel[kDustExcelSheet];
    sheet.appendRow([for (final h in kDustExcelHeaders) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow(r);
    }
    return excel.encode()!;
  }

  List<CellValue?> row(String name, String vNorm) =>
      [TextCellValue(name), TextCellValue('—'), TextCellValue(vNorm), null];

  group('меню', () {
    testWidgets('меню содержит пункты Excel и JSON', (tester) async {
      await openMenu(tester, mixedStore);
      expect(find.text('Экспорт Excel (.xlsx)'), findsOneWidget);
      expect(find.text('Импорт Excel (.xlsx)'), findsOneWidget);
      // JSON-обмен никуда не делся (#122, пункт A7).
      expect(find.text('Экспорт JSON'), findsOneWidget);
      expect(find.text('Импорт JSON (заменить)'), findsOneWidget);
    });

    testWidgets('без своих записей пункт называется «Скачать шаблон»',
        (tester) async {
      await openMenu(tester, freshStore);
      expect(find.text('Скачать шаблон'), findsOneWidget);
      expect(find.text('Экспорт Excel (.xlsx)'), findsNothing);
    });
  });

  group('экспорт с экрана', () {
    testWidgets('в файле только своя запись, имён примеров нет',
        (tester) async {
      setViewport(tester);
      final tmpPath = tmpDir.path;
      String? sharedPath;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async =>
            call.method == 'getTemporaryDirectory' ? tmpPath : null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          if (call.method == 'shareFiles') {
            sharedPath = ((call.arguments as Map)['paths'] as List).first
                as String;
          }
          return 'ok';
        },
      );

      await openMenu(tester, mixedStore);
      await tester.tap(find.text('Экспорт Excel (.xlsx)'));
      await tester.pumpAndSettle();
      await pumpReal(tester); // writeAsBytes реального файла

      expect(sharedPath, isNotNull,
          reason: 'файл должен уйти в шаринг (перехват пути не сработал)');
      final bytes = File(sharedPath!).readAsBytesSync();
      final preview = parseDustExcel(bytes, freshStore);
      expect(preview.errors, isEmpty);
      final names = preview.items.map((d) => d.name).toSet();
      expect(names, {'Своя пыль'},
          reason: 'в выгруженный файл должна попасть только своя запись');
      for (final d in mixedStore.allItems.where(
          (d) => mixedStore.isExample(d.name))) {
        expect(names, isNot(contains(d.name)), reason: d.name);
      }
    });
  });

  group('импорт через меню', () {
    testWidgets('предпросмотр называет счётчики и построчные ошибки, '
        'а файл с ошибками применить не даёт', (tester) async {
      setViewport(tester);
      final before = mixedStore.items.length;
      FilePicker.platform = _FakePicker(dustFile([
        row('Пыль из файла', '1,1'),
        row('Пыль вне диапазона', '7'),
      ]));

      await openMenu(tester, mixedStore);
      await tester.tap(find.text('Импорт Excel (.xlsx)'));
      await tester.pumpAndSettle();

      expect(find.text('Прочитано строк: 2'), findsOneWidget);
      expect(find.text('Добавится: 1'), findsOneWidget);
      expect(find.text('Обновится: 0'), findsOneWidget);
      expect(find.text('Будет удалено: 14'), findsOneWidget);
      expect(find.text('Ошибок: 1'), findsOneWidget);
      expect(find.textContaining('Строка 3:'), findsOneWidget);
      expect(find.textContaining('вне диапазона 0.2–3.0'), findsOneWidget);
      // Правило названо прямым текстом: при ошибках не применится ничего.
      expect(
          find.text('Пока в файле есть ошибки, из него не применится '
              'ничего: ни новые записи, ни обновления. Исправьте строки '
              'и повторите импорт.'),
          findsOneWidget);
      // Кнопок применения нет — импорт целиком или никак.
      expect(find.text('Объединить'), findsNothing);
      expect(find.text('Заменить всё'), findsNothing);

      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(mixedStore.items, hasLength(before));
      expect(mixedStore.find('Пыль из файла'), isNull);
    });

    testWidgets('чистый файл применяется: «Объединить» добавляет запись',
        (tester) async {
      setViewport(tester);
      FilePicker.platform = _FakePicker(dustFile([
        row('Пыль из файла', '1,1'),
      ]));

      await openMenu(tester, mixedStore);
      await tester.tap(find.text('Импорт Excel (.xlsx)'));
      await tester.pumpAndSettle();
      expect(find.text('Ошибок: 0'), findsOneWidget);

      await tester.tap(find.text('Объединить'));
      await tester.pumpAndSettle();
      await pumpReal(tester);

      final imported = mixedStore.find('Пыль из файла');
      expect(imported, isNotNull);
      expect(imported!.vNorm, 1.1);
    });

    testWidgets('«Заменить всё» спрашивает подтверждение с числом удаляемых',
        (tester) async {
      setViewport(tester);
      FilePicker.platform = _FakePicker(dustFile([
        row('Единственная', '1,0'),
      ]));

      await openMenu(tester, mixedStore);
      await tester.tap(find.text('Импорт Excel (.xlsx)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Заменить всё'));
      await tester.pumpAndSettle();

      expect(find.text('Заменить весь справочник?'), findsOneWidget);
      expect(find.textContaining('Будут удалены 14 существующих записей'),
          findsOneWidget);

      await tester.tap(find.text('Заменить'));
      await tester.pumpAndSettle();
      await pumpReal(tester);

      expect(mixedStore.allItems, hasLength(1));
      expect(mixedStore.hasExamples, isFalse);
      expect(mixedStore.examplesRemoved, isTrue);
    });
  });
}

/// Фейковый выбор файла: байты отдаются синхронно (в FakeAsync реальный
/// файловый IO не завершается).
class _FakePicker extends FilePicker {
  final List<int> bytes;

  _FakePicker(this.bytes);

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([
        PlatformFile(
          name: 'dust.xlsx',
          size: bytes.length,
          bytes: Uint8List.fromList(bytes),
        )
      ]);
}

/// Заглушка «пользователь отменил выбор файла»: после каждого теста
/// FilePicker.platform — предсказуемо пустой, а не байты предыдущего теста.
/// Регистрацию плагина (registerWith) тестовый раннер не выполняет, поэтому
/// настоящего platform-объекта в изоляте теста нет.
class _CancelledPicker extends FilePicker {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      null;
}
