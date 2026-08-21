import 'dart:io';

import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Сохранность фото и примечания типоразмера (#78): перезапись
/// «Обновить из текущих размеров» и переименование не должны терять
/// photos/note; файлы фото при этом не переименовываются и не дублируются.
void main() {
  const factoryAssetPath = 'assets/sizes_factory.json';

  const size = CartridgeSize(
    name: 'ФВ-450',
    shape: FilterShape.cylinder,
    height: 600,
    capsHeight: 35,
    dOut: 400,
    dIn: 260,
    note: 'Проверено на стенде',
    photos: ['ph_1.jpg', 'ph_2.jpg'],
  );

  CatalogStore<CartridgeSize> makeStore(Directory dir) =>
      CatalogStore<CartridgeSize>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/sizes.json'),
        fromJson: CartridgeSize.fromJson,
        toJson: (s) => s.toJson(),
        nameOf: (s) => s.name,
        factoryItemsKey: 'sizes',
      );

  late CatalogStore<CartridgeSize> store;
  late Directory photosDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = makeStore(Directory.systemTemp.createTempSync('sizes_78_'));
    await store.load();
    await store.add(size);
    // Файлы фото «на диске»: имена совпадают с записью.
    photosDir = Directory.systemTemp.createTempSync('size_photos_78_');
    for (final n in size.photos) {
      File('${photosDir.path}/$n').writeAsBytesSync([1, 2, 3]);
    }
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first, // Цилиндр β
          bus: ParamBus(),
          sizes: store,
          initialSizeName: size.name,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Типоразмер').first);
    await tester.pumpAndSettle();
  }

  Set<String> photoFilesOnDisk() =>
      photosDir.listSync().whereType<File>().map((f) => f.uri.pathSegments.last).toSet();

  testWidgets('перезапись: фото и примечание сохраняются, размеры новые',
      (tester) async {
    await pumpScreen(tester);
    await tester.enterText(
        find.widgetWithText(TextField, '600').first, '650');
    await tester.pump();

    await tester.tap(find.byTooltip('Обновить из текущих размеров'));
    await tester.pumpAndSettle();
    // Диалог обещает сохранность фото и примечания.
    expect(find.textContaining('Фото и примечание сохранятся'), findsOneWidget);

    await tester.tap(find.text('Записать'));
    await tester.pump();

    final updated = store.find(size.name);
    expect(updated, isNotNull);
    expect(updated!.height, 650); // размеры новые
    expect(updated.note, size.note); // примечание на месте
    expect(updated.photos, size.photos); // фото на месте
  });

  testWidgets('переименование: фото и примечание переносятся', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Переименовать типоразмер'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, size.name), 'ФВ-450М');
    await tester.tap(find.text('Переименовать'));
    await tester.pump();

    final renamed = store.find('ФВ-450М');
    expect(renamed, isNotNull);
    expect(renamed!.photos, size.photos);
    expect(renamed.note, size.note);
    expect(store.find(size.name), isNull);
  });

  testWidgets('перезапись и переименование не трогают файлы фото',
      (tester) async {
    await pumpScreen(tester);
    final before = photoFilesOnDisk();
    expect(before, size.photos.toSet());

    // Перезапись.
    await tester.enterText(
        find.widgetWithText(TextField, '600').first, '650');
    await tester.pump();
    await tester.tap(find.byTooltip('Обновить из текущих размеров'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Записать'));
    await tester.pump();

    // Переименование.
    await tester.tap(find.byTooltip('Переименовать типоразмер'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, size.name), 'ФВ-450М');
    await tester.tap(find.text('Переименовать'));
    await tester.pump();

    // Набор файлов не изменился: ничего не удалено и не продублировано,
    // имена в записи по-прежнему совпадают с файлами на диске.
    expect(photoFilesOnDisk(), before);
    final renamed = store.find('ФВ-450М');
    expect(renamed, isNotNull);
    expect(photoFilesOnDisk().containsAll(renamed!.photos), isTrue);
  });
}
