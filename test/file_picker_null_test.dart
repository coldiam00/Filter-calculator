import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:filter_calculator/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Выбор файла, у которого одновременно `bytes == null` и `path == null`
/// (#113): идиома `f.bytes ?? await File(f.path!).readAsBytes()` давала
/// пользователю «Ошибка импорта: Null check operator used on a null value».
///
/// Теперь это явная проверка с понятным сообщением. Мест четыре, идиома
/// одна: base_screen, dust_screen, materials_screen, settings_screen.
///
/// Каждый тест ходит производственным путём: тап по пункту меню/кнопке на
/// настоящем экране, а файл подменяется фейком FilePicker, отдающим запись
/// без байтов и без пути. Каждый тест красный до правки.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const materialsAsset = 'assets/materials_factory.json';
  const dustAsset = 'assets/dust_factory.json';

  late Directory tmpDir;
  late CatalogStore<FilterMaterial> materialsStore;
  late CatalogStore<DustType> dustStore;
  late CatalogStore<ProductCard> cardsStore;
  late SizePhotoStore photosStore;
  late AppSettings settings;

  setUp(() async {
    tmpDir = Directory.systemTemp.createTempSync('pnull_');
    materialsStore = CatalogStore<FilterMaterial>(
      factoryLoader: () async => File(materialsAsset).readAsStringSync(),
      workingFileLoader: () async => File('${tmpDir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await materialsStore.load();
    dustStore = CatalogStore<DustType>(
      factoryLoader: () async => File(dustAsset).readAsStringSync(),
      workingFileLoader: () async => File('${tmpDir.path}/dust.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
    );
    await dustStore.load();
    final photosDir = Directory('${tmpDir.path}/size_photos')..createSync();
    photosStore = SizePhotoStore(dirLoader: () async => photosDir);
    cardsStore = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"sizes":[]}',
      workingFileLoader: () async => File('${tmpDir.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'sizes',
    );
    await cardsStore.load();
    await cardsStore
        .add(ProductCard(name: 'ФВ-450', modeIndex: 0, values: const {}));
    settings =
        AppSettings(fileLoader: () async => File('${tmpDir.path}/settings.json'));
    await settings.load();
  });

  tearDown(() async {
    // Следующий тест не должен молча получить файл предыдущего.
    FilePicker.platform = _CancelledPicker();
    await tmpDir.delete(recursive: true);
  });

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Общие ожидания отказа выбора файла: понятное сообщение, а не текст
  /// исключения Dart, и ни одного непойманного исключения.
  void expectFriendlyError(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Не удалось прочитать выбранный файл'),
        findsOneWidget);
    expect(find.textContaining('Null check operator'), findsNothing);
  }

  Future<void> openMenu(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
  }

  testWidgets('База: импорт .fcards с bytes==null и path==null — понятное '
      'сообщение', (tester) async {
    setViewport(tester);
    FilePicker.platform = _NullDataPicker();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BaseScreen(
          cards: cardsStore,
          photos: photosStore,
          onOpen: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Импорт из файла…'));
    await tester.pumpAndSettle();

    expectFriendlyError(tester);
  });

  testWidgets('Материалы: импорт Excel с bytes==null и path==null — понятное '
      'сообщение', (tester) async {
    setViewport(tester);
    FilePicker.platform = _NullDataPicker();

    await openMenu(tester, MaterialsScreen(catalog: materialsStore));
    await tester.tap(find.text('Импорт Excel (.xlsx)'));
    await tester.pumpAndSettle();

    expectFriendlyError(tester);
  });

  testWidgets('Пыль: импорт Excel с bytes==null и path==null — понятное '
      'сообщение', (tester) async {
    setViewport(tester);
    FilePicker.platform = _NullDataPicker();

    await openMenu(tester, DustScreen(catalog: dustStore));
    await tester.tap(find.text('Импорт Excel (.xlsx)'));
    await tester.pumpAndSettle();

    expectFriendlyError(tester);
  });

  testWidgets('Настройки: импорт Excel с bytes==null и path==null — понятное '
      'сообщение', (tester) async {
    setViewport(tester);
    FilePicker.platform = _NullDataPicker();

    await tester.pumpWidget(MaterialApp(home: SettingsScreen(settings: settings)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Импорт Excel (.xlsx)'));
    await tester.pumpAndSettle();

    expectFriendlyError(tester);
  });
}

/// Фейковый выбор файла, у которого нет ни байтов, ни пути: экзотический
/// отказ платформы, который до правки давал «Null check operator used on a
/// null value».
class _NullDataPicker extends FilePicker {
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
      FilePickerResult([PlatformFile(name: 'file.xlsx', size: 0)]);
}

/// Заглушка «пользователь отменил выбор файла»: после каждого теста
/// FilePicker.platform — предсказуемо пустой, а не файл предыдущего теста.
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
