import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/settings_excel.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Виджет-тесты обмена параметрами производства на экране настроек
/// (#122, пункт B2): кнопки рядом с полем, экспорт отдаёт файл с текущим
/// значением, импорт применяет значение, файл с ошибками — не применяется.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late AppSettings settings;

  AppSettings makeSettings(Directory dir) => AppSettings(
      fileLoader: () async => File('${dir.path}/settings.json'));

  setUp(() async {
    tmpDir = Directory.systemTemp.createTempSync('settings_menu_');
    settings = makeSettings(tmpDir);
    await settings.load();
    await settings.setVelocityCeiling(0.85);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
    FilePicker.platform = _CancelledPicker();
    await tmpDir.delete(recursive: true);
  });

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpReal(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester
        .pumpWidget(MaterialApp(home: SettingsScreen(settings: settings)));
    await tester.pumpAndSettle();
  }

  List<int> paramsFile(String value) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    final sheet = excel[kProductionParamsSheet];
    sheet.appendRow([for (final h in kProductionParamsHeaders) TextCellValue(h)]);
    sheet.appendRow([
      TextCellValue(kVelocityCeilingParamKey),
      TextCellValue(value),
      TextCellValue(kVelocityCeilingParamUnit),
      TextCellValue(kVelocityCeilingParamNote),
    ]);
    return excel.encode()!;
  }

  testWidgets('кнопки обмена стоят на экране настроек', (tester) async {
    setViewport(tester);
    await pumpScreen(tester);
    expect(find.text('Экспорт Excel (.xlsx)'), findsOneWidget);
    expect(find.text('Импорт Excel (.xlsx)'), findsOneWidget);
    expect(find.text('Обмен параметрами производства'), findsOneWidget);
    // Поле предельной нагрузки на месте — обмен живёт рядом с ним.
    expect(find.text('0.85'), findsOneWidget);
  });

  testWidgets('экспорт отдаёт файл с текущим значением производства',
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
          sharedPath = ((call.arguments as Map)['paths'] as List).first as String;
        }
        return 'ok';
      },
    );

    await pumpScreen(tester);
    await tester.tap(find.text('Экспорт Excel (.xlsx)'));
    await tester.pumpAndSettle();
    await pumpReal(tester); // writeAsBytes реального файла

    expect(sharedPath, isNotNull,
        reason: 'файл должен уйти в шаринг (перехват пути не сработал)');
    final preview =
        parseProductionSettingsExcel(File(sharedPath!).readAsBytesSync());
    expect(preview.errors, isEmpty);
    expect(preview.velocityCeiling, 0.85);
  });

  testWidgets('импорт применяет значение из файла', (tester) async {
    setViewport(tester);
    FilePicker.platform = _FakePicker(paramsFile('0,65'));

    await pumpScreen(tester);
    await tester.tap(find.text('Импорт Excel (.xlsx)'));
    await tester.pumpAndSettle();

    expect(find.text('Прочитано строк: 1'), findsOneWidget);
    expect(find.textContaining('0.65 м/мин'), findsOneWidget);
    expect(find.text('Ошибок: 0'), findsOneWidget);

    await tester.tap(find.text('Применить'));
    await tester.pumpAndSettle();
    await pumpReal(tester);

    expect(settings.velocityCeiling, 0.65);
  });

  testWidgets('файл с ошибкой: применения нет, значение не меняется',
      (tester) async {
    setViewport(tester);
    FilePicker.platform = _FakePicker(paramsFile('7'));

    await pumpScreen(tester);
    await tester.tap(find.text('Импорт Excel (.xlsx)'));
    await tester.pumpAndSettle();

    expect(find.text('Ошибок: 1'), findsOneWidget);
    expect(find.textContaining('Вне диапазона 0.2–3.0 м/мин'), findsOneWidget);
    expect(
        find.textContaining('Файл с ошибками не применяется'), findsOneWidget);
    expect(find.text('Применить'), findsNothing);

    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(settings.velocityCeiling, 0.85);
  });

  testWidgets('чужой лист: понятная ошибка вместо краха', (tester) async {
    setViewport(tester);
    final excel = Excel.createExcel();
    excel['Материалы'].appendRow([TextCellValue('Название')]);
    FilePicker.platform = _FakePicker(excel.encode()!);

    await pumpScreen(tester);
    await tester.tap(find.text('Импорт Excel (.xlsx)'));
    await tester.pumpAndSettle();
    await pumpReal(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Ошибка импорта'), findsOneWidget);
    expect(settings.velocityCeiling, 0.85);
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
          name: 'production_settings.xlsx',
          size: bytes.length,
          bytes: Uint8List.fromList(bytes),
        )
      ]);
}

/// Заглушка «пользователь отменил выбор файла»: следующий тест не должен
/// молча получить байты предыдущего.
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
