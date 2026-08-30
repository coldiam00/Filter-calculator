/// Находки №3–№5 аудита #104: асинхронные разрывы на экране расчёта.
///
/// №3 — одиночное фото с камеры: файл, исчезнувший между выбором и
///   обработкой, давал непойманную ошибку (пакетный addAll ловит,
///   одиночный add — нет). Теперь — снекбар «Фото не сохранено».
/// №4 — setState после await без проверки mounted: ModeScreen
///   пересоздаётся через CalcScreen.openFromCard (resetCounter), старый
///   State dispose-нут, и продолжение после записи карточки падало.
/// №5 — «Поделиться → PDF»: запись временного файла могла отказать
///   (нет места/каталога) — непойманная ошибка. Теперь — снекбар.
///
/// Каждый тест красный до правки (#104).
library;

import 'dart:async';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Directory photosDir;
  late CatalogStore<ProductCard> store;
  late SizePhotoStore photos;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('resil104_');
    photosDir = Directory('${dir.path}/size_photos')..createSync();
    store = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"sizes":[]}',
      workingFileLoader: () async => File('${dir.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'sizes',
    );
    await store.load();
    photos = SizePhotoStore(dirLoader: () async => photosDir);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/image_picker'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    await dir.delete(recursive: true);
  });

  void mockPicker(WidgetTester tester, {String? cameraPath}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/image_picker'),
      (call) async => call.method == 'pickImage' ? cameraPath : null,
    );
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first,
          bus: ParamBus(),
          cards: store,
          sizePhotos: photos,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Чередование реальной зоны (dart:io/compute в UI-колбэках) и pump —
  /// по образцу cards_ui_test.dart (#80).
  Future<void> pumpReal(WidgetTester tester, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  testWidgets('№3: фото с камеры, файл исчез — снекбар, а не краш',
      (tester) async {
    mockPicker(tester, cameraPath: '${dir.path}/missing.jpg');
    await pumpScreen(tester);
    await tester.tap(find.text('Загрузить фото'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Снять на камеру'));
    await tester.pumpAndSettle();
    await pumpReal(tester, 10); // readAsBytes отсутствующего файла
    // До правки: FileSystemException улетал непойманным.
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Фото не сохранено'), findsOneWidget);
    expect(photosDir.listSync(), isEmpty);
  });

  testWidgets('№4: сохранение карточки + уничтожение экрана во время '
      'записи — без setState на dispose-нутом State', (tester) async {
    // Запись карточки управляется шлюзом: workingFileLoader ждёт
    // Completer, пока тест убирает ModeScreen из дерева (в проде —
    // пересоздание через CalcScreen.openFromCard, resetCounter).
    var armed = false;
    final gate = Completer<File>();
    final gatedStore = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"sizes":[]}',
      workingFileLoader: () =>
          armed ? gate.future : Future.value(File('${dir.path}/cards.json')),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'sizes',
    );
    await gatedStore.load();

    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first,
          bus: ParamBus(),
          cards: gatedStore,
          sizePhotos: photos,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Название'), 'ФВ-450');
    armed = true;
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Сохранить')));
    await tester.pump();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    // Запись висит на шлюзе. Убираем экран из дерева — State dispose-нут
    // (в проде — смена ValueKey при открытии карточки из «Базы»).
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpAndSettle();
    // Отпускаем запись ВНЕ runAsync: чередование pumpReal даёт реальному
    // IO завершиться, а ошибка продолжения _save (setState на мёртвом
    // State) попадает в fake-зону и захватывается тестовым биндингом.
    gate.complete(File('${dir.path}/cards.json'));
    await pumpReal(tester, 10);
    // До правки: FlutterError (setState() called after dispose()).
    expect(tester.takeException(), isNull);
    expect(gatedStore.find('ФВ-450'), isNotNull); // запись завершилась
  });

  testWidgets('№5: «Поделиться → PDF» при отказе записи temp-файла — '
      'снекбар, а не краш', (tester) async {
    // path_provider отдаёт несуществующий каталог: writeAsBytes бросает.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => call.method == 'getTemporaryDirectory'
          ? '${dir.path}/no_such_dir'
          : null,
    );
    await pumpScreen(tester);
    await tester.tap(find.text('Поделиться'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDF-отчёт'));
    await tester.pumpAndSettle();
    await pumpReal(tester, 10); // buildPdf + writeAsBytes
    // До правки: FileSystemException улетал непойманным из _share.
    expect(tester.takeException(), isNull);
    expect(
        find.textContaining('Не удалось отправить отчёт'), findsOneWidget);
  });
}
