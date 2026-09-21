import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_excel.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Виджет-тесты Excel-импорта на экране материалов (#150): предпросмотр
/// файла с ошибками строк называет правило «целиком или ничего» и не даёт
/// применить импорт — кнопок применения нет.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const factoryAssetPath = 'assets/materials_factory.json';

  late Directory tmpDir;
  late CatalogStore<FilterMaterial> store;

  Future<CatalogStore<FilterMaterial>> makeStore(String prefix) async {
    final dir = Directory.systemTemp.createTempSync(prefix);
    final s = CatalogStore<FilterMaterial>(
      factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await s.load();
    return s;
  }

  setUp(() async {
    tmpDir = Directory.systemTemp.createTempSync('materials_import_menu_');
    store = await makeStore('materials_import_menu_');
  });

  tearDown(() async {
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

  Future<void> openMenu(
      WidgetTester tester, CatalogStore<FilterMaterial> s) async {
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: s)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
  }

  /// .xlsx с листом «Материалы» — для импорта через меню.
  List<int> buildExcel(List<List<CellValue?>> rows) {
    final excel = Excel.createExcel();
    final sheet = excel[kMaterialExcelSheet];
    excel.delete('Sheet1');
    sheet.appendRow([for (final h in kMaterialExcelHeaders) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow(r);
    }
    return excel.encode()!;
  }

  List<CellValue?> row({
    String name = 'Тестовый',
    String group = '—',
    String density = '200',
    String t = '0,5',
    String perm = '150',
    String tMax = '',
    String minParticle = '—',
    String efficiency = '—',
    String cleanClass = '—',
    String chem = '—',
    String process = '',
    String hMax = '',
    String note = '',
  }) =>
      [
        TextCellValue(name),
        TextCellValue(group),
        TextCellValue(density),
        TextCellValue(t),
        TextCellValue(perm),
        tMax.isEmpty ? null : TextCellValue(tMax),
        TextCellValue(minParticle),
        TextCellValue(efficiency),
        TextCellValue(cleanClass),
        TextCellValue(chem),
        TextCellValue(process),
        hMax.isEmpty ? null : TextCellValue(hMax),
        note.isEmpty ? null : TextCellValue(note),
      ];

  group('импорт через меню', () {
    testWidgets('файл с ошибками строк не даёт применить: правило текстом, '
        'кнопок применения нет', (tester) async {
      setViewport(tester);
      final before = store.items.length;
      FilePicker.platform = _FakePicker(buildExcel([
        row(name: 'Хороший из файла'),
        row(name: 'Плохой', t: 'не число!'),
      ]));

      await openMenu(tester, store);
      await tester.tap(find.text('Импорт Excel (.xlsx)'));
      await tester.pumpAndSettle();

      expect(find.text('Ошибок: 1'), findsOneWidget);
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
      expect(store.items, hasLength(before));
      expect(store.find('Хороший из файла'), isNull);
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
          name: 'materials.xlsx',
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
