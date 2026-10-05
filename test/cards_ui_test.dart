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
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

/// Карточный UI (#80): сохранение с именем/комментарием, открытие
/// карточки, перезапись/переименование с сохранением фото и
/// комментария (образец #78), «Новый расчёт» (сброс + чистка
/// черновых фото-сирот), дефолт крышек 30, ровно 3 кнопки снизу.
void main() {
  /// JPEG-фикстура во временном файле.
  File jpegFixture(Directory dir, String tag) {
    final im = img.Image(width: 400, height: 300);
    img.fill(im, color: img.ColorRgb8(120, 60, 30));
    return File('${dir.path}/src_$tag.jpg')
      ..writeAsBytesSync(img.encodeJpg(im));
  }

  ProductCard cardFixture({String name = 'ФВ-450'}) => ProductCard(
        name: name,
        modeIndex: 0, // Цилиндр β
        values: const {
          'height': 650,
          'capsHeight': 35,
          'dOut': 400,
          'dIn': 260,
          'beta': 7,
          'thickness': 0.6,
          'kEff': 1,
          'gap': 2,
          'flow': 3000,
        },
        photos: const [],
        comment: 'Завод «Север»',
      );

  late Directory dir;
  late Directory photosDir;
  late CatalogStore<ProductCard> store;
  late SizePhotoStore photos;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('cards80_');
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

  /// Мок image_picker: галерея отдаёт пачку [galleryPaths],
  /// камера — одиночный [cameraPath].
  void mockPicker(WidgetTester tester,
      {List<String> galleryPaths = const [], String? cameraPath}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/image_picker'),
      (call) async {
        if (call.method == 'pickMultiImage') return galleryPaths;
        if (call.method == 'pickImage') return cameraPath;
        return null;
      },
    );
  }

  Future<void> pumpScreen(WidgetTester tester, {String? cardName}) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first, // Цилиндр β
          bus: ParamBus(),
          cards: store,
          sizePhotos: photos,
          initialCardName: cardName,
          initialValues:
              cardName == null ? null : store.find(cardName) == null
                  ? null
                  : {
                      ...store.find(cardName)!.values,
                      'dpAllowed': store.find(cardName)!.dpAllowed,
                    },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Открыть секцию «Карточка» (свёрнута по умолчанию).
  Future<void> expandCardSection(WidgetTester tester) async {
    await tester.tap(find.text('Карточка').first);
    await tester.pumpAndSettle();
  }

  testWidgets('свежий экран: дефолт крышек 30, снизу ровно 3 кнопки',
      (tester) async {
    await pumpScreen(tester);
    // #80: дефолт высоты крышек 30 (решение заказчика).
    expect(find.widgetWithText(TextField, '30'), findsOneWidget);
    // Низ — ровно 3 кнопки; «Сохранить как типоразмер» (bookmark) нет.
    expect(find.text('Сохранить'), findsOneWidget);
    expect(find.text('Загрузить фото'), findsOneWidget);
    expect(find.text('Поделиться'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_add_outlined), findsNothing);
    // Кнопка «Новый расчёт» сверху.
    expect(find.text('Новый расчёт'), findsOneWidget);
  });

  testWidgets('«Сохранить»: пустое имя блокируется, комментарий опционален',
      (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Сохранить карточку'), findsOneWidget);

    // Пустое имя — диалог остаётся, карточка не создаётся.
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Сохранить')));
    await tester.pumpAndSettle();
    expect(find.text('Укажите название'), findsOneWidget);
    expect(store.items, isEmpty);

    // Имя без комментария — сохраняется, comment = null.
    await tester.enterText(
        find.widgetWithText(TextField, 'Название'), 'ФВ-450');
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Сохранить')));
    await tester.pumpAndSettle();
    expect(store.find('ФВ-450'), isNotNull);
    expect(store.find('ФВ-450')!.comment, isNull);
    expect(store.find('ФВ-450')!.values['height'], 600);
  });

  testWidgets('сохранение с комментарием переносит его в карточку',
      (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Название'), 'ФВ-450');
    await tester.enterText(
        find.widgetWithText(TextField, 'Комментарий (необязательно)'),
        'Завод «Север»');
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Сохранить')));
    await tester.pumpAndSettle();
    expect(store.find('ФВ-450')!.comment, 'Завод «Север»');
  });

  /// Дать реальному циклу событий завершить файловые операции
  /// (UI-колбэки store/photo store — реальный async вне pump).
  Future<void> flushIo(WidgetTester tester) => tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)));

  /// Чередуем реальную зону (dart:io/compute в UI-колбэках) и pump
  /// (продолжения future'ов — в fake-зоне): только runAsync или только
  /// pumpAndSettle цепочку «store.remove → deleteAll» не доводят.
  Future<void> pumpReal(WidgetTester tester, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  /// Подождать, пока в каталоге фото останется ровно [count] файлов.
  Future<void> waitForPhotoFiles(WidgetTester tester, int count) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < const Duration(seconds: 5)) {
      await pumpReal(tester);
      if (photosDir.listSync().whereType<File>().length == count) return;
    }
  }

  /// Подождать, пока черновое фото дойдёт до ленты (setState-продолжение
  /// compute-future'а отстаёт от появления файла на диске).
  Future<void> waitForStrip(WidgetTester tester) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < const Duration(seconds: 5)) {
      await pumpReal(tester);
      if (find.byIcon(Icons.add_a_photo_outlined).evaluate().isNotEmpty) {
        return;
      }
    }
  }

  /// Сидирование store/фото — только через runAsync: прямой await
  /// файловых операций CatalogStore в теле testWidgets виснет
  /// (проверено на #76/#80).
  Future<void> seedCard(WidgetTester tester, ProductCard c,
      {bool withPhoto = false}) async {
    await tester.runAsync(() async {
      var card = c;
      if (withPhoto) {
        final name = await photos.add(jpegFixture(dir, 'seed_${c.name}').path);
        card = c.copyWith(photos: [name]);
      }
      await store.add(card);
    });
  }

  testWidgets('открытие карточки восстанавливает расчёт целиком',
      (tester) async {
    await seedCard(tester, cardFixture());
    await pumpScreen(tester, cardName: 'ФВ-450');
    // Значение из карточки (650) вместо дефолта (600).
    expect(find.widgetWithText(TextField, '650'), findsOneWidget);
    await expandCardSection(tester);
    expect(find.text('ФВ-450', skipOffstage: false), findsWidgets);
  });

  testWidgets('перезапись сохраняет фото и комментарий (#78 → #80)',
      (tester) async {
    await seedCard(tester, cardFixture(), withPhoto: true);
    final photoName = store.find('ФВ-450')!.photos.single;
    await pumpScreen(tester, cardName: 'ФВ-450');
    // Меняем высоту в форме.
    await tester.enterText(
        find.widgetWithText(TextField, '650').first, '700');
    await tester.pump();

    await expandCardSection(tester);
    await tester.tap(find.byTooltip('Обновить из текущих данных'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Фото и комментарий сохранятся'),
        findsOneWidget);
    await tester.tap(find.text('Записать'));
    await tester.pumpAndSettle();

    final c = store.find('ФВ-450')!;
    expect(c.values['height'], 700); // размеры новые
    expect(c.photos, [photoName]); // фото на месте
    expect(c.comment, 'Завод «Север»'); // комментарий на месте
    // Файл не продублирован.
    expect(photosDir.listSync().whereType<File>().length, 1);
  });

  testWidgets('переименование сохраняет фото и комментарий (#78 → #80)',
      (tester) async {
    await seedCard(tester, cardFixture(), withPhoto: true);
    final photoName = store.find('ФВ-450')!.photos.single;
    await pumpScreen(tester, cardName: 'ФВ-450');
    await expandCardSection(tester);
    await tester.tap(find.byTooltip('Изменить название и комментарий'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'ФВ-450'), 'ФВ-450М');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Сохранить')));
    await tester.pumpAndSettle();

    expect(store.find('ФВ-450'), isNull);
    final c = store.find('ФВ-450М')!;
    expect(c.photos, [photoName]);
    expect(c.comment, 'Завод «Север»');
    expect(photosDir.listSync().whereType<File>().length, 1);
  });

  testWidgets('черновик: «Новый расчёт» без сохранения удаляет '
      'файлы-сироты и сбрасывает поля', (tester) async {
    final src = jpegFixture(dir, 'draft');
    mockPicker(tester, galleryPaths: [src.path]);
    await pumpScreen(tester);
    // Меняем высоту, добавляем фото в черновик.
    await tester.enterText(
        find.widgetWithText(TextField, '600').first, '700');
    await tester.pump();
    await tester.tap(find.text('Загрузить фото'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выбрать из галереи'));
    await tester.pumpAndSettle();
    // Файл обработан (compute в изоляте), черновик дошёл до ленты.
    await waitForPhotoFiles(tester, 1);
    await waitForStrip(tester);
    expect(photosDir.listSync().whereType<File>().length, 1);

    await tester.tap(find.text('Новый расчёт'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Новый расчёт').last); // подтверждение
    await tester.pumpAndSettle();
    await waitForPhotoFiles(tester, 0);

    // Файл-сирота удалён, высота сброшена к дефолту 600.
    expect(photosDir.listSync().whereType<File>(), isEmpty);
    expect(find.widgetWithText(TextField, '600'), findsOneWidget);
    expect(find.widgetWithText(TextField, '700'), findsNothing);
    expect(store.items, isEmpty); // ничего не сохранено
  });

  testWidgets('«Сохранить» закрепляет черновые фото за карточкой',
      (tester) async {
    final src = jpegFixture(dir, 'keep');
    mockPicker(tester, galleryPaths: [src.path]);
    await pumpScreen(tester);
    await tester.tap(find.text('Загрузить фото'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выбрать из галереи'));
    await tester.pumpAndSettle();
    await waitForPhotoFiles(tester, 1);
    await waitForStrip(tester);

    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Название'), 'ФВ-450');
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Сохранить')));
    await tester.pumpAndSettle();
    await flushIo(tester);

    final c = store.find('ФВ-450')!;
    expect(c.photos.length, 1);
    // Файл остался на диске — закреплён за карточкой.
    expect((await photos.fileFor(c.photos.first)).existsSync(), isTrue);
  });

  testWidgets('удаление карточки из секции чистит файлы фото (#61 → #80)',
      (tester) async {
    await seedCard(tester, cardFixture(), withPhoto: true);
    await pumpScreen(tester, cardName: 'ФВ-450');
    await expandCardSection(tester);
    await tester.tap(find.byTooltip('Удалить карточку'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Удалить')));
    await tester.pumpAndSettle();
    await waitForPhotoFiles(tester, 0);
    expect(store.find('ФВ-450'), isNull);
    expect(photosDir.listSync().whereType<File>(), isEmpty);
  });
}
