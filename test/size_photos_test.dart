import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/size_photo_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

/// Тесты фото типоразмеров (#61): JSON-совместимость с записями 2.0.0,
/// файловое хранилище (сжатие/удаление), лента и просмотрщик.
void main() {
  const size = CartridgeSize(
    name: 'ФВ-450',
    shape: FilterShape.cylinder,
    height: 450,
    capsHeight: 30,
    dOut: 325,
    dIn: 215,
  );

  /// JPEG-фикстура [w]×[h] во временном файле.
  Future<File> jpegFixture(Directory dir, int w, int h) async {
    final im = img.Image(width: w, height: h);
    img.fill(im, color: img.ColorRgb8(120, 60, 30));
    final f = File('${dir.path}/src_${w}x$h.jpg')
      ..writeAsBytesSync(img.encodeJpg(im));
    return f;
  }

  group('модель: обратная совместимость JSON', () {
    test('запись 2.0.0 без поля photos читается с пустым списком', () {
      final j = size.toJson();
      expect(j.containsKey('photos'), isFalse); // формат не раздувается
      final restored = CartridgeSize.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect(restored.photos, isEmpty);
      expect(restored.name, 'ФВ-450');
    });

    test('photos переживают round-trip, когда есть', () {
      final s = size.withPhotos(['a.jpg', 'b.jpg']);
      final restored = CartridgeSize.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(restored.photos, ['a.jpg', 'b.jpg']);
    });
  });

  group('SizePhotoStore', () {
    test('add пережимает длинную сторону до 1920 и сохраняет JPEG',
        () async {
      final dir = Directory.systemTemp.createTempSync('ph61_');
      final store = SizePhotoStore(dirLoader: () async => dir);
      final src = await jpegFixture(dir, 4000, 2000);
      final name = await store.add(src.path);
      final f = await store.fileFor(name);
      expect(f.existsSync(), isTrue);
      final decoded = img.decodeImage(f.readAsBytesSync())!;
      expect(decoded.width, SizePhotoStore.maxSide);
      expect(f.lengthSync(), lessThan(src.lengthSync()));
    });

    test('маленькое фото не апскейлится; deleteAll удаляет файлы', () async {
      final dir = Directory.systemTemp.createTempSync('ph61_');
      final store = SizePhotoStore(dirLoader: () async => dir);
      final src = await jpegFixture(dir, 320, 240);
      final name = await store.add(src.path);
      final f = await store.fileFor(name);
      expect(img.decodeImage(f.readAsBytesSync())!.width, 320);
      await store.deleteAll([name, 'missing.jpg']); // несуществующий — ок
      expect(f.existsSync(), isFalse);
    });

    test('не-изображение → FormatException', () async {
      final dir = Directory.systemTemp.createTempSync('ph61_');
      final store = SizePhotoStore(dirLoader: () async => dir);
      final bad = File('${dir.path}/bad.jpg')..writeAsStringSync('not a jpeg');
      expect(() => store.add(bad.path), throwsA(isA<FormatException>()));
    });
  });

  group('лента и просмотрщик', () {
    late Directory dir;
    late CatalogStore<CartridgeSize> store;
    late SizePhotoStore photos;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('ph61_');
      store = CatalogStore<CartridgeSize>(
        factoryLoader: () async => '{"version":1,"sizes":[]}',
        workingFileLoader: () async => File('${dir.path}/sizes.json'),
        fromJson: CartridgeSize.fromJson,
        toJson: (s) => s.toJson(),
        nameOf: (s) => s.name,
        factoryItemsKey: 'sizes',
      );
      await store.load();
      photos = SizePhotoStore(dirLoader: () async => dir);
    });

    Future<void> pumpScreen(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ModeScreen(
                  mode: kModes[0],
                  bus: ParamBus(),
                  sizes: store,
                  sizePhotos: photos))));
      await tester.pumpAndSettle();
    }

    Future<void> selectSize(WidgetTester tester, [String name = 'ФВ-450']) async {
      await tester.tap(find.text('Типоразмер'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    /// Даёт реальной зоне время на dart:io (загрузка Image.file,
    /// fileFor) — pumpAndSettle в FakeAsync такие future не ждёт.
    Future<void> flushIo(WidgetTester tester) async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('без выбора ленты нет; с выбором — плитка «+» и миниатюра',
        (tester) async {
      // Типоразмер с одним фото.
      final src = await jpegFixture(dir, 100, 80);
      await tester.runAsync(() async {
        final n = await photos.add(src.path);
        await store.add(size.withPhotos([n]));
        await store.add(size.copyOf2());
      });
      await pumpScreen(tester);
      // Ничего не выбрано → ленты нет.
      expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
      await selectSize(tester);
      await flushIo(tester); // fileFor + Image.file
      expect(find.byIcon(Icons.add_a_photo_outlined), findsOneWidget);
      expect(find.byType(Image), findsWidgets); // миниатюра отрисовалась
    });

    testWidgets('просмотрщик: свайп-галерея, удаление с подтверждением '
        'возвращает индекс', (tester) async {
      final d = Directory.systemTemp.createTempSync('ph61v_');
      final f1 = await jpegFixture(d, 100, 80);
      final f2 = await jpegFixture(d, 120, 90);
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (ctx) => TextButton(
                  onPressed: () => Navigator.of(ctx).push<int>(
                      MaterialPageRoute(
                          builder: (_) => SizePhotoViewer(
                              files: [f1, f2], initialIndex: 0))),
                  child: const Text('open')))));
      await tester.tap(find.text('open'));
      // Image.file грузится через dart:io — реальная зона вместо settle.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump();
      expect(find.text('1 / 2'), findsOneWidget);
      // Свайп на второе фото (fling + кадры анимации PageView).
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('2 / 2'), findsOneWidget);
      // Удаление с подтверждением.
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget); // остались в просмотре
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      // Просмотрщик закрылся — вернулись к кнопке.
      expect(find.text('open'), findsOneWidget);
    });
  });
}

extension on CartridgeSize {
  CartridgeSize copyOf2() => CartridgeSize(
      name: 'ФВ-900',
      shape: shape,
      height: 900,
      capsHeight: 40,
      dOut: 325,
      dIn: 215);
}
